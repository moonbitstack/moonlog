// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct TagLayout {
  prefix : String
}

///|
impl @moonlog.Layout for TagLayout with fn render(self, record, _scene) {
  self.prefix + ":" + record.level.name + ":" + record.msg
}

///|
struct DropSecret {}

///|
impl @moonlog.Processor for DropSecret with fn process(_self, record, _env) {
  if record.msg == "secret" {
    None
  } else {
    Some(record)
  }
}

///|
test "registry supports diy sink, layout, processor, and custom level" {
  let reg = @moonlog.Registry::new()
  let notice : @moonlog.Level = { name: "notice", value: 35, colour: Blue, }
  reg.register_level(notice)
  assert_eq(reg.level("NOTICE").map(fn(l) { l.name }), Some("notice"))

  let lines : Array[String] = []
  reg.register_sink("mem", fn(_opts) {
    @moonlog.Lines::new(fn(line) { lines.push(line) })
  })
  reg.register_layout("tag", fn(opts) {
    let prefix = match opts.get("prefix") {
      Some(Str(s)) => s
      _ => "app"
    }
    ({ prefix, } : TagLayout)
  })
  reg.register_processor("drop_secret", fn(_opts) { DropSecret::{ } })

  let sink = reg.build_sink("mem", Map([]))
  let layout = reg.build_layout(
    "tag",
    Map([("prefix", @moonlog.Value::of_str("svc"))]),
  )
  let proc = reg.build_processor("drop_secret", Map([]))

  let hub = @moonlog.Hub::new(clock=fn() { 0L })
  let _ = hub.add(
    @moonlog.Slot::new(sink, name="mem").layout(layout).process(proc),
  )
  let logger = @moonlog.Logger::new(hub, "auth")
  logger.log(notice, "ready")
  logger.log(notice, "secret")
  assert_eq(lines, ["svc:notice:ready"])
  assert_eq(reg.has_sink("mem"), true)
  assert_eq(reg.has_layout("tag"), true)
  assert_eq(reg.has_processor("drop_secret"), true)
  assert_eq(reg.sink_kinds(), ["mem"])
  assert_eq(reg.layout_kinds(), ["tag"])
  assert_eq(reg.processor_kinds(), ["drop_secret"])
}
