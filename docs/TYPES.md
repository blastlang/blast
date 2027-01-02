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
print(firstOr([], 3))
```

All three calls print `3`. The annotation on `ids` tells `copy` which list to return. The input to `map` gives `word` its type and the result annotation checks the lengths. In the last call the fallback supplies the element type of `[]`.

### Use a later argument

An empty collection can wait for another argument to supply its type. A table can learn its key and value types from separate arguments.

```blast
func valueFor<T, K: Key>(table: T[by K], key: K, fallback: T): T
  return table.get(key) ?? fallback
end

print(valueFor([], "day", 1))
print(valueFor(table: [], fallback: "night", key: 0))
```

The first call prints `1` and uses an `int[by text]`. The second prints `night` and uses a `text[by int]`. The arguments still run once in the order written. All occurrences of a type parameter must agree.

The same rule covers [short enum cases](SYNTAX.md#short-case-names) and lists made entirely of empty collections, short cases or `nil`. It works with [generic methods and constructors](../tests/compiler/generics.blast). A call with [two empty lists](../tests/ui/inference/late-ambiguous.blast) still needs a type from somewhere. An annotation or explicit type argument can supply it.

An [alias](SYNTAX.md#type-aliases) and its target denote the same type. Two declarations with the same fields in separate modules have distinct types. Supplying type arguments specializes the original declaration. It never converts a value. See the [cross-module checks](../tests/check-workspace.sh).

### Infer a block input

Write the block before or after the value it operates on. The compiler can infer a parameter from the value and a result from the block body.

```blast
func transform<T, U>(convert: (T) => U, value: T): U
  return convert(value)
end

print(transform({ |n| n + 3 }, 5))
print(transform(value: "boat", convert: { |word| word.length }))
```

These print `8` and `4`. A block captures the values available where you wrote it, even when a later argument changes a binding. If two blocks [depend on one another](../tests/ui/inference/block-cycle.blast) and neither has a known input, annotate one parameter. For example, `{ |n: int| n + 3 }` fixes both input and result.

### Local records

In `const item = {price: 3, name: "tea"}`, Blast infers `{name: text, price: int}`. Reordering the fields preserves the type. Changing the type of a field gives a [different type](../tests/ui/records/infer-shape.blast). You can use [these records](SYNTAX.md#records-and-methods) in collections, generic calls, branches and parallel tasks.

A named record stays distinct. Given a type `Product`, write `const item: Product = {price: 3, name: "tea"}` at construction time. Assigning an already inferred record to a [named binding](../tests/ui/records/infer-concrete.blast) fails.

An empty record or a bare [`nil` field](../tests/ui/records/infer-nil.blast) needs more information. Give the record a type or bind the field first, as in `const sale: int? = nil` followed by `const item = {sale}`.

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

## Check an optional field

A check on an immutable record applies to the [same field on the same binding](../tests/compiler/field-presence.blast). After an early return, the remaining code can use each checked field directly.

```blast
type Product
  name: text?
  units: int?
end

func label(row: Product): text
  if row.name.nil? || row.units.nil?
    return "missing"
  end

  return `${row.name}: ${row.units + 1}`
end

print(label(Product(name: "tea", units: 0)))
print(label(Product(name: nil, units: 0)))
```

This prints `tea: 1` and `missing`. A check on `order.item.units` leaves [a sibling field](../tests/ui/presence/field-sibling.blast) and [a different record](../tests/ui/presence/field-other-binding.blast) unchanged. A conditional binding such as `if const units = row.units` also proves that `row.units` is present inside that branch.

Use `const saved = row.units` or `if const units = row.units` for a [mutable record](../tests/ui/presence/field-edited.blast), a [call result](../tests/ui/presence/field-call.blast) or a [list lookup](../tests/ui/presence/field-dynamic.blast). Either form reads the value once.

### Check a whole path

A [successful read through `?.`](../tests/compiler/chain-presence.blast) tells you which records were present along the way.

```blast
type Product
  units: int?
end

type Order
  item: Product?
end

func quantity(order: Order?): int
  if order?.item?.units.nil?
    return -1
  end

  return order.item.units + 1
end

print(quantity(Order(item: Product(units: 0))))
print(quantity(Order(item: nil)))
print(quantity(nil))
```

The results are `1`, `-1` and `-1`. Either a missing order, a missing item or a missing quantity takes the early return. On the remaining path, all three are present. If [either of two fields](../tests/ui/presence/chain-either.blast) can satisfy the guard, only their shared parents are guaranteed. Comparing an optional quantity with [`!== 0`](../tests/ui/presence/chain-comparison.blast) also admits `nil`.

## Changing optionals

A closure created inside a successful guard captures the checked value. Zero, empty text and `false` are present values.

```blast
let count: int? = nil

count ??= 2

const snapshot = { || count + 1 }

count += 5

print(count)
print(snapshot())
```

This prints `7` and `3`. A concrete assignment or default establishes presence. A [new assignment](../tests/ui/presence/fill-write.blast) can change it. When a [mutable argument](../tests/ui/presence/fill-mut-call.blast) allows a function to replace the optional, check the value again after the call.

In a condition with [several bindings](../tests/compiler/guards.blast), later sources can use earlier checks. In `if const saved = label, cents = clear(mut label)`, the bound `saved` keeps its value. The call can [replace the original label](../tests/ui/guards/chain-write.blast). If the condition fails, either [binding could have missed](../tests/ui/guards/chain-miss.blast).

A loop may repeat after [an earlier write](../tests/ui/presence/fill-loop-back.blast), and an error handler may see a [partly completed update](../tests/ui/presence/fill-recover.blast). Check the current value inside those blocks. The [working examples](../tests/compiler/narrow.blast) include a loop that tests presence on every entry and a table that stays present while its entries change.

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
