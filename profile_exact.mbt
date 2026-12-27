///|
// A finite binary64 magnitude in units of 2^-1074 is digits << shift.
fn binary64_units(x : Double) -> (UInt64, Int32) {
  let bits = x.reinterpret_as_uint64()
  let exponent = ((bits >> 52) & 2047UL).to_int()
  let fraction = bits & 0xfffffffffffffUL
  if exponent == 0 {
    (fraction, 0)
  } else {
    (fraction | 0x10000000000000UL, exponent - 1)
  }
}

///|
// Split each term across at most three signed base-2^32 bins. Even with
// Int32::MAX rows, (2^31-1)*(2^32-1) fits Int64. The largest shift is
// 2045, so indices 0..65 suffice. No per-observation BigInt arithmetic.
fn add_mean_term(bins : FixedArray[Int64], x : Double) -> Unit {
  let (digits, shift) = binary64_units(x)
  let i = shift / 32
  let offset = shift % 32
  let sign = if x < 0.0 { -1L } else { 1L }
  let high = digits >> (32 - offset)
  bins[i] += sign * ((digits << offset) & 0xffffffffUL).reinterpret_as_int64()
  bins[i + 1] += sign * (high & 0xffffffffUL).reinterpret_as_int64()
  bins[i + 2] += sign * (high >> 32).reinterpret_as_int64()
}

///|
// Round a nonnegative ratio once, including ties at the normal/subnormal
// boundary. The unit leaves at most 53 quotient bits.
fn rounded_significand(
  numerator : @bigint.BigInt,
  unit : @bigint.BigInt,
) -> UInt64 raise ArffError {
  let q = numerator / unit
  if q.bit_length() > 53 {
    // Only the variance can exceed the range with finite inputs.
    raise Invalid("sample variance overflow")
  }
  let digits = q.to_uint64()
  let remainder = numerator - q * unit
  let twice = remainder + remainder
  if twice > unit || (twice == unit && (digits & 1UL) == 1UL) {
    digits + 1UL
  } else {
    digits
  }
}

///|
fn rounded_mean(
  bins : FixedArray[Int64],
  count : Int32,
) -> Double raise ArffError {
  let mut sum = @bigint.BigInt::from_int(0)
  for i, bin in bins {
    if bin != 0L {
      sum = sum + (@bigint.BigInt::from_int64(bin) << (32 * i))
    }
  }
  let result = rounded_binary64(sum.abs(), @bigint.BigInt::from_int(count))
  if sum < @bigint.BigInt::from_int(0) {
    -result
  } else {
    result
  }
}

///|
// Round (magnitude / n) * 2^-1074 directly to the nearest binary64.
fn rounded_binary64(
  magnitude : @bigint.BigInt,
  n : @bigint.BigInt,
) -> Double raise ArffError {
  // Find floor(log2(magnitude/n)) - 52; subnormal spacing is one unit.
  let mut shift = (magnitude.bit_length() - n.bit_length() - 52).max(0)
  if shift > 0 && magnitude < n << (52 + shift) {
    shift -= 1
  }
  if shift > 2045 {
    raise Invalid("sample variance overflow")
  }
  let digits = rounded_significand(magnitude, n << shift)
  // Adding the implicit bit supplies the exponent bias (shift + 1).
  // A rounding carry into the next binade is handled by this same sum.
  let bits = (shift.to_uint64() << 52) + digits
  if bits >= 0x7ff0000000000000UL {
    raise Invalid("sample variance overflow")
  }
  bits.reinterpret_as_double()
}
