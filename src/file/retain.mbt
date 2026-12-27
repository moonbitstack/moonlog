// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open pluggable hook for compressing or archiving rotated log segments.
///
/// Built-in `GzipHook` uses `@gzip` without pulling extra codecs into this
/// package; callers may plug `zstd`, `lz4`, or remote cold-storage uploaders.
pub(open) trait ArchiveHook {
  /// File suffix appended to the rotated segment name (for example `".gz"` or `".zst"`).
  fn ext(Self) -> String
  /// Transforms raw segment bytes into archived bytes.
  fn encode(Self, Bytes) -> Result[Bytes, String]
}

///|
/// Built-in gzip segment archiver backed by `moonzip/gzip`.
pub struct GzipHook {}

///|
/// Creates a `GzipHook`.
pub fn GzipHook::new() -> GzipHook {
  GzipHook::{ }
}

///|
pub impl ArchiveHook for GzipHook with fn ext(_self) {
  ".gz"
}

///|
pub impl ArchiveHook for GzipHook with fn encode(_self, raw) {
  Ok(@gzip.gzip(raw))
}

///|
pub extend GzipHook with ArchiveHook::{ext, encode}

///|
/// Moves the current file aside, archiving it via `self.archive` or `GzipHook`
/// when `compress` is enabled.
fn File::cut(self : File, now : Int64) -> Result[String, String] {
  let (dir, base) = split_path(self.path)
  let name = segment(base + "." + stamp(now), sys_list(dir))
  let name = dir + separator(dir) + name
  match sys_rename(self.path, name) {
    Err(why) => return Err(why)
    Ok(_) => ()
  }
  let hook : &ArchiveHook = match self.archive {
    Some(custom) => custom
    None => if self.compress { GzipHook::new() } else { return Ok(name) }
  }
  let suffix = hook.ext()
  let target = name + suffix
  let part = target + ".part"
  let packed = match sys_read(name) {
    Ok(bytes) =>
      match hook.encode(bytes) {
        Ok(out) => out
        Err(why) => return Err(why)
      }
    Err(why) => return Err(why)
  }
  match sys_open(part, false, self.perms) {
    Ok(fd) => {
      let writable = sys_write(fd, packed)
      sys_close(fd)
      match writable {
        Err(why) => Err(why)
        Ok(_) =>
          match sys_rename(part, target) {
            Err(why) => Err(why)
            Ok(_) => {
              ignore(sys_remove(name))
              Ok(target)
            }
          }
      }
    }
    Err(why) => Err(why)
  }
}

///|
/// Drops segments the limits no longer allow: the oldest beyond `keep`, the
/// ones older than `max_age`, then the oldest until the rest fit in
/// `max_total`.
fn File::prune(self : File, now : Int64) -> Unit {
  if self.limits.keep <= 0 &&
    self.limits.max_age <= 0L &&
    self.limits.max_total <= 0L {
    return
  }
  let segments = self.segments()
  let mut live = segments
  if self.limits.keep > 0 && live.length() > self.limits.keep {
    let surplus = live.length() - self.limits.keep
    for i in 0..<surplus {
      ignore(sys_remove(live[i]))
    }
    live = live[surplus:].to_owned()
  }
  if self.limits.max_age > 0L {
    let kept : Array[String] = []
    for name in live {
      let at = sys_mtime(name)
      if at >= 0L && now - at > self.limits.max_age {
        ignore(sys_remove(name))
      } else {
        kept.push(name)
      }
    }
    live = kept
  }
  if self.limits.max_total > 0L {
    let mut total = 0L
    for name in live {
      total = total + max_of(sys_size(name))
    }
    let mut i = 0
    while total > self.limits.max_total && i < live.length() {
      let size = max_of(sys_size(live[i]))
      ignore(sys_remove(live[i]))
      total = total - size
      i = i + 1
    }
  }
}

///|
/// The segments of this file, oldest first.
pub fn File::segments(self : File) -> Array[String] {
  let (dir, base) = split_path(self.path)
  let prefix = base + "."
  let joined = if dir.has_suffix("/") || dir.has_suffix("\\") {
    dir
  } else {
    dir + separator(dir)
  }
  let names : Array[String] = []
  for name in sys_list(dir) {
    if name.has_prefix(prefix) {
      names.push(joined + name)
    }
  }
  names.sort()
  names
}

///|
fn separator(dir : String) -> String {
  if dir.contains("\\") && !dir.contains("/") {
    "\\"
  } else {
    "/"
  }
}

///|
fn max_of(size : Int64) -> Int64 {
  if size < 0L {
    0L
  } else {
    size
  }
}
