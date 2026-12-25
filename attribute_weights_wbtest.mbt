///|
test "header weights survive dense, sparse, pull and incremental APIs independently of instance weights" {
  let source = "@relation r\n@attribute x numeric {2.5}\n@attribute 'bag.x' {a} {-2}\n@attribute bag relational {4}\n@attribute x numeric {0.5}\n@end bag\n@data\n7,a,'42,{3}',{6}"
  let weights = AttributeWeights::new()
  let data = parse(source, weights~)
  assert_eq(weights.by_name["x"], 2.5)
  assert_eq(weights.by_name["bag.x"], -2.0)
  assert_eq(weights.by_name["bag"], 4.0)
  assert_eq(weights.children["bag"].by_name["x"], 0.5)
  assert_eq(data.rows[0].weight, 6.0)
  let pull = AttributeWeights::new()
  let reader = Reader::new(source, weights=pull)
  assert_eq(reader.next().unwrap(), data.rows[0])
  assert_eq(pull.by_name["x"], 2.5)
  for sparse in [true, false] {
    let buffer = StringBuilder()
    let writer = StreamWriter::new(
      data.schema,
      fn(t) { buffer.write_string(t) },
      sparse~,
      weights~,
    )
    writer.write(data.rows[0])
    writer.finish()
    let encoded = if sparse {
      write_sparse(data, weights~)
    } else {
      write(data, weights~)
    }
    assert_eq(buffer.to_string(), encoded)
    let captured = AttributeWeights::new()
    let stream = StreamReader::new(weights=captured)
    let rows = []
    for b in @utf8.encode(encoded) {
      stream.feed_utf8([b], fn(row) { rows.push(row) })
    }
    stream.finish(fn(row) { rows.push(row) })
    assert_eq(rows, data.rows)
    assert_eq(captured.by_name["x"], 2.5)
    assert_eq(captured.children["bag"].by_name["x"], 0.5)
    assert_eq(write(data, weights=captured), write(data, weights~))
  }
}

///|
test "attribute weight errors never silently drop or partly publish header metadata" {
  let h = "@relation r\n@attribute n numeric {3}\n"
  let weights = AttributeWeights::new()
  assert_true(
    try {
      ignore(read_schema(h + "@data"))
      false
    } catch {
      Unsupported(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(read_schema(h + "@attribute n numeric\n@data", weights~))
      false
    } catch {
      _ => true
    },
  )
  assert_true(weights.empty())
  let schema = read_schema(h + "@data", weights~)
  assert_eq(weights.by_name["n"], 3.0)
  assert_true(
    try {
      ignore(read_schema(h + "@data", weights~))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
  weights.children["n"] = AttributeWeights::new()
  let mut called = false
  assert_true(
    try {
      ignore(StreamWriter::new(schema, fn(_) { called = true }, weights~))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
  assert_false(called)
  let stale = AttributeWeights::new()
  stale.by_name["old"] = 0.5
  assert_true(
    try {
      ignore(write({ schema, rows: [], }, weights=stale))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
  for suffix in ["{}", "{2,3}", "{bad}", "{2} {3}", "{2", "{2 3}"] {
    assert_true(
      try {
        ignore(
          read_schema(
            "@relation r\n@attribute n numeric " + suffix + "\n@data",
            weights=AttributeWeights::new(),
          ),
        )
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
test "signed zero indices and unicode decimals still obey bounds and ordering" {
  let header = "@relation r\n@attribute n numeric\n@data\n"
  assert_eq(parse(header + "{-０ 3}").rows, parse(header + "{+0 3}").rows)
  for bad in ["-1", "+", "-", "2147483648", "0 1,+0", "０ 1 0"] {
    assert_true(
      try {
        ignore(parse(header + "{" + bad + " 4}"))
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
test "a failed whole-file read does not commit metadata, a stream publishes at data" {
  let weights = AttributeWeights::new()
  let h = "@relation r\n@attribute n numeric {2.5}\n@data\n"
  assert_true(
    try {
      ignore(parse(h + "bad", weights~))
      false
    } catch {
      _ => true
    },
  )
  assert_true(weights.empty())
  let reader = StreamReader::new(weights~)
  reader.feed(h, fn(_) { panic() })
  assert_eq(weights.by_name["n"], 2.5)
  assert_true(
    try {
      reader.feed("bad\n", fn(_) { panic() })
      false
    } catch {
      _ => true
    },
  )
  assert_eq(weights.by_name["n"], 2.5)
}
