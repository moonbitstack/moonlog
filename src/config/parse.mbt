// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Reads a shared-specification document (`sinks`, `compat`, `alarms`) into
/// the same `Config` structure used by the shorter spelling.
fn spec_of(
  root : Map[String, Json],
  lookup : (String) -> String?,
  kinds : Array[Kind],
  registry? : @moonlog.Registry,
) -> Config raise Refused {
  let config = Config::new()
  config.kinds = kinds
  config.registry = registry
  match root.get("levels") {
    Some(value) => config.levels = levels_of(value)
    None => ()
  }
  let mut sinks = None
  let mut alarms = None
  let mut steps = None
  let mut redacted = None
  let mut level_min = None
  for key, value in root {
    match key {
      "app" => config.app = word(key, value)
      "env" => config.env = word(key, value)
      "instance" => config.instance = word(key, value)
      "compat" => config.profile = profile_of(key, value)
      "level" => level_min = Some(level_named(key, value, config.levels))
      "filter" =>
        config.filter = levels_named(
          substitute(key, value, lookup),
          config.levels,
        )
      "filter_env" => config.filter_env = Some(word(key, value))
      "levels" => ()
      "process" => steps = Some(value)
      "redact" => redacted = Some(value)
      "sinks" => sinks = Some(value)
      "alarms" => alarms = Some(value)
      "watch" => config.watch = Some(parse_span(key, word(key, value)))
      _ =>
        raise refuse(
          key,
          "a key",
          "app, env, instance, compat, level, filter, filter_env, levels, " +
          "process, redact, sinks, alarms or watch",
        )
    }
  }
  if config.filter == "" {
    match level_min {
      Some(min) => config.filter = min
      None => ()
    }
  }
  build_chain(config, steps, redacted)
  match alarms {
    Some(value) => config.alarms = alarms_of(value, lookup)
    None => ()
  }
  for pair in config.alarms {
    if pair.0 == "default" {
      config.alarm = Some(pair.1)
    }
  }
  match sinks {
    Some(value) =>
      config.slots = spec_sinks(
        value,
        config.levels,
        lookup,
        kinds,
        registry?=config.registry,
      )
    None => ()
  }
  for slot in config.slots {
    match slot.on_fail {
      Some(name) =>
        if name != "panic" && name != "ignore" && name != "default" {
          let mut found = false
          for pair in config.alarms {
            if pair.0 == name {
              found = true
            }
          }
          if !found {
            raise refuse(
              "sinks." + slot.name + ".on_fail",
              "`" + name + "`",
              "panic, ignore, default, or an alarm the document defines",
            )
          }
        }
      None => ()
    }
  }
  config
}

///|
/// The deployment's own name, as the document gives it.
pub fn Config::app(self : Config) -> String {
  self.app
}

///|
/// The environment the deployment calls itself part of.
pub fn Config::env(self : Config) -> String {
  self.env
}

///|
/// The node within that environment.
pub fn Config::instance(self : Config) -> String {
  self.instance
}

///|
/// The levels the document defines, in the order it defines them.
pub fn Config::levels(self : Config) -> Array[@moonlog.Level] {
  self.levels
}

///|
/// The chain every record walks before a slot sees it.
pub fn Config::chain(self : Config) -> Array[&@moonlog.Processor] {
  self.chain
}

///|
/// The chain's steps as the document wrote them.
pub fn Config::process(self : Config) -> Array[Json] {
  self.process
}

///|
/// The alarms the document names, each with the name a sink points at.
pub fn Config::alarms(self : Config) -> Array[(String, Alarm)] {
  self.alarms
}

///|
/// How often the document asks for its file to be checked, in nanoseconds.
pub fn Config::watch_span(self : Config) -> Int64? {
  self.watch
}

///|
/// The variable whose value overrides the filter, when the document names one.
pub fn Config::filter_env(self : Config) -> String? {
  self.filter_env
}

///|
fn build_chain(
  config : Config,
  steps : Json?,
  redacted : Json?,
) -> Unit raise Refused {
  match steps {
    Some(value) => {
      let items = match as_list(value) {
        Some(items) => items
        None => raise refuse("process", shown(value), "a list of steps")
      }
      config.chain = chain_of(
        "process",
        value,
        config.levels,
        registry?=config.registry,
      )
      for item in items {
        config.process.push(item)
      }
    }
    None => ()
  }
  match redacted {
    Some(value) => {
      config.chain.push(redact_step("redact", value, shorthand=true))
      let step : Map[String, Json] = Map([])
      step["redact"] = value
      config.process.push(Json::object(step))
    }
    None => ()
  }
}

///|
fn word(at : String, value : Json) -> String raise Refused {
  match as_text(value) {
    Some(text) => text
    None => raise refuse(at, shown(value), "a string")
  }
}

///|
fn level_named(
  at : String,
  value : Json,
  levels : Array[@moonlog.Level],
) -> String raise Refused {
  let text = match value {
    Number(_, ..) =>
      match as_count(value) {
        Some(number) => number.to_int().to_string()
        None => word(at, value)
      }
    _ => word(at, value)
  }
  for level in levels {
    if level.name == text {
      return level.value.to_string()
    }
  }
  ignore(
    @moonlog.Level::parse(text) catch {
      _ =>
        raise refuse(
          at,
          "`" + text + "`",
          "a level name, a number from 0 to 255, or a level the document defines",
        )
    },
  )
  text
}

///|
fn levels_of(value : Json) -> Array[@moonlog.Level] raise Refused {
  let table = match as_table(value) {
    Some(table) => table
    None => raise refuse("levels", shown(value), "a table of levels")
  }
  let levels : Array[@moonlog.Level] = []
  for name, body in table {
    let at = "levels." + name
    if name != name.to_lower() || name.contains(" ") {
      raise refuse(at, "`" + name + "`", "a lower-case name")
    }
    let (value, colour) = match body {
      Object(_) => {
        let fields = match as_table(body) {
          Some(fields) => fields
          None => raise refuse(at, shown(body), "a value and a colour")
        }
        let number = match fields.get("value") {
          Some(value) =>
            match as_count(value) {
              Some(number) => number.to_int()
              None => raise refuse(at + ".value", shown(value), "a number")
            }
          None => raise missing(at + ".value", "the level's value")
        }
        let colour = match fields.get("colour") {
          Some(value) =>
            match as_text(value) {
              Some(text) =>
                @moonlog.Colour::parse(text) catch {
                  _ =>
                    raise refuse(at + ".colour", "`" + text + "`", "a colour")
                }
              None => raise refuse(at + ".colour", shown(value), "a colour")
            }
          None => @moonlog.Colour::Plain
        }
        for key, _ in fields {
          if key != "value" && key != "colour" {
            raise refuse(at + "." + key, "a key", "value or colour")
          }
        }
        (number, colour)
      }
      _ =>
        match as_count(body) {
          Some(number) => (number.to_int(), @moonlog.Colour::Plain)
          None =>
            raise refuse(at, shown(body), "a number, or a value and a colour")
        }
    }
    if value < 0 || value > 255 {
      raise refuse(at, value.to_string(), "a number from 0 to 255")
    }
    levels.push({ name, value, colour, })
  }
  levels
}

///|
fn value_of(value : Json) -> @moonlog.Value {
  match value {
    Null => @moonlog.Value::Null
    True => @moonlog.Value::of_bool(true)
    False => @moonlog.Value::of_bool(false)
    Number(number, ..) =>
      if number == number.to_int().to_double() {
        @moonlog.Value::of_long(number.to_int64())
      } else {
        @moonlog.Value::of_float(number)
      }
    String(text) => @moonlog.Value::of_str(text)
    Array(items) => {
      let out : Array[@moonlog.Value] = []
      for item in items {
        out.push(value_of(item))
      }
      @moonlog.Value::of_list(out)
    }
    Object(entries) => {
      let out : Array[(String, @moonlog.Value)] = []
      for key, item in entries {
        out.push((key, value_of(item)))
      }
      @moonlog.Value::of_map(out)
    }
  }
}
