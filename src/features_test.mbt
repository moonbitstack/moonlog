// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct TestSub {
  entered : Array[String]
  exited : Array[(String, Int64)]
}

///|
impl @moonlog.SpanSubscriber for TestSub with fn on_enter(self, span) {
  self.entered.push(span.name)
}

///|
impl @moonlog.SpanSubscriber for TestSub with fn on_exit(self, span) {
  self.exited.push((span.name, span.duration_ns))
}

///|
suberror Boom

///|
test "w3c traceparent valid and invalid vectors" {
  let ctx = @moonlog.TraceCtx::parse_traceparent(
    "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01",
  )
  assert_eq(ctx.trace_id, "4bf92f3577b34da6a3ce929d0e0e4736")
  assert_eq(ctx.span_id, "00f067aa0ba902b7")
  assert_eq(ctx.trace_flags, 1)
  assert_true(ctx.sampled())
  assert_true(ctx.is_valid())
  assert_eq(
    ctx.to_traceparent(),
    "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01",
  )
  let child = ctx.child("1111222233334444")
  assert_eq(child.trace_id, ctx.trace_id)
  assert_eq(child.span_id, "1111222233334444")
  let bad_zero_trace = try {
    ignore(
      @moonlog.TraceCtx::parse_traceparent(
        "00-00000000000000000000000000000000-00f067aa0ba902b7-01",
      ),
    )
    false
  } catch {
    _ => true
  }
  assert_true(bad_zero_trace)
  let bad_zero_span = try {
    ignore(
      @moonlog.TraceCtx::parse_traceparent(
        "00-4bf92f3577b34da6a3ce929d0e0e4736-0000000000000000-01",
      ),
    )
    false
  } catch {
    _ => true
  }
  assert_true(bad_zero_span)
  let bad_ver = try {
    ignore(
      @moonlog.TraceCtx::parse_traceparent(
        "01-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01",
      ),
    )
    false
  } catch {
    _ => true
  }
  assert_true(bad_ver)
}

///|
test "hierarchical with_span closes cleanly on raise" {
  let mut now = 1_000L
  let opts = @moonlog.HubOptions::resolve(
    config=@moonlog.HubOptions::default(),
    clock=fn() {
      now = now + 500L
      now
    },
    filter=@moonlog.Filter::at(@moonlog.trace),
  )
  let hub = @moonlog.Hub::from_options(opts)
  let mem = @moonlog.Memory::new()
  ignore(hub.add(@moonlog.Slot::new(mem, name="mem")))
  let sub = TestSub::{ entered: [], exited: [], }
  hub.subscribe_span(sub)
  let ctx = @moonlog.TraceCtx::new(
    "4bf92f3577b34da6a3ce929d0e0e4736", "00f067aa0ba902b7",
  )
  let log = hub.logger("svc").with_trace(ctx)
  let raised = try {
    log.with_span("outer", fn(outer) raise {
      outer.with_span("inner", fn(inner) raise {
        inner.info("inside")
        raise Boom
      })
    })
    false
  } catch {
    Boom => true
    _ => false
  }
  assert_true(raised)
  assert_eq(sub.entered, ["outer", "inner"])
  assert_eq(sub.exited.length(), 2)
  assert_eq(sub.exited[0].0, "inner")
  assert_eq(sub.exited[1].0, "outer")
  assert_true(sub.exited[0].1 >= 0L)
  assert_true(sub.exited[1].1 >= 0L)
  let recs = mem.records()
  let mut saw_inside = false
  for r in recs {
    if r.msg == "inside" {
      saw_inside = true
      assert_eq(r.field("span").unwrap().to_text(), "outer/inner")
      assert_eq(
        r.field("trace_id").unwrap().to_text(),
        "4bf92f3577b34da6a3ce929d0e0e4736",
      )
    }
  }
  assert_true(saw_inside)
}

///|
test "typed Attr and log_attrs" {
  let hub = @moonlog.Hub::new(filter=@moonlog.Filter::at(@moonlog.info))
  let mem = @moonlog.Memory::new()
  ignore(hub.add(@moonlog.Slot::new(mem, name="mem")))
  let log = hub.logger("api")
  log.log_attrs(@moonlog.info, "req", [
    @moonlog.Attr::str("path", "/v1"),
    @moonlog.Attr::int("status", 200),
    @moonlog.Attr::dur_ms("ms", 12L),
    @moonlog.Attr::bool("ok", true),
    @moonlog.Attr::err("err", "boom", causes=["io"]),
    @moonlog.Attr::any("tag", "v2"),
    @moonlog.Attr::group("meta", [@moonlog.Attr::int("n", 3)]),
  ])
  let r = mem.records()[0]
  assert_eq(r.field("path").unwrap().to_text(), "/v1")
  assert_eq(r.field("status").unwrap().to_text(), "200")
  assert_eq(r.field("ms").unwrap().to_text(), "12")
  assert_eq(r.field("ok").unwrap().to_text(), "true")
  assert_eq(r.field("err").unwrap().to_text(), "boom: io")
  assert_eq(r.field("tag").unwrap().to_text(), "v2")
  assert_eq(r.field("meta").unwrap().to_text(), "{n=3}")
}

///|
test "OtelLogRecord round trip preserves level fields and trace" {
  let id = @moonlog.Identity::of(app="svc", env="prod", instance="n1")
  let rec = @moonlog.Record::of(@moonlog.warn, "http", "slow")
    .stamped(1234567890L)
    .set("trace_id", @moonlog.Value::of_str("4bf92f3577b34da6a3ce929d0e0e4736"))
    .set("span_id", @moonlog.Value::of_str("00f067aa0ba902b7"))
    .set("trace_flags", @moonlog.Value::of_int(1))
    .set("user", @moonlog.Value::of_str("leo"))
  let otel = rec.to_otel(identity=id)
  assert_eq(otel.severity_number, 13)
  assert_eq(otel.severity_text, "WARN")
  assert_eq(otel.trace_id, Some("4bf92f3577b34da6a3ce929d0e0e4736"))
  assert_eq(otel.span_id, Some("00f067aa0ba902b7"))
  assert_eq(otel.flags, 1)
  assert_eq(otel.resource.length(), 3)
  let back = @moonlog.Record::from_otel(otel)
  assert_true(back.level == @moonlog.warn)
  assert_eq(back.target, "http")
  assert_eq(back.msg, "slow")
  assert_eq(back.time, 1234567890L)
  assert_eq(back.field("user").unwrap().to_text(), "leo")
  assert_eq(
    back.field("trace_id").unwrap().to_text(),
    "4bf92f3577b34da6a3ce929d0e0e4736",
  )
}

///|
test "TailSampler silences healthy traces and flushes on error" {
  let sampler = @moonlog.TailSampler::new(trigger=@moonlog.error)
  let env = @moonlog.Env::at(0L)
  let ok_dbg = @moonlog.Record::of(@moonlog.debug, "app", "step1").set(
    "trace_id",
    @moonlog.Value::of_str("ok-trace"),
  )
  assert_true(sampler.process(ok_dbg, env) is None)
  assert_eq(sampler.buffered_count(), 1)
  sampler.finish_trace("ok-trace")
  assert_eq(sampler.buffered_count(), 0)
  assert_eq(sampler.dropped_traces(), 1L)
  let err_d1 = @moonlog.Record::of(@moonlog.debug, "app", "before").set(
    "trace_id",
    @moonlog.Value::of_str("bad-trace"),
  )
  let err_e = @moonlog.Record::of(@moonlog.error, "app", "boom").set(
    "trace_id",
    @moonlog.Value::of_str("bad-trace"),
  )
  assert_true(sampler.process(err_d1, env) is None)
  assert_true(sampler.process(err_e, env) is Some(_))
  let flushed = sampler.drain_flushed()
  assert_eq(flushed.length(), 1)
  assert_eq(flushed[0].msg, "before")
}

///|
test "Queue::resolve uses moonknob precedence" {
  let base = @moonlog.Queue::new(size=64).batch(8)
  let resolved = @moonlog.Queue::resolve(
    config=base,
    size=256,
    full=@moonlog.Full::Block,
  )
  assert_eq(resolved.size, 256)
  assert_eq(resolved.batch, 8)
  assert_eq(resolved.full, @moonlog.Full::Block)
  let base_wins = @moonlog.Queue::resolve(config=base, size=256, wins=Base)
  assert_eq(base_wins.size, 64)
}

///|
test "Redact presets recursive list/map and Sanitise ANSI" {
  assert_true(@moonlog.luhn_valid("4532 0151 1283 0366"))
  assert_true(!@moonlog.luhn_valid("4532 0151 1283 0367"))
  let pii = @moonlog.Redact::preset_pii()
  let rec = @moonlog.Record::of(
    @moonlog.info, "auth", "mail alice@example.com card 4532 0151 1283 0366",
  ).set(
    "nested",
    @moonlog.Value::of_list([
      @moonlog.Value::of_map([
        ("email", @moonlog.Value::of_str("bob@example.com")),
      ]),
    ]),
  )
  let out = pii.process(rec, @moonlog.Env::at(0L)).unwrap()
  assert_true(!out.msg.contains("alice@example.com"))
  assert_true(!out.msg.contains("4532 0151 1283 0366"))
  assert_true(
    !out.field("nested").unwrap().to_text().contains("bob@example.com"),
  )
  let secrets = @moonlog.Redact::preset_secrets()
  let srec = @moonlog.Record::of(
    @moonlog.info, "auth", "Authorization: Bearer abc.def.ghi",
  )
  let sout = secrets.process(srec, @moonlog.Env::at(0L)).unwrap()
  assert_true(!sout.msg.contains("abc.def.ghi"))
  let san = @moonlog.Sanitise::new()
  let dirty = @moonlog.Record::of(
    @moonlog.info, "cli", "ok\r\nINFO fake\u{1b}[31m",
  )
  let clean = san.process(dirty, @moonlog.Env::at(0L)).unwrap()
  assert_true(!clean.msg.contains("\n"))
  assert_true(!clean.msg.contains("\u{1b}"))
  assert_true(clean.msg.contains("\\r\\n"))
  assert_true(clean.msg.contains("\\u{001b}"))
}
