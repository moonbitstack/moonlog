// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
struct TagHook {
  suffix : String
}

///|
impl @file.ArchiveHook for TagHook with fn ext(self) {
  self.suffix
}

///|
impl @file.ArchiveHook for TagHook with fn encode(_self, raw) {
  Ok(raw)
}

///|
test "ArchiveHook custom and GzipHook" {
  let gz = @file.GzipHook::new()
  assert_eq(gz.ext(), ".gz")
  let packed = gz.encode(b"hello world")
  assert_true(packed is Ok(_))
  let custom = TagHook::{ suffix: ".zst", }
  assert_eq(@file.ArchiveHook::ext(custom), ".zst")
  let sink = @file.File::new(path="unused.log", archive=custom)
  assert_eq(sink.path(), "unused.log")
}
