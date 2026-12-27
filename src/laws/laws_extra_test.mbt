// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "new Z3 laws execute cleanly" {
  assert_true(@laws.law_breaker_backoff_bounded(500L, 300L) == 300L)
  assert_true(@laws.law_limit_bucket_bounded(10L, 5L, 12L) == 12L)
  assert_true(@laws.law_queue_size_bounded(3, 4))
  assert_true(@laws.law_trace_id_nonzero(1L, 0L, 1L))
}
