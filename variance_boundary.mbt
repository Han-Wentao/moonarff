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
        let bits = x.reinterpret_as_uint64()
        let exponent = ((bits >> 52) & 2047UL).to_int()
        let fraction = bits & 0xfffffffffffffUL
        let mantissa = @bigint.BigInt::from_uint64(
          if exponent == 0 {
            fraction
          } else {
            fraction | 0x10000000000000UL
          },
        )
        let shift = if exponent == 0 { 0 } else { exponent - 1 }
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
  // RC1 has exact integer division but no combined div_rem operation.
  let q = numerator / unit
  if q.bit_length() > 53 {
    raise Invalid("sample variance overflow")
  }
  let mut significand = q.to_uint64()
  let remainder = numerator - q * unit
  let twice = remainder + remainder
  if twice > unit || (twice == unit && (significand & 1UL) == 1UL) {
    significand += 1UL
  }
  if significand >= 0x20000000000000UL {
    raise Invalid("sample variance overflow")
  }
  ((2045UL << 52) + significand).reinterpret_as_double()
}
