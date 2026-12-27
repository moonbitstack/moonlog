// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One sink with the settings around it: name, filter, processors, layout,
/// colour, queue, retries, health and the policy for failure.
pub struct Slot {
  name : String
  mut kind : String
  sink : &Sink
  mut filter : Filter?
  chain : Array[&Processor]
  mut layout : &Layout
  mut layout_given : Bool
  mut colour : Bool
  mut alarm_only : Bool
  mut on_fail : OnFail
  mut queue : Queue?
  mut retries : Int32
  priv mut retries_given : Bool
  mut breaker : Breaker
  mut dropped : Int64
  mut suppressed : Int64
  buffered : Array[Record]
  mut buffered_at : Int64
}

///|
/// A slot named `name` writing to `sink`, with the library's own pattern as its
/// layout until one is given.
pub fn Slot::new(sink : &Sink, name~ : String) -> Slot {
  let layout : &Layout = default_layout()
  {
    name,
    kind: "custom",
    sink,
    filter: None,
    chain: [],
    layout,
    layout_given: false,
    colour: false,
    alarm_only: false,
    on_fail: Ignore,
    queue: None,
    retries: 0,
    retries_given: false,
    breaker: Breaker::new(probe_default, 0L),
    dropped: 0L,
    suppressed: 0L,
    buffered: [],
    buffered_at: 0L,
  }
}

///|
fn default_layout() -> Pattern {
  Pattern::parse(Profile::Serlog.pattern()) catch {
    _ => panic()
  }
}

///|
/// Names the kind of sink this is, for a status page.
pub fn Slot::kind(self : Slot, kind : String) -> Slot {
  self.kind = kind
  self
}

///|
fn Slot::note_suppressed(self : Slot) -> Unit {
  self.suppressed = self.suppressed + 1L
}

///|
/// Takes only what `filter` lets through.
pub fn Slot::filter(self : Slot, filter : Filter) -> Slot {
  self.filter = Some(filter)
  self
}

///|
/// Takes only `min` and above.
pub fn Slot::at(self : Slot, min : Level) -> Slot {
  self.filter(Filter::at(min))
}

///|
/// Adds a step that runs for this slot only.
pub fn Slot::process(self : Slot, step : &Processor) -> Slot {
  self.chain.push(step)
  self
}

///|
/// Lays entries out this way instead of the profile's pattern.
pub fn Slot::layout(self : Slot, layout : &Layout) -> Slot {
  self.layout = layout
  self.layout_given = true
  self
}

///|
fn Slot::policy(self : Slot) -> OnFail {
  self.on_fail
}

///|
/// Whether this slot's lines are coloured.
pub fn Slot::coloured(self : Slot, colour : Bool) -> Slot {
  self.colour = colour
  self
}

///|
/// Keeps it off the log route, for alarms only.
pub fn Slot::alarm_only(self : Slot) -> Slot {
  self.alarm_only = true
  self
}

///|
/// What happens when the sink fails.
pub fn Slot::on_fail(self : Slot, on_fail : OnFail) -> Slot {
  self.on_fail = on_fail
  self
}

///|
/// Runs the sink behind `queue`.
pub fn Slot::queue(self : Slot, queue : Queue) -> Slot {
  self.queue = Some(queue)
  self
}

///|
/// Tries a failed write this many more times, without pausing.
pub fn Slot::retries(self : Slot, retries : Int32) -> Slot {
  self.retries = retries
  self.retries_given = true
  self
}

///|
/// First wait before probing a failed sink; it doubles up to five minutes.
pub fn Slot::probe(self : Slot, probe : Int64) -> Slot {
  self.breaker = Breaker::new(probe, 0L)
  self
}

///|
/// The slot's name.
pub fn Slot::name(self : Slot) -> String {
  self.name
}

///|
fn Slot::adopt(self : Slot, layout : &Layout) -> Unit {
  if !self.layout_given {
    self.layout = layout
  }
}

///|
/// Where it stands.
pub fn Slot::status(self : Slot) -> Status {
  {
    name: self.name,
    kind: self.kind,
    health: self.breaker.health(),
    skipped: self.breaker.skipped(),
    dropped: self.dropped,
    suppressed: self.suppressed,
    since: self.breaker.since(),
    error: self.breaker.error(),
  }
}

///|
/// When the current failure began, for the incident an alarm carries.
pub fn Slot::failed_since(self : Slot) -> Int64 {
  self.breaker.failed_since()
}

///|
fn Slot::resting(self : Slot, now : Int64) -> Bool {
  self.breaker.resting(now)
}

///|
fn Slot::wants(
  self : Slot,
  level : Level,
  target : String,
  msg : String,
) -> Bool {
  match self.filter {
    Some(filter) => filter.admits(level, target, msg)
    None => true
  }
}

///|
fn Slot::refine(self : Slot, record : Record, env : Env) -> Record? {
  run_chain(self.chain, record, env)
}

///|
fn Slot::line(self : Slot, record : Record, scene : Scene) -> String {
  self.layout.render(record, scene.coloured(self.colour))
}

///|
fn Slot::send(
  self : Slot,
  record : Record,
  scene : Scene,
  now : Int64,
) -> Report {
  match self.queue {
    None => self.deliver(record, scene, now)
    Some(queue) => {
      if self.buffered.length() >= queue.size {
        match queue.full {
          Drop => {
            self.dropped = self.dropped + 1
            return { fault: None, phase: None, }
          }
          Block => {
            let report = self.flush(scene, now)
            if report.fault is Some(_) {
              return report
            }
          }
        }
      }
      if self.buffered.length() == 0 {
        self.buffered_at = now
      }
      self.buffered.push(record)
      if self.buffered.length() >= queue.batch ||
        now - self.buffered_at >= queue.wait {
        self.flush(scene, now)
      } else {
        { fault: None, phase: None, }
      }
    }
  }
}

///|
fn Slot::flush(self : Slot, scene : Scene, now : Int64) -> Report {
  if self.buffered.length() == 0 {
    return { fault: None, phase: None, }
  }
  if !self.breaker.admit(now) {
    return { fault: None, phase: None, }
  }
  let entries : Array[Entry] = []
  for record in self.buffered {
    entries.push({ record, line: self.line(record, scene), })
  }
  let mut tried = 0
  while true {
    let mut failed = None
    for entry in entries {
      match self.sink.write(entry) {
        Ok(_) => ()
        Err(error) => {
          failed = Some(error)
          break
        }
      }
    }
    match failed {
      None => {
        let phase = self.breaker.pass(now)
        self.buffered.clear()
        return { fault: None, phase, }
      }
      Some(error) =>
        if tried >= self.retry_limit() {
          let phase = self.breaker.fault(
            now,
            error,
            remind_of(self.on_fail),
            tell_of(self.on_fail),
          )
          return { fault: Some({ error, phase, }), phase, }
        } else {
          tried = tried + 1
        }
    }
  }
  { fault: None, phase: None, }
}

///|
fn Slot::deliver(
  self : Slot,
  record : Record,
  scene : Scene,
  now : Int64,
) -> Report {
  if !self.breaker.admit(now) {
    return { fault: None, phase: None, }
  }
  let entry = { record, line: self.line(record, scene), }
  match self.attempt(entry) {
    Ok(_) => {
      let phase = self.breaker.pass(now)
      { fault: None, phase, }
    }
    Err(error) => {
      let phase = self.breaker.fault(
        now,
        error,
        remind_of(self.on_fail),
        tell_of(self.on_fail),
      )
      { fault: Some({ error, phase, }), phase, }
    }
  }
}

///|
fn Slot::retry_limit(self : Slot) -> Int32 {
  if self.retries_given {
    self.retries
  } else if self.queue is Some(_) {
    3
  } else {
    0
  }
}

///|
fn Slot::attempt(self : Slot, entry : Entry) -> Result[Unit, String] {
  let mut tries = 0
  while true {
    match self.sink.write(entry) {
      Ok(_) => return Ok(())
      Err(error) =>
        if tries >= self.retry_limit() {
          return Err(error)
        } else {
          tries = tries + 1
        }
    }
  }
  Ok(())
}

///|
fn remind_of(on_fail : OnFail) -> Int64 {
  match on_fail {
    Alarm(alarm) => alarm.remind()
    _ => 9_000_000_000_000_000_000L
  }
}

///|
fn tell_of(on_fail : OnFail) -> Tell {
  match on_fail {
    Alarm(_) => Report
    _ => Silent
  }
}

///|
fn run_chain(chain : Array[&Processor], record : Record, env : Env) -> Record? {
  let mut current = record
  for step in chain {
    match step.process(current, env) {
      Some(next) => current = next
      None => return None
    }
  }
  Some(current)
}
