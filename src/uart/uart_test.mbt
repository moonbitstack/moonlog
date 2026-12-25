// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "UartSink frames CrLf, Lf, and bounded max_frame over LoopbackPort" {
  let port = @uart.LoopbackPort::new()
  let sink = @uart.UartSink::new(port)
  let rec = @moonlog.Record::of(@moonlog.info, "boot", "ready")
  assert_eq(@moonlog.Sink::write(sink, { record: rec, line: "hello", }), Ok(()))
  assert_eq(port.bytes(), b"hello\r\n")
  assert_eq(port.lines(), ["hello"])
  assert_eq(sink.flush(), Ok(()))
  assert_eq(port.flushes(), 1)

  port.clear()
  let bounded = @uart.UartSink::new(port, ending=Lf, max_frame=6)
  assert_eq(
    @moonlog.Sink::write(bounded, { record: rec, line: "0123456789", }),
    Ok(()),
  )
  assert_eq(port.bytes(), b"01234\n")
}

///|
test "UartSink integrates with Hub circuit breaker and Registry" {
  let port = @uart.LoopbackPort::new(fail_after=1)
  let reg = @moonlog.Registry::new()
  @uart.register_uart(reg, port)
  assert_true(reg.has_sink("uart"))

  let sink = reg.build_sink(
    "uart",
    Map([("ending", @moonlog.Value::of_str("crlf"))]),
  )
  let hub = @moonlog.Hub::new()
  let _ = hub.add(@moonlog.Slot::new(sink, name="serial").retries(0))
  let log = hub.logger("mcu")
  log.info("first")
  log.info("second")
  assert_eq(port.lines().length(), 1)
  assert_true(hub.resting("serial"))
}
