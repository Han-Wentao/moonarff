///|
#derive(Eq)
pub(all) enum TokenKind {
  Word
  Comma
  Open
  Close
  Newline
  End
}

///|
pub extend TokenKind with Eq::{equal, not_equal}

///|
pub(all) struct Token {
  kind : TokenKind
  text : String
  quoted : Bool
  line : Int32
  column : Int32
}

///|
/// Scanner owns a bounded copy of Unicode scalars. Positions are scalar based.
struct Scanner {
  chars : Array[Char]
  mut pos : Int32
  mut line : Int32
  mut column : Int32
  max_token : Int32
  mut leading_space : Bool
}

///|
// A native or JS host may supply a String sliced between the two UTF-16
// code units of a scalar. Never let such a value reach UTF-8 replacement.
fn check_scalar(ch : Char) -> Unit raise ArffError {
  if ch.to_int() >= 0xD800 && ch.to_int() <= 0xDFFF {
    raise Invalid("unpaired Unicode surrogate")
  }
}

///|
fn check_unicode(text : String) -> Unit raise ArffError {
  for ch in text {
    check_scalar(ch)
  }
}

///|
pub fn Scanner::new(
  source : String,
  limits~ : Limits = Limits::default(),
) -> Scanner raise ArffError {
  limits.check()
  if source.length() > limits.max_input {
    raise Limit("input budget")
  }
  let chars : Array[Char] = []
  for ch in source {
    check_scalar(ch)
    chars.push(ch)
  }
  {
    chars,
    pos: 0,
    line: 1,
    column: 1,
    max_token: limits.max_token,
    leading_space: false,
  }
}

///|
fn Scanner::take(self : Scanner) -> Char {
  let ch = self.chars[self.pos]
  self.pos += 1
  if ch == '\n' {
    self.line += 1
    self.column = 1
  } else {
    self.column += 1
  }
  ch
}

///|
fn horizontal(c : Char) -> Bool {
  // Weka's tokenizer separates ASCII 0..32 outside quotes. Keep line
  // terminators for record boundaries and physical line accounting.
  c.to_int() <= 32 && c != '\r' && c != '\n'
}

///|
fn delimiter(c : Char) -> Bool {
  horizontal(c) ||
  c == '\n' ||
  c == '\r' ||
  c == ',' ||
  c == '{' ||
  c == '}' ||
  c == '%'
}

///|
pub fn Scanner::next(self : Scanner) -> Token raise ArffError {
  self.leading_space = false
  while self.pos < self.chars.length() {
    let c = self.chars[self.pos]
    if horizontal(c) {
      self.leading_space = true
      ignore(self.take())
      continue
    }
    if c == '%' {
      while self.pos < self.chars.length() &&
            self.chars[self.pos] != '\n' &&
            self.chars[self.pos] != '\r' {
        ignore(self.take())
      }
      continue
    }
    break
  }
  let line = self.line
  let column = self.column
  if self.pos == self.chars.length() {
    return { kind: End, text: "", quoted: false, line, column, }
  }
  let c = self.take()
  let simple = match c {
    ',' => Some(Comma)
    '{' => Some(Open)
    '}' => Some(Close)
    '\n' | '\r' => Some(Newline)
    _ => None
  }
  if simple is Some(kind) {
    if c == '\r' {
      if self.pos < self.chars.length() && self.chars[self.pos] == '\n' {
        ignore(self.take())
      } else {
        self.line += 1
        self.column = 1
      }
    }
    return { kind, text: "", quoted: false, line, column, }
  }
  let quoted = c == '\'' || c == '"'
  let out = BoundedText::new(self.max_token)
  if !quoted {
    out.write_char(c)
  }
  let mut closed = !quoted
  while self.pos < self.chars.length() {
    let ch = self.chars[self.pos]
    if !quoted && delimiter(ch) {
      break
    }
    if !quoted && (ch == '\'' || ch == '"') {
      raise Syntax(self.line, self.column, "quote must begin a token")
    }
    ignore(self.take())
    if quoted && ch == c {
      closed = true
      break
    }
    if ch == '\n' || ch == '\r' {
      raise Syntax(line, column, "unclosed quoted token")
    }
    if quoted && ch == '\\' {
      if self.pos == self.chars.length() {
        raise Syntax(line, column, "truncated escape")
      }
      let escaped = self.take()
      // A quoted, escaped physical line break is part of this field.
      if escaped == '\r' {
        self.line += 1
        self.column = 1
      }
      match escaped {
        'n' => out.write_char('\n')
        'r' => out.write_char('\r')
        't' => out.write_char('\t')
        'a' => out.write_char('\u{0007}')
        'v' => out.write_char('\u{000B}')
        'b' => out.write_char('\u{0008}')
        'f' => out.write_char('\u{000C}')
        '\\' | '\'' | '"' | '%' => out.write_char(escaped)
        '0'..<='7' => {
          // java.io.StreamTokenizer consumes at most three octal digits,
          // with a third digit only when the first is 0..3 (one byte).
          let mut value = escaped.to_int() - 48
          let max_more = if value <= 3 { 2 } else { 1 }
          for count = 0; count < max_more; count = count + 1 {
            if self.pos >= self.chars.length() {
              break
            }
            let next = self.chars[self.pos]
            if next < '0' || next > '7' {
              break
            }
            ignore(self.take())
            value = value * 8 + next.to_int() - 48
          }
          out.write_char(value.unsafe_to_char())
        }
        _ => out.write_char(escaped)
      }
    } else {
      out.write_char(ch)
    }
  }
  if !closed {
    raise Syntax(line, column, "unclosed quoted token")
  }
  if quoted &&
    self.pos < self.chars.length() &&
    !delimiter(self.chars[self.pos]) {
    raise Syntax(self.line, self.column, "separator required after quote")
  }
  { kind: Word, text: out.to_string(), quoted, line, column, }
}
