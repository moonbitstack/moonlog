// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Hardware-agnostic serial UART byte port contract for embedded and
/// bare-metal logging targets. Implement `write_bytes` for your microcontroller
/// peripheral or ring buffer and hand the port to `UartSink::new`.
pub(open) trait UartPort {
  fn write_bytes(Self, BytesView) -> Result[Unit, String]
  fn flush(Self) -> Result[Unit, String] = _
}

///|
impl UartPort with fn flush(_self) {
  Ok(())
}

///|
/// Line termination sequence appended after each formatted log record.
#derive(Eq, Debug)
pub(all) enum LineEnding {
  /// Unix line feed (`\n`).
  Lf
  /// Standard serial console carriage-return + line-feed (`\r\n`).
  CrLf
}

///|
pub extend LineEnding with Eq::{equal, not_equal}

///|
pub extend LineEnding with Debug::{to_repr}

///|
pub impl Show for LineEnding with fn output(self, logger) {
  match self {
    Lf => logger.write_string("lf")
    CrLf => logger.write_string("crlf")
  }
}

///|
pub extend LineEnding with Show::{to_string, output}

///|
/// Structured log sink writing UTF-8 framed lines over any `UartPort` with
/// optional `max_frame` truncation for fixed-size TX FIFOs.
pub struct UartSink {
  port : &UartPort
  ending : LineEnding
  max_frame : Int32
}

///|
/// Create a UART sink over `port`. `ending` defaults to `CrLf` for serial
/// consoles; `max_frame > 0` caps each transmitted byte frame (including the
/// line terminator).
pub fn UartSink::new(
  port : &UartPort,
  ending~ : LineEnding = CrLf,
  max_frame~ : Int32 = 0,
) -> UartSink {
  { port, ending, max_frame, }
}

///|
/// Flush the underlying UART port.
pub fn UartSink::flush(self : UartSink) -> Result[Unit, String] {
  self.port.flush()
}

///|
/// Encode `entry.line` as UTF-8 with the configured `LineEnding`, clamp to
/// `max_frame` if positive, and transmit over `self.port`.
pub impl @moonlog.Sink for UartSink with fn write(self, entry) {
  let payload = @utf8.encode(entry.line)
  let tail : Bytes = match self.ending {
    Lf => b"\n"
    CrLf => b"\r\n"
  }
  let buf = @buffer.Buffer()
  if self.max_frame > 0 {
    let budget = self.max_frame - tail.length()
    if budget > 0 {
      let take = if payload.length() < budget {
        payload.length()
      } else {
        budget
      }
      buf.write_bytesview(payload[:take])
      buf.write_bytesview(tail[:])
    } else {
      let take = if self.max_frame < tail.length() {
        self.max_frame
      } else {
        tail.length()
      }
      buf.write_bytesview(tail[:take])
    }
  } else {
    buf.write_bytesview(payload[:])
    buf.write_bytesview(tail[:])
  }
  let frame = buf.to_bytes()
  self.port.write_bytes(frame[:])
}

///|
/// Register the `"uart"` sink kind on `registry` bound to `port`, reading
/// optional `"ending"` (`"lf"` | `"crlf"`) and `"max_frame"` keys from config.
pub fn register_uart(registry : @moonlog.Registry, port : &UartPort) -> Unit {
  registry.register_sink("uart", opts => {
    let ending : LineEnding = match opts.get("ending") {
      Some(@moonlog.Str("lf")) => Lf
      Some(@moonlog.Str("crlf")) | None => CrLf
      Some(other) =>
        raise @moonlog.Refused(
          at=0,
          got=other.to_text(),
          want="\"lf\" or \"crlf\"",
        )
    }
    let max_frame : Int32 = match opts.get("max_frame") {
      Some(@moonlog.Int(n)) => n.to_int()
      None => 0
      Some(other) =>
        raise @moonlog.Refused(at=0, got=other.to_text(), want="integer")
    }
    UartSink::new(port, ending~, max_frame~)
  })
}

///|
/// Deterministic in-memory loopback UART port for testing bare-metal sinks,
/// framing limits, and circuit-breaker failover across all four targets.
pub struct LoopbackPort {
  buf : @buffer.Buffer
  mut writes : Int32
  mut flushes : Int32
  fail_after : Int32
}

///|
/// Create a loopback UART port. When `fail_after >= 0`, writes past that
/// count fail with `Err("tx_fifo_full")`.
pub fn LoopbackPort::new(fail_after~ : Int32 = -1) -> LoopbackPort {
  { buf: @buffer.Buffer(), writes: 0, flushes: 0, fail_after, }
}

///|
pub impl UartPort for LoopbackPort with fn write_bytes(self, data) {
  if self.fail_after >= 0 && self.writes >= self.fail_after {
    return Err("tx_fifo_full")
  }
  self.writes += 1
  self.buf.write_bytesview(data)
  Ok(())
}

///|
pub impl UartPort for LoopbackPort with fn flush(self) {
  self.flushes += 1
  Ok(())
}

///|
/// All raw bytes transmitted to this loopback port so far.
pub fn LoopbackPort::bytes(self : LoopbackPort) -> Bytes {
  self.buf.to_bytes()
}

///|
/// Decoded UTF-8 lines transmitted to this loopback port (splitting on `\n`
/// and stripping trailing `\r`).
pub fn LoopbackPort::lines(self : LoopbackPort) -> Array[String] {
  let text = @utf8.decode(self.buf.to_bytes()[:]) catch { _ => "" }
  let out : Array[String] = []
  for raw in text.split("\n") {
    let s = raw.to_owned()
    if s == "" {
      continue
    }
    if s.has_suffix("\r") {
      out.push(s[:s.length() - 1].to_owned())
    } else {
      out.push(s)
    }
  }
  out
}

///|
/// Number of `flush` calls received by this port.
pub fn LoopbackPort::flushes(self : LoopbackPort) -> Int32 {
  self.flushes
}

///|
/// Reset captured bytes and counters.
pub fn LoopbackPort::clear(self : LoopbackPort) -> Unit {
  self.buf.reset()
  self.writes = 0
  self.flushes = 0
}
