// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Masks fields by name at any depth or at a dotted path, and parts of the
/// message or string values that match a pattern or built-in PII/secret preset.
pub struct Redact {
  keys : Array[String]
  paths : Array[Array[String]]
  patterns : Array[@string.Regex]
  mut mask : String
  mut check_luhn : Bool
}

///|
/// A step that masks nothing yet.
pub fn Redact::new() -> Redact {
  { keys: [], paths: [], patterns: [], mask: "***", check_luhn: false, }
}

///|
/// Masks these names wherever they appear.
pub fn Redact::key(self : Redact, key : String) -> Redact {
  self.keys.push(key)
  self
}

///|
/// Masks the field at a dotted path, such as `req.headers.authorization`.
pub fn Redact::path(self : Redact, path : String) -> Redact {
  self.paths.push(path.split(".").map(fn(part) { part.to_owned() }).collect())
  self
}

///|
/// Replaces whatever matches in the message or string field values.
pub fn Redact::pattern(
  self : Redact,
  pattern : StringView,
) -> Redact raise Refused {
  self.patterns.push(
    @string.Regex::Regex(pattern) catch {
      _ => raise refuse(0, pattern.to_owned(), "a regular expression")
    },
  )
  self
}

///|
/// What a masked value becomes; `***` unless set.
pub fn Redact::mask(self : Redact, mask : String) -> Redact {
  self.mask = mask
  self
}

///|
/// Enables common PII masking: email, phone numbers, IPv4/IPv6 addresses,
/// and Luhn-validated payment card numbers.
pub fn Redact::preset_pii() -> Redact {
  let r = Redact::new()
    .key("email")
    .key("phone")
    .key("mobile")
    .key("ssn")
    .key("card")
    .key("card_number")
    .key("pan")
  r.check_luhn = true
  let rules : Array[StringView] = [
    "[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z][A-Za-z]+", "\\+?[0-9][0-9 \\-]+[0-9]",
    "[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+", "[0-9A-Fa-f]+:[0-9A-Fa-f]+:[0-9A-Fa-f]+:[0-9A-Fa-f]+",
  ]
  for rule in rules {
    let compiled = @string.Regex::Regex(rule) catch { _ => continue }
    r.patterns.push(compiled)
  }
  r
}

///|
/// Enables common credential and secret masking: `Bearer`/JWT tokens, PEM
/// private key blocks, and high-entropy API keys (`sk-`, `ghp_`, `AKIA`).
pub fn Redact::preset_secrets() -> Redact {
  let r = Redact::new()
    .key("password")
    .key("passwd")
    .key("secret")
    .key("token")
    .key("api_key")
    .key("apikey")
    .key("authorization")
    .key("cookie")
    .key("private_key")
  let rules : Array[StringView] = [
    "Bearer [A-Za-z0-9._~+/=\\-]+", "eyJ[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+",
    "-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[^\\-]*-----END [A-Z0-9 ]*PRIVATE KEY-----",
    "sk\\-[A-Za-z0-9_\\-]+", "ghp_[A-Za-z0-9]+", "AKIA[0-9A-Z]+",
  ]
  for rule in rules {
    let compiled = @string.Regex::Regex(rule) catch { _ => continue }
    r.patterns.push(compiled)
  }
  r
}

///|
/// Whether a string of digits (with optional spaces or dashes) passes the
/// Luhn checksum used by payment card numbers.
pub fn luhn_valid(text : StringView) -> Bool {
  let digits : Array[Int32] = []
  for c in text {
    if c >= '0' && c <= '9' {
      digits.push(c.to_int() - 48)
    } else if c != ' ' && c != '-' {
      return false
    }
  }
  if digits.length() < 13 || digits.length() > 19 {
    return false
  }
  let mut sum = 0
  let mut alt = false
  let mut i = digits.length() - 1
  while i >= 0 {
    let mut d = digits[i]
    if alt {
      d = d * 2
      if d > 9 {
        d = d - 9
      }
    }
    sum = sum + d
    alt = !alt
    i = i - 1
  }
  sum % 10 == 0
}

///|
fn Redact::scrub_text(self : Redact, text : String) -> String? {
  let mut cur = text
  let mut changed = false
  for pattern in self.patterns {
    let next = replace_all(pattern, cur, self.mask)
    if next != cur {
      changed = true
      cur = next
    }
  }
  if self.check_luhn {
    let next = mask_luhn_spans(cur, self.mask)
    if next != cur {
      changed = true
      cur = next
    }
  }
  if changed {
    Some(cur)
  } else {
    None
  }
}

///|
fn mask_luhn_spans(text : String, mask : String) -> String {
  let chars = text.to_array()
  let out = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c >= '0' && c <= '9' {
      let mut j = i
      while j < chars.length() &&
            (
              (chars[j] >= '0' && chars[j] <= '9') ||
              chars[j] == '-' ||
              chars[j] == ' '
            ) {
        j = j + 1
      }
      let span = text[i:j].to_owned()
      let trimmed = span.trim().to_owned()
      if luhn_valid(trimmed) {
        out.write_string(mask)
      } else {
        out.write_string(span)
      }
      i = j
    } else {
      out.write_char(c)
      i = i + 1
    }
  }
  out.to_string()
}

///|
pub impl Processor for Redact with fn process(self, record, _env) {
  let mut masked = false
  for (name, value) in record.fields {
    if self.hits(name, value, [name]) {
      masked = true
      break
    }
  }
  let text = match self.scrub_text(record.msg) {
    Some(replaced) => {
      masked = true
      replaced
    }
    None => record.msg
  }
  if !masked {
    return Some(record)
  }
  let out = record.say(text)
  for i, (name, value) in out.fields {
    out.fields[i] = (name, self.scrub(value, [name]))
  }
  Some(out)
}

///|
pub extend Redact with Processor::{process}

///|
fn Redact::hits(
  self : Redact,
  name : String,
  value : Value,
  path : Array[String],
) -> Bool {
  let _ = name
  if self.hit_name(path) {
    return true
  }
  match value {
    Str(text) => self.scrub_text(text) is Some(_)
    Map(pairs) => {
      for (k, v) in pairs {
        let next = path.copy()
        next.push(k)
        if self.hits(k, v, next) {
          return true
        }
      }
      false
    }
    List(items) => {
      for item in items {
        if self.hits(name, item, path) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn Redact::hit_name(self : Redact, path : Array[String]) -> Bool {
  let mut hit = false
  for key in self.keys {
    if path[path.length() - 1] == key {
      hit = true
    }
  }
  for wanted in self.paths {
    if same_path(wanted, path) {
      hit = true
    }
  }
  hit
}

///|
fn same_path(a : Array[String], b : Array[String]) -> Bool {
  if a.length() != b.length() {
    return false
  }
  for i, item in a {
    if item != b[i] {
      return false
    }
  }
  true
}

///|
fn Redact::scrub(self : Redact, value : Value, path : Array[String]) -> Value {
  if self.hit_name(path) {
    return Value::of_str(self.mask)
  }
  match value {
    Str(text) =>
      match self.scrub_text(text) {
        Some(replaced) => Value::of_str(replaced)
        None => value
      }
    Map(pairs) => {
      let out : Array[(String, Value)] = []
      for (k, v) in pairs {
        let next = path.copy()
        next.push(k)
        out.push((k, self.scrub(v, next)))
      }
      Map(out)
    }
    List(items) => {
      let out : Array[Value] = []
      for item in items {
        out.push(self.scrub(item, path))
      }
      List(out)
    }
    _ => value
  }
}

///|
/// Every match of `pattern` in `text` replaced by `replacement`.
fn replace_all(
  pattern : @string.Regex,
  text : String,
  replacement : String,
) -> String {
  let out = StringBuilder()
  let mut rest = text[:]
  while pattern.execute(rest) is Some(found) {
    let before = found.before()
    let after = found.after()
    out.write_string(before.to_owned())
    out.write_string(replacement)
    if before.length() + after.length() < rest.length() {
      rest = after
      continue
    }
    guard after.iter().head() is Some(c) else {
      rest = ""
      break
    }
    out.write_char(c)
    rest = after.exact_view(start=c.utf16_len())
  }
  out.write_string(rest.to_owned())
  out.to_string()
}
