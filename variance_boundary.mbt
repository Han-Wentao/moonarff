///|
// Only called near binary64 overflow, after validation. In units of 2^-1074
// every finite number is a signed integer. Keep sums and squares exact so
// a rounding error in the fast normalized path cannot decide overflow.
fn boundary_variance(
  rows : Array[Record],
  index : Int32,
  count : Int32,
) -> Double raise ArffError {
  let mut sum = @bigint.BigInt::from_int(0)
  let mut squares = sum
  for row in rows {
    match row.values[index] {
      Number(x) | DateValue(x) => {
        let (digits, shift) = binary64_units(x)
        let mantissa = @bigint.BigInt::from_uint64(digits)
        let magnitude = mantissa << shift
        sum = if x < 0.0 { sum - magnitude } else { sum + magnitude }
        squares = squares + ((mantissa * mantissa) << (shift * 2))
      }
      _ => ()
    }
  }
  let n = @bigint.BigInt::from_int(count)
  let numerator = n * squares - sum * sum
  // In the top binade a binary64 ULP is 2^971, i.e. 2^(2148+971)
  // squared input units. Round once to nearest, ties to even.
  let unit = (n * @bigint.BigInt::from_int(count - 1)) << 3119
  let significand = rounded_significand(numerator, unit)
  if significand >= 0x20000000000000UL {
    raise Invalid("sample variance overflow")
  }
  ((2045UL << 52) + significand).reinterpret_as_double()
}
