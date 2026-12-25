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
