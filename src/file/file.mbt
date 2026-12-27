// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A sink that appends each entry to a file, rotating it when it grows too
/// large or too old.
///
/// The file is opened on the first write, so a sink that cannot open its file
/// is a failing slot rather than a failure at startup. `reopen` picks up a file
/// that an outside tool moved away.
pub struct File {
  path : String
  append : Bool
  perms : Int32
  mkdir : Bool
  rotation : Rotation
  limits : Limits
  compress : Bool
  mut archive : &ArchiveHook?
  buffer : Int32
  clock : () -> Int64
  mut handle : Int32?
  mut written : Int64
  mut opened : Int64
  held : @buffer.Buffer
}

///|
/// A file sink on `path`.
pub fn File::new(
  path~ : String,
  append~ : Bool = true,
  perms~ : Int32 = 0o644,
  mkdir~ : Bool = false,
  rotation~ : Rotation = Rotation::new(),
  limits~ : Limits = Limits::new(),
  compress~ : Bool = false,
  archive? : &ArchiveHook,
  buffer~ : Int32 = 0,
  clock~ : () -> Int64 = fn() { @env.now().reinterpret_as_int64() * 1_000_000L },
) -> File {
  {
    path,
    append,
    perms,
    mkdir,
    rotation,
    limits,
    compress,
    archive,
    buffer,
    clock,
    handle: None,
    written: 0L,
    opened: 0L,
    held: @buffer.Buffer::Buffer(),
  }
}

///|
/// Installs a custom `ArchiveHook` used when rotating segments.
pub fn File::archive(self : File, hook : &ArchiveHook) -> File {
  self.archive = Some(hook)
  self
}

///|
/// The file this sink writes.
pub fn File::path(self : File) -> String {
  self.path
}

///|
/// How many bytes the current file holds.
pub fn File::written(self : File) -> Int64 {
  self.written
}

///|
/// A slot around this sink.
pub fn File::slot(self : File, name~ : String = "file") -> @moonlog.Slot {
  @moonlog.Slot::new(self, name~).kind("file")
}

///|
/// Writes what the buffer holds, then gives the file back to the system.
pub fn File::close(self : File) -> Unit {
  ignore(self.flush())
  match self.handle {
    Some(fd) => {
      sys_close(fd)
      self.handle = None
    }
    None => ()
  }
}

///|
/// Declarative options for opening a `File` sink, resolved via `@moonknob`.
pub(all) struct FileOptions {
  append : Bool
  perms : Int32
  mkdir : Bool
  compress : Bool
  buffer : Int32
}

///|
/// Default file sink options (`append=true`, `perms=0o644`, unbuffered).
pub fn FileOptions::default() -> FileOptions {
  { append: true, perms: 0o644, mkdir: false, compress: false, buffer: 0, }
}

///|
/// Resolve a base `FileOptions` against flat overrides using `@moonknob` precedence.
#callsite(autofill(loc))
pub fn FileOptions::resolve(
  config~ : FileOptions = FileOptions::default(),
  append? : Bool,
  perms? : Int32,
  mkdir? : Bool,
  compress? : Bool,
  buffer? : Int32,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[FileOptions] = Ignore,
  loc~ : SourceLoc,
) -> FileOptions {
  let names : Array[String] = []
  let pick_b = fn(name : String, base_v : Bool, over : Bool?) -> Bool {
    match over {
      Some(v) => {
        names.push(name)
        match wins {
          Extra => v
          Base => base_v
        }
      }
      None => base_v
    }
  }
  let pick_i = fn(name : String, base_v : Int32, over : Int32?) -> Int32 {
    match over {
      Some(v) => {
        names.push(name)
        match wins {
          Extra => v
          Base => base_v
        }
      }
      None => base_v
    }
  }
  let merged : FileOptions = {
    append: pick_b("append", config.append, append),
    perms: pick_i("perms", config.perms, perms),
    mkdir: pick_b("mkdir", config.mkdir, mkdir),
    compress: pick_b("compress", config.compress, compress),
    buffer: pick_i("buffer", config.buffer, buffer),
  }
  clash.settle(
    config,
    merged,
    names,
    "FileOptions::resolve: config and arguments",
    loc~,
  )
}

///|
/// Open a `File` sink, pass it to `f`, and flush/close it via `defer` even if `f` raises.
#callsite(autofill(loc))
pub fn[R] with_file(
  path~ : String,
  options~ : FileOptions = FileOptions::default(),
  rotation~ : Rotation = Rotation::new(),
  limits~ : Limits = Limits::new(),
  clock~ : () -> Int64 = fn() { @env.now().reinterpret_as_int64() * 1_000_000L },
  f : (File) -> R raise,
  loc~ : SourceLoc,
) -> R raise {
  ignore(loc)
  let file = File::new(
    path~,
    append=options.append,
    perms=options.perms,
    mkdir=options.mkdir,
    rotation~,
    limits~,
    compress=options.compress,
    buffer=options.buffer,
    clock~,
  )
  defer file.close()
  f(file)
}

///|
/// Writes what the buffer holds.
pub fn File::flush(self : File) -> Result[Unit, String] {
  if self.held.is_empty() {
    return Ok(())
  }
  let bytes = self.held.to_bytes()
  self.held.reset()
  match self.open_file() {
    Ok(fd) => self.emit(fd, bytes)
    Err(why) => Err(why)
  }
}

///|
/// Closes the file and opens it again, picking up an outside rotate.
pub fn File::reopen(self : File) -> Result[Unit, String] {
  ignore(self.flush())
  match self.handle {
    Some(fd) => {
      sys_close(fd)
      self.handle = None
    }
    None => ()
  }
  self.opened = (self.clock)()
  match self.open_file() {
    Ok(_) => Ok(())
    Err(why) => Err(why)
  }
}

///|
/// Cuts the file now, rotating the current file into a segment.
pub fn File::rotate(self : File) -> Result[Unit, String] {
  let now = (self.clock)()
  ignore(self.flush())
  match self.handle {
    Some(fd) => sys_close(fd)
    None => ()
  }
  self.handle = None
  let mut cut = None
  if self.written > 0L {
    match self.cut(now) {
      Ok(name) => cut = Some(name)
      Err(why) => return Err(why)
    }
  }
  match self.open_file() {
    Ok(_) => {
      self.written = 0L
      self.opened = now
      match cut {
        Some(_) => {
          self.prune(now)
          Ok(())
        }
        None => Ok(())
      }
    }
    Err(why) => Err(why)
  }
}

///|
fn File::open_file(self : File) -> Result[Int32, String] {
  match self.handle {
    Some(fd) => Ok(fd)
    None => {
      if self.mkdir {
        let (dir, _) = split_path(self.path)
        if dir != "." {
          match sys_mkdir(dir) {
            Err(why) => return Err(why)
            Ok(_) => ()
          }
        }
      }
      match sys_open(self.path, self.append, self.perms) {
        Ok(fd) => {
          self.handle = Some(fd)
          self.written = if self.append {
            let size = sys_size(self.path)
            if size < 0L {
              0L
            } else {
              size
            }
          } else {
            0L
          }
          if self.opened == 0L {
            self.opened = (self.clock)()
          }
          Ok(fd)
        }
        Err(why) => Err(why)
      }
    }
  }
}

///|
fn File::due(self : File, now : Int64, incoming : Int64) -> Bool {
  if self.written <= 0L || self.handle is None {
    return false
  }
  let too_big = self.rotation.size > 0L &&
    self.written + incoming > self.rotation.size
  let too_old = self.rotation.every > 0L &&
    now - self.opened >= self.rotation.every
  too_big || too_old
}

///|
fn File::emit(self : File, fd : Int32, bytes : Bytes) -> Result[Unit, String] {
  match sys_write(fd, bytes) {
    Ok(_) => {
      self.written = self.written + bytes.length().to_int64()
      Ok(())
    }
    Err(why) => Err(why)
  }
}

///|
fn File::accept(self : File, bytes : Bytes) -> Result[Unit, String] {
  let now = (self.clock)()
  if self.due(now, bytes.length().to_int64()) {
    match self.rotate() {
      Err(why) => return Err(why)
      Ok(_) => ()
    }
  }
  if self.buffer > 0 {
    self.held.write_bytesview(bytes)
    if self.held.length() >= self.buffer {
      return self.flush()
    }
    return Ok(())
  }
  match self.open_file() {
    Ok(fd) => self.emit(fd, bytes)
    Err(why) => Err(why)
  }
}

///|
/// Appends the line to the file, through rotation, compression and the buffer.
pub impl @moonlog.Sink for File with fn write(self, entry) {
  self.accept(@utf8.encode(entry.line + "\n"))
}

///|
pub extend File with @moonlog.Sink::{write}
