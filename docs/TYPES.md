# Type inference and narrowing

A binding keeps its declared type, or the type inferred from its initializer. A later assignment must fit that type. A branch can establish a stronger fact for its duration. Only facts shared by every path that reaches the next statement survive there.

## Infer one type at a time

```blast
func copy<T>(values: T[]): T[]
  return values
end

func firstOr<T>(values: T[], fallback: T): T
  return values.first ?? fallback
end

const ids: int[] = copy([])
const lengths: int[] = ["owl", "be"].map { |word| word.length }

print(firstOr(ids, 3))
print(firstOr(lengths, 0))
```

Both calls print `3`. An argument can establish a type parameter. An expected result can also supply missing information. Every occurrence of the parameter must agree. The result type of `map` constrains the values produced by the block. Its input still determines the type of `word`.

A declaration and its aliases denote the same record. Two declarations with the same fields in separate modules have distinct types. Supplying type arguments specializes the original declaration. It never converts a value. See the [cross-module checks](../tests/check-workspace.sh).

## Check a value once

```blast
func usable?(quantity: int?, enabled: bool?)
  if quantity.nil? || enabled.nil?
    return false
  end

  return enabled && quantity >= 0
end

print(usable?(0, true))
print(usable?(0, nil))
```

The first call prints `true`. The second prints `false`. Reaching the last line proves both values are present. In `a && b` the right operand can rely on `a` being true. In `a || b` it can rely on `a` being false. An early `return`, `throw` or `continue` removes that path from the following statements. A loop may execute zero times.

A check applies to the particular immutable binding. Use `const saved = row.value` to check a snapshot of a mutable field. A closure created inside a successful guard can capture the checked binding. Repeating the field access can read a different value. Zero, empty text and `false` are present values.

## Change one thing

Run `./blast test --mutate tests/compiler/inference.blast` for the [working programs](../tests/compiler/inference.blast). Each linked program below changes a premise. `/bin/sh tests/check-ui.sh` checks each rejection, including its location, in normal and test builds.

| Accepted | Rejected | Reason |
|---|---|---|
| `firstOr([0], 3)` | [Pass text for the fallback](../tests/ui/inference/conflicting-arguments.blast) | The first argument fixes `T` to `int`. |
| `const ids: int[] = copy([])` | [Remove the annotation](../tests/ui/inference/missing-context.blast) | No element supplies a type. |
| `const labels: int[] = …` | [Request a list of text](../tests/ui/inference/wrong-map-result.blast) | Each length is an integer. |
| `wrap<bool?>(nil)` | [Omit the type](../tests/ui/inference/untyped-nil.blast) | Absence alone gives no payload type. |
| `if saved.present?` | [Capture in the missing branch](../tests/ui/inference/unguarded-capture.blast) | No integer is available there. |
| `if quantity.nil? || enabled.nil?` | [Join the tests with AND](../tests/ui/inference/partial-guard.blast) | Either argument alone could be missing. |

For additional cases see [joins, loops and captures](../tests/compiler/presence.blast) and [generic records and functions](../tests/compiler/generics.blast).
