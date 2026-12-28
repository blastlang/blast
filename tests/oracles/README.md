# Independent expectations

## Lap scores

[The lap checks](../check-laps.sh) place [the scoring module](../../examples/scoring.blast) beside [laps.blast](laps.blast) in a temporary directory. The candidate adds a penalty. The checker reduces the remaining time separately for every cone count. The optional full pass checks 3,600,000,000 integer input pairs.

## Rounding

`rounding.txt` contains 7,020 expected output lines for `tests/compiler/rounding.blast`. They were generated outside Blast with Python's `decimal.Decimal`, using a 128-digit context. Rounding to 0, 1, 2 and 18 places uses `ROUND_HALF_EVEN`, `ROUND_HALF_UP`, `ROUND_DOWN`, `ROUND_FLOOR` and `ROUND_CEILING` in that order. Values have no exponent, insignificant trailing fractional zeros, or signed zero.

For each denominator in `[2, -2, 3, -4, 8, -10, 16, -31, 100, -157]`, the numerator runs from −17 through 17. The final twenty cases divide −999999999999999999 by 9223372036854775807. This is the same ratio as the two decimal arguments in the last call.

The native suite compares every byte with the checked-in answers. Review any changes to this fixture independently of the code under test.
