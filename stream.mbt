///|
/// Push parser retaining only a bounded header and current logical record.
/// Records are delivered synchronously; caller backpressure requires no row queue.
struct StreamReader {
  weights : AttributeWeights?
  limits : Limits
  budget : FormatBudget
  mut header : BoundedText
  mut line : BoundedText
  mut schema : Schema?
  mut line_number : Int32
  mut previous_cr : Bool
  mut pending_header_cr : Bool
  mut quote : Char?
  mut escaping : Bool
  mut comment : Bool
  mut continuations : Int32
  mut header_remaining : Int32?
  mut failed : Bool
  mut finished : Bool
  mut busy : Bool
  mut utf8_need : Int32
  mut utf8_value : Int32
  mut utf8_min : Int32
}

///|
pub fn StreamReader::new(
  weights? : AttributeWeights,
  limits~ : Limits = Limits::default(),
) -> StreamReader raise ArffError {
  limits.check()
  {
    limits,
    weights,
    budget: FormatBudget::new(limits),
    header: BoundedText::new(limits.max_input),
    line: BoundedText::new(limits.max_input),
    schema: None,
    line_number: 1,
    previous_cr: false,
    pending_header_cr: false,
    quote: None,
    escaping: false,
    comment: false,
    continuations: 0,
    header_remaining: Some(limits.max_input),
    failed: false,
    finished: false,
    busy: false,
    utf8_need: 0,
    utf8_value: 0,
    utf8_min: 0,
  }
}

///|
pub fn StreamReader::schema(self : StreamReader) -> Schema? {
  self.schema.map(copy_schema)
}

///|
/// Units retained in payload buffers, excluding the bounded schema and decoder.
pub fn StreamReader::buffered_units(self : StreamReader) -> Int32 {
  self.header.used + self.line.used
}

///|
fn StreamReader::check_open(self : StreamReader) -> Unit raise ArffError {
  if self.failed {
    raise Invalid("stream reader is failed")
  }
  if self.finished {
    raise Invalid("stream reader is finished")
  }
  if self.busy {
    raise Invalid("reentrant stream operation")
  }
}

///|
fn StreamReader::emit_line(
  self : StreamReader,
  terminated~ : Bool,
  emit : (Record) -> Unit raise ArffError,
) -> Unit raise ArffError {
  let text = self.line.to_string()
  self.line = BoundedText::new(self.limits.max_input)
  // Lexical errors are raised before tokens are returned to the parser.
  let scanner = Scanner::new(text, limits=self.limits)
  scanner.line = self.line_number
  match self.schema {
    None => {
      self.header.write_string(text)
      if terminated {
        self.header.write_char('\n')
      }
      let first = scanner.next()
      if first.kind == Word && !first.quoted && keyword(first.text) == "@data" {
        let schema = read_schema(
          self.header.to_string(),
          weights?=self.weights,
          limits=self.limits,
        )
        self.schema = Some(schema)
        self.header = BoundedText::new(self.limits.max_input)
      }
    }
    Some(schema) =>
      if read_record_tokens(scanner, self.limits) is Some(tokens) {
        emit(
          parse_record_tokens(
            schema.attributes,
            tokens,
            self.budget,
            0,
            self.budget.dates,
          ),
        )
      }
  }
  self.line_number += self.continuations + 1
  self.continuations = 0
  self.quote = None
  self.escaping = false
  self.comment = false
}

///|
fn StreamReader::accept(
  self : StreamReader,
  ch : Char,
  emit : (Record) -> Unit raise ArffError,
) -> Unit raise ArffError {
  // Count the original header, not the normalized text used by read_schema.
  // A CR using the last budget unit is ambiguous until the next character
  // or EOF. Never publish a schema/weight tree for an over-budget CRLF.
  if self.pending_header_cr {
    if ch == '\n' {
      raise Limit("stream header input budget")
    }
    self.pending_header_cr = false
    self.emit_line(emit, terminated=true)
  }
  let continuation = ch == '\n' && self.previous_cr
  if self.header_remaining is Some(left) {
    let units = if ch.to_int() > 65535 { 2 } else { 1 }
    if (self.schema is None || continuation) && units > left {
      raise Limit("stream header input budget")
    }
    self.header_remaining = if self.schema is None {
      Some(left - units)
    } else {
      None
    }
  }
  if continuation {
    self.previous_cr = false
    return
  }
  // Frame records without rescanning the accumulated prefix on each chunk.
  // Only a backslash *inside* a quote can escape one physical newline.
  if ch == '\n' || ch == '\r' {
    if !self.escaping {
      if ch == '\r' && self.schema is None && self.header_remaining == Some(0) {
        self.pending_header_cr = true
        return
      }
      self.previous_cr = ch == '\r'
      self.emit_line(emit, terminated=true)
      return
    }
    self.continuations += 1
  }
  self.previous_cr = false
  if !self.comment {
    match self.quote {
      Some(q) =>
        if self.escaping {
          self.escaping = false
        } else if ch == '\\' {
          self.escaping = true
        } else if ch == q {
          self.quote = None
        }
      None =>
        if ch == '%' {
          self.comment = true
        } else if ch == '\'' || ch == '"' {
          self.quote = Some(ch)
        }
    }
  }
  self.line.write_char(ch)
}

///|
/// Feed already decoded Unicode chunks. Do not split a UTF-16 surrogate pair;
/// arbitrary transport byte boundaries are supported by feed_utf8 instead.
pub fn StreamReader::feed(
  self : StreamReader,
  chunk : String,
  emit : (Record) -> Unit raise ArffError,
) -> Unit raise ArffError {
  self.check_open()
  self.busy = true
  defer {
    self.busy = false
  }
  errdefer {
    self.failed = true
  }
  if self.utf8_need != 0 {
    raise Invalid("cannot mix text with an incomplete UTF-8 sequence")
  }
  for ch in chunk {
    if ch.to_int() >= 55296 && ch.to_int() <= 57343 {
      raise Invalid("unpaired Unicode surrogate")
    }
    self.accept(ch, emit)
  }
}

///|
/// Strict incremental UTF-8 decoder: accepts a split inside any multi-byte scalar.
pub fn StreamReader::feed_utf8(
  self : StreamReader,
  bytes : Bytes,
  emit : (Record) -> Unit raise ArffError,
) -> Unit raise ArffError {
  self.check_open()
  self.busy = true
  defer {
    self.busy = false
  }
  errdefer {
    self.failed = true
  }
  for byte in bytes {
    let b = byte.to_int()
    if self.utf8_need == 0 {
      if b < 128 {
        self.accept(b.unsafe_to_char(), emit)
      } else if b >= 194 && b <= 223 {
        self.utf8_value = b - 192
        self.utf8_need = 1
        self.utf8_min = 128
      } else if b >= 224 && b <= 239 {
        self.utf8_value = b - 224
        self.utf8_need = 2
        self.utf8_min = 2048
      } else if b >= 240 && b <= 244 {
        self.utf8_value = b - 240
        self.utf8_need = 3
        self.utf8_min = 65536
      } else {
        raise Invalid("invalid UTF-8 leading byte")
      }
    } else {
      if b < 128 || b > 191 {
        raise Invalid("invalid UTF-8 continuation")
      }
      self.utf8_value = self.utf8_value * 64 + b - 128
      self.utf8_need -= 1
      if self.utf8_need == 0 {
        let value = self.utf8_value
        if value < self.utf8_min ||
          value > 1114111 ||
          (value >= 55296 && value <= 57343) {
          raise Invalid("noncanonical UTF-8 scalar")
        }
        self.accept(value.unsafe_to_char(), emit)
      }
    }
  }
}

///|
/// Process a final unterminated record. EOF is explicit and idempotent.
pub fn StreamReader::finish(
  self : StreamReader,
  emit : (Record) -> Unit raise ArffError,
) -> Unit raise ArffError {
  if self.failed {
    raise Invalid("stream reader is failed")
  }
  if self.busy {
    raise Invalid("reentrant stream operation")
  }
  if self.finished {
    return
  }
  self.busy = true
  defer {
    self.busy = false
  }
  errdefer {
    self.failed = true
  }
  if self.utf8_need != 0 {
    raise Invalid("truncated UTF-8 at EOF")
  }
  if self.pending_header_cr {
    self.pending_header_cr = false
    self.emit_line(emit, terminated=true)
  } else if self.line.used > 0 {
    self.emit_line(emit, terminated=false)
  }
  if self.schema is None {
    raise Invalid("incomplete header at EOF")
  }
  self.finished = true
}

///|
/// Streaming writer. The sink owns transport, buffering and backpressure.
struct StreamWriter {
  schema : Schema
  budget : FormatBudget
  sink : (String) -> Unit raise ArffError
  sparse : Bool
  mut failed : Bool
  mut finished : Bool
  mut busy : Bool
}

///|
pub fn StreamWriter::new(
  schema : Schema,
  sink : (String) -> Unit raise ArffError,
  sparse~ : Bool = false,
  weights? : AttributeWeights,
  limits~ : Limits = Limits::default(),
) -> StreamWriter raise ArffError {
  validate_schema(schema, limits~)
  let snapshot = copy_schema(schema)
  let header = BoundedText::new(limits.max_input)
  write_header(snapshot, header, limits, weights)
  sink(header.to_string())
  {
    schema: snapshot,
    budget: FormatBudget::new(limits),
    sink,
    sparse,
    failed: false,
    finished: false,
    busy: false,
  }
}

///|
/// Validate an entire nested record before sending any bytes of that record.
pub fn StreamWriter::write(
  self : StreamWriter,
  row : Record,
) -> Unit raise ArffError {
  if self.failed || self.finished || self.busy {
    raise Invalid("stream writer failed, finished or reentrant")
  }
  self.busy = true
  defer {
    self.busy = false
  }
  errdefer {
    self.failed = true
  }
  validate_row(self.schema.attributes, row, self.budget, 0)
  // write_row always appends exactly one LF; the frame limit counts the
  // payload only, just like StreamReader (max_input is capped at 2^28).
  let out = BoundedText::new(self.budget.limits.max_input + 1)
  write_row(self.schema.attributes, row, self.sparse, out, self.budget.limits)
  (self.sink)(out.to_string())
}

///|
pub fn StreamWriter::finish(self : StreamWriter) -> Unit raise ArffError {
  if self.failed || self.busy {
    raise Invalid("stream writer failed or reentrant")
  }
  self.finished = true
}
