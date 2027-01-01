# Testing Blast programs

[Scoring example](LAB.md) · [Native test runner](../bootstrap/test.sh) · [Toolchain tests](../tests/README.md)

## Test a boundary

Save this example as `ship.blast`. The last available item can ship. Asking for one more must fail.

```blast
func canShip(available: int, requested: int): bool
  return requested > 0 && requested <= available
end

test "the last item can ship" do
  expect(canShip(1, 1)).toEqual(true)
end

test "the order exceeds stock" do
  expect(canShip(1, 2)).toEqual(false)
end
```

Run `./blast test --mutate ship.blast`. The second test catches a function that always returns `true`. The first catches one that always returns `false`. A function that accepts zero can still pass both. The [dispatch example](../examples/dispatch.blast) adds that missing case.

## Check an edit

`expect` can call a method that changes its receiver or a function with a `mut` argument. The [expected value](../tests/ui/borrow/assertion-expected.blast) stays read-only.

```blast
import "std:collections" { queue }

test "the first job leaves the queue" do
  let jobs = queue(["review"])

  expect(mut jobs.dequeue()).toEqual("review")
  expect(mut jobs.dequeue()).toEqual(nil)
end
```

The second check catches a queue that returned the first job without removing it. For a call with several arguments, see the [evaluation order](SYNTAX.md#records-and-methods).

## Compare exact bytes

Write the expected bytes independently. For example, the UTF-8 encoding of `é` is `c3 a9` and a zero byte can follow it.

```blast
import "std:bytes" { fromText, pack }

test "a zero byte follows the accented letter" do
  const actual = fromText("é\u0000")

  expect(actual).toEqual(pack([0xc3, 0xa9, 0]))
end
```

Change `0xa9` to `0xa8`. The failure points to byte offset 1 and reports both lengths without printing the contents. Compare `text` directly for the same byte-level diagnostic. If the input ends early, the reported offset is the first missing byte. To inspect a difference in a program, use [`firstDifference`](FILES.md#find-the-first-byte-that-changed).

## Compare floats

Give `toEqual` an absolute tolerance when your calculation can introduce rounding.

```blast
test "three tenths to a known precision" do
  const total = 0.1f + 0.2f

  expect(total).toEqual(0.3f, within: 1e-16f)
end
```

The difference between the stored floats must be at most the tolerance. Both endpoints count. Use the units of your measurement and choose the tolerance independently of the result. [Statistics](../tests/compiler/statistics.blast) and [classifier tests](../tests/compiler/tensor-probabilities.blast) use this check.

Without `within:`, equality stays exact. A negative tolerance raises `math.tolerance`. Use [`near?`](../library/README.md#numbers) for the same comparison outside a test.

## Share assertions between tests

Declare a `test func` when several examples need the same checks. A helper can call another helper, return a value, accept type parameters, or use `mut` like an ordinary function.

```blast
test func expectTotal(items: int[], amount: int)
  expect(items.sum).toEqual(amount)
end

test "sales" do
  expectTotal([2, 3], 5)
end

test "refunds" do
  expectTotal([-2, 1], -1)
end
```

These are two tests. A helper counts toward the current test only when an assertion runs. An empty loop over the input can still leave a test with `BLAST_EMPTY_TEST`. The [solver checks](../tests/compiler/linalg.blast) compare the list lengths before checking each entry.

Use `export test func` to share a helper across files. Call it directly from a test or another helper. A stored function, a callback or application code cannot use the caller’s assertion state. Failed checks include the helper and its caller in the error frames. Mutation testing skips the helpers themselves, and application builds discard them. See the [helper tests](../tests/compiler/test-helpers.blast) for recursion and error checks.

## Check an error

Put one expression inside braces and name the expected [error code](SYNTAX.md#application-errors).

```blast
test "the quantity must be a whole number" do
  expect { int("two") }.toThrow(code: "BLAST_INPUT")
  expect(int("2")).toEqual(2)
end
```

The expression runs once. A normal return fails the assertion. A different error keeps its code, message and original call stack. This lets a mutation run distinguish a missing error from an unrelated crash.

Use `await` inside the braces for an async call. [Edits](../tests/compiler/expect-errors.blast) made before the error stay visible. The code expression runs after the action and stays read-only. Use [`catch`](SYNTAX.md#catching-selected-errors) to check the message or task as well.

## Run the examples

```sh
./blast test examples/parallel.blast
./blast test --mutate --json examples/dispatch.blast
./blast verify --mutate --frozen examples/workspace
```

`test` runs test blocks separately from top-level script statements. A test that reaches its end without an assertion fails.

Supply an independent answer. For a two-item order at 7 each, check the total against `14` from the order. Calling the same pricing function twice or assigning its result to `expected` gives the same bug two chances to agree.

Blast rejects [direct self-comparisons](../tests/ui/testing/same-call.blast) and follows [immutable aliases](../tests/ui/testing/grouped-alias.blast) through parentheses. It recognizes [saved results](../tests/ui/testing/saved-results.blast) from simple functions called with the same fixed inputs. Even `expect(total <= total).toEqual(true)` checks nothing. A [quantity that changes between calls](../tests/compiler/grouping.blast) can give different prices. Check each price against its own expected amount.

Changing the spelling of an argument or adding a fee to both sides still repeats the same calculation. If `subtotal` is `price(2)`, then `expect(subtotal + 1).toEqual(price(2) + 1)` would accept a broken price. Use `expect(subtotal + 1).toEqual(15)` when the order calls for two units at 7 and a fee of 1. Blast can trace [simple integer calculations](../tests/ui/testing/same-added-result.blast) through grouping, argument labels and saved results. A [different grouping](../tests/compiler/grouping.blast) can change the answer. A mutable input can change between calls.

For a list of prices `[2, 7, 1]`, check `prices.sum` against `10`. Saving the [same sum](../tests/ui/testing/saved-sum.blast) or [renaming a block parameter](../tests/ui/testing/renamed-block.blast) gives the test no independent answer. Blast recognizes simple queries on fixed inputs, including a [selection with a fixed threshold](../tests/ui/testing/saved-selection.blast). When the threshold or list changes, check each observation against the result for that input.

`--mutate` substitutes constant Boolean results and checks for assertion failures. Crashes, timeouts and surviving substitutions fail the challenge. `verify` also builds an optimized program and checks that both passes saw the same sources.

Two modules may each define `ready?`. Each result points to the original function, even if you imported it under another name. For example, `ready? returning true · survived · Stock level.blast:1:13` means the tests passed when that function always returned `true`. Add a case where the stock check must fail.

In JSON, `definition` gives the file and one-based line and column of the function name. A caught substitution also has a `failure` that points to the assertion. A surviving substitution has `"failure":null`.

These checks cannot infer intent or prove arbitrary behavior. For calculations, compare against independently computed examples and include nearby boundaries. See the [rounding data](../tests/oracles/README.md) and [sensor mutations](../tests/check-telemetry.sh).

### Testing a family of programs

The [argument generator](../tests/compiler/call-pressure.blast) exercises calls that need more live values than the processor has free registers. To see the first few cases, run `./blast tests/compiler/call-pressure.blast` and look for `weight3`. It multiplies each argument by its position, then subtracts all the arguments. For `[19, 21, 23]` the result is `0 × 19 + 1 × 21 + 2 × 23 = 67`. Calling it with reversed arguments gives 59.

The generator also computes the answers from the sum of a progression. It never calls the generated functions to get an expected value. The [compiler suite](../tests/check-codegen.sh) compares all 9,650 answers across direct objects, assembled output and the portable backend.

```sh
work="$(mktemp -d)"
./blast tests/compiler/call-pressure.blast > "$work/calls.blast"
./blast tests/compiler/call-pressure.blast expected > "$work/answers"
./blast "$work/calls.blast" > "$work/results"
cmp "$work/answers" "$work/results"
```

### Which tests run

`test` and `verify` include tests from the entry point and the project files and workspace packages it imports. A project with no tests gets `BLAST_NO_TESTS` even when a bundled standard library has its own tests.

### Inspect a bundled module

Use a module name wherever you would check, inspect or test a bundled Blast source file. Nested names work too.

```sh
./blast check std:files/xml
./blast graph --json std:files/xml
./blast test --mutate std:bigint
./blast verify --mutate=entry std:linalg
```

The first two commands check the XML writer and show its exports and imports. The third checks the large integer predicates. The last builds the solver and challenges its rank test. Only the selected module contributes tests and mutations. A module without tests reports `BLAST_NO_TESTS` even if its dependencies have tests.

Workspace flags apply to projects. To check a built-in like `std:math` that has no separate source module, check a program that imports it.

### Focus mutations on one file

When developing a module, challenge just the Boolean functions and methods it declares.

```sh
./blast test --mutate=entry compiler/src/ir/queries.blast
```

All the usual tests still run, including tests from project imports. Only the entry file supplies mutations. The command above checks both forced answers for `zeroMap?` and `ownsBest?`. Each forced answer applies to all the specializations of a generic function declared in that file. Use plain `--mutate` for the whole project.

`verify` accepts the same option. For a package, the entry is its configured main file. If the entry has no Boolean functions to challenge, the command fails with `BLAST_NO_MUTATIONS` even if a dependency defines some. The JSON report includes `"mutationScope":"entry"` when the narrower scope is selected.

## Value lifetimes

The [ownership tests](../tests/compiler/ownership.blast) keep a closure after a recursive return, edit a separate copy of its captured list and check the cleanup order when tasks throw. The [async checks](../tests/check-async.sh) repeat them with one, two and eight workers. `liveObjects()` counts managed objects after the group has joined and the local scope has ended. It does not measure process memory or detect every invalid access. The [sanitizer checks](../tests/check-sanitizers.sh) also run the portable output with address, undefined behavior and thread instrumentation.

## Test files

`blast test` and `blast verify` set `BLAST_TEST_DIR` to an empty temporary directory. Test blocks in a process share it. Each mutation starts with a fresh directory. The launcher removes these directories when the command finishes.

```blast
import "std:io" { readText, writeText }
import "std:process" { envOr }

test "a note keeps its line break" do
  const folder = envOr("BLAST_TEST_DIR", "")

  expect(folder.empty?).toEqual(false)

  const path = folder + "/note.txt"

  writeText(path, "First\nSecond")
  expect(readText(path)).toEqual("First\nSecond")
end
```
