///|
// Only called near binary64 underflow or overflow, after validation. In units of 2^-1074
// every finite number is a signed integer. Keep sums and squares exact so
// a rounding error in the fast normalized path cannot erase or invent the last bit.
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
  // Squared terms are in units of 2^-2148. Convert to 2^-1074 units
  // in the denominator, keeping the remainder until the final rounding.
  rounded_binary64(numerator, (n * @bigint.BigInt::from_int(count - 1)) << 1074)
}
