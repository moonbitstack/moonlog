// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// OpenTelemetry Logs Data Model v1.3+ structured log record.
pub(all) struct OtelLogRecord {
  timestamp_ns : Int64
  observed_timestamp_ns : Int64
  severity_number : Int32
  severity_text : String
  body : Value
  attributes : Array[(String, Value)]
  resource : Array[(String, Value)]
  scope : String
  trace_id : String?
  span_id : String?
  flags : Int32
}

///|
fn level_from_otel(num : Int32, text : String) -> Level {
  let base = if num <= 4 {
    trace
  } else if num <= 8 {
    debug
  } else if num <= 12 {
    info
  } else if num <= 16 {
    warn
  } else if num <= 20 {
    error
  } else {
    fatal
  }
  if text.length() > 0 {
    base.named(text.to_lower())
  } else {
    base
  }
}

///|
/// Projects a `Record` losslessly into an `OtelLogRecord`.
pub fn Record::to_otel(
  self : Record,
  identity~ : Identity = Identity::new(),
  scope~ : String = "",
) -> OtelLogRecord {
  let attrs : Array[(String, Value)] = []
  let mut trace_id : String? = None
  let mut span_id : String? = None
  let mut flags = 0
  for (k, v) in self.fields {
    if k == "trace_id" {
      trace_id = Some(v.to_text())
    } else if k == "span_id" {
      span_id = Some(v.to_text())
    } else if k == "trace_flags" {
      match v {
        Int(n) => flags = n.to_int()
        _ => ()
      }
    } else {
      attrs.push((k, v))
    }
  }
  let resource : Array[(String, Value)] = []
  if identity.app.length() > 0 {
    resource.push(("service.name", Value::of_str(identity.app)))
  }
  if identity.env.length() > 0 {
    resource.push(("deployment.environment", Value::of_str(identity.env)))
  }
  if identity.instance.length() > 0 {
    resource.push(("service.instance.id", Value::of_str(identity.instance)))
  }
  let resolved_scope = if scope.length() > 0 { scope } else { self.target }
  {
    timestamp_ns: self.time,
    observed_timestamp_ns: self.time,
    severity_number: self.level.otel(),
    severity_text: self.level.name().to_upper(),
    body: Value::of_str(self.msg),
    attributes: attrs,
    resource,
    scope: resolved_scope,
    trace_id,
    span_id,
    flags,
  }
}

///|
/// Reconstructs a `Record` from an `OtelLogRecord`.
pub fn OtelLogRecord::to_record(self : OtelLogRecord) -> Record {
  let level = level_from_otel(self.severity_number, self.severity_text)
  let mut rec = Record::of(level, self.scope, self.body.to_text()).stamped(
    self.timestamp_ns,
  )
  for (k, v) in self.attributes {
    rec = rec.set(k, v)
  }
  match self.trace_id {
    Some(id) => rec = rec.set("trace_id", Value::of_str(id))
    None => ()
  }
  match self.span_id {
    Some(id) => rec = rec.set("span_id", Value::of_str(id))
    None => ()
  }
  if self.flags != 0 {
    rec = rec.set("trace_flags", Value::of_int(self.flags))
  }
  rec
}

///|
/// Constructs a `Record` from an `OtelLogRecord`.
pub fn Record::from_otel(otel : OtelLogRecord) -> Record {
  otel.to_record()
}

///|
/// Head + error/slow-triggered tail sampler implementing `Processor`.
///
/// Records below `trigger` sharing a `trace_id` are silently held in a bounded
/// buffer. When a record at or above `trigger` (or with `duration_ns >= slow_ns`)
/// arrives for that `trace_id`, the entire buffered trace is released.
pub struct TailSampler {
  trigger : Level
  max_per_trace : Int32
  max_traces : Int32
  slow_ns : Int64
  buffers : Map[String, Array[Record]]
  order : Array[String]
  released : Map[String, Bool]
  mut emitted : Array[Record]
  mut dropped_traces : Int64
}

///|
/// Creates a `TailSampler` triggering on `error` (or `slow_ns` if > 0).
pub fn TailSampler::new(
  trigger~ : Level = error,
  max_per_trace~ : Int32 = 128,
  max_traces~ : Int32 = 256,
  slow_ns~ : Int64 = 0L,
) -> TailSampler {
  {
    trigger,
    max_per_trace: if max_per_trace < 1 {
      1
    } else {
      max_per_trace
    },
    max_traces: if max_traces < 1 {
      1
    } else {
      max_traces
    },
    slow_ns,
    buffers: Map([]),
    order: [],
    released: Map([]),
    emitted: [],
    dropped_traces: 0L,
  }
}

///|
/// Number of traces evicted without error trigger.
pub fn TailSampler::dropped_traces(self : TailSampler) -> Int64 {
  self.dropped_traces
}

///|
/// Number of records currently buffered across active traces.
pub fn TailSampler::buffered_count(self : TailSampler) -> Int32 {
  let mut total = 0
  for _, list in self.buffers {
    total = total + list.length()
  }
  total
}

///|
/// Drains records flushed by error/slow triggers since the previous call.
pub fn TailSampler::drain_flushed(self : TailSampler) -> Array[Record] {
  let out = self.emitted
  self.emitted = []
  out
}

///|
/// Ends a trace, discarding any buffered records if it never triggered.
pub fn TailSampler::finish_trace(self : TailSampler, trace_id : String) -> Unit {
  if self.buffers.contains(trace_id) {
    self.buffers.remove(trace_id)
    self.dropped_traces = self.dropped_traces + 1L
  }
  self.released.remove(trace_id)
}

///|
fn TailSampler::is_slow(self : TailSampler, record : Record) -> Bool {
  if self.slow_ns <= 0L {
    return false
  }
  match record.field("duration_ns") {
    Some(Int(ns)) => ns >= self.slow_ns
    _ => false
  }
}

///|
fn TailSampler::evict_oldest(self : TailSampler) -> Unit {
  while self.buffers.length() >= self.max_traces && self.order.length() > 0 {
    let oldest = self.order[0]
    let next : Array[String] = []
    for i in 1..<self.order.length() {
      next.push(self.order[i])
    }
    self.order.clear()
    for item in next {
      self.order.push(item)
    }
    if self.buffers.contains(oldest) {
      self.buffers.remove(oldest)
      self.dropped_traces = self.dropped_traces + 1L
    }
  }
}

///|
pub impl Processor for TailSampler with fn process(self, record, _env) {
  let tid = match record.field("trace_id") {
    Some(v) => v.to_text()
    None => return Some(record)
  }
  let should_trigger = record.level.at_least(self.trigger) ||
    self.is_slow(record)
  if self.released.contains(tid) {
    return Some(record)
  }
  if should_trigger {
    self.released[tid] = true
    match self.buffers.get(tid) {
      Some(prev) => {
        for r in prev {
          self.emitted.push(r)
        }
        self.buffers.remove(tid)
      }
      None => ()
    }
    return Some(record)
  }
  let buf = match self.buffers.get(tid) {
    Some(existing) => existing
    None => {
      self.evict_oldest()
      let fresh : Array[Record] = []
      self.buffers[tid] = fresh
      self.order.push(tid)
      fresh
    }
  }
  if buf.length() >= self.max_per_trace {
    let kept : Array[Record] = []
    for i in 1..<buf.length() {
      kept.push(buf[i])
    }
    buf.clear()
    for item in kept {
      buf.push(item)
    }
  }
  buf.push(record)
  None
}

///|
pub extend TailSampler with Processor::{process}
