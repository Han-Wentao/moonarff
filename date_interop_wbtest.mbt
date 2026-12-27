///|
test "Weka timezone names and numeric offsets share z and Z parsing" {
  for
    (name, offset) in [
      ("PDT", -420),
      ("PST", -480),
      ("Eastern Standard Time", -300),
      ("India Standard Time", 330),
      ("UTC", 0),
      ("GMT+8:00", 480),
      ("+0800", 480),
    ] {
    for field in ["z", "Z"] {
      assert_eq(
        parse_date("1970-01-01 " + name, "yyyy-MM-dd " + field),
        -offset.to_double() * 60000.0,
      )
    }
  }
}

///|
test "Weka parse position accepts suffix and numeric leading spaces" {
  assert_eq(parse_date("2024-02-29suffix", "yyyy-MM-dd"), 1709164800000.0)
  assert_eq(parse_date(" 2024- 2- 29", "yyyy-MM-dd"), 1709164800000.0)
}

///|
test "Weka partial calendar fields and consistent combinations" {
  for
    (pattern, text, expected) in [
      ("w", "2", 259200000.0),
      ("E", "Mon", 345600000.0),
      ("u", "1", 345600000.0),
      ("W", "2", 259200000.0),
      ("F", "2", 864000000.0),
      ("yyyy-w-u", "2024-2-1", 1704672000000.0),
      ("yyyy-MM-dd-w-u", "2024-01-08-2-1", 1704672000000.0),
      ("yyyy-w", "2024-2", 1704585600000.0),
      ("yyyy-MM-W", "2024-02-2", 1707004800000.0),
      ("yyyy-MM-E", "2024-02-Thu", 1706745600000.0),
    ] {
    assert_eq(parse_date(text, pattern), expected)
  }
}

///|
test "zone-only date precision can be preserved by canonical offset" {
  for
    (pattern, text) in [
      ("yyyy-MM-dd z", "2024-01-01 GMT"),
      ("yyyy-MM-dd Z", "2024-07-01 +0800"),
      ("yyyy-MM-dd XXX XXX", "1970-01-01 Z +08:00"),
    ] {
    let value = parse_date(text, pattern)
    assert_eq(parse_date(format_date(value, pattern), pattern), value)
  }
}

///|
test "exact millisecond boundaries match Weka formatting and parsing" {
  let pattern = "yyyy-MM-dd G HH:mm:ss.SSS"
  for
    (value, expected) in [
      (-9007199254740992.0, "283452-01-16 BC 15:00:59.008"),
      (-9007199254740991.0, "283452-01-16 BC 15:00:59.009"),
      (9007199254740991.0, "287396-10-12 AD 08:59:00.991"),
      (9007199254740992.0, "287396-10-12 AD 08:59:00.992"),
    ] {
    assert_eq(format_date(value, pattern), expected)
    assert_eq(parse_date(expected, pattern), value)
  }
}

///|
test "Weka Date formatting saturates Java long extrema exactly" {
  let pattern = "yyyy-MM-dd G HH:mm:ss.SSS"
  for
    (value, expected) in [
      (-9223372036854775808.0, "292269055-12-02 BC 16:47:04.192"),
      (-9223372036854774784.0, "292269055-12-02 BC 16:47:05.216"),
      (9223372036854774784.0, "292278994-08-17 AD 07:12:54.784"),
      (9223372036854775808.0, "292278994-08-17 AD 07:12:55.807"),
    ] {
    assert_eq(format_date(value, pattern), expected)
  }
}

///|
test "Weka aliases use their standard raw offsets instead of daylight offsets" {
  assert_eq(parse_date("2024-01-01 WET", "yyyy-MM-dd z"), 1704067200000.0)
  assert_eq(
    parse_date("2024-07-01 SGT", "yyyy-MM-dd z"),
    1719792000000.0 - 8.0 * 3600000.0,
  )
}

///|
test "Weka timezone aliases preserve exact JDK Unicode and acceptance" {
  assert_eq(
    parse_date("2024-01-01 Dumont-d’Urville Time", "yyyy-MM-dd z"),
    1704031200000.0,
  )
  let ascii_dumont_rejected = try {
    ignore(parse_date("2024-01-01 Dumont-d'Urville Time", "yyyy-MM-dd z"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(ascii_dumont_rejected)
  let unsupported_reunion_alias_rejected = try {
    ignore(parse_date("2024-01-01 Reunion Time", "yyyy-MM-dd z"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(unsupported_reunion_alias_rejected)
}

///|
test "Weka first calendar week may begin in the prior era" {
  assert_eq(parse_date("1-1-1", "yyyy-w-u"), -62136201600000.0)
  let week_year_rejected = try {
    ignore(parse_date("1-1-1", "YYYY-w-u"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(week_year_rejected)
}

///|
test "Weka strict timezone normalization rechecks supplied fields" {
  // Independent Attribute.parseDate results, Java 17.0.2 / Weka 3.8.6.
  for
    (pattern, text, expected) in [
      ("yyyy-MM-dd z", "1940-07-01 Argentina Standard Time", -931032000000.0),
      ("yyyy-MM-dd z", "2024-03-10 Cuba Standard Time", 1710046800000.0),
      (
        "yyyy-MM-dd HH:mm:ss.SSS z", "1900-08-20 12:00:00.000 HADT", -2188948402000.0,
      ),
      (
        "yyyy-MM-dd HH:mm z", "2024-03-10 02:30 Pacific Standard Time", 1710066600000.0,
      ),
      (
        "yyyy-MM-dd HH:mm z", "2024-03-10 02:30 Pacific Daylight Time", 1710063000000.0,
      ),
      (
        "yyyy-MM-dd HH:mm z", "1940-07-01 00:00 Argentina Standard Time", -931032000000.0,
      ),
      (
        "yyyy-MM-dd HH:mm z", "2024-03-10 00:00 Cuba Standard Time", 1710046800000.0,
      ),
    ] {
    assert_eq(parse_date(text, pattern), expected)
  }
  for
    (pattern, text) in [
      (
        "yyyy-MM-dd HH:mm:ss.SSS z", "1900-08-20 12:00:00.000 Alaska Daylight Time",
      ),
      (
        "yyyy-MM-dd HH:mm:ss.SSS z", "1900-01-01 12:00:00.000 New Zealand Daylight Time",
      ),
      ("yyyy-MM-dd z", "2011-12-30 Apia Standard Time"),
      ("yyyy-MM-dd z", "2011-12-30 Apia Daylight Time"),
    ] {
    let rejected = try {
      ignore(parse_date(text, pattern))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "Weka dates retain the declared 5000000-year calendar envelope" {
  for
    text in [
      "285000-01-01 BC", "285000-12-31 BC", "285000-01-01 AD", "285000-12-31 AD",
      "299999-01-01 BC", "299999-12-31 BC", "300000-01-01 BC", "300000-12-31 BC",
      "300000-01-01 AD", "300000-12-31 AD", "1000000-01-01 BC", "1000000-01-01 AD",
      "5000000-01-01 BC", "5000000-01-01 AD",
    ] {
    let value = parse_date(text, "yyyy-MM-dd G")
    assert_eq(
      parse_date(format_date(value, "yyyy-MM-dd G"), "yyyy-MM-dd G"),
      value,
    )
  }
}

///|

///|
test "Weka day-of-year resolves the Gregorian cutover date" {
  assert_eq(
    parse_date("Oct/AD.1-Z.1582.278", "MMM/G.W-XXX.y.DDD"),
    -12219292800000.0,
  )
}

///|
test "Weka day-of-year and day-of-month field precedence" {
  // Java/Weka CalendarBuilder honors pattern stamp order: a later D can
  // resolve the date after an earlier d, while a later d must agree with the
  // default or explicit month.
  assert_eq(parse_date("2024 29 060", "yyyy d D"), 1709164800000.0)
  assert_eq(parse_date("2024 2 29 060", "yyyy M d D"), 1709164800000.0)
  let conflict = try {
    ignore(parse_date("2024 060 29", "yyyy D d"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(conflict)
}

///|
test "Weka day-of-year resolves with the sole week-year fallback" {
  // Java 17 / Weka 3.8.6 Attribute.parseDate; D is the later date selector.
  assert_eq(parse_date("00.2038-1-5.Z.1", "mm.Y-D-u.XX.F"), 2145916800000.0)
}

///|
test "Weka week-year day-of-year resolves with month and weekday selectors" {
  assert_eq(
    parse_date("Fri.1 +0000/2038:JanFriday", "E.D Z/Y:MMMEEEE"),
    2145916800000.0,
  )
}

///|
test "Weka rejects week-year day-of-year with conflicting weekday" {
  // Java 17 / Weka 3.8.6 rejects this BCE-boundary case: the matching
  // prior calendar year would cross from week-year 1 AD into the BC era.
  let rejected = try {
    ignore(parse_date("00.1-3-1.Z.1", "mm.Y-D-u.XX.F"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(rejected)
}

///|
test "Weka week-year and day-of-year need a later weekday selector" {
  let rejected = try {
    ignore(parse_date("2038-1-0:00", "Y-D-S:mm"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(rejected)
  assert_eq(parse_date("59.1970-365-3.Z.5", "mm.Y-D-u.XX.F"), -82860000.0)
  assert_eq(parse_date("5 1:2038.1", "u D:Y.d"), 2145916800000.0)
}

///|
test "Weka rejects week-year and day-of-year during cutover year" {
  let rejected = try {
    ignore(parse_date("00.1582-278-5.Z.1", "mm.Y-D-u.XX.F"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(rejected)
}

///|
test "Weka calendar selectors respect the 1582 cutover gap" {
  let gap_rejected = try {
    ignore(parse_date("Fri/10-1582", "E/L-y"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(gap_rejected)
}

///|
test "Weka year-family selection follows parsed field stamps" {
  assert_eq(parse_date("2024 2024 060", "Y y D"), 1709164800000.0)
  assert_eq(parse_date("2024 060 2024", "Y D y"), 1709164800000.0)
  assert_eq(parse_date("060 2024 2024", "D Y y"), 1709164800000.0)
  let week_year_conflict = try {
    ignore(parse_date("2024 2024 060", "y Y D"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(week_year_conflict)
  let day_year_conflict = try {
    ignore(parse_date("2024 060 4", "Y D u"))
    false
  } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(day_year_conflict)
}

///|
test "Weka strict calendar selection honors week fields and explicit era" {
  assert_eq(parse_date("5x01:Z", "W'x'ww:XX"), -345600000.0)
  assert_eq(parse_date("5923/5:1", "mmH/W:w"), -259260000.0)
  let era_conflict = try {
    ignore(parse_date("01x196923 AD-23", "ww'x'yHH G-H"))
    false
  } catch {
    ArffError::Invalid(_) => true
    _ => false
  }
  assert_true(era_conflict)
}

///|
test "Weka rejects week-year day-of-year with month-week selectors" {
  let rejects = fn(text : String, pattern : String) -> Bool {
    try {
      ignore(parse_date(text, pattern))
      false
    } catch {
      ArffError::Invalid(_) => true
      _ => false
    }
  }
  assert_true(rejects("2024 060 5", "Y D W"))
  assert_true(rejects("2024 060 5", "Y D F"))
  assert_true(rejects("2024 060 4", "Y D u"))
  assert_eq(parse_date("2038 001 5", "Y D u"), 2145916800000.0)
}

///|
test "only the effective numeric zone must fit GregorianCalendar raw offsets" {
  let pattern = "yyyy-MM-dd XXX"
  for (suffix, value) in [("+14:00", -50400000.0), ("-13:00", 46800000.0)] {
    assert_eq(parse_date("1970-01-01 " + suffix, pattern), value)
    assert_eq(parse_date(format_date(value, pattern), pattern), value)
  }
  for
    (field, suffix) in [
      ("X", "+15"),
      ("XX", "-1301"),
      ("XXX", "+14:01"),
      ("Z", "+1401"),
      ("z", "GMT-13:01"),
      ("XXX XXX", "+24:00 +08:00"),
    ] {
    let rejected = try {
      ignore(parse_date("1970-01-01 " + suffix, "yyyy-MM-dd " + field))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
  assert_eq(
    parse_date("1970-01-01 +15:00 +08:00", pattern + " XXX"),
    -28800000.0,
  )
}

///|
test "one-based hour tokens are checked before a repeated field supersedes them" {
  for
    (pattern, text) in [
      ("kk HH", "25 09"),
      ("k k", "0 1"),
      ("hh hh a", "13 02 PM"),
      ("h K", "0 3"),
    ] {
    let rejected = try {
      ignore(parse_date(text, pattern))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
  assert_eq(parse_date("25 09", "HH HH"), 32400000.0)
  assert_eq(parse_date("24 09", "kk HH"), 32400000.0)
  assert_eq(parse_date("12 3", "h K"), 10800000.0)
}

///|
test "strict US week dates use the selected week-year including across the era" {
  for day in 2..<=6 {
    let epoch = -62136115200000.0 + (day - 2).to_double() * 86400000.0
    let text = "0001-01-" + day.to_string()
    for
      (pattern, input) in [
        ("YYYY-ww-u", text),
        ("G YYYY-ww-u", "AD " + text),
        ("YYYY-u", "0001-" + day.to_string()),
      ] {
      assert_eq(parse_date(input, pattern), epoch)
      assert_eq(parse_date(format_date(epoch, pattern), pattern), epoch)
    }
  }
  for input in ["AD 0001-01-1", "AD 0001-01-7", "BC 0004-02-3", "BC 0001-01-6"] {
    let rejected = try {
      ignore(parse_date(input, "G YYYY-ww-u"))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
  assert_eq(parse_date("1 366 5", "Y D u"), -62135856000000.0)
  assert_eq(parse_date("1582 1 1", "Y D u"), -12243225600000.0)
  assert_eq(parse_date("2024 365", "Y D"), 1703980800000.0)
  assert_eq(parse_date("2024 2 8 1", "Y w D u"), 1704672000000.0)
}

///|
test "calendar checks the winning field stamp except one-based clocks" {
  for
    (pattern, value, epoch) in [
      ("u u", "8 3", 518400000.0),
      ("u E", "0 Sun", 259200000.0),
      ("Y y", "0 2024", 1704067200000.0),
      ("H k", "-1 1", 3600000.0),
      ("M M", "-2 5", 10368000000.0),
      ("s s", "-1 5", 5000.0),
      ("Y M d", "2024 -1 -1", 1703980800000.0),
    ] {
    assert_eq(parse_date(value, pattern), epoch)
  }
  for
    (pattern, value) in [
      ("u u", "3 8"),
      ("H H", "2 -1"),
      ("K", "-1"),
      ("m", "-1"),
      ("s", "-1"),
      ("S", "-1"),
      ("Y y", "2024 0"),
      ("G yyyy", "AD -1"),
    ] {
    let rejected = try {
      ignore(parse_date(value, pattern))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "week year uses signed astronomical years rather than calendar year of era" {
  for
    (value, epoch) in [
      ("0000-01-3", -62167478400000.0),
      ("-0004-10-3", -62288438400000.0),
      ("-0001-01-3", -62198928000000.0),
    ] {
    let pattern = "G YYYY-ww-u"
    assert_eq(parse_date("AD " + value, pattern), epoch)
    assert_eq(parse_date(format_date(epoch, pattern), pattern), epoch)
  }
}

///|
test "strict BC week zero resolves only to the days preceding AD 1" {
  let pattern = "G YYYY-ww-u"
  for
    (input, epoch) in [
      ("BC 0000-01-1", -62136201600000.0),
      ("BC 0000-01-7", -62136288000000.0),
    ] {
    assert_eq(parse_date(input, pattern), epoch)
    assert_eq(parse_date(format_date(epoch, pattern), pattern), epoch)
  }
  for day in 2..<=6 {
    let rejected = try {
      ignore(parse_date("BC 0000-01-" + day.to_string(), pattern))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "long millisecond bounds are checked before rounding the resolved offset" {
  let pattern = "yyyy-MM-dd G HH:mm:ss.SSS XXX"
  for
    (text, epoch) in [
      ("292278994-08-17 AD 08:12:55.807 +01:00", 9223372036854775808.0),
      ("292269055-12-02 BC 15:47:04.192 -01:00", -9223372036854775808.0),
      ("10000000-03-25 AD 09:50:00.024 +00:01", 315507360073740032.0),
      ("200000000-03-25 BC 09:50:00.031 +13:11", -6311582128610459648.0),
    ] {
    assert_eq(parse_date(text, pattern), epoch)
    assert_eq(parse_date(format_date(epoch, pattern), pattern), epoch)
  }
  for
    text in [
      "292278994-08-17 AD 07:12:55.808 Z", "292269055-12-02 BC 16:47:04.191 Z", "292278994-08-17 AD 08:12:55.808 +01:00",
      "292269055-12-02 BC 15:47:04.191 -01:00",
    ] {
    let rejected = try {
      ignore(parse_date(text, pattern))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
  }
  for
    (fmt, text) in [
      ("yyyy-MM-dd G HH:mm:ss", "200000000-03-25 AD 09:50:00"),
      ("yyyy-MM-dd G HH:mm:ss", "200000000-03-25 BC 09:50:01"),
      ("yyyy-MM-dd G HH:mm.SSS", "200000000-03-25 AD 09:50.999"),
      ("yyyy-MM-dd G XXX", "200000000-03-25 AD +00:01"),
    ] {
    let value = parse_date(text, fmt)
    assert_eq(parse_date(format_date(value, fmt), fmt), value)
  }
}

///|
test "date writer checks each spelling with prior per-column and nested zone state" {
  let h = "@relation r\n@attribute d date 'yyyy-MM-dd z'\n@data\n"
  let first = "'1900-01-02 EAT'"
  let second = "'1900-01-02 EET'"
  let input = h + first + "\n" + second
  let parsed = parse(input)
  assert_eq(parsed.rows[0].values[0], DateValue(-2208911236000.0))
  assert_eq(parsed.rows[1].values[0], DateValue(-2208908664000.0))
  for
    src in [
      input,
      h + "'1900-01-02 Aqtau Summer Time'\n?\n'1900-01-02 ORAT'",
      "@relation r\n@attribute bag relational\n@attribute d date 'yyyy-MM-dd z'\n@end bag\n@data\n\"" +
      first +
      "\"\n\"" +
      second +
      "\"",
      "@relation r\n@attribute d date 'yyyy-MM-dd z'\n@attribute e date 'yyyy-MM-dd z'\n@data\n" +
      first +
      "," +
      second +
      "\n" +
      second +
      "," +
      first,
    ] {
    let d = parse(src)
    assert_eq(byte_records(src), d)
    assert_eq(parse(write(d)), d)
    assert_eq(parse(write_sparse(d)), d)
    for sparse in [true, false] {
      let out = StringBuilder()
      let writer = StreamWriter::new(
        d.schema,
        fn(s) { out.write_string(s) },
        sparse~,
      )
      for row in d.rows {
        writer.write(row)
      }
      writer.finish()
      assert_eq(byte_records(out.to_string()), d)
    }
  }
}

///|
test "pivot uses resolved calendar week rather than January 1" {
  let start = -726364800000.0
  assert_eq(parse_date_window("46-52-5", "yy-w-u", start), -726278400000.0)
  assert_eq(parse_date_window("46-52-6", "yy-w-u", start), -726192000000.0)
  assert_eq(parse_date_window("46-52-4", "yy-w-u", start), start)
  assert_eq(
    parse_date_window("46-52-4 +01", "yy-w-u X", start),
    parse_date("2046-52-4 +01", "yyyy-w-u X"),
  )
  assert_eq(parse_date_window("46-12-4-5", "yy-MM-W-u", start), -726278400000.0)
  assert_eq(parse_date_window("46-12-4-5", "yy-MM-F-u", start), -726278400000.0)
}

///|
test "literal one-digit years survive fixed two-position adjacent fields" {
  let d = parse(
    "@relation r\n@attribute d date 'yyMMdd'\n@data\n' 11225'\n' 90220'",
  )
  assert_eq(d.rows[0].values[0], DateValue(-62104838400000.0))
  validate(d)
  ignore(profile(d))
  let plan = fit_features(d.schema)
  assert_eq(decode_features(plan, encode_features(plan, d)), d)
  assert_eq(parse(write(d)), d)
  assert_eq(parse(write_sparse(d)), d)
  for
    (fmt, text) in [
      ("yyMMdd", " 11225"),
      ("YYwwu", " 1013"),
      ("yyDDD", " 2001"),
    ] {
    let epoch = parse_date(text, fmt)
    assert_eq(parse_date(format_date(epoch, fmt), fmt), epoch)
  }
}

///|
test "explicit date patterns honor tighter limits in reused schemas and feature plans" {
  let pattern = "yyyy-MM-dd HH:mm:ss.SSS"
  let d = parse("@relation r\n@attribute d date '" + pattern + "'\n@data\n?")
  let plan = fit_features(d.schema)
  let batch = encode_features(plan, d)
  let limits = { ..Limits::default(), max_token: pattern.length() - 1, }
  for op in 0..<7 {
    let limited = try {
      match op {
        0 => validate_schema(d.schema, limits~)
        1 => ignore(fit_features(d.schema, limits~))
        2 => validate_features(plan, batch, limits~)
        3 => ignore(decode_features(plan, batch, limits~))
        4 => ignore(feature_dictionary_csv(plan, limits~))
        5 => ignore(encode_features(plan, d, limits~))
        _ => ignore(write(d, limits~))
      }
      false
    } catch {
      Limit(_) => true
      _ => false
    }
    assert_true(limited)
  }
  let exact = { ..limits, max_token: pattern.length(), }
  validate_features(plan, batch, limits=exact)
  let small = { ..limits, max_token: 10, }
  let plain = parse("@relation r\n@attribute d date\n@data\n?", limits=small)
  assert_eq(parse(write(plain, limits=small), limits=small), plain)
}

///|
test "repeated years retain the pivot flag of the last two-digit token" {
  let pivot = -726364800000.0
  for
    (fmt, text, epoch) in [
      ("yy yyyy", "46 1920", 1577836800000.0),
      ("Y y", "46 1", -58980009600000.0),
      ("yy YY", "46 0", -59011891200000.0),
      ("yyyy YYYY", "0 0", -62136288000000.0),
      ("G yyyy YYYY", "BC -1 2024", 1703980800000.0),
      ("yy yy", "46 47", -725846400000.0),
    ] {
    assert_eq(parse_date_window(text, fmt, pivot), epoch)
  }
}

///|
test "date numeric exponents are not silently discarded as suffixes" {
  let h = "@relation r\n@attribute d date 'yyyy-MM-dd'\n@data\n"
  let src = h +
    "2024-01-1E1\n2024-02-29E0\n2024-01-209E-1\n2024-01-1E+1\n2024-01-1e1\n2024-01-１E１"
  let d = parse(src)
  assert_eq(d.rows[0].values[0], DateValue(1704844800000.0))
  assert_eq(d.rows[2].values[0], DateValue(1705708800000.0))
  assert_eq(d.rows[3].values[0], DateValue(1704067200000.0))
  assert_eq(d.rows[4], d.rows[3])
  assert_eq(d.rows[5], d.rows[0])
  assert_eq(byte_records(src), d)
  assert_eq(parse(write(d)), d)
  assert_eq(parse(write_sparse(d)), d)
  let plan = fit_features(d.schema)
  assert_eq(decode_features(plan, encode_features(plan, d)), d)
  for bad in ["1E2", "1E-1", "1E99999999999999999"] {
    let refused = try {
      ignore(parse(h + "2024-01-" + bad))
      false
    } catch {
      _ => true
    }
    assert_true(refused)
  }
  assert_eq(parse_date("2E3-1E1-31", "yyyy-MM-dd"), 972950400000.0)
  assert_eq(parse_date("2E30102", "yyyMMdd"), 946771200000.0)
  assert_eq(parse_date("10E-1", "yy"), parse_date("0001", "yyyy"))
}

///|
test "sparse epoch defaults do not require an expressible date lexeme" {
  let fields = "@attribute d date 'yyyy-ww'\n"
  let input = "@relation r\n" + fields + "@data\n{}\n?"
  let d = parse(input)
  assert_eq(d.rows[0].values[0], DateValue(0.0))
  assert_eq(d.rows[1].values[0], Missing)
  assert_eq(byte_records(input), d)
  validate(d)
  ignore(profile(d))
  let plan = fit_features(d.schema)
  let matrix = encode_features(plan, d)
  assert_eq(matrix.missing, [[false], [true]])
  assert_eq(decode_features(plan, matrix), d)
  assert_eq(features_csv(plan, matrix), "f0\r\n0\r\n\"\"\r\n")
  for
    src in [
      input,
      "@relation r\n@attribute b relational\n" +
      fields +
      "@end b\n@data\n'{}\\n?,{2}',{3}",
    ] {
    let data = parse(src)
    assert_eq(byte_records(src), data)
    assert_eq(parse(write_sparse(data)), data)
    let out = StringBuilder()
    let writer = StreamWriter::new(
      data.schema,
      fn(s) { out.write_string(s) },
      sparse=true,
    )
    for row in data.rows {
      writer.write(row)
    }
    writer.finish()
    assert_eq(byte_records(out.to_string()), data)
    let refused = try {
      ignore(write(data))
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(refused)
    // A dense stream has sent its header, but must not send even part
    // of the unrepresentable first row (including a nested date).
    let chunks : Array[String] = []
    let dense = StreamWriter::new(data.schema, fn(s) { chunks.push(s) })
    let rejected = try {
      dense.write(data.rows[0])
      false
    } catch {
      Invalid(_) => true
      _ => false
    }
    assert_true(rejected)
    assert_eq(chunks.length(), 1)
  }
}

///|
test "feature CSV also bounds formatted numeric tokens" {
  let limits = { ..Limits::default(), max_token: 10, }
  let d = parse("@relation r\n@attribute x numeric\n@data\n0x1p-30", limits~)
  let plan = fit_features(d.schema)
  let m = encode_features(plan, d)
  let limited = try {
    ignore(features_csv(plan, m, limits~))
    false
  } catch {
    Limit(_) => true
    _ => false
  }
  assert_true(limited)
  let exact = { ..limits, max_token: number_output(m.values[0][0]).length(), }
  assert_eq(features_csv(plan, m, limits=exact), features_csv(plan, m))
}

///|
fn check_date_roundtrip(
  pattern : String,
  text : String,
  expected : Double,
) -> Unit raise {
  let src = "@relation r\n@attribute t date '" +
    pattern +
    "'\n@data\n'" +
    text +
    "'\n"
  let d = parse(src)
  assert_eq(d.rows[0].values[0], DateValue(expected))
  assert_eq(byte_records(src), d)
  validate(d)
  ignore(profile(d))
  let plan = fit_features(d.schema)
  assert_eq(decode_features(plan, encode_features(plan, d)), d)
  for sparse in [true, false] {
    let out = StringBuilder()
    let writer = StreamWriter::new(
      d.schema,
      fn(s) { out.write_string(s) },
      sparse~,
    )
    writer.write(d.rows[0])
    writer.finish()
    let saved = if sparse { write_sparse(d) } else { write(d) }
    assert_eq(out.to_string(), saved)
    assert_eq(byte_records(saved), d)
  }
}

///|
test "week-year uses the era of the previously resolved calendar fields" {
  check_date_roundtrip("y M d Y", "0 1 1 0", -62136288000000.0)
  check_date_roundtrip("y Y w u", "2 1 1 2", -62136115200000.0)
  check_date_roundtrip("y Y w", "1 0 1", -62136288000000.0)
  check_date_roundtrip("y Y w u", "1 0 1 1", -62136201600000.0)
  check_date_roundtrip("y M d Y", "0 13 1 2024", 1703980800000.0)
  assert_true(
    (Some(parse_date("1 2024 1", "y Y w")) catch { _ => None }) is None,
  )
}

///|
test "the minus sign occupies part of an adjacent week-year's width" {
  check_date_roundtrip("YYYYwwu", "-004103", -62288438400000.0)
  check_date_roundtrip("YYYwwu", "-04103", -62288438400000.0)
  check_date_roundtrip("YYwwu", "-4103", -62288438400000.0)
}

///|
test "time zone parsing advances only over the label matched by Java" {
  for
    name in [
      "Eastern Time", "East Greenland Time", "Eastern Australia Time", "Astrakhan Time",
      "Western African Time",
    ] {
    assert_true(
      (Some(parse_date(name + " 2025-07-17", "z yyyy-MM-dd")) catch {
        _ => None
      })
      is None,
    )
  }
  check_date_roundtrip("z yyyy-MM-dd", "EAST 2025-07-17", 1752699600000.0)
  assert_eq(
    parse_date("2025-07-17 Eastern Time", "yyyy-MM-dd z"),
    1752699600000.0,
  )
  assert_true(
    (Some(parse_date("2024-05-25 Eastern Time 08:00", "yyyy-MM-dd z HH:mm")) catch {
      _ => None
    })
    is None,
  )
}

///|
test "October 1582 distinguishes W and F selectors from constraints" {
  for field in ["W", "F"] {
    check_date_roundtrip(
      "yyyy MM " + field + " u d",
      "1582 10 1 5 15",
      -12219292800000.0,
    )
    check_date_roundtrip("yyyy D " + field, "1582 278 1", -12219292800000.0)
    assert_true(
      (Some(parse_date("1582-10 40 5 1", "yyyy-MM w u " + field)) catch {
        _ => None
      })
      is None,
    )
  }
}

///|
test "an overridden compact field cannot overflow into its neighbor on write" {
  check_date_roundtrip(
    "yyyy-MM-dd Hmm HH", "2024-01-02 930 16", 1704213000000.0,
  )
  check_date_roundtrip(
    "yyyy-MM-dd kmm HH", "2024-01-02 930 00", 1704155400000.0,
  )
  check_date_roundtrip(
    "yyyy-MM-dd hmm KK a", "2024-01-02 930 00 PM", 1704198600000.0,
  )
  check_date_roundtrip(
    "yyyy-MM-dd Kmm hh a", "2024-01-02 930 11 AM", 1704195000000.0,
  )
  check_date_roundtrip("yyyy-MM-dd mss m", "2024-01-02 907 36", 1704155767000.0)
  check_date_roundtrip(
    "yyyy-MM-dd sSSS s", "2024-01-02 9006 47", 1704153647006.0,
  )
  check_date_roundtrip(
    "yyyy-MM-dd Sss S", "2024-01-02 907 789", 1704153607789.0,
  )
  check_date_roundtrip("yyyy Mdd LL", "2024 926 12", 1735171200000.0)
  check_date_roundtrip("yyyy dMM d", "2024 901 18", 1705536000000.0)
  check_date_roundtrip("yMMdd yyyy", "90102 2024", 1704153600000.0)
  check_date_roundtrip("Ywwu YYYY", "9012 2024", 1704153600000.0)
  check_date_roundtrip("YMMdd yyyy", "90102 2024", 1704153600000.0)
}

///|
test "Réunion is recognized as an initial zone and with uppercase accents" {
  check_date_roundtrip(
    "yyyy-MM-dd z", "2024-01-01 Réunion Time", 1704052800000.0,
  )
  check_date_roundtrip(
    "z yyyy-MM-dd", "RÉUNION TIME 2024-01-01", 1704052800000.0,
  )
}

///|
test "a winning week year replaces narrow month and day on either side of Y" {
  check_date_roundtrip("YYYYMddHHmm", "20241010930", 1704015000000.0)
  check_date_roundtrip("YYYYMdHHmm", "2024110930", 1704015000000.0)
  check_date_roundtrip("MYYYY", "12024", 1703980800000.0)
  check_date_roundtrip("dYYYY", "12024", 1703980800000.0)
  check_date_roundtrip("YYYYMMddHHmm", "202401010930", 1704015000000.0)
  check_date_roundtrip("yyyyMddHHmm", "20241010930", 1704101400000.0)
  check_date_roundtrip("YYYYLddHHmm", "20241010930", 1704015000000.0)
  check_date_roundtrip("MdYYYYwwu", "112024501", 1733702400000.0)
  check_date_roundtrip("YYYYwwuMdHHmm", "2024501110930", 1733736600000.0)
  check_date_roundtrip("yMdYYYY", "1112024", 1703980800000.0)
  check_date_roundtrip("MMddYYYY", "01012024", 1703980800000.0)
  check_date_roundtrip("YYYYdHH", "2024109", 1704013200000.0)
  check_date_roundtrip("YYYYMHH", "2024109", 1704013200000.0)
  check_date_roundtrip("YYMdHHmm", "24110930", 1704015000000.0)
  // A later calendar year cancels week-year precedence. Its month and
  // day must not be changed just to make the text fit a narrow pattern.
  for pattern in ["yyyyMddHHmm", "YYYYyyyyMddHHmm", "YYYYyyyydMMHHmm"] {
    assert_true(
      (Some(format_date(1704015000000.0, pattern)) catch { _ => None }) is None,
    )
  }
}
