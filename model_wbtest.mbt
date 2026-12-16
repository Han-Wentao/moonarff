///|
test "typed schema validation and missing cells" {
  let schema = Schema::{
    relation: "sample",
    attributes: [
      { name: "x", kind: Numeric, },
      { name: "class", kind: Nominal(["yes", "no"]), },
    ],
  }
  validate({ schema, rows: [{ weight: 1.0, values: [Number(2.0), Missing], }], })
  assert_eq(schema.index_of("class"), Some(1))
  assert_eq(schema.index_of("absent"), None)
}

///|
test "reject invalid domain and incompatible cells" {
  let schema = Schema::{
    relation: "r",
    attributes: [{ name: "class", kind: Nominal(["yes"]), }],
  }
  let bad = try {
    validate_record(schema, { weight: 1.0, values: [Label("no")], })
    false
  } catch {
    _ => true
  }
  assert_true(bad)
  let duplicate = try {
    validate_schema({
      relation: "r",
      attributes: [{ name: "a", kind: Nominal(["x", "x"]), }],
    })
    false
  } catch {
    _ => true
  }
  assert_true(duplicate)
}

///|
test "dictionary defaults reject malformed public input without indexing" {
  let schema = Schema::{
    relation: "r",
    attributes: [{ name: "s", kind: Text, }],
  }
  let short = try {
    ignore(resolve_dictionary_defaults(schema, [{ values: [], weight: 1.0, }]))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(short)
}

///|
test "dictionary defaults validate nested values schema and aggregate budgets" {
  let schema = Schema::{
    relation: "r",
    attributes: [
      { name: "children", kind: Relational([{ name: "s", kind: Text, }]), },
    ],
  }
  for
    values in [
      [Relation([{ values: [], weight: 1.0, }])],
      [Relation([{ values: [Number(1.0)], weight: 1.0, }])],
    ] {
    let rejected = try {
      ignore(resolve_dictionary_defaults(schema, [{ values, weight: 1.0, }]))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
  let bad_schema = try {
    ignore(resolve_dictionary_defaults({ relation: "", attributes: [], }, []))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(bad_schema)
  let rows = [
    {
      values: [Relation([{ values: [Label("x")], weight: 1.0, }])],
      weight: 1.0,
    },
  ]
  let small = Limits::{ ..Limits::default(), max_cells: 1, }
  let over_budget = try {
    ignore(resolve_dictionary_defaults(schema, rows, limits=small))
    false
  } catch {
    Limit(_) => true
    _ => false
  }
  assert_true(over_budget)
}

///|
test "resolved relation defaults own independent nested records" {
  let source = "@relation r\n@attribute bag relational\n@attribute n numeric\n@end bag\n@data\n{}\n{0 '7'}\n{}\n"
  let data = parse(source)
  match data.rows[0].values[0] {
    Relation(items) => items[0].values[0] = Number(8.0)
    _ => fail("missing bag")
  }
  for i in [1, 2] {
    assert_eq(data.rows[i].values, [
      Relation([{ values: [Number(7.0)], weight: 1.0, }]),
    ])
  }
}

///|
test "resolved relation defaults charge every expanded row and cell" {
  let source = "@relation r\n@attribute bag relational\n@attribute n numeric\n@attribute x numeric\n@end bag\n@data\n{}\n{0 '7,8'}\n"
  let reader = StreamReader::new()
  let rows : Array[Record] = []
  reader.feed(source, fn(row) { rows.push(row) })
  reader.finish(fn(row) { rows.push(row) })
  let schema = read_schema(source)
  let exact = Limits::{ ..Limits::default(), max_rows: 4, max_cells: 6, }
  let expected = parse(source, limits=exact)
  assert_eq(
    resolve_dictionary_defaults(schema, rows, limits=exact),
    expected.rows,
  )
  assert_eq(parse(write({ schema, rows, }, limits=exact)), expected)
  for
    limits in [
      Limits::{ ..exact, max_rows: 3, },
      Limits::{ ..exact, max_cells: 5, },
    ] {
    for mode in 0..<3 {
      let refused = try {
        if mode == 0 {
          ignore(parse(source, limits~))
        } else if mode == 1 {
          ignore(resolve_dictionary_defaults(schema, rows, limits~))
        } else {
          ignore(write({ schema, rows, }, limits~))
        }
        false
      } catch {
        Limit(_) => true
        _ => false
      }
      assert_true(refused)
      assert_true(rows[0].values[0] is DictionaryZero)
    }
  }
}

///|
test "outer defaults include already resolved inner defaults in their budget" {
  let schema = read_schema(
    "@relation r\n@attribute a relational\n@attribute b relational\n@attribute n numeric\n@end b\n@end a\n@data\n",
  )
  let wrap = fn(cell : Cell) -> Record { { values: [cell], weight: 1.0, } }
  let rows = [
    wrap(DictionaryZero),
    wrap(Relation([wrap(DictionaryZero)])),
    wrap(Relation([wrap(Relation([wrap(Number(7.0))]))])),
  ]
  // Five explicit rows and one explicit leaf become three complete trees.
  let limits = Limits::{ ..Limits::default(), max_rows: 9, max_cells: 9, }
  let resolved = resolve_dictionary_defaults(schema, rows, limits~)
  assert_eq(resolved, [rows[2], rows[2], rows[2]])
  for
    small in [
      Limits::{ ..limits, max_rows: 8, },
      Limits::{ ..limits, max_cells: 8, },
    ] {
    assert_true(
      try {
        ignore(resolve_dictionary_defaults(schema, rows, limits=small))
        false
      } catch {
        Limit(_) => true
        _ => false
      },
    )
  }
  guard resolved[0].values[0] is Relation(children) else {
    fail("outer relation")
  }
  guard children[0].values[0] is Relation(leaves) else {
    fail("inner relation")
  }
  leaves[0].values[0] = Missing
  assert_eq(resolved[1], rows[2])
  assert_eq(resolved[2], rows[2])
  assert_true(rows[0].values[0] is DictionaryZero)
}
