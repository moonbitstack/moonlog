// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv suberror FileBoom

///|
test "FileOptions::resolve and with_file defer close" {
  let opts = @file.FileOptions::resolve(compress=true, buffer=4096)
  assert_eq(opts.compress, true)
  assert_eq(opts.buffer, 4096)
  let opts_base = @file.FileOptions::resolve(config=opts, buffer=128, wins=Base)
  assert_eq(opts_base.buffer, 4096)

  let ok = @file.with_file(path="ignored.log", options=opts, fn(f) { f.path() })
  assert_eq(ok, "ignored.log")

  let thrown = try {
    let _ : Unit = @file.with_file(path="ignored2.log", fn(_f) raise {
      raise FileBoom
    })
    false
  } catch {
    FileBoom => true
    _ => false
  }
  assert_true(thrown)
}
