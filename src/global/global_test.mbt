///|
test "global logger writes through set_writer and honours set_level" {
  let lines : Array[String] = []
  let prev = @global.hub().filter()
  defer {
    @global.hub().set_filter(prev)
    @global.set_writer(println)
  }
  @global.set_writer(line => lines.push(line))
  @global.set_level(@moonlog.info)
  @global.debug("ignored")
  assert_eq(lines.length(), 0)
  let lg = @global.logger(target="svc").with_duration(42L)
  lg.info("ready", fields=[("port", @moonlog.Value::of_int(12000))])
  assert_eq(lines.length(), 1)
  assert_true(lines[0].contains("ready"))
  assert_true(lines[0].contains("42"))
  assert_true(lines[0].contains("12000"))
}

///|
test "Level::parse accepts severe and FromJson decodes level strings" {
  let parsed = @moonlog.Level::parse("severe")
  assert_true(parsed == @moonlog.fatal)
  let decoded : @moonlog.Level = @json.from_json(Json::string("warn"))
  assert_true(decoded == @moonlog.warn)
}
