// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A JSON shape other tools already read.
#derive(Eq, Debug)
pub(all) enum Schema {
  Serlog
  Pino
  Bunyan
  Zap
  Slog
  Structlog
  Logstash
  Ecs
  Gelf
  Otel
}

///|
pub extend Schema with Eq::{equal, not_equal}

///|
pub extend Schema with Debug::{to_repr}

///|
/// The name used in configuration files and vector files.
pub fn Schema::name(self : Schema) -> StringView {
  match self {
    Serlog => "serlog"
    Pino => "pino"
    Bunyan => "bunyan"
    Zap => "zap"
    Slog => "slog"
    Structlog => "structlog"
    Logstash => "logstash"
    Ecs => "ecs"
    Gelf => "gelf"
    Otel => "otel"
  }
}

///|
/// A schema by name: `serlog`, `pino`, `bunyan`, `zap`, `slog`, `structlog`,
/// `logstash`, `ecs`, `gelf` or `otel`.
pub fn Schema::parse(name : StringView) -> Schema raise Refused {
  match name {
    "serlog" => Serlog
    "pino" => Pino
    "bunyan" => Bunyan
    "zap" => Zap
    "slog" => Slog
    "structlog" => Structlog
    "logstash" => Logstash
    "ecs" => Ecs
    "gelf" => Gelf
    "otel" => Otel
    _ => raise refuse(0, name.to_owned(), "a JSON schema name")
  }
}

///|
/// How levels are written, when a schema is told to write them another way.
#derive(Eq, Debug)
pub(all) enum Levels {
  Name
  Number
}

///|
pub extend Levels with Eq::{equal, not_equal}

///|
pub extend Levels with Debug::{to_repr}

///|
/// `name` or `number`: how a JSON line writes the level.
pub fn Levels::parse(name : StringView) -> Levels raise Refused {
  match name {
    "name" => Name
    "number" => Number
    _ => raise refuse(0, name.to_owned(), "name or number")
  }
}

///|
/// One record as a JSON object in a schema, with any key renamed.
pub struct JsonLine {
  schema : Schema
  keys : Array[(String, String)]
  mut levels : Levels?
  mut nest : String?
}

///|
/// Lines in `schema`, with its own key names and level spelling.
pub fn JsonLine::new(schema : Schema) -> JsonLine {
  { schema, keys: [], levels: None, nest: None, }
}

///|
/// Writes `key` as `to`, such as `msg` as `message`.
pub fn JsonLine::rename(self : JsonLine, key : String, to : String) -> JsonLine {
  self.keys.push((key, to))
  self
}

///|
/// Writes levels by name or by number, whatever the schema does by default.
pub fn JsonLine::levels(self : JsonLine, levels : Levels) -> JsonLine {
  self.levels = Some(levels)
  self
}

///|
/// Puts the fields under one key instead of at the top.
pub fn JsonLine::nest(self : JsonLine, key : String) -> JsonLine {
  self.nest = Some(key)
  self
}

///|
pub impl Layout for JsonLine with fn render(self, record, scene) {
  self.encode(record, scene)
}

///|
pub extend JsonLine with Layout::{render}

///|
/// Writes the level as its name or its number, whichever the layout was told.
fn JsonLine::name_or(
  self : JsonLine,
  o : Obj,
  key : String,
  level : Level,
) -> Unit {
  match self.levels {
    Some(Number) => o.raw(key, level.value.to_string())
    _ => o.str(key, level.name())
  }
}

///|
/// How a profile's logger writes a level, as a name.
fn label(level : Level, profile : Profile) -> String {
  level.label(profile)
}

///|
fn file_line(record : Record) -> String? {
  match record.caller.file {
    Some(file) =>
      match record.caller.line {
        Some(line) => Some(file + ":" + line.to_string())
        None => Some(file)
      }
    None => None
  }
}

///|
/// Seconds since the epoch with three decimals, as zap's `ts` and GELF's
/// `timestamp` want.
fn seconds_with_millis(time : Int64) -> String {
  let seconds = floor_div(time, 1_000_000_000L)
  let millis = floor_div(time - seconds * 1_000_000_000L, 1_000_000L)
  let out = StringBuilder()
  out.write_string(seconds.to_string())
  out.write_char('.')
  write_digits(out, millis.to_int(), 3)
  out.to_string()
}
