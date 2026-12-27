// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn alarms_of(
  value : Json,
  lookup : (String) -> String?,
) -> Array[(String, Alarm)] raise Refused {
  let table = match as_table(value) {
    Some(table) => table
    None => raise refuse("alarms", shown(value), "a table of named alarms")
  }
  let alarms : Array[(String, Alarm)] = []
  for name, body in table {
    if name == "panic" || name == "ignore" {
      raise refuse(
        "alarms." + name,
        "`" + name + "`",
        "a name that is not a fallback",
      )
    }
    let fields = match as_table(body) {
      Some(fields) => fields
      None => raise refuse("alarms." + name, shown(body), "a table")
    }
    for key, _ in fields {
      if key != "kind" && key != "tiers" && key != "on_fail" && key != "remind" {
        raise refuse(
          "alarms." + name + "." + key,
          "a key",
          "kind, tiers, on_fail or remind",
        )
      }
    }
    match fields.get("kind") {
      Some(kind) =>
        match as_text(kind) {
          Some(kind) =>
            if kind != "tiers" {
              raise refuse(
                "alarms." + name + ".kind",
                "`" + kind + "`",
                "tiers",
              )
            }
          None =>
            raise refuse("alarms." + name + ".kind", shown(kind), "a string")
        }
      None => ()
    }
    let translated : Map[String, Json] = Map([])
    for key, value in fields {
      match key {
        "on_fail" => translated["fallback"] = value
        _ => translated[key] = value
      }
    }
    alarms.push((name, alarm_of(Json::object(translated), lookup)))
  }
  alarms
}

///|
fn spec_sinks(
  value : Json,
  levels : Array[@moonlog.Level],
  lookup : (String) -> String?,
  kinds : Array[Kind],
  registry? : @moonlog.Registry,
) -> Array[Slot] raise Refused {
  let items = match as_list(value) {
    Some(items) => items
    None => raise refuse("sinks", shown(value), "a list of sinks")
  }
  let seen : Array[String] = []
  let counts : Map[String, Int32] = Map([])
  let slots : Array[Slot] = []
  for index, item in items {
    let at = "sinks." + index.to_string()
    let fields = match as_table(item) {
      Some(fields) => fields
      None => raise refuse(at, shown(item), "a table with a kind")
    }
    let kind = match fields.get("kind") {
      Some(value) => word(at + ".kind", value)
      None => raise missing(at + ".kind", "the kind of sink this is")
    }
    let name = match fields.get("name") {
      Some(value) => word(at + ".name", value)
      None => {
        let mut number = match counts.get(kind) {
          Some(count) => count
          None => 0
        }
        let mut chosen = ""
        while chosen == "" {
          number = number + 1
          let candidate = kind + "-" + number.to_string()
          if !seen.contains(candidate) {
            chosen = candidate
          }
        }
        counts[kind] = number
        chosen
      }
    }
    if name == "*" {
      raise refuse(at + ".name", "`*`", "a name no other sink has")
    }
    if seen.contains(name) {
      raise refuse(at + ".name", "`" + name + "`", "a name no other sink has")
    }
    seen.push(name)
    let translated = spec_sink_table(at, kind, fields)
    let slot = slot_of(name, translated, lookup, kinds, at~, levels~, registry?)
    match slot.filter {
      Some(spec) =>
        for level in levels {
          if spec == level.name {
            slot.filter = Some(level.value.to_string())
          }
        }
      None => ()
    }
    match fields.get("on_fail") {
      Some(value) => slot.on_fail = Some(word(at + ".on_fail", value))
      None => ()
    }
    match fields.get("alarm_only") {
      Some(value) =>
        match as_flag(value) {
          Some(flag) => slot.alarm_only = flag
          None =>
            raise refuse(at + ".alarm_only", shown(value), "true or false")
        }
      None => ()
    }
    slots.push(slot)
  }
  slots
}

///|
fn spec_sink_table(
  at : String,
  kind : String,
  fields : Map[String, Json],
) -> Json raise Refused {
  let out : Map[String, Json] = Map([])
  let mut format = None
  let mut pattern = None
  let mut schema = None
  for key, value in fields {
    match key {
      "name" | "on_fail" | "alarm_only" | "kind" => ()
      "gzip" => out["compress"] = value
      "user" => out["username"] = value
      "pass" => out["password"] = value
      "rotate" => {
        let name = word(at + ".rotate", value)
        let span = match name {
          "minute" => 60_000_000_000L
          "hour" => 3_600_000_000_000L
          "day" => 86_400_000_000_000L
          "week" => 604_800_000_000_000L
          _ =>
            raise refuse(
              at + ".rotate",
              "`" + name + "`",
              "minute, hour, day or week",
            )
        }
        out["every"] = Json::string(nanos_as_span(span))
      }
      "format" => format = Some(word(at + ".format", value))
      "pattern" => pattern = Some(word(at + ".pattern", value))
      "schema" => schema = Some(word(at + ".schema", value))
      "colours" =>
        raise refuse(
          at + ".colours",
          "a table",
          "one colour for every level; this package colours a whole slot",
        )
      "keys" | "nest" =>
        raise refuse(
          at + "." + key,
          "a key",
          "a layout this package cannot name: `format`, `pattern` or `schema`",
        )
      "connect" =>
        raise refuse(
          at + ".connect",
          "a start-up check",
          "a check this package does not run: a sink starts on its first write",
        )
      "roll_name" | "reopen" | "flush_every" =>
        raise refuse(
          at + "." + key,
          "a key",
          "a file setting this package does not read yet",
        )
      "perms" =>
        match as_text(value) {
          Some(text) => {
            let digits = if text.has_prefix("0o") {
              text[2:].to_owned()
            } else if text.has_prefix("0") {
              text[1:].to_owned()
            } else {
              text
            }
            let mut mode = 0
            for digit in digits.to_array() {
              if digit < '0' || digit > '7' {
                raise refuse(
                  at + ".perms",
                  "`" + text + "`",
                  "a file mode written in octal, such as 0640",
                )
              }
              mode = mode * 8 + (digit.to_int() - '0'.to_int())
            }
            out["perms"] = Json::number(mode.to_double())
          }
          None => out[key] = value
        }
      _ => out[key] = value
    }
  }
  out["kind"] = Json::string(kind)
  let layout = match format {
    Some("logfmt") => Some("logfmt")
    Some("pretty") => Some("pretty")
    Some("json") =>
      match schema {
        Some(schema) => Some("json:" + schema)
        None => Some("json")
      }
    Some("text") | None =>
      match (pattern, schema) {
        (Some(pattern), _) => Some(pattern)
        (None, Some(schema)) => Some("json:" + schema)
        (None, None) => None
      }
    Some(name) =>
      raise refuse(
        at + ".format",
        "`" + name + "`",
        "text, logfmt, json or pretty",
      )
  }
  match layout {
    Some(layout) => out["layout"] = Json::string(layout)
    None => ()
  }
  Json::object(out)
}
