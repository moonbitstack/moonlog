// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "Limits::resolve uses moonknob precedence" {
  let base = @loki.Limits::new(capacity=100, batch=10, timeout=5)
  let resolved = @loki.Limits::resolve(config=base, capacity=500, timeout=20)
  assert_eq(resolved.capacity, 500)
  assert_eq(resolved.batch, 10)
  assert_eq(resolved.timeout, 20)
  let base_wins = @loki.Limits::resolve(config=base, capacity=500, wins=Base)
  assert_eq(base_wins.capacity, 100)
}
