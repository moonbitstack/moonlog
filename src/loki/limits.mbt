// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// How much a Loki sink holds while it waits for its next push, and how much
/// goes in one request.
pub(all) struct Limits {
  capacity : Int32
  batch : Int32
  timeout : Int32
}

///|
/// Eight thousand entries, a thousand per request, ten-second timeout.
pub fn Limits::new(
  capacity~ : Int32 = 8_192,
  batch~ : Int32 = 1_000,
  timeout~ : Int32 = 10,
) -> Limits {
  { capacity, batch, timeout, }
}

///|
/// The same limits, holding a different number of entries.
pub fn Limits::capacity(self : Limits, capacity : Int32) -> Limits {
  { capacity, batch: self.batch, timeout: self.timeout, }
}

///|
/// The same limits, pushing a different number of entries at a time.
pub fn Limits::batch(self : Limits, batch : Int32) -> Limits {
  { capacity: self.capacity, batch, timeout: self.timeout, }
}

///|
/// The same limits, waiting a different number of seconds for an answer.
pub fn Limits::timeout(self : Limits, timeout : Int32) -> Limits {
  { capacity: self.capacity, batch: self.batch, timeout, }
}

///|
/// Resolves base `Limits` against flat overrides using `@moonknob` precedence.
#callsite(autofill(loc))
pub fn Limits::resolve(
  config~ : Limits = Limits::new(),
  capacity? : Int32,
  batch? : Int32,
  timeout? : Int32,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[Limits] = Ignore,
  loc~ : SourceLoc,
) -> Limits {
  let names : Array[String] = []
  let pick = fn(name : String, base_v : Int32, over : Int32?) -> Int32 {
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
  let merged : Limits = {
    capacity: pick("capacity", config.capacity, capacity),
    batch: pick("batch", config.batch, batch),
    timeout: pick("timeout", config.timeout, timeout),
  }
  clash.settle(
    config,
    merged,
    names,
    "Limits::resolve: config and arguments",
    loc~,
  )
}
