# Read digits with a small network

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
