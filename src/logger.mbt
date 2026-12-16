// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A target and the fields bound to it: what a module or a request holds and
/// writes through.
///
/// A logger is a value. It is passed in, it can be copied, and a library that
/// was handed none writes nothing — there is no default one to inherit.
pub struct Logger {
  hub : Hub
  target : String
  fields : Array[(String, Value)]
}

///|
/// A logger writing to `hub` under `target`.
pub fn Logger::new(hub : Hub, target : String) -> Logger {
  { hub, target, fields: [], }
}

///|
/// The hub this logger writes to.
pub fn Logger::hub(self : Logger) -> Hub {
  self.hub
}

///|
/// The target it writes under.
pub fn Logger::target(self : Logger) -> String {
  self.target
}

///|
/// The same logger with `fields` bound, updating any existing key.
pub fn Logger::with_fields(
  self : Logger,
  fields : Array[(String, Value)],
) -> Logger {
  let mut out = self
  for pair in fields {
    out = out.bound(pair.0, pair.1)
  }
  out
}

///|
/// The same logger with `duration` bound in milliseconds.
pub fn Logger::with_duration(self : Logger, ms : Int64) -> Logger {
  self.bound("duration", Value::of_long(ms))
}

///|
/// The same logger with `key` bound, so every line it writes carries it.
pub fn Logger::bound(self : Logger, key : String, value : Value) -> Logger {
  let fields = self.fields.copy()
  let mut replaced = false
  for i, (name, _) in fields {
    if name == key {
      fields[i] = (key, value)
      replaced = true
    }
  }
  if !replaced {
    fields.push((key, value))
  }
  { hub: self.hub, target: self.target, fields, }
}

///|
/// The same logger under another target, which is what a submodule is.
pub fn Logger::under(self : Logger, target : String) -> Logger {
  { hub: self.hub, target, fields: self.fields, }
}

///|
/// Whether a message at `level` would be written.
///
/// Worth asking before assembling a message that costs something: a logger
/// cannot skip work its caller has already done.
pub fn Logger::enabled(self : Logger, level : Level) -> Bool {
  self.hub.enabled(level)
}

///|
/// Writes a message, with fields if there are any.
#callsite(autofill(loc))
pub fn Logger::log(
  self : Logger,
  level : Level,
  msg : String,
  fields~ : Array[(String, Value)] = [],
  loc~ : SourceLoc,
) -> Unit {
  ignore(loc)
  if !self.enabled(level) {
    return
  }
  let all = self.fields.copy()
  for pair in fields {
    all.push(pair)
  }
  self.hub.write(level, self.target, msg, fields=all)
}

///|
/// Writes at `trace`.
#callsite(autofill(loc))
pub fn Logger::trace(
  self : Logger,
  msg : String,
  fields~ : Array[(String, Value)] = [],
  loc~ : SourceLoc,
) -> Unit {
  self.log(trace, msg, fields~, loc~)
}

///|
/// Writes at `debug`.
#callsite(autofill(loc))
pub fn Logger::debug(
  self : Logger,
  msg : String,
  fields~ : Array[(String, Value)] = [],
  loc~ : SourceLoc,
) -> Unit {
  self.log(debug, msg, fields~, loc~)
}

///|
/// Writes at `info`.
#callsite(autofill(loc))
pub fn Logger::info(
  self : Logger,
  msg : String,
  fields~ : Array[(String, Value)] = [],
  loc~ : SourceLoc,
) -> Unit {
  self.log(info, msg, fields~, loc~)
}

///|
/// Writes at `warn`.
#callsite(autofill(loc))
pub fn Logger::warn(
  self : Logger,
  msg : String,
  fields~ : Array[(String, Value)] = [],
  loc~ : SourceLoc,
) -> Unit {
  self.log(warn, msg, fields~, loc~)
}

///|
/// Writes at `error`.
#callsite(autofill(loc))
pub fn Logger::error(
  self : Logger,
  msg : String,
  fields~ : Array[(String, Value)] = [],
  loc~ : SourceLoc,
) -> Unit {
  self.log(error, msg, fields~, loc~)
}

///|
/// Writes at `fatal`. It does not abort: what to do after the last line is the
/// caller's to decide, and a library that ends the process takes that decision
/// away.
#callsite(autofill(loc))
pub fn Logger::fatal(
  self : Logger,
  msg : String,
  fields~ : Array[(String, Value)] = [],
  loc~ : SourceLoc,
) -> Unit {
  self.log(fatal, msg, fields~, loc~)
}
