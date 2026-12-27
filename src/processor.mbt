// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What a step may know about the moment it runs: the instant, in nanoseconds
/// since the epoch, handed in by whoever owns the clock.
pub(all) struct Env {
  now : Int64
}

///|
/// The environment at `now`, in nanoseconds since the epoch.
pub fn Env::at(now : Int64) -> Env {
  { now, }
}

///|
/// A step in a processor chain: it may change the record, or drop it.
///
/// A step that only decides returns the record it was given, untouched, so the
/// other slots still see what was written. The first step that changes
/// anything returns a copy.
pub(open) trait Processor {
  /// The record, changed or as it was, or `None` to drop it.
  fn process(Self, Record, Env) -> Record?
}

///|
/// Adds the same fields to every record.
pub struct Fields {
  pairs : Array[(String, Value)]
}

///|
/// No fields yet; add them with `set`.
pub fn Fields::new() -> Fields {
  { pairs: [], }
}

///|
/// Adds `key` with `value` to every record, replacing a field of that name
/// where it stands.
pub fn Fields::set(self : Fields, key : String, value : Value) -> Fields {
  self.pairs.push((key, value))
  self
}

///|
pub impl Processor for Fields with fn process(self, record, _env) {
  if self.pairs.length() == 0 {
    return Some(record)
  }
  Some(record.sets(self.pairs))
}

///|
pub extend Fields with Processor::{process}

///|
/// Conditions on tags, fields and level; every one given must hold. As a step,
/// keeps the record only when they do — the `match` of the specification.
pub struct Keep {
  tags : Array[String]
  equals : Array[(String, String)]
  mut level : Level?
}

///|
/// No conditions yet, so every record passes until one is added.
pub fn Keep::new() -> Keep {
  { tags: [], equals: [], level: None, }
}

///|
/// Requires a tag.
pub fn Keep::tag(self : Keep, tag : String) -> Keep {
  self.tags.push(tag)
  self
}

///|
/// Requires a field whose text is `value`.
pub fn Keep::field(self : Keep, key : String, value : String) -> Keep {
  self.equals.push((key, value))
  self
}

///|
/// Requires `min` and above.
pub fn Keep::level(self : Keep, min : Level) -> Keep {
  self.level = Some(min)
  self
}

///|
/// Whether every condition holds for `record`.
pub fn Keep::holds(self : Keep, record : Record) -> Bool {
  match self.level {
    Some(min) => if !record.level.at_least(min) { return false }
    None => ()
  }
  for tag in self.tags {
    if !record.tagged(tag) {
      return false
    }
  }
  for (key, want) in self.equals {
    match record.field(key) {
      Some(value) => if value.to_text() != want { return false }
      None => return false
    }
  }
  true
}

///|
pub impl Processor for Keep with fn process(self, record, _env) {
  if self.holds(record) {
    Some(record)
  } else {
    None
  }
}

///|
pub extend Keep with Processor::{process}

///|
/// Drops a record when every condition holds.
pub struct Exclude {
  keep : Keep
}

///|
/// No conditions yet; a step with none drops every record, so add the ones
/// that pick what to drop.
pub fn Exclude::new() -> Exclude {
  { keep: Keep::new(), }
}

///|
/// Requires the record to carry `tag`.
pub fn Exclude::tag(self : Exclude, tag : String) -> Exclude {
  ignore(self.keep.tag(tag))
  self
}

///|
/// Requires a field whose text is `value`.
pub fn Exclude::field(self : Exclude, key : String, value : String) -> Exclude {
  ignore(self.keep.field(key, value))
  self
}

///|
/// Requires the level to be at least `min`.
pub fn Exclude::level(self : Exclude, min : Level) -> Exclude {
  ignore(self.keep.level(min))
  self
}

///|
pub impl Processor for Exclude with fn process(self, record, _env) {
  if self.keep.holds(record) {
    None
  } else {
    Some(record)
  }
}

///|
pub extend Exclude with Processor::{process}

///|
/// Keeps the first records of each level and message every period, then one in
/// so many after that.
pub struct Sample {
  first : Int32
  every : Int32
  per : Int64
  seen : Map[String, (Int64, Int32)]
}

///|
/// Keeps the first `first` records per `per` nanoseconds, then one in `every`.
pub fn Sample::new(first~ : Int32, every~ : Int32 = 1, per~ : Int64) -> Sample {
  { first, every: if every < 1 { 1 } else { every }, per, seen: Map([]), }
}

///|
pub impl Processor for Sample with fn process(self, record, env) {
  let key = record.level.value.to_string() + "\u{0}" + record.msg
  let (start, count) = match self.seen.get(key) {
    Some(slot) => slot
    None => (env.now, 0)
  }
  let mut from = start
  let mut n = count
  if env.now - from >= self.per {
    from = env.now
    n = 0
  }
  n = n + 1
  self.seen[key] = (from, n)
  if n <= self.first || (n - self.first) % self.every == 0 {
    Some(record)
  } else {
    None
  }
}

///|
pub extend Sample with Processor::{process}

///|
/// A token bucket: `rate` records a second, with bursts of up to `burst`.
pub struct Limit {
  rate : Double
  burst : Double
  mut level : Double
  mut at : Int64
  mut started : Bool
}

///|
/// `rate` records a second on average, and up to `burst` at once; a burst below
/// one is raised to one.
pub fn Limit::new(rate~ : Double, burst~ : Double) -> Limit {
  let burst = if burst < 1.0 { 1.0 } else { burst }
  { rate, burst, level: burst, at: 0L, started: false, }
}

///|
pub impl Processor for Limit with fn process(self, record, env) {
  if !self.started {
    self.started = true
    self.at = env.now
  }
  let seconds = (env.now - self.at).to_double() / 1_000_000_000.0
  self.level = self.level + seconds * self.rate
  if self.level > self.burst {
    self.level = self.burst
  }
  self.at = env.now
  if self.level >= 1.0 {
    self.level = self.level - 1.0
    Some(record)
  } else {
    None
  }
}

///|
pub extend Limit with Processor::{process}

///|
/// Drops a record that repeats one kept within the window; the next record kept
/// carries `repeated`, the number dropped in between.
pub struct Dedupe {
  within : Int64
  seen : Map[String, (Int64, Int32)]
}

///|
/// Drops repeats kept within `within` nanoseconds of each other.
pub fn Dedupe::new(within~ : Int64) -> Dedupe {
  { within, seen: Map([]), }
}

///|
pub impl Processor for Dedupe with fn process(self, record, env) {
  let key = record.level.value.to_string() +
    "\u{0}" +
    record.target +
    "\u{0}" +
    record.msg
  match self.seen.get(key) {
    Some((at, dropped)) =>
      if env.now - at < self.within {
        self.seen[key] = (at, dropped + 1)
        return None
      } else {
        self.seen[key] = (env.now, 0)
        if dropped > 0 {
          return Some(record.set("repeated", Value::of_int(dropped)))
        }
      }
    None => self.seen[key] = (env.now, 0)
  }
  Some(record)
}

///|
pub extend Dedupe with Processor::{process}

///|
/// Escapes line breaks, tabs, ANSI escape sequences and other control
/// characters, so a message cannot forge a second line or hijack a terminal.
pub struct Sanitise {}

///|
/// The step; it has nothing to configure.
pub fn Sanitise::new() -> Sanitise {
  Sanitise::{ }
}

///|
pub impl Processor for Sanitise with fn process(_self, record, _env) {
  let mut dirty = has_control(record.msg)
  for (_, value) in record.fields {
    if value is Str(text) && has_control(text) {
      dirty = true
      break
    }
  }
  if !dirty {
    return Some(record)
  }
  let out = record.say(clean(record.msg))
  for i, (name, value) in out.fields {
    out.fields[i] = match value {
      Str(text) => (name, Value::of_str(clean(text)))
      other => (name, other)
    }
  }
  Some(out)
}

///|
pub extend Sanitise with Processor::{process}

///|
fn has_control(text : String) -> Bool {
  for c in text {
    if c.to_int() < 32 || c.to_int() == 127 {
      return true
    }
  }
  false
}

///|
/// Escapes `\\n`, `\\r`, `\\t`, ANSI escape sequences and `\\u{nnnn}`.
fn clean(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    match c {
      '\n' => out.write_string("\\n")
      '\r' => out.write_string("\\r")
      '\t' => out.write_string("\\t")
      _ =>
        if c.to_int() < 32 || c.to_int() == 127 {
          out.write_string("\\u{")
          out.write_string(c.to_int().to_string(radix=16).pad_start(4, '0'))
          out.write_char('}')
        } else {
          out.write_char(c)
        }
    }
  }
  out.to_string()
}
