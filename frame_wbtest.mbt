///|
test "slicing a deferred string resolves against the full input before dropping rows" {
  let source = "@relation r\n@attribute s string\n@data\n{}\nblue\n"
  let reader = Reader::new(source)
  let d : Dataset = {
    schema: reader.schema(),
    rows: [reader.next().unwrap(), reader.next().unwrap()],
  }
  assert_eq(d.rows[0].values, [DictionaryZero])
  let part = slice_rows(d, 0, 1)
  assert_eq(part.rows[0].values, [Label("blue")])
  assert_eq(parse(write_sparse(part)), part)
  assert_eq(d.rows[0].values, [DictionaryZero])
}

///|
test "stream frame exactly at the limit does not charge its terminator" {
  let line = "'12345678901234567890123456789012345678901234567890123456789012'"
  let input = "@relation r\n@attribute x string\n@data\n" + line + "\n"
  let limits = Limits::{ ..Limits::default(), max_input: line.length(), }
  let stream = StreamReader::new(limits~)
  let rows = []
  stream.feed(input, fn(row) { rows.push(row) })
  stream.finish(fn(row) { rows.push(row) })
  let parts = []
  let sink = StreamWriter::new(
    stream.schema().unwrap(),
    fn(s) { parts.push(s) },
    limits~,
  )
  sink.write(rows[0])
  sink.finish()
  assert_eq(parts[1], line + "\n")
}

///|
test "implicit date pattern does not consume an input token" {
  let limits = Limits::{ ..Limits::default(), max_token: 10, }
  let d = parse("@relation d\n@attribute d date\n@data\n?\n", limits~)
  assert_eq(d.rows[0].values, [Missing])
  assert_eq(parse(write(d, limits~), limits~), d)
}

///|
test "materialized sparse output respects the eventual expanded row limit" {
  let reader = Reader::new(
    "@relation r\n@attribute b relational\n@attribute x numeric\n@end b\n@data\n{}\n'7'\n",
  )
  let d : Dataset = {
    schema: reader.schema(),
    rows: [reader.next().unwrap(), reader.next().unwrap()],
  }
  let limits = Limits::{ ..Limits::default(), max_rows: 3, }
  let rejected = try {
    ignore(write_sparse(d, limits~))
    false
  } catch {
    Limit(_) => true
    _ => false
  }
  assert_true(rejected)
  let enough = { ..limits, max_rows: 4, }
  let out = write_sparse(d, limits=enough)
  assert_eq(
    parse(out, limits=enough).rows,
    resolve_dictionary_defaults(d.schema, d.rows, limits=enough),
  )
}
