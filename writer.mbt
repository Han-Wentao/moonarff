///|
/// Always quote user-controlled words; this preserves literal '?' and comment markers.
fn quote_word(text : String) -> String {
  let out = StringBuilder()
  out.write_char('\'')
  for ch in text {
    match ch {
      '\'' => out.write_string("\\'")
      '\\' => out.write_string("\\\\")
      '\n' => out.write_string("\\n")
      '\r' => out.write_string("\\r")
      '\t' => out.write_string("\\t")
      '\u{0008}' => out.write_string("\\b")
      '\u{000C}' => out.write_string("\\f")
      _ => out.write_char(ch)
    }
  }
  out.write_char('\'')
  out.to_string()
}

///|
fn write_attributes(
  attributes : Array[Attribute],
  out : BoundedText,
  weights : AttributeWeights,
  limits : Limits,
) -> Unit raise ArffError {
  let mut seen = 0
  let mut nested = 0
  for attribute in attributes {
    out.write_string("@attribute " + quote_word(attribute.name) + " ")
    match attribute.kind {
      Numeric => out.write_string("numeric")
      Text => out.write_string("string")
      Date(pattern) =>
        if pattern.length() > limits.max_token &&
          pattern == default_date_format() {
          out.write_string("date")
        } else {
          out.write_string("date " + quote_word(output_token(pattern, limits)))
        }
      Relational(_) => out.write_string("relational")
      Nominal(labels) => {
        out.write_char('{')
        for i, label in labels {
          if i > 0 {
            out.write_char(',')
          }
          out.write_string(quote_word(label))
        }
        out.write_string("}")
      }
    }
    if weights.by_name.get(attribute.name) is Some(weight) {
      seen += 1
      out.write_string(" {" + output_token(number_output(weight), limits) + "}")
    }
    out.write_char('\n')
    if attribute.kind is Relational(children) {
      let child = match weights.children.get(attribute.name) {
        Some(child) => {
          nested += 1
          child
        }
        None => AttributeWeights::new()
      }
      write_attributes(children, out, child, limits)
      out.write_string("@end " + quote_word(attribute.name) + "\n")
    }
  }
  if seen != weights.by_name.length() || nested != weights.children.length() {
    raise Invalid("attribute weight path does not match schema")
  }
}

///|
fn write_header(
  schema : Schema,
  out : BoundedText,
  limits : Limits,
  weights : AttributeWeights?,
) -> Unit raise ArffError {
  // Longest required keyword (and longest type keyword: relational).
  if limits.max_token < "@attribute".length() {
    raise Limit("header token budget")
  }
  out.write_string("@relation " + quote_word(schema.relation) + "\n\n")
  write_attributes(
    schema.attributes,
    out,
    weights.unwrap_or(AttributeWeights::new()),
    limits,
  )
  out.write_string("\n@data\n")
}

///|
fn number_output(n : Double) -> String {
  if n == 0.0 && 1.0 / n < 0.0 {
    "-0.0"
  } else {
    n.to_string()
  }
}

///|
fn output_token(text : String, limits : Limits) -> String raise ArffError {
  if text.length() > limits.max_token {
    raise Limit("formatted token budget")
  }
  text
}

///|
fn cell_text(
  value : Cell,
  attribute : Attribute,
  budget : FormatBudget,
  scope : DateContext,
  column : Int32,
  sparse~ : Bool = false,
) -> String raise ArffError {
  let limits = budget.limits
  match value {
    Missing => "?"
    Number(n) => output_token(number_output(n), limits)
    Label(s) => quote_word(s)
    DateValue(n) =>
      match attribute.kind {
        Date(pattern) =>
          quote_word(
            output_token(
              format_date_in_column(
                n,
                pattern,
                budget.date_start,
                scope.child(column),
              ),
              limits,
            ),
          )
        _ => raise Invalid("date cell schema mismatch")
      }
    DictionaryZero =>
      raise Unsupported(
        "unresolved dictionary index zero cannot be written as a dense value",
      )
    Relation(rows) =>
      match attribute.kind {
        Relational(children) => {
          let out = BoundedText::new(limits.max_token)
          for row in rows {
            // A child can have its own deferred dictionary index zero.
            write_row(
              children,
              row,
              sparse,
              out,
              budget,
              scope.child(column),
              nested=true,
            )
          }
          quote_word(out.to_string())
        }
        _ => raise Invalid("relational cell schema mismatch")
      }
  }
}

///|
fn write_row(
  attributes : Array[Attribute],
  row : Record,
  sparse_output : Bool,
  out : BoundedText,
  budget : FormatBudget,
  scope : DateContext,
  nested~ : Bool = false,
) -> Unit raise ArffError {
  // A child record can need an omission for a deferred dictionary entry
  // or an epoch default that has no lossless dense spelling.
  let sparse = sparse_output &&
    (
      !nested ||
      row.values.contains(DictionaryZero) ||
      row.values.contains(DateValue(0.0))
    )
  if sparse {
    out.write_char('{')
  }
  let mut emitted = false
  for i, cell in row.values {
    let omit = sparse &&
      (match (attributes[i].kind, cell) {
        (Numeric, Number(n)) => n == 0.0 && 1.0 / n > 0.0
        (Date(_), DateValue(n)) => n == 0.0
        (Nominal(labels), Label(s)) => s == labels[0]
        (_, DictionaryZero) => true
        _ => false
      })
    if !omit {
      if emitted {
        out.write_char(',')
      }
      if sparse {
        out.write_string(i.to_string() + " ")
      }
      out.write_string(
        cell_text(cell, attributes[i], budget, scope, i, sparse=sparse_output),
      )
      emitted = true
    }
  }
  if sparse {
    out.write_char('}')
  }
  if row.weight != 1.0 {
    out.write_string(
      ",{" + output_token(number_output(row.weight), budget.limits) + "}",
    )
  }
  out.write_char('\n')
}

///|
/// Materialized output; StreamWriter emits one validated record to a sink at a time.
pub fn write(
  data : Dataset,
  weights? : AttributeWeights,
  limits~ : Limits = Limits::default(),
) -> String raise ArffError {
  let budget = validated_budget(data, limits)
  let out = BoundedText::new(limits.max_input)
  write_header(data.schema, out, limits, weights)
  let rows = resolve_dictionary_zero(data.schema.attributes, data.rows, budget)
  for row in rows {
    write_row(data.schema.attributes, row, false, out, budget, budget.dates)
  }
  out.to_string()
}
