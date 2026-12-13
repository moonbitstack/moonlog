// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Registry of user-defined sinks, layouts, processors and custom levels.
pub struct Registry {
  priv sinks : Map[String, (Map[String, Value]) -> &Sink raise Refused]
  priv layouts : Map[String, (Map[String, Value]) -> &Layout raise Refused]
  priv processors : Map[
    String,
    (Map[String, Value]) -> &Processor raise Refused,
  ]
  priv levels : Map[String, Level]
}

///|
/// Creates an empty component registry.
pub fn Registry::new() -> Registry {
  { sinks: Map([]), layouts: Map([]), processors: Map([]), levels: Map([]), }
}

///|
/// Registers a custom sink builder under `kind`.
pub fn Registry::register_sink(
  self : Registry,
  kind : String,
  build : (Map[String, Value]) -> &Sink raise Refused,
) -> Unit {
  self.sinks[kind] = build
}

///|
/// Registers a custom layout builder under `kind`.
pub fn Registry::register_layout(
  self : Registry,
  kind : String,
  build : (Map[String, Value]) -> &Layout raise Refused,
) -> Unit {
  self.layouts[kind] = build
}

///|
/// Registers a custom processor builder under `kind`.
pub fn Registry::register_processor(
  self : Registry,
  kind : String,
  build : (Map[String, Value]) -> &Processor raise Refused,
) -> Unit {
  self.processors[kind] = build
}

///|
/// Registers a custom severity level under its lower-case name.
pub fn Registry::register_level(self : Registry, level : Level) -> Unit {
  self.levels[level.name.to_lower()] = level
}

///|
/// Builds a registered sink from `kind` and `options`.
pub fn Registry::build_sink(
  self : Registry,
  kind : String,
  options : Map[String, Value],
) -> &Sink raise Refused {
  match self.sinks.get(kind) {
    Some(build) => build(options)
    None => raise Refused(at=0, got=kind, want="a registered sink kind")
  }
}

///|
/// Builds a registered layout from `kind` and `options`.
pub fn Registry::build_layout(
  self : Registry,
  kind : String,
  options : Map[String, Value],
) -> &Layout raise Refused {
  match self.layouts.get(kind) {
    Some(build) => build(options)
    None => raise Refused(at=0, got=kind, want="a registered layout kind")
  }
}

///|
/// Builds a registered processor from `kind` and `options`.
pub fn Registry::build_processor(
  self : Registry,
  kind : String,
  options : Map[String, Value],
) -> &Processor raise Refused {
  match self.processors.get(kind) {
    Some(build) => build(options)
    None => raise Refused(at=0, got=kind, want="a registered processor kind")
  }
}

///|
/// Looks up a registered custom level by name.
pub fn Registry::level(self : Registry, name : StringView) -> Level? {
  self.levels.get(name.to_lower().to_owned())
}

///|
/// Returns whether a custom sink builder is registered under `kind`.
pub fn Registry::has_sink(self : Registry, kind : String) -> Bool {
  self.sinks.contains(kind)
}

///|
/// Returns whether a custom layout builder is registered under `kind`.
pub fn Registry::has_layout(self : Registry, kind : String) -> Bool {
  self.layouts.contains(kind)
}

///|
/// Returns whether a custom processor builder is registered under `kind`.
pub fn Registry::has_processor(self : Registry, kind : String) -> Bool {
  self.processors.contains(kind)
}

///|
/// Lists all registered custom sink kind names.
pub fn Registry::sink_kinds(self : Registry) -> Array[String] {
  let out : Array[String] = []
  for kind, _ in self.sinks {
    out.push(kind)
  }
  out
}

///|
/// Lists all registered custom layout kind names.
pub fn Registry::layout_kinds(self : Registry) -> Array[String] {
  let out : Array[String] = []
  for kind, _ in self.layouts {
    out.push(kind)
  }
  out
}

///|
/// Lists all registered custom processor kind names.
pub fn Registry::processor_kinds(self : Registry) -> Array[String] {
  let out : Array[String] = []
  for kind, _ in self.processors {
    out.push(kind)
  }
  out
}
