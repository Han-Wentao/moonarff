///|
fn byte_records(input : String) -> Dataset raise ArffError {
  let reader = StreamReader::new()
  let rows = []
  for byte in @utf8.encode(input) {
    reader.feed_utf8([byte], fn(r) { rows.push(r) })
  }
  reader.finish(fn(r) { rows.push(r) })
  { schema: reader.schema().unwrap(), rows, }
}

///|
test "unquoted backslashes are literal even before a delimiter, comment or EOF" {
  let header = "@relation r\n@attribute s string\n@data\n"
  for sep in ["\n", "\r", "\r\n"] {
    let input = header +
      "left\\" +
      sep +
      "right\\% ignored ' \\" +
      sep +
      "\\a\\101\\q\\"
    let data = parse(input)
    assert_eq(data.rows.map(fn(r) { r.values[0] }), [
      Label("left\\"),
      Label("right\\"),
      Label("\\a\\101\\q\\"),
    ])
    assert_eq(byte_records(input), data)
    assert_eq(parse(write_sparse(data)), data)
  }
  let path = parse(
    "@relation r\n@attribute s string\n@attribute n numeric\n@data\nC:\\temp\\new\\,2",
  )
  assert_eq(path.rows[0].values, [Label("C:\\temp\\new\\"), Number(2.0)])
  let nominal = parse("@relation r\n@attribute s {abq,ab\\q}\n@data\nab\\q")
  assert_eq(nominal.rows[0].values, [Label("ab\\q")])
}

///|
test "physical continuations respect quotes, comments, escapes and line numbers" {
  for sep in ["\n", "\r"] {
    let input = "@relation 'r\\" +
      sep +
      "x'\n@attribute s string\n@data\n'😀%\\" +
      sep +
      "two',{3}\n'done\\\\' % \\" +
      sep +
      "'end'"
    let data = byte_records(input)
    assert_eq(data, parse(input))
    assert_eq(data.schema.relation, "r" + sep + "x")
    assert_eq(data.rows.length(), 3)
    assert_eq(data.rows[0].weight, 3.0)
    assert_eq(data.rows[0].values, [Label("😀%" + sep + "two")])
    assert_eq(data.rows[1].values, [Label("done\\")])
    assert_true(
      try {
        ignore(byte_records(input + "\n'bad"))
        false
      } catch {
        Syntax(9, 1, _) => true
        _ => false
      },
    )
  }
  for tail in ["'ab\ncd'", "'ab\\\r\ncd'", "'ab\\\n"] {
    let input = "@relation r\n@attribute s string\n@data\n" + tail
    assert_true(
      try {
        ignore(parse(input))
        false
      } catch {
        Syntax(_, _, _) => true
        _ => false
      },
    )
    assert_true(
      try {
        ignore(byte_records(input))
        false
      } catch {
        Syntax(_, _, _) => true
        _ => false
      },
    )
  }
}

///|
test "TAB separates dense fields but not quoted text or sparse index and value" {
  let h = "@relation r\n@attribute s string\n@attribute n numeric\n@attribute a {a,b}\n@data\n"
  let input = h + "'a\tb'\t2,\tb,{2.5}\n?\t\t3\ta\n{0\tvalue,1\t4,2\tb}"
  let d = parse(input)
  assert_eq(d, byte_records(input))
  assert_eq(d, parse(h + "'a\\tb',2,b,{2.5}\n?,3,a\nvalue,4,b"))
  assert_true(
    try {
      ignore(parse(h + "x\t1"))
      false
    } catch {
      Syntax(_, _, _) => true
      _ => false
    },
  )
}

///|
test "concatenation resolves each source separately before union and projection" {
  let a = byte_records(
    "@relation a\n@attribute k {a,b}\n@attribute s string\n@data\na,red,{2}\n",
  )
  let b = byte_records(
    "@relation b\n@attribute k {c,a}\n@attribute s string\n@data\n{0 c},{3}\nc,blue,{4}",
  )
  let merged = concatenate(a, b, union_domains=true)
  let data = rename(project(merged, ["s", "k"]), Map([("s", "name")]))
  assert_eq(data.rows.map(fn(r) { r.values[0] }), [
    Label("red"),
    Label("blue"),
    Label("blue"),
  ])
  assert_eq(data.rows.map(fn(r) { r.weight }), [2.0, 3.0, 4.0])
  assert_eq(parse(write(data)), data)
  assert_eq(parse(write_sparse(data)), data)
  assert_eq(b.rows[0].values[1], DictionaryZero)
}

///|
test "unbound references cannot borrow a text, relation or nested source dictionary" {
  for
    (schema, omission, value) in [
      ("s string", "{}", "Bob"),
      (
        "bag relational\n@attribute n numeric\n@end bag", "{},{2}", "'7,{0.5}',{3}",
      ),
      ("bag relational\n@attribute s string\n@end bag", "'{}'", "'Bob'"),
      (
        "b relational\n@attribute c relational\n@attribute s string\n@end c\n@end b",
        "'\"{}\"'", "'\"Bob\"'",
      ),
    ] {
    let h = "@relation r\n@attribute " + schema + "\n@data\n"
    let a = parse(h + omission)
    let b = parse(h + value)
    for pair in [(a, b), (b, a)] {
      let (x, y) = pair
      assert_true(
        try {
          ignore(concatenate(x, y))
          false
        } catch {
          Unsupported(_) => true
          _ => false
        },
      )
    }
    let safe = concatenate(a, parse(h + "?"))
    assert_eq(parse(write_sparse(safe)), safe)
  }
}

///|
test "formatted number, weight and date budgets reject whole rows before the sink" {
  let limits = Limits::{ ..Limits::default(), max_token: 10, }
  for
    s in [
      "d date 'MMMM yyyy'\n@data\n'Sep 2024'", "n numeric\n@data\n1.2345e-6", "n numeric\n@data\n1,{1.2345e-6}",
    ] {
    let data = parse("@relation r\n@attribute " + s, limits~)
    assert_true(
      try {
        ignore(write(data, limits~))
        false
      } catch {
        Limit(_) => true
        _ => false
      },
    )
    assert_true(
      try {
        ignore(write_sparse(data, limits~))
        false
      } catch {
        Limit(_) => true
        _ => false
      },
    )
    for sparse in [false, true] {
      let chunks = []
      let w = StreamWriter::new(
        data.schema,
        fn(t) { chunks.push(t) },
        sparse~,
        limits~,
      )
      assert_true(
        try {
          w.write(data.rows[0])
          false
        } catch {
          Limit(_) => true
          _ => false
        },
      )
      assert_eq(chunks.length(), 1)
    }
    let exact = {
      ..limits,
      max_token: if s.has_prefix("d") {
        14
      } else {
        12
      },
    }
    assert_eq(parse(write(data, limits=exact), limits=exact), data)
  }
  let pattern = parse(
    "@relation r\n@attribute d date 'yyyy-MM-dd XXX'\n@data\n?",
  )
  assert_true(
    try {
      ignore(write(pattern, limits~))
      false
    } catch {
      Limit(_) => true
      _ => false
    },
  )
}

///|
test "features never produce a non-finite matrix and single missing CSV rows survive" {
  let h = "@relation r\n@attribute x numeric\n@data\n"
  let plan = fit_features(read_schema(h))
  for text in ["Infinity", "-Infinity", "1e999"] {
    let data = parse(h + text)
    assert_eq(parse(write(data)), data)
    assert_true(
      try {
        ignore(encode_features(plan, data))
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
  }
  let data = parse(h + "1\nNaN\n2")
  let batch = encode_features(plan, data)
  assert_eq(decode_features(plan, batch), data)
  assert_eq(features_csv(plan, batch), "f0\r\n1\r\n\"\"\r\n2\r\n")
}

///|
test "date matrices validate precision and calendar representation before CSV output" {
  let schema = read_schema(
    "@relation r\n@attribute d date 'yyyy-MM-dd'\n@data\n",
  )
  let plan = fit_features(schema)
  for value in [0.5, 1.0] {
    let batch : FeatureBatch = { values: [[value]], missing: [[false]], }
    assert_true(
      try {
        validate_features(plan, batch)
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
    assert_true(
      try {
        ignore(features_csv(plan, batch))
        false
      } catch {
        Invalid(_) => true
        _ => false
      },
    )
  }
  validate_features(plan, {
    values: [[0.0], [0.0]],
    missing: [[true], [false]],
  })
  let date = parse(
    "@relation r\n@attribute d date 'yyyy-MM-dd XXX'\n@data\n'2024-01-01 +08:00'",
  )
  let out = write(date)
  assert_true(out.contains("'2024-01-01 +08:00'"))
  assert_eq(parse(out), date)
}

///|
test "sample variance distinguishes the last finite result from true overflow" {
  let h = "@relation r\n@attribute n numeric\n@data\n"
  let a = parse(
    h +
    "-1.1611502276392735e154\n-1.1611502276392735e154\n1.1611502276392735e154",
  )
  guard profile(a).columns[0] is NumericProfile(summary) else {
    fail("numeric")
  }
  assert_eq(summary.sample_variance, Some(1.7976931348623157e308))
  let b = parse(
    h + "-1.1726995550334708e154\n-1.125791572832132e154\n1.172699555033471e154",
  )
  assert_true(
    try {
      ignore(profile(b))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}

///|
test "unpaired UTF-16 is rejected at text and typed boundaries before transport" {
  let h = "@relation r\n@attribute s string\n@data\n"
  let good = parse(h + "'x😀y'")
  assert_eq(parse(write(good)), good)
  for i in 0..<2 {
    // Simulate a JS string supplied by a host that sliced a surrogate pair.
    let broken = "😀".unsafe_substring(start=i, end=i + 1)
    assert_eq(broken.length(), 1)
    let text = "x" + broken + "y"
    let row : Record = { values: [Label(text)], weight: 1.0, }
    let data : Dataset = { schema: good.schema, rows: [row], }
    let attr : Attribute = { name: "s", kind: Text, }
    for api in 0..<14 {
      let rejected = try {
        match api {
          0 => ignore(Scanner::new(text))
          1 => ignore(parse(h + "'" + text + "'"))
          2 => validate(data)
          3 => ignore(write(data))
          4 => ignore(write_sparse(data))
          5 => validate_schema({ relation: text, attributes: [attr], })
          6 =>
            validate_schema({
              relation: "r",
              attributes: [{ ..attr, name: text, }],
            })
          7 =>
            validate_schema({
              relation: "r",
              attributes: [{ ..attr, kind: Nominal([text]), }],
            })
          8 =>
            validate_schema({
              relation: "r",
              attributes: [{ ..attr, kind: Date("yyyy'" + broken + "'"), }],
            })
          9 => ignore(parse_date("2024" + broken, "yyyy"))
          10 => ignore(format_date(0.0, "yyyy'" + broken + "'"))
          11 => {
            let reader = StreamReader::new()
            reader.feed(h + text, fn(_) { () })
          }
          12 => ignore(profile(data))
          _ => validate_record(data.schema, row)
        }
        false
      } catch {
        Invalid(_) => true
        _ => false
      }
      assert_true(rejected)
    }
    for sparse in [false, true] {
      let out = StringBuilder()
      let stream = StreamWriter::new(
        data.schema,
        fn(s) { out.write_string(s) },
        sparse~,
      )
      let header = out.to_string()
      let refused = try {
        stream.write(row)
        false
      } catch {
        Invalid(_) => true
        _ => false
      }
      assert_true(refused)
      assert_eq(out.to_string(), header)
    }
  }
}

///|
test "sparse index and value use Weka separators without accepting redundant commas" {
  let h = "@relation r\n@attribute n numeric\n@attribute s string\n@data\n"
  let src = h +
    "{0,7 1,'a,b'},{2}\n{'0' 7,1 '?' }\n{\"0\",7,1 'x'}\n{0 7,'1',?}"
  let data = parse(src)
  assert_eq(data.rows[0].weight, 2.0)
  for i, label in [Label("a,b"), Label("?"), Label("x"), Missing] {
    assert_eq(data.rows[i].values, [Number(7.0), label])
  }
  assert_eq(byte_records(src), data)
  assert_eq(parse(write_sparse(data)), data)
  let nested = "@relation r\n@attribute b relational\n@attribute n numeric\n@end b\n@data\n{0,\"{'0',7}\"}"
  assert_eq(parse(nested), byte_records(nested))
  assert_eq(
    parse(nested).rows[0].values[0],
    Relation([{ values: [Number(7.0)], weight: 1.0, }]),
  )
  for
    row in [
      "{0,}", "{0,,7}", "{0,7,}", "{0,7,,1 x}", "{,0,7}", "{0,7 1,}", "{'0',7 0 9}",
      "{'-1',7}", "{0,7},{2,}",
    ] {
    let rejected = try {
      ignore(parse(h + row))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}

///|
test "relational terminators ignore case without renaming the attribute" {
  let prefix = "@relation r\n@attribute Samples relational\n@attribute z numeric\n@end "
  let body = "\n@data\n'1.5'\n"
  let expected = parse(prefix + "Samples" + body)
  let mixed = prefix + "sAMPles" + body
  assert_eq(parse(mixed), expected)
  assert_eq(byte_records(mixed), expected)
  assert_eq(parse(write_sparse(parse(mixed))), expected)
  assert_true(
    (Some(parse(prefix + "sample" + body)) catch { _ => None }) is None,
  )
}
