# Writing Blast

[Run the examples](../README.md#what-works-together) · [Read a file](FILES.md) · [Standard library](../library/README.md) · [Tests](TESTING.md)

A Blast script can start with `print("Hello, World!")`. A newline ends a complete statement. Keep an opening index bracket beside the value it indexes. A list can then start the next line. Close a block with `end`. Use `const` for a binding you keep and `let` for a value you plan to update.

Use `./blast fmt` to format a file or directory. It spaces assignments, arithmetic, arguments and block parameters. For example, `[3,7].each{|n,i|total+=n*i}` becomes `[3, 7].each { |n, i| total += n * i }`. It keeps signs beside negative numbers and type arguments beside the name they specialize.

Consecutive assignments can stay together. A blank line separates them from calls such as `require(...)`. The formatter keeps consecutive single-line `const` declarations together, and likewise for `let`. It leaves space around multiline statements, after a group of `expect` calls and before a final `return`, `throw`, `break` or `continue`. The first and last statements stay next to their block delimiters. See the [formatting examples](../compiler/src/syntax/format_tests.blast).

When the next statement starts with parentheses, put a blank line after a bare name. This keeps `total = previous` visually separate from `(1..3).each { |i| total += i }`. After a named function, an argument list on the very next line can still belong to that call. Keep a projection beside its query, as in `prices.sum(twice)`. Blast treats a function passed to `sum` as a projection even across blank lines. A grouped number in `(copies).times { ... }` starts a new loop.

## Functions and loops

Put imports first, then module constants, types, enums and functions. Write the statements that run the script below them. A local `const` can use the result of a call. A [module constant](#module-constants) needs a constant initializer. Test blocks can also follow the script.

```blast
func lapLabel(driver: text, lap: int): text
  return `${driver} · lap ${lap}`
end

for lap of 1..3
  print(lapLabel("Nova", lap))
end
```

Backticks interpolate expressions. The inclusive range `1..3` visits 1, 2 and 3. The half-open range `0..<3` visits 0, 1 and 2. Ranges with a lower stop than start are empty. Walking a range does not build a list of its numbers.

Use parentheses to group an expression, as in `(unitPrice + tax) * count`. Extra [grouping](../tests/compiler/grouping.blast) preserves the expected type, so `const scores: int[] = ([])` works like `const scores: int[] = []`. Grouping alone uses no recursive parser calls. If a chain of nested calls reaches the compiler's depth limit, name an intermediate result with `const`.

```blast
const laps = [73, 75, 77]

for seconds, i of laps
  print(`Lap ${i + 1} took ${seconds} s`)
end

print(laps.sum)
```

Use `of` to walk values. Add a second name to get the index or table key, in the same order as `laps.each do |seconds, i|`. Use `for i in laps` when you need only indexes. A table gives you keys with `in`.

An index loop over a list or bytes reads the starting length once. Appending items inside the loop adds no iterations. If you shorten a list, an index can still refer to a removed item. Reading it raises `BLAST_INDEX`. Editing a list through its indexes can reuse its storage when no other value needs the old contents.

The input can start with a call that changes a value. It runs once before the loop, including for a parallel loop. Here one batch leaves the queue even if the loop stops early.

```blast
import "std:collections" { queue }

let orders = queue([["tea", "coffee"], ["water"]])

for drink of mut orders.dequeue() ?? []
  print(drink)
end

printJSON(orders.peek())
```

This prints `tea`, `coffee` and `["water"]` on separate lines. The fallback makes an empty queue take zero iterations. Use a local for a [second edit](../tests/ui/borrow/loop-two-sources.blast).

Positions start at zero, including on a range like `-3..1`. Text positions count Unicode scalars. The second name is always read-only. With `for let value, key of stock` you can change a local copy. With `for mut value, key of stock` you change the stored value. See the [iteration tests](../tests/compiler/iteration.blast) and [range limits](../tests/compiler/ranges.blast).

To see what a collection can do, ask for help offline. Look up a type to list its operations, or add a method name to see its signature. Use quotes around brackets and question marks so the shell passes them to Blast.

```sh
./blast help list
./blast help each
./blast help 'text[].map'
./blast help 'int[by text].map'
./blast help table.mapValues
```

The second input to `text[].map` is an integer position. For `int[by text].map` it is a text key. Both calls produce lists. Choose `mapValues` to keep the table keys. Short topics such as `list`, `table` and `range` use `int[]`, `int[by text]` and `Range` for examples. `./blast help 'Range.take'` shows that taking part of a range gives you another range.

For one call or assignment, use braces. With `each`, the second name gives you the position or table key. With [`eachBatch`](#batches), it gives you the batch number. Batch numbers and the index in `times` start at zero.

```blast
const orders = [18, 7, 5]

let total = 0
let pages: int[] = []

orders.each { |price| total += price }
orders.eachBatch(2) { |page| mut pages.push(page.sum) }
2.times { |i| print(pages[i]) }

print(total)
```

This prints `25`, `5` and `30`. A loop can update a variable outside its braces. Its item is read-only. Use `do` and `end` for several actions or for `break` and `continue`. Use `map` when you need a result for each item.

A function that promises a value cannot reach its closing `end` without returning one. A `while true` loop can return from inside the loop.

```blast
func completed(laps: int[]): int
  let count = laps.length

  while true
    if count === 0 || laps[count - 1] !== 0
      return count
    end

    count -= 1
  end
end

print(completed([73, 75, 77, 0, 0]))
```

This prints `3` after skipping trailing zeros. A reachable `break` needs a return after the loop if execution could then reach the end of the function. A `break` in an inner loop only leaves that loop. Blast checks the types of both branches even when one condition is a literal. See the [control flow tests](../tests/compiler/control.blast) for examples with `try` and `finally`.

### Cursors

Use `for row of jsonLines<Reading>(path)` or `for line of reader(path)` to read a [file](FILES.md#read-a-stream) one item at a time. Your own types can use the same loops. Give the type a `next()` method that returns an optional value.

```blast
type Countdown
  left: int

  mut func next(): int?
    if this.left < 0
      return nil
    end

    const current = this.left

    this.left -= 1

    return current
  end
end

const numbers = Countdown(left: 2)

for n, i of numbers
  print(`${i} → ${n}`)
end

print(numbers.left)
```

This prints `0 → 2`, `1 → 1`, `2 → 0` and finally `2`. The loop evaluates its source once. A mutable `next()` advances the loop's copy. Repeat the loop to count down again. Copies of a file reader share their position, so a second loop resumes where the first left off.

Only `nil` ends the loop. Zero, `false` and empty text are items. A `break` or `return` leaves the next item unread. Use `for let item of source` to edit a local copy. With `for i in source` the loop still reads every item to get its position.

You can also write `numbers.each do |n, i|`. As with lists, a bare `return` skips the rest of that block invocation. An explicit `each` member takes precedence. The loop needs a visible, synchronous `next()` without parameters, even defaulted ones. Type arguments come from the receiver. See the [cursor tests](../tests/compiler/cursors.blast) for generic records and field bindings.

### Optional items

What if a sensor misses a reading? Return `Step<int?>?` from `next()`. A step carries one reading, including a missing one. Returning `nil` in place of a step ends the loop.

```blast
import "std:sequence" { Step }

type Samples
  values: int?[]
  index: int = 0

  mut func next(): Step<int?>?
    if this.index >= this.values.length
      return nil
    end

    const value = this.values[this.index]

    this.index += 1

    return Step(value)
  end
end

const samples = Samples(values: [10, nil, 12])

printJSON(samples.take(3))
printJSON(samples.compact)
```

This prints `[10,null,12]` and `[10,12]`. The missing reading has position 1 and counts toward the batch size. Use `findIndex { |n| n.nil? }` to locate it. Loops and [queries](../tests/compiler/steps.blast) unwrap one `std:sequence` step. Calling `next()` yourself gives you the step.

### Query a cursor

The same [queries](#collections-and-missing-values) work on a cursor as it produces items. The [sensor example](../examples/stream.blast) can stop after one matching row.

```blast
import "std:streams" { jsonLines }

type Reading
  sensor: text
  value: int
end

const rows = jsonLines<Reading>(args[0])
const first = rows.find { |row| row.sensor === "north" }
const rest = rows.sum { |row| row.value }

printJSON({first, rest})
```

For north with value 4 followed by west with value 7, the first result is the north record and `rest` is 7. Both operations use the same reader. If north is missing, `find` reaches the end and `rest` is zero.

- `find`, `findIndex`, `indexOf`, `contains?`, `any?`, `all?`, `none?` and `one?` stop as soon as the answer is known. The optional position counts from the start of that query.
- [`take(n)`](#taking-and-dropping-items) reads up to `n` items. `drop(n)` skips that many and collects the rest. Both return lists.
- `count`, `sum`, `reduce`, `min`, `max`, `minBy` and `maxBy` scan to the end. A tie keeps the first item.
- `select`, `reject`, `map`, `scan`, `flatMap`, `filterMap`, `groupBy`, `indexBy`, `unique`, `uniqueBy`, `tally` and `tallyBy` build a list or table. Each call finishes before the next one starts. For large outputs, [batch the input](#batches) and process one group at a time.

An explicit method or field on the receiver takes precedence. See the [cursor query tests](../tests/compiler/cursor-queries.blast) for typed callbacks, ownership and empty inputs.

### Lazy sequences

If you only need a few matches, put `.lazy` before the first query. Here the range has a billion items. The program checks six numbers, doubles three and stops.

```blast
const readings = (1..1000000000).lazy
  .select { |n| n.even? }
  .map { |n| n * 2 }

printJSON(readings.take(3))
```

The output is `[4,8,12]`. No input is read until something asks for an item. This works on a list, a range, text (Unicode scalars), bytes (integers), a table or a cursor with a public `next()`. A table yields `Entry` records in insertion order. The [sensor example](../examples/sequence.blast) keeps the first hot reading from each sensor.

```blast
const prices = ["book": 12, "mug": 7, "pen": 3]

const page = prices.lazy
  .select { |row| row.value < 10 }
  .map { |{ key, value }| `${key} costs ${value}` }
  .take(1)

printJSON(page)
```

- `map`, `select`, `reject`, `filterMap`, `flatMap` and `compact` process items on demand. `flatMap` finishes the current list before it asks for another.
- [`scan`](#running-values) passes the last result to the next step. The lazy sequence keeps only the current result between steps.
- [`windows(size, step: 1)`](#sliding-windows) yields complete groups and keeps the overlap for the next one.
- `unique` and `uniqueBy` remember one key per distinct value seen. Their memory use grows with the number of keys.
- `drop(n)` skips a prefix. `limit(n)` bounds the sequence without reading it. A negative count raises `BLAST_RANGE` immediately. `dropWhile` starts at the first item that fails its test. `takeWhile` reads and discards the first failing item, then stops.
- `take(n)` returns up to `n` items as a list. `toList()` reads to the end. Loops, batches, searches and reductions work directly on a sequence. For an unbounded source, put a limit **before** a filter if you need to bound the number of input reads.

The second block input is the zero-based position **at that stage**. A skipped value counts toward the position in `select` and `reject`. Only a value that passes through reaches `map`.

```blast
const labels = ["red", "blue", "gold", "green"].lazy
  .select { |color, i| i.odd? }
  .map { |color, i| `${i}. ${color}` }

printJSON(labels.toList())
```

This prints `["0. blue","1. green"]`. You can also pass a function that accepts the value alone or the value and its position. On a table, read the original key from the entry. The position still counts entries.

Each pass starts from a copy of the sequence. Editing the original list or table leaves the sequence unchanged. Readers share their position, so `rows.lazy.select { |row| row.ready? }.take(1)` leaves the following row for the next read. A block that throws stops the traversal at that item. See the [sequence tests](../tests/compiler/sequences.blast).

### Choosing a value with if

Write `if` where you need a value. Blast checks every branch and evaluates only the first one that applies.

```blast
func priceLabel(cents: int?): text
  return if const amount = cents
    amount === 0 ? "free" : "paid"
  else
    "unlisted"
  end
end

const price = priceLabel(0)

const label = if price === "free"
  "Join now"
else if price === "paid"
  "Buy a ticket"
else
  "Ask the host"
end

print(label)
```

This prints `Join now`. Each branch ends with a value or throws. Include an `else` and close the whole chain with one `end`. An `if` used as a statement can still omit `else`.

A branch may bind an optional value, record fields, list items or an enum case. Its names stay in that branch. Returning `nil` on one path makes the result optional. Other values must [agree in type](../tests/ui/control/if-types.blast). See the [checked examples](../tests/compiler/conditional-values.blast) for nested choices, early errors and calls that edit a value.

Use `when` to check a condition with the names you just bound. Blast evaluates the source once and checks the condition only when the binding succeeds.

```blast
for line of ["host=local", "invalid", "=empty", "query=a=b"]
  if const [key, value] = line.splitOnce("=") when !key.blank?
    printJSON({key, value})
  end
end
```

This prints `{"key":"host","value":"local"}` and `{"key":"query","value":"a=b"}`. The second line has no separator. The third has an empty key. Both skip the body.

Keep `when` on the same line as the end of the source expression. Its condition must be read-only and produce a `bool`. If it returns `false`, Blast continues to the next branch. In a `while` binding, the loop stops. A read such as `mut jobs.dequeue()` has already consumed the rejected item. See the [guard tests](../tests/compiler/guards.blast) for records, enum cases and queues.

When one lookup needs the result of another, separate the bindings with commas. Write `const` once for the whole condition. Use `let` instead to work with local copies you can edit.

```blast
const prices = ["tea": 12, "coffee": 19]

for line of ["tea=3", "soda=1", "coffee=0", "tea=bad", "coffee=2"]
  if const [item, raw] = line.splitOnce("="), count = int.parse(raw),
    price = prices.get(item) when count > 0
    printJSON({item, total: count * price})
  end
end
```

This prints `{"item":"tea","total":36}` and `{"item":"coffee","total":38}`. A missing separator, an invalid count or an unknown item skips the rest of the condition. The final `when` checks the count only after all three bindings succeed.

The same rule works in `while` and in an `if` that returns a value. Each source runs at most once, from left to right. Only one source in the condition can make a [writable call](../tests/ui/guards/chain-two-writes.blast). Put it after the checks that should skip it. A miss leaves earlier writes in place. The [bound names](../tests/ui/guards/chain-scope.blast) are available to later bindings, the guard and the body.

Use `const` or `let` for intermediate values. The last expression gives the branch its result. A name can be reused in a sibling branch.

```blast
import "std:math" { quotient }

func bill(count: int, price: int): int
  return if count >= 10
    const total = count * price
    const rebate = quotient(total, 10)

    total - rebate
  else
    count * price
  end
end

print(bill(10, 20))
print(bill(3, 20))
```

This prints `180` and `60`. The calculation stays in integer cents. Using `/` for the rebate would produce a [decimal on only one path](../tests/ui/control/local-if-decimal.blast).

Keep a chained method on the next line of its initializer. Leave a blank line before a final value that starts with `.`, `+`, `-` or `(` so the parser can tell them apart. See [branch-local examples](../tests/compiler/branch-locals.blast) for returned closures, parallel results and record fields.

### Changing a value in a condition

A call that returns `bool` can change a value and choose a branch in one step. Here `add` returns `true` the first time each ID appears.

```blast
import "std:collections" { set }

let seen = set<int>()

for id of [3, 1, 3, 2, 1]
  if mut seen.add(id)
    print(id)
  end
end
```

This prints 3, 1 and 2. Write `if !mut seen.add(id)` to print the repeats instead. In `while advance(mut cursor)`, the call runs once per check, including the last check that returns `false`.

Put the call at the start of the condition or of an argument to a read-only function. Parentheses and `!` are fine. A [second write](../tests/ui/borrow/condition-input.blast) or the [right side of a short-circuit operator](../tests/ui/borrow/condition-twice.blast) needs a separate step. Replacing an optional value [clears the earlier presence check](../tests/ui/presence/condition-changed.blast). See the [condition tests](../tests/compiler/conditions.blast).

## Named arguments and defaults

Give an argument its parameter name when a bare number or Boolean would be hard to read. Keep obvious arguments positional. For example, the [digit classifier](../examples/digits.blast) calls `display().predict(input, limit: 65_536)`.

```blast
func price(cents: int, count: int = 1, discount: int = 0): int
  return cents * count - discount
end

print(price(450))
print(price(450, discount: 50))
print(price(count: 2, cents: 450))
```

These calls print `450`, `400` and `900`. Positional arguments come first. Named arguments can follow in any order. Blast evaluates each argument once in the order written. Use `target: mut words` when a named argument permits a write.

A misspelled or repeated label points to the label. A wrong argument type points to the value, even when a [later argument](../tests/ui/arguments/deferred-nil.blast) determines the type. For overlapping writes, check the second variable and the earlier argument that refers to the same storage.

Only an explicit default lets a call omit a parameter. Use `title: text?` to require a choice between text and `nil`, or `title: text? = nil` to allow omission. A `mut` parameter always needs an argument.

Defaults on parameters and record fields accept the same numbers, units, lists, tables, ranges and arithmetic as [module constants](#module-constants). You can also use `nil` for an optional or an enum case with constant fields.

```blast
const KiB = 1_024

type Request
  limit: int = 4 * KiB
  delays: Duration[] = [50.ms, 200.ms, 1.s]
end

func scheduled?(hour: int, hours: Range = 9..<17)
  return hours.contains?(hour)
end

let upload = Request()

upload.delays[0] = 25.ms

print(upload.limit)
print(Request().delays[0])
print(scheduled?(17))
```

This prints `4096`, `0.05 s` and `false`. Each request starts with the original list, even when another request edits its copy. [Default values](../tests/compiler/formula-defaults.blast) use names from the declaring module. Put calls and calculations that depend on another argument inside the function body.

These rules apply to functions and methods declared in Blast, including async calls and generic functions. Standard imports accept names too. A parameter name is part of the public interface for callers that use it.

```blast
import "std:math" { clamp }

const gain = clamp(105, min: 0, max: 100)
const path = ["reports", "daily"].join(separator: "/")

printJSON({gain, path})
```

This prints `{"gain":100,"path":"reports/daily"}`. In `clamp(max: 2.s, value: 500.ms, min: 100.ms)` all three arguments must be durations. A receiver such as the list in `.join(separator: "/")` already supplies the first argument.

A function passed as a value retains its input and result types. Call the value with all its arguments in order. See the [call tests](../tests/compiler/arguments.blast).

## Functions as values

A function type names its inputs and result. A block can return from a function, live in a record or travel with a job. Its inputs come from the expected type or from annotations on the block itself.

```blast
func positive?(n: int)
  return n > 0
end

func scale(factor: int): (int) => int
  return { |n| n * factor }
end

func transform<A, B>(input: A, apply: (A) => B): B
  return apply(input)
end

const triple = scale(3)
const add = { |x: int, y: int| x + y }
const label = transform(14) { |n| text(triple(n)) }

printJSON([-1, 0, 2, 3].select(positive?).map(triple))
print(add(20, 22))
print(label)
```

This prints `[6,9]`, `42` and `42`. Pass an existing function by name. Supply required type arguments before saving a generic function, as in `identity<int>`. If every type parameter has a [default](#default-type-arguments), an expected function type can supply the choices or you can use the defaults. If a block is the only argument, write `state.update { |n| n + 1 }`.

A trailing block supplies the last parameter with a function type. Ordinary options can follow that parameter in the declaration. Give them names when calling with a block.

```blast
func adjust(change: (int) => int, start: int = 40): int
  return change(start)
end

print(adjust { |n| n + 2 })
print(adjust(start: 9) { |n| n * 2 })
```

This prints `42` and `18`. If a function accepts several callbacks, pass the earlier ones inside the parentheses. See the [argument tests](../tests/compiler/arguments.blast).

When the expected function takes no inputs, the expression alone is enough. For example, `const answer: () => int = { 6 * 7 }` saves a calculation and `answer()` runs it. This also works for a [trailing block](#handling-a-result-as-a-value). Without an expected function type, use `{ || 6 * 7 }` to distinguish the block from a record. A block that takes inputs must name them.

```blast
let names = ["Oak"]

const snapshot: () => text[] = { || names }

mut names.push("Elm")
printJSON(snapshot())
printJSON(names)
```

The first line is `["Oak"]`. A closure keeps a read-only snapshot of the values it uses. The second line is `["Oak","Elm"]`. The changes belong to the original list. A captured value can outlive the call that created it. An exclusive loop borrow cannot escape.

A brace block contains one expression. Function values take ordinary parameters and run synchronously. A result of `void` means there is no value to use. For an optional function or a list of functions, group the whole signature as `((int) => text)?` or `((int) => text)[]`. Function equality checks whether two values refer to the same function object. See [the tests](../tests/compiler/functions.blast).

### Pass a method

Write `printer.format` to pass a method that needs an argument. It remembers the printer as it was when you selected the method.

```blast
type Printer
  prefix: text

  func format(id: int): text
    return this.prefix + text(id)
  end
end

let printer = Printer(prefix: "A-")

const label = printer.format

printer.prefix = "B-"

printJSON([2, 7].map(label))
printJSON([2, 7].map(printer.format))
```

The saved function prints `["A-2","A-7"]`. The second call uses the updated printer and prints `["B-2","B-7"]`. This also works with predicates such as `names.select(rule.accepts?)`.

When a method can run without arguments, use a function type to save it, as in `const title: () => text = book.title`. A callback parameter or field supplies that context too. For example, [`jsonLines(rows.next)`](APPS.md#stream-a-response) takes the method and infers the record type. Writing `rows.next()` reads one record immediately.

A bare `book.ready?` asks the question. In a slot that expects a function, it saves the question to ask later. An optional receiver such as `printer?.format` gives you an optional function.

Saved methods take all their arguments in order. Supply required type arguments when saving a [generic method](../tests/compiler/methods.blast). Call async and mutating methods directly. Methods with `mut` inputs also require a direct call.

### Blocks with statements

Pass a function directly when it already does what you need. `int.parse` returns `nil` for invalid input, so `filterMap` skips those entries and keeps zero.

```blast
const inputs = ["12", "oops", "0", "-1"]

printJSON(inputs.filterMap(int.parse))
```

This prints `[12,0,-1]`. Use `do` and `end` for a callback that needs local variables, branches, loops or error handling. Write `return` to deliver a value from a statement block. The surrounding function keeps running. If the last expression needs a `return`, the [editor can suggest an edit](EDITOR.md#return-the-result-of-a-block).

```blast
const inputs = ["12", "oops", "0", "-1"]

const counts: int[] = inputs.filterMap do |input|
  if const count = int.parse(input)
    return count.negative? ? nil : count
  end

  return nil
end

printJSON(counts)
```

This prints `[12,0]`. The list annotation tells `filterMap` to expect an `int?` from the block. A negative number or a failed conversion returns `nil`, so the query skips that item.

Give the inputs types when saving a block without a function annotation. Omit the parameter list for a block with no inputs.

```blast
const total = do |n: int|
  let sum = 0

  for i of 1..n
    sum += i
  end

  return sum
end

print(total(4))
```

This prints `10`. An expected function type supplies the result type. Otherwise Blast infers it from the returns. A block returning `nil` on one path and a value of type `T` on another has result type `T?` in either order. If every return gives `nil`, supply an optional result type. All paths that complete normally must agree on whether they return a value. A block without a return value is a `void` function.

When you only need the effect of a call, you can leave its result unused. This works with both `{ ... }` and `do ... end` after a call. For example, you can [record a visit](DATABASE.md#retry-conflicting-writes) without keeping the snapshot. The call still runs and can raise an error.

Captured bindings are read-only snapshots. Local variables inside the block can change. The loop forms `.each`, `.eachBatch` and `.times` keep their existing rules for [editing values and skipping an iteration](#functions-and-loops). See the [block tests](../tests/compiler/blocks.blast) for nested functions, `lazy do`, query chains and worker cancellation.

## Lazy values

Use `lazy { expression }` to postpone work and remember the result. A lazy value has type `Lazy<T>`. Read `.value` to get a `T`.

```blast
import "std:files" { readJSON }

type Catalog
  prices: decimal[by text]
end

const path = args.first ?? "catalog.json"
const catalog = lazy { readJSON<Catalog>(path) }

for i of 1..<args.length
  const item = args[i]
  const price = catalog.value.prices.get(item)

  printJSON({item, price})
end

printJSON({loaded: catalog.loaded?})
```

Run the [catalog example](../examples/lazy.blast) without arguments. It prints `{"loaded":false}` even when `catalog.json` doesn't exist. The first item requested triggers a single typed read. Every later lookup sees the same prices.

```sh
work="$(mktemp -d)"
printf '%s\n' '{"prices":{"tea":1.25,"water":0}}' > "$work/prices.json"
./blast examples/lazy.blast "$work/prices.json" tea water cookies
```

The three prices are `1.25`, `0` and `null`. The last line reports `{"loaded":true}`.

| State | `.loaded?` | `.failed?` | Reading `.value` |
|---|---|---|---|
| Unused | false | false | Runs the loader on this thread |
| Loading | false | false | Waits for the in-progress load |
| Ready, including a `nil` result | true | false | Returns the saved value |
| Failed | false | true | Throws the original error again |

The two questions never start a load. Copies share the same handle, even across parallel workers. Equality compares handles and leaves the loader alone. The block captures a snapshot of the locals it uses. The result follows ordinary value semantics, so editing a returned list leaves the cached copy unchanged.

Pass a zero-argument function as `lazy(fetch)` or use one synchronous expression such as `lazy { fetch(path) }`. Provide a result type when needed, for example `const missing: Lazy<int?> = lazy { nil }`. Put `try` around the read. A fresh lazy value starts a fresh attempt after a failure. To serialize the result, pass `.value` explicitly. Imports are still resolved and checked at compile time.

See [value tests](../tests/compiler/lazy.blast) and [concurrent readers](../tests/runtime/lazy.blast).

## Text and numbers

Write Unicode directly or use [escapes](../tests/compiler/escapes.blast) in quotes and backticks. `"\u{1F680}"` and `"\uD83D\uDE80"` both give you `"🚀"`. Braces take one to six hex digits for a single Unicode scalar. Four digits without braces give one UTF-16 code unit, so a high surrogate needs a low surrogate immediately after it.

```blast
const flight = 7

print(`\u{1F680} Flight ${flight}\nGate \u0042`)
```

This prints `🚀 Flight 7` and then `Gate B` on the next line. In backticks, use `\${flight}` to print the placeholder itself. Use `\\` for a literal backslash in either form.

```blast
const words = "  Lima   東京  ".split()

print(words.join(" · "))
print("🚀".length)
print("🚀".byteLength)
```

`text` holds UTF-8. Indexes and `length` count Unicode scalar values, so a combining sequence can occupy more than one position. `byteLength` counts encoded bytes. The last two lines print 1 and 4. `split()` collapses whitespace. `split(",")` keeps empty fields. See [text operations](../library/README.md#text).

Use `splitOnce` to separate a name from a value that may itself contain the separator. Use `splitLast` to separate a file extension from a name that may contain other dots.

```blast
const line = "query=page=2"

if const [key, value] = line.splitOnce("=")
  printJSON({key, value})
end

if const [stem, extension] = "notes.v2.blast".splitLast(".")
  printJSON({stem, extension})
end
```

This prints `{"key":"query","value":"page=2"}` and `{"stem":"notes.v2","extension":"blast"}`. Both methods return `text[]?`. A missing separator returns `nil` and skips the [list binding](#bind-list-items). An empty field still counts as a field, so `"x=".splitOnce("=")` gives `["x", ""]`. An empty separator raises `BLAST_SEPARATOR`.

When one end must match, use `stripPrefix` or `stripSuffix`. Each removes one exact occurrence and returns `nil` on a miss.

```blast
for flag of ["--name=Nova", "--name=", "--dry-run"]
  if const name = flag.stripPrefix("--name=")
    printJSON(name)
  end
end
```

This prints `"Nova"` and `""`. The empty name is present. The final flag has a different prefix, so the loop skips it. Use `path.stripSuffix(".blast") ?? path` to keep the original path on a miss. An empty prefix or suffix always matches and leaves the text intact.

Use `for ch of word` for Unicode scalars or `for byte of data` for unsigned bytes. Both forms accept `in` to visit positions. The second parameter of `each` has the same meaning.

Use `lower()` or `upper()` to change how a label looks. Use `caseFold()` to compare names while keeping the first spelling.

```blast
const names = ["Straße", "STRASSE", "Café", "CAFÉ"]
const unique = names.uniqueBy { |name| name.caseFold() }

print("ΟΣ".lower())
print("Straße".upper())
printJSON(unique)
```

This prints `ος`, `STRASSE` and `["Straße","Café"]`. These operations use [Unicode default casing](../library/README.md#text). For a protocol that names only ASCII letters, use `lowerASCII()` or `upperASCII()`.

When an accent arrives separately from its letter, `normalize()` gives both spellings the same canonical form. Use a compatibility form only when you want to merge additional distinctions.

```blast
import "std:unicode" { NormalForm }

print("Cafe\u0301".normalize() === "Café")
print("①".normalize())
print("①".normalize(NormalForm.nfkc))
```

The results are `true`, `①` and `1`. The default is `NormalForm.nfc`. Choose `NormalForm.nfd` or `NormalForm.nfkd` for decomposed text.

For a counter or a selection in an editor, use `graphemeCount()` or `graphemes()` to keep letters with their accents and emoji with their modifiers.

```blast
const label = "e\u0301🇨🇱👩🏽‍💻"

print(label.length)
print(label.graphemeCount())
printJSON(label.graphemes())
```

This counts eight scalars and three [extended grapheme clusters](https://www.unicode.org/reports/tr29/). The returned pieces keep the original bytes. A grapheme can occupy several terminal columns.

```blast
import "std:bytes" { fromText }

"🌍a".each do |ch, i|
  printJSON({i, ch})
end

for byte of fromText("é")
  print(byte)
end
```

This prints `{"i":0,"ch":"🌍"}`, `{"i":1,"ch":"a"}`, `195` and `169`. A loop reads the value it started with, even if you reassign the source. Use `for let` to change a local copy. Text and bytes are immutable. See the [iteration tests](../tests/compiler/scan.blast).

| Type | Example | Behavior |
|---|---|---|
| `bool` | `true`, `false` | Conditions require a Boolean. Equality is written `===` and inequality `!==`. |
| `int` | `42`, `1_000`, `0x2a`, `0o52`, `0b101010` | Signed 64-bit integers. Overflow and division by zero are errors. |
| `decimal` | `0.1 + 0.2` | Exact arithmetic within the supported range. This expression evaluates to `0.3`. |
| `float` | `1.25f`, `1e-9f` | Finite binary64 for approximate calculations. Use the suffix or an explicit conversion. |
| Quantity | `108.kmh / 120.hz` | Dimensions are checked. The result is a `Length` of `0.25 m`. |

Attach a unit to an integer or decimal. For example, with `const wait = 250`, `wait.ms` is a quarter of a second. An optional integer supports `wait?.ms` and keeps a missing value as `nil`.

| Result | [Unit suffixes](../tests/compiler/quantities.blast) |
|---|---|
| `Length` | `mm`, `cm`, `m`, `km` |
| `Duration` | `ns`, `us`, `ms`, `s`, `min`, `h` |
| `Frequency` | `hz`, `khz` |
| `Speed` | `mps`, `kmh` |

Integer division with `/` produces an exact decimal. A nonterminating result needs a rounding policy. `decimal.divide(1, 3, places: 2, rounding: "halfEven")` yields `0.33`. Use `quotient` from `std:math` to get an integer rounded toward zero. Two durations work too. For example, `quotient(15.us, 4.us)` gives `3` and `15.us % 4.us` gives `3.us`. Microseconds and nanoseconds convert exactly, so `1.us === 1000.ns`.

Mixing `float` with an exact number in arithmetic requires a conversion. `float(0.1)` rounds to binary64. Converting an integer with `float(n)` requires an exact representation. `int(x)` requires a whole, in-range float. See [numeric limits](../library/README.md#numbers) and [fit a line](../examples/fit.blast).

Use `int(input)` when bad text should raise `BLAST_INPUT`. Use `int.parse(input)` when a missing value is expected. Both accept an optional minus sign followed by one or more ASCII digits. Leading zeros are fine. Spaces, plus signs, separators, base prefixes, fractions and numbers outside the signed 64-bit range fail conversion.

```blast
const port = int.parse("not set") ?? 8080

print(port)
print(int("-0042"))
```

This prints `8080` and `-42`. See the [integer conversion tests](../tests/compiler/parse-integer.blast).

Use `float.parse` for measurements that may contain a decimal point or exponent. Like `int.parse`, it works as a function, so `filterMap` can skip unreadable samples. A valid zero stays in the list.

```blast
const readings = ["12.5", "offline", "0", "5e-1"]
const temperatures = readings.filterMap(float.parse)

printJSON(temperatures)
```

This prints `[12.5,0,0.5]`. When every value must be valid, `float(input)` raises `BLAST_FLOAT` on the first [invalid number](../tests/compiler/parsing.blast).

For money or an exact rate, read the original digits with `decimal`. Use `decimal.parse` to handle a missing or out-of-range value explicitly.

```blast
const price = decimal("12.30")
const rate = decimal.parse("0.05") ?? 0.0

print(price + price * rate)
```

This prints `12.915`. Both readers accept an optional sign, digits, an optional fraction and an optional signed exponent. Include digits on both sides of a decimal point. Spaces, separators and currency symbols are invalid. A value that needs rounding returns `nil` from `decimal.parse` and raises `BLAST_INPUT` from `decimal`.

For exact counts larger than a signed 64-bit integer, start with [`bigInt(1)`](../library/README.md#large-integers). Arithmetic with an `int` keeps the wider type. Use `divide` for the whole quotient and remainder together.

### Reading a switch

Use `bool.parse` for a setting that may be absent or misspelled. Only `"true"` and `"false"` are valid. The fallback applies to `nil`, so a deliberate `false` always wins.

```blast
const enabled = bool.parse("false") ?? true
const switches = ["true", "unset", "false"].filterMap(bool.parse)

print(enabled)
printJSON(switches)
```

This prints `false` and `[true,false]`. Use `bool(input)` to raise `BLAST_INPUT` for any other spelling. Spaces, uppercase letters and numeric strings are invalid.

### Numeric predicates

`zero?`, `negative?` and `positive?` work on integers, decimals, floats and quantities. You can ask about a duration without spelling out a unit for zero.

```blast
const sizes = [-2, 0, 1, 3, 4, 8]
const delay = 1.s - 1000.ms

printJSON(sizes.select { |n| n.powerOfTwo? })
printJSON(sizes.select { |n| n.odd? })
print(delay.zero?)
```

This prints `[1,4,8]`, `[1,3]` and `true`. Integers also have `even?`. Zero is even. A power of two must be positive, so `1` qualifies and `-2` does not. For an optional integer, `size?.even?` returns `nil` when the value is missing. Use `size?.even? ?? false` when a missing value should fail the check. See the [predicate tests](../tests/compiler/questions.blast).

## Records and methods

Give a local value a few fields and Blast infers their types.

```blast
const items = [{price: 3, name: "tea"}, {name: "milk", price: 4}]
const bill = items.map { |item| {name: item.name, due: item.price * 2} }

print(bill.sum { |row| row.due })
printJSON(bill)
```

This prints `14` followed by `[{"due":6,"name":"tea"},{"due":8,"name":"milk"}]`. Both items have the same type. Field names and types must match. The compiler evaluates the values in written order and stores inferred fields in alphabetical order. That gives each row the same JSON key order.

Use a named type for a public contract, defaults or methods. A named value keeps the field order from its declaration. An [inline JSON object](FILES.md#pass-an-inline-document) keeps the order you write.

```blast
type Player
  name: text
  score: int = 0

  func label(): text
    return `${this.name} · ${this.score}`
  end

  mut func award(points: int)
    this.score += points
  end
end

const player = Player(name: "Nova", score: 100)

let preview = player

mut preview.award(400)

print(player.label())
print(preview.label())

preview = player

print(preview.label())
```

The scores are 100, 500 and 100. `Player(name: "Nova")` would start at zero. A method reads its receiver through `this`. A `mut func` can change it. A predicate such as `func paid?` returns a Boolean and can be called as `order.paid?`.

A local with the same name as a field supplies its value. `Player(name, score: 100)` means `Player(name: name, score: 100)`. Fields always match by name, even in `Point(y, x)`. With a known result type you can also write `const origin: Point = {x, y}`.

A field path supplies its last name. This works in a constructor, a record literal, a case, a `with` update or an [inline JSON object](FILES.md#pass-an-inline-document).

```blast
type Point = { x: int; y: int; }

const west = Point(x: 3, y: 5)
const east = Point(x: 8, y: 13)

export const corner = Point(east.y, west.x)

printJSON(corner)
printJSON({corner.x, corner.y, width: east.x - west.x})
```

This works in [module constants](../tests/compiler/constant-updates.blast) as well as in functions. It prints `{"x":3,"y":13}` and `{"x":3,"y":13,"width":5}`. Use an explicit label to rename a field or pass a calculation, predicate or call. For example, use `{left: west.x, right: east.x}` when two paths end in the same name. Optional access such as `{owner?.name}` keeps the value optional.

The compiler checks [missing locals](../tests/ui/records/missing-local.blast), [unknown fields](../tests/ui/records/path-target.blast), [duplicate names](../tests/ui/records/path-duplicate.blast), [visibility](../tests/ui/records/path-private.blast) and [types](../tests/ui/records/path-type.blast).

Records, lists and tables have value semantics. Copies share storage until a write requires separation. Ordinary arguments observe their value at the call. In `move(mut p, p.x)` the old coordinate is saved before the change. Two independent writes can coexist in `swap(mut p.x, mut p.y)`. Passing both `mut p` and `mut p.x` to one call is an [overlapping write](../tests/ui/borrow/parent-and-field.blast).

Put `mut` on the value that changes. In `pace.advance(mut position)`, the position changes and the pace stays the same.

```blast
type Pace
  step: int

  func advance(mut position: int): bool
    position += this.step

    return position < 10
  end
end

const pace = Pace(step: 3)

let position = 0

while pace.advance(mut position)
  print(position)
end

print(position)
```

This prints 3, 6 and 9 inside the loop, then 12. The last check advances the position before returning `false`. For a method that changes its receiver, put `mut` before the receiver, as in `mut jobs.dequeue()` below.

The method reads the original receiver throughout the call. It can take [separate writable arguments](../tests/compiler/methods.blast) just like a function. Check an [optional receiver](../tests/ui/borrow/method-optional.blast) first, and keep a [second write](../tests/ui/borrow/method-guard.blast) in a separate step.

A mutating call can stand alone or start a binding, a [condition](#changing-a-value-in-a-condition), a `return` or the right side of an assignment. This example takes one job and then asks for another.

```blast
import "std:collections" { Queue, queue }

func nextJob(mut jobs: Queue<text>): text
  return mut jobs.dequeue() ?? "idle"
end

let jobs = queue(["review"])
let current = mut jobs.dequeue()

print(current ?? "idle")

current = nextJob(mut jobs)

print(current)
```

This prints `review` and `idle`. You can also assign a method result directly, as in `current = mut jobs.dequeue()`. A [cursor](../tests/compiler/records.blast) can advance and return a value the same way. The variable on the left must be writable. If the call throws, [its own edits stand and the assignment is skipped](../tests/compiler/assignments.blast).

If the next operation just uses the result, pass it straight in. Blast evaluates arguments from left to right, even with [named arguments](#named-arguments-and-defaults).

```blast
import "std:collections" { queue }

let jobs = queue(["review", "publish"])

print(mut jobs.dequeue() ?? "idle")
print(mut jobs.dequeue() ?? "idle")
print(mut jobs.dequeue() ?? "idle")
```

This prints `review`, `publish`, then `idle`. One argument to a function with no mutable parameters can start with an edit. Earlier arguments keep the values they read. Later ones see the change.

```blast
func advance(mut n: int): int
  n += 1

  return n
end

func record(before: int, current: int, after: int)
  printJSON({before, current, after})
end

let n = 7

record(n, advance(mut n), n)
```

This prints `{"before":7,"current":8,"after":8}`. [Named arguments](../tests/compiler/first-input.blast) also run in written order. Keep an edit separate when the [outer call takes a mutable argument](../tests/ui/borrow/input-outer-write.blast) or [already has a receiver](../tests/ui/borrow/input-receiver.blast). In a [test](TESTING.md#check-an-edit), `expect` can take the edit directly.

The same rule applies to records, enum cases, lists, tables and JSON. An earlier field keeps its value even if a later field changes the source.

```blast
import "std:collections" { queue }

let tasks = queue(["review", "publish"])

printJSON({
  before: tasks.length(),
  task: mut tasks.dequeue(),
  after: tasks.length()
})
```

This prints `{"before":2,"task":"review","after":1}`. A [second edit](../tests/ui/borrow/literal-json.blast) needs a separate statement, even inside another list or object. If the call throws, later fields are skipped and the edit stands.

An update can take a value from a separate variable. For example, this queue supplies two prices and one optional label.

```blast
import "std:collections" { queue }

let prices = queue([8, 5])
let labels = queue(["tea", "coffee"])
let total = 0
let label: text? = nil

2.times do
  total += mut prices.dequeue() ?? 0
  label ??= mut labels.dequeue()
end

printJSON({total, label, next: labels.peek()})
```

This prints `{"total":13,"label":"tea","next":"coffee"}`. The second `??=` skips its call. For an [indexed update](../tests/compiler/assignments.blast), Blast checks the index once before the call and writes the result only if the call succeeds.

Save the result first when the call could change the same [collection](../tests/ui/borrow/assignment-index.blast), [record](../tests/ui/borrow/assignment-field.blast) or [value being updated](../tests/ui/borrow/assignment-update.blast). Use a separate statement for a [write after another operand](../tests/ui/borrow/mut-return-nested.blast) or a [second write](../tests/ui/borrow/assignment-two.blast). After a read-only test, either result of `? :` or the fallback of `??` may start with a mutating call. Only the selected path runs.

```blast
import "std:collections" { queue }

let jobs = queue(["review", "publish"])

const requests: text?[] = ["urgent", nil, nil, nil]

for request of requests
  print(request ?? mut jobs.dequeue() ?? "idle")
end
```

This prints `urgent`, `review`, `publish` and `idle`. The first request leaves the queue untouched. A [second pop in the same expression](../tests/ui/borrow/mut-return-fallback.blast) requires a separate statement. The compiler [checks each branch](../tests/compiler/lazy-edits.blast) and requires a new presence check if either could have cleared a value.

During `for mut item of inventory.items` the body can update the item and cannot otherwise access `inventory`. Use `mut list.setAt(i, value)` to replace a list entry. See the [record tests](../tests/compiler/records.blast) and [player example](../examples/player.blast).

A file is a module. Use `export` for names another file can import. A field or method marked `private` is accessible only in the defining module, including from other functions in that file. A type with a private field requires a factory function for callers in other files.

```blast
export type Counter
  label: text
  private total: int = 0

  mut func next(): int
    this.total += 1

    return this.total
  end
end

export func counter(label: text): Counter
  return Counter(label: label)
end
```

A caller can import `counter`, write `let orders = counter("orders")`, then bind `const number = mut orders.next()`. The first number is 1. `toJSON(orders)` produces `{"label":"orders"}`. Automatic JSON output skips private fields even in their own module. A type with only private fields encodes as `{}`. A method can still expose data explicitly. See the [meter module](../tests/compiler/meter.blast) and its [caller](../tests/compiler/visibility.blast).

### Bind record fields

Select the fields you need in braces. The name after `:` is the local name, just as in a [case pattern](#binding-one-case). Blast evaluates the expression on the right once.

```blast
import "std:collections" { queue }

type Job
  id: int
  title: text
  labels: text[]
end

const job = Job(id: 7, title: "Preview", labels: ["draft"])
const { id, title: name } = job

printJSON({id, name})

let jobs = queue([job])

while let { title, labels: tags } = mut jobs.dequeue()
  mut tags.push("ready")

  printJSON({title, tags})
end

printJSON(job.labels)
```

The first line prints `{"id":7,"name":"Preview"}`. The loop prints `{"title":"Preview","tags":["draft","ready"]}`. The final line is still `["draft"]`. A `let` binding gives you a writable copy. A `const` binding is read-only.

Use `if const { title } = jobs.peek()` to read fields only when a value is present. A `while` binding checks a fresh result on each pass. Both forms also accept `let`. The names are local to the successful branch or loop body.

Each field can appear once. An optional field keeps its optional type. The compiler checks [spelling](../tests/ui/records/fields-unknown.blast), [duplicate names](../tests/ui/records/fields-name.blast) and [scope](../tests/ui/records/fields-scope.blast). Private fields follow the same rules as ordinary field access.

### Check a record before binding fields

Use a literal or an integer range in place of a local name. This works on a record or an optional record. A missing record takes the next branch. A present record can have a missing field, which you can check with `nil`.

```blast
type Reply
  code: int?
  cached: bool
  body: text
end

func display(reply: Reply?): text
  return if const { code: 200..<300, cached: true, body } = reply when !body.blank?
    "cache " + body
  else if const { code: 200..<300, body } = reply
    text(reply.code) + " " + body
  else if const { code: nil } = reply
    "waiting"
  else
    "offline"
  end
end

func ok?(reply: Reply)
  if const { code: 200..<300 } = reply
    return reply.code >= 200
  end

  return false
end

const saved = Reply(code: 200, cached: true, body: "hello")
const fresh = Reply(code: 201, cached: false, body: "created")

print(display(saved))
print(display(fresh))
print(display(fresh.with(code: nil)))
print(display(nil))
print(ok?(fresh))
```

This prints `cache hello`, `201 created`, `waiting`, `offline` and `true`. In the second branch, `reply.code` is an `int` because the range already ruled out `nil`. Blast keeps that information for immutable paths. The test `cached: true` binds no local named `cached`.

Use `when` to check the names you just bound. A failed test or guard skips the branch or ends a `while` loop. A plain declaration, a `for` loop or a block parameter can only bind names. See the [record examples](../tests/compiler/record-values.blast) for generic fields, writable copies and loops.

### Select fields inside a record

Put another pair of braces after a field name. Here the first arm needs a customer with an active account. A missing or inactive customer takes the fallback.

```blast
type Customer
  name: text
  active: bool
end

type Order
  customer: Customer?
end

func recipient(order: Order): text
  return match order
    { customer: { name, active: true } } => name
    _ => "guest"
  end
end

print(recipient(Order()))
print(recipient(Order(customer: Customer(name: "Ana", active: false))))
print(recipient(Order(customer: Customer(name: "Sam", active: true))))
```

This prints `guest`, `guest` and `Sam`. The arm binds only `name`. To keep the whole customer instead, use `{ customer }` and handle the optional value.

An optional step makes the pattern a test. You can use `if const { customer: { name } } = order` to bind a name only when a customer is present. You can also select fields inside an [enum case](#binding-one-case), as in `.paid(order: { customer: { name } })`.

When every step is required, the same braces work in declarations, loops and block parameters. For example, `orders.map { |{ shipping: { city } }| city }` selects the city from each shipping address. See the [nested field tests](../tests/compiler/nested-fields.blast) for writable copies, guards and parallel work.

### Read fields in a loop

Use a field list in place of the item name. This loop reads two fields and gives the finish position a separate name.

```blast
type Result
  driver: text
  seconds: int
end

const laps = [
  Result(driver: "Nova", seconds: 73),
  Result(driver: "Sol", seconds: 75)
]

for { driver, seconds: time }, i of laps
  printJSON({place: i + 1, driver, time})
end
```

The first line prints `{"place":1,"driver":"Nova","time":73}`. You can also use `laps.each do |{ driver, seconds: time }, i|`. Both loop forms keep the source alive. Use `for let { driver } of laps` for a writable copy. To change the stored record, bind one mutable item with `for mut lap of laps` and assign to `lap.driver`.

### Bind fields in a block

Use the same field list wherever a block receives a record. It counts as one input. A list can pass an index after it, and a table can pass its key.

```blast
type Lap
  driver: text
  seconds: int
end

const laps = [Lap(driver: "Nova", seconds: 73), Lap(driver: "Sol", seconds: 75)]
const names = laps.map { |{ driver }| driver }
const total = laps.reduce(0) { |sum, { seconds }| sum + seconds }

const places = await parallel(laps) do |{ driver, seconds: time }, i|
  return `${i + 1}. ${driver} (${time} s)`
end

printJSON({names, total, places})
```

The names are `["Nova","Sol"]` and the total is `148`. The jobs produce `["1. Nova (73 s)","2. Sol (75 s)"]` in input order.

Fields are read-only for the duration of the block. A returned closure can keep them after the block ends. A reduction can bind fields on both the accumulator and the item. See the [working examples](../tests/compiler/block-fields.blast).

When the caller supplies the function type, write `const name: (Lap) => text = { |{ driver }| driver }`. Without that context, put the type after the whole pattern, as in `const name = { |{ driver }: Lap| driver }`. For [optional records](../tests/ui/blocks/field-optional.blast), use `.compact` to skip missing items or name the input and check it with `if const`.

## Update a record

Use `with` to make a copy with selected fields replaced. Unspecified fields retain their current values, including `nil`. A local with the same name can supply a field just as it can in a constructor.

```blast
type Task
  title: text
  done: bool = false
end

const original = Task(title: "Test a build")
const title = "Test the installed compiler"
const finished = original.with(title, done: true)

printJSON(original)
printJSON(finished)
```

Only `finished` has the new title and `done` set to true. The compiler checks every field name and type. Private fields can be changed only inside the defining module. A record's own method named `with` takes precedence. See [record updates](../tests/compiler/records.blast) and [module visibility](../tests/compiler/visibility.blast).

## Type aliases

Give a type a short name when the same shape appears in several places.

```blast
type Prices = decimal[by text]
type Cart = int[by text]

func total(cart: Cart, prices: Prices): decimal
  let amount = 0.0

  for count, item of cart
    const price = prices.get(item) ?? throw `Missing price for ${item}`

    amount += price * count
  end

  return amount
end

const prices: Prices = ["tea": 2.5, "coffee": 3.75]
const cart: Cart = ["tea": 2, "coffee": 1]

print(total(cart, prices))
```

This prints `8.75`. A missing price stops the calculation and identifies the item. A `Cart` and an `int[by text]` can go wherever the other is accepted. There is no conversion or additional storage. When two values with the same fields must stay distinct, give each its own record declaration.

Use an alias in any type annotation or explicit type argument. Write `type History<T> = T[]` for a list, `type Index<T, K: Key = text> = T[by K]` for a table or `type Transform<T> = (T) => T` for a callback. The compiler checks every supplied type argument, including any constraints on it. Optional types keep the same checks for `nil`.

When the alias names an [enum](../tests/compiler/constant-cases.blast), you can select a case through it. This keeps the payload type visible in one place.

```blast
enum Result<T>
  waiting
  ready(value: T)
end

type Score = Result<int>

const first = Score.waiting
const next = Score.ready(value: 42)

printJSON([first, next])
```

This prints `["waiting",{"ready":{"value":42}}]`. The compiler checks `value` against `int`. For an enum without payloads, the alias also supports `.parse` and `.values`.

An alias can refer to a type declared later. It cannot expand back into itself. For a tree, declare a record with a list of children. Construct records by their declared names or use a [record literal](#records-and-methods). An alias only names the type. Share it with `export type` and [import](#modules-and-comments) it like other declarations.

## Generic records and functions

Type parameters let one implementation work with different values. Each use has a specific type. Here `reversed()` changes `Pair<text, int>` into `Pair<int, text>`.

```blast
type Pair<A, B>
  first: A
  last: B

  func reversed(): Pair<B, A>
    return Pair(first: this.last, last: this.first)
  end
end

func pair<A, B>(first: A, last: B): Pair<A, B>
  return {first, last}
end

const point = pair("Santiago", 42)
const reversed: Pair<int, text> = point.reversed()

printJSON(reversed)
```

This prints `{"first":42,"last":"Santiago"}`. Constructors infer from fields and functions infer from arguments. Write type arguments explicitly when values do not establish them, as in `pair<text?, int>(nil, 0)`. A result annotation can supply the type of an empty collection or an unnamed record. In `const pending: Queue<Order> = queue([])`, Blast knows that the list holds orders. With a chain such as `const sizes: int[] = ["a", "bc"].map { |s| s.length }`, the annotation describes the result of `map`. The input list still holds text. Records can have private fields and methods that use their type parameters.

A generic body must work for every type it accepts. Passing a `T` through a function, storing it, or checking it against another `T` is fine. An [unconditional addition](../tests/ui/generics/invalid-body.blast) fails at the definition, even if nobody calls the function. See the [generic module](../tests/compiler/generic-data.blast), its [callers](../tests/compiler/generics.blast) and the [standard stack and queue](../library/README.md#stacks-and-queues).

### Default type arguments

Put a default after a type parameter when there is a useful common case. A result can carry a text error by default and still let a caller choose a numeric error code.

```blast
enum Reply<T, E = text>
  ok(value: T)
  failed(reason: E)
end

const saved: Reply<int> = .ok(value: 42)
const busy = Reply<int>.failed(reason: "busy")
const retry = Reply<int, int>.failed(reason: 503)

printJSON([saved, busy])
printJSON(retry)
```

`Reply<int>` and `Reply<int, text>` name the same type. Without a type list, Blast uses the values and the expected result before filling in missing types. If you write a prefix such as `Reply<int>`, omitted types take their defaults. A declaration with defaults for every parameter can also appear as a plain type name.

Records, enums, functions and methods accept defaults. Required parameters come first. A default can refer to earlier parameters, as in `Entry<T, U = T[]>`. It must satisfy its constraint, and the body must still work with every allowed choice. See the [tests](../tests/compiler/type-defaults.blast) and the [HTTP request methods](APPS.md#handle-a-request) for examples with callbacks and JSON.

### Generic methods

A method can introduce a type of its own. This reading keeps its original number while the last call produces a new reading with a text label.

```blast
type Reading<T>
  value: T

  func map<U>(change: (T) => U): Reading<U>
    return Reading(value: change(this.value))
  end
end

const sample = Reading(value: 21)
const label = sample.map { |n| n * 2 }.map { |n| text(n) + " ms" }

print(label.value)
print(sample.value)
```

This prints `42 ms` and `21`. In `map<U>`, the reading supplies `T` and the block supplies `U`. You can also choose the output explicitly with `sample.map<text> { |n| text(n) }`. A member, index or operator after a trailing block acts on the result of the call.

Record and enum methods can use the same constraints, defaults and named arguments as functions. A method cannot redeclare a [type parameter of its receiver](../tests/ui/generics/method-shadow.blast). See [generic methods](../tests/compiler/methods.blast) for a writable receiver, a case with data and a method on a plain record.

### Require a method

An `interface` lists the methods a generic function needs. Here each item knows how to calculate its own price. The subtotal only needs the result.

```blast
interface Priced
  func price(): decimal
end

func subtotal<T: Priced>(items: T[]): decimal
  return items.reduce(0.0) { |amount, item| amount + item.price() }
end

type Ticket
  seats: int

  func price(): decimal
    return this.seats * 12.50
  end
end

print(subtotal([Ticket(seats: 2), Ticket(seats: 1)]))
```

This prints `37.5`. Any record or enum with a public `price()` returning `decimal` works. You can add the interface in the caller's module without editing the types that satisfy it. Each call chooses a concrete `T`, so a single list still has one item type.

Use a constraint like `T: Priced` on a function, method, record or enum. The compiler checks the body even if nobody calls it. An interface describes what a type must supply. Use the concrete type or a constrained parameter for a stored value.

Match the argument names, argument types, result and `mut` markers exactly. Named arguments then work with every implementation. Declare only the signature in the interface. An implementation can give a parameter a default, but a call through the constraint supplies every argument.

See the [interface declarations](../tests/compiler/contract.blast) and [their callers](../tests/compiler/interfaces.blast) for predicate methods, a writable receiver, generic records and a cursor. Compare a [missing method](../tests/ui/interfaces/missing.blast) with a [different return type](../tests/ui/interfaces/result.blast).

### Infer an item type from a method

An interface can relate two types. Here `S` supplies a reader and `T` is the item that its `next()` method can return.

```blast
interface Source<T>
  mut func next(): T?
end

type RangeReader
  value: int

  mut func next(): int?
    if this.value === 0
      return nil
    end

    this.value -= 1

    return this.value
  end
end

func first<T, S: Source<T>>(items: S): T?
  for item of items
    return item
  end

  return nil
end

const count = first(RangeReader(value: 10))

print(count ?? -1)
```

This prints `9`. The compiler matches `RangeReader.next(): int?` to `Source<T>.next(): T?`, so `count` has type `int?`. Calling `first` with a text reader gives a `text?`. The same inference works for a method's input, such as `mut func write(item: T)` in a sink.

`<T, S: Source<T>>` and `<S: Source<T>, T>` both let Blast infer `T` from the reader. Explicit type arguments follow the written order. Defaults can only use earlier parameters. A constraint can also mention the parameter it describes. For example, `T: Merge<T>` can require a method that takes and returns the same concrete type. Put type parameters on the interface itself. They can have constraints and defaults, just like record parameters.

The [stream and sink example](../tests/compiler/bound.blast) connects a reader and writer that must agree on their item type. Its [tests](../tests/compiler/method-types.blast) also cover a filter, a table with a generic key, and a method that takes a block.

### Generic arithmetic

Use `T: Number` when one calculation works on `int`, [`BigInt`](../library/README.md#large-integers), `decimal` or `float`. This dot product keeps the type of its inputs. For two empty lists, `sum` produces zero of that type.

```blast
func dot<T: Number>(left: T[], right: T[]): T
  if left.length !== right.length
    throw "Lengths differ"
  end

  return left.sum { |value, i| value * right[i] }
end

print(dot([1, 2, 3], [4, 5, 6]))
print(dot([1.5, 2.0], [0.5, 0.25]))
print(dot([3f, -1f], [0.25f, 1f]))
```

This prints `32`, `1.25` and `-0.25`. Both lists must have the same element type. Within the generic function, `+`, `-`, `*` and `%` on two values of type `T` produce another `T`. You can compare the values, ask `value.zero?`, `value.positive?` and `value.negative?`, and pass them to `Ordered` and `JSONData` parameters.

Dividing two `int` values produces a decimal. For large integers, `a.divide(b)` gives a quotient and remainder. Use `float(a) / float(b)` for a floating result. An integer that would lose precision in this conversion raises `BLAST_INEXACT`. Converting an existing float keeps its value. Units have their own arithmetic because multiplying two lengths produces an area. See the [numeric tests](../tests/compiler/number-parameters.blast) and the [rejected examples](../tests/ui/numbers/bound-units.blast).

[`Complex`](../library/README.md#complex-numbers) supports arithmetic with another `Complex` or a `float`. The `Number` bound also requires an ordering, so a complex value cannot satisfy it. To order points by distance from zero, use `points.sortBy { |point| point.magnitude() }`.

### Ordered values

Use `T: Ordered` when a generic function or method needs to compare values with `<`, `<=`, `>` or `>=`.

```blast
func earlier<T: Ordered>(a: T, b: T): T
  return a < b ? a : b
end

print(earlier(1.s, 750.ms))
print(earlier("tea", "coffee"))
print(["Tea", "coffee", "water"].minBy { |name| name.lowerASCII() } ?? "empty")
```

This prints `0.75 s`, `coffee` and `coffee`. The two arguments must have the same type. Use integers, [large integers](../library/README.md#large-integers), floats, decimals, quantities or text. An optional needs an explicit decision about missing values. For example, `prices.compact.min` ignores them. For records, choose a key with `minBy` or `maxBy`. Equal keys keep the first item.

Text comparisons use [Unicode scalar order](https://www.rfc-editor.org/rfc/rfc3629#section-1). The shorter of two otherwise identical prefixes comes first. Case, combining marks and embedded zero bytes count. The result is independent of the machine's locale. See the [ordering tests](../tests/compiler/ordering.blast) for examples.

### Table keys

Use `K: Key` for a table that can be indexed by either `int` or `text`. Blast infers one key type per call.

```blast
func counts<K: Key>(items: K[]): int[by K]
  let result: int[by K] = []

  for item of items
    mut result.setAt(item, result.getOr(item, 0) + 1)
  end

  return result
end

printJSON(counts(["tea", "coffee", "tea"]))
printJSON(counts([5, -2, 5]))
```

This prints `{"tea":2,"coffee":1}` and `{"5":2,"-2":1}`. The second table still uses integers for lookup. Its keys become strings in a JSON object.

Both key types support ordering and JSON. A function with `T: Ordered` accepts more types, including floats, so it needs `T: Key` if it builds a table keyed by `T`. See the [key tests](../tests/compiler/keys.blast) for nested tables and the [set guide](../library/README.md#sets) for distinct values.

### Generic record updates

Use `T: JSONRecord` when a function needs a record with public fields that it can read and write as JSON. The result of [a partial update](FILES.md#apply-a-partial-update) keeps the type of the original record.

```blast
import "std:json" { parseJSON }

type Settings
  theme: text
  muted: bool
end

func update<T: JSONRecord>(current: T, input: JSON): T
  return input.applyTo(current)
end

const settings = Settings(theme: "green", muted: true)
const result = update(settings, parseJSON(`{"muted":false}`))

printJSON(result)
```

This prints `{"theme":"green","muted":false}`. Records can contain lists, tables, enums and optional fields. The outer value must be a present record. You can also pass it to a function that accepts `T: JSONData`. Use that broader constraint for a reader or writer that accepts scalars or collections too.

`JSONRecord` is now a built-in constraint. If your code declared an interface with that name, rename the interface and its uses. See the [generic update tests](../tests/compiler/decoding.blast) and the [error for an optional record](../tests/ui/json-record/optional.blast).

## Enums and match

An enum names the possible values of a type. The case `Payment.paid` is distinct from the text `"paid"` and from a case on any other enum.

```blast
enum Payment
  pending
  paid
  refunded
end

func nextStep(state: Payment?): text
  return match state
    pending => "wait"
    paid => "ship"
    refunded => "cancel"
    nil => "review"
  end
end

for input of ["paid", "refunded", "other"]
  const state = Payment.parse(input)
  const action = nextStep(state)

  printJSON({input, state, action})
end
```

Run [the payment example](../examples/payment.blast). Its last line is `{"input":"other","state":null,"action":"review"}`. Parsing compares the exact case name. An unfamiliar spelling returns `nil`. Use `Payment.values()` to get a list in declaration order. Assign a default to a field with `state: Payment = Payment.pending`.

`match` evaluates its subject once and runs only the selected expression. Cover every case, including `nil` for an optional subject. Group cases that share a result with a comma, as in `pending, refunded => false`. Every arm must agree on a result type. Including `nil` as a result makes that type optional. Adding a case produces a [compile error](../tests/ui/enums/unhandled.blast) at each incomplete decision.

An empty `[]` can take its type from an earlier or later arm. Here the open shop establishes a table of integers keyed by text.

```blast
for state of ["sold", "open", "closed"]
  const stock = match state
    "sold" => []
    "open" => ["tea": 4, "rice": 9]
    _ => nil
  end

  printJSON(stock)
end
```

This prints `{}`, `{"tea":4,"rice":9}` and `null`. A sold-out shop still has a table. A closed shop has no stock report. The same rule works in `if` and `? :`. When [no arm supplies a type](../tests/ui/patterns/untyped-empty.blast), give the result an annotation such as `text[]` or `int[by text]`. Direct [JSON output](../tests/compiler/json.blast) uses an array for an otherwise untyped `[]`.

### Taking a value

A result arm can start with a mutating call. Here the first call takes the job and resets it to `waiting`. The second finds no work.

```blast
enum State
  waiting
  pending(label: text)
end

func claim(mut job: State, label: text): text
  job = State.waiting

  return label
end

func take(mut job: State): text?
  return match job
    pending(label) => claim(mut job, label)
    waiting => nil
  end
end

let current = State.pending(label: "review")

const first = take(mut current)
const second = take(mut current)

printJSON([first, second])
```

This prints `["review",null]`. Pattern names keep [the original values](../tests/compiler/variants.blast) even when the chosen arm replaces their owner. Keep the [subject](../tests/ui/borrow/match-subject.blast) and [guards](../tests/ui/borrow/action-decision.blast) read-only. Save the result first if the edit can change the [assignment destination](../tests/ui/borrow/match-outer.blast).

### Choosing an action

A standalone `match` chooses one action. An arm can assign a value, update a collection or call a function that returns `void`.

```blast
let counts: int[by text] = []

for word of ["tea", "rice", "tea"]
  match counts.has?(word)
    true => counts[word] += 1
    false => mut counts.setAt(word, 1)
  end
end

printJSON(counts)
```

This prints `{"tea":2,"rice":1}`. Only the selected arm runs. You can pass a writable argument such as `save(mut total)` here. Keep the [guard read-only](../tests/ui/borrow/action-decision.blast). A match that computes a value [cannot use an assignment as its result](../tests/ui/patterns/action-value.blast).

An arm can also run another action match, throw, or leave the current function or loop.

```blast
func show(names: text?[])
  for name of names
    match name
      nil => return
      "" => continue
      "done" => break
      _ => print(name)
    end
  end

  print("complete")
end

show(["", "Ada", "done", "Lin"])
show([nil, "Sam"])
```

The first call skips the empty name, prints `Ada`, leaves the loop at `"done"` and prints `complete`. The second call returns at `nil` without printing anything. You can also write `return name` in a function that returns text. A `finally` clause runs when the selected action leaves its `try` block.

Only arms that reach the next statement affect what you know there. After `nil => return`, you can use the value directly if all remaining paths establish its presence. A [guard that may fail](../tests/ui/presence/match-guarded.blast) can leave a missing value in play.

A [match used as an argument](../tests/ui/patterns/action-argument.blast) needs a value. Keep [actions and values separate](../tests/ui/patterns/action-with-value.blast). See the [control flow tests](../tests/compiler/actions.blast) for nested cases, callbacks, iteration blocks and error handling.

### Short case names

Use a leading dot when the surrounding code already supplies the enum type.

```blast
enum Payment
  pending
  paid
end

func title(status: Payment = .pending): text
  return status === .paid ? "Ready" : "Waiting"
end

printJSON([title(), title(.paid)])
```

This prints `["Waiting","Ready"]`. Here the parameter type supplies the case for the default and the call. The comparison gets its type from `status`. A typed binding, assignment, field, return type or earlier result in a list, conditional or match can also supply the type.

When there is [no expected enum](../tests/ui/enums/no-type.blast), write `Payment.paid`. A leading dot always constructs a case. Keep the type name on `Payment.parse(input)` and `Payment.values()`. In a match pattern, write just `paid`. See [the case tests](../tests/compiler/case-names.blast) for imports, optional values and two enums with the same case name.

### Matching ordinary values

Use `match` on integers, text and Booleans, including optional values. Put specific cases first. The first matching arm whose condition succeeds supplies the result.

```blast
func response(code: int?): text
  return match code
    nil => "offline"
    200..<300 => "success"
    404, 410 => "missing"
    400..499 => "client error"
    _ => text(code)
  end
end

printJSON([response(nil), response(204), response(404), response(429), response(503)])
```

This prints `["offline","success","missing","client error","503"]`. The upper bound in `200..<300` is excluded. Both ends of `400..499` are included. After `nil` is handled, `code` is an integer in the remaining arms. A guard like `nil if retrying` can fail, so a later arm still needs to handle `nil`.

Use `_` alone to cover the remaining values, including an unhandled `nil`. A text match needs that fallback because quoted strings only cover exact values. For a Boolean, covering `true` and `false` suffices. For integers, the compiler checks for gaps across the full signed 64-bit range. A [completely covered arm](../tests/ui/patterns/all.blast) is an error. See [more examples](../tests/compiler/patterns.blast) for negative ranges, guards and optional results.

Keep spelling out each case of an enum. Adding a case then points to every decision that needs review.

### Matching records

Use braces to select [record fields](#check-a-record-before-binding-fields). A name after a colon renames the field. A literal or an integer range tests it. A bare name binds that field, so `{ body }` is short for `{ body: body }`.

```blast
type Reply
  code: int?
  body: text
  cached: bool
end

func show(reply: Reply?): text
  return match reply
    { code: 200..<300, cached: true, body } if !body.blank? => "cache " + body
    { code: 200..<300, body } => text(reply.code) + " " + body
    { code: nil } => "waiting"
    { body: message } => message
    nil => "offline"
  end
end

const reply = Reply(code: 201, body: "ready", cached: true)

print(show(reply))
print(show(reply.with(cached: false)))
print(show(reply.with(code: nil)))
print(show(reply.with(code: 504, body: "timeout")))
print(show(nil))
```

This prints `cache ready`, `201 ready`, `waiting`, `timeout` and `offline`. The first arm checks two fields before testing the bound text. If the guard fails, the second arm can still use the same reply.

Each record pattern needs its own arm. A pattern with only names on required paths, like `{ body: message }`, handles every present record. An optional record also needs an arm for `nil`. You can use `_` to cover everything left, including `nil`. Blast rejects an [unreachable pattern](../tests/ui/record-match/covered.blast) and asks for a fallback when all arms have tests or guards. See [more record matches](../tests/compiler/record-match.blast) for actions, closures and records created in the match itself.

### Matching lists

Use [list patterns](#bind-list-items) to choose a result by length and by value. Write the values you expect and name the items you need.

```blast
func route(parts: text[]?): text
  return match parts
    nil => "offline"
    [] => "home"
    [page] => page
    ["docs", ...pages] => pages.join(".")
    [first, ..._, last] => first + "/" + last
  end
end

print(route(["docs", "io", "files"]))
print(route(["shop", "shoes", "blue"]))
```

This prints `io.files` and `shop/blue`. The first three arms handle a missing list, an empty list and a single item. The fourth arm handles paths that start with `"docs"`. The last arm handles other paths with at least two parts. Use `..._` to skip the middle without building another list.

An item can match text, a Boolean, an integer, an integer range such as `-2..<5` or `nil` for an optional item. Each value must fit the list's item type. Blast checks the length and all these values before it binds names or builds a list for the rest. A guard can then read the names.

```blast
for parts of [["set", "color", "blue"], ["set", "", "red"], ["get", "size"]]
  if const ["set", key, value] = parts when !key.blank?
    printJSON({key, value})
  end
end
```

This prints `{"key":"color","value":"blue"}`. A missing item, a different command or a blank key skips the body. You can also use [these tests](../tests/compiler/list-literals.blast) in an `if` expression or a `while` binding. Use a [record pattern](../tests/compiler/list-fields.blast) at any fixed position to read fields from that item.

```blast
type Task
  title: text
  done: bool
end

func next(tasks: Task[]): text
  return match tasks
    [] => "empty"
    [{ title, done: false }, ..._] => title
    _ => "already done"
  end
end

const tasks = [Task(title: "Pack", done: false), Task(title: "Ship", done: false)]
const [{ title: first }, { title: last }] = tasks

print(next(tasks))
print(first + " then " + last)
```

This prints `Pack` and `Pack then Ship`. The second arm checks only the first task. A field pattern on an optional item skips `nil`. Use `[nil, ..._]` to handle a missing first task separately. A plain declaration can bind and rename fields on a required item. Use `match`, `if const` or `while const` when a field test or a missing record can change the outcome.

A [list can sit inside a field or another list](../tests/compiler/nested-lists.blast). Match the shape of a reply in one place. An absent list, an empty list and a first item that passes a test can each have their own result.

```blast
type Task
  title: text
  done: bool
end

type Page
  tasks: Task[]?
end

func summary(page: Page): text
  return match page
    { tasks: nil } => "Not loaded"
    { tasks: [] } => "All clear"
    { tasks: [{ title, done: false }, ...rest] } => title + " and " + text(rest.length) + " more"
    _ => "First task done"
  end
end

const tasks = [Task(title: "Pack", done: false), Task(title: "Ship", done: false)]

print(summary(Page(tasks)))
print(summary(Page(tasks: [])))
print(summary(Page()))
```

This prints `Pack and 1 more`, `All clear` and `Not loaded`. Each pair of brackets checks its own length and can have one `...` binding. For example, `const [[x, y], ...others] = points` requires a first point with exactly two coordinates. A missing point or a third coordinate raises `BLAST_LENGTH`. Use `if const` for shapes that may differ or when a list can be `nil`.

Give each pattern its own arm. The names are [local to that arm](../tests/compiler/list-patterns.blast) and read-only. To cover a length in a `match`, include an unguarded pattern for it without value tests, or use `_` for a fallback. Blast reports the [first missing length](../tests/ui/list-patterns/gap.blast) and rejects a pattern already covered by a broader unguarded arm such as [an earlier suffix check](../tests/ui/list-literals/covered-suffix.blast).

### Cases with data

A missing price and a missing product can mean different things. In [this lookup](../examples/lookup.blast), `found` carries the price, which can itself be `nil`. There is no price to read on `missing`.

```blast
enum Lookup<T>
  missing
  found(value: T)
end

func lookup<T>(table: T[by text], key: text): Lookup<T>
  if table.has?(key)
    return .found(value: table[key])
  end

  return .missing
end

const prices: decimal?[by text] = ["tea": 4.50, "coffee": nil, "water": 0.00]

for name of ["tea", "coffee", "water", "cocoa"]
  const status = match lookup(prices, name)
    found(value) if value.present? => text(value)
    found => "price pending"
    missing => "unknown item"
  end

  printJSON({name, status})
end
```

The statuses are `"4.5"`, `"price pending"`, `"0"` and `"unknown item"`. The return type `Lookup<T>` tells Blast what `.missing` means. Without that context, write `Lookup<decimal?>.missing`.

The `if` after a pattern is a **guard**. Blast tests the case first, binds its fields, then checks the guard. The first matching arm with a true guard wins. A false guard continues to the next arm. A thrown error leaves the match. In this example the first arm can use `value` as a decimal, including zero. The second arm handles a product with no price.

A guard must produce a `bool`. Always include an unguarded arm for each case, even if earlier conditions seem to cover every input. You can group cases before a guard, as in `missing, paused if !online => "offline"`. [These tests](../tests/compiler/guards.blast) show how guards work with optional fields, nested matches and errors.

Use the same named fields as a record. A case declared as `moved(x: int, y: int)` accepts `Event.moved(y: 3, x: 7)`. With locals named `x` and `y`, write `Event.moved(x, y)`. Omitted optional fields default to `nil`. After declaring `Event`, a record field can use a default such as `start: Event = .moved(x: 0, y: 0)`.

In a match, `moved(y, x)` binds both fields by name. Use `moved(x: left)` to bind just `x` as `left`. The names are read-only and local to that arm. Use `moved` alone to ignore its data. Group cases only when the arm needs no bindings. An arm can throw a message or an `Error`. At least one arm must produce a value.

To select a case by its contents, put a literal or an integer range after the field name. Here `code: 200..<300` accepts a successful reply, `cached: true` checks where it came from and `body` gives the arm a local name for the text.

```blast
enum Reply
  data(code: int, body: text, cached: bool, note: text?)
  offline
end

func show(reply: Reply?): text
  return match reply
    data(code: 200..<300, cached: true, body) => "cache " + body
    data(code: 200..<300, body) => body
    data(code: 404, note: nil) => "missing"
    data(note) => note ?? "failed"
    offline, nil => "offline"
  end
end

func available?(reply: Reply?)
  if const .data(code: 200, body, cached: false) = reply when !body.blank?
    return true
  end

  return false
end

const fresh = Reply.data(code: 201, body: "created", cached: false)
const saved = Reply.data(code: 200, body: "hello", cached: true)
const missing = Reply.data(code: 404, body: "", cached: false)

print(show(fresh))
print(show(saved))
print(show(missing))
print(show(nil))
print(available?(saved))
```

This prints `created`, `cache hello`, `missing`, `offline` and `false`. A field test accepts text, integers, booleans and `nil` for an optional field. A present value must match the field type. A missing value matches only `nil`. A test like `code: 404` introduces no local named `code`.

Blast checks all the named fields before binding values and running a guard. If any test fails, the next arm gets a turn. Keep a general arm like `data(note)` after the narrower ones. A broader unguarded arm placed first would make the narrower arm unreachable. The same field tests work in [conditional and loop bindings](../tests/compiler/case-values.blast).

Methods follow the last case in the enum. See [generic methods, snapshots and error recovery](../tests/compiler/variants.blast). Equality compares the case and its fields. `text(event)` shows the case name. JSON writes a case with fields as `{"moved":{"x":7,"y":3}}` and a case without fields as its name. `parse` and `values` are available when every case has no fields. See [plain enums](../tests/compiler/enums.blast) for examples. The [bounded profile](BOUNDED.md) accepts scalar functions only.

### Binding one case

Use `if const` to act on one case and `while const` to keep going while that case matches. A leading dot distinguishes the pattern from an [optional binding](#collections-and-missing-values). Here the queue holds raw readings and a marker between batches.

```blast
import "std:async" { attempt }
import "std:collections" { queue }

enum Reading
  sample(raw: text)
  pause
end

let inputs = queue([
  Reading.sample(raw: "8"),
  Reading.sample(raw: "?"),
  Reading.sample(raw: "5"),
  Reading.pause,
  Reading.sample(raw: "12")
])

let total = 0

while const .sample(raw) = mut inputs.dequeue()
  if const .success(value: count) = attempt { int(raw) }
    total += count
  end
end

print(total)
printJSON(inputs.peek())
```

The loop adds 8 and 5, ignores the failed conversion and consumes `pause`. It prints `13` and `{"sample":{"raw":"12"}}`. Each check evaluates the input once. A different case or `nil` ends the loop. A matching case with a `nil` field still enters the body.

Bind only the fields you need, rename a field with `value: count` or omit the parentheses to ignore all fields. The names are local to the selected branch. Use `if let` or `while let` for [writable copies](../tests/compiler/case-bindings.blast). Use `match` when every case needs a decision.

## Recursive values

A folder can contain folders. An empty list gives the tree a place to stop.

```blast
type Folder
  name: text
  children: Folder[] = []
end

func count(folder: Folder): int
  let total = 1

  for child of folder.children
    total += count(child)
  end

  return total
end

let root = Folder(name: "app", children: [Folder(name: "src")])

const saved = root

mut root.children.push(Folder(name: "tests"))

print(count(saved))
print(count(root))
```

This prints `2` and then `3`. Even `mut root.children.push(root)` would insert a snapshot of the previous root. Changes to the parent cannot turn that snapshot into a reference back to itself.

A chain can stop at `next: Link?`. An enum can stop at any case whose fields can all be constructed. A [required cycle](../tests/ui/records/cyclic-layout.blast) and an [enum with no terminating case](../tests/ui/variants/cyclic-case.blast) both produce `BLAST_LAYOUT`. The same rule applies across types and after substituting type parameters.

Recursive functions and generated JSON writers share the 256-call limit. Use a loop with a [stack](../library/README.md#stacks-and-queues) when the input can grow beyond it. The [recursive tests](../tests/compiler/recursive.blast) cover typed JSON, expression trees, shared children and parallel edits.

## Collections and missing values

Use `...` inside a list to insert the items of another list. This works at either end and between values. You can use it more than once.

```blast
const path = ["app", "lib", "io", "read"]
const [root, ...dirs, file] = path
const moved = [root, "src", ...dirs, file]

printJSON({moved, lookup: ["find", ...dirs, "name", file]})
```

This prints `{"moved":["app","src","lib","io","read"],"lookup":["find","lib","io","name","read"]}`. In the [binding](#bind-list-items), `...dirs` collects the middle items. In the new lists it inserts them in order. An empty list adds nothing.

Blast reads each expression once from left to right. Spreading removes one level of nesting. For a typed list, the item types must agree. Use `...(parts ?? [])` when a missing list should add nothing. For a table, choose `...rows.keys()` or `...rows.values()`. JSON arrays can mix types.

A single `[...parts]` shares its storage until a write. Combining values and lists [allocates one result](../tests/compiler/list-spread.blast). A spread in a module constant can expand up to 65,536 items including earlier items in that list. Build larger lists in a function.

Use `+` to combine two lists in order. Use `+=` to extend a mutable list. The element types must match. Earlier values keep their contents even when you append a list to itself.

```blast
const morning = ["Ana", "Lee"]
const evening = ["Sam"]

let team = morning + evening

const saved = team

team += ["Jo"]

printJSON({saved, team})
```

This prints `{"saved":["Ana","Lee","Sam"],"team":["Ana","Lee","Sam","Jo"]}`. An empty `[]` takes its type from the other list. Give two empty lists a result type, as in `const ids: int[] = [] + []`. Use `mut team.push(name)` for one item. A table needs an explicit choice about duplicate keys. Use `setAt` to replace a value.

```blast
let stock: int[by text] = ["tea": 4, "coffee": 0]

mut stock.setAt("cocoa", 2)

const soldOut = stock.select { |count| count === 0 }
const coffee = stock.get("coffee") ?? 10
const water = stock.get("water") ?? 10

printJSON({soldOut, coffee, water})
```

A table has `text` or `int` keys and preserves insertion order. This program prints `{"soldOut":{"coffee":0},"coffee":0,"water":10}`. `stock.has?("coffee")` checks for an entry. `stock.get("water")` returns an optional. `stock.getOr("water", 10)` supplies a fallback without changing the table.

Use `mut stock.setAt("cocoa", 2)` to insert or replace. Both `stock["cocoa"]` and `stock["cocoa"] = 3` require an existing entry. A [missing key](../tests/compiler/collections.blast) raises `BLAST_KEY` and leaves the table unchanged.

Use `add` to keep the first value for each key. Like [a set](../tests/compiler/sets.blast), a table tells you whether `add` or `remove` changed its keys.

```blast
let owners: text[by int] = []

for name of ["Ada", "Grace"]
  if mut owners.add(42, name)
    print(name)
  end
end

const released = mut owners.remove(42)
const again = mut owners.remove(42)

printJSON([released, again])
```

This prints `Ada` and `[true,false]`. An existing key keeps its position and its value, even when the value is `nil`. Blast evaluates both arguments before checking the key. Removing a key and adding it again puts it last.

A matrix can be a list of rows. A table of rows uses the same type followed by a key. In this example, `before` keeps the original values after the edit.

```blast
let sheets: int[][][by text] = ["stock": [[2, 1], [4, 6]]]

const before = sheets

sheets["stock"][0][1] += 3

const totals = sheets["stock"].map { |row| row.sum }

printJSON({before, totals})
```

This prints `{"before":{"stock":[[2,1],[4,6]]},"totals":[6,10]}`. Indexed writes require an existing position. Use `mut rows.push(row)` to append or `mut sheets.setAt(name, rows)` to add a key. Two mutable arguments from the same container need provably separate positions. The checker accepts different literal indexes and rejects [indexes that might coincide](../tests/ui/borrow/indexed-alias.blast). Collection types have a nesting limit of 64. See [nested collections](../tests/compiler/nested.blast) for parallel updates, optional rows and empty cells.

Look up `?` offline with `./blast help '?'`. The question mark in `invoice.paid?` belongs to a method name. In a type, it marks what can be missing. Run `./blast help 'text?[]'` to compare a list with a missing item and a missing list.

A `T?` contains a value of type `T` or `nil`. Use `?.` to continue only when a value exists and `??` to evaluate a fallback only when it is missing. Use `prices.first ?? throw "No prices"` when a missing value should stop the operation. Zero, empty text and `false` are all present values. `text?[]` is a list of optional strings. `text[]?` is an optional list.

The fallback can be optional too. Keep the absence until the point where you actually need a value.

```blast
func contact(personal: text?, office: text?): text?
  return personal ?? office
end

printJSON([contact("", "desk"), contact(nil, "desk"), contact(nil, nil)])
print(contact(nil, nil) ?? "unlisted")
```

This prints `["","desk",null]` and `unlisted`. The result of `personal ?? office` is still `text?` when both inputs are optional. A final text value makes `(personal ?? office) ?? "unlisted"` a `text`. Each fallback runs only if all preceding values are missing. See the [queue and ownership tests](../tests/compiler/lazy-edits.blast).

A missing value can also end a function or skip a row. Put the exit at the end of a standalone `const` or `let` statement.

```blast
func total(rows: text[]?): int
  const readings = rows ?? return 0

  let sum = 0

  for row of readings
    const n = int.parse(row) ?? continue

    sum += n
  end

  return sum
end

print(total(["2", "n/a", "0", "3"]))
print(total(nil))
```

This prints `5` and `0`. Use `?? break` to stop at the first missing value. In a block, `?? return` leaves that invocation of the block. An enclosing `finally` still runs. The same rule applies when [binding several names](../tests/compiler/lazy-edits.blast), as in `const { title } = tasks.first ?? return nil`.

Keep the exit outside a [call argument](../tests/ui/fallback/arg-return.blast) or a larger expression. Bind the value first, then use it in the call.

One `?.` covers the required fields, indexes and calls that follow it. In the [time-trial view](../examples/workspace/apps/time-trial/src/view.blast), the lap can be missing. Every recorded lap has a run and every run has a course.

```blast
type Run
  course: text
  times: int[]
end

type Lap
  run: Run
  prior: Run?
end

func show(lap: Lap?)
  print(lap?.run.course ?? "practice")
  print(lap?.run.times[0] ?? 0)
  print(lap?.prior?.course ?? "first lap")
end

show(nil)
```

This prints `practice`, `0` and `first lap`. A missing lap skips the index expression and any arguments or blocks inside the path. With a lap present, the normal bounds and error checks apply. Use `lap?.run.times.get(0)` if the list can be empty.

The field `prior` can itself be missing, so it needs its own `?.`. Parentheses end the path. In `(lap?.run)?.course` the grouped value is an optional run. The longer `lap?.run?.course` also works. Use `lap?.run.course.present?` for a Boolean result even when the lap is missing. See the [path tests](../tests/compiler/optional-paths.blast).

Use `?.[index]` when the collection itself is optional and `?.(args)` when a function might be missing.

```blast
func show(scores: int[]?, announce: ((int) => void)?)
  if const first = scores?.[0]
    announce?.(first)
  end
end

show([0, 2], { |score| print(score) })
show(nil, { |score| print(score) })
show([4], nil)
```

Only the first call prints a line, `0`. A missing list skips the index expression. A present but empty list raises `BLAST_INDEX`. Use `scores?.get(0)` to accept either situation. A missing callback skips its arguments. A call that returns a value can supply a fallback with `adjust?.(score) ?? score`. A call returning `void` can stand on its own.

Use `??=` to save a default in a writable optional. The right side runs only if the current value is `nil`.

```blast
type Settings
  retries: int?
  label: text?
end

let settings = Settings(retries: 0, label: nil)

settings.retries ??= 3
settings.label ??= "Local"

printJSON(settings)
```

This prints `{"retries":0,"label":"Local"}`. You can fill a local, field or existing collection entry. Blast evaluates each index once. A missing key or invalid position fails before the fallback runs. A present value skips the write and leaves shared storage alone. The right side can itself be optional, so a missing fallback can leave the destination `nil`. See the [assignment tests](../tests/compiler/fill.blast).

Use `.nil?` and `.present?` on an optional to ask whether it is missing or holds a value. They mean `=== nil` and `!== nil`. The values `false`, `0`, `""` and `" "` are all present. Use `blank?` on text to check for an empty string or whitespace, or [parse a date](CALENDAR.md#work-with-dates) before storing it in a `Date?` field.

Check a local once. When a missing value returns early, the rest of the function sees the payload until something can replace it.

You can also compare an optional directly with a value of its underlying type. A missing value is unequal to every present value, including zero, `false` and empty text.

```blast
func invitation(code: text?): text
  if code === "vip" || code === "guest"
    return code.upperASCII()
  end

  return "CHECK IN"
end

printJSON([invitation("vip"), invitation("guest"), invitation(nil)])
```

This prints `["VIP","GUEST","CHECK IN"]`. Both ways into the branch prove that `code` holds text. Either operand can be optional. If both are optional, two missing values compare equal, so a match alone proves nothing about presence. A test like [`count !== 0`](../tests/ui/presence/inequality.blast) can also succeed for a missing value. See the [comparison tests](../tests/compiler/comparisons.blast).

```blast
func firstPrice(prices: int[]): text
  const price = prices.first

  if price.nil?
    return "unlisted"
  end

  return price === 0 ? "free" : text(price)
end

print(firstPrice([]))
print(firstPrice([0]))
print(firstPrice([42]))
```

This prints `unlisted`, `free` and `42`. In `price.present? && price > 0` the right side runs only for a present price. A check carries past a branch only when every path to that point proves the value exists. The [presence tests](../tests/compiler/presence.blast) exercise the same rules with records and Boolean values.

An empty check on an immutable list or text also tells Blast when `.first` and `.last` exist. In this example the empty case has already returned, so both reads yield integers.

```blast
func elapsed(times: int[]): int
  if times.empty?
    return 0
  end

  return times.last - times.first
end

printJSON([elapsed([]), elapsed([7]), elapsed([2, 5, 13])])
```

This prints `[0,0,11]`. The same rule works for a field on an immutable record and for the right side of `!word.empty? && word.first === word.last`. An `int?[]` can still contain `nil` at either end. For a mutable list, bind a `const` snapshot before the check or use an optional read. The [endpoint tests](../tests/compiler/nonempty.blast) cover these cases.

A concrete default lets you use a local directly. Here the first calculation keeps the supplied zero and the second uses the default.

```blast
func attempts(configured: int?): int
  let retries = configured

  retries ??= 3

  return retries + 1
end

print(attempts(0))
print(attempts(nil))
```

This prints `1` and `4`. A possibly missing assignment or passing the optional itself as a `mut` argument requires a new check. A loop that can replace the value needs its own check on each iteration. Changes to the entries of a list or table leave the container present. For a field, bind the value to a local before checking it. See [changing optionals](TYPES.md#changing-optionals).

Use a conditional binding to check a result and give the present value a name. `if const` binds a read-only value. `if let` binds a writable copy. The name is local to the successful branch. Use `while` to check a fresh result on each iteration.

```blast
import "std:collections" { queue }

let pending = queue([0, 1, 2])

if const first = pending.peek()
  print(`First up is ${first}`)
end

while let next = mut pending.dequeue()
  print(next)
end
```

The loop prints 0, 1 and 2. Removing the first item returns a present zero. Removing an item from the empty queue returns `nil` and ends the loop. See the [conditional binding tests](../tests/compiler/conditional.blast) for early exits and errors.

```blast
const scores = [73, 75, 77]
const finalists = scores.select { |score| score >= 75 }
const first = finalists.first ?? 0
const perfect = scores.find { |score| score === 100 }

printJSON({first, perfect, total: finalists.sum})
```

The output is `{"first":75,"perfect":null,"total":152}`. The writer quotes and escapes names and values, emits numbers and Booleans directly, and maps `nil` to JSON `null`. Use `toJSON` to get serialized text and `JSON(value)` to keep a structured value.

For structured logs, pass an event name and scalar locals. A colon gives a field a different name. Mark sensitive values with `secret` to emit `"[redacted]"`. Logging preserves numbers, Booleans and missing values as JSON values.

```blast
const order = 21
const total = 12.50
const customer = "sample"

log.info("order.paid", order, total, name: secret(customer))
```

Read a property directly, as in `items.length`, `items.empty?` or `prices.select { |price| price > 0 }.length`. Use parentheses for a method call such as `items.get(0)`. A [stack](../library/collections.blast) defines a method called `length`, so write `stack.length()`. If you type `[1, 2].length()`, the checker can offer to remove the parentheses after checking the corrected program.

| Operation | Result |
|---|---|
| `items.get(i)`, `items[i]` | Read a list, range, text or bytes at one index. A missing position gives `nil` with `get` or raises `BLAST_INDEX` with brackets. |
| `items.get(1..3)`, `items[1..<4]` | Take a [slice](#slices) of the same type. Both examples select positions 1, 2 and 3. |
| `items.first`, `items.last` | Optional first or last value for a list, range or text. |
| `items.take(n)`, `items.drop(n)` | Keep or skip the first `n` items. The count can exceed the number of available items. |
| `items.find { \|x\| test(x) }` | First match, or `nil`. |
| `items.findLast { \|x\| test(x) }` | Last matching value in a list, range or table, or `nil`. |
| `items.findLastIndex { \|x\| test(x) }`, `table.findLastKey { \|x\| test(x) }` | Original position or key of the last match, or `nil`. |
| `items.indexOf(value)`, `items.findIndex { \|x\| test(x) }` | [First matching position](#finding-a-position-or-key) in a list or range, or `nil`. |
| `items.lastIndexOf(value)`, `table.lastKeyOf(value)` | Last matching position or key in the original order, or `nil`. |
| `table.keyOf(value)`, `table.findKey { \|x\| test(x) }` | First matching key in table order, or `nil`. |
| `items.select { \|x\| test(x) }` | Matching values. A table keeps its keys. |
| `items.reject { \|x\| test(x) }` | Drop matching values. A table keeps its remaining keys. |
| `items.partition { \|x\| test(x) }` | [Split items in one pass](#split-items-in-one-pass) into `matched` and `rest`. |
| `items.unique`, `items.uniqueBy { \|x\| x.id }` | Keep the [first item for each key](#keeping-distinct-items) in input order. |
| `items.map { \|x, i\| label(x, i) }` | A list of results. The second binding is an optional index or key. |
| `table.mapValues { \|x, key\| label(x, key) }` | A table of results with the same keys in the same order. |
| `items.groupBy { \|x\| x.customer }` | A table of lists, ordered by the first appearance of each text or integer key. |
| `items.tally`, `items.tallyBy { \|x\| x.customer }` | [Count occurrences](#counting-occurrences) in a table keyed by text or integers. |
| `items.flatMap { \|x\| x.lines }` | Concatenate the returned lists in order, removing one level of nesting. |
| `items.compact` | Drop missing entries from a list or table of optional values. A table keeps its remaining keys. |
| `items.findMap(int.parse)` | [First present result](#find-the-first-usable-result) of a conversion, or `nil`. |
| `items.filterMap { \|x\| x.note }` | Return a list of the present results of an optional expression. |
| `items.sum`, `items.sum { \|x\| x.total }` | A typed sum. An empty input returns zero of that type. |
| `items.reduce(start) { \|total, x\| nextValue }` | [Combine items in order](#reducing-a-collection). The result has the starting value's type. |
| `items.scan(start) { \|total, x\| nextValue }` | Keep each [running value](#running-values) in order. |
| `items.min`, `items.max` | Smallest or largest [ordered value](#ordered-values), or `nil`. A range can answer directly from its endpoints. |
| `items.minBy { \|x\| x.price }`, `items.maxBy { \|x\| x.price }` | First item with the lowest or highest ordered key, or `nil` for an empty collection. |
| `items.sort`, `items.sortBy { \|x\| x.price }` | Order by value or by a key. [Ties keep their input order](#stable-sorting). |
| `any?`, `all?`, `none?`, `count` | Test a predicate or count matches. The Boolean queries stop once the answer is known. |
| `items.one? { \|x\| test(x) }` | True for exactly one match. Stop at the second match. |
| `items.contains?(value)` | Membership in a list, range or text. |

Use [`one?`](../tests/compiler/one.blast) when a choice must be unique. It returns `false` on an empty input. A cursor keeps the item after the second match for the next read. With zero or one match, the query reads to the end.

```blast
const choices = ["train": true, "bus": false, "car": false]

printJSON(choices.one? { |selected| selected })
```

This prints `true` because only the train is selected.

A query can rank records and return the whole record. The last two offers below have the same price. The earlier offer wins.

```blast
type Offer
  seller: text
  price: decimal
end

const pears = [
  Offer(seller: "Eli", price: 3.50),
  Offer(seller: "Rae", price: 1.25),
  Offer(seller: "Jo", price: 1.25)
]

print(pears.minBy { |offer| offer.price }?.seller ?? "sold out")
```

This prints `Rae`. See the [ordering tests](../tests/compiler/ordering.blast) for units, floating-point values and ties.

The [invoice example](../examples/invoices.blast) groups records, then uses `mapValues` to keep each customer name alongside its total. When the input to `groupBy` is a table, the block can use the original key as its second argument. Each group contains the original values in traversal order. A repeated key adds to its existing group.

Both `compact` and `filterMap` remove only `nil`. A `bool?[]` becomes a `bool[]` and keeps every `false`. Use `map` to keep every position, including missing values. An annotation such as `const rows: Price[] = costs.map { |cost| {total: cost} }` gives the final block its result type. An empty list or table in one branch of `?` can take its type from the other branch, as in `items.flatMap { |n| n < 0 ? [] : [n] }`.

In a `filterMap` block you can skip a value with an early return. The multiplication tells Blast the value is an integer even though `nil` comes first.

```blast
const scores = [-4, 0, 7, -2, 1].filterMap do |n|
  if n.negative?
    return nil
  end

  return n * 2
end

printJSON(scores)
```

This prints `[0,14,2]`. The block returns `int?` and `scores` is an `int[]`. Using `map` with the same block would keep all five positions in an `int?[]`.

See [orders](../examples/orders.blast) for a query over records and [the query tests](../tests/compiler/queries.blast) for empty inputs, early exits, nested values and error recovery.

### Bind list items

Use a list pattern when the number of items matters. A direct binding checks the length before it reads any item. If a different length is ordinary input, use `if const` to choose what to do.

```blast
const [x, _, z] = [3, 4, 5]

print(x + z)

for line of ["name=Nova", "invalid", "a=b=c"]
  if const [key, value] = line.split("=")
    printJSON({key, value})
  else
    print("skip")
  end
end
```

This prints `8`, `{"key":"name","value":"Nova"}` and two lines of `skip`. Each `_` counts as one position and introduces no local name. A direct binding such as `const [x, y] = point` raises `BLAST_LENGTH` for fewer or more than two items. Use `let` to change either local without changing the list.

A guarded binding accepts an optional list. The missing list skips the branch, even for `if const [] = row`. An empty list matches `[]`. The item types stay intact, so an item of `text?[]` can still be `nil`. Each [loop test](../tests/compiler/list-bindings.blast) in `while let [x, y] = mut pending.dequeue()` takes one row and checks it once. The loop ends after taking a row of the wrong size or when the queue is empty.

Use `...` once to capture a variable number of items. The other positions must still exist. The remaining items form a list of the original item type, in order.

```blast
const path = "app/lib/io/read".split("/")
const [root, ...dirs, file] = path

print(root)
print(dirs.join("."))
print(file)
```

This prints `app`, `lib.io` and `read`. Two items would give an empty `dirs`. Use `[first, ...tail]` or `[...start, last]` for an open end. Use `if const [first, ..._, last] = path` to read the ends without creating a list for the middle.

Use [separate task bindings](#async-calls-and-errors) with `await parallel(...)`. The compiler checks each result against its own binding, so `const [{ title }, { name }] = await parallel(readTask(), readOwner())` can take fields from two different record types. In `const [[x, y], { title }] = await parallel(location(), readTask())`, only the first result must be a list. A `...` in the outer brackets collects the results as a list, so the tasks must return the same type.

A pattern takes one argument in a loop or a block. The index or table key still comes after that argument.

```blast
const points = [[2, 3], [4, 7]]

for [x, y], i of points
  print(i + x * y)
end

const area = { |[width, height]: int[]| width * height }

printJSON(points.map(area))
print(points.reduce(0) { |total, [x, y]| total + x * y })
```

This prints `6`, `29`, `[6,28]` and `34`. The same rule works with `each`, [batches](#batches), lazy sequences and parallel workers. Write `for let [x, y] of points` to edit local copies. To change the source, name the whole item with `for mut point of points` and edit `point`.

A wrong length raises `BLAST_LENGTH` before the body runs for that input. If a row can be missing or have a different shape, take it by name and use `if const [x, y] = row` inside. See the [loop and callback tests](../tests/compiler/list-inputs.blast).

### Sliding windows

Use `windows` to compare adjacent readings or move a fixed distance between groups. The size tells you how many items belong to a group. The step tells you how far to move its starting position.

```blast
const readings = [3, 7, 11, 8, 2, 5]
const changes = readings.windows(2).map { |[before, after]| after - before }

printJSON(changes)
printJSON(readings.windows(3, step: 2))
```

This prints `[4,4,-3,-6,3]` and `[[3,7,11],[11,8,2]]`. The last two items cannot fill a third group of three. Use [`batches`](#batches) to keep a short final group. Both size and step must be positive. A step greater than the size leaves a gap between windows.

```blast
const pairs = (1..1000000000).lazy.windows(2, step: 3)

printJSON(pairs.take(2))
```

This prints `[[1,2],[4,5]]`. The lazy form reads only through the last requested window. For a shared reader, the next read would get 6. On text, a window is a list of Unicode scalars. On bytes it contains integers. A table gives `Entry` records in insertion order. Each [window](../tests/compiler/windows.blast) keeps its values when later groups change.

### Pairing inputs

Use `zip` to pair items in traversal order. Use `zipExact` when the inputs must have the same length.

```blast
const items = ["tea", "book", "key"]
const prices = [3, 11, 2]

for { left: item, right: price } of items.zipExact(prices)
  printJSON({item, price})
end
```

This prints three rows. The first is `{"item":"tea","price":3}`. Each pair has its own left and right types. To write an explicit annotation here, import `Pair` from `std:sequence` and use `Pair<text, int>[]`. A `nil` item keeps its position. Tables supply entries with `key` and `value` fields, text supplies Unicode scalars and bytes supply integers.

```blast
const names = ["blue", "gold", "red"]
const numbered = (1..1000000000).lazy.zip(names)

printJSON(numbered.take(2))
```

This prints `[{"left":1,"right":"blue"},{"left":2,"right":"gold"}]`. Putting `.lazy` on the receiver defers both traversals. Other receivers return a list. A lazy `zipExact` detects a length mismatch only when a read reaches it. Use `.toList()` to check the complete result.

`zip` stops at the shorter input. With one cursor and one ordinary collection it checks the collection first, so a short list leaves the next line in a reader. With two cursors it reads left first. If the right cursor ends sooner, one unmatched left item has already been read. `zipExact` reads far enough to detect an extra item and throws an error naming the longer side. See the [pairing tests](../tests/compiler/pairs.blast).

### Split items in one pass

Use `select` to keep matches and [`reject`](../tests/compiler/reject.blast) to drop them. Each returns a new collection in input order. Both work on lazy sequences too.

```blast
const blocked = ["jules", "sam"]
const players = ["sam", "lee", "jules", "alex"]
const active = players.reject { |name| blocked.contains?(name) }

printJSON(active)
```

This prints `["lee","alex"]`. To keep both groups, use `partition`. The predicate runs once per item in order.

```blast
const orders = ["tea": 3, "cake": 0, "milk": 2, "coffee": 0]
const { matched: ready, rest: waiting } = orders.partition { |count| count > 0 }

printJSON(ready)
printJSON(waiting)
```

This prints `{"tea":3,"milk":2}` and `{"cake":0,"coffee":0}`. A table keeps its keys and their order in each group. Lists, ranges and cursors give you two lists. An empty input gives you two empty collections. A second block parameter receives the table key or the zero-based position.

The result has two fields, `matched` and `rest`. To name the return type in a function, import `Partition` from `std:collections`. For example, splitting an integer list returns `Partition<int[]>`. See the [checked examples](../tests/compiler/partition.blast) for named predicates, lazy inputs and missing values.

### Find the first usable result

`findMap` runs a conversion in order and stops as soon as it returns a present value.

```blast
const inputs = ["pending", "0", "42"]
const amount = inputs.findMap(int.parse) ?? -1

print(amount)
```

This prints `0`. Only `nil` continues the search. A result of `false`, `0` or `""` ends it. If no conversion succeeds, `findMap` returns `nil`. An error before the match propagates to the caller.

Use `find` to return an input item that meets a condition. Use `filterMap` for every successful conversion. With `findMap` the result can have a different type from the item, and the search builds no intermediate list. A second block parameter receives the table key or zero-based position. A shared reader leaves the next item unread. See the [checked examples](../tests/compiler/find-map.blast).

### Finding a position or key

Choose `find` when you want the value itself. Use `indexOf` to locate an equal value and `findIndex` to test a condition. Both return an optional zero-based position. A missing entry in the list can have a position of its own.

```blast
const answers: bool?[] = [nil, true, false, nil]
const jobs = ["import": 4, "render": 0, "send": 0]

printJSON(answers.indexOf(nil))
printJSON(answers.findIndex { |answer, i| i > 0 && answer.nil? })
printJSON(jobs.keyOf(0))
printJSON(jobs.findKey { |remaining, name| remaining === 0 && name !== "render" })
```

This prints `0`, `3`, `"render"` and `"send"`. These searches stop at the first match. A table returns its original key, including an empty string or a negative integer. Use `if const` to work with the result or `??` to supply a fallback.

On a range, `(10..20).indexOf(12)` gives `2` by subtraction after checking the bounds. A matching offset beyond `int` raises `BLAST_OVERFLOW`. On text, `"🌍 fox".indexOf("fox")` gives `2` in Unicode scalars. The empty string matches at position zero. The [search tests](../tests/compiler/search.blast) cover repeated matches, exact Unicode spelling, optional values and errors inside a predicate.

Use `lastIndexOf` or `lastKeyOf` when later matches take precedence.

```blast
const name = "家.notes.blast"

if const dot = name.lastIndexOf(".")
  print(name[dot + 1..])
end

printJSON([2, 5, 2].lastIndexOf(2))
printJSON(["morning": 3, "noon": 0, "evening": 3].lastKeyOf(3))
```

This prints `blast`, `2` and `"evening"`. A list or table checks entries from the end and stops on the first hit. A range has no repeated values, so both searches use the same checked subtraction. A forward-only cursor supports `indexOf`.

Text counts overlapping matches. `"🌍ababa".lastIndexOf("aba")` returns `3`. An empty needle matches at the end, so `"🌍".lastIndexOf("")` returns `1`. Both methods are also available as functions in `std:text`.

On [binary data](FILES.md#binary-data), `indexOf` and `lastIndexOf` take a sequence of bytes and count bytes. For example, `fromText("🚀x").indexOf(fromText("x"))` returns `4` while `"🚀x".indexOf("x")` returns `1`.

Use `findLast` with a condition to read the latest qualifying value. Ask for its position with `findLastIndex` or its key with `findLastKey`.

```blast
const readings = [12, 18, 14, 0]
const jobs = ["parse": 0, "build": 0, "publish": 2]

printJSON(readings.findLast { |n| n > 0 })
printJSON(readings.findLastIndex { |n, i| i < 2 && n > 0 })
printJSON(jobs.findLastKey { |pending| pending === 0 })
```

This prints `14`, `1` and `"build"`. Each query starts at the end and stops at the first match. Positions still count from zero at the start. A table uses reverse insertion order. A range can start at the last value even when its length would overflow. Requesting an offset that exceeds `int` raises `BLAST_OVERFLOW`. A cursor only moves forward, so it supports `find` and `findIndex`.

### Taking and dropping items

Use `take` to keep a prefix and `drop` to keep the rest. Both accept a nonnegative integer. An oversized count takes everything or drops everything. A negative count raises `BLAST_RANGE` before any cursor read.

```blast
const cities = ["Lima", "Quito", "Sucre", "Bogotá"]
const page = cities.drop(1).take(2)

printJSON(page)
print("🌍abc".take(2))
print((20..24).drop(count: 3))
```

This prints `["Quito","Sucre"]`, `🌍a` and `23..24`. Lists, tables, text, bytes and ranges keep their type. A table keeps the selected keys and values in insertion order. Text counts Unicode scalars and bytes count octets. Range operations work directly on the endpoints, even if the full length would overflow.

On a [cursor](#cursors), `take(0)` makes no reads. After `rows.take(5)`, a shared reader still has its sixth item, if one exists. Each operation finishes before the next one starts. Calling `rows.drop(1)` collects every remaining row into a list. For a large or unbounded source, use `take`, a loop or [batches](#batches) to bound the amount you keep in memory.

The [tests](../tests/compiler/portions.blast) also cover nested edits, missing values and failures during a read.

### Slices

Pass a range to pick consecutive positions. The first position is zero. Use `..` to include the last position or `..<` to stop just before it.

```blast
const stops = ["pier", "market", "park", "station"]
const middle = 1..<3

printJSON(stops[middle])
printJSON(stops.get(3..4))
print("A🌍e\u0301"[1..2])
print((20..50)[2..4])
```

This prints `["market","park"]`, `null`, `🌍e` and `22..24`. A list slice keeps its element type. A range slice stays a range, so taking a window from a large range never builds the whole sequence. An empty range slice is `0..<0`.

Text positions count Unicode scalars, including combining marks. Byte positions count raw bytes and can split a UTF-8 character. Tables use their declared key type. For a window of table values in insertion order, use `table.values()[middle]`.

Both boundaries must be valid. A start or an exclusive stop can be just past the last item. An inclusive stop must name an item. Negative positions are invalid. With valid bounds, a reversed range or a half-open range with equal ends selects an empty sequence. For example, `stops.get(4..<4)` is present and empty. An invalid slice raises `BLAST_INDEX` with brackets or returns `nil` with `get`.

Omit the start to begin at position zero. Omit the end after `..` to take the rest.

```blast
const path = ["docs", "language", "types", "lists"]

print(path[..1].join("/"))
print(path[..<2].join("/"))
print(path[2..].join("/"))
printJSON(path.get(4..))
printJSON(path.get(5..))
```

The first two lines both print `docs/language`. The remaining lines print `types/lists`, `[]` and `null`. Use `path[..]` for the whole list. Omitted bounds work in brackets and `get` on lists, text, bytes and ranges. A stored `Range` still needs both bounds. For a count that may exceed the input length, use [take or drop](#taking-and-dropping-items).

A slice is a value. Bind it to a `let` before editing it. Later changes to either list leave the other one intact. See the [slice tests](../tests/compiler/slices.blast) for examples with nested lists, optional items and integer limits.

### Reducing a collection

```blast
const digits = [3, 0, 7]
const number = digits.reduce(2) { |n, digit| n * 10 + digit }

print(number)

const sales = ["tea": 3, "coffee": 2]
const receipt = sales.reduce("") { |s, count, name| s + name + " × " + text(count) + "\n" }

print(receipt)
```

The first step combines `2` and `3` to get `23`. The next two steps give `230` and `2307`. Each step receives the previous result, then the next item. The optional third input is a zero-based index for lists and ranges, or the original key for tables. The receipt lists tea before coffee.

Use `.sum` for a sum. Use `.reduce` when the next step needs the previous result. The starting value can have a different type from the items. Every step must return its type. On empty input, the starting value is the result, and the block never runs. A thrown error stops the reduction.

You can reuse a function as in `digits.reduce(2, appendDigit)` or name the arguments as in `digits.reduce(initial: 2, combine: appendDigit)`. Give an untyped `nil` or `[]` a type through a variable or a result annotation. The [reduction tests](../tests/compiler/reductions.blast) include nested collections and captured values.

### Running values

Use `scan` when you want the balance after each transaction. It takes the same inputs as `reduce`. The first result includes the first transaction. Empty input gives an empty list.

```blast
const changes = [4, -7, 8]
const balances = changes.scan(10) { |balance, change| balance + change }

printJSON(balances)
```

This prints `[14,7,15]`. Each step must return the starting value's type. A third block input receives the index, or the original key on a table. A table gives one result per entry in insertion order.

```blast
const totals = (1..1000000000).lazy.scan(0) { |sum, n| sum + n }

printJSON(totals.take(4))
```

This prints `[1,3,6,10]` and reads four numbers. A lazy scan counts positions from zero. When you advance it with `mut totals.next()` on a `let` binding, a failed callback consumes its item and preserves the last successful value. The [scan tests](../tests/compiler/scans.blast) cover copied cursors, optional values and callbacks that throw.

### Look up an item by its key

Use `indexBy` when you expect one item per key. The result is a table, so you can build the index once and reuse it.

```blast
const orders = [{id: 42, item: "tea"}, {id: 77, item: "milk"}]
const byId = orders.indexBy { |order| order.id }

print(byId[77].item)
print(byId.get(99)?.item ?? "missing")
```

This prints `milk` and `missing`. The block must return a `text` or `int` key. It can also take a second argument for the position, or the original key when indexing a table. The result keeps input order and holds the original values.

The first repeated key raises `BLAST_DUPLICATE_KEY`. A [cursor stops there](../tests/compiler/cursor-queries.blast). Use `groupBy` to keep all matches or [`uniqueBy`](#keeping-distinct-items) to keep the first item for each key. See the [index tests](../tests/compiler/index-by.blast) for lazy inputs, generic keys and copies.

### Counting occurrences

Use `tally` when the values are the keys you want to count. Use `tallyBy` to choose a key for each item.

```blast
const parts = ["Gear", "Seal", "gear", "Gear"]

printJSON(parts.tally)
printJSON(parts.tallyBy { |part| part.lowerASCII() })
```

The first line prints `{"Gear":2,"Seal":1,"gear":1}`. The second prints `{"gear":3,"seal":1}`. A key keeps the position where it first appeared. Counts are integers and an empty input gives an empty table.

A table counts its values. Its original key is available as the second block parameter. Lists and ranges pass a zero-based position instead. Each block runs once per item, in order. A tally stores one counter per distinct key. Use `groupBy` when you also need the items in each group. See the [tally tests](../tests/compiler/tally.blast).

### Keeping distinct items

Use `.unique` for integers and text. Use `.uniqueBy` to choose an integer or text key for each item.

```blast
const names = ["Bea", "Jo", "BEA", "jo", "Bea"]
const first = names.uniqueBy { |name| name.lowerASCII() }

printJSON(names.unique)
printJSON(first)
printJSON(["r1": 7, "r2": 7, "r3": 9].unique)
```

This prints `["Bea","Jo","BEA","jo"]`, `["Bea","Jo"]` and `{"r1":7,"r3":9}`. The first spelling survives even when the block returns a lowercase key. A table keeps the original key of the first matching row. A range produces an integer list.

The block runs once per item, including duplicates. It can take a second argument for the index or table key. You can also pass a function as in `jobs.uniqueBy(owner)`. A thrown error ends the walk. See the [tests](../tests/compiler/unique.blast) for records, nested lists and cleanup on error.

### Stable sorting

```blast
const scores = ["Ada": 8, "Jo": 12, "Bea": 8]
const ranking = scores.sort(descending: true)
const byName = scores.sortBy { |points, name| name }

printJSON(ranking.keys())
printJSON(byName.keys())
```

The first line prints `["Jo","Ada","Bea"]`. Ada and Bea tied, so Ada keeps her place ahead of Bea. The second line prints `["Ada","Bea","Jo"]`. Both results are tables. Each name still maps to its score, and `scores` keeps its original order.

Use `.sort` for [ordered values](#ordered-values). Use `.sortBy` to choose an ordered key for each item. The block runs once per item in input order and can take a second parameter for the index or table key. For example, `orders.sortBy(descending: true) { |order| order.total }` puts the largest total first. You can also pass a function as in `orders.sortBy(total, descending: true)`. If the key function throws, the query stops and propagates the error.

Lists and ranges produce lists. Sorting preserves ties in both directions, so you can sort by a secondary key first, then by the primary key. See the [sorting tests](../tests/compiler/sorting.blast) for typed examples.

## Queues and stacks

A queue hands out its oldest entry first. A stack starts with the most recent. Use `mut jobs.dequeue()` or `mut changes.pop()` for one entry. Use [`drain`](../tests/compiler/stacks.blast) for a batch.

```blast
import "std:collections" { queue, stack }

let jobs = queue(["mix", "bake", "pack"])

for job of mut jobs.drain(2)
  print(job)
end

printJSON(jobs.values())

let changes = stack([1, 2, 3])

printJSON(mut changes.drain())
```

This prints `mix`, `bake`, `["pack"]` and `[3,2,1]` on separate lines. The batch leaves the collection before the first iteration. A `break` ends the loop and keeps any new arrivals in the queue.

Omit the limit to take all entries. A larger limit takes only what is available. Zero returns an empty list, and a negative limit raises `collections.invalid-limit` before removing anything. Each stored `nil` counts as an entry.

## Batches

Use `eachBatch` to process one group at a time. Use `batches` to keep them all.

```blast
const orders = [7, 3, 9, 1, 4]

orders.eachBatch(2) do |batch, index|
  printJSON({index, total: batch.sum})
end

printJSON(orders.batches(2))
```

The totals are 10, 10 and 4. The final line is `[[7,3],[9,1],[4]]`. The block sees a snapshot, so edits to `orders` leave the current traversal alone. The optional second name is the zero-based batch number. A bare `return` skips the rest of this block.

Lists yield lists, tables keep their keys and insertion order, and ranges yield integer lists. Text yields substrings counted in Unicode scalars. Bytes yield byte slices. An empty source yields no batches. A nonpositive size raises `BLAST_BATCH_SIZE`. The range count must fit an `int`. See [the batch tests](../tests/compiler/batches.blast) for boundary cases.

```blast
printJSON("aé🪐水x".batches(2))
```

This prints `["aé","🪐水","x"]`. Each substring contains complete UTF-8 encodings. A combining mark can begin a batch because it occupies its own scalar position. Batching the underlying bytes can split an encoding.

A [cursor](#cursors) that yields `T` gives each block a `T[]`. The first batch can run before the next row is read. A final short batch runs once. An error while reading a batch discards that unfinished group. Earlier groups may already have run. Use `batches` only when the source ends and the entire result fits in memory.

```blast
import "std:streams" { reader }

reader(args[0]).eachBatch(256) do |lines, index|
  const widths = await parallel(lines, limit: 4) do |line|
    return line.length
  end

  printJSON({index, lines: lines.length, characters: widths.sum})
end
```

The reader supplies at most 256 lines to each group. Up to four workers count characters, and the loop prints one summary per group. For [typed JSON Lines](FILES.md#read-a-stream), substitute `jsonLines<Reading>(path)` and work directly with records.

## Modules and comments

Start with the module path. A bare name binds the default. Braces select named exports. Use `as` inside the braces to rename one locally.

| Import | What comes into scope |
|---|---|
| `import "./bar" Foo` | The file's default, locally named `Foo` |
| `import "./bar" { Widget }` | The named export `Widget` |
| `import "./bar" { Widget as Foo }` | The named export `Widget`, locally named `Foo` |
| `import "./bar" { Widget, describe }` | Two named exports |
| `import "./bar" Foo, { describe }` | The default as `Foo` and the named export `describe` |

If `bar.blast` declares `export default type Widget`, callers can import it as `Foo` and construct `Foo(...)` directly. A plain `type Widget` stays private, even if it is the only declaration. Adding a helper never changes what a file exports.

Use `export const`, `export func`, `export type`, `export enum` or `export interface` for named exports. Each file can have one default. A declaration marked `export default` provides only the default. To offer the same declaration both ways, write `export type Widget` and add `export default Widget` on a separate line. Standard modules use named exports, such as `import "std:files" { readData }`. See [local packages](WORKSPACES.md).

Browse the installed standard library from any directory with `blast help std`. Add a module to see its exports, a name for the import and signature, or a member to look up a particular method.

```sh
./blast help std:calendar
./blast help std:calendar.parseDate
./blast help std:calendar.Date.plusDays
```

The first line of a named page is ready to paste into your program. This one prints `2024-02-29`.

```blast
import "std:calendar" { parseDate }

print(parseDate("2024-02-28").plusDays(1).iso())
```

Choose local names that leave built-ins such as `int` and `print` available. An alias ending in `?` must refer to a function that returns `bool`. Use `./blast fmt` to move the path first when pasting an import written with `from` or to put braces around a named alias.

Use `//` for the rest of a line or `/* … */` between tokens and across lines. The first closing delimiter ends a block comment. [These examples](../tests/compiler/comments.blast) cover strings and interpolation.

## Module constants

Keep shared data next to the functions that use it. A caller can import `weights`, read it repeatedly or make a copy and edit one row.

```blast
const baseline = [5, 2]

export const weights = [baseline, [3, 4]]

export func adjusted(first: int): int[][]
  let result = weights

  result[0][0] = first

  return result
end
```

After `adjusted(0)`, the result starts with `[0, 2]` and `weights` still starts with `[5, 2]`. Reading the list uses no heap allocation. The first write copies the outer list and the edited row. Other rows stay shared.

Use a `bool`, `int`, `float`, `decimal`, `text` or quantity literal, an integer range, a list, a table or an earlier constant in scope. For an empty list, give the element type with `export const labels: text[] = []`. Imported modules never run initializer code. If a value depends on a function call, compute it in a function or a script.

Declare a [record](../tests/compiler/constant-records.blast) before constructing a constant of that type. Use `Route(name: "Market")` to name the type in the expression. When the type is already known, write `{name: "Market"}`. This also works for field and parameter defaults, nested records, list entries and table values. A list can take its element type from an earlier entry.

```blast
type Route
  name: text
  stops: text[] = ["North", "South"]
  express: bool = false
end

export const city: Route = {name: "Market"}
export const direct = city.with(express: true)

let detour = direct

detour.stops[1] = "Station"

printJSON(city.stops)
printJSON(detour.stops)
```

This prints `["North","South"]` followed by `["North","Station"]`. An assignment copies only the data it changes. The same constructor rules apply inside functions. A module can export a constant with private fields, and only the declaring module can construct that record.

Use [`with`](../tests/compiler/constant-updates.blast) to replace one or more named fields. Here `direct` keeps the name and stops from `city` and changes only `express`. On an imported record you can replace public fields. The copy keeps private fields unchanged. A user-defined method named `with` still needs a function or script to call it.

Read [fields of a constant](../tests/compiler/constant-reads.blast) in another initializer, including fields supplied by a default. A public field can also come from an imported record.

```blast
type Bundle
  name: text
  price: decimal
  units: int = 3
end

const coffee = Bundle(price: 4.25, name: "coffee")

export const prices = [coffee.name: coffee.price * coffee.units]

printJSON(prices)
```

This prints `{"coffee":12.75}`. You can also select a nested field such as `order.line.price`. Unwrap an optional record in a function before reading its fields.

An [enum case](../tests/compiler/constant-cases.blast) can appear in a constant. Declare the enum first. Write the name once, then use the short form where the type is clear.

```blast
enum Phase
  queued
  running
  done
end

export const first = Phase.queued
export const order = [first, .running, .done]
export const shortcuts: Phase[by text] = ["start": .running, "finish": .done]

printJSON(order)
```

This prints `["queued","running","done"]`. For a generic enum, give the type with `const start = Result<int>.waiting` or `const start: Result<int> = .waiting`. Cases with the same name in different enums stay distinct.

A [case with fields](../tests/compiler/constant-fields.blast) accepts constant values in any field order. Give each field a name or use a matching constant as shorthand. Omitted optional fields are `nil`.

```blast
enum Step
  move(x: int, y: int)
  pause(ms: int, note: text?)
end

const origin = Step.move(x: 0, y: 0)

export const route = [origin, .pause(ms: 250), .move(y: 4, x: 3)]

printJSON(route[1])
```

This prints `{"pause":{"ms":250,"note":null}}`. The compiler stores the case and its fields together. Reading the route shares that data, including lists or tables inside a case.

A [constant table](../tests/compiler/table-constants.blast) keeps its keys in source order. The compiler builds the lookup index and checks that each key occurs once. Keys must all be text or all be integers. For an empty table, declare both types.

```blast
export const prices = ["tea": 4, "coffee": 6]
export const discounts: int[by text] = []

export func price(item: text, menu: int[by text] = prices): int
  return menu.getOr(item, 0)
end
```

Reading `price("coffee")` gives `6` without building a table at runtime. To edit a copy, start with `let menu = prices`. A duplicate key in a module constant is a compile error, even if two different formulas produce the same key. Inside a function, a duplicate literal still raises the catchable error `BLAST_DUPLICATE_KEY`.

Read `.length` and `.empty?` on constant text, lists, tables and ranges. On text, `.length` counts Unicode scalar values and `.byteLength` counts UTF-8 bytes. A table counts entries. You can read `.start`, `.stop`, `.inclusive?` and `.empty?` even when the length of a [range](../tests/compiler/constant-reads.blast) would overflow.

```blast
const title = "A🚀"
const payload = title.byteLength
const header = 2
const slots = 0..<8

export const packetSize = header + payload

printJSON({packetSize, characters: title.length, capacity: slots.length})
```

This prints `{"packetSize":7,"characters":2,"capacity":8}`.

Use `.sort` in a module constant or default to [order a list, table or range](../tests/compiler/constant-orders.blast) once at compile time. The original stays in source order. Equal values keep their relative order, even when sorting in reverse.

```blast
const scores = ["Jo": 2, "Ada": 7, "Bea": 7]

export const ranking = scores.sort(descending: true)

printJSON(ranking.keys())
printJSON(scores.keys())
```

This prints `["Ada","Bea","Jo"]` and `["Jo","Ada","Bea"]`. Sorting a constant range materializes an integer list of at most 65,536 items. Use a function for larger ranges, custom keys with `.sortBy` or a direction decided at runtime.

You can write a formula once and reuse the result across modules. Blast checks `+`, `-`, `*`, `/` and `%` on numbers and quantities at compile time. Parentheses work as they do inside a function. An earlier constant can also supply the number in `size.ms` or a bound in `0..<size`.

```blast
const KiB = 1_024
const page = 4 * KiB
const header = 16
const payload = header..<page
const sampleRate = 48.khz
const blockTime = 480 / sampleRate

func describe(interval: Duration = blockTime)
  print(payload.length)
  print(interval)
end

describe()
```

This prints `4080` and `0.01 s`. The compiler stores [the results](../tests/compiler/constant-math.blast) as ordinary constant data. Every operation must fit its type. For example, `1 / 3` needs rounding and fails with `BLAST_INEXACT`. The duration `1 / 3.hz` can store an exact third of a second. Use a function when you need to choose how to round a decimal.

Give `nil` its expected type. The position of `?` says which part can be missing, just as it does for a function argument.

```blast
const readings: int?[] = [nil, 0, 7, nil]
const offline: int[]? = nil

func report(values: int?[] = readings)
  printJSON(values.compact)
  print(offline.nil?)
end

report()
```

This prints `[0,7]` and `true`. An `int?[]` can have gaps. An `int[]?` can be missing as a whole. An empty list and a missing value can also name a record type, as in [the team example](../tests/compiler/optional-constants.blast). Use `Team[] = []` when there are no members and `Team? = nil` when the team is unknown.

A range stores its endpoints and whether it includes the upper one. Reading it allocates no heap storage. Either endpoint can name an earlier integer constant, including one from another module.

```blast
const closing = 17
const hours = 9..<closing

func open?(hour: int, schedule: Range = hours)
  return schedule.contains?(hour)
end

print(open?(16))
print(open?(17))
```

This prints `true` and `false`. Use `9..closing` to include 17. A [list of ranges](../tests/compiler/shared-ranges.blast) can mix inclusive and exclusive endpoints. Even `-9223372036854775808..9223372036854775807` takes only three words of data. Asking for its length raises `BLAST_OVERFLOW` because the count cannot fit in an `int`.

An integer or an exact decimal with a unit works in a constant, a [field default or a parameter default](#named-arguments-and-defaults). Different scales can describe the same quantity.

```blast
const opening = 0.5.s
const splits = [opening, 750.ms, 1.s]

func remaining(elapsed: Duration = 0.ms): Duration
  return splits[2] - elapsed
end

print(remaining())
print(remaining(opening))
```

This prints `1 s` and `0.5 s`. Replacing `750.ms` with `750.hz` would mix a frequency into a list of durations. Blast checks the [quantity defaults](../tests/compiler/unit-defaults.blast) when it reads the declaration, including whether the reduced value fits after unit conversion.

In a script, place private module constants before the functions, types or tests that use them. A trailing `const` in the executable part of the script is local and may run code. See the [display model](../examples/display.blast) and the [import tests](../tests/compiler/constants.blast).

## Async calls and errors

```blast
import "std:files" { readBytes }

async func fileSize(path: text): int
  return readBytes(path).length
end

try
  const [before, after] = await parallel(fileSize(args[0]), fileSize(args[1]))

  print(`${after - before} bytes`)
catch error
  printJSON({error.code, error.message, error.task})
finally
  print("Finished")
end
```

`throw "message"` raises a failure. `catch error` binds an `Error` with `code`, `message`, `hint`, `file`, `line`, `column`, optional `task` and a list of [suppressed errors](#when-cleanup-also-fails). Use `throw error` to propagate it. Use `catch` alone to ignore the details. `finally` runs on normal completion, a return, a loop exit and a catchable failure. A failure in `finally` replaces the pending outcome. Test assertions and process exits cannot be converted into passing tests with `catch`.

Use `await` in a script, a test, an `async func` or a [parallel statement block](#collect-every-result). A direct `await fileSize(path)` runs on the calling thread. Async functions and methods take their inputs by value. Return an edited copy when the caller needs an update.

The [file comparison example](../examples/async.blast) runs two reads together. Arguments are evaluated left to right before dispatch. Each result has its own type in a destructuring assignment. Use `const sizes = await parallel(fileSize(a), fileSize(b))` for a homogeneous list. Tasks that each return an `int[]` produce an `int[][]`. Use a standalone `await parallel(...)` for operations returning `void`.

A group joins before returning to the caller. When a handler catches several task failures, the first failure in input order wins. Each error carries a zero-based task position. Siblings can finish their work even if one task fails. Nested groups run locally. See the [recovery tests](../tests/compiler/errors.blast).

### Async methods

Declare an `async func` on a record or enum when the operation belongs to a value. Write `await` before the receiver, as in `await east.total()`. To run independent calls together, give them to `parallel`.

```blast
type Report
  rows: int[]

  async func total(): int
    return this.rows.sum
  end
end

const east = Report(rows: [3, 4])
const west = Report(rows: [2, 6])
const [a, b] = await parallel(east.total(), west.total())

printJSON({east: a, west: b})
```

This prints `{"east":7,"west":8}`. A list of reports works with `await parallel(reports) { |report| report.total() }`. Use `parallel.settled` to keep each outcome, including the position of a failed call.

`this` is read-only. Each receiver and its arguments are evaluated once, in order, before a fixed group starts. For a single optional receiver, `await report?.total() ?? 0` skips the call and its arguments when the receiver is `nil`. Check optional receivers before passing individual calls to a fixed group.

An interface can require an async method. The implementation must agree on `async`, parameter names, types and the result. The [method tests](../tests/compiler/async-methods.blast) include generic receivers, private helpers and predicates.

### Application errors

Give a failure a stable code when callers need to decide how to recover. The message and hint can then change without breaking the caller.

```blast
func price(item: text): int
  const menu = ["tea": 3, "coffee": 4]

  return menu.get(item) ?? throw Error(
    "No " + item,
    code: "menu.unavailable",
    hint: "Choose tea or coffee."
  )
end

try
  print(price("juice"))
catch error when error.code === "menu.unavailable"
  print(error.hint)
end
```

This prints `Choose tea or coffee.`. Creating an `Error` captures the source location, stack and optional task index. You can return it as a value. Throwing or rethrowing it keeps those details.

The message is required. Omitting `code` or passing an empty string uses `BLAST_FAILURE`. The prefix `BLAST_` is reserved. Codes containing an ASCII space or control character raise a failure. Omitting `hint` or passing an empty string uses the same hint as `throw "message"`.

### Catching selected errors

Add `when` after the error name to handle just the failures you expect. The first matching clause runs. An optional catch without a filter goes last.

```blast
func ratio(divisor: text): text
  try
    return text(120 / int(divisor))
  catch error when error.code === "BLAST_INPUT"
    return "Enter a whole number"
  catch error when error.code === "BLAST_ZERO"
    return "Cannot divide by zero"
  end
end

printJSON([ratio("4"), ratio("bad"), ratio("0")])
```

This prints `["30","Enter a whole number","Cannot divide by zero"]`. A filter must return `bool`. Its error name is local to that clause. If no filter matches, Blast propagates the original error with its stack and task index. A new error from a filter or its body goes to the enclosing handler. In every case `finally` still runs once. See the [recovery tests](../tests/compiler/catches.blast) and the [HTTP request reader](../library/http.blast).

Keep `when` and the start of the filter on the catch line. The name `when` remains available in ordinary code. If you already have a function or list named `when`, a call or indexed update after the error name retains its original meaning. Put ordinary statements on the following line for clarity.

### When cleanup also fails

If an operation fails and its `finally` block throws too, the caller catches the cleanup failure. Look in `error.suppressed` for the failure that was still pending.

```blast
func loadReport()
  try
    throw Error("Invalid row", code: "report.row")
  finally
    throw Error("Close failed", code: "report.close")
  end
end

try
  loadReport()
catch error
  const earlier = error.suppressed.map { |failure| failure.code }

  printJSON({error.code, earlier})
end
```

This prints `{"code":"report.close","earlier":["report.row"]}`. The list has type `Error[]`. Each entry keeps its original location, task and any earlier failures it already carried. When a failure escapes several active cleanup blocks, the innermost pending error comes first. A handled failure or a pending return adds nothing.

The [recovery tests](../tests/compiler/errors.blast) also cover cleanup in parallel tasks. Reusing an error leaves the original value unchanged. `toJSON(error)` keeps its seven existing fields. Select any earlier details you want to share explicitly.

### Handling a result as a value

Use `attempt` to capture a value or a catchable error. The block runs once on the current thread. The result is an `Outcome<T>`, the same type that [settled tasks](#collect-every-result) produce.

```blast
import "std:async" { Outcome, attempt }

func divide(divisor: int): Outcome<decimal>
  return attempt { 120 / divisor }
end

for input of ["4", "bad", "0"]
  const result = attempt { int(input) }.andThen(divide).map { |n| text(n) }

  print(result.recover { |error| error.code })
end
```

This prints `30`, `BLAST_INPUT` and `BLAST_ZERO`. A success passes its value to `map` or `andThen`. Use `map` for a function that returns a value and `andThen` for one that already returns an outcome. An existing failure skips both callbacks and keeps its source location and task index.

`recover` only calls the fallback on failure. A successful `nil` is still a success. A new error thrown by a callback propagates to its caller. Wrap that operation in `attempt` to capture it too. For a block that returns no value, use [`try`](#async-calls-and-errors). See the [outcome tests](../tests/compiler/settled.blast).

### Collect every result

Use `await parallel.settled(...)` to receive a [typed outcome](../library/README.md#async-results) for every task, including each catchable failure. Use a block for a list, table or range whose length is known at runtime.

```blast
const inputs = ["17", "oops", "0"]
const jobs = await parallel.settled(inputs, limit: 2) { |word| int(word) }
const values = jobs.select { |job| job.success? }.map { |job| job.value() }

printJSON(values)
```

This prints `[17,0]`. The failure at `jobs[1]` has code `BLAST_INPUT`. To keep a fallback for each failure, use `jobs.map { |job| job.valueOr(-1) }`. To handle both cases explicitly, see [the quantity example](../examples/settled.blast).

Use `await parallel(inputs, limit: 2) { |word| int(word) }` when the whole operation needs to succeed. The block receives a value and optionally its list index, range position or table key. Each worker evaluates one expression. For example, `await parallel([8, 5, 7]) { |n, i| n * 2 + i }` returns `[16, 11, 16]`.

A direct async call such as `await parallel(parcels) { |parcel| parcel.read() }` uses the group's `await`. Nested calls still need their own `await`. For several steps on each worker, use `do`, write `await` for each async call and `return` for the item's result.

```blast
const inputs = ["12", "oops", "0", "-1"]

const jobs = await parallel.settled(inputs, limit: 2) do |input|
  const count = int(input)

  if count.negative?
    throw "Quantity must be positive or zero."
  end

  return count
end

for job of jobs
  match job
    success(value) => printJSON({value})
    failure(error) => printJSON({task: error.task, message: error.message})
  end
end
```

Captured bindings are read-only. Results follow traversal order, including a table's insertion order. Empty inputs start no workers. A group of void calls returns no value with `parallel` and a list of `Completion` values with `parallel.settled`. A worker checks cancellation on entry and again after its cleanup, before publishing a successful result.

A positive `limit` bounds the workers in this group, including the caller. It also works with fixed calls such as `await parallel(parse(a), parse(b), limit: 1)`. A nonpositive limit raises `BLAST_LIMIT`. Use [batches](#batches) to bound the number of inputs and results kept together. See [orders in batches](../examples/batches.blast) for both controls in one program. Each batch starts a new group with its own task positions.

Pass a [cursor](#cursors) directly when you want one ordered result list. The caller reads at most 64 items at a time and joins their workers before reading the next batch. Both the block index and `error.task` span the entire traversal.

```blast
const even = (1..140).lazy.select { |n| n.even? }

const pairs = await parallel(even, limit: 4) do |n, i|
  return [i, n]
end

printJSON(pairs[64])
```

This prints `[64,130]`. The result list grows with the number of items. For an unbounded source, use `.limit(n)` on a lazy sequence or process each batch separately with [`eachBatch`](#batches).

Fixed arguments run before dispatch. A failure in one of those arguments, an invalid limit or a worker startup failure reaches the caller. In a block, the argument expression runs on the worker, so `parallel.settled` includes a failure there in that item's outcome. A read error reaches the caller in either form. No worker starts for the unfinished batch. See the [settled group tests](../tests/compiler/settled.blast).

The first nonempty group reads `BLAST_THREADS`. Leave it unset or use `auto` for up to 16 threads based on available processors. A value from 1 through 64 limits the total including the caller. A group uses at most one thread per item. Set `BLAST_THREADS=1` to compare results with sequential execution. The [replay benchmark](PERFORMANCE.md#parallel-updates) measures the cost of repeated groups.

### Cancel a group or a series of batches

Use `cancellation()` for a handle that you can stop explicitly. Use `deadline(2.s)` for one that can also expire. Pass the same handle to every operation that shares the budget.

```blast
import "std:async" { Cancellation, deadline }

async func parse(input: text, job: Cancellation): int
  job.check()

  return int(input)
end

const job = deadline(10.s)
const rows = ["1", "2", "3"]

try
  rows.eachBatch(2, cancel: job) do |batch|
    const values = await parallel(batch, limit: 2, cancel: job) { |row| parse(row, job) }

    printJSON(values)
  end
catch error
  print(error.code)
finally
  print("Finished")
end
```

When the work fits the budget this prints `[1,2]`, `[3]` and `Finished`. The deadline starts when the handle is created. Zero expires immediately. Negative durations and durations beyond the monotonic clock raise `BLAST_DURATION`. Calling `job.cancel()` more than once is safe. Copies share the first recorded reason. `job.cancelled?` detects either reason and `job.expired?` detects a deadline. `job.check()` raises `BLAST_CANCELLED` or `BLAST_DEADLINE`.

- Fixed arguments run before dispatch. Each worker checks the handle before starting its task and before publishing a successful return. A skipped task never evaluates its block. An existing task error takes precedence over a late cancellation.
- `parallel.settled` preserves completed results and creates a failure with the original task index for each skipped or late result. `parallel` joins and reports the first error in input order to the caller's handler.
- With a [cursor](../tests/compiler/cursor-groups.blast), cancellation stops further reads. `parallel.settled` returns one outcome per item already read, including an in-progress read that succeeds. A handle cancelled before the first read gives an empty list. `parallel` raises on cancellation even before the first read.
- `eachBatch` and `batches` check before taking a chunk and at each normal step. Empty collections have no checkpoints. A cursor checks before each read, including the first, and before handing over a batch. A cancelled job leaves unread items in the source. An in-progress read can still finish. A handle is captured once. Reassigning the variable in the block leaves that traversal on its original handle.
- Cancellation is cooperative. Use `job.check()` inside long loops. A blocking call can finish after the deadline. A cancellation leaves earlier side effects in place. Use `finally` for cleanup, and pass the handle explicitly to nested groups that should stop together.

See the [cancellation tests](../tests/compiler/cancellation.blast) for simultaneous requests, late results, throwing tasks and cleanup.

## Parallel loops

```blast
let scores = [100, 250]

parallel for mut score, i of scores
  score += i + 1
end

printJSON(scores)
```

The program prints `[101,252]`. Each worker gets the original position or table key, regardless of scheduling. A read-only worker can select [record fields](#read-fields-in-a-loop). A mutable worker can write its own elements. The compiler rejects growing the list, editing a captured value or touching the borrowed list through its owner. The [roster example](../examples/parallel.blast) tests that the saved roster stays unchanged. See [how workers share values](ARCHITECTURE.md#values-and-exclusive-changes).

A parallel loop can also split a range directly. Each iteration sees a read-only integer. The bounds run once in order, and iterations can finish in any order.

```blast
parallel for n of -2..<3
  print(n * n)
end
```

This prints one zero, two ones and two fours. The loop needs the count to split the work. If the count exceeds the largest `int`, it raises `BLAST_OVERFLOW` before dispatch. A sequential loop can still stop early on a wider range. A [caught error](../tests/compiler/workers.blast) reports the zero-based position in `error.task`. For example, the value `-1` above is at position 1.

The same loop and both `await parallel` forms accept [text and bytes](../tests/compiler/parallel-buffers.blast). Text yields one Unicode scalar at a time, including a separate position for a combining mark. Bytes yield unsigned integers from 0 to 255. Both inputs are read-only.

```blast
import "std:bytes" { fromText }

const letters = await parallel("café") do |letter, i|
  return text(i) + letter
end

const octets = await parallel(fromText("é")) do |n|
  return n
end

printJSON({letters, octets})
```

This prints `{"letters":["0c","1a","2f","3é"],"octets":[195,169]}`. A cancelled `parallel.settled` call still produces one outcome for each scalar or byte.

For a cursor, the caller reads up to 64 items and waits for all workers to finish that batch before it reads again. Items are read-only. The optional index and `error.task` count from the start of the loop, even after the first batch.

```blast
const squares = (1..150).lazy.map { |n| n * n }

parallel for square, i of squares
  if square === 10_000
    print(i)
  end
end
```

This prints `99`. If a worker fails, the loop reports the earliest failing position in traversal order. A shared reader has already advanced past that batch. If a read fails, the caller raises the error and skips the unfinished batch. Use [`eachBatch`](#batches) around a parallel loop to choose a different batch size. See the [cursor tests](../tests/compiler/parallel-cursors.blast) for optional items and nested loops.

## Check an edit

```sh
./blast tokens examples/scoring.blast
./blast check examples/scoring.blast
printf 'const score = 100\nprint(scroe)\n' | ./blast check --json -
```

The last command exits with status 1. The compiler suggests `score` at line 2, column 7 and checks the proposed edit before offering it. JSON offsets count UTF-16 code units from zero and exclude the end position. Display lines and columns start at one. The checker leaves the original file untouched.
