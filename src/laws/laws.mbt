// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub fn law_level_order_transitive(
  a : Int32,
  b : Int32,
  c : Int32,
) -> Bool where {
  proof_require: a <= b && b <= c,
  proof_ensure: res => res == true,
} {
  a <= c
}

///|
pub fn law_batch_window_positive(
  batch : Int32,
  queued : Int32,
) -> Bool where {
  proof_require: batch >= 1 && queued >= 0,
  proof_ensure: res => res == true,
} {
  queued + batch >= 1
}
