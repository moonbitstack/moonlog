// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What a full queue does with a record that arrives.
#derive(Eq, Debug)
pub(all) enum Full {
  Drop
  Block
}

///|
pub extend Full with Eq::{equal, not_equal}

///|
pub extend Full with Debug::{to_repr}

///|
/// A buffer in front of a sink, written in batches.
///
/// Without a runtime to hand, the buffer is drained by the hub: when it holds
/// `batch` records, when `wait` has passed since the first one, or at `flush`.
pub(all) struct Queue {
  size : Int32
  batch : Int32
  wait : Int64
  full : Full
}

///|
/// How many records a queue writes at once when nothing says otherwise.
pub let batch_default : Int32 = 1000

///|
/// One second: how long a queue waits for its batch to fill.
pub let wait_default : Int64 = 1_000_000_000L

///|
/// Five seconds: the first wait before a failed sink is probed again.
pub let probe_default : Int64 = 5_000_000_000L

///|
/// Holds `size` records, written `batch_default` at a time or `wait_default`
/// after the first.
pub fn Queue::new(size~ : Int32) -> Queue {
  { size, batch: batch_default, wait: wait_default, full: Drop, }
}

///|
/// The same queue, written `batch` records at a time.
pub fn Queue::batch(self : Queue, batch : Int32) -> Queue {
  { size: self.size, batch, wait: self.wait, full: self.full, }
}

///|
/// The same queue, flushed at most `wait` nanoseconds after its first record.
pub fn Queue::wait(self : Queue, wait : Int64) -> Queue {
  { size: self.size, batch: self.batch, wait, full: self.full, }
}

///|
/// The same queue, with `full` deciding what an arriving record meets when it
/// is full.
pub fn Queue::full(self : Queue, full : Full) -> Queue {
  { size: self.size, batch: self.batch, wait: self.wait, full, }
}

///|
/// Resolves a base `Queue` against flat overrides using `@moonknob` precedence.
#callsite(autofill(loc))
pub fn Queue::resolve(
  config~ : Queue = Queue::new(size=batch_default * 16),
  size? : Int32,
  batch? : Int32,
  wait? : Int64,
  full? : Full,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[Queue] = Ignore,
  loc~ : SourceLoc,
) -> Queue {
  let names : Array[String] = []
  let next_size = match size {
    Some(v) => {
      names.push("size")
      match wins {
        Extra => v
        Base => config.size
      }
    }
    None => config.size
  }
  let next_batch = match batch {
    Some(v) => {
      names.push("batch")
      match wins {
        Extra => v
        Base => config.batch
      }
    }
    None => config.batch
  }
  let next_wait = match wait {
    Some(v) => {
      names.push("wait")
      match wins {
        Extra => v
        Base => config.wait
      }
    }
    None => config.wait
  }
  let next_full = match full {
    Some(v) => {
      names.push("full")
      match wins {
        Extra => v
        Base => config.full
      }
    }
    None => config.full
  }
  let merged : Queue = {
    size: next_size,
    batch: next_batch,
    wait: next_wait,
    full: next_full,
  }
  clash.settle(
    config,
    merged,
    names,
    "Queue::resolve: config and arguments",
    loc~,
  )
}

///|
/// Declarative options for constructing a `Hub`, resolved via `@moonknob`.
pub(all) struct HubOptions {
  identity : Identity
  profile : Profile
  clock : () -> Int64
  filter : Filter?
}

///|
/// Default `HubOptions` (`Profile::Serlog`, empty identity, zero clock).
pub fn HubOptions::default() -> HubOptions {
  {
    identity: Identity::new(),
    profile: Profile::Serlog,
    clock: fn() { 0L },
    filter: None,
  }
}

///|
/// Resolves a base `HubOptions` against flat overrides using `@moonknob` precedence.
#callsite(autofill(loc))
pub fn HubOptions::resolve(
  config~ : HubOptions = HubOptions::default(),
  identity? : Identity,
  profile? : Profile,
  clock? : () -> Int64,
  filter? : Filter,
  wins~ : @moonknob.Wins = Extra,
  clash~ : @moonknob.OnClash[HubOptions] = Ignore,
  loc~ : SourceLoc,
) -> HubOptions {
  let names : Array[String] = []
  let next_identity = match identity {
    Some(v) => {
      names.push("identity")
      match wins {
        Extra => v
        Base => config.identity
      }
    }
    None => config.identity
  }
  let next_profile = match profile {
    Some(v) => {
      names.push("profile")
      match wins {
        Extra => v
        Base => config.profile
      }
    }
    None => config.profile
  }
  let next_clock = match clock {
    Some(v) => {
      names.push("clock")
      match wins {
        Extra => v
        Base => config.clock
      }
    }
    None => config.clock
  }
  let next_filter = match filter {
    Some(v) => {
      names.push("filter")
      match wins {
        Extra => Some(v)
        Base => config.filter
      }
    }
    None => config.filter
  }
  let merged : HubOptions = {
    identity: next_identity,
    profile: next_profile,
    clock: next_clock,
    filter: next_filter,
  }
  clash.settle(
    config,
    merged,
    names,
    "HubOptions::resolve: config and arguments",
    loc~,
  )
}

///|
/// Builds a `Hub` from resolved `HubOptions`.
pub fn Hub::from_options(options : HubOptions) -> Hub {
  match options.filter {
    Some(filter) =>
      Hub::new(
        identity=options.identity,
        profile=options.profile,
        clock=options.clock,
        filter~,
      )
    None =>
      Hub::new(
        identity=options.identity,
        profile=options.profile,
        clock=options.clock,
      )
  }
}

///|
/// What a slot does when its sink fails.
pub(all) enum OnFail {
  Panic
  Ignore
  Alarm(&Alarm)
}

///|
/// What went wrong on the way to a sink, and whether the failure is one the
/// alarm policy has been told about.
pub(all) struct Fault {
  error : String
  phase : Phase?
}

///|
/// What a delivery did: the failure it met, if any, and the phase an alarm is
/// owed, if any.
pub(all) struct Report {
  fault : Fault?
  phase : Phase?
}

///|
/// A slot's state, for a status page.
pub(all) struct Status {
  name : String
  kind : String
  health : Health
  skipped : Int64
  dropped : Int64
  suppressed : Int64
  since : Int64
  error : String?
}
