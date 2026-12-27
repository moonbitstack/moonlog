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

///|
pub fn law_breaker_backoff_bounded(
  gap : Int64,
  longest : Int64,
) -> Int64 where {
  proof_require: gap >= 0L && longest >= 0L,
  proof_ensure: res => res >= 0L && res <= longest,
} {
  if gap > longest {
    longest
  } else {
    gap
  }
}

///|
pub fn law_limit_bucket_bounded(
  level : Int64,
  added : Int64,
  burst : Int64,
) -> Int64 where {
  proof_require: level >= 0L && added >= 0L && burst >= 1L,
  proof_ensure: res => res >= 0L && res <= burst,
} {
  let next = level + added
  if next > burst {
    burst
  } else {
    next
  }
}

///|
pub fn law_queue_size_bounded(
  count : Int32,
  size : Int32,
) -> Bool where {
  proof_require: size >= 1 && count >= 0 && count < size,
  proof_ensure: res => res == true,
} {
  count + 1 <= size
}

///|
pub fn law_trace_id_nonzero(
  hi : Int64,
  lo : Int64,
  span : Int64,
) -> Bool where {
  proof_require: (hi != 0L || lo != 0L) && span != 0L,
  proof_ensure: res => res == true,
} {
  (hi != 0L || lo != 0L) && span != 0L
}
