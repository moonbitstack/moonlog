// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A sink of your own that a document can name: what `kind` it answers to, the keys it reads beside
/// the ones every slot has, and how to make it from the slot once the document is read.
///
/// A name a built-in kind has is refused: a document that says `file` should not change meaning
/// with what the program passed in.
pub(all) struct Kind {
  name : String
  keys : Array[String]
  build : (Slot) -> &@moonlog.Sink raise Refused
}

///|
/// A kind called `name`, built by `build`, whose keys are checked for being there and no more: the
/// shape of each is for `build` to judge, through `Slot::text` and the rest.
pub fn Kind::new(
  name : String,
  build : (Slot) -> &@moonlog.Sink raise Refused,
  keys? : Array[String],
) -> Kind {
  { name, keys: keys.unwrap_or([]), build, }
}

///|
/// The kinds passed to `parse`, refusing one that takes a built-in name, or a name twice.
fn checked(kinds : Array[Kind]) -> Unit raise Refused {
  for i, kind in kinds {
    if settings_of(kind.name) is Some(_) ||
      kinds[:i].iter().any(k => k.name == kind.name) {
      raise refuse("kinds", "`" + kind.name + "`", "a name not already taken")
    }
  }
}

///|
/// The kind a document's `kind` names among the program's own.
fn own(kinds : Array[Kind], name : String) -> Kind? {
  kinds.iter().find_first(k => k.name == name)
}

///|
/// A kind's keys as settings, any shape allowed.
fn loose(kind : Kind) -> Array[(String, Setting)] {
  kind.keys.map(key => (key, Setting::Any))
}

///|
/// The sink the program's own kind makes for `slot`, or `None` when the slot is a built-in kind.
pub fn Config::build(
  self : Config,
  slot : Slot,
) -> &@moonlog.Sink? raise Refused {
  match own(self.kinds, slot.kind) {
    Some(kind) => Some((kind.build)(slot))
    None => None
  }
}

///|
/// Converts a JSON configuration value into a `@moonlog.Value`.
pub fn json_to_value(value : Json) -> @moonlog.Value {
  match value {
    Null => @moonlog.Value::of_null()
    True => @moonlog.Value::of_bool(true)
    False => @moonlog.Value::of_bool(false)
    Number(n, ..) => {
      let i = n.to_int()
      if i.to_double() == n {
        @moonlog.Value::of_int(i)
      } else {
        @moonlog.Value::of_float(n)
      }
    }
    String(s) => @moonlog.Value::of_str(s)
    Array(items) => @moonlog.Value::of_list(items.map(json_to_value))
    Object(entries) => {
      let pairs : Array[(String, @moonlog.Value)] = []
      for k, v in entries {
        pairs.push((k, json_to_value(v)))
      }
      @moonlog.Value::of_map(pairs)
    }
  }
}

///|
/// Converts a slot's kind-specific settings into an option map for `Registry`.
pub fn slot_options(slot : Slot) -> Map[String, @moonlog.Value] {
  let opts : Map[String, @moonlog.Value] = Map([])
  for k, v in slot.settings {
    opts[k] = json_to_value(v)
  }
  opts
}

///|
/// Wraps a custom sink registered on `registry` as a config `Kind`.
///
/// When `keys` is omitted, arbitrary kind-specific keys are forwarded to
/// `registry.build_sink(name, slot_options(slot))` for validation.
pub fn Kind::from_registry(
  name : String,
  registry : @moonlog.Registry,
  keys? : Array[String],
) -> Kind {
  let allowed = keys.unwrap_or(["*"])
  {
    name,
    keys: allowed,
    build: slot => {
      registry.build_sink(name, slot_options(slot)) catch {
        @moonlog.Refused(got~, want~, ..) =>
          raise refuse("slots." + slot.name, got, want)
      }
    },
  }
}

///|
/// Builds `Kind` adapters for every custom sink registered on `registry`.
pub fn kinds_from_registry(registry : @moonlog.Registry) -> Array[Kind] {
  registry.sink_kinds().map(fn(name) { Kind::from_registry(name, registry) })
}
