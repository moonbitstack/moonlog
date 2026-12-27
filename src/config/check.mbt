// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn chain_of(
  at : String,
  value : Json,
  levels : Array[@moonlog.Level],
  registry? : @moonlog.Registry,
) -> Array[&@moonlog.Processor] raise Refused {
  let items = match as_list(value) {
    Some(items) => items
    None => raise refuse(at, shown(value), "a list of steps")
  }
  let chain : Array[&@moonlog.Processor] = []
  for index, item in items {
    chain.push(step_of(at + "." + index.to_string(), item, levels, registry?))
  }
  chain
}

///|
fn step_of(
  at : String,
  item : Json,
  levels : Array[@moonlog.Level],
  registry? : @moonlog.Registry,
) -> &@moonlog.Processor raise Refused {
  let (name, options) = match item {
    String(name) => (name, None)
    Object(_) => {
      let table = match as_table(item) {
        Some(table) => table
        None => raise refuse(at, shown(item), "a step")
      }
      if table.length() != 1 {
        raise refuse(at, "a table", "one step: a name and its options")
      }
      let mut name = ""
      let mut options = None
      for key, body in table {
        name = key
        options = Some(body)
      }
      (name, options)
    }
    _ => raise refuse(at, shown(item), "a step")
  }
  match name {
    "sanitise" => {
      let step : &@moonlog.Processor = @moonlog.Sanitise::new()
      step
    }
    "redact" =>
      redact_step(at + "." + name, options.unwrap_or(Json::object(Map([]))))
    "fields" => fields_step(at + "." + name, options)
    "match" => {
      let step : &@moonlog.Processor = condition_of(
        at + "." + name,
        options,
        levels,
        true,
      )
      step
    }
    "exclude" => {
      let step : &@moonlog.Processor = condition_of(
        at + "." + name,
        options,
        levels,
        false,
      )
      step
    }
    "sample" => sample_step(at + "." + name, options)
    "limit" => limit_step(at + "." + name, options)
    "dedupe" => dedupe_step(at + "." + name, options)
    _ =>
      if registry is Some(reg) && reg.has_processor(name) {
        let opts : Map[String, @moonlog.Value] = Map([])
        match options {
          Some(Object(entries)) =>
            for k, v in entries {
              opts[k] = json_to_value(v)
            }
          Some(other) =>
            raise refuse(at + "." + name, shown(other), "a table of options")
          None => ()
        }
        reg.build_processor(name, opts) catch {
          @moonlog.Refused(got~, want~, ..) =>
            raise refuse(at + "." + name, got, want)
        }
      } else {
        raise refuse(
          at,
          "`" + name + "`",
          "redact, sanitise, fields, match, exclude, sample, limit or dedupe",
        )
      }
  }
}

///|
fn redact_step(
  at : String,
  options : Json,
  shorthand? : Bool,
) -> &@moonlog.Processor raise Refused {
  let shorthand = shorthand.unwrap_or(false)
  let mut step = @moonlog.Redact::new()
  match options {
    String(key) => step = step.key(key)
    Array(items) =>
      for item in items {
        step = step.key(word(at, item))
      }
    Object(_) if shorthand => {
      let table = match as_table(options) {
        Some(table) => table
        None => raise refuse(at, shown(options), "a table of options")
      }
      for key, body in table {
        match key {
          "keys" =>
            for item in spec_names(at + ".keys", body) {
              step = step.key(item)
            }
          "paths" =>
            for item in spec_names(at + ".paths", body) {
              step = step.path(item)
            }
          "patterns" =>
            for item in spec_names(at + ".patterns", body) {
              step = step.pattern(item) catch {
                _ =>
                  raise refuse(at + ".patterns", "`" + item + "`", "a pattern")
              }
            }
          "mask" => step = step.mask(word(at + ".mask", body))
          _ =>
            raise refuse(
              at + "." + key,
              "a key",
              "keys, paths, patterns or mask",
            )
        }
      }
    }
    _ => raise refuse(at, shown(options), "a key or a list of keys")
  }
  let done : &@moonlog.Processor = step
  done
}

///|
fn spec_names(at : String, value : Json) -> Array[String] raise Refused {
  match value {
    String(name) => [name]
    Array(items) => {
      let out : Array[String] = []
      for item in items {
        out.push(word(at, item))
      }
      out
    }
    _ => raise refuse(at, shown(value), "a name or a list of names")
  }
}

///|
fn fields_step(
  at : String,
  options : Json?,
) -> &@moonlog.Processor raise Refused {
  let table = match options {
    Some(value) =>
      match as_table(value) {
        Some(table) => table
        None => raise refuse(at, shown(value), "a table of values")
      }
    None => raise refuse(at, "nothing", "a table of values")
  }
  let mut step = @moonlog.Fields::new()
  for key, value in table {
    step = step.set(key, value_of(value))
  }
  let done : &@moonlog.Processor = step
  done
}

///|
fn condition_of(
  at : String,
  options : Json?,
  levels : Array[@moonlog.Level],
  keeps : Bool,
) -> &@moonlog.Processor raise Refused {
  let table = match options {
    Some(value) =>
      match as_table(value) {
        Some(table) => table
        None => raise refuse(at, shown(value), "a table of conditions")
      }
    None => raise refuse(at, "nothing", "a table of conditions")
  }
  let mut keep = @moonlog.Keep::new()
  for key, value in table {
    match key {
      "tags" =>
        for tag in spec_names(at + ".tags", value) {
          keep = keep.tag(tag)
        }
      "fields" => {
        let pairs = match as_table(value) {
          Some(pairs) => pairs
          None =>
            raise refuse(at + ".fields", shown(value), "a table of values")
        }
        for name, item in pairs {
          keep = keep.field(name, value_of(item).to_text())
        }
      }
      "level" => {
        let name = level_named(at + ".level", value, levels)
        let level = @moonlog.Level::parse(name) catch {
          _ => raise refuse(at + ".level", "`" + name + "`", "a level")
        }
        keep = keep.level(level)
      }
      _ => raise refuse(at + "." + key, "a key", "tags, fields or level")
    }
  }
  if keeps {
    let step : &@moonlog.Processor = keep
    step
  } else {
    exclude_like(at, table, levels)
  }
}

///|
fn exclude_like(
  at : String,
  table : Map[String, Json],
  levels : Array[@moonlog.Level],
) -> &@moonlog.Processor raise Refused {
  let mut step = @moonlog.Exclude::new()
  for key, value in table {
    match key {
      "tags" =>
        for tag in spec_names(at + ".tags", value) {
          step = step.tag(tag)
        }
      "fields" => {
        let pairs = match as_table(value) {
          Some(pairs) => pairs
          None =>
            raise refuse(at + ".fields", shown(value), "a table of values")
        }
        for name, item in pairs {
          step = step.field(name, value_of(item).to_text())
        }
      }
      "level" => {
        let name = level_named(at + ".level", value, levels)
        let level = @moonlog.Level::parse(name) catch {
          _ => raise refuse(at + ".level", "`" + name + "`", "a level")
        }
        step = step.level(level)
      }
      _ => raise refuse(at + "." + key, "a key", "tags, fields or level")
    }
  }
  let done : &@moonlog.Processor = step
  done
}

///|
fn sample_step(
  at : String,
  options : Json?,
) -> &@moonlog.Processor raise Refused {
  let table = match options {
    Some(value) =>
      match as_table(value) {
        Some(table) => table
        None => raise refuse(at, shown(value), "a table of options")
      }
    None => Map([])
  }
  let mut first = 100
  let mut every = 100
  let mut per = 1_000_000_000L
  for key, value in table {
    match key {
      "first" =>
        first = match as_count(value) {
          Some(number) => number.to_int()
          None => raise refuse(at + ".first", shown(value), "a number")
        }
      "every" =>
        every = match as_count(value) {
          Some(number) => number.to_int()
          None => raise refuse(at + ".every", shown(value), "a number")
        }
      "per" => per = parse_span(at + ".per", word(at + ".per", value))
      _ => raise refuse(at + "." + key, "a key", "first, every or per")
    }
  }
  let step : &@moonlog.Processor = @moonlog.Sample::new(first~, every~, per~)
  step
}

///|
fn limit_step(
  at : String,
  options : Json?,
) -> &@moonlog.Processor raise Refused {
  let table = match options {
    Some(value) =>
      match as_table(value) {
        Some(table) => table
        None => raise refuse(at, shown(value), "a table of options")
      }
    None => raise refuse(at, "nothing", "a rate")
  }
  let mut rate = -1.0
  let mut burst = -1.0
  for key, value in table {
    match key {
      "rate" =>
        rate = match as_count(value) {
          Some(number) => number
          None => raise refuse(at + ".rate", shown(value), "a number")
        }
      "burst" =>
        burst = match as_count(value) {
          Some(number) => number
          None => raise refuse(at + ".burst", shown(value), "a number")
        }
      _ => raise refuse(at + "." + key, "a key", "rate or burst")
    }
  }
  if rate < 0.0 {
    raise missing(at + ".rate", "how many records a second go through")
  }
  if burst < 0.0 {
    burst = rate
  }
  let step : &@moonlog.Processor = @moonlog.Limit::new(rate~, burst~)
  step
}

///|
fn dedupe_step(
  at : String,
  options : Json?,
) -> &@moonlog.Processor raise Refused {
  let table = match options {
    Some(value) =>
      match as_table(value) {
        Some(table) => table
        None => raise refuse(at, shown(value), "a table of options")
      }
    None => Map([])
  }
  let mut within = 1_000_000_000L
  for key, value in table {
    match key {
      "within" =>
        within = parse_span(at + ".within", word(at + ".within", value))
      _ => raise refuse(at + "." + key, "a key", "within")
    }
  }
  let step : &@moonlog.Processor = @moonlog.Dedupe::new(within~)
  step
}
