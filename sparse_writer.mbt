///|
/// Sparse values preserve date epoch defaults, explicit relations and instance weights.
pub fn write_sparse(
  data : Dataset,
  weights? : AttributeWeights,
  limits~ : Limits = Limits::default(),
) -> String raise ArffError {
  let budget = validated_budget(data, limits)
  if has_dictionary_references(data.rows) {
    // Preflight expansion as parse() will do, but keep the original sparse
    // omissions in the output. A StreamWriter cannot see future records.
    ignore(resolve_dictionary_zero(data.schema.attributes, data.rows, budget))
  }
  let out = BoundedText::new(limits.max_input)
  write_header(data.schema, out, limits, weights)
  for row in data.rows {
    write_row(data.schema.attributes, row, true, out, budget, budget.dates)
  }
  out.to_string()
}
