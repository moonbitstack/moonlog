// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open protocol for converting any domain type into a structured log `Value`.
pub(open) trait ToLogValue {
  /// Converts this value into a structured log `Value`.
  fn to_log_value(Self) -> Value
}

///|
/// Returns the `Value` unchanged.
pub impl ToLogValue for Value with fn to_log_value(self) {
  self
}

///|
pub extend Value with ToLogValue::{to_log_value}

///|
pub impl ToLogValue for String with fn to_log_value(self) {
  Value::of_str(self)
}

///|
pub impl ToLogValue for Int32 with fn to_log_value(self) {
  Value::of_int(self)
}

///|
pub impl ToLogValue for Int64 with fn to_log_value(self) {
  Value::of_long(self)
}

///|
pub impl ToLogValue for Double with fn to_log_value(self) {
  Value::of_float(self)
}

///|
pub impl ToLogValue for Bool with fn to_log_value(self) {
  Value::of_bool(self)
}

///|
/// Strongly typed key-value attribute pair for zero-boilerplate structured logs.
pub(all) struct Attr {
  key : String
  value : Value
}

///|
/// Converts an `Attr` into a raw `(key, Value)` pair.
pub fn Attr::pair(self : Attr) -> (String, Value) {
  (self.key, self.value)
}

///|
/// String attribute.
pub fn Attr::str(key : String, value : StringView) -> Attr {
  { key, value: Value::of_str(value), }
}

///|
/// 32-bit integer attribute.
pub fn Attr::int(key : String, value : Int32) -> Attr {
  { key, value: Value::of_int(value), }
}

///|
/// 64-bit integer attribute.
pub fn Attr::long(key : String, value : Int64) -> Attr {
  { key, value: Value::of_long(value), }
}

///|
/// Floating-point attribute.
pub fn Attr::float(key : String, value : Double) -> Attr {
  { key, value: Value::of_float(value), }
}

///|
/// Boolean attribute.
pub fn Attr::bool(key : String, value : Bool) -> Attr {
  { key, value: Value::of_bool(value), }
}

///|
/// Structured error attribute with optional cause chain.
pub fn Attr::err(
  key : String,
  message : String,
  causes~ : Array[String] = [],
) -> Attr {
  { key, value: Value::of_error(message~, causes~), }
}

///|
/// Duration attribute stored as milliseconds under `key`.
pub fn Attr::dur_ms(key : String, ms : Int64) -> Attr {
  { key, value: Value::of_long(ms), }
}

///|
/// Duration attribute stored as nanoseconds under `key`.
pub fn Attr::dur_ns(key : String, ns : Int64) -> Attr {
  { key, value: Value::of_long(ns), }
}

///|
/// List attribute.
pub fn Attr::list(key : String, items : Array[Value]) -> Attr {
  { key, value: Value::of_list(items), }
}

///|
/// Nested group attribute composed from child `Attr` entries.
pub fn Attr::group(key : String, attrs : Array[Attr]) -> Attr {
  let pairs : Array[(String, Value)] = []
  for attr in attrs {
    pairs.push((attr.key, attr.value))
  }
  { key, value: Value::of_map(pairs), }
}

///|
/// Attribute converted from any type implementing `ToLogValue`.
pub fn[T : ToLogValue] Attr::any(key : String, value : T) -> Attr {
  { key, value: value.to_log_value(), }
}

///|
/// Converts a list of typed attributes into field pairs.
pub fn attrs_to_fields(attrs : Array[Attr]) -> Array[(String, Value)] {
  let out : Array[(String, Value)] = []
  for attr in attrs {
    out.push((attr.key, attr.value))
  }
  out
}

///|
/// Logs a message at `level` using strongly typed `Attr` entries.
#callsite(autofill(loc))
pub fn Logger::log_attrs(
  self : Logger,
  level : Level,
  msg : String,
  attrs : Array[Attr],
  loc~ : SourceLoc,
) -> Unit {
  self.log(level, msg, fields=attrs_to_fields(attrs), loc~)
}
