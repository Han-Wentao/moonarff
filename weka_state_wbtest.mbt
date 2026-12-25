///|
test "Weka reuses the last named zone per date column, not an offset or global alias" {
  let header = "@relation r\n@attribute d date 'yyyy-MM-dd z'\n@attribute e date 'yyyy-MM-dd z'\n@data\n"
  let src = header +
    "'2024-01-01 China Standard Time','2024-01-01 CST'\n?,?\n'2024-01-01 GMT+02:00',?\n{0 '2024-01-01 CST',1 '2024-01-01 CST'}"
  let reader = Reader::new(src)
  let china = DateValue(1704038400000.0)
  let us = DateValue(1704088800000.0)
  assert_eq(reader.next().unwrap().values, [china, us])
  assert_eq(parse(header + "'2024-01-01 CST',?").rows[0].values, [us, Missing])
  ignore(reader.next())
  assert_eq(reader.next().unwrap().values, [DateValue(1704060000000.0), Missing])
  assert_eq(reader.next().unwrap().values, [china, us])
  assert_eq(parse(src).rows[3].values, [china, us])
  assert_eq(byte_records(src), parse(src))
}

///|
test "nested date context is shared only along one schema path" {
  let src = "@relation r\n@attribute bag relational\n@attribute d date 'yyyy-MM-dd z'\n@end bag\n@data\n\"'2024-01-01 India Standard Time'\"\n\"'2024-01-01 IST'\""
  let data = parse(src)
  assert_eq(data.rows[0].values, [
    Relation([{ values: [DateValue(1704047400000.0)], weight: 1.0, }]),
  ])
  assert_eq(data.rows[1], data.rows[0])
  assert_eq(byte_records(src), data)
}

///|
test "Weka skips horizontal blanks before offsets and accepts ASCII offset digits only" {
  assert_eq(
    parse_date("2024-01-01 08:20:00  +08:00", "yyyy-MM-dd HH:mm:ss XXX"),
    1704068400000.0,
  )
  assert_eq(parse_date("2024-01-01 \tPST", "yyyy-MM-dd z"), 1704096000000.0)
}

///|
test "offset digits are not calendar field digits" {
  for
    (zone, pattern) in [
      ("+０８:００", "XXX"),
      ("+０８００", "Z"),
      ("GMT+08:００", "z"),
      ("GMT+:00", "z"),
    ] {
    assert_true(
      try {
        ignore(parse_date("2024-01-01 " + zone, "yyyy-MM-dd " + pattern))
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
test "reuse of a feature plan revalidates every domain label under tighter limits" {
  let data = parse("@relation r\n@attribute n {a,verylonglabel}\n@data\na")
  let plan = fit_features(data.schema)
  let batch = encode_features(plan, data)
  let limits = { ..Limits::default(), max_token: 10, }
  assert_true(
    try {
      validate_features(plan, batch, limits~)
      false
    } catch {
      Limit(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(feature_dictionary_csv(plan, limits~))
      false
    } catch {
      Limit(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(features_csv(plan, batch, limits~))
      false
    } catch {
      Limit(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(decode_features(plan, batch, limits~))
      false
    } catch {
      Limit(_) => true
      _ => false
    },
  )
  let exact = { ..limits, max_token: 13, }
  validate_features(plan, batch, limits=exact)
  ignore(feature_dictionary_csv(plan, limits=exact))
}

///|
test "Weka horizontal separators do not split quoted strings or sparse pairs" {
  let input = "@relation r\n@attribute x {zero\tone two}\n@attribute y string\n@data\none 'two words' {2.5}\n{+0 one\t１ 'two words'}\t{2.5}"
  let data = parse(input)
  assert_eq(data.rows[0], {
    values: [Label("one"), Label("two words")],
    weight: 2.5,
  })
  assert_eq(data.rows[0], data.rows[1])
  assert_eq(byte_records(input), data)
  assert_eq(parse(write_sparse(data)), data)
}

///|
test "a relaxed training relation cannot bypass stricter inference limits" {
  let training = read_schema(
    "@relation long_training_name\n@attribute x numeric\n@data",
  )
  let data = parse("@relation r\n@attribute x numeric\n@data\n42")
  let plan = fit_features(training)
  let batch = encode_features(plan, data)
  let limits = { ..Limits::default(), max_token: 10, }
  assert_true(
    try {
      ignore(encode_features(plan, data, limits~))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      validate_features(plan, batch, limits~)
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}

///|
test "strict commas are not whitespace and never shift a missing column" {
  for
    source in [
      "@relation r\n@attribute n {a,,b}\n@data\nb", "@relation r\n@attribute x numeric\n@data\n42,",
      "@relation r\n@attribute x numeric\n@attribute y numeric\n@data\n1,,2",
    ] {
    assert_true(
      try {
        ignore(parse(source))
        false
      } catch {
        Syntax(_, _, _) => true
        _ => false
      },
    )
    assert_true(
      try {
        ignore(byte_records(source))
        false
      } catch {
        Syntax(_, _, _) => true
        _ => false
      },
    )
  }
}

///|
test "unquoted ASCII blanks delimit missing values without changing quoted text" {
  let head = "@relation r\r\n@attribute x string\r\n@data\r\n"
  for code in 0..<=32 {
    if code == 10 || code == 13 {
      continue
    }
    let blank = code.unsafe_to_char().to_string()
    let src = head + "?" + blank + "\r\n'?" + blank + "'\r\n"
    let d = parse(src)
    assert_eq(d.rows[0].values, [Missing])
    assert_eq(d.rows[1].values, [Label("?" + blank)])
    assert_eq(profile(d).columns[0], TextProfile(1, 1, 2))
    assert_eq(byte_records(src), d)
    assert_eq(parse(write_sparse(d)), d)
    let pair = parse(
      "@relation r\n@attribute a numeric\n@attribute b numeric\n@data\n1" +
      blank +
      "2",
    )
    assert_eq(pair.rows[0].values, [Number(1.0), Number(2.0)])
  }
}

///|
test "weight braces delimit dense and sparse rows but never replace missing cells" {
  let head = "@relation r\n@attribute x numeric\n@data\n"
  let src = head + "7{2.5}\n{0 7}{2.5}\n{}{2.5}\n?{-1}"
  let d = parse(src)
  assert_eq(d.rows[0], { values: [Number(7.0)], weight: 2.5, })
  assert_eq(d.rows[1], d.rows[0])
  assert_eq(d.rows[2], { values: [Number(0.0)], weight: 2.5, })
  assert_eq(d.rows[3], { values: [Missing], weight: -1.0, })
  assert_eq(byte_records(src), d)
  assert_eq(parse(write_sparse(d)), d)
  for bad in ["1{}", "1{2}{3}", "{0 1}{2,3}", "1{2", "1 2{3}"] {
    assert_true(
      try {
        ignore(parse(head + bad))
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
fn date_pipeline(
  pattern : String,
  text : String,
  expected : Double,
) -> Unit raise {
  let src = "@relation r\n@attribute x date '" +
    pattern +
    "'\n@data\n'" +
    text +
    "'\n"
  let d = parse(src)
  assert_eq(d.rows[0].values, [DateValue(expected)])
  validate(d)
  assert_eq(byte_records(src), d)
  ignore(profile(d))
  let plan = fit_features(d.schema)
  assert_eq(decode_features(plan, encode_features(plan, d)), d)
  assert_eq(parse(write(d)), d)
  assert_eq(parse(write_sparse(d)), d)
  let out = StringBuilder()
  let writer = StreamWriter::new(d.schema, fn(s) { out.write_string(s) })
  writer.write(d.rows[0])
  writer.finish()
  assert_eq(parse(out.to_string()), d)
}

///|
test "historical second offsets survive validation and every writer" {
  // Java Weka 3.8.6, Locale.US / UTC. 1900 Shanghai was +08:05:43.
  for field in ["z", "Z"] {
    let pattern = "yyyy-MM-dd " + field
    date_pipeline(pattern, "1900-02-01 China Standard Time", -2206339543000.0)
    date_pipeline(pattern, "1900-02-01 CET", -2206310961000.0)
    date_pipeline(pattern, "1900-03-12 HAST", -2202898402000.0)
    date_pipeline(pattern, "1900-03-12 WIT", -2202974568000.0)
    date_pipeline(
      pattern, "1900-02-01 Singapore Standard Time", -2206335325000.0,
    )
    date_pipeline(
      "yyyy-MM-dd HH:mm " + field,
      "1900-02-01 12:34 China Standard Time",
      -2206294303000.0,
    )
    date_pipeline(
      "yyyy-MM-dd HH:mm.SSS " + field,
      "1900-02-01 12:34.123 China Standard Time",
      -2206294302877.0,
    )
  }
  assert_true(
    try {
      ignore(format_date(-2206339543000.0, "yyyy-MM-dd XXX"))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}

///|
test "explicit long years under short patterns never change century on export" {
  for field in ["y", "yy"] {
    date_pipeline(field + "-MM-dd", "0023-01-01", -61441545600000.0)
    date_pipeline(field + "-MM-dd", "1923-01-01", -1483228800000.0)
    date_pipeline(field + "-MM-dd", "2123-01-01", 4828204800000.0)
    date_pipeline(
      field + "-MM-dd z",
      "1900-02-01 China Standard Time",
      -2206339543000.0,
    )
  }
  assert_true(
    try {
      ignore(format_date(-1483228800000.0, "yyMMdd"))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}
