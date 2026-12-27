///|
test "profiles preserve empty nominal categories and missing counts" {
  let data = parse(
    "@relation r\n@attribute x numeric\n@attribute c {a,b,z}\n@attribute t string\n@data\n1,a,'hi'\n2,b,''\n3,a,?\n?,?,?\n",
  )
  let result = profile(data)
  match result.columns[0] {
    NumericProfile(s) => {
      assert_eq(s.count, 3)
      assert_eq(s.missing, 1)
      assert_eq(s.mean, Some(2.0))
      assert_eq(s.sample_variance, Some(1.0))
    }
    _ => fail("numeric summary")
  }
  match result.columns[1] {
    NominalProfile(missing, counts) => {
      assert_eq(missing, 1)
      assert_eq(counts[2].count, 0)
      assert_eq(counts[0].count, 2)
    }
    _ => fail("nominal summary")
  }
  assert_eq(result.columns[2], TextProfile(2, 2, 2))
}

///|
test "profile empty and overflowing numeric columns are explicit" {
  let data = parse("@relation r\n@attribute x numeric\n@data\n?\n")
  match profile(data).columns[0] {
    NumericProfile(s) => {
      assert_eq(s.mean, None)
      assert_eq(s.sample_variance, None)
    }
    _ => fail("numeric")
  }
  let extreme = parse(
    "@relation r\n@attribute x numeric\n@data\n1e308\n-1e308\n",
  )
  let rejected = try {
    let _ = profile(extreme)
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
test "regression: sample variance retains small spread at large offsets" {
  let data = parse(
    "@relation r\n@attribute x numeric\n@data\n10000000000000000\n10000000000000002\n",
  )
  match profile(data).columns[0] {
    NumericProfile(s) => assert_eq(s.sample_variance, Some(2.0))
    _ => fail("numeric summary")
  }
}

///|
test "regression: constant columns have exactly zero variance" {
  let data = parse(
    "@relation r\n@attribute x numeric\n@data\n0.1\n0.1\n0.1\n0.1\n0.1\n0.1\n0.1\n0.1\n0.1\n0.1\n",
  )
  match profile(data).columns[0] {
    NumericProfile(s) => {
      assert_eq(s.mean, Some(0.1))
      assert_eq(s.sample_variance, Some(0.0))
    }
    _ => fail("numeric summary")
  }
}

///|
test "variance avoids overflowing an intermediate sum of squares" {
  let data = parse(
    "@relation r\n@attribute x numeric\n@data\n-1e154\n0\n1e154\n",
  )
  match profile(data).columns[0] {
    NumericProfile(s) => {
      assert_eq(s.mean, Some(0.0))
      assert_true((s.sample_variance.unwrap() / 1.0e308 - 1.0).abs() < 1.0e-14)
    }
    _ => fail("numeric summary")
  }
}

///|
test "nonfinite observations are never returned as finite summaries" {
  for
    cells in [
      [Number(@double.infinity)],
      [Number(@double.neg_infinity)],
      [Number(@double.infinity), Number(@double.infinity)],
      [Number(0.0), Number(@double.infinity)],
      [Number(0.0 / 0.0)],
    ] {
    let data : Dataset = {
      schema: { relation: "r", attributes: [{ name: "x", kind: Numeric, }], },
      rows: cells.map(fn(cell) { { values: [cell], weight: 1.0, } }),
    }
    let rejected = try {
      ignore(profile(data))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "profile count missing singleton and finite constant boundaries" {
  for
    source in [
      "@relation r\n@attribute x numeric\n@data\n", "@relation r\n@attribute x numeric\n@data\n?\n?\n",
    ] {
    match profile(parse(source)).columns[0] {
      NumericProfile(s) => {
        assert_eq(s.count, 0)
        assert_eq(s.mean, None)
        assert_eq(s.sample_variance, None)
        assert_eq(s.minimum, None)
        assert_eq(s.maximum, None)
      }
      _ => fail("numeric summary")
    }
  }
  match
    profile(parse("@relation r\n@attribute x numeric\n@data\n?\n7\n")).columns[0] {
    NumericProfile(s) => {
      assert_eq(s.count, 1)
      assert_eq(s.missing, 1)
      assert_eq(s.mean, Some(7.0))
      assert_eq(s.sample_variance, None)
    }
    _ => fail("numeric summary")
  }
  match
    profile(parse("@relation r\n@attribute x numeric\n@data\n1e308\n1e308\n")).columns[0] {
    NumericProfile(s) => {
      assert_eq(s.mean, Some(1.0e308))
      assert_eq(s.sample_variance, Some(0.0))
    }
    _ => fail("numeric summary")
  }
}

///|
test "date summaries preserve millisecond spread and ignore instance weights" {
  let data = parse(
    "@relation r\n@attribute x date 'yyyy-MM-dd HH:mm:ss.SSS'\n@data\n'2024-01-01 00:00:00.000',{0}\n'2024-01-01 00:00:00.001',{-2.5}\n'2024-01-01 00:00:00.002',{4}\n?\n",
  )
  let expected = profile(data)
  match expected.columns[0] {
    DateProfile(s) => {
      assert_eq(s.count, 3)
      assert_eq(s.missing, 1)
      assert_eq(s.mean, Some(1704067200001.0))
      assert_eq(s.sample_variance, Some(1.0))
    }
    _ => fail("date summary")
  }
  assert_eq(profile(parse(write(data))), expected)
  assert_eq(profile(parse(write_sparse(data))), expected)
}

///|
test "variance near overflow rounds both sides of a half ULP" {
  // For [-x, 0, x] the sample variance is exactly x^2. The input is
  // (2^53 - k) * 2^459, so the fractional ULP is k^2 / 2^53.
  for
    (k, expected) in [
      (1UL, 0x7feffffffffffffeUL),
      (78000000UL, 0x7feffffff6b3a101UL),
    ] {
    let x = (0x5ff0000000000000UL - k).reinterpret_as_double()
    let data = parse(
      "@relation r\n@attribute x numeric\n@data\n-" +
      x.to_string() +
      "\n0\n" +
      x.to_string(),
    )
    match profile(data).columns[0] {
      NumericProfile(s) =>
        assert_eq(s.sample_variance.unwrap().reinterpret_as_uint64(), expected)
      _ => fail("numeric summary")
    }
  }
}

///|
test "profile preserves exact cancellation and the sign of a small remainder" {
  for
    (text, mean) in [
      ("45000000000000000\n-14000000000000000\n-31000000000000000\n1", 0.25),
      ("3e20\n-2e20\n-1e20", 0.0),
      ("-1\n?\n-1e16\n-1e16\n2e16", -0.25),
      ("1e150\n1\n-1e150", 1.0 / 3.0),
    ] {
    let d = parse("@relation r\n@attribute x numeric\n@data\n" + text + "\n")
    for data in [d, parse(write(d)), parse(write_sparse(d))] {
      match profile(data).columns[0] {
        NumericProfile(s) => assert_eq(s.mean, Some(mean))
        _ => fail("numeric summary")
      }
    }
  }
}

///|
test "profile rounds subnormal ties to even including negative underflow" {
  for
    (text, bits) in [
      ("0\n5e-324", 0UL),
      ("0\n-5e-324", 0x8000000000000000UL),
      ("5e-324\n1e-323", 2UL),
      ("1.0\n1.0000000000000002", 0x3ff0000000000000UL),
      ("1.9999999999999998\n2", 0x4000000000000000UL),
    ] {
    let d = parse("@relation r\n@attribute x numeric\n@data\n" + text + "\n")
    match profile(d).columns[0] {
      NumericProfile(s) =>
        assert_eq(s.mean.unwrap().reinterpret_as_uint64(), bits)
      _ => fail("numeric summary")
    }
  }
}

///|
test "sample variance rounds both sides of half a subnormal unit exactly" {
  for
    (zeros, text, bits) in [
      (4, "3.5144901687202315e-162", 0UL),
      (13, "5.880866875630434e-162", 1UL),
    ] {
    let input = StringBuilder()
    input.write_string("@relation r\n@attribute x numeric\n@data\n?\n")
    for _ in 0..<zeros {
      input.write_string("0\n")
    }
    input.write_string(text)
    let d = parse(input.to_string())
    for data in [d, parse(write(d)), parse(write_sparse(d))] {
      match profile(data).columns[0] {
        NumericProfile(s) =>
          assert_eq(s.sample_variance.unwrap().reinterpret_as_uint64(), bits)
        _ => fail("numeric summary")
      }
    }
  }
}
