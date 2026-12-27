// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// W3C Trace Context identifier triple carried across service boundaries.
#derive(Eq, Debug)
pub(all) struct TraceCtx {
  trace_id : String
  span_id : String
  trace_flags : Int32
}

///|
pub extend TraceCtx with Eq::{equal, not_equal}

///|
pub extend TraceCtx with Debug::{to_repr}

///|
fn is_lower_hex(s : StringView) -> Bool {
  for c in s {
    let ok = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')
    if !ok {
      return false
    }
  }
  true
}

///|
fn all_zero_hex(s : StringView) -> Bool {
  for c in s {
    if c != '0' {
      return false
    }
  }
  true
}

///|
fn parse_hex_byte(s : StringView) -> Int32? {
  if s.length() != 2 || !is_lower_hex(s) {
    return None
  }
  let mut val = 0
  for c in s {
    let d = if c >= '0' && c <= '9' { c.to_int() - 48 } else { c.to_int() - 87 }
    val = val * 16 + d
  }
  Some(val)
}

///|
/// Constructs a validated W3C `TraceCtx`.
pub fn TraceCtx::new(
  trace_id : String,
  span_id : String,
  trace_flags~ : Int32 = 1,
) -> TraceCtx raise Refused {
  if trace_id.length() != 32 ||
    !is_lower_hex(trace_id) ||
    all_zero_hex(trace_id) {
    raise refuse(0, trace_id, "32 lower-case hex digits, not all zeros")
  }
  if span_id.length() != 16 || !is_lower_hex(span_id) || all_zero_hex(span_id) {
    raise refuse(0, span_id, "16 lower-case hex digits, not all zeros")
  }
  if trace_flags < 0 || trace_flags > 255 {
    raise refuse(0, trace_flags.to_string(), "trace flags in 0..255")
  }
  { trace_id, span_id, trace_flags, }
}

///|
/// Whether this context has valid non-zero IDs and byte-range flags.
pub fn TraceCtx::is_valid(self : TraceCtx) -> Bool {
  self.trace_id.length() == 32 &&
  is_lower_hex(self.trace_id) &&
  !all_zero_hex(self.trace_id) &&
  self.span_id.length() == 16 &&
  is_lower_hex(self.span_id) &&
  !all_zero_hex(self.span_id) &&
  self.trace_flags >= 0 &&
  self.trace_flags <= 255
}

///|
/// Whether the sampled bit (`0x01`) is set.
pub fn TraceCtx::sampled(self : TraceCtx) -> Bool {
  (self.trace_flags & 1) != 0
}

///|
/// Derives a child context sharing the same `trace_id` and `trace_flags`.
pub fn TraceCtx::child(
  self : TraceCtx,
  span_id : String,
) -> TraceCtx raise Refused {
  TraceCtx::new(self.trace_id, span_id, trace_flags=self.trace_flags)
}

///|
/// Parses a W3C `traceparent` header (`00-<trace_id>-<span_id>-<flags>`).
pub fn TraceCtx::parse_traceparent(
  header : StringView,
) -> TraceCtx raise Refused {
  let trimmed = header.trim()
  if trimmed.length() != 55 {
    raise refuse(0, trimmed.to_owned(), "55-character W3C traceparent")
  }
  let parts : Array[String] = []
  for part in trimmed.split("-") {
    parts.push(part.to_owned())
  }
  if parts.length() != 4 || parts[0] != "00" {
    raise refuse(0, trimmed.to_owned(), "00-<trace_id>-<span_id>-<flags>")
  }
  let flags = match parse_hex_byte(parts[3]) {
    Some(f) => f
    None => raise refuse(0, parts[3], "2 lower-case hex digits")
  }
  TraceCtx::new(parts[1], parts[2], trace_flags=flags)
}

///|
/// Formats this context as a W3C `traceparent` header value.
pub fn TraceCtx::to_traceparent(self : TraceCtx) -> String {
  let hi = hex_digit((self.trace_flags >> 4) & 0x0f)
  let lo = hex_digit(self.trace_flags & 0x0f)
  let out = StringBuilder()
  out.write_string("00-")
  out.write_string(self.trace_id)
  out.write_char('-')
  out.write_string(self.span_id)
  out.write_char('-')
  out.write_char(hi)
  out.write_char(lo)
  out.to_string()
}

///|
/// Hierarchical execution span carrying timing, parent linkage, and fields.
pub(all) struct Span {
  name : String
  span_id : String
  parent_id : String?
  trace_id : String?
  fields : Array[(String, Value)]
  start_ns : Int64
  mut end_ns : Int64
  mut duration_ns : Int64
}

///|
/// Creates a new open `Span` anchored at `start_ns`.
pub fn Span::new(
  name : String,
  span_id : String,
  start_ns : Int64,
  parent_id? : String,
  trace_id? : String,
  fields~ : Array[(String, Value)] = [],
) -> Span {
  {
    name,
    span_id,
    parent_id,
    trace_id,
    fields: fields.copy(),
    start_ns,
    end_ns: start_ns,
    duration_ns: 0L,
  }
}

///|
/// Closes this span at `end_ns`, computing non-negative `duration_ns`.
pub fn Span::close(self : Span, end_ns : Int64) -> Unit {
  self.end_ns = end_ns
  self.duration_ns = if end_ns >= self.start_ns {
    end_ns - self.start_ns
  } else {
    0L
  }
}

///|
/// Open hook interface for exporting span lifecycles to tracing backends.
pub(open) trait SpanSubscriber {
  fn on_enter(Self, Span) -> Unit
  fn on_exit(Self, Span) -> Unit
}

///|
/// Registers a `SpanSubscriber` to receive span enter/exit events.
pub fn Hub::subscribe_span(self : Hub, sub : &SpanSubscriber) -> Unit {
  self.span_subs.push(sub)
}

///|
fn Hub::next_span_id(self : Hub) -> String {
  let id = self.span_seq
  self.span_seq = self.span_seq + 1L
  let out = StringBuilder()
  for shift in 0..<16 {
    let nibble = ((id >> ((15 - shift) * 4)) & 0x0fL).to_int()
    out.write_char(hex_digit(nibble))
  }
  out.to_string()
}

///|
fn Hub::notify_span_enter(self : Hub, span : Span) -> Unit {
  for sub in self.span_subs {
    sub.on_enter(span)
  }
}

///|
fn Hub::notify_span_exit(self : Hub, span : Span) -> Unit {
  for sub in self.span_subs {
    sub.on_exit(span)
  }
}

///|
/// Binds W3C `TraceCtx` fields (`trace_id`, `span_id`, `trace_flags`) to a logger.
pub fn Logger::with_trace(self : Logger, ctx : TraceCtx) -> Logger {
  self
  .bound("trace_id", Value::of_str(ctx.trace_id))
  .bound("span_id", Value::of_str(ctx.span_id))
  .bound("trace_flags", Value::of_int(ctx.trace_flags))
}

///|
/// Creates a child `Logger` and `Span` inheriting this logger's trace and parent span.
#callsite(autofill(loc))
pub fn Logger::span(
  self : Logger,
  name : String,
  fields~ : Array[(String, Value)] = [],
  loc~ : SourceLoc,
) -> (Logger, Span) {
  ignore(loc)
  let parent_id = match self.field_text("span_id") {
    Some(id) => Some(id)
    None => None
  }
  let trace_id = self.field_text("trace_id")
  let span_id = self.hub.next_span_id()
  let merged = self.fields.copy()
  for pair in fields {
    merged.push(pair)
  }
  let span = Span::new(
    name,
    span_id,
    self.hub.now(),
    parent_id?,
    trace_id?,
    fields=merged,
  )
  let mut child = self
    .with_fields(fields)
    .bound("span_id", Value::of_str(span_id))
  if parent_id is Some(pid) {
    child = child.bound("parent_id", Value::of_str(pid))
  }
  let path = match self.field_text("span") {
    Some(prev) => prev + "/" + name
    None => name
  }
  child = child.bound("span", Value::of_str(path))
  (child, span)
}

///|
fn Logger::field_text(self : Logger, key : String) -> String? {
  let mut found = None
  for (k, v) in self.fields {
    if k == key {
      found = Some(v.to_text())
    }
  }
  found
}

///|
/// Executes `f` inside a lexical `Span`, guaranteeing closure and `duration_ns`
/// recording via `defer` even if `f` raises.
#callsite(autofill(loc))
pub fn[R] Logger::with_span(
  self : Logger,
  name : String,
  fields~ : Array[(String, Value)] = [],
  f : (Logger) -> R raise,
  loc~ : SourceLoc,
) -> R raise {
  let (child, span) = self.span(name, fields~, loc~)
  self.hub.notify_span_enter(span)
  defer {
    span.close(self.hub.now())
    self.hub.notify_span_exit(span)
    child.log(
      trace,
      "span.exit",
      fields=[("duration_ns", Value::of_long(span.duration_ns))],
      loc~,
    )
  }
  f(child)
}

///|
/// Async variant of `Logger::with_span`, guaranteeing closure via `defer`.
#callsite(autofill(loc))
pub async fn[R] Logger::with_span_async(
  self : Logger,
  name : String,
  fields~ : Array[(String, Value)] = [],
  f : async (Logger) -> R,
  loc~ : SourceLoc,
) -> R {
  let (child, span) = self.span(name, fields~, loc~)
  self.hub.notify_span_enter(span)
  defer {
    span.close(self.hub.now())
    self.hub.notify_span_exit(span)
    child.log(
      trace,
      "span.exit",
      fields=[("duration_ns", Value::of_long(span.duration_ns))],
      loc~,
    )
  }
  f(child)
}
