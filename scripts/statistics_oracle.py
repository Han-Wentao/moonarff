#!/usr/bin/env python3
"""Exact-rational public-profile regression (standard library only).

The oracle evaluates sum(x)/n and sum((x-mean)**2)/(n-1) with Fraction
on the binary64 inputs, not rounded online means or this library's code.
Python statistics.variance independently checks the exact variance formula.
Generated assertions run in a temporary checkout; ORACLE_TARGET selects the
backend. All fixtures are synthetic and deterministic.
"""
from fractions import Fraction
import math
import os
from pathlib import Path
import random
import shutil
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def number(x):
    return format(float(x), '.17e')


def literal(x):
    return 'None' if x is None else 'Some(%s)' % number(x)


def ulp(x):
    x = abs(float(x))
    if x == 0:
        return 5e-324
    _, exponent = math.frexp(x)
    return max(5e-324, math.ldexp(1.0, exponent - 53))


def fixtures():
    cases = [[], [None], [None, None], [7.0], [None, -7.0],
             [0.0, 2.0], [1., 2., 3., None], [2., 4., 4., 4., 5., 5., 7., 9.],
             [1e16, 1e16 + 2], [-1e16, -1e16 - 2],
             [1e12, 1e12 + .125, 1e12 + .25, None],
             [-1e154, 0., 1e154], [-1e154] * 6 + [1e154] * 6,
             [1e308, 1e308], [-1e308, -1e308], [1e308, -1e308],
             [1e200, 1e200 + 1e185], [1e-160, 2e-160, 3e-160],
             [5e-324, 1e-323], [-5e-324, 5e-324],
             [0.1] * 1000, [1e308] * 100, [5e-324] * 100,
             [0.] * 100 + [1.], [1.] * 100 + [0.],
             [1e150, 1., -1e150], [1e150, -1e150, 1.]]
    # With one nonzero observation x, sample variance = x^2/n. Straddle
    # the rounding boundary between zero and the smallest positive Double.
    for n in (5, 6, 7, 12, 14, 20, 51, 100):
        x = math.ldexp(math.sqrt(n * .5), -537)
        for delta in (-1, 0, 1):
            cases.append([0.] * (n - 1) + [x + delta * ulp(x)])
    # Perturb both sides of the overflow boundary in representable steps.
    # Fraction, not the algorithm under test, determines which ones round up.
    a = 1.1611502276392735e154
    for triple in ([-a, -a, a], [-1.1726995550334708e154,
                   -1.125791572832132e154, 1.172699555033471e154]):
        for delta in range(-8, 9):
            v = triple[:2] + [triple[2] + delta * ulp(triple[2])]
            cases.extend([v, [None] + list(reversed(v))])
    rng = random.Random(20261205)
    # Dyadic offsets and integer-ULP perturbations preserve small spreads.
    for exponent in [-520, -300, -50, 0, 30, 50, 52, 100, 300, 500]:
        base = math.ldexp(1., exponent)
        step = ulp(base)
        for _ in range(8):
            values = [base + rng.randint(-16, 16) * step
                      for _ in range(rng.randint(2, 40))]
            cases.extend([values, list(reversed(values)),
                          [-x for x in values], values + [None, None]])
    for _ in range(100):
        values = [rng.randint(-1000000, 1000000) / 128.
                  for _ in range(rng.randint(2, 100))]
        cases.extend([values, list(reversed(values))])
    # Exact zero, opposite signs and residuals far below one input ULP.
    for terms in ([45e15, -14e15, -31e15], [3e20, -2e20, -1e20],
                  [1e150, -1e150], [2e16, -1e16, -1e16]):
        for extra in ([], [1.], [-1.], [5e-324, None], [1e-150, -1., 1.]):
            values = terms + extra
            cases.extend([values, list(reversed(values)), values[1:] + values[:1]])
    # Exercise every 32-bit accumulation boundary and the subnormal range.
    for exponent in range(-1074, 504, 16):
        x = math.ldexp(1.9999999999999998, exponent)
        cases.extend([[x, -x, x / 2., None], [x, 5e-324, -x, 1e-323]])
    for values in cases:
        yield values, False
    for values in [[0., 1., None], [1700000000000., 1700000000001., 1700000000002.],
                   [45e14, -14e14, -31e14, 1., None],
                   [9007199254740989., 9007199254740990., 9007199254740991.]]:
        yield values, True


def exact(values):
    present = [Fraction.from_float(float(x)) for x in values if x is not None]
    if not present:
        return None, None
    mean = sum(present, Fraction()) / len(present)
    if len(present) == 1:
        return float(mean), None
    variance = sum(((x - mean) ** 2 for x in present), Fraction()) / (len(present) - 1)
    assert statistics.variance(present) == variance
    try:
        return float(mean), float(variance)
    except OverflowError:
        return float(mean), math.inf


def case_source(index, values, date):
    mean, variance = exact(values)
    present = [float(x) for x in values if x is not None]
    inputs = ','.join(literal(x) for x in values)
    kind = 'Date("yyyy-MM-dd G HH:mm:ss.SSS")' if date else 'Numeric'
    cell = 'DateValue(x)' if date else 'Number(x)'
    # Alternate non-unit weights: profile is intentionally unweighted.
    setup = '''  let values : Array[Double?] = [%s]
  let rows = values.mapi(fn(i, value) {
    { values: [match value { Some(x) => %s; None => Missing }],
      weight: if i %% 2 == 0 { 0.0 } else { -2.5 }, }
  })
  let data : Dataset = { schema: { relation: "oracle", attributes: [{ name: "x", kind: %s }] }, rows }
''' % (inputs, cell, kind)
    if variance is not None and math.isinf(variance):
        body = '''  let rejected = try { ignore(profile(data)); false } catch {
    Invalid(_) => true
    _ => false
  }
  assert_true(rejected)
'''
    else:
        def check(field, expected, tolerance=None):
            if expected is None:
                return '      assert_eq(s.%s, None)\n' % field
            if tolerance is None:
                return '      assert_eq(s.%s, Some(%s))\n' % (field, number(expected))
            return ('      assert_true((s.%s.unwrap() - %s).abs() <= %s)\n'
                    % (field, number(expected), number(tolerance)))
        # Compare to the correctly rounded Fraction, not an input-scale
        # tolerance that can miss sign reversals during cancellation.
        var_tol = None
        if variance is not None and 2.2250738585072014e-308 < variance <= 1.79769e308:
            var_tol = abs(variance) * 2e-13
        body = '''  match profile(data).columns[0] {
    NumericProfile(s) | DateProfile(s) => {
      assert_eq(s.count, %d)
      assert_eq(s.missing, %d)
%s%s%s%s    }
    _ => fail("profile kind")
  }
''' % (len(present), len(values) - len(present),
       check('minimum', min(present) if present else None),
       check('maximum', max(present) if present else None),
       check('mean', mean), check('sample_variance', variance, var_tol))
    return '///|\ntest "exact rational profile %d" {\n%s%s}\n' % (index, setup, body)


def main():
    cases = list(fixtures())
    target = os.environ.get('ORACLE_TARGET', 'js')
    with tempfile.TemporaryDirectory(prefix='moonarff-statistics-') as temp:
        checkout = Path(temp)
        for item in ROOT.iterdir():
            if item.name.startswith('.') or item.name in ('_build', 'target', 'scripts'):
                continue
            if item.is_dir():
                shutil.copytree(item, checkout / item.name)
            else:
                shutil.copy2(item, checkout / item.name)
        name = 'statistics_oracle_wbtest.mbt'
        (checkout / name).write_text('\n'.join(case_source(i, v, d)
            for i, (v, d) in enumerate(cases)), encoding='utf-8')
        subprocess.run([os.environ.get('MOON', 'moon'), 'test', name, '--target',
                        target, '--deny-warn'], cwd=checkout, check=True)
    print('PASS: %d exact-rational profile cases on %s; mean, sample variance, '
          'counts, missing, extrema, dates and unweighted semantics' % (len(cases), target))


if __name__ == '__main__':
    main()
