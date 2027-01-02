# Writing Blast after TypeScript

Start with `const`, `let`, `name: Type`, `===`, `?.`, `??` and `await`. A newline ends a complete statement. Use `end` to close a function, type, loop or conditional. A short expression in braces can tell a collection what to do with each item.

## Total the paid invoices

Run [invoices.blast](../examples/invoices.blast) from the repository root.

```sh
./blast examples/invoices.blast
./blast test --mutate examples/invoices.blast
```

```blast
import "std:calendar" { Date, parseDate }
import "std:files" { readRecords }

type Invoice
  customer: text
  amount: decimal
  paidOn: Date?

  func paid?
    return this.paidOn.present?
  end
end

func paidTotals(invoices: Invoice[]): decimal[by text]
  return invoices
    .select { |invoice| invoice.paid? }
    .groupBy { |invoice| invoice.customer }
    .mapValues { |items| items.sum { |item| item.amount } }
end

const invoices: Invoice[] = if args.empty?
  [
    {customer: "Oak", amount: 12.50, paidOn: parseDate("2026-05-01")},
    {customer: "Pine", amount: 9.00},
    {customer: "Elm", amount: 0.00, paidOn: parseDate("2026-05-02")},
    {customer: "Oak", amount: 7.45, paidOn: parseDate("2026-05-03")}
  ]
else
  args.flatMap { |file| readRecords<Invoice[]>(file) }
end

printJSON(paidTotals(invoices))
```

The result is `{"Oak":19.95,"Elm":0}`. Oak paid twice. Pine has no payment date, so it has no entry. Elm paid an invoice for zero.

Pass one or more [record files](FILES.md#stream-csv-and-tsv) to replace the sample. The expression `args.flatMap` reads each file and combines its invoices in argument order. Both inputs below use the same `Invoice` type. CSV dates use `YYYY-MM-DD` and JSON dates have `year`, `month` and `day` fields.

```sh
work="$(mktemp -d)"
printf 'paidOn,customer,amount\n2024-02-29,Oak,0.10\n,Elm,1.25\n' > "$work/first.csv"
printf '%s\n' '{"customer":"Oak","amount":0.20,"paidOn":{"year":2024,"month":3,"day":1}}' > "$work/next.jsonl"
./blast examples/invoices.blast "$work/first.csv" "$work/next.jsonl"
```

This prints `{"Oak":0.3}`. A bad row in either file stops the program before it prints any totals. These reads load both lists into memory. For large files, use [a stream](FILES.md#read-a-stream).

Read `{ |invoice| invoice.paid? }` as “for each invoice, ask whether it was paid.” The name between the bars belongs to this block. The compiler knows its type from `invoices`. The question mark in `paid?` is part of a method name. The one in `Date?` makes the date optional. An omitted optional field starts as `nil`.

Check dates as they come in. [The calendar parser](CALENDAR.md#work-with-dates) accepts `2024-02-29` and rejects `2026-02-29`, `""` and whitespace. A bare string in `paidOn` is a type error. The rule `paid?` only has to ask whether a payment date exists.

The leading dots continue the expression across lines. `groupBy` creates a list for each customer. `mapValues` keeps each customer name and replaces the list with its total. The result type `decimal[by text]` reads as “decimal by text key.” `decimal` keeps these amounts exact. Change the last payment to `7.46` and Oak's total becomes `19.96`.

## Translate a familiar expression

| TypeScript habit | Blast |
|---|---|
| `const twice = (n: number) => n * 2` | `const twice = { \|n: int\| n * 2 }` |
| `values.map(twice)` | `values.map(twice)` |
| `if (row.length === 2) { const [x, y] = row }` | [`if const [x, y] = row`](SYNTAX.md#bind-list-items) |
| `const [first, ...rest] = items` | [`const [first, ...rest] = items`](SYNTAX.md#bind-list-items) requires at least one item |
| `[...first, ...second]` | `first + second` |
| `items.push(...more)` | `items += more` |
| `{ ...task, done: true }` | `task.with(done: true)` |
| `JSON.parse(raw) as Task` | `parseJSON<Task>(raw)` |
| `name !== undefined` | `name.present?` |
| `name === undefined` | `name.nil?` |
| `retries ??= 3` | `retries ??= 3` |
| `Array.isArray(data)` | `data.array?` |
| `items.filter(x => x.active)` | `items.select { \|x\| x.active }` |
| `items.map((x, i) => x.price * i)` | `items.map { \|x, i\| x.price * i }` |
| `orders.flatMap(x => x.lines)` | `orders.flatMap { \|x\| x.lines }` |
| `items.some(x => x.active)` | `items.any? { \|x\| x.active }` |
| `items.every(x => x.active)` | `items.all? { \|x\| x.active }` |
| `items.includes(value)` | `items.contains?(value)` |
| `items.indexOf(value)` | `items.indexOf(value)` |
| `items.findIndex(x => x.id === id)` | `items.findIndex { \|x\| x.id === id }` |
| `items.findLast(x => x.id === id)` | `items.findLast { \|x\| x.id === id }` |
| `items.findLastIndex(x => x.id === id)` | `items.findLastIndex { \|x\| x.id === id }` |
| `items.find(x => x.id === id)?.name ?? "Unknown"` | `items.find { \|x\| x.id === id }?.name ?? "Unknown"` |
| `const ids: string[] = []` | `const ids: text[] = []` |
| `import Foo from "./bar"` | `import "./bar" Foo` |
| `import Card, { label as title } from "./bar"` | `import "./bar" Card, { label as title }` |
| `import { total as count } from "./orders"` | `import "./orders" { total as count }` |
| `import { total } from "./orders"` | `import "./orders" { total }` |
| `export const levels = [1, 2, 3] as const` | `export const levels = [1, 2, 3]` |

Both [position searches](SYNTAX.md#finding-a-position-or-key) return `int?`. A miss gives `nil`. Zero is a valid position. On text, Blast counts Unicode scalars and TypeScript counts UTF-16 code units.

The quoted path comes first. If `bar.blast` declares `export default type Widget`, the importer chooses a local name like `Foo` and constructs `Foo(...)`. Unexported declarations stay private. The [module rules](SYNTAX.md#modules-and-comments) keep default and named exports independent.

The [module constant](SYNTAX.md#module-constants) `levels` is read-only. Blast infers `int[]` and keeps the length as part of the value. Use `let copy = levels` to edit a copy. In `export const page = 4 * 1_024`, Blast checks the arithmetic at compile time. A module can also calculate a duration like `1 / 60.hz`. Put function calls in a function or the executable part of a script.

Import `parseJSON` from `"std:json"`. A [typed read](FILES.md#read-a-typed-value) checks each field at runtime and identifies the path to invalid input. Pass a function to a query by name, as in `values.map(twice)`. A [closure](SYNTAX.md#functions-as-values) can also keep a snapshot of values from its enclosing scope.

Blast uses `nil` for absence. The `name` examples use `text?` and `data` is a JSON value. Missing a key and finding [a JSON `null`](FILES.md#query-a-value) give different answers. Use `const title = user?.name ?? "Guest"` for a fallback or `if const title = user?.name` to use a present name inside a branch.

If only `user` is optional, read `user?.profile.name`. If `profile` is also optional, read `user?.profile?.name`. A missing value skips the remaining required fields and calls in that [path](SYNTAX.md#collections-and-missing-values). Use `rows?.[i]` for an optional list and `handler?.(value)` for an optional callback. If the receiver is present, a bad index or a failing call still raises an error. Use `rows?.get(i)` to return `nil` for an out-of-range index.

For a list of optional values, `items.compact` keeps every present value, including `false`, `0` and `""`. Use `orders.filterMap { |order| order.paidOn }` to collect only the dates that exist. [More queries](SYNTAX.md#collections-and-missing-values) work on lists, tables and ranges.

To see a correction, run `./blast check --json tests/ui/queries/filter-arrow.blast`. The [input](../tests/ui/queries/filter-arrow.blast) deliberately uses `filter(n => n > 2)`. The check exits with status 1 and suggests `select { |n| n > 2 }`. An editor gets a fix only when the candidate passes a fresh type check. The source file stays unchanged.

A TypeScript alias like `type Prices = Record<string, number>` can become [`type Prices = decimal[by text]`](SYNTAX.md#type-aliases) for exact prices. Use `type Update<T> = (T) => T` for a reusable callback type.

## Keep the values that worked

`await parallel(a(), b())` runs a group and returns results in input order. Use `await parallel.settled(...)` to keep each success or failure. A block lets you work with a collection whose length you learn at runtime.

```blast
async func quantity(raw: text): int
  return int(raw)
end

const input = ["4", "oops", "0", "7"]

input.eachBatch(3) do |batch, index|
  const jobs = await parallel.settled(batch, limit: 2) { |raw| quantity(raw) }

  const values = jobs
    .select { |job| job.success? }
    .map { |job| job.value() }

  const failed = jobs.length - values.length

  printJSON({index, values, failed})
end
```

The first batch prints `{"index":0,"values":[4,0],"failed":1}`. The second prints `{"index":1,"values":[7],"failed":0}`. The batch size controls how many items you handle together. The limit caps how many workers run at once, including the caller.

To share a time budget across all the batches, create one `deadline` before the loop and pass `cancel: job` to both `eachBatch` and `parallel.settled`. See [cancellation and deadlines](SYNTAX.md#cancel-a-group-or-a-series-of-batches).

Selecting successes first keeps zero and even a successful `nil` for functions with optional results. Use [match](../examples/settled.blast) to see each error and its position. A group waits for all its workers. Blast has no standalone Promise objects. See [async calls and errors](SYNTAX.md#async-calls-and-errors) for `try`, `catch` and `finally`.

## Change a copy

Use [record updates](SYNTAX.md#update-a-record) to replace selected fields. Use `let` for a value you intend to change. A method that writes to a value requires `mut` at the call site. Lists and records have value semantics.

```blast
let draft = ["tea", "rice"]

const submitted = draft

mut draft.push("milk")

printJSON({submitted, draft})
```

The submitted list still contains just tea and rice. Try editing a [record](../examples/player.blast) or walking [one batch at a time](../examples/batches.blast). The [language guide](SYNTAX.md) covers type inference, missing values, methods and modules.
