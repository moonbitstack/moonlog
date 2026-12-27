// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The subject a batch is mailed under.
pub fn Mail::subject_for(self : Mail, batch : Array[Held]) -> String {
  let highest = highest_of(batch)
  let target = if batch.length() > 0 { batch[0].target } else { "" }
  let out = StringBuilder()
  let chars = self.subject.to_array()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '{' {
      let mut end = i + 1
      while end < chars.length() && chars[end] != '}' {
        end = end + 1
      }
      if end < chars.length() {
        let name = self.subject[i + 1:end].to_owned()
        match name {
          "count" => out.write_string(batch.length().to_string())
          "records" => {
            let noun = if batch.length() == 1 { " record" } else { " records" }
            out.write_string(batch.length().to_string() + noun)
          }
          "level" => out.write_string(highest.name().to_upper())
          "target" => out.write_string(target)
          _ => out.write_string(self.subject[i:end + 1].to_owned())
        }
        i = end + 1
        continue
      }
    }
    out.write_char(chars[i])
    i = i + 1
  }
  out.to_string()
}

///|
fn highest_of(batch : Array[Held]) -> @moonlog.Level {
  let mut highest = @moonlog.trace
  for item in batch {
    if item.level.value > highest.value {
      highest = item.level
    }
  }
  highest
}

///|
/// The plain text body: one line per record, as the slots wrote them.
pub fn Mail::text_for(_self : Mail, batch : Array[Held]) -> String {
  let out = StringBuilder()
  for item in batch {
    out.write_string(item.line)
    out.write_string("\n")
  }
  out.to_string()
}

///|
/// The HTML body: the same lines in a table, with the fields that came with
/// them, so an inbox shows the same thing a console does.
pub fn Mail::html_for(_self : Mail, batch : Array[Held]) -> String {
  let out = StringBuilder()
  out.write_string(
    "<table cellspacing=\"0\" cellpadding=\"4\"><thead><tr>" +
    "<th align=\"left\">time</th><th align=\"left\">level</th>" +
    "<th align=\"left\">target</th><th align=\"left\">message</th>" +
    "<th align=\"left\">fields</th></tr></thead><tbody>",
  )
  for item in batch {
    out.write_string("<tr><td>")
    out.write_string(escaped(stamp_of(item.at)))
    out.write_string("</td><td>")
    out.write_string(escaped(item.level.name().to_upper()))
    out.write_string("</td><td>")
    out.write_string(escaped(item.target))
    out.write_string("</td><td>")
    out.write_string(escaped(record_message(item.line, item.target)))
    out.write_string("</td><td>")
    let mut first = true
    for pair in item.fields {
      if !first {
        out.write_string("<br/>")
      }
      first = false
      out.write_string(escaped(pair.0))
      out.write_string("=")
      out.write_string(escaped(pair.1.to_text()))
    }
    out.write_string("</td></tr>")
  }
  out.write_string("</tbody></table>")
  out.to_string()
}

///|
fn record_message(line : String, target : String) -> String {
  let needle = target + ": "
  match line.find(needle) {
    Some(at) => line[at + needle.length():].to_owned()
    None => line
  }
}

///|
fn stamp_of(at : Int64) -> String {
  let out = StringBuilder()
  @moonlog.Clock::Utc.write(out, at, 0)
  out.to_string()
}

///|
fn escaped(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    match c {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '"' => out.write_string("&quot;")
      '\'' => out.write_string("&#39;")
      _ => out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// The mail a batch becomes, ready to encode.
pub fn Mail::letter(
  self : Mail,
  batch : Array[Held],
) -> @moonmail.Message raise @moonmail.Refused {
  let sender = @moonmail.Mailbox::new(self.from)
  let recipients : Array[@moonmail.Address] = []
  for address in self.to {
    recipients.push(@moonmail.Address::Mailbox(@moonmail.Mailbox::new(address)))
  }
  let at = if batch.length() > 0 { batch[0].at } else { (self.clock)() }
  @moonmail.Message::new(
    from=sender,
    to=recipients,
    subject=self.subject_for(batch),
    text=self.text_for(batch),
    html=self.html_for(batch),
    date=@moondate.Moment::of_epoch(
      at / 1_000_000_000L,
      nano=(at % 1_000_000_000L).to_int(),
    ),
  )
}

///|
/// The mail the pending records would become, without sending it.
pub fn Mail::draft(self : Mail) -> @moonmail.Message raise @moonmail.Refused {
  let count = if self.held.length() > self.at_most {
    self.at_most
  } else {
    self.held.length()
  }
  let batch : Array[Held] = []
  for i in 0..<count {
    batch.push(self.held[i])
  }
  self.letter(batch)
}
