///|
test "sparse writer retains missing text and signed zero" {
  let source = "@relation r\n@attribute x numeric\n@attribute c {a,b}\n@attribute t string\n@data\n0,a,'?'\n-0.0,?,''\n?,b,?\n"
  let data = parse(source)
  let encoded = write_sparse(data)
  assert_true(encoded.contains("{2 '?'}"))
  assert_eq(parse(encoded), data)
  match parse(encoded).rows[1].values[0] {
    Number(n) => assert_true(1.0 / n < 0.0)
    _ => fail("negative zero lost")
  }
}

///|
test "empty sparse row preserves defaults" {
  let data = parse(
    "@relation r\n@attribute x numeric\n@attribute c {a,b}\n@data\n0,a\n",
  )
  assert_true(write_sparse(data).contains("{}"))
  assert_eq(parse(write_sparse(data)), data)
}

///|
test "sparse output preserves deferred dictionary zeros inside relations" {
  let header = "@relation r\n@attribute bag relational\n@attribute s string\n@end bag\n@data\n"
  let input = "'{}, {2}',{3}\n"
  let unresolved = parse(header + input)
  guard unresolved.rows[0].values[0] is Relation(inner) else { fail("bag") }
  assert_eq(inner[0].values[0], DictionaryZero)
  assert_eq(inner[0].weight, 2.0)
  assert_eq(unresolved.rows[0].weight, 3.0)
  assert_true(
    try {
      ignore(write(unresolved))
      false
    } catch {
      Unsupported(_) => true
      _ => false
    },
  )
  assert_eq(parse(write_sparse(unresolved)), unresolved)
  let text = StringBuilder()
  let writer = StreamWriter::new(
    unresolved.schema,
    fn(s) { text.write_string(s) },
    sparse=true,
  )
  let stream = StreamReader::new()
  stream.feed(header + input, row => writer.write(row))
  let next = "'later'\n"
  stream.feed(next, row => writer.write(row))
  stream.finish(row => writer.write(row))
  writer.finish()
  let resolved = parse(text.to_string())
  assert_eq(resolved, parse(header + input + next))
  guard resolved.rows[0].values[0] is Relation(items) else { fail("bag") }
  assert_eq(items[0].values[0], Label("later"))
  assert_eq(items[0].weight, 2.0)
  // A dense intermediate child must not discard the sparse policy below it.
  let deep = parse(
    "@relation r\n@attribute a relational\n@attribute b relational\n@attribute s string\n@end b\n@end a\n@data\n\"'{}'\"\n",
  )
  assert_eq(parse(write_sparse(deep)), deep)
}
