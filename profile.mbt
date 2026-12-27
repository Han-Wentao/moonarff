///|
/// Numeric summaries exclude missing values; variance uses the sample denominator.
#derive(Eq, Debug)
pub(all) struct NumericSummary {
  count : Int32
  missing : Int32
  minimum : Double?
  maximum : Double?
  mean : Double?
  sample_variance : Double?
}

///|
#derive(Eq, Debug)
pub(all) struct CategoryCount {
  label : String
  count : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ColumnSummary {
  NumericProfile(NumericSummary)
  DateProfile(NumericSummary)
  RelationalProfile(Int32, Int32, Int32)
  NominalProfile(Int32, Array[CategoryCount])
  TextProfile(Int32, Int32, Int32)
}

///|
#derive(Eq, Debug)
pub(all) struct Profile {
  rows : Int32
  columns : Array[ColumnSummary]
}

///|
// Neumaier summation retains low-order terms during cancellation.
// All callers add bounded, normalized finite values.
fn profile_sum_add(
  sum : Double,
  correction : Double,
  value : Double,
) -> (Double, Double) {
  let next = sum + value
  let error = if sum.abs() >= value.abs() {
    sum - next + value
  } else {
    value - next + sum
  }
  (next, correction + error)
}

///|
fn numeric_summary(
  rows : Array[Record],
  index : Int32,
) -> NumericSummary raise ArffError {
  let mut count = 0
  let mut missing = 0
  let mut minimum = @double.infinity
  let mut maximum = @double.neg_infinity
  for row in rows {
    match row.values[index] {
      Missing => missing += 1
      Number(x) | DateValue(x) => {
        if !finite(x) {
          raise Invalid("numeric profile requires finite observations")
        }
        count += 1
        if x < minimum {
          minimum = x
        }
        if x > maximum {
          maximum = x
        }
      }
      _ => raise Invalid("numeric profile received a nonnumeric cell")
    }
  }
  if count == 0 {
    return {
      count,
      missing,
      minimum: None,
      maximum: None,
      mean: None,
      sample_variance: None,
    }
  }
  // Preserve singleton and constant columns exactly, including subnormals.
  if minimum == maximum {
    return {
      count,
      missing,
      minimum: Some(minimum),
      maximum: Some(maximum),
      mean: Some(minimum),
      sample_variance: if count < 2 {
        None
      } else {
        Some(0.0)
      },
    }
  }
  // A midpoint shift retains small spreads at large offsets. Halving first
  // avoids overflow for opposite finite extremes; the range-based midpoint
  // avoids unnecessary underflow for tiny, nearby values.
  let range = maximum - minimum
  let center = if finite(range) {
    minimum + range / 2.0
  } else {
    minimum / 2.0 + maximum / 2.0
  }
  let scale = (minimum - center).abs().max((maximum - center).abs())
  let bins = FixedArray::make(66, 0L)
  let mut sum = 0.0
  let mut correction = 0.0
  for row in rows {
    match row.values[index] {
      Number(x) | DateValue(x) => {
        add_mean_term(bins, x)
        let (next, error) = profile_sum_add(
          sum,
          correction,
          (x - center) / scale,
        )
        sum = next
        correction = error
      }
      _ => ()
    }
  }
  let normalized_mean = (sum + correction) / count.to_double()
  // Keep the scaled center for variance only: undoing the shift can
  // erase the entire mean when large terms have opposite signs.
  let mean = rounded_mean(bins, count)
  // Recenter in a second pass, rather than subtracting raw moments or using
  // products of two differently rounded online means. Normalization avoids
  // overflowing a sum of squares when the final sample variance is finite.
  let mut squares = 0.0
  let mut square_correction = 0.0
  let mut residual = 0.0
  let mut residual_correction = 0.0
  for row in rows {
    match row.values[index] {
      Number(x) | DateValue(x) => {
        let d = (x - center) / scale - normalized_mean
        let (next, error) = profile_sum_add(squares, square_correction, d * d)
        squares = next
        square_correction = error
        let (next_residual, error_residual) = profile_sum_add(
          residual, residual_correction, d,
        )
        residual = next_residual
        residual_correction = error_residual
      }
      _ => ()
    }
  }
  let residual_sum = residual + residual_correction
  // Correct for rounding of the normalized mean. The exact centered sum of
  // squares is nonnegative; clamp only the final roundoff below zero.
  let normalized_m2 = (squares +
  square_correction -
  residual_sum * (residual_sum / count.to_double())).max(0.0)
  let estimate = scale * (scale * (normalized_m2 / (count - 1).to_double()))
  // The two extreme observations alone imply variance >= range^2/(2*(n-1)).
  // With an Int32 count, a spread this large cannot fit even at maximum n.
  if scale > 1.0e159 {
    raise Invalid("sample variance overflow")
  }
  // Centered sample variance is at most n/(n-1) * scale^2. Below this
  // conservative cutoff it cannot reach half the smallest subnormal.
  let variance = if scale < 1.0e-163 {
    0.0
  } else if !finite(estimate) || estimate >= 1.79769e308 || estimate <= 3.0e-308 {
    boundary_variance(rows, index, count)
  } else {
    estimate
  }
  if !finite(mean) || !finite(variance) {
    raise Invalid(
      "numeric profile overflow; values exceed finite summary range",
    )
  }
  {
    count,
    missing,
    minimum: Some(minimum),
    maximum: Some(maximum),
    mean: Some(mean),
    sample_variance: Some(variance),
  }
}

///|
/// Summarize all columns without imputing missing data or discarding unused labels.
/// Text profile stores (missing, present, maximum UTF-16 length), not raw text.
pub fn profile(
  data : Dataset,
  limits~ : Limits = Limits::default(),
) -> Profile raise ArffError {
  validate(data, limits~)
  let columns = []
  for i, attribute in data.schema.attributes {
    let summary = match attribute.kind {
      Numeric => NumericProfile(numeric_summary(data.rows, i))
      Date(_) => DateProfile(numeric_summary(data.rows, i))
      Relational(_) => {
        let mut missing = 0
        let mut present = 0
        let mut nested = 0
        for row in data.rows {
          match row.values[i] {
            Missing => missing += 1
            DictionaryZero =>
              raise Unsupported(
                "unresolved relational dictionary index zero cannot be profiled",
              )
            Relation(rows) => {
              present += 1
              nested += rows.length()
            }
            _ => raise Invalid("relational profile type mismatch")
          }
        }
        RelationalProfile(missing, present, nested)
      }
      Nominal(labels) => {
        let counts : Map[String, Int32] = Map([])
        let mut missing = 0
        for row in data.rows {
          match row.values[i] {
            Missing => missing += 1
            Label(s) => counts[s] = counts.get(s).unwrap_or(0) + 1
            _ => raise Invalid("nominal profile type mismatch")
          }
        }
        NominalProfile(
          missing,
          labels.map(fn(label) {
            { label, count: counts.get(label).unwrap_or(0), }
          }),
        )
      }
      Text => {
        let mut missing = 0
        let mut present = 0
        let mut longest = 0
        for row in data.rows {
          match row.values[i] {
            Missing => missing += 1
            DictionaryZero =>
              raise Unsupported(
                "unresolved string dictionary index zero cannot be profiled",
              )
            Label(s) => {
              present += 1
              if s.length() > longest {
                longest = s.length()
              }
            }
            _ => raise Invalid("text profile type mismatch")
          }
        }
        TextProfile(missing, present, longest)
      }
    }
    columns.push(summary)
  }
  { rows: data.rows.length(), columns, }
}

///|
pub extend NumericSummary with Eq::{equal, not_equal}

///|
pub extend CategoryCount with Eq::{equal, not_equal}

///|
pub extend ColumnSummary with Eq::{equal, not_equal}

///|
pub extend Profile with Eq::{equal, not_equal}

///|
pub extend NumericSummary with @debug.Debug::{to_repr}

///|
pub extend CategoryCount with @debug.Debug::{to_repr}

///|
pub extend ColumnSummary with @debug.Debug::{to_repr}

///|
pub extend Profile with @debug.Debug::{to_repr}
