///|
/// Date values are UTC epoch milliseconds; no ambient locale or system zone.
pub fn default_date_format() -> String {
  "yyyy-MM-dd'T'HH:mm:ss"
}

///|
priv enum DatePart {
  Literal(String)
  Field(Char, Int32)
}

///|
/// Mirror java.util.Calendar.selectFields for date fields in a strict
/// SimpleDateFormat parse. -1 denotes a field that was never set.
fn date_calendar_selection(
  month_stamp : Int32,
  day_stamp : Int32,
  wom_stamp : Int32,
  dowim_stamp : Int32,
  doy_stamp : Int32,
  woy_stamp : Int32,
  dow_stamp : Int32,
) -> Int32 {
  let aggregate = fn(a : Int32, b : Int32) -> Int32 {
    if a < 0 || b < 0 {
      -1
    } else if a > b {
      a
    } else {
      b
    }
  }
  let mut wom = aggregate(wom_stamp, dow_stamp)
  let mut dowim = aggregate(dowim_stamp, dow_stamp)
  let mut woy = aggregate(woy_stamp, dow_stamp)
  let mut dom = day_stamp
  let mut best = dom
  if wom > best {
    best = wom
  }
  if dowim > best {
    best = dowim
  }
  if doy_stamp > best {
    best = doy_stamp
  }
  if woy > best {
    best = woy
  }
  if best < 0 {
    wom = wom_stamp
    dowim = if dowim_stamp > dow_stamp { dowim_stamp } else { dow_stamp }
    woy = woy_stamp
    best = if wom > dowim { wom } else { dowim }
    if woy > best {
      best = woy
    }
    if best < 0 {
      dom = month_stamp
      best = dom
    }
  }
  if best == dom ||
    (best == wom && wom_stamp >= woy_stamp) ||
    (best == dowim && dowim_stamp >= woy_stamp) {
    if best == dom {
      return 0
    }
    if wom == dowim {
      return if wom_stamp >= dowim_stamp { 1 } else { 2 }
    }
    return if best == wom { 1 } else { 2 }
  }
  if best == doy_stamp {
    3
  } else {
    4
  }
}

///|
fn date_parts(pattern : String) -> Array[DatePart] raise ArffError {
  if pattern.is_empty() || pattern.length() > 256 {
    raise Invalid("date format must contain 1..256 UTF-16 units")
  }
  let chars : Array[Char] = []
  for ch in pattern {
    check_scalar(ch)
    chars.push(ch)
  }
  let parts = []
  let mut i = 0
  while i < chars.length() {
    let c = chars[i]
    if c == '\'' {
      let out = StringBuilder()
      i += 1
      if i < chars.length() && chars[i] == '\'' {
        out.write_char('\'')
        i += 1
      } else {
        let mut closed = false
        while i < chars.length() {
          let d = chars[i]
          i += 1
          if d == '\'' {
            if i < chars.length() && chars[i] == '\'' {
              out.write_char('\'')
              i += 1
            } else {
              closed = true
              break
            }
          } else {
            out.write_char(d)
          }
        }
        if !closed {
          raise Invalid("unclosed date format literal")
        }
      }
      parts.push(Literal(out.to_string()))
    } else if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') {
      let start = i
      while i < chars.length() && chars[i] == c {
        i += 1
      }
      let n = i - start
      // SimpleDateFormat treats most run lengths as minimum padding. Run
      // length only changes the textual form of M/E; X is explicitly 1..3.
      let supported = match c {
        'y'
        | 'Y'
        | 'w'
        | 'W'
        | 'F'
        | 'G'
        | 'M'
        | 'L'
        | 'd'
        | 'D'
        | 'E'
        | 'H'
        | 'h'
        | 'K'
        | 'k'
        | 'a'
        | 'm'
        | 's'
        | 'S'
        | 'u'
        | 'z'
        | 'Z' => n >= 1
        'X' => n >= 1 && n <= 3
        _ => false
      }
      if !supported {
        raise Unsupported(
          "date field outside deterministic GregorianCalendar profile: " +
          c.to_string(),
        )
      }
      // Calendar stamps are retained while parsing, so consistent repeated
      // fields and mixed 12/24-hour clocks remain representable.
      parts.push(Field(c, n))
    } else {
      parts.push(Literal(c.to_string()))
      i += 1
    }
  }
  parts
}

///|
fn date_floor_div64(value : Int64, divisor : Int64) -> Int64 {
  let quotient = value / divisor
  let remainder = value % divisor
  if value < 0L && remainder != 0L {
    quotient - 1L
  } else {
    quotient
  }
}

///|
fn leap(year : Int32) -> Bool {
  year % 4 == 0 && (year < 1582 || year % 100 != 0 || year % 400 == 0)
}

///|
fn month_days(year : Int32, month : Int32) -> Int32 {
  match month {
    2 => if leap(year) { 29 } else { 28 }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
}

///|
fn days_from_date(year : Int32, month : Int32, day : Int32) -> Int64 {
  if year < 1582 || (year == 1582 && (month < 10 || (month == 10 && day <= 4))) {
    let a = (14 - month) / 12
    let y = (year + 4800 - a).to_int64()
    let m = (month + 12 * a - 3).to_int64()
    return day.to_int64() +
      (153L * m + 2L) / 5L +
      365L * y +
      date_floor_div64(y, 4L) -
      32083L -
      2440588L
  }
  let y = (if month <= 2 { year - 1 } else { year }).to_int64()
  let era = y / 400L
  let yoe = y - era * 400L
  let mp = (month + (if month > 2 { -3 } else { 9 })).to_int64()
  let doy = (153L * mp + 2L) / 5L + day.to_int64() - 1L
  era * 146097L + yoe * 365L + yoe / 4L - yoe / 100L + doy - 719468L
}

///|
fn date_from_days(days : Int64) -> (Int32, Int32, Int32) {
  if days < -141427L {
    // Keep the inverse Julian conversion in 64-bit intermediates: the
    // GregorianCalendar-compatible Int32 day envelope spans several million
    // BC years, where multiplying the epoch day by four overflows Int32.
    let c = days + 2440588L + 32082L
    let d = date_floor_div64(4L * c + 3L, 1461L)
    let e = c - date_floor_div64(1461L * d, 4L)
    let m = date_floor_div64(5L * e + 2L, 153L)
    return (
      (d - 4800L + date_floor_div64(m, 10L)).to_int(),
      (m + 3L - 12L * date_floor_div64(m, 10L)).to_int(),
      (e - date_floor_div64(153L * m + 2L, 5L) + 1L).to_int(),
    )
  }
  let z = days + 719468L
  let era = if z >= 0L { z / 146097L } else { (z - 146096L) / 146097L }
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let day = doy - (153L * mp + 2L) / 5L + 1L
  let month = mp + (if mp < 10L { 3L } else { -9L })
  (
    (yoe + era * 400L + (if month <= 2L { 1L } else { 0L })).to_int(),
    month.to_int(),
    day.to_int(),
  )
}

///|
fn date_name_fold(code : UInt16) -> UInt16 {
  // Locale.US names also include the accented e in Réunion Time.
  if (code >= 65 && code <= 90) || code == 201 {
    code + 32
  } else {
    code
  }
}

///|
fn date_name_index(
  text : String,
  start : Int32,
  names : Array[String],
) -> (Int32, Int32) {
  for index, name in names {
    if start + name.length() <= text.length() {
      let mut equal = true
      for j = 0; j < name.length(); j = j + 1 {
        if date_name_fold(text[start + j]) != date_name_fold(name[j]) {
          equal = false
          break
        }
      }
      if equal {
        return (index, name.length())
      }
    }
  }
  (-1, 0)
}

///|
fn month_names(short : Bool) -> Array[String] {
  if short {
    [
      "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov",
      "Dec",
    ]
  } else {
    [
      "January", "February", "March", "April", "May", "June", "July", "August", "September",
      "October", "November", "December",
    ]
  }
}

///|
fn weekday_names(short : Bool) -> Array[String] {
  if short {
    ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
  } else {
    [
      "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday",
    ]
  }
}

///|
fn weekday_index(days : Int64) -> Int32 {
  (((days + 4L) % 7L + 7L) % 7L).to_int()
}

///|
fn first_week_start(year : Int32) -> Int64 {
  let jan1 = days_from_date(year, 1, 1)
  jan1 - weekday_index(jan1).to_int64()
}

///|
fn week_year_and_number(days : Int64) -> (Int32, Int32) {
  let (calendar_year, _, _) = date_from_days(days)
  let start = first_week_start(calendar_year)
  if days < start {
    let week_year = calendar_year - 1
    (week_year, ((days - first_week_start(week_year)) / 7L + 1L).to_int())
  } else {
    let next = first_week_start(calendar_year + 1)
    if days >= next {
      (calendar_year + 1, ((days - next) / 7L + 1L).to_int())
    } else {
      (calendar_year, ((days - start) / 7L + 1L).to_int())
    }
  }
}

///|
// Java accepts both long and short text names regardless of formatting width.
// Try long names first so a short prefix does not consume only part of a name.
fn date_text_name(text : String, start : Int32, month : Bool) -> (Int32, Int32) {
  let full = if month { month_names(false) } else { weekday_names(false) }
  let found = date_name_index(text, start, full)
  if found.0 >= 0 {
    found
  } else {
    let short = if month { month_names(true) } else { weekday_names(true) }
    date_name_index(text, start, short)
  }
}

///|
// Java 17 DecimalFormat accepts Character.digit(char, 10), not only ASCII.
// Every BMP decimal digit set consists of ten consecutive code units. Java's
// char-based parser rejects supplementary-plane digits (surrogate pairs).
fn date_decimal_digit(code : UInt16) -> Int32 {
  let code = code.to_int()
  for
    zero in [
      0x0030, 0x0660, 0x06F0, 0x07C0, 0x0966, 0x09E6, 0x0A66, 0x0AE6, 0x0B66, 0x0BE6,
      0x0C66, 0x0CE6, 0x0D66, 0x0DE6, 0x0E50, 0x0ED0, 0x0F20, 0x1040, 0x1090, 0x17E0,
      0x1810, 0x1946, 0x19D0, 0x1A80, 0x1A90, 0x1B50, 0x1BB0, 0x1C40, 0x1C50, 0xA620,
      0xA8D0, 0xA900, 0xA9D0, 0xA9F0, 0xAA50, 0xABF0, 0xFF10,
    ] {
    if code >= zero && code < zero + 10 {
      return code - zero
    }
  }
  -1
}

///|
// With adjacent numeric fields Java caps the parse at the original start
// plus the pattern width. Padding and a sign consume that same allowance;
// a non-digit may end the number sooner, leaving padding for the next field.
fn date_adjacent_number(parts : Array[DatePart], index : Int32) -> Bool {
  if index + 1 < parts.length() {
    match parts[index + 1] {
      Field(next, count) =>
        next != 'X' &&
        next != 'Z' &&
        next != 'E' &&
        next != 'a' &&
        !((next == 'M' || next == 'L') && count >= 3) &&
        next != 'z' &&
        next != 'G'
      _ => false
    }
  } else {
    false
  }
}

///|
fn date_number(
  text : String,
  start : Int32,
  width : Int32?,
) -> (Int32, Int32, Bool) raise ArffError {
  let end = match width {
    Some(n) => {
      if n > text.length() - start {
        raise Invalid("truncated date field")
      }
      start + n
    }
    None => text.length()
  }
  let mut pos = start
  while pos < end && (text[pos] == 32 || text[pos] == 9) {
    pos += 1
  }
  let negative = pos < end && text[pos] == 45
  if negative {
    pos += 1
  }
  let digits = pos
  let mut value = 0
  let mut overflow = false
  while pos < end {
    let c = date_decimal_digit(text[pos])
    if c < 0 {
      break
    }
    if value > (2147483647 - c) / 10 {
      // The coefficient alone can overflow even when a negative exponent
      // later scales the field back into range.
      overflow = true
    } else {
      value = value * 10 + c
    }
    pos += 1
  }
  if pos == digits {
    raise Invalid("date field requires digits")
  }
  // Java's integer-only DecimalFormat still consumes E[-]digits. Do not
  // consume an incomplete exponent, a literal E or a following field.
  if pos < end && text[pos] == 'E' {
    let exp_start = pos + 1
    let first = if exp_start < end && text[exp_start] == '-' {
      exp_start + 1
    } else {
      exp_start
    }
    let mut last = first
    while last < end && date_decimal_digit(text[last]) >= 0 {
      last += 1
    }
    if last > first {
      let number = StringBuilder()
      for i in digits..<last {
        if i == pos || text[i] == '-' {
          number.write_char(text[i].unsafe_to_char())
        } else {
          number.write_char((48 + date_decimal_digit(text[i])).unsafe_to_char())
        }
      }
      let scaled = decimal(number.to_string())
      if scaled >= 2147483648.0 {
        raise Invalid("date field exceeds signed 32-bit range")
      }
      let truncated = scaled.to_int()
      return (if negative { -truncated } else { truncated }, last, false)
    }
  }
  if overflow {
    raise Invalid("date field exceeds signed 32-bit range")
  }
  // Negative fields may be superseded before strict resolution.
  (if negative { -value } else { value }, pos, !negative && pos - digits == 2)
}

///|
/// Parse English-locale Java date patterns; values are UTC epoch milliseconds.
/// Abbreviated years use SimpleDateFormat's rolling 80-year start.
pub fn parse_date(text : String, pattern : String) -> Double raise ArffError {
  check_unicode(text)
  parse_date_window(text, pattern, date_century_start())
}

///|
fn date_century_start() -> Double {
  let now = @env.now().to_double()
  let days = (now / 86400000.0).to_int64()
  let (year, month, day) = date_from_days(days)
  let start_year = year - 80
  let start_day = if day > month_days(start_year, month) {
    month_days(start_year, month)
  } else {
    day
  }
  days_from_date(start_year, month, start_day).to_double() * 86400000.0 +
  now -
  days.to_double() * 86400000.0
}

///|
fn date_selector_target(
  selected : Int32,
  year : Int32,
  first : Int64,
  dow : Int32,
  week_of_month : Int32,
  weekday_ordinal : Int32,
  week_number : Int32,
) -> Int64 {
  if selected == 1 {
    first -
    weekday_index(first).to_int64() +
    (week_of_month - 1).to_int64() * 7L +
    dow.to_int64()
  } else if selected == 2 {
    let ordinal = if weekday_ordinal > 0 { weekday_ordinal } else { 1 }
    first +
    ((dow - weekday_index(first) + 7) % 7).to_int64() +
    (ordinal - 1).to_int64() * 7L
  } else if selected == 4 {
    first_week_start(year) + (week_number - 1).to_int64() * 7L + dow.to_int64()
  } else {
    first
  }
}

///|
// setWeekDate reads ERA from a leniently normalized copy before replacing
// y/M/d. In particular the first Sunday of year 1 falls in the BC era.
fn prior_date_is_bc(
  year : Int32,
  month : Int32,
  day : Int32,
  selected : Int32,
  dow : Int32,
  week_of_month : Int32,
  weekday_ordinal : Int32,
  week_number : Int32,
  day_of_year : Int32,
) -> Bool {
  let boundary = days_from_date(1, 1, 1)
  if selected == 3 {
    return days_from_date(year, 1, 1) + day_of_year.to_int64() - 1L < boundary
  }
  if selected == 4 {
    return first_week_start(year) +
      (week_number - 1).to_int64() * 7L +
      dow.to_int64() <
      boundary
  }
  let delta = date_floor_div64(month.to_int64() - 1L, 12L)
  let first = days_from_date(
    year + delta.to_int(),
    (month.to_int64() - delta * 12L).to_int(),
    1,
  )
  let prior = if selected == 0 {
    first + day.to_int64() - 1L
  } else {
    date_selector_target(
      selected, year, first, dow, week_of_month, weekday_ordinal, week_number,
    )
  }
  prior < boundary
}

///|
fn parse_date_window(
  text : String,
  pattern : String,
  century_start : Double,
  context~ : DateContext = DateContext::new(),
  next_century~ : Bool = false,
) -> Double raise ArffError {
  let parts = date_parts(pattern)
  let mut pos = 0
  let (start_year, _, _) = date_from_days(
    @double.floor(century_start / 86400000.0).to_int64(),
  )
  let mut ambiguous_year = false
  let mut year = 1970
  let mut week_year = 1970
  let mut week_number = 1
  let mut year_stamp = -1
  let mut has_calendar_year = false
  let mut week_year_stamp = -1
  let mut has_week_year = false
  let mut has_week_number = false
  let mut week_of_month = 0
  let mut has_week_of_month = false
  let mut week_of_month_stamp = -1
  let mut weekday_ordinal = 0
  let mut has_weekday_ordinal = false
  let mut month = 1
  let mut day = 1
  let mut day_of_year = 0
  let mut has_day_of_year = false
  let mut has_month = false
  let mut month_stamp = -1
  let mut has_day = false
  let mut weekday = -1
  let mut weekday_stamp = -1
  let mut day_stamp = -1
  let mut week_stamp = -1
  let mut weekday_ordinal_stamp = -1
  let mut doy_stamp = -1
  let mut hour24 : Int32? = None
  let mut hour12 : Int32? = None
  let mut ampm = -1
  let mut minute = 0
  let mut second = 0
  let mut millis = 0
  let mut zone : DateZone = { id: context.id, raw: None, dst: None, }
  let mut before_common_era = false
  let mut has_era = false
  for index, part in parts {
    match part {
      Literal(s) =>
        for code in s.code_units() {
          if pos >= text.length() || text[pos] != code {
            raise Invalid("date literal mismatch")
          }
          pos += 1
        }
      Field(c, n) =>
        if c == 'E' {
          let (found, width) = date_text_name(text, pos, false)
          if found < 0 {
            raise Invalid("invalid English weekday name")
          }
          weekday = found
          weekday_stamp = index
          pos += width
        } else if (c == 'M' || c == 'L') && n >= 3 {
          let (found, width) = date_text_name(text, pos, true)
          if found < 0 {
            raise Invalid("invalid English month name")
          }
          month = found + 1
          has_month = true
          month_stamp = index
          pos += width
        } else if c == 'G' {
          has_era = true
          let (ad, ad_width) = date_name_index(text, pos, ["AD"])
          if ad >= 0 {
            before_common_era = false
            pos += ad_width
          } else {
            let (bc, bc_width) = date_name_index(text, pos, ["BC"])
            if bc >= 0 {
              before_common_era = true
              pos += bc_width
            } else {
              raise Invalid("expected AD or BC era")
            }
          }
        } else if c == 'a' {
          let names = ["AM", "PM"]
          let (found, width) = date_name_index(text, pos, names)
          if found < 0 {
            raise Invalid("expected AM or PM")
          }
          ampm = found
          pos += width
        } else if c == 'z' || c == 'Z' || c == 'X' {
          while pos < text.length() && (text[pos] == 32 || text[pos] == 9) {
            pos += 1
          }
          let (offset, consumed) = date_parse_zone(text, pos, c, n, zone)
          zone = offset
          pos += consumed
        } else {
          let adjacent = date_adjacent_number(parts, index)
          let (v, next_pos, two_digits) = date_number(
            text,
            pos,
            if adjacent {
              Some(n)
            } else {
              None
            },
          )
          pos = next_pos
          // SimpleDateFormat keeps one pivot flag across both year kinds.
          // A literal year overrides its value but does not set the flag.
          let field_value = if (c == 'y' || c == 'Y') && n <= 2 && two_digits {
            let candidate = start_year / 100 * 100 + v
            ambiguous_year = candidate == start_year
            if candidate < start_year {
              candidate + 100
            } else {
              candidate
            }
          } else {
            v
          }
          match c {
            'Y' => {
              week_year = field_value
              has_week_year = true
              week_year_stamp = index
            }
            'w' => {
              week_number = v
              has_week_number = true
              week_stamp = index
            }
            'W' => {
              week_of_month = v
              has_week_of_month = true
              week_of_month_stamp = index
            }
            'F' => {
              weekday_ordinal = v
              has_weekday_ordinal = true
              weekday_ordinal_stamp = index
            }
            'y' => {
              has_calendar_year = true
              year = field_value
              year_stamp = index
            }
            'M' | 'L' => {
              month = v
              has_month = true
              month_stamp = index
            }
            'd' => {
              day = v
              has_day = true
              day_stamp = index
            }
            'u' => {
              // Distinguish an invalid stamp from absent (-1) and Sunday (0).
              weekday = if v < 1 || v > 7 { -2 } else { v % 7 }
              weekday_stamp = index
            }
            'D' => {
              day_of_year = v
              has_day_of_year = true
              doy_stamp = index
            }
            'E' => ()
            'H' | 'h' | 'K' | 'k' => {
              // SimpleDateFormat checks one-based clocks before mapping
              // midnight/noon to zero. Later stamps cannot undo that error.
              if (c == 'k' && (v < 1 || v > 24)) ||
                (c == 'h' && (v < 1 || v > 12)) {
                raise Invalid("invalid one-based clock hour")
              }
              if c == 'H' || c == 'k' {
                hour24 = Some(if c == 'k' && v == 24 { 0 } else { v })
              } else {
                hour12 = Some(if c == 'h' && v == 12 { 0 } else { v })
              }
            }
            'm' => minute = v
            's' => second = v
            'S' => millis = v
            _ => ()
          }
        }
    }
  }
  // Weka calls DateFormat.parse(String), whose ParsePosition permits a suffix.
  // Field parsing itself must still consume every required pattern component.
  let use_week_year = week_year_stamp > year_stamp
  if (!use_week_year && year < 1) ||
    year < -292269055 ||
    year > 292278995 ||
    (use_week_year && (week_year < -292269055 || week_year > 292278995)) {
    raise Invalid("year outside Java Date long-millisecond calendar envelope")
  }
  if weekday == -2 ||
    week_number < 1 ||
    week_number > 53 ||
    (has_week_of_month && (week_of_month < 1 || week_of_month > 6)) ||
    (has_weekday_ordinal && (weekday_ordinal < 1 || weekday_ordinal > 5)) ||
    (has_day_of_year && (day_of_year < 1 || day_of_year > 366)) ||
    (!use_week_year && (day < 1 || day > 31 || month < 1 || month > 12)) {
    raise Invalid("calendar field outside range")
  }
  // Only the final raw offset stamp is subject to Calendar's range.
  // A later numeric or named field may replace an earlier offset.
  if zone.raw is Some(raw) && (raw < -13 * 3600 || raw > 14 * 3600) {
    raise Invalid("timezone offset outside -13:00..+14:00")
  }
  // H/k and K/h are separate stamps and must ultimately agree.
  if (hour12 is Some(v) && (v < 0 || v > 11)) ||
    (hour24 is Some(v) && (v < 0 || v > 23)) ||
    minute < 0 ||
    minute > 59 ||
    second < 0 ||
    second > 59 ||
    millis < 0 ||
    millis > 999 {
    raise Invalid("invalid clock field value")
  }
  let hour = hour24.unwrap_or(
    hour12.unwrap_or(0) + (if ampm < 0 { 0 } else { ampm }) * 12,
  )
  // Every explicitly supplied clock field must agree with the resolved time.
  if (hour24 is Some(value) && value != hour) ||
    (hour12 is Some(value) && value != hour % 12) ||
    (ampm >= 0 && ampm != hour / 12) {
    raise Invalid("conflicting hour fields")
  }
  let check_century = !next_century && ambiguous_year
  if next_century {
    if has_calendar_year {
      year += 100
    }
    if has_week_year {
      week_year += 100
    }
  }
  if before_common_era {
    year = 1 - year
  }
  let selected = date_calendar_selection(
    month_stamp, day_stamp, week_of_month_stamp, weekday_ordinal_stamp, doy_stamp,
    week_stamp, weekday_stamp,
  )
  // CalendarBuilder selects setWeekDate when Y is newer than y. It
  // replaces calendar year/month/day. D, W and F remain constraints on
  // that date, not competing ways to choose it. Absent w defaults to 1.
  if use_week_year {
    // setWeekDate builds with the effective era but compares the
    // resulting signed week year to the original (unconverted) Y.
    // The era is taken from the normalized preceding calendar year.
    let dow = if weekday < 0 { 0 } else { weekday }
    let bc = prior_date_is_bc(
      year, month, day, selected, dow, week_of_month, weekday_ordinal, week_number,
      day_of_year,
    )
    let selected_year = if bc { 1 - week_year } else { week_year }
    let actual_days = first_week_start(selected_year) +
      (week_number - 1).to_int64() * 7L +
      dow.to_int64()
    let (actual_year, actual_month, actual_day) = date_from_days(actual_days)
    let (wy, wn) = week_year_and_number(actual_days)
    let resolved = days_from_date(actual_year, actual_month, actual_day)
    let first = days_from_date(actual_year, actual_month, 1)
    let week_of_month_value = (
        resolved - (first - weekday_index(first).to_int64())
      ) /
      7L +
      1L
    let day_of_year_value = resolved - days_from_date(actual_year, 1, 1) + 1L
    if strict_week_year(resolved, actual_year, wy) != week_year ||
      wn != week_number ||
      (
        has_weekday_ordinal &&
        (resolved - first) / 7L + 1L != weekday_ordinal.to_int64()
      ) ||
      (has_week_of_month && week_of_month_value != week_of_month.to_int64()) ||
      (has_day_of_year && day_of_year_value != day_of_year.to_int64()) {
      raise Invalid("invalid or conflicting week-of-year date")
    }
    year = actual_year
    month = actual_month
    day = actual_day
  } else {
    // Preserve requested calendar values so non-lenient Weka semantics can
    // reject fields that normalize during GregorianCalendar.computeTime().
    let requested_year = year
    let requested_month = month
    let requested_day = day
    // Missing fields follow Calendar.clear(): 1970, January and midnight.
    // A supplied weekday without a day chooses its first occurrence in month;
    // W/F/w choose Sunday if the weekday itself was omitted.

    if selected == 3 {
      let target = days_from_date(year, 1, 1) + (day_of_year - 1).to_int64()
      let (ty, tm, td) = date_from_days(target)
      let day_of_month_wins = has_day && doy_stamp < day_stamp
      if ty != year ||
        (has_month && tm != month) ||
        (has_day && td != day) ||
        (!has_month && day_of_month_wins && tm != 1) {
        raise Invalid("day-of-year conflicts with calendar date")
      }
      if weekday_stamp >= 0 && weekday_index(target) != weekday {
        raise Invalid("weekday conflicts with day-of-year")
      }
      month = tm
      day = td
    } else if !has_day || selected != 0 {
      let dow = if weekday < 0 { 0 } else { weekday }
      let first = days_from_date(year, month, 1)
      let target = date_selector_target(
        selected, year, first, dow, week_of_month, weekday_ordinal, week_number,
      )
      if year == 1582 && month == 10 && (selected == 1 || selected == 2) {
        let cutover_first = days_from_date(1582, 10, 1)
        let civil_offset = target - cutover_first
        if civil_offset >= 4L && civil_offset <= 13L {
          raise Invalid("weekday selector lands in the Gregorian cutover gap")
        }
      }
      let (ty, tm, td) = date_from_days(target)
      if (
          has_calendar_year && ty != year && !(!has_era && year == 1 && ty == 0)
        ) ||
        (has_month && selected != 4 && tm != month) {
        raise Invalid("week fields conflict with calendar date")
      }
      year = ty
      month = tm
      day = td
    }
    if (
        has_calendar_year &&
        year != requested_year &&
        !(!has_era && requested_year == 1 && year == 0)
      ) ||
      (has_month && month != requested_month) ||
      (has_day && day != requested_day) {
      raise Invalid("explicit calendar field changed during strict resolution")
    }
    let resolved = days_from_date(year, month, day)
    let resolved_doy = resolved - days_from_date(year, 1, 1) + 1L
    if has_day_of_year && resolved_doy != day_of_year.to_int64() {
      raise Invalid("day-of-year conflicts with selected calendar date")
    }
    let first = days_from_date(year, month, 1)
    if (
        has_week_number &&
        (week_number < 1 || week_year_and_number(resolved).1 != week_number)
      ) ||
      (
        has_week_of_month &&
        (
          week_of_month < 1 ||
          (resolved - (first - weekday_index(first).to_int64())) / 7L + 1L !=
          week_of_month.to_int64()
        )
      ) ||
      (
        has_weekday_ordinal &&
        (
          weekday_ordinal < 1 ||
          (resolved - first) / 7L + 1L != weekday_ordinal.to_int64()
        )
      ) {
      raise Invalid("week fields conflict with calendar date")
    }
  }
  if month < 1 ||
    month > 12 ||
    day < 1 ||
    day > month_days(year, month) ||
    (year == 1582 && month == 10 && day >= 5 && day <= 14) {
    raise Invalid("invalid Gregorian date/time")
  }
  // Only a winning W/F selector constructs a civil date in the skipped
  // interval. If d, D or w won instead, the week fields merely constrain
  // the result and were checked above against continuous elapsed days.
  if !use_week_year &&
    year == 1582 &&
    month == 10 &&
    day >= 15 &&
    (selected == 1 || selected == 2) {
    raise Invalid("week fields invalid at Gregorian cutover")
  }
  let days = days_from_date(year, month, day)
  // Strict GregorianCalendar validates an explicitly supplied weekday against
  // an explicit calendar date; a weekday without a day remains a selector.
  if has_day && weekday >= 0 && weekday_index(days) != weekday {
    raise Invalid("weekday conflicts with calendar date")
  }
  let clock = hour * 3600000 + minute * 60000 + second * 1000 + millis
  let wall = days.to_double() * 86400000.0 + clock.to_double()
  let shift = date_zone_offset(zone, wall) * 1000
  // Java validates the integer instant before Weka stores it as a Double.
  // A rounded wall clock may be off by an entire ULP after subtracting a
  // zone, and even an out-of-range instant can round to a legal endpoint.
  let value = date_epoch(days, clock - shift)
  let normalized = date_zone_normalized_wall(zone, value)
  if normalized != value + shift.to_double() &&
    date_format_at(normalized, parts, 0) != date_format_at(wall, parts, 0) {
    raise Invalid("date fields changed by timezone normalization")
  }
  // Compare the actual resolved instant (including week selectors and
  // offset), not a second, approximate implementation of field selection.
  // At most one retry; the first pass has not changed the column state.
  if check_century && value < century_start {
    return parse_date_window(
      text,
      pattern,
      century_start,
      context~,
      next_century=true,
    )
  }
  context.id = zone.id
  value
}

///|
// Normalize to a quotient and remainder of like signs so even the
// multiplication at Long.MIN_VALUE cannot overflow before addition.
fn date_epoch(days : Int64, clock : Int32) -> Double raise ArffError {
  let carry = date_floor_div64(clock.to_int64(), 86400000L)
  let day = days + carry
  let rest = clock.to_int64() - carry * 86400000L
  let (q, r) = if day < 0L && rest != 0L {
    (day + 1L, rest - 86400000L)
  } else {
    (day, rest)
  }
  let limit = 9223372036854775807L / 86400000L
  let tail = 9223372036854775807L % 86400000L
  if q > limit ||
    q < -limit ||
    (q == limit && r > tail) ||
    (q == -limit && r < -tail - 1L) {
    raise Invalid("date exceeds Java Date long-millisecond range")
  }
  (q * 86400000L + r).to_double()
}

///|
fn padded_date(value : Int32, width : Int32) -> String {
  let text = value.to_string()
  let out = StringBuilder()
  for i = text.length(); i < width; i = i + 1 {
    out.write_char('0')
  }
  out.write_string(text)
  out.to_string()
}

///|
// GregorianCalendar.getWeekYear probes the next January without
// clearing the BC era. Its YEAR = y + 1 then means astronomical -y.
// WEEK_OF_YEAR is still determined independently by the week starts.
fn strict_week_year(days : Int64, year : Int32, ordinary : Int32) -> Int32 {
  if year > 0 {
    return ordinary
  }
  let remaining = days_from_date(year + 1, 1, 1) - days
  let overlap = weekday_index(days_from_date(-year, 1, 1))
  year + (if remaining <= overlap.to_int64() { 1 } else { 0 })
}

///|
fn date_integer_instant(value : Double) -> Int64 raise ArffError {
  if !finite(value) ||
    value < -9223372036854775808.0 ||
    value > 9223372036854775808.0 {
    raise Invalid("date exceeds Java Date long-millisecond range")
  }
  // Java saturates +2^63 to the largest long, which has no exact Double.
  if value == 9223372036854775808.0 {
    return 9223372036854775807L
  }
  let instant = value.to_int64()
  if instant.to_double() != value {
    raise Invalid("date must contain whole milliseconds")
  }
  instant
}

///|
// Numeric aliases that set the same Calendar field. In particular,
// an H stamp does not supersede h: those two still constrain each other.
fn date_stamp(c : Char) -> Char {
  match c {
    'k' => 'H'
    'h' => 'K'
    'L' => 'M'
    'E' => 'u'
    _ => c
  }
}

///|
fn date_overridden(
  parts : Array[DatePart],
  index : Int32,
  c : Char,
  use_week_year : Bool,
) -> Bool {
  // setWeekDate replaces MONTH and DAY_OF_MONTH even when they appear
  // after Y. D, W and F are still strict constraints on the result.
  if use_week_year && (c == 'M' || c == 'L' || c == 'd') {
    return true
  }
  for i in (index + 1)..<parts.length() {
    if parts[i] is Field(next, _) &&
      (date_stamp(next) == date_stamp(c) || (c == 'Y' && next == 'y')) {
      return true
    }
  }
  false
}

///|
fn date_format_at(
  value : Double,
  parts : Array[DatePart],
  zone : Int32,
  zone_name~ : String = "",
  adjust_ms~ : Int32 = 0,
  full_year~ : Bool = false,
  literal_year~ : Bool = false,
  prior_year~ : Int32? = None,
) -> String raise ArffError {
  let instant = date_integer_instant(value)
  let civil = instant % 86400000L +
    zone.to_int64() * 60000L +
    adjust_ms.to_int64()
  let carry = date_floor_div64(civil, 86400000L)
  let days = instant / 86400000L + carry
  let rest = (civil - carry * 86400000L).to_int()
  let (y, m, d) = date_from_days(days)
  // Prefer signed astronomical Y with AD, except at the BC/AD
  // boundary where the strict week-year check needs the BC stamp.
  let mut use_week_year = false
  for part in parts {
    match part {
      Field('Y', _) => use_week_year = true
      Field('y', _) => use_week_year = false
      _ => ()
    }
  }
  let emit_bc = if y <= 0 && use_week_year {
    let (wy, _) = week_year_and_number(days)
    strict_week_year(days, y, wy) != wy
  } else {
    y <= 0
  }
  let out = StringBuilder()
  for index, part in parts {
    match part {
      Literal(s) => out.write_string(s)
      Field(c, n) =>
        match c {
          'X' => out.write_string(date_format_zone(zone, c, n))
          'G' => out.write_string(if emit_bc { "BC" } else { "AD" })
          'z' | 'Z' =>
            out.write_string(
              if zone_name == "" {
                date_format_zone(zone, c, n)
              } else {
                zone_name
              },
            )
          'E' => out.write_string(weekday_names(n <= 3)[weekday_index(days)])
          'M' | 'L' if n >= 3 => out.write_string(month_names(n == 3)[m - 1])
          'a' => out.write_string(if rest / 3600000 < 12 { "AM" } else { "PM" })
          _ => {
            let hour = rest / 3600000
            let v = match c {
              'y' => {
                let year_of_era = prior_year.unwrap_or(
                  if y <= 0 {
                    1 - y
                  } else {
                    y
                  },
                )
                if n == 2 && !full_year {
                  year_of_era % 100
                } else {
                  year_of_era
                }
              }
              'Y' => {
                let wy = strict_week_year(days, y, week_year_and_number(days).0)
                if n == 2 && !full_year && wy > 0 {
                  wy % 100
                } else {
                  wy
                }
              }
              'w' => week_year_and_number(days).1
              'W' => {
                let first = days_from_date(y, m, 1)
                ((days - (first - weekday_index(first).to_int64())) / 7L + 1L).to_int()
              }
              'F' => {
                let first = days_from_date(y, m, 1)
                let first_matching = first +
                  (weekday_index(days) - weekday_index(first) + 7).to_int64() %
                  7L
                ((days - first_matching) / 7L + 1L).to_int()
              }
              'M' | 'L' => m
              'd' => d
              'D' => (days - days_from_date(y, 1, 1) + 1L).to_int()
              'u' => (weekday_index(days) + 6) % 7 + 1
              'H' => hour
              'k' => if hour == 0 { 24 } else { hour }
              'h' => if hour % 12 == 0 { 12 } else { hour % 12 }
              'K' => hour % 12
              'm' => rest / 60000 % 60
              's' => rest / 1000 % 60
              'S' => rest % 1000
              _ => 0
            }
            // Exactly two digits trigger the rolling century window even
            // under y. Pad small literal years so 0023 cannot become 2023.
            let width = if full_year && (c == 'y' || c == 'Y') && n <= 2 {
              4
            } else {
              n
            }
            if date_adjacent_number(parts, index) &&
              (width > n || v.to_string().length() > n) &&
              date_overridden(parts, index, c, use_week_year) {
              // A winning stamp supplies the actual value. Keep the first one
              // legal and inside its width (e.g. Hmm HH at 16:30). The
              // complete candidate must still parse to the exact instant.
              out.write_string(padded_date(1, n))
            } else if literal_year &&
              (c == 'y' || c == 'Y') &&
              n == 2 &&
              v >= -9 &&
              v <= 9 {
              // Preserve the fixed field boundary without presenting two
              // digits to SimpleDateFormat's sliding-century rule.
              if v >= 0 {
                out.write_char(' ')
              }
              out.write_string(v.to_string())
            } else if v < 0 {
              out.write_char('-')
              // The sign also counts towards the fixed adjacent field width.
              let digits = if date_adjacent_number(parts, index) {
                width - 1
              } else {
                width
              }
              out.write_string(padded_date(-v, digits))
            } else {
              out.write_string(padded_date(v, width))
            }
          }
        }
    }
  }
  out.to_string()
}

///|
pub fn format_date(value : Double, pattern : String) -> String raise ArffError {
  format_date_in_column(
    value,
    pattern,
    date_century_start(),
    DateContext::new(),
  )
}

///|
fn format_date_in_column(
  value : Double,
  pattern : String,
  pivot : Double,
  context : DateContext,
) -> String raise ArffError {
  let parts = date_parts(pattern)
  let mut has_zone = false
  let mut has_named_zone = false
  let mut short_year = false
  let mut calendar_year = false
  let mut prior_year_matters = false
  let mut has_millis = false
  let mut quantum = 86400000
  for part in parts {
    if part is Field(c, n) {
      match c {
        'z' | 'Z' => {
          has_zone = true
          has_named_zone = true
        }
        'X' => has_zone = true
        'y' | 'Y' => {
          if n <= 2 {
            short_year = true
          }
          if c == 'y' {
            calendar_year = true
          }
          prior_year_matters = c == 'Y' && calendar_year
        }
        'a' => if quantum > 43200000 { quantum = 43200000 }
        'H' | 'h' | 'K' | 'k' => if quantum > 3600000 { quantum = 3600000 }
        'm' => if quantum > 60000 { quantum = 60000 }
        's' => if quantum > 1000 { quantum = 1000 }
        'S' => has_millis = true
        _ => ()
      }
    }
  }
  // Each representation, including the long-year fallback, must reparse
  // to exactly the same instant. In particular yyMMdd cannot be widened.
  let instant = date_integer_instant(value)
  let wide = value >= 9007199254740992.0 || value <= -9007199254740992.0
  fn candidate(shift : Int32, offset : Int32, name : String) -> String? {
    let mut adjustment = shift
    if wide {
      // A coarse pattern may have produced this Double from a nearby
      // integral second/minute. Try the closest civil time expressible
      // by the pattern; the exact reparse below is still mandatory.
      let rem = (instant % quantum.to_int64()).to_int() + shift + offset * 60000
      let part = (rem % quantum + quantum) % quantum
      let last = if has_millis { 999 } else { 0 }
      if part > last {
        let delta = if part - last <= quantum - part {
          last - part
        } else {
          quantum - part
        }
        if delta < -512 || delta > 512 {
          return None
        }
        adjustment += delta
      }
    }
    // If Y wins, y supplies only the preliminary era. Near the era
    // boundary its natural spelling may roll into the other era. Try
    // anchors on both sides, still requiring an exact parse in context.
    let spellings = if short_year { 3 } else { 1 }
    for
      attempt in 0..<(if prior_year_matters {
        3 * spellings
      } else {
        spellings
      }) {
      let i = attempt % spellings
      let prior_year = match attempt / spellings {
        0 => None
        1 => Some(0)
        _ => Some(2)
      }
      let text = date_format_at(
        value,
        parts,
        offset,
        adjust_ms=adjustment,
        zone_name=name,
        full_year=i == 1,
        literal_year=i == 2,
        prior_year~,
      ) catch {
        _ => continue
      }
      // A previous named zone takes precedence over global names. Test
      // candidates transactionally so failed spellings cannot leak state.
      let trial = { ..context, id: context.id, }
      if (try
          parse_date_window(text, pattern, pivot, context=trial) == value
        catch {
          _ => false
        }) {
        context.id = trial.id
        return Some(text)
      }
    }
    None
  }
  if candidate(0, 0, "") is Some(text) {
    return text
  }
  // S supplies the fraction independently of s. In HH:mm.SSS the
  // seconds still have to be zero in local time. Floor, not truncate,
  // because historical timestamps before 1970 have negative epochs.
  let aligned = if has_millis {
    @double.floor(value / 1000.0) * 1000.0
  } else {
    value
  }
  if has_zone && (wide || quantum < 60000 || aligned % 60000.0 == 0.0) {
    // A date-only z/Z/X pattern may represent local midnight, not UTC midnight.
    // Try the smallest fixed offset that preserves every supplied millisecond.
    for magnitude = 1; magnitude <= 14 * 60; magnitude = magnitude + 1 {
      for zone in [magnitude, -magnitude] {
        if zone < -13 * 60 {
          continue
        }
        let shifted = aligned + zone.to_double() * 60000.0
        if !wide && shifted % quantum.to_double() != 0.0 {
          continue
        }
        if candidate(0, zone, "") is Some(text) {
          return text
        }
      }
    }
  }
  // Historical raw offsets can include seconds (e.g. Shanghai +08:05:43).
  // Neither UTC nor a numeric offset can encode such a local midnight.
  // Try the existing English standard/daylight names with their actual
  // historical wall times. Never round the epoch or emit a name for X.
  if has_named_zone && (wide || aligned % 1000.0 == 0.0) {
    for index, (initial, start, count) in date_zone_utc_meta {
      let (raw, dst) = date_zone_lookup(
        value, initial, start, count, date_zone_utc_events,
      )
      let saving = date_zone_rule_meta[index].1
      // Some long labels resolve to a different zone (Honolulu rather
      // than Adak), while the abbreviation can identify it unambiguously.
      for column in [0, 2, 1, 3] {
        let extra = if column < 2 {
          if (date_zone_auto_masks[index] & (1 << (column + 1))) != 0 {
            dst
          } else {
            0
          }
        } else if saving == 0 {
          dst
        } else {
          saving
        }
        let shift = (raw + extra) * 1000
        if !wide && (aligned + shift.to_double()) % quantum.to_double() != 0.0 {
          continue
        }
        if candidate(shift, 0, date_zone_rule_names[index][column])
          is Some(text) {
          return text
        }
      }
    }
  }
  raise Invalid("date pattern would lose timestamp precision")
}
