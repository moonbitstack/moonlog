// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn profile_of(at : String, value : Json) -> @moonlog.Profile raise Refused {
  let name = match as_text(value) {
    Some(name) => name
    None => raise refuse(at, shown(value), "a profile name")
  }
  @moonlog.Profile::parse(name) catch {
    _ => raise refuse(at, "`" + name + "`", "one of the seven profiles")
  }
}

///|
fn slots_of(
  value : Json,
  lookup : (String) -> String?,
  kinds : Array[Kind],
  registry? : @moonlog.Registry,
) -> Array[Slot] raise Refused {
  let table = match as_table(value) {
    Some(table) => table
    None => raise refuse("slots", shown(value), "a table of slots")
  }
  let slots : Array[Slot] = []
  for name, body in table {
    slots.push(slot_of(name, body, lookup, kinds, registry?))
  }
  slots
}

///|
fn slot_of(
  name : String,
  body : Json,
  lookup : (String) -> String?,
  kinds : Array[Kind],
  at? : String,
  levels? : Array[@moonlog.Level],
  registry? : @moonlog.Registry,
) -> Slot raise Refused {
  let at = at.unwrap_or("slots." + name)
  let levels = levels.unwrap_or([])
  let table = match as_table(body) {
    Some(table) => table
    None => raise refuse(at, shown(body), "a table")
  }
  let kind = match table.get("kind") {
    Some(value) =>
      match as_text(value) {
        Some(kind) => kind
        None => raise refuse(at + ".kind", shown(value), "a string")
      }
    None => raise missing(at + ".kind", "the kind of sink this is")
  }
  let (known, open_keys) = match settings_of(kind) {
    Some(known) => (known, false)
    None =>
      match own(kinds, kind) {
        Some(mine) =>
          if mine.keys.contains("*") {
            ([], true)
          } else {
            (loose(mine), false)
          }
        None =>
          raise refuse(
            at + ".kind",
            "`" + kind + "`",
            "console, file, loki, mail, memory or discard" +
            kinds.fold(init="", (names, k) => names + ", " + k.name),
          )
      }
  }
  let settings = Map([])
  for key, value in table {
    let setting = match setting_of(known, key) {
      Some(setting) => Some(setting)
      None =>
        match setting_of(common, key) {
          Some(setting) => Some(setting)
          None => if open_keys { Some(Setting::Any) } else { None }
        }
    }
    if key == "queue" || key == "process" {
      continue
    }
    match setting {
      Some(setting) => shaped(setting, value, at + "." + key)
      None =>
        raise refuse(
          at + "." + key,
          "a key",
          "one of " + names_of(known) + ", or one every slot has",
        )
    }
    if key != "kind" &&
      key != "filter" &&
      key != "level" &&
      key != "layout" &&
      key != "colour" &&
      key != "retries" &&
      key != "probe" &&
      key != "queue" &&
      key != "batch" &&
      key != "wait" &&
      key != "full" &&
      key != "process" &&
      key != "on_fail" &&
      key != "alarm_only" {
      settings[key] = substituted(at + "." + key, value, lookup)
    }
  }
  if table.get("filter") is Some(_) && table.get("level") is Some(_) {
    raise refuse(
      at + ".filter",
      "a key beside `level`",
      "`level` or `filter`, not both",
    )
  }
  let filter = match table.get("filter") {
    Some(value) =>
      Some(levels_named(substitute(at + ".filter", value, lookup), levels))
    None =>
      match table.get("level") {
        Some(value) =>
          Some(levels_named(substitute(at + ".level", value, lookup), levels))
        None => None
      }
  }
  let layout = match table.get("layout") {
    Some(value) => Some(substitute(at + ".layout", value, lookup))
    None => None
  }
  let (chain, process) = match table.get("process") {
    Some(value) => {
      let items = match as_list(value) {
        Some(items) => items
        None => raise refuse(at + ".process", shown(value), "a list of steps")
      }
      let chain = chain_of(at + ".process", value, levels, registry?)
      let written : Array[Json] = []
      for item in items {
        written.push(item)
      }
      (chain, written)
    }
    None => {
      let none : Array[&@moonlog.Processor] = []
      let empty : Array[Json] = []
      (none, empty)
    }
  }
  {
    name,
    kind,
    filter,
    layout,
    colour: parse_slot_colour(at, table),
    retries: match table.get("retries") {
      Some(value) =>
        match as_count(value) {
          Some(n) => Some(n.to_int())
          None => None
        }
      None => None
    },
    probe: match table.get("probe") {
      Some(value) =>
        match as_text(value) {
          Some(text) =>
            Some(parse_span(at + ".probe", text)) catch {
              _ => None
            }
          None => None
        }
      None => None
    },
    queue: queue_at(at, table),
    chain,
    process,
    on_fail: match table.get("on_fail") {
      Some(value) => Some(substitute(at + ".on_fail", value, lookup))
      None => None
    },
    alarm_only: match table.get("alarm_only") {
      Some(value) =>
        match as_flag(value) {
          Some(flag) => flag
          None => false
        }
      None => false
    },
    settings,
  }
}

///|
fn parse_slot_colour(
  at : String,
  table : Map[String, Json],
) -> Bool? raise Refused {
  match table.get("colour") {
    Some(value) =>
      match as_flag(value) {
        Some(flag) => Some(flag)
        None =>
          match as_text(value) {
            Some("always") => Some(true)
            Some("never") => Some(false)
            Some("auto") => None
            _ =>
              raise refuse(
                at + ".colour",
                shown(value),
                "auto, always or never",
              )
          }
      }
    None => None
  }
}

///|
fn queue_at(at : String, table : Map[String, Json]) -> Queue? raise Refused {
  let flat = table.get("batch") is Some(_) ||
    table.get("wait") is Some(_) ||
    table.get("full") is Some(_)
  match table.get("queue") {
    Some(value) =>
      match as_count(value) {
        Some(number) => {
          if number < 0.0 {
            raise refuse(
              at + ".queue",
              shown(value),
              "a number of records, or 0",
            )
          }
          let size = number.to_int()
          if size == 0 {
            if flat {
              raise refuse(
                at + ".batch",
                "a key beside `queue: 0`",
                "a queue, or none: `queue: 0` writes directly",
              )
            }
            None
          } else {
            Some(queue_with(at, table, size))
          }
        }
        None => queue_of(at + ".queue", value)
      }
    None =>
      if flat {
        Some(queue_with(at, table, @moonlog.batch_default * 16))
      } else {
        None
      }
  }
}

///|
fn queue_with(
  at : String,
  table : Map[String, Json],
  size : Int32,
) -> Queue raise Refused {
  {
    size,
    batch: count_at("batch", at, table, @moonlog.batch_default),
    wait: span_at("wait", at, table, @moonlog.wait_default),
    full: full_at("full", at, table),
  }
}

///|
fn count_at(
  key : String,
  at : String,
  table : Map[String, Json],
  fallback : Int32,
) -> Int32 raise Refused {
  match table.get(key) {
    Some(value) =>
      match as_count(value) {
        Some(number) => number.to_int()
        None => raise refuse(at + "." + key, shown(value), "a number")
      }
    None => fallback
  }
}

///|
fn span_at(
  key : String,
  at : String,
  table : Map[String, Json],
  fallback : Int64,
) -> Int64 raise Refused {
  match table.get(key) {
    Some(value) =>
      match as_text(value) {
        Some(text) => parse_span(at + "." + key, text)
        None => raise refuse(at + "." + key, shown(value), "a span such as 1s")
      }
    None => fallback
  }
}

///|
fn full_at(
  key : String,
  at : String,
  table : Map[String, Json],
) -> @moonlog.Full raise Refused {
  match table.get(key) {
    Some(value) =>
      match as_text(value) {
        Some("drop") => @moonlog.Full::Drop
        Some("block") => @moonlog.Full::Block
        _ => raise refuse(at + "." + key, shown(value), "drop or block")
      }
    None => @moonlog.Full::Drop
  }
}

///|
fn levels_named(spec : String, levels : Array[@moonlog.Level]) -> String {
  if levels.length() == 0 || spec == "" {
    return spec
  }
  let out = StringBuilder()
  let mut first = true
  for directive in spec.split(",") {
    if !first {
      out.write_char(',')
    }
    first = false
    let (body, pattern) = match directive.find("/") {
      Some(at) => (directive[:at].to_owned(), directive[at:].to_owned())
      None => (directive.to_owned(), "")
    }
    let trimmed = body.trim()
    let (target, level) = match trimmed.find("=") {
      Some(at) => (trimmed[:at].to_owned() + "=", trimmed[at + 1:].to_owned())
      None => ("", trimmed.to_owned())
    }
    let mut value = level
    for defined in levels {
      if defined.name == level {
        value = defined.value.to_string()
      }
    }
    out.write_string(target)
    out.write_string(value)
    out.write_string(pattern)
  }
  out.to_string()
}
