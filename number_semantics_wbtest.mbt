///|
test "Weka numeric lexical forms are interpreted by the ARFF reader" {
  let data = parse(
    "@relation n\n@attribute x numeric\n@data\n0x1.0p2\n1d\n 1 \nNaN\nInfinity\n",
  )
  assert_eq(data.rows[0].values, [Number(4.0)])
  assert_eq(data.rows[1].values, [Number(1.0)])
  assert_eq(data.rows[2].values, [Number(1.0)])
  assert_eq(data.rows[3].values, [Missing])
  assert_eq(data.rows[4].values, [Number(@double.infinity)])
}

///|
test "hexadecimal IEEE-754 boundary rounding preserves all bits" {
  let cases : Array[(String, UInt64)] = [
    ("0x1.fffffffffffffp1023", 0x7fefffffffffffffUL),
    ("0x1p1024", 0x7ff0000000000000UL),
    ("-0x1p1024", 0xfff0000000000000UL),
    ("0x0p1024", 0UL),
    ("0x1p-1074", 1UL),
    ("0x1p-1075", 0UL),
    ("-0x1p-1075", 0x8000000000000000UL),
    ("0x1.00000000000008p0", 0x3ff0000000000000UL),
    ("0x1.00000000000018p0", 0x3ff0000000000002UL),
    ("0x1.0000000000000800001p0", 0x3ff0000000000001UL),
    ("0x0.fffffffffffff8p-1022", 0x0010000000000000UL),
    ("0x0.fffffffffffff7p-1022", 0x000fffffffffffffUL),
    ("0x3p-1075", 2UL),
    ("0x5p-1075", 2UL),
    ("0x1.fffffffffffff8p1023", 0x7ff0000000000000UL),
  ]
  for pair in cases {
    let (text, bits) = pair
    assert_eq(decimal(text).reinterpret_as_uint64(), bits)
    let full = parse(
      "@relation hex\n@attribute n numeric\n@data\n" + text + "\n",
    )
    match full.rows[0].values[0] {
      Number(value) => assert_eq(value.reinterpret_as_uint64(), bits)
      _ => fail("numeric value expected")
    }
  }
}

///|
test "decimal overflow depends on magnitude, not exponent spelling" {
  let big = String::make(309, '9')
  for
    text in [
      big,
      big + "e-0",
      big + "9E-1",
      "+" + big + "9e-1D",
      "1.7976931348623159e308",
    ] {
    assert_eq(decimal(text), @double.infinity)
  }
  assert_eq(decimal("-" + big + "9e-1f"), @double.neg_infinity)
  assert_eq(decimal(big + "e-1").reinterpret_as_uint64(), 0x7fe1ccf385ebc8a0UL)
  assert_eq(
    decimal("1.7976931348623157e308").reinterpret_as_uint64(),
    0x7fefffffffffffffUL,
  )
  assert_eq(decimal("-1e-999").reinterpret_as_uint64(), 0x8000000000000000UL)
  assert_eq(decimal("-0e999999").reinterpret_as_uint64(), 0x8000000000000000UL)
}

///|
test "long mantissas cancel exponents and preserve halfway rounding" {
  let fractional = "0." + String::make(65535, '0') + "1"
  assert_eq(decimal(fractional + "e65536"), 1.0)
  assert_eq(decimal(fractional + "e655360"), @double.infinity)
  assert_eq(decimal("-" + fractional + "e655360"), @double.neg_infinity)
  let padding = String::make(800000, '0')
  assert_eq(decimal("0." + padding + "1e800001"), 1.0)
  assert_eq(decimal("1" + padding + "e-800000"), 1.0)
  let half = "1.00000000000000011102230246251565404236316680908203125"
  assert_eq(decimal(half + padding), 1.0)
  assert_eq(
    decimal(half + padding + "1").reinterpret_as_uint64(),
    0x3ff0000000000001UL,
  )
}

///|
test "overflow cannot silently become a numeric zero or a zero weight" {
  let x = String::make(310, '9') + "e-1"
  let weights = AttributeWeights::new()
  let data = parse(
    "@relation r\n@attribute n numeric {" +
    x +
    "}\n@data\n" +
    x +
    "\n{0 -" +
    x +
    "},{" +
    x +
    "}\n",
    weights~,
  )
  assert_eq(weights.by_name["n"], @double.infinity)
  assert_eq(data.rows[0].values, [Number(@double.infinity)])
  assert_eq(data.rows[1].values, [Number(@double.neg_infinity)])
  assert_eq(data.rows[1].weight, @double.infinity)
  assert_eq(parse(write_sparse(data)), data)
  let unweighted = parse(
    "@relation r\n@attribute x numeric\n@data\n" + x + "\n",
  )
  let plan = fit_features(unweighted.schema)
  assert_true(
    try {
      ignore(profile(unweighted))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
  assert_true(
    try {
      ignore(encode_features(plan, unweighted))
      false
    } catch {
      Invalid(_) => true
      _ => false
    },
  )
}
