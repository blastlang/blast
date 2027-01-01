# Tensors and neural networks

A `Tensor<T>` holds a shape and a flat list of values. The last axis changes fastest. Coordinates start at zero. A scalar has shape `[]` and one value. Every axis of a larger tensor has positive length.

## Apply a bias across a batch

Use `+`, `-` and `*` for elementwise arithmetic. A scalar applies to every element. For two tensors, align the axes from the right. Each pair of dimensions must agree or include a one. A missing axis acts like a one.

```blast
import "std:tensor" { tensor }

const scores = tensor([2, 3], [1f, 2f, 3f, -1f, -2f, -3f])
const bias = tensor([3], [1f, 3f, 5f])
const scaled = (scores + bias) * 0.5f

printJSON(scaled.values())
printJSON((4f - scaled).values())
```

This prints `[1,2.5,4,0,0.5,1]` and `[3,1.5,0,4,3.5,3]`. Both results have shape `[2,3]`. The same three bias values serve both rows.

Both operands need the same numeric element type. Write `2f` to scale a `Tensor<float>` by two. Use `matmul` to multiply matrices.

When dimensions come from a file, call `add(left, right, maxElements: limit)`, `subtract` or `multiply` to cap the number of output elements. A column of 1,000 elements plus a row of 1,000 produces a million elements. Blast checks the output size before doing arithmetic. It never builds expanded copies of the inputs.

A `let` binding accepts `+=`, `-=` and `*=`. A successful operation can change the shape. If an element overflows, the destination keeps its previous value. See the [checked examples](../tests/compiler/tensor-arithmetic.blast).

## Reduce along an axis

Use `axis: 0` for the first axis. A negative axis counts from the end. The default, `-1`, visits each row of a matrix. Keep the reduced axis at length one to [broadcast](#apply-a-bias-across-a-batch) the result back over the input.

```blast
import "std:tensor" { argmax, mean, sum, tensor }

const readings = tensor([2, 3], [1f, 2f, 3f, 9f, 5f, 7f])
const averages = mean(readings, keepAxis: true)
const centered = readings - averages

printJSON(sum(readings, axis: 0).values())
printJSON(averages.shape())
printJSON(centered.values())
printJSON(argmax(readings).values())
```

The column totals are `[10,7,10]`. Each row has its own average, so the averages have shape `[2,1]`. Subtracting them gives `[-1,0,1,2,-2,0]`. The largest reading occurs at position two in the first row and zero in the second, giving `[2,0]`.

| Operation | Slice result |
|---|---|
| `sum` | Addition in index order for `int`, `BigInt`, `decimal` or `float` |
| `mean` | Scaled and compensated [floating-point average](STATISTICS.md) |
| `minimum`, `maximum` | Smallest or largest ordered value |
| `argmin`, `argmax` | Zero-based position of the first minimum or maximum in the slice |
| `readings.reduce(1) { \|a, b\| a - b }` | Start with the first value, then subtract each remaining value in order |

All return a tensor. Reducing a vector gives a scalar unless you set `keepAxis: true`. A scalar has no axis to reduce. Invalid axes throw before any callback runs. A slice with just one element needs no callback. See the [checked examples](../tests/compiler/tensor-reductions.blast).

## Multiply vectors and matrices

```blast
import "std:tensor" { dot, matmul, tensor }

const points = tensor([2, 3], [1, 2, 3, 4, 5, 6])
const weights = tensor([3, 2], [1, 2, 3, 4, 5, 6])
const scores = matmul(points, weights, maxElements: 4)

printJSON(scores.shape())
printJSON(scores.values())
printJSON(points.transpose().values())
print(dot([1.5, 2.0], [0.5, 0.25]))
```

The shape is `[2,2]`. The first row of the result is `[22,28]` and the second is `[49,64]`. Transposing `points` gives `[1,4,2,5,3,6]` in storage order. The dot product is `1.25`.

Use `dot` for two lists of equal length and `matmul` for tensors. The two inputs use the same [number type](SYNTAX.md#generic-arithmetic). Products accumulate in index order. Integer overflow, decimal errors and nonfinite float results stop the calculation. An empty dot product such as `dot<int>([], [])` returns zero.

For exact products that may exceed the signed 64-bit range, start with [large integers](../library/README.md#large-integers). The element type stays the same from the inputs through the final sum.

```blast
import "std:bigint" { bigInt }
import "std:tensor" { dot }

const counts = [bigInt(9223372036854775807), bigInt(2)]

print(dot(counts, counts))
```

This prints `85070591730234615847396907784232501253`. Allow space for the digits of each result when planning memory. A limit on the number of elements only controls the shape.

| Left shape | Right shape | Result |
|---|---|---|
| `[k]` | `[k]` | Scalar `[]` |
| `[m, k]` | `[k]` | Vector `[m]` |
| `[k]` | `[k, n]` | Vector `[n]` |
| `[m, k]` | `[k, n]` | Matrix `[m, n]` |
| `[batch, m, k]` | `[k, n]` | Batch `[batch, m, n]` |

For more axes, line up the leading dimensions from the right. Corresponding dimensions must match or one must be `1`. Missing axes act like `1`. For example, `[2, 1, 1, 2]` times `[1, 3, 2, 1]` produces `[2, 3, 1, 1]`. The same input can serve many output matrices without making a copy for each one.

Pass `maxElements` to reject an oversized result before multiplication. It counts output elements. The [network budget](#choose-a-budget) below counts bytes.

Run `./blast bench matrices` to compare [five matrix workloads](PERFORMANCE.md#matrix-products) with the same number of outputs.

`values()` and `shape()` give snapshots. `reshape(shape)` preserves storage order. `transpose()` swaps the last two axes of each matrix and leaves a vector or scalar alone. `points.map { |value| float(value) }` converts the elements and keeps the shape. These operations also work with [nonnumeric values](../tests/compiler/tensor.blast).

## Solve equations and fit data

Use `solve(a, b)` for a square system of equations with one unique solution. With extra observations, `leastSquares(a, b)` chooses coefficients that minimize the sum of squared residuals.

```blast
import "std:linalg" { leastSquares }
import "std:math" { round }
import "std:tensor" { tensor }

const design = tensor([4, 2], [1f, -2f, 1f, -1f, 1f, 1f, 1f, 2f])
const readings = tensor([4], [-2f, -1f, 5f, 10f])
const fit = leastSquares(design, readings)

printJSON(fit.values().map { |value| int(round(value)) })
```

The result is `[3,3]` after rounding. Each row starts with a one for the intercept. The second column holds the input coordinate. The fitted line is `3 + 3x`.

Both inputs are `Tensor<float>` values. A matrix with `m` rows and `n` columns requires `m >= n`. A target vector with shape `[m]` gives a result of shape `[n]`. Pass a matrix of shape `[m, p]` to fit `p` outputs together and get `[n, p]`. The [alignment example](../examples/alignment.blast) calibrates both screen coordinates from the same five points.

If only the targets change, save `const plan = qr(design)` and reuse `plan.solve(readings)`. Each call uses one temporary column of length `m` plus the result. A plan stores the reflectors and the triangular factor together. Calling `plan.q()` builds the thin `[m, n]` orthogonal factor. Calling `plan.r()` restores the upper triangular `[n, n]` factor in the input units. Column `j` of `matmul(plan.q(), plan.r())` approximates column `plan.pivots()[j]` of the input. The answer from `solve` always follows the original column order.

Blast scales each column by a power of two before [QR with column pivoting](https://netlib.org/lapack/lug/node42.html). The largest absolute entry of each nonzero column lands in `[1, 2)`. The first remaining column norm at or below `tolerance` times the first pivot norm ends the count in `plan.rank()`. The default tolerance is `m` times the spacing between `1f` and the next larger float. Use `qr(design, tolerance: 1e-8f)` to treat nearly dependent columns more conservatively. A full numerical rank alone gives no bound on the accuracy of the solution.

| Error | Cause |
|---|---|
| `linalg.shape` | Incompatible dimensions, a wide matrix, or a nonsquare input to `solve` |
| `linalg.rank` | The columns fail the rank test. Inspect `plan.rank()` and `plan.fullRank?` before solving. |
| `linalg.tolerance` | The tolerance falls outside the open interval `(0, 1)`. |
| `linalg.scale` | Rescaling a column or target would turn a nonzero input into zero. |
| `BLAST_OVERFLOW` | A floating-point operation exceeds the finite range. This can happen when materializing `r()` even if the scaled solve succeeds. |

See the [checked examples](../tests/compiler/linalg.blast) for rank, scaling, and concurrent solves.

## Turn scores into probabilities

Give each item a score for every class. Put the classes on the last axis or choose another with `axis`. For an item with scores `[1000, -1000]`, the model confidently picks class zero. The true class in this example is one.

```blast
import "std:tensor" { argmax, crossEntropy, crossEntropyGradient, softmax, tensor }

const scores = tensor([2, 2], [1000f, -1000f, 3f, 3f])
const labels = tensor([2], [1, 0])
const losses = crossEntropy(scores, labels)

printJSON(argmax(scores).values())
printJSON(softmax(scores).values())
print(losses.at([0]))
printJSON(crossEntropyGradient(scores, labels).values())
```

The predictions are `[0,0]`. The probabilities are `[1,0,0.5,0.5]` in row order. The first loss is 2,000. Taking the logarithm after rounding that probability to zero would lose this information.

- `softmax` and `logSoftmax` normalize the raw scores independently along the class axis and keep the input shape. For just the winning positions, use `argmax` directly.
- `crossEntropy` accepts raw scores and a tensor of zero-based integer labels. Remove the class axis to get the required label shape and the shape of the returned losses. A vector of scores takes one scalar label such as `tensor([], [1])`. Blast checks every label before calculating a loss.
- `crossEntropyGradient` gives the derivative of the **sum** of the losses with respect to the scores. It returns `[1,-1,-0.5,0.5]` in this example. For a mean loss, scale by `1f / float(labels.size())`. The operation uses the integer labels directly, so you can skip constructing a separate matrix of target probabilities.

Equal scores split probability evenly. A very small probability can round to zero while its log remains finite. A requested logarithm or loss outside the finite float range raises `BLAST_OVERFLOW`. The [tests](../tests/compiler/tensor-probabilities.blast) compare derivatives against changes in the total loss.

## Train a classifier from a file

Use the [classifier](../examples/classifier.blast) to learn a name for a color from three channel intensities. The [command](../examples/classify.blast) trains a model, writes the learned parameters to a new JSON file and loads it in a separate process for prediction.

```sh
work="$(mktemp -d)"
cat > "$work/colors.jsonl" <<'DATA'
{"features":[1,0,0],"label":"red"}
{"features":[0,1,0],"label":"green"}
{"features":[0,0,1],"label":"blue"}
{"features":[0.5,0,0],"label":"red"}
{"features":[0,0.5,0],"label":"green"}
{"features":[0,0,0.5],"label":"blue"}
DATA
cat > "$work/queries.jsonl" <<'DATA'
{"features":[0.7,0.15,0.1]}
{"features":[0.1,0.1,0.5]}
{"features":[0.15,0.65,0.1]}
DATA
./blast examples/classify.blast train "$work/colors.jsonl" "$work/model.json"
./blast examples/classify.blast predict "$work/model.json" "$work/queries.jsonl"
```

Training starts with equal probabilities for all three labels. The average loss on the six rows falls from about 1.099 to 0.272 in 80 updates. For the three new colors, the model predicts red, blue and green with probabilities near 0.702, 0.596 and 0.673. These samples demonstrate the calculation. Use a separate representative dataset to evaluate a real application.

Each training row has a nonempty text label and a list of 1 to 128 features between −1 and 1. All rows need the same feature count. Training accepts up to 4,096 rows and 2 to 64 distinct labels. It reads one extra row to detect overflow and keeps the training set in memory. Training and prediction both [limit each input line](FILES.md#read-a-stream) to 8,192 bytes. Prediction reads groups of 64 and prints one JSON record per input, so earlier batches can already be on stdout if a later one fails.

The model is a linear classifier. Each step multiplies the transposed inputs by the score gradients for the weights and sums the gradients across rows for the biases. The model saves the weights in the order expected by [a dense layer](#make-a-prediction). A version number, the feature count and the labels in first-seen order travel with the parameters. Existing files stay untouched.

The [independent check](../tests/oracles/classifier.blast) uses the symmetry of this dataset to compute the expected weights from a single difference. The [test script](../tests/check-tensor.sh) exchanges saved models between native and portable builds and checks 195 predictions, including a partial batch.

## Read digits with a small network

Run the [seven-bar display reader](../examples/digits.blast).

```sh
./blast examples/digits.blast 1111111 0000001
```

Each argument describes seven bars. Begin at the top, move clockwise around the outside and finish with the middle bar. A lit bar is 1. The first input matches 8 on all seven bars. The second is ambiguous, so the program reports both candidates.

```json
{"pattern":"1111111","candidates":[8],"score":7}
{"pattern":"0000001","candidates":[1,4],"score":4}
```

The [model](../examples/display.blast) has two fully connected layers. Fourteen rectified channels measure evidence for a bright or dark bar. Ten linear outputs add the evidence for each digit. The weights come from the bar patterns. This example performs CPU inference with fixed weights. The scores count matches on binary inputs.

## Make a prediction

```blast
import "std:tensor" { Activation, dense, network, tensor }

const weights = tensor([2, 2], [2f, -1f, 1f, 3f])
const bias = tensor([2], [1f, -2f])
const model = network([dense(weights, bias, Activation.linear)])
const input = tensor([2, 2], [1f, 2f, -3f, 4f])
const plan = model.plan(2)

if plan.fits?(112)
  const scores = model.predict(input, limit: 112)

  printJSON(scores.values())
  print(scores.at([1, 0]))
end
```

This prints `[1,5,-9,7]` and `-9`. The first row of weights gives the first output. For the second input, that output is `2 × -3 - 4 + 1`. Set the activation to `Activation.relu` to replace negative outputs with zero.

- A `Tensor<T>` stores elements in row-major order. `shape()` returns the dimensions, `rank()` counts axes and `size()` counts elements. Each dimension must be positive. Use `tensor([], [42])` for a scalar.
- `at` checks each zero-based coordinate. `reshape` keeps the element order and requires the same element count. Both shape and data have value semantics. Editing a returned list leaves the tensor unchanged.
- `dense` requires `Tensor<float>` weights shaped `[outputs, inputs]` and bias shaped `[outputs]`. The compiler [rejects an integer tensor](../tests/ui/tensor/require-float.blast). The [library](../library/tensor.blast) checks dimensions when it receives the values. Each layer must accept the preceding layer's output width.
- `predict` takes a matrix shaped `[batch, inputs]` and a byte limit. It returns a matrix shaped `[batch, outputs]`. It rejects an insufficient budget before evaluating any layer. Invalid shapes, dimension overflow and nonfinite arithmetic throw errors.

## Choose a budget

`plan(batch)` counts eight bytes per floating-point value. It includes every layer's weights and biases, the caller's input, and the largest simultaneous pair of intermediate and next outputs. The first layer needs only its output in addition to the input. Reusing weights in multiple layers counts them each time. The one-layer example uses 48 bytes for parameters, 32 for input and 32 for output. A limit of 111 fails.

The limit covers logical tensor data for one call. It excludes other calls, retained results, shape metadata, allocator overhead and any spare capacity in the supplied lists. Use [managed byte counters](PERFORMANCE.md#managed-storage) and process measurements to check the entire application.

| Rows in the display reader | Parameter bytes | Input bytes | Output bytes | Peak tensor bytes |
|---:|---:|---:|---:|---:|
| 128 | 2,096 | 7,168 | 10,240 | 33,840 |
| 8,192 | 2,096 | 458,752 | 655,360 | 2,033,712 |

## Verify every score

```sh
/bin/sh tests/check-tensor.sh
work="$(mktemp -d)"
cp tests/oracles/tensor.blast examples/display.blast "$work/"
./blast build "$work/tensor.blast" -o "$work/reader"
"$work/reader" 128
"$work/reader" 8192
```

The [checker](../tests/oracles/tensor.blast) compares the scores with direct bar counts for every possible binary input. It also measures the managed peak through prediction, tests a budget one byte too small and checks that the intermediate output was released. The [suite](../tests/check-tensor.sh) runs the native and portable builds, then changes one bar in the model to make sure the checker catches the wrong answer.
