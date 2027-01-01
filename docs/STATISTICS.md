# Statistics and calibration

Use `std:statistics` for the arithmetic mean, [quantiles](#query-a-sample), sample standard deviation and an ordinary least-squares line with an intercept. Inputs are finite binary64 values. The `f` suffix makes a literal a `float`.

```blast
import "std:statistics" { Observation, fitLine, mean, sampleDeviation }

const values = [9f, 11f, 13f, 15f]
const points = values.map { |y, index| Observation(x: float(index), y) }
const fit = fitLine(points)

print(mean(values))
print(sampleDeviation(values))
print(fit.predict(4f))
printJSON(fit)
```

The mean is 12. The line has intercept 9 and slope 2, so the prediction is 17. Use `predict` for new inputs. It centers the calculation to preserve precision for values near the original data.

The separate [two-point example](../examples/fit.blast) shows the underlying arithmetic and returns an optional model without uncertainty estimates. Use `fitLine` for calibration with repeated observations.

## Query a sample

Use `median` or `quantile` to answer one question. Use `distribution` to sort a snapshot once for repeated queries. Editing the original list leaves the snapshot unchanged.

```blast
import "std:statistics" { distribution, median, quantile }

const waits = [18f, 3f, 4f, 7f, 7f]
const high = quantile(waits, p: 0.875f)
const sample = distribution(waits)

print(median(waits))
printJSON({high, count: sample.count(), onTime: sample.cdf(7f)})
```

This prints `7` and `{"high":12.5,"count":5,"onTime":0.8}`. The empirical cumulative distribution `cdf(x)` counts every observation at or below `x`, including ties, then divides by the sample size.

For `n` observations, `quantile(p)` uses the zero-based rank `p * (n - 1)` in ascending order. A fractional rank interpolates linearly between its two neighbors. In the example rank 3.5 lies halfway between 7 and 18. The median uses `p: 0.5f`. The endpoints `0f` and `1f` select the minimum and maximum. An empty sample or a probability outside the closed interval throws.

Single queries scan ordered samples directly. Unordered samples use a [partition of a working copy](../library/statistics.blast) with a limit on the number of elements visited before switching to a full sort. A saved `Distribution` answers a quantile in constant time and uses binary search for a cumulative frequency. See the [measurement inputs and results](PERFORMANCE.md#sample-quantiles).

## Average interleaved measurements

For alternating sensor readings, `stridedMean([1f, 10f, 3f, 20f], start: 1, count: 2, stride: 2)` averages the second sensor's values, 10 and 20. It visits the original list directly. The start is zero-based. Count and stride must be positive, and every selected index must be in bounds. Use [tensor reductions](TENSORS.md#reduce-along-an-axis) to get every column average at once.

## Read measurements

Run the [calibration example](../examples/calibration.blast) with a whitespace-separated file. Each row contains an input followed by its measured response. The reader streams the text and stores the observations for several passes.

```sh
work="$(mktemp -d)"
printf '%s\n' '0 8' '1 7' '2 11' '3 11' '4 16' > "$work/points"
./blast examples/calibration.blast "$work/points"
```

This gives a slope of 2, an intercept near 6.6 and a residual sum of squares near 9.2. The [implementation](../library/statistics.blast) shifts and scales the coordinates, compensates sums for rounding and computes residuals directly.

| Field | Meaning |
|---|---|
| `count` | Number of observation pairs |
| `intercept`, `slope` | Fitted response at zero and change in response per unit of input |
| `slopeError`, `interceptError` | Classical standard errors of the coefficient estimates |
| `squaredError` | Sum of squared residuals |
| `residualDeviation` | Square root of the residual sum of squares divided by `count - 2` |
| `rSquared` | Fraction of response variation explained, or `nil` for a constant response |

A mean needs one value, sample deviation needs two and a fit with standard errors needs three pairs and at least two distinct input values. Invalid samples throw. For the usual standard-error interpretation, check the linear model, independence and equal error variance. The fit cannot establish these assumptions. Measurement uncertainty in the predictor, serial correlation and weights need separate treatment.

Floating-point rounding still matters. Adjacent measurements must be distinct after conversion to `float`. Extremely small products can round to zero and an intermediate outside the finite range can raise `BLAST_OVERFLOW`. Choose sensible units and compare with independent values at a tolerance appropriate to the problem.

## Verify results

```sh
/bin/sh tests/check-statistics.sh
./blast tests/oracles/statistics.blast
```

The [reference program](../tests/oracles/statistics.blast) uses 30,000 consecutive predictors starting at one trillion. It adds residuals of 1, −2 and 1 in each triplet. The residuals sum to zero, as do their products with the predictor. Each triplet contributes 6 to the squared error, so the expected total is 60,000. The program checks all seven statistics against the closed-form solution and checks a prediction near the data.

For measured data, save [NIST's Norris calibration dataset](https://www.itl.nist.gov/div898/strd/lls/data/LINKS/DATA/Norris.dat) locally and pass its path to `/bin/sh tests/check-statistics.sh /path/to/Norris.dat`. The reference program reads the 36 original rows in response-first order. It compares seven results to the published estimates and rejects a relative error above `1e-11` in any field. Both the direct native build and the portable C build run the comparison. The normal test suite stays offline.
