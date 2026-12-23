// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "log ordering and batch laws" {
  assert_true(@laws.law_level_order_transitive(1, 2, 3))
  assert_true(@laws.law_batch_window_positive(1, 0))
  assert_true(@laws.law_batch_window_positive(4, 2))
}
