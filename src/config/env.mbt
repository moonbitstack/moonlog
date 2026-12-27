// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn queue_of(at : String, value : Json) -> Queue? raise Refused {
  let table = match as_table(value) {
    Some(table) => table
    None =>
      raise refuse(at, shown(value), "a table with size, batch, wait and full")
  }
  let size = match table.get("size") {
    Some(value) =>
      match as_count(value) {
        Some(n) => n.to_int()
        None => raise refuse(at + ".size", shown(value), "a number")
      }
    None => raise missing(at + ".size", "how many records the queue holds")
  }
  let batch = match table.get("batch") {
    Some(value) =>
      match as_count(value) {
        Some(n) => n.to_int()
        None => raise refuse(at + ".batch", shown(value), "a number")
      }
    None => @moonlog.batch_default
  }
  let wait = match table.get("wait") {
    Some(value) =>
      match as_text(value) {
        Some(text) => parse_span(at + ".wait", text)
        None => raise refuse(at + ".wait", shown(value), "a span such as 1s")
      }
    None => @moonlog.wait_default
  }
  let full = match table.get("full") {
    Some(value) => {
      let name = match as_text(value) {
        Some(name) => name
        None => raise refuse(at + ".full", shown(value), "drop or block")
      }
      match name {
        "drop" => @moonlog.Full::Drop
        "block" => @moonlog.Full::Block
        _ => raise refuse(at + ".full", "`" + name + "`", "drop or block")
      }
    }
    None => @moonlog.Full::Drop
  }
  Some({ size, batch, wait, full, })
}

///|
fn alarm_of(value : Json, lookup : (String) -> String?) -> Alarm raise Refused {
  let at = "alarm"
  let table = match as_table(value) {
    Some(table) => table
    None =>
      raise refuse(at, shown(value), "a table with tiers, remind and fallback")
  }
  let tiers : Array[Array[String]] = []
  match table.get("tiers") {
    Some(value) =>
      match as_list(value) {
        Some(rows) =>
          for row in rows {
            let names : Array[String] = []
            match as_list(row) {
              Some(items) =>
                for item in items {
                  match as_text(item) {
                    Some(name) => names.push(name)
                    None =>
                      raise refuse(
                        at + ".tiers",
                        shown(item),
                        "a tier of slot names",
                      )
                  }
                }
              None =>
                raise refuse(at + ".tiers", shown(row), "a tier of slot names")
            }
            tiers.push(names)
          }
        None => raise refuse(at + ".tiers", shown(value), "a list of tiers")
      }
    None => raise missing(at + ".tiers", "the sinks an alarm walks")
  }
  let remind = match table.get("remind") {
    Some(value) =>
      match as_text(value) {
        Some(text) => parse_span(at + ".remind", text)
        None => raise refuse(at + ".remind", shown(value), "a span such as 30m")
      }
    None => remind_default
  }
  let wanted = match table.get("fallback") {
    Some(value) => Some(value)
    None => table.get("on_fail")
  }
  let fallback = match wanted {
    Some(value) => {
      let name = substitute(at + ".fallback", value, lookup)
      match name {
        "ignore" => @moonlog.Fallback::Ignore
        "panic" => @moonlog.Fallback::Panic
        _ => raise refuse(at + ".fallback", "`" + name + "`", "ignore or panic")
      }
    }
    None => @moonlog.Fallback::Ignore
  }
  { tiers, remind, fallback, }
}

///|
fn substituted(
  at : String,
  value : Json,
  lookup : (String) -> String?,
) -> Json raise Refused {
  match value {
    String(_) => Json::string(substitute(at, value, lookup))
    Array(items) => {
      let out : Array[Json] = []
      for item in items {
        out.push(substituted(at, item, lookup))
      }
      Json::array(out)
    }
    Object(entries) => {
      let out : Map[String, Json] = Map([])
      for key, item in entries {
        out[key] = substituted(at + "." + key, item, lookup)
      }
      Json::object(out)
    }
    _ => value
  }
}

///|
fn named(name : String) -> String {
  let out = StringBuilder()
  out.write_char('$')
  out.write_char('{')
  out.write_string(name)
  out.write_char('}')
  out.to_string()
}

///|
fn substitute(
  at : String,
  value : Json,
  lookup : (String) -> String?,
) -> String raise Refused {
  let text = match as_text(value) {
    Some(text) => text
    None => raise refuse(at, shown(value), "a string")
  }
  let out = StringBuilder()
  let chars = text.to_array()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '$' && i + 1 < chars.length() && chars[i + 1] == '{' {
      let mut end = i + 2
      while end < chars.length() && chars[end] != '}' {
        end = end + 1
      }
      if end >= chars.length() {
        raise refuse(at, text, "a name opened with a brace and never closed")
      }
      let name = text[i + 2:end].to_owned()
      match lookup(name) {
        Some(replacement) => out.write_string(replacement)
        None => raise refuse(at, named(name), "a name the environment has")
      }
      i = end + 1
    } else {
      out.write_char(chars[i])
      i = i + 1
    }
  }
  out.to_string()
}

///|
/// The document this configuration is written as.
pub fn Config::to_json(self : Config) -> Json {
  let root : Map[String, Json] = Map([])
  root["profile"] = Json::string(self.profile.name().to_owned())
  if self.filter != "" {
    root["filter"] = Json::string(self.filter)
  }
  if self.app != "" {
    root["app"] = Json::string(self.app)
  }
  if self.env != "" {
    root["env"] = Json::string(self.env)
  }
  if self.instance != "" {
    root["instance"] = Json::string(self.instance)
  }
  if self.levels.length() > 0 {
    let levels : Map[String, Json] = Map([])
    for level in self.levels {
      let body : Map[String, Json] = Map([])
      body["value"] = Json::number(level.value.to_double())
      body["colour"] = Json::string(level.colour.name().to_owned())
      levels[level.name] = Json::object(body)
    }
    root["levels"] = Json::object(levels)
  }
  if self.process.length() > 0 {
    root["process"] = Json::array(self.process)
  }
  match self.watch {
    Some(span) => root["watch"] = Json::string(nanos_as_span(span))
    None => ()
  }
  match self.filter_env {
    Some(name) => root["filter_env"] = Json::string(name)
    None => ()
  }
  if self.alarms.length() > 0 {
    let alarms : Map[String, Json] = Map([])
    for pair in self.alarms {
      alarms[pair.0] = alarm_json(pair.1)
    }
    root["alarms"] = Json::object(alarms)
  }
  let slots : Map[String, Json] = Map([])
  for slot in self.slots {
    let body : Map[String, Json] = Map([])
    body["kind"] = Json::string(slot.kind)
    match slot.filter {
      Some(filter) => body["filter"] = Json::string(filter)
      None => ()
    }
    match slot.layout {
      Some(layout) => body["layout"] = Json::string(layout)
      None => ()
    }
    match slot.colour {
      Some(colour) => body["colour"] = Json::boolean(colour)
      None => ()
    }
    match slot.retries {
      Some(retries) => body["retries"] = Json::number(retries.to_double())
      None => ()
    }
    match slot.probe {
      Some(probe) => body["probe"] = Json::string(nanos_as_span(probe))
      None => ()
    }
    if slot.process.length() > 0 {
      body["process"] = Json::array(slot.process)
    }
    match slot.on_fail {
      Some(name) => body["on_fail"] = Json::string(name)
      None => ()
    }
    if slot.alarm_only {
      body["alarm_only"] = Json::boolean(true)
    }
    match slot.queue {
      Some(queue) => {
        let held : Map[String, Json] = Map([])
        held["size"] = Json::number(queue.size.to_double())
        held["batch"] = Json::number(queue.batch.to_double())
        held["wait"] = Json::string(nanos_as_span(queue.wait))
        held["full"] = Json::string(
          match queue.full {
            @moonlog.Full::Drop => "drop"
            @moonlog.Full::Block => "block"
          },
        )
        body["queue"] = Json::object(held)
      }
      None => ()
    }
    for key, value in slot.settings {
      body[key] = value
    }
    slots[slot.name] = Json::object(body)
  }
  root["slots"] = Json::object(slots)
  match self.alarm {
    Some(alarm) => root["alarm"] = alarm_json(alarm)
    None => ()
  }
  Json::object(root)
}

///|
fn alarm_json(alarm : Alarm) -> Json {
  let body : Map[String, Json] = Map([])
  let tiers : Array[Json] = []
  for tier in alarm.tiers {
    let names : Array[Json] = []
    for name in tier {
      names.push(Json::string(name))
    }
    tiers.push(Json::array(names))
  }
  body["tiers"] = Json::array(tiers)
  body["remind"] = Json::string(nanos_as_span(alarm.remind))
  body["on_fail"] = Json::string(
    match alarm.fallback {
      @moonlog.Fallback::Ignore => "ignore"
      @moonlog.Fallback::Panic => "panic"
    },
  )
  Json::object(body)
}

///|
/// Writes the configuration as a document in the chosen format.
pub fn Config::dump(self : Config, format~ : Format = Format::Yaml) -> String {
  format.write(self.to_json())
}

///|
/// A span in the shortest form that reads back as the same number of
/// nanoseconds.
pub fn nanos_as_span(nanos : Int64) -> String {
  if nanos == 0L {
    return "0s"
  }
  for
    pair in [
      (604_800_000_000_000L, "w"),
      (86_400_000_000_000L, "d"),
      (3_600_000_000_000L, "h"),
      (60_000_000_000L, "m"),
      (1_000_000_000L, "s"),
      (1_000_000L, "ms"),
      (1_000L, "us"),
    ] {
    if nanos % pair.0 == 0L {
      return (nanos / pair.0).to_string() + pair.1
    }
  }
  nanos.to_string() + "ns"
}
