// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A logging configuration, read from a document and checked against the
/// settings the shipped sinks read.
pub(all) struct Config {
  mut profile : @moonlog.Profile
  mut filter : String
  mut slots : Array[Slot]
  mut alarm : Alarm?
  mut app : String
  mut env : String
  mut instance : String
  mut levels : Array[@moonlog.Level]
  mut chain : Array[&@moonlog.Processor]
  mut process : Array[Json]
  mut alarms : Array[(String, Alarm)]
  mut watch : Int64?
  mut filter_env : String?
  mut kinds : Array[Kind]
  mut registry : @moonlog.Registry?
}

///|
/// One sink as the document describes it.
pub(all) struct Slot {
  name : String
  kind : String
  mut filter : String?
  layout : String?
  colour : Bool?
  retries : Int32?
  probe : Int64?
  queue : Queue?
  mut chain : Array[&@moonlog.Processor]
  mut process : Array[Json]
  mut on_fail : String?
  mut alarm_only : Bool
  settings : Map[String, Json]
}

///|
/// A queue as a document writes it.
pub(all) struct Queue {
  size : Int32
  batch : Int32
  wait : Int64
  full : @moonlog.Full
}

///|
/// An alarm as a document writes it.
pub(all) struct Alarm {
  tiers : Array[Array[String]]
  remind : Int64
  fallback : @moonlog.Fallback
}

///|
/// Default reminder interval (15 minutes).
pub let remind_default : Int64 = 900_000_000_000L

///|
/// Empty configuration with default profile and filter.
pub fn Config::new() -> Config {
  {
    profile: @moonlog.Profile::Serlog,
    filter: "",
    slots: [],
    alarm: None,
    app: "",
    env: "",
    instance: "",
    levels: [],
    chain: [],
    process: [],
    alarms: [],
    watch: None,
    filter_env: None,
    kinds: [],
    registry: None,
  }
}

///|
/// The component registry attached to this configuration, if any.
pub fn Config::registry(self : Config) -> @moonlog.Registry? {
  self.registry
}

///|
/// Attaches a component registry to this configuration for custom builders.
pub fn Config::with_registry(
  self : Config,
  registry : @moonlog.Registry,
) -> Config {
  self.registry = Some(registry)
  self
}

///|
/// The profile the document asks for.
pub fn Config::profile(self : Config) -> @moonlog.Profile {
  self.profile
}

///|
/// The filter the document asks for, as written.
pub fn Config::filter(self : Config) -> String {
  self.filter
}

///|
/// The slots the document describes, in document order.
pub fn Config::slots(self : Config) -> Array[Slot] {
  self.slots
}

///|
/// The slot called `name`, if there is one.
pub fn Config::slot(self : Config, name : String) -> Slot? {
  for slot in self.slots {
    if slot.name == name {
      return Some(slot)
    }
  }
  None
}

///|
/// The alarm the document describes, if any.
pub fn Config::alarm(self : Config) -> Alarm? {
  self.alarm
}

///|
/// The alarm as the hub wants it.
pub fn Alarm::tiers(self : Alarm) -> @moonlog.Tiers {
  @moonlog.Tiers::from(self.tiers)
  .with_remind(self.remind)
  .with_fallback(self.fallback)
}

///|
/// Reads a configuration document in YAML, JSON, or TOML format.
pub fn Config::parse(
  text : StringView,
  format~ : Format = Format::Yaml,
  lookup~ : (String) -> String? = fn(name) { @env.get_env_var(name) },
  kinds? : Array[Kind],
  registry? : @moonlog.Registry,
) -> Config raise Refused {
  let merged_kinds : Array[Kind] = []
  for k in kinds.unwrap_or([]) {
    merged_kinds.push(k)
  }
  if registry is Some(reg) {
    for k in kinds_from_registry(reg) {
      if !merged_kinds.iter().any(existing => existing.name == k.name) {
        merged_kinds.push(k)
      }
    }
  }
  checked(merged_kinds)
  let tree = format.read(text, "")
  let root = match as_table(tree) {
    Some(root) => root
    None => raise refuse("", shown(tree), "a table")
  }
  if root.get("sinks") is Some(_) || root.get("compat") is Some(_) {
    return spec_of(root, lookup, merged_kinds, registry?)
  }
  let config = Config::new()
  config.kinds = merged_kinds
  config.registry = registry
  match root.get("levels") {
    Some(value) => config.levels = levels_of(value)
    None => ()
  }
  let mut steps = None
  let mut redacted = None
  let mut level_min = None
  for key, value in root {
    match key {
      "profile" => config.profile = profile_of(key, value)
      "filter" =>
        config.filter = levels_named(
          substitute(key, value, lookup),
          config.levels,
        )
      "level" => level_min = Some(level_named(key, value, config.levels))
      "slots" => config.slots = slots_of(value, lookup, merged_kinds, registry?)
      "alarm" => config.alarm = Some(alarm_of(value, lookup))
      "app" => config.app = word(key, value)
      "env" => config.env = word(key, value)
      "instance" => config.instance = word(key, value)
      "levels" => ()
      "process" => steps = Some(value)
      "redact" => redacted = Some(value)
      "alarms" => config.alarms = alarms_of(value, lookup)
      "watch" => config.watch = Some(parse_span(key, word(key, value)))
      "filter_env" => config.filter_env = Some(word(key, value))
      _ =>
        raise refuse(
          key,
          "a key",
          "profile, level, filter, slots, alarm, app, env, instance, " +
          "levels, process, redact, alarms, watch or filter_env",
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
  for pair in config.alarms {
    if pair.0 == "default" {
      config.alarm = Some(pair.1)
    }
  }
  config
}

///|
fn settings_of(kind : String) -> Array[(String, Setting)]? {
  let wanted = if kind == "console" { "stdio" } else { kind }
  for pair in kinds {
    if pair.0 == wanted {
      return Some(pair.1)
    }
  }
  None
}

///|
fn setting_of(table : Array[(String, Setting)], key : String) -> Setting? {
  for pair in table {
    if pair.0 == key {
      return Some(pair.1)
    }
  }
  None
}

///|
fn names_of(settings : Array[(String, Setting)]) -> String {
  let names : Array[String] = []
  for pair in settings {
    names.push(pair.0)
  }
  names.join(", ")
}
