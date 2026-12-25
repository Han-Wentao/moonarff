///|
/// Concatenate compatible datasets. Nominal unions must be explicitly enabled.
/// Domain union order is left-first, then previously unseen right labels.
pub fn concatenate(
  left : Dataset,
  right : Dataset,
  union_domains~ : Bool = false,
  limits~ : Limits = Limits::default(),
) -> Dataset raise ArffError {
  let left_budget = validated_budget(left, limits)
  let right_budget = validated_budget(right, limits)
  let width = left.schema.attributes.length()
  if width != right.schema.attributes.length() {
    raise Invalid("concatenate schema width differs")
  }
  if right.rows.length() > limits.max_rows - left.rows.length() ||
    right.rows.length() > limits.max_cells / width - left.rows.length() {
    raise Limit("concatenate row/cell budget")
  }
  let attributes = []
  for i, a in left.schema.attributes {
    let b = right.schema.attributes[i]
    if a.name != b.name {
      raise Invalid("concatenate column order or names differ")
    }
    let kind = match (a.kind, b.kind) {
      (Numeric, Numeric) => Numeric
      (Text, Text) => Text
      (Date(a), Date(b)) =>
        if a == b {
          Date(a)
        } else {
          raise Invalid("date formats differ")
        }
      (Relational(a), Relational(b)) =>
        if a == b {
          Relational(a.map(copy_attribute))
        } else {
          raise Invalid("nested relation schemas differ")
        }
      (Nominal(xs), Nominal(ys)) => {
        if !union_domains && xs != ys {
          raise Invalid(
            "nominal declaration order differs; explicit union required",
          )
        }
        let labels = xs.copy()
        let seen : Map[String, Bool] = Map([])
        for x in xs {
          seen[x] = true
        }
        for y in ys {
          if !seen.contains(y) {
            labels.push(y)
            seen[y] = true
          }
        }
        Nominal(labels)
      }
      _ => raise Invalid("concatenate column types differ")
    }
    attributes.push({ name: a.name, kind, })
  }
  // Index zero belongs to a source file, never to the combined table.
  let rows = resolve_dictionary_zero(
    left.schema.attributes,
    left.rows,
    left_budget,
  )
  let tail = resolve_dictionary_zero(
    right.schema.attributes,
    right.rows,
    right_budget,
  )
  for row in tail {
    rows.push(row)
  }
  check_dictionary_merge(attributes, rows)
  let result = {
    schema: { relation: left.schema.relation, attributes, },
    rows,
  }
  validate(result, limits~)
  result
}

///|
// After per-source resolution, an unresolved reference may coexist only
// with missing values or other unresolved references at the same path.
fn check_dictionary_merge(
  attributes : Array[Attribute],
  rows : Array[Record],
) -> Unit raise ArffError {
  for i, attribute in attributes {
    match attribute.kind {
      Text | Relational(_) => {
        let mut unresolved = false
        let mut defined = false
        let nested = []
        for row in rows {
          match row.values[i] {
            Missing => ()
            DictionaryZero => unresolved = true
            Relation(children) => {
              defined = true
              for child in children {
                nested.push(child)
              }
            }
            _ => defined = true
          }
          if unresolved && defined {
            raise Unsupported(
              "concatenation would rebind an unresolved dictionary: " +
              attribute.name,
            )
          }
        }
        if attribute.kind is Relational(children) && !nested.is_empty() {
          check_dictionary_merge(children, nested)
        }
      }
      _ => ()
    }
  }
}
