// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Declarative options for constructing a `Mail` sink, resolved via `@moonknob`.
pub(all) struct MailOptions {
  subject : String
  level : @moonlog.Level
  window : Int64
  at_most : Int32
  capacity : Int32
}

///|
/// Default mail sink options (`error`, 60s window, 1000 max per mail).
pub fn MailOptions::default() -> MailOptions {
  {
    subject: "{level}: {records} from {target}",
    level: @moonlog.error,
    window: window_default,
    at_most: at_most_default,
    capacity: 1_024,
  }
}

///|
/// Resolves a base `MailOptions` against flat overrides using `@moonknob` precedence.
#callsite(autofill(loc))
pub fn MailOptions::resolve(
  config~ : MailOptions = MailOptions::default(),
  subject? : String,
  level? : @moonlog.Level,
  window? : Int64,
  at_most? : Int32,
  capacity? : Int32,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[MailOptions] = Ignore,
  loc~ : SourceLoc,
) -> MailOptions {
  let names : Array[String] = []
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
  let next_subject = match subject {
    Some(v) => {
      names.push("subject")
      match wins {
        Extra => v
        Base => config.subject
      }
    }
    None => config.subject
  }
  let next_level = match level {
    Some(v) => {
      names.push("level")
      match wins {
        Extra => v
        Base => config.level
      }
    }
    None => config.level
  }
  let next_window = match window {
    Some(v) => {
      names.push("window")
      match wins {
        Extra => v
        Base => config.window
      }
    }
    None => config.window
  }
  let merged : MailOptions = {
    subject: next_subject,
    level: next_level,
    window: next_window,
    at_most: pick_i("at_most", config.at_most, at_most),
    capacity: pick_i("capacity", config.capacity, capacity),
  }
  clash.settle(
    config,
    merged,
    names,
    "MailOptions::resolve: config and arguments",
    loc~,
  )
}

///|
/// A sink that mails the records a deployment cannot afford to lose.
pub struct Mail {
  host : String
  port : Int32
  security : Security
  tls : @tls.Client?
  auth : (String, String)?
  from : String
  to : Array[String]
  subject : String
  level : @moonlog.Level
  window : Int64
  at_most : Int32
  capacity : Int32
  clock : () -> Int64
  held : Array[Held]
  mut sent : Int64
  mut dropped : Int64
  mut failures : Int64
}

///|
/// A sink mailing through `host`.
pub fn Mail::new(
  host~ : String,
  from~ : String,
  to~ : Array[String],
  port? : Int32,
  security~ : Security = Security::Clear,
  tls? : @tls.Client,
  auth? : (String, String),
  subject~ : String = "{level}: {records} from {target}",
  level~ : @moonlog.Level = @moonlog.error,
  window~ : Int64 = window_default,
  at_most~ : Int32 = at_most_default,
  capacity~ : Int32 = 1_024,
  clock~ : () -> Int64 = fn() { @env.now().reinterpret_as_int64() * 1_000_000L },
) -> Mail {
  let port = match port {
    Some(port) => port
    None => security.port()
  }
  {
    host,
    port,
    security,
    tls,
    auth,
    from,
    to,
    subject,
    level,
    window,
    at_most,
    capacity,
    clock,
    held: [],
    sent: 0L,
    dropped: 0L,
    failures: 0L,
  }
}

///|
/// The floor this sink mails at.
pub fn Mail::level(self : Mail) -> @moonlog.Level {
  self.level
}

///|
/// How long a batch is gathered.
pub fn Mail::window(self : Mail) -> Int64 {
  self.window
}

///|
/// How many records one mail carries.
pub fn Mail::at_most(self : Mail) -> Int32 {
  self.at_most
}

///|
/// How many records are waiting.
pub fn Mail::pending(self : Mail) -> Int32 {
  self.held.length()
}

///|
/// How many records have been mailed.
pub fn Mail::sent(self : Mail) -> Int64 {
  self.sent
}

///|
/// How many records were dropped because the queue was full.
pub fn Mail::dropped(self : Mail) -> Int64 {
  self.dropped
}

///|
/// How many sends failed and left their records queued.
pub fn Mail::failures(self : Mail) -> Int64 {
  self.failures
}

///|
/// A slot around this sink.
pub fn Mail::slot(self : Mail, name~ : String = "mail") -> @moonlog.Slot {
  @moonlog.Slot::new(self, name~).kind("mail").at(self.level)
}

///|
/// Whether a batch is ready at `now`.
pub fn Mail::due(self : Mail, now : Int64) -> Bool {
  if self.held.length() == 0 {
    return false
  }
  if self.held.length() >= self.at_most {
    return true
  }
  now - self.held[0].at >= self.window
}

///|
/// Holds the record until the window closes or the queue is full.
pub impl @moonlog.Sink for Mail with fn write(self, entry) {
  if !entry.record.level.at_least(self.level) {
    return Ok(())
  }
  if self.held.length() >= self.capacity {
    let kept : Array[Held] = []
    for i in 1..<self.held.length() {
      kept.push(self.held[i])
    }
    self.held.clear()
    for item in kept {
      self.held.push(item)
    }
    self.dropped = self.dropped + 1L
  }
  self.held.push({
    at: entry.record.time,
    level: entry.record.level,
    target: entry.record.target,
    line: entry.line,
    fields: entry.record.fields,
  })
  Ok(())
}

///|
pub extend Mail with @moonlog.Sink::{write}

///|
fn Mail::take(self : Mail) -> Array[Held] {
  let count = if self.held.length() > self.at_most {
    self.at_most
  } else {
    self.held.length()
  }
  let taken : Array[Held] = []
  let rest : Array[Held] = []
  for i in 0..<self.held.length() {
    if i < count {
      taken.push(self.held[i])
    } else {
      rest.push(self.held[i])
    }
  }
  self.held.clear()
  for item in rest {
    self.held.push(item)
  }
  taken
}

///|
fn Mail::restore(self : Mail, batch : Array[Held]) -> Unit {
  let held : Array[Held] = []
  for item in batch {
    held.push(item)
  }
  for item in self.held {
    held.push(item)
  }
  self.held.clear()
  for item in held {
    if self.held.length() < self.capacity {
      self.held.push(item)
    } else {
      self.dropped = self.dropped + 1L
    }
  }
}

///|
/// Sends one batch, and answers how many records it carried.
pub async fn Mail::send(self : Mail) -> Result[Int32, String] {
  if self.held.length() == 0 {
    return Ok(0)
  }
  let batch = self.take()
  let letter = self.letter(batch) catch {
    error => {
      self.failures = self.failures + 1L
      self.restore(batch)
      return Err("the mail would not build: " + @debug.to_string(error))
    }
  }
  let security = match self.security {
    Clear => @net.Security::Clear
    StartTls =>
      match self.tls {
        Some(client) => @net.Security::StartTls(client)
        None => {
          self.failures = self.failures + 1L
          self.restore(batch)
          return Err("STARTTLS needs a trust store: pass `tls` to Mail::new")
        }
      }
    Tls =>
      match self.tls {
        Some(client) => @net.Security::Tls(client)
        None => {
          self.failures = self.failures + 1L
          self.restore(batch)
          return Err("TLS needs a trust store: pass `tls` to Mail::new")
        }
      }
  }
  let now = (self.clock)()
  let replies = try {
    let smtp = @net.Smtp::connect(self.host, security, port=self.port, now~)
    match self.auth {
      Some((user, password)) => smtp.auth(@sasl.Plain::new(user, password))
      None => ()
    }
    let answers = smtp.send(self.from, self.to, letter.encode())
    smtp.quit()
    answers
  } catch {
    error => {
      self.failures = self.failures + 1L
      self.restore(batch)
      return Err(
        "the server would not take the mail: " + @debug.to_string(error),
      )
    }
  }
  let mut refused = None
  for pair in replies {
    if !pair.1.is_ok() {
      refused = Some(pair.0 + ": " + pair.1.text())
    }
  }
  match refused {
    Some(why) => {
      self.failures = self.failures + 1L
      self.restore(batch)
      Err("the server refused the mail: " + why)
    }
    None => {
      self.sent = self.sent + batch.length().to_int64()
      Ok(batch.length())
    }
  }
}
