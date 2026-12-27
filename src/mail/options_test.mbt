// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "MailOptions::resolve uses moonknob precedence" {
  let base = @mail.MailOptions::default()
  let resolved = @mail.MailOptions::resolve(
    config=base,
    subject="ALERT {count}",
    level=@moonlog.warn,
    at_most=50,
  )
  assert_eq(resolved.subject, "ALERT {count}")
  assert_true(resolved.level == @moonlog.warn)
  assert_eq(resolved.at_most, 50)
  let base_wins = @mail.MailOptions::resolve(config=base, at_most=50, wins=Base)
  assert_eq(base_wins.at_most, @mail.at_most_default)
}
