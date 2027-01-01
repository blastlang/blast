# How the native compiler works

[Compiler map](../compiler/README.md) · [Build the compiler](BOOTSTRAP.md) · [Try a program](NATIVE.md) · [Check a change](../CONTRIBUTING.md)

## The compiler today

Start with [motion.blast](../examples/motion.blast). The expression `108.kmh / 120.hz` goes through each of these stages when you build it.

| Stage | Work performed | Implementation |
|---|---|---|
| Load | Resolve manifests, imports and file boundaries, then compute a source digest | [Projects](../compiler/src/project/workspace.blast), [modules](../compiler/src/project/modules.blast) and [compiler driver](../compiler/src/driver/compile.blast) |
| Scan | Recognize numbers, unit names, operators and source positions | [Lexer](../compiler/src/syntax/lexer.blast) |
| Declare | Collect exported names, record layouts, signatures and module bindings | [Symbols](../compiler/src/check/symbols.blast) |
| Parse and check | Group operands by precedence and derive `Length` from `Speed / Frequency` | [Expressions](../compiler/src/lower/expressions.blast), [statements](../compiler/src/lower/statements.blast) and [numeric rules](../compiler/src/check/numbers.blast) |
| Generate | Emit Blast instructions, checked arithmetic and source information for failures | [Emitter](../compiler/src/lower/hosted.blast), [arithmetic](../compiler/src/ir/arithmetic.blast) and [IR helpers](../compiler/src/ir/builder.blast) |
| Compile and link | Encode the target instructions, write an object and link it with the runtime | [Driver](../bootstrap/driver.sh) |
| Execute | Calculate the distance, print `0.25 m` and preserve Blast frames on failure | [Runtime](../library/core.blast) and [exact arithmetic](../library/exact.blast) |

The [native compiler](BOOTSTRAP.md) checks the same source language for `check`, `test`, `run` and `build`. Parsing, type checks and lowering share a pass over each function body.

The [enum emitter](../compiler/src/ir/enums.blast) shares one immutable name per case across importing modules. Plain enums are just that address, or zero for a missing value. The [regular expression compiler](../library/regex/compile.blast) uses plain cases to classify its instructions.

When an enum carries data, slot zero stores the immutable case name. The remaining slots store only the active case's fields. A case without fields shares a constant buffer containing its tag, so a successful void task needs no heap allocation for the result itself. The [layout checker](../compiler/src/check/instances.blast) accounts for the widest case and checks all paths for cycles. The first word is unowned, so equality checks the tags before inspecting fields with different layouts. A `match` reads the tag once, borrows fields in the selected arm and retains the result before releasing the subject. The compiler delays optional boxing until it knows the result types of all returning arms.

For integer, text and Boolean subjects the [pattern checker](../compiler/src/check/patterns.blast) records unguarded coverage. It merges adjacent integer intervals and normalizes half-open ranges only after proving the exclusive limit can be decremented. A guarded group checks a temporary copy, so it can catch duplicates without consuming choices from later arms. The [pattern emitter](../compiler/src/ir/patterns.blast) compares decoded text by content and reads a boxed integer or Boolean only on a path where the subject is present. Guard and result share that fact. The next arm starts with the outer facts.

The [query checker](../compiler/src/check/queries.blast) recognizes collection blocks and can propose a type-checked rewrite for familiar spellings. The [query emitter](../compiler/src/ir/queries.blast) walks items directly. It derives the output type from the block and emits initialization on a path that also runs for empty inputs. Each `groupBy` list belongs to a private table until the query finishes. A later item with the same key appends to that list. A `flatMap` block releases its temporary list before moving to the next item.

`groupBy` and `tallyBy` both look up a slot in a private result table. A new slot holds zero. A group allocates a list on the first visit. A tally increments the counter in place. Each step finishes using its slot before another insertion can move the column. A range can have more items than an integer counter can hold, so its increment checks for overflow. The [tally tests](../tests/compiler/tally.blast) check that a million visits to 16 keys allocate as often as visiting those keys once.

`unique` on a list uses a private index with just a key column and returns that column directly. A range already contains distinct integers, so it only needs a result list. For lists and ranges, `uniqueBy` stores the first item for each projected key and returns the value column. Table queries keep a separate key index so they can preserve each original row's key. The [deduplication tests](../tests/compiler/unique.blast) check ordering, retained storage and cleanup on failure.

`reduce` starts with a typed value in an accumulator slot. A step may return the previous value or one of its children, so the emitter retains the next result before dropping the old one. The [reduction tests](../tests/compiler/reductions.blast) track managed storage across failures and check that scalar steps can walk a range without allocating a list.

For lists and tables, `map` allocates the full output once. Managed slots start at zero so a failure partway through drops only the initialized elements. The [table emitter](../compiler/src/ir/tables.blast) gives `mapValues` a new column and shares the original keys and lookup index. The [query tests](../tests/compiler/queries.blast) check that later changes to either table leave the other one intact.

The module loader includes [the sorting implementation](../library/sort.blast) when it sees a `.sort` or `.sortBy` member. The [checker](../compiler/src/check/sorting.blast) verifies each specialized function signature. For `sortBy`, the compiler maps the key expression over the input once. Keys stay paired with values when a table changes order. Already ordered lists and tables share their original storage until a write. A strictly reversed input can be reversed directly. A single tie rules that out.

The general sort builds short ordered runs of row indexes, then merges adjacent runs. With at least 512 integer keys, a stable radix sort groups low bits first. It subtracts the minimum when the distance to the maximum fits in a signed word. Otherwise, flipping the sign bit puts signed integers in unsigned order. Complementing the digits reverses the comparison while keeping ties in input order. The [sorting tests](../tests/compiler/sorting.blast) check ranks independently on both sides of the algorithm and bucket size thresholds.

The [verifier](../compiler/src/ir/verify.blast) checks operand names, arities and control flow. A [simplification pass](../compiler/src/ir/simplify.blast) removes unreachable blocks and promotes eligible scalar locals. The [allocator](../compiler/src/codegen/allocation.blast) tracks values across calls and loops. The [backend](../compiler/src/codegen/native.blast) emits Arm64 or x86-64 instructions and writes Mach-O or ELF objects. For hosted programs, Blast emits the process entry point and compiles the [runtime](../library/core.blast) into a separate object. The driver links the two objects with the system libraries. A [bounded function](BOUNDED.md) uses a smaller profile and a caller-supplied destination. The [bootstrap checks](BOOTSTRAP.md) compare three successive generations. Independent input and output fixtures test what those compilers actually do.

Each routine records the readers and compression formats it uses. The [compiler](../compiler/src/driver/compile.blast) combines these requirements after removing unused routines. A callback can keep a JSON reader alive, while using only the name of a path leaves the document parsers out of the build.

For native programs the compiler records the unresolved runtime calls after instruction selection. The [runtime pass](../compiler/src/ir/simplify.blast) follows those calls, function values and nested constants. It also keeps the handler for checks added during native code generation. Each build has its own list, so `blast verify` can use a math function only in tests or a file reader only in the application. The standalone runtime and portable C output keep their full entry points.

The [exact arithmetic pass](../compiler/src/ir/fractions.blast) stores equal literal fractions once per compilation unit. For example, `1 / (60000.hz / 1001)` becomes a shared pair of integers, `1001` and `60000`. The compiler folds a calculation only when it can prove each intermediate fits in a signed word and the result is representable. Other calculations use the runtime's wider intermediates and keep their original error locations. The [fraction tests](../tests/compiler/fractions.blast) cover heap use, shared constants and failures.

Try changing just the operator. Both expressions parse. The second command should stop at the plus sign during type checking.

```sh
echo 'print(108.kmh / 120.hz)' | ./blast -
echo 'print(108.kmh + 120.hz)' | ./blast check --json -
```

The [diagnostic test](../tests/ui/units/speed-plus-frequency.blast) pairs this invalid expression with its [expected error](../tests/ui/units/speed-plus-frequency.stderr). See [how to add a case](../tests/README.md#add-a-diagnostic-case).

[Slices](../compiler/src/ir/slices.blast) evaluate the bounds once. A literal range supplies its endpoints directly. The [range helpers](../library/range.blast) check offsets before adding them to the starting value, even when the source count exceeds the largest integer. [Text](../library/text.blast) walks to the requested scalar boundaries. A full list, text or byte slice can share its buffer. A partial slice keeps only its selected data. [Tests](../tests/compiler/slices.blast) check the lifetime of nested rows after the input goes out of scope.

A [text loop](../compiler/src/lower/statements.blast) keeps a byte cursor alongside the scalar position. It advances both at the loop step, including after `continue`. Iterating over positions skips the character read. The [text library](../library/text.blast) keeps the 128 ASCII characters as constant values, so an ASCII scan can hand out stable characters without allocating. Other characters can outlive the iteration in a small text buffer. A byte loop reads unsigned integers from the original buffer.

## Module bindings

The [loader](../compiler/src/project/modules.blast) visits dependencies before their importers. The [declaration pass](../compiler/src/check/symbols.blast) resolves each import before reading signatures in that file. A default and a named export can point to the same declaration. Either way, the defining file and original name determine the type's identity. A local alias changes only how the importer spells it.

The [dependency graph](../compiler/src/driver/graph.blast) reports the original name and local alias. [Editor navigation](../compiler/src/driver/navigation.blast) uses the same resolved declaration for both tokens. [Import completion](../compiler/src/driver/imports.blast) fills the gap at the cursor with a temporary name and asks the loader to resolve it using the open buffers. Only public exports of that module are candidates. The [workspace tests](../tests/check-workspace.sh) check the public boundary, including a file with no exports.

The [constant checker](../compiler/src/check/constants.blast) accepts literal data and references to earlier constants. It stores children before their parents. The [lowering pass](../compiler/src/ir/constants.blast) emits scalars as immediate operands and immutable buffers for text, decimal pairs and lists. The verifier checks each word and requires every managed reference to point to an earlier buffer. Walking that order backwards keeps the transitive children of a live constant during dead data removal. A negative owner count makes static buffers shareable across workers and forces the first write to copy.

## Standard modules

Standard imports can mix built-in functions and ordinary Blast source. The [module resolver](../compiler/src/project/modules.blast) checks the [standard module list](../compiler/src/project/standard.blast) and the [built-in signatures](../compiler/src/project/builtins.blast) for each import. For example, `std:files` exposes built-in readers and [writers implemented in Blast](../library/writers.blast). Importing only readers leaves the writer source out of the build.

`std:regex` uses [a matcher](../library/regex.blast) and its [private compiler](../library/regex/compile.blast). Both appear in `blast graph`. Their contents contribute to the program fingerprint. A project file of the same name cannot override a standard import.

The checker enforces private fields and methods at a file boundary. A record with private fields can only be constructed in that file. Automatic JSON encoding includes public fields. The [module tests](../tests/compiler/visibility.blast) use a validating factory and a mutable method across this boundary.

## Generic types

The [type checker](../compiler/src/check/parameters.blast) gives each parameter a distinct identity. It checks a generic body once with these opaque types and discards the temporary instructions. [Inference](../compiler/src/check/inference.blast) matches a call against its declared types. A list of orders supplies `Order` for `T` in `T[]`.

For a [generic method](SYNTAX.md#generic-methods), the receiver supplies the first type arguments. The checker fixes these before inferring the method's own parameters from its inputs and result. Both sets of arguments identify the specialization. The editor shows only the parameters that the caller can choose.

The compiler [indexes names](../compiler/src/check/symbols.blast) as it collects declarations. Each key includes the module, so two files can use the same local name. The compiler groups function and test bodies by file and preserves their declaration order. Lowering shares the completed index. A lookup that misses it checks declarations appended during specialization, including bodies requested from an earlier module.

The compiler [specializes a declaration](../compiler/src/check/instances.blast) when the program uses a concrete set of arguments. A later call with those same types reuses its declaration. Each specialized body is lowered in the module that defined it. The resulting layouts tell the runtime which fields own managed values. The compiler limits specialization to 256 instances per declaration and 4,096 in one program. Source types can nest type arguments up to 32 levels.

A [method constraint](SYNTAX.md#require-a-method) gives the opaque parameter a copy of each required signature. The [interface checker](../compiler/src/check/interfaces.blast) resolves the complete declaration list first, including forward references. At each specialization it compares the public methods after substituting the receiver's arguments. Both the original signatures and the opaque copies stay out of code generation. The resulting program calls the concrete methods directly.

For a [parameterized interface](SYNTAX.md#infer-an-item-type-from-a-method), the checker substitutes its type arguments into the signature before checking the generic body. As each call argument becomes known, its methods can determine other type parameters. Each known receiver contributes at most once. A wrapper can reveal a cursor and the cursor can reveal its element type, in either declaration order. The final signature check still compares every method, including ones that supplied no type information.

The [constraints](../compiler/src/check/constraints.blast) identify which operations the body may use before specialization. A table pattern such as `V[by K]` infers and substitutes its key and value separately. The key has to satisfy `Key`, which admits `int` and `text`. The [same table sorter](../library/sort.blast) handles both cases. Each concrete instance selects the correct storage and lookup operations.

### Recursive layouts

The [layout pass](../compiler/src/check/layout.blast) groups mutually reachable records and enums. Each reference within a group occupies one managed slot. Between groups it measures nesting and record widths, charging only the widest case of an enum. The existing limits are 64 levels and 4,096 words.

To establish that a value can be built, the checker starts with constructors that need no other named value. An optional field can be absent and a collection can be empty. Each newly available type satisfies one requirement per use. A record needs all its required fields. An enum needs one complete case. The [layout checks](../compiler/src/check/layout_tests.blast) compare that result with all six possible first-construction orders for three types, including both forward and reverse declaration order.

The [ownership routines](../library/owners.blast) release children iteratively. The [equality routines](../library/equality.blast) keep unfinished siblings on a work stack and remember exact pairs of shared nodes. A link in the last field, an equal final word and a duplicate pair of managed fields need no continuation. Twelve continuations and sixteen pair slots fit on the stack. Larger comparisons use temporary managed buffers that count toward the memory audit. The [JSON writer](../compiler/src/ir/json.blast) and [reader](../compiler/src/ir/decoding.blast) register their routines before descending into fields. Both participate in ordinary call-depth checks and cleanup on errors.

### Typed JSON input

The [validator](../library/formats/json.blast) checks the complete document and normalizes escaped keys before any type-specific work. Each [generated decoder](../compiler/src/ir/decoding.blast) embeds its field names in declaration order and a second list of positions sorted by name. The [record reader](../library/json.blast) checks the next expected name directly in the compact input. When keys are omitted or reordered it uses binary search to find the right position.

A row owns its value fragments until all the fields have been read. An empty slot means the key was omitted. The fragment `null` is a value, so it never selects a default. The decoder checks unknown names first, reads fields in declaration order and formats scalar error paths only on failure. The [reader tests](../tests/compiler/decoding.blast) exercise all 120 permutations of five overlapping names and read separate rows in parallel.

## Field bindings

The [field parser](../compiler/src/lower/fields.blast) reads record and enum patterns before it knows their subject type. The checker evaluates the subject once and resolves record fields with the same visibility and editor targets as a field access. Each local keeps its field before a temporary record is released. A later change to the subject or a writable binding preserves the other values.

Conditional patterns branch on presence before reading any field. The successful branch can use the original optional while it remains present. The [record tests](../tests/compiler/records.blast) cover replacement, captured values and early loop exits.

The [block parser](../compiler/src/lower/blocks.blast) keeps one parameter per input, including a record pattern with several fields. It checks the entire input type before resolving individual names. An ordinary function supplies argument slots. A collection supplies an item, an optional position and, for reductions, an accumulator. A parallel worker reads its assigned item while the caller holds the collection. All three paths borrow the selected fields until a return or a capture needs an owner. The [block tests](../tests/compiler/block-fields.blast) exercise both lifetimes.

In a [traversal](../compiler/src/lower/statements.blast) the loop holds a snapshot of its input. Read-only items, fields and keys borrow from that snapshot, even when the body replaces the original collection. Returning an item or saving it in a closure gives it a new owner. A writable copy owns its value from the start. Text iteration also owns each character it creates.

Table loops get the key buffer once, before a mutable traversal can detach the values. Both tables share the immutable keys. A parallel worker reads its key at its original input position. The [iteration tests](../tests/compiler/iteration.blast) cover callbacks that outlive the loop and the worker error order.

## Arguments

The [call checker](../compiler/src/lower/expressions.blast) evaluates arguments in source order while [placing values](../compiler/src/ir/arguments.blast) in parameter order. A duplicate label, a missing argument or a possible overlap between writable paths stops compilation. Generic calls fill omitted values after specialization so the compiler knows which list elements need ownership tracking. The compiler snapshots borrowed inputs before making any path writable. Native calls use the same parameter order for positional and named arguments.

The declaration pass resolves default names in the defining module. Calls, constructors and typed JSON reads use the [same default values](../compiler/src/ir/records.blast). Omitted optional record fields can start as `nil`. A caller can omit an optional parameter only when it declares a default.

## Control flow

Statement and value forms of `if` use the same guard checks. Each condition carries its successful bindings into one branch and its negative facts into the next condition. Only branches producing a value contribute to the facts after `end`. The [binding checks](../compiler/src/lower/bindings.blast) apply to intermediate declarations in the same way as to ordinary statements. The [branch emitter](../compiler/src/ir/branch_values.blast) delays optional boxing for `if` and `match` until all paths agree on the type. A borrowed field survives its [temporary binding](../tests/compiler/conditional-values.blast) because the selected path retains it before leaving scope.

For `condition ? yes : no` the [expression compiler](../compiler/src/lower/expressions.blast) checks each arm under its own presence facts. When neither arm emits instructions or needs storage and both have the same scalar type, the result can use a single selection. A comparison already yields zero or one, so `score >= 21 ? 1 : 0` needs only the comparison. The [choice tests](../tests/compiler/choices.blast) also check that an unselected call, invalid index or overflowing calculation stays unevaluated.

Once local loads have been replaced with their values, the [branch simplifier](../compiler/src/ir/branches.blast) can also recognize an `if` or `? :` choosing between existing words. It follows up to two forwarding labels, checks all incoming edges and requires two writes and one read of a private single-word slot. It replaces the choice with a selection or a Boolean test. A shared label, escaping address or calculation in either path keeps the branch. See the [control flow tests](../compiler/src/ir/choices_tests.blast) and [measured choices](PERFORMANCE.md#conditional-values).

The [return checker](../compiler/src/lower/hosted.blast) accepts a function when its statements already guarantee an exit. Otherwise it checks whether any path reaches the end of the body in the [control flow graph](../compiler/src/ir/flow.blast). A literal Boolean has just one outgoing edge. Both arms still undergo type checking. Each protected callback reports its [reachable control codes](../compiler/src/ir/handlers.blast), so a `try` inside a loop can only leave that loop when a `break` can actually run.

[Presence analysis](../compiler/src/check/presence.blast) records which locals a Boolean expression proves are present. At a join only facts shared by all incoming paths survive. A branch that returns contributes no incoming path. A direct assignment updates the fact for its destination. A concrete fallback establishes presence on both paths through `??=`. Passing the optional slot as a mutable argument discards its fact.

Before a loop or protected region, the [statement checker](../compiler/src/lower/statements.blast) looks for possible replacements throughout the region. It preserves facts about unchanged slots. The [resolved write check](../compiler/src/ir/optional.blast) also rejects any attempt to invalidate a preserved fact. The condition may establish a new fact on each loop entry. The step and body can run zero times, so neither establishes a fact after the loop. The [narrowing tests](../tests/compiler/narrow.blast) exercise both storage representations, including a shared scalar edited through a mutable argument.

The [verifier](../compiler/src/ir/verify.blast) runs before and after simplification. It checks operand names, argument counts and branch destinations. External calls must match a [known runtime signature](../compiler/src/ir/runtime.blast). The verifier takes standard function signatures from the same [table](../compiler/src/project/builtins.blast) as the type checker. A result must be defined on every path reaching its use. The [control-flow pass](../compiler/src/ir/flow.blast) computes immediate dominators in reverse postorder, following the approach described in [A Simple, Fast Dominance Algorithm](https://www.doc.ic.ac.uk/~livshits/classes/CO444H/reading/dom14.pdf). It also checks reads of single-word locals whose addresses stay private to the function. For a read before a block’s first store, walking backwards must encounter a store on every path to the entry. Stores through pointers and calls need separate runtime and compiler tests.

The [path tests](../compiler/src/ir/flow_tests.blast) enumerate 343 small control-flow graphs for both an instruction result and a local slot. Each mutation runs the [focused verifier tests](../compiler/src/ir/verify_tests.blast) for cyclic paths, unreachable definitions, invalid names and bounded outputs. In a [bounded calculation](BOUNDED.md), the verifier requires an output address check on entry, a forward-only graph and a write immediately before each successful return. A local address can appear only as the target of a load or store. Integer arithmetic uses checked operations.

The [unused value pass](../compiler/src/ir/unused.blast) walks the verified instructions backwards. It can remove a [load or field lookup](../tests/compiler/unused.blast) that only supplies an overwritten value. A checked access still runs when nobody needs its result. A failed index, arithmetic overflow or division by zero must still interrupt the next statement.

A checked integer calculation can reuse a read from the same address on its successful path. A store, control flow join or call that could change the value ends reuse. The [pass tests](../compiler/src/ir/unused_tests.blast) cover unknown calls, ownership operations and values used across branches. Debug builds retain the original source steps.

### Constant calculations

The [simplifier](../compiler/src/ir/simplify.blast) substitutes known words before evaluating arithmetic, comparisons, bit operations and selections. The [integer rules](../compiler/src/ir/folding.blast) check the signed bounds before computing a result. For instance, `-9223372036854775808 % -1` gives zero. Dividing the same pair overflows. The simplifier leaves that division in place so a caller can catch the error at the original location.

The compiler evaluates explicit `wrappingAdd`, `wrappingSubtract` and `wrappingMultiply` calls on constant words modulo 2⁶⁴. The [wrapping example](../tests/oracles/wrapping.blast) crosses both signed endpoints. An ordinary `+`, `-` or `*` in an argument still checks for overflow.

An identity such as `value * 0` can replace the result once the operands have run. Calls, checked reads and possible failures in the operands stay in order. The compiler follows references from each rewritten routine so a discarded branch can also release an otherwise unused callee or source location. The [execution checks](../tests/compiler/folding.blast) cover error ordering and the [generated code checks](../tests/check-codegen.sh) inspect the remaining operations.

### Temporary numbers

A duration, price or other exact number can be a short-lived operand. The [compiler](../compiler/src/ir/temporaries.blast) can place it in the current stack frame if every reader is in the same basic block and no reader can retain it. Returning it, saving it in a collection or passing it to an unknown consumer preserves ordinary ownership.

Cleanup can run after a branch. If every load from a local goes directly to a drop and its tagged address stays in the private [recovery table](../compiler/src/ir/roots.blast), that local can hold zero in place of the temporary. The compiler still emits stores of other owners to the same local. A later read of the number itself keeps its ordinary lifetime.

The [arithmetic runtime](../library/exact.blast) keeps the sign separate from the magnitude, including the magnitude of the minimum integer. Operands with the same denominator can add, subtract or take a remainder directly. Other operations may need [two words](../library/wide.blast) per cross product. [Reduction](../library/normalization.blast) precedes the range check. [Decimal division](../library/rounding.blast) carries the remainder through the requested digits and rounds once. The [boundary tests](../tests/compiler/wide-numbers.blast) distinguish zero divisors, precision loss and overflow.

[Comparing two fractions](../library/fractions.blast) uses both halves of each cross product. Compare the signed upper halves first, then compare the lower halves as unsigned words if the upper halves agree. The [ordering tests](../tests/compiler/fraction-order.blast) cover adjacent ratios near the limits of a signed word. Printing uses integer digits throughout. A denominator that divides 10^18 gives a finite decimal. Other ratios keep both integers.

Each slot has a four-word header and two words for the fraction. The [fraction writer](../library/fractions.blast) uses the same header and component order in either location. Four slots cap extra space at 192 bytes per function. A slot can serve another calculation after its last read. The [verifier](../compiler/src/ir/number_slots.blast) checks the finished instructions for overwritten operands, escaping references and mismatched destinations. The [tests](../tests/compiler/temporary-numbers.blast) cover allocations, rounding, errors and values that must survive the call.

### Local scalar optionals

A scalar optional can use every bit pattern in the payload. Its ordinary representation uses a managed box for presence and the zero address for absence. A small record such as a three-dimensional vector has the same shape with one word per field. The compiler can separate up to four fields when the verified layout has no owned values.

The [scalar pass](../compiler/src/ir/scalars.blast) collects local loads before following the stores. A loop can read the previous value before the instruction that writes the next one. Each store of a fresh box, a known load or a specialized call result links the source and destination. The pass checks every use of each connected group. An external input, capture, unknown call or escaping address keeps that group managed. An unrelated group can still use local storage.

When every path needs only presence and known fields, a local stores those parts separately. A load snapshots them before any reassignment. A pure presence check needs only the flag. A constructor must write all fields in order. In a protected function, it can also register for cleanup immediately before the first write. The pass clears that registration only after proving the cleanup table stays private. The unwinder must never release a flag or a field. The [IR tests](../compiler/src/ir/scalars_tests.blast) exercise these decisions.

For a [direct call](../compiler/src/ir/optional_returns.blast), the compiler can generate a second entry point when all nonempty returns have the same width and each result stays private. The caller reserves one area in its frame for the widest such call. The callee writes every field on each normal exit and returns the presence flag. An absent result writes zeroes. The caller reads the payload before another call can reuse the area. A thrown error skips the read.

The search considers functions of at most 192 instructions. A new entry schedules its direct callers for another look. Each function publishes at most one entry, so a cycle cannot keep the search alive. If a caller already had a private return, one final pass through its body can use the new targets without changing its width or presence guarantee. This lets a [lazy sequence](../tests/compiler/sequences.blast) filter and then map scalar values without allocating a step for each item.

A wrapper that immediately returns a call can pass the final destination straight through. Indirect calls and escaping results keep the ordinary entry point. Reachability removes unused copies. The [optional tests](../tests/compiler/scalars.blast) and [record tests](../tests/compiler/projections.blast) exercise both forms of the same function.

### Updating a local record

An assignment like `point.x += 1` normally asks the runtime to check the index and detach a shared buffer. The compiler can update a local word directly when the record is always present and the field index is a known constant within its layout. A single store must consume the address immediately or after one checked integer operation. The calculation keeps its original error site. If it fails, the store never runs.

A previous load already holds a snapshot, so it still sees the original fields. A possible `nil` from a helper or a later loop iteration keeps the runtime check. A dynamic index, another use of the address or passing a field to a `mut` argument also keeps the normal ownership rules. The [record benchmark](PERFORMANCE.md#keeping-a-snapshot-during-updates) measures the case with a previous value.

### Ranges

The [range lowering](../compiler/src/ir/ranges.blast) keeps literal endpoints available for scalar queries and [slices](../compiler/src/ir/slices.blast). Before adding an offset it checks that the offset is nonnegative and the sum fits. Before subtracting the start to find a position, it checks both endpoints. The [boundary tests](../library/range_tests.blast) compare the direct operations and the value library over 6,750 combinations.

## Building text

The [append pass](../compiler/src/ir/appends.blast) recognizes a temporary integer spelling or byte slice that goes directly into `output += piece`. It counts uses before replacing the conversion, append and release. In a function with error recovery it also checks the matching pair of cleanup slot updates. A second consumer or intervening instruction keeps the original sequence.

The [buffer runtime](../library/buffers.blast) checks both UTF-8 boundaries before changing a destination. When a string supplies its own bytes, the copy uses the buffer after any growth or detachment. The [JSON encoder](../compiler/src/ir/json.blast) also [quotes text](../library/core.blast) directly into the surrounding document.

The same module builds byte sequences and slices of lists. A full slice takes another reference to its source. A shorter slice copies only the selected data and retains the selected owners. The [buffer tests](../tests/compiler/buffer-views.blast) check all 256 byte values and memory use after failed conversions. The compiler restricts untyped byte access to runtime entries and rejects it in bounded code.

The [UTF-8 validator](../library/validation.blast) skips full ASCII blocks. For mixed input it decodes enough complete scalars to establish three bytes of history. Each later byte and its three predecessors determine whether its position is valid. The final scalar of the last block is checked again with the tail to catch an incomplete sequence. File reads, incoming process arguments and byte conversions use the same validator.

The [native compiler](../compiler/src/codegen/windows.blast) can combine the independent byte tests into a vector loop. It checks the loop bounds, accumulator, control flow and loads before using Arm64 or SSE2 instructions. The scalar loop remains available for instrumented builds and for code that can exit early, writes through a pointer or needs too many registers. [Selection tests](../compiler/src/codegen/windows_tests.blast) change individual conditions to exercise those boundaries.

The [character routines](../library/characters.blast) compare and search text by byte length, including embedded zeroes. On validated UTF-8, every byte outside the continuation range starts one scalar. The counter subtracts the number of continuations from the byte length. Arm64 and x86-64 compare 64 bytes at a time as signed bytes less than −64. Shorter tails use eight-byte words and individual bytes within the requested span. The [tests](../tests/compiler/utf8.blast) cover all 64 starting alignments and all 64 possible tail sizes.

The [integer writer](../library/digits.blast) keeps the magnitude negative so the smallest signed integer fits. It writes pairs of digits from the end of the reserved space, then adds a leading digit and sign as needed. Converting to a new string and appending to an existing string share that writer. The [append tests](../tests/compiler/appends.blast) check decimal width changes and that appending preserves existing snapshots.

## Word operations

Both `int(input)` and `int.parse(input)` use the same [decimal reader](../library/integer.blast). The caller supplies one word for the answer and reads it only after the parser reports success. This leaves every signed value available, including zero and the most negative word. Invalid input raises `BLAST_INPUT` at the strict call site or produces `nil` at the optional one. The [conversion tests](../tests/compiler/parse-integer.blast) cover both behaviors at the stack limit.

The [allocator](../compiler/src/codegen/allocation.blast) recognizes the [bit operations](../library/README.md#word-operations) implemented directly by both native targets. The portable target uses [Blast functions](../library/words.blast) for rotations, bit counts and reversals. Counts use the entire word. Rotations take the low six bits of the distance. Shift instructions still check the entire distance.

On [Arm64](../compiler/src/codegen/arm.blast), bit reversal followed by a leading-zero count supplies the trailing-zero count. A byte-wise count and horizontal sum give the number of set bits. On [x86-64](../compiler/src/codegen/x64.blast), the zero flag selects a defined result after a bit scan. The set-bit count combines adjacent pairs, groups of four and bytes using baseline integer instructions. [Separate tests](../library/words_tests.blast) compare the portable calculations with the selected instructions.

For AND, OR and XOR the [simplifier](../compiler/src/ir/simplify.blast) moves a literal to the right after evaluating both operands. Arm64 can encode a [repeated run of bits](../compiler/src/codegen/masks.blast) directly. A 32-bit instruction clears the high half of its result. The compiler can use that form to load a small mask or apply an AND. OR and XOR still operate on the full input. On x86-64 a signed immediate is sign extended. AND can also use a 32-bit instruction to clear the entire high half for a mask between `0x80000000` and `0xffffffff`. The [mask tests](../tests/compiler/masks.blast) check that OR and XOR preserve those high bits.

The [instruction selector](../compiler/src/codegen/limits.blast) tracks upper bounds for nonnegative words. A byte is at most 255 and an unsigned four-byte read is at most 4,294,967,295. A mask can establish a bound even on a signed input. OR and XOR can fill every bit up to the highest possible one. These facts belong to immutable results. Reloading a variable starts with no bound.

The compiler can omit the overflow check on a sum or product when both maxima fit the operation. Subtracting two nonnegative words always fits, though the result can be negative and loses its bound. The original reads still check the input length. The [arithmetic tests](../tests/compiler/byte-arithmetic.blast) cross the exact limit for a four-byte input. Instrumented builds keep the original checks.

## Small native calls

The [inliner](../compiler/src/codegen/inlining.blast) considers a small function with one return, scalar operations and no effects on caller storage. It works after [instruction selection](../compiler/src/codegen/select.blast) and before register allocation. Copying a function also copies its failure paths, so a size budget limits expansion at multiple sites.

Blast reports a depth error on entry to the 257th nested call. Starting from known roots, the compiler counts incoming calls and propagates the greatest depth at each join. It keeps the original calls if any path is unknown, recursive or too deep. Taking a function's address also requires keeping an entry point.

Arguments have already run when the compiler substitutes the body. Each call gets distinct temporaries. Checked arithmetic branches to a handler that builds the missing frame only on failure. The caller reserves one six-word slot shared by those handlers. The [allocation tests](../compiler/src/codegen/allocation_tests.blast) check that this slot stays separate from the parent frame. [Debug builds](../tests/check-debug.sh) keep the calls and compare their error traces with the optimized binary. The portable emitter works from the original verified instructions.

## Checked native loops

The compiler checks for an empty range before executing its body. A half-open walk compares the next item with the limit. A closed walk finishes at the endpoint before incrementing, even when a `continue` reaches the largest signed integer. A list walk computes the data address once. The retained snapshot or exclusive mutable borrow keeps that address valid for the traversal.

The [allocator](../compiler/src/codegen/allocation.blast) can keep a private one-word local in a register. Every use of its address must be a direct load or store. An escaping address stays on the stack. Live ranges cover loop back edges, and values needed across a call use preserved registers or stack storage. A read may share a register only until the next write. The [allocation tests](../compiler/src/codegen/allocation_tests.blast) cover saved copies, borrowed arguments and thirty live locals competing for registers.

The [instruction selector](../compiler/src/codegen/select.blast) folds a word offset into loads and stores when every use reads or writes that location. It does this before assigning registers, so the original base and index stay live through the last use, even across a call. Passing the address to another function or storing the pointer itself keeps the separate address calculation.

For [integer reads from bytes](../tests/compiler/binary.blast), Arm64 and x86-64 subtract the width from the length. A borrow means that the input cannot contain a complete value. An unsigned comparison rejects negative offsets and offsets beyond the last complete value. This avoids adding a width to a possibly extreme offset. After the check, one unaligned load reads the requested two, four or eight bytes. Big-endian reads reverse only the loaded bytes. Instrumented builds use the [individual byte reads](../library/binary.blast) as an independent implementation.

For an integer product with a constant factor, x86-64 can use the signed byte or signed 32-bit immediate form of `imulq`. Arm64 checks a power-of-two scale by shifting the result back with sign extension and comparing it to the input. For an odd factor `2^k + 1` with `k > 0`, both signed endpoints give the same input magnitude `L` after division. When `2L + 1` fits a logical immediate, one unsigned comparison of `x + L` against `2L + 1` checks the interval `[-L, L]`. A shifted add computes the product. Other cases still check the signed high word. The [product checks](../tests/compiler/products.blast) compare these paths with repeated addition at the two limits and verify which writes survive a failed update.

Arm64 can use one conditional comparison for a pair of integer tests. The [eligibility checks](../compiler/src/codegen/predicates.blast) exclude extra predecessors and work with side effects. A conditional add or subtract on a private register can select zero for the skipped operand. The arithmetic still checks for overflow. Debug builds retain the separate source steps.

For a [bit shift](../tests/compiler/binary.blast), both native backends compare the whole count as an unsigned word against 64. This rejects negative counts and counts above 63 before the CPU can wrap them. A valid constant count goes directly into the instruction. An invalid constant still raises a catchable error when the expression runs.

The compiler chooses [checked integer operations](../compiler/src/codegen/select.blast) before producing machine code or [instrumented output](../compiler/src/codegen/portable.blast). Both paths report the original source location for an overflow, a zero divisor or an invalid shift count. Instrumented builds use the host's overflow builtins and integer operators.

Integer `quotient` truncates toward zero. Dividing the smallest integer by `-1` raises `BLAST_OVERFLOW`, while the remainder is zero. Both native backends handle these cases before an instruction can trap or silently wrap. For [constant divisors](../compiler/src/codegen/division.blast) of magnitude up to 2,147,483,648 they use shifts or a multiply and a correction. The [reference calculation](../tests/compiler/remainders.blast) finds the remainder by subtraction and doubling, then checks that multiplying the quotient by the divisor and adding the remainder recovers the dividend.

Run `/bin/sh tests/check-codegen.sh` with a fresh `BLASTC` to cross-check native, assembled, combined and portable programs.

The Arm64 backend can [load constants before a loop](../compiler/src/codegen/invariants.blast) into free registers from `x3` through `x7`. The allocator can reuse argument registers that no call in the routine needs. It assigns them from `x7` downwards, leaving the lower registers available for constants. Register `x8` holds temporary results on their way to the stack. It stays free even in a leaf routine with no outgoing arguments. The compiler checks that only the adjacent entry and a single back edge lead to the header. Initial entry runs the loads and the back edge skips them. A call, branch inside the body or alternate entry rules this out. Debug and freestanding functions keep their usual register rules. When more than five words compete, the compiler ranks them by the number of instructions repeated in the loop. [Execution tests](../tests/compiler/loop-constants.blast) cover signed remainders, snapshots and the first failing write.

On hosted x86-64 targets, the allocator can reuse `rdi`, `rsi`, `r8` and `r9` after the prologue copies incoming arguments. It keeps every register used by the widest outgoing call free for argument setup. A value needed across a returning call still needs a preserved register or a stack slot. See the [allocator checks](../compiler/src/codegen/allocation_tests.blast) and the [live argument examples](../tests/compiler/registers.blast).

For a [strided product](../compiler/src/codegen/strides.blast), the compiler can check two ranges before entering the loop. It recognizes a straight sequence of floating multiplies and adds with an index starting at zero or one. Both lists must come from parameters. The origins, stride and exclusive upper bound must stay constant throughout the loop.

When the upper bound is at least 32, the guard checks `first + i` and `second + i * stride` at zero and at the last index. Checked integer operations catch overflow. Unsigned comparisons reject negative offsets and indices beyond either list. These endpoints cover every intermediate index, including a descending run. A failed range check runs the original loop.

With both ranges proven, Arm64 and x86-64 load the operands directly into floating-point registers. Each product rounds before the addition, in source order. The loop has no other observable effects. Once an operation produces infinity or NaN, subsequent additions cannot recover a finite sum. This lets the backend check the final exponent once and normalize a zero before publishing the result. The original sum stays intact until that check succeeds. On a nonfinite result the [scalar loop](../tests/compiler/strides.blast) restarts at the original index and reports the first failing operation at its source location. An early overflow can therefore cost a full extra pass. See the [matrix measurements](PERFORMANCE.md#matrix-products).

## Source boundaries

| Directory | Responsibility | Dependency rule |
|---|---|---|
| [compiler](../compiler) | Parse, check and lower the language, including workspace resolution | Rebuild the compiler from the previous native generation |
| [library](../library/README.md) | Implement standard functions, runtime values and the platform ABI | Keep type signatures in [builtins.blast](../compiler/src/project/builtins.blast) consistent with definitions |
| [bootstrap](../bootstrap) and [blast](../blast) | Select commands, supervise tests, link native objects and verify the seed | Leave language rules in Blast |
| [tests](../tests) and [bench](../bench) | Check behavior and track performance | Keep expected outputs independent of the implementation under test |
| [examples](../examples) | Small runnable programs and workspaces | Use implemented features |
| [tools](../tools) | Developer programs written in Blast | Exercise the same library that application authors use |
| [docs](.) | Usage and implementation guides | Run the examples and check links with `./blast tools/guides.blast` |
| `out/` | Generated executables and run cache | Regenerate it from the source tree |

## Values and exclusive changes

The [record checker](../compiler/src/check/symbols.blast) registers declarations before validating their layouts. The [storage routines](../library/storage.blast) reuse a buffer with one owner and detach shared storage on the first edit. A detached copy retains each managed field before releasing the old reference. Check the original, the edited copy and an undo whenever this code changes.

A sequential range map reserves up to one MiB before the first callback. If the result would be larger, the first successful callback can trigger a reservation of up to eight MiB. For larger results, each growth step is capped by the unsigned count of items left after the current one. The [range tests](../tests/compiler/ranges.blast) check these limits and partial cleanup even for a range containing every signed integer.

The native backends can compute the address of an indexed write directly after checking bounds and observing a single owner. A shared or constant buffer takes the runtime path. The [allocator](../compiler/src/codegen/allocation.blast) accounts for that call on both paths. A read can supply the bounds check for a write to the same slot and index. The compiler looks back up to eight instructions within one block. Only loads and selected scalar arithmetic may intervene. The [destination check](../tests/compiler/assignments.blast) still runs before any arithmetic that can fail. A call or store keeps the second check, and every write still checks ownership. The [nested collection tests](../tests/compiler/nested.blast) check copy counts, error order and concurrent changes to shared rows.

The [call checker](../compiler/src/lower/expressions.blast) treats a writable argument as a local followed by a path of fields and indexes. Two simultaneous writes to the same root must diverge at distinct fields or statically distinct positions. Dynamic indexes can coincide. A checked position is evaluated once and reused when the write detaches shared storage. A normal argument that could observe a change through another parameter gets a snapshot before the call. The checker permits one leading mutable call in a statement, initializer, return value or [condition](SYNTAX.md#changing-a-value-in-a-condition). Grouping and negation pass this permission to their operand. In a function call with no mutable parameters, [one argument](../tests/compiler/first-input.blast) can use that permission. When lowering an argument reveals a write, the [builder](../compiler/src/ir/builder.blast) saves earlier borrowed values and their unwind roots before that argument runs. This covers both paths through an optional fallback. A method receiver still excludes a nested write. Named argument order is checked before the compiler reorders the inputs for the call. A [choice or fallback](../tests/compiler/lazy-edits.blast) can begin a mutation on the selected path if the expression has yet to make one. The checker counts calls with writable parameters while lowering the test, including calls inside parentheses. After joining the two paths it keeps only presence checks that remain valid on both. The [collection tests](../tests/compiler/stacks.blast) check that a returned field survives cleanup in `finally`.

In-place iteration protects the owner of the list for the duration of the loop. The compiler lowers `parallel for` to a [native worker function](../compiler/src/lower/statements.blast). Workers can edit their own element. Captured values are read-only. The [group scheduler](../library/groups.blast) divides the input into contiguous intervals. Their lengths differ by at most one item. The caller and each helper share one description and publish into distinct error slots. The [worker pool](../library/workers.blast) starts the whole group before the first callback and waits for every job before the next statement. Nested work stays on the current thread.

A program allocates its worker slots on the first group that needs a helper. A failed launch leaves the input untouched. Each helper reports its local setup before the pool publishes any work. The caller joins a helper that failed setup and keeps earlier helpers idle until a retry or exit. Shutdown joins the remaining helpers before releasing their slots. The [startup test](../tests/thread-start.sh) interrupts creation and setup at each of seven positions and checks recovery and join counts.

The [callback loop](../library/lanes.blast) looks up the current thread’s state once per interval. A nested group saves the outer item index, runs its own items and restores the index before returning. A guarded interval keeps the first error and releases later errors.

For [parallel buffer reads](../tests/compiler/parallel-buffers.blast), a worker can index a byte directly. Text uses a [byte cursor](../compiler/src/ir/cursors.blast) on the caller to read up to 64 complete Unicode scalars in a single forward pass. Each worker receives a scalar position. Settled groups cover the full input even after cancellation.

An explicit [text batch](../tests/compiler/batches.blast) is a single substring. Its [end position](../library/text.blast) is measured in scalars from the previous byte boundary. The next step resumes there, so a late batch never needs to scan the prefix again.

For [paired inputs](SYNTAX.md#pairing-inputs), the [compiler](../compiler/src/check/sequences.blast) checks the parameter and result types of the selected helper. Two lists can use their known lengths and fill one result in order. Other inputs use [typed adapters](../library/sequence.blast). The paired cursor tests the outer step on each side before reading its payload, so an optional element keeps its position.

A [parallel cursor loop](../tests/compiler/parallel-cursors.blast) fills one [batch](../compiler/src/ir/batches.blast) of up to 64 values on the caller. Each worker adds the batch's starting position to its local index before running the body. The caller checks the multiplication by 64 once per batch. Since 64 divides the number of nonnegative `int` values, the final offset of 63 still fits. A worker error unwinds the batch before the next call to `next()`.

For an integer range, the compiler reads the [bounds](../compiler/src/ir/ranges.blast) once and checks the [count](../library/range.blast) before dispatch. It passes the lower bound along with the other captures. Each callback adds its zero-based position to that bound. The [range tests](../tests/compiler/ranges.blast) check that this needs no list of values.

The caller handles the first contiguous range. It starts helpers on demand and reuses them across groups. Each helper sleeps on a condition variable between jobs. The caller publishes a job under the slot’s mutex and waits for the helper to clear the slot before it can release the frame. A failed thread creation raises `BLAST_THREAD` before the first callback. Already started helpers remain available for a retry. Normal shutdown joins every helper. The [startup test](../tests/thread-start.sh) fails a launch partway through and checks the [inputs, recovery](../tests/runtime/thread-start.blast) and join count.

The [task emitter](../compiler/src/ir/tasks.blast) lowers `await parallel(...)` to the same scheduler. With a fixed group, all argument expressions finish before dispatch. The parent owns temporary arguments through the join. A worker stores its result in a distinct slot, and the caller takes ownership in source order. Small groups share at most 64 words of scratch space per function activation. Larger groups use a temporary managed buffer. A homogeneous result list receives values directly. Nested dispatch stays on the current worker. Each child carries the original call site for diagnostics. A worker cannot declare the whole process successful with `exit(0)`.

The [collection group emitter](../compiler/src/ir/groups.blast) shares a read-only input across workers, evaluates the call arguments per item and reserves one result slot per input. A call can further limit the configured worker count. The [batch emitter](../compiler/src/ir/batches.blast) snapshots the source and clamps each batch to the remaining length before updating its position. `batches` keeps every batch in a result list.

For [cursor groups](../tests/compiler/cursor-groups.blast), the caller owns one cancellation handle across all dispatches. The [result list](../library/storage.blast) can grow between groups while no worker holds a slot address. Before dispatch, the caller clears the new managed slots and publishes the new length. If a worker fails, unwinding releases all the earlier results and every filled slot. A settled group stops reading at cancellation and assigns an outcome to each item it received.

The [cursor emitter](../compiler/src/ir/cursors.blast) binds one copy of the receiver and resolves its `next()` method before the loop. A cursor provides no length. Its first item starts a list with room for up to eight values. Later reads expand that list within the requested limit. Each successful append transfers the item into the list and advances its initialized length. After a full `eachBatch` block, the [storage library](../library/storage.blast) checks whether the loop still owns the only reference. If so, it releases the items and reuses the empty list. A saved list keeps its contents and the next successful read starts a new one. If a read fails, the unwind roots release the cursor and the completed portion of the current batch. An end marker after a short batch suppresses the next read.

A direct `await` is an ordinary call after type checking. There are no detached tasks or suspended stack frames. When the caller catches an error from `parallel`, the scheduler joins the group and chooses the lowest failing input index. With `parallel.settled` each worker uses the same [error boundary](../library/guards.blast) as `try` and moves either its result or its original error into a [typed case](../library/async.blast). The [async checks](../tests/check-async.sh) use two blocking reads to require actual overlap and count distinct worker IDs to verify the per-call limit.

### Editing a table

A [table](../library/tables.blast) stores keys and values in insertion order. Its lookup index stores one-based row numbers. Zero marks an empty bucket. The index doubles when more than half the buckets would be occupied. Beyond the first eight rows, column growth stops at the number of rows the index can hold. Each column may still belong to a snapshot, so a write detaches only the storage it changes. An unchanged value and a missing key on removal leave the storage shared.

The last row was inserted after every other row, even when the index was rebuilt. A lookup for an earlier row can never depend on the last row's bucket. Removing the last row clears just that bucket if the index keeps its size. Removing an earlier row changes subsequent row numbers. The runtime rebuilds in insertion order and reuses an exclusively owned index of the right size. The [table edit tests](../tests/compiler/table-edits.blast) compare the surviving rows with a fresh table and check every lookup through repeated removals and reinsertions.

## Closures and lazy values

The [function emitter](../compiler/src/ir/functions.blast) gathers the locals a block actually reads. It places snapshots of those values in an environment owned by the closure. Nested blocks can retain an outer capture after the caller returns. When a function is still indirect after optimization, the native writers load the entry address and environment from the handle. Only the handle argument changes. The closure receives the original frame, source location and input words. The [handle layouts](../library/handles.blast) keep closures, lazy values and cancellation signals distinct even if their contents match. The [ownership routines](../library/owners.blast) release chains of environments iteratively.

The [comparison counter](../compiler/src/codegen/counts.blast) recognizes a complete `values.count { |n| n < limit }` loop after instruction selection. The bound must be the length of the list being read. The element may appear on either side of a comparison with a loop invariant. The pass checks both counters, every edge and every outside use before it replaces the loop. A callback, an index-dependent comparison or an extra operation keeps the original evaluation order.

Arm64 compares eight words per iteration with four pairs of lanes. The x86-64 path uses SSE2 and compares two words at once. Both handle remaining words individually and keep the count bounded by the list length. Debug builds keep the original statements. The [count benchmark](PERFORMANCE.md#counting-integers) includes a scalar control.

Passing a named function to a query can use the same [direct call](../compiler/src/ir/direct_calls.blast) as a block. After promoting local bindings, the compiler checks every use of the function value. If it has no captures and its only uses are calls and cleanup, the query calls the entry point directly with the original arguments and source location. A private registration for error recovery can be cleared only when no other code can read the saved owner. This lets a query such as `values.filterMap(adjusted)` reuse one slot for each optional result. The [function tests](../tests/compiler/functions.blast) also exercise stored results, captures and failures.

The [hosted compiler](../compiler/src/lower/hosted.blast) gives the expression parser an entry point for statement blocks. Each `do` callback has its own return type, local variables and loop boundaries. Named functions and statement blocks share the same check for a missing return. A return from a protected body can establish an inferred type. The handler keeps a managed result alive through `finally` and releases it if cleanup replaces it.

For a [query](SYNTAX.md#collections-and-missing-values) with a trailing `do` block, the compiler knows the function to call and how long each item stays alive. It passes only the bindings that the block reads as ordinary arguments. This avoids allocating a function and an environment for the query. An inner function returned by the block still owns its snapshots. The [query block tests](../tests/compiler/query-blocks.blast) exercise both lifetimes and check allocation counts on scalar reductions.

[Cancellation](../library/cancellation.blast) publishes one terminal reason per signal. A request checks the immutable deadline before attempting to publish. A signal without a deadline avoids clock reads. Deadlines and sleep share the same [conversion to nanoseconds](../library/delays.blast). It rounds up once and checks the result after division so even a large intermediate product can yield a short wait.

The [group emitter](../compiler/src/ir/groups.blast) turns a worker's returns into writes to its own output slot. A cancellation check runs before each write. While checking, the worker registers a managed result for cleanup so a canceled task can release it without publishing it.

Handlers and parallel workers finish while the caller is still active. The [callback emitter](../compiler/src/ir/callbacks.blast) packs the addresses they use into a stack buffer. It also passes inputs such as a range start or cancellation signal there. A callback with no inputs needs no buffer. The compiler checks every visible binding for access and borrowing rules before deciding which ones to pass. The [capture tests](../tests/compiler/captures.blast) cover nested updates, snapshots, assertions and cancellation.

Each `Lazy<T>` owns a zero-argument loader until its first read. The [runtime](../library/lazy.blast) lets one reader claim the work and runs the loader outside the wait lock. It saves either the returned value or a caught error, releases the closure and publishes the final state. Later readers use that state to distinguish a successful `nil` from a failure or an unused handle. The [concurrent tests](../tests/runtime/lazy.blast) use exclusive file creation to detect a second load.

## Values and recovery

The [ownership routines](../library/owners.blast) use the same field bitmap for retaining a snapshot and releasing a buffer. A program with workers updates counts atomically. Only the last owner can reuse a dead counter to link pending releases. The loop keeps each capacity intact until disposal so the audit can account for all the reserved storage. The native writers reserve eight aligned words of zero-initialized runtime state separately from read-only literals. The [optimizer](../compiler/src/ir/simplify.blast) invalidates remembered loads and stores at an acquire or an atomic update.

The [startup routines](../library/start.blast) store the launch flags, test variant and source identifier in the same aligned area as the memory counters. A test cannot exit early to report success. A worker cannot exit on behalf of the whole program. Normal completion joins all workers before checking the final object and byte counts. Allocation failures use a literal message and a direct write, so reporting one needs no heap storage.

The [heap routines](../library/heap.blast) check each length before computing the storage for the header, payload and trailing zero. Growth charges the difference in capacity. With memory auditing enabled, each worker uses the result of its atomic addition to update the shared peak. An intervening release cannot hide a peak, and a competing update cannot lower it. The [parallel tests](../tests/compiler/ownership.blast) count the space for both the saved and edited rows.

The [output routines](../library/output.blast) write a text value and its newline together. A short write resumes at the first unsent byte, including a newline left on its own. Printing an integer writes its digits and newline into three stack words. The [output checks](../tests/compiler/output.blast) exercise both signed limits, embedded zeroes and failed writes at the original call site.

The [descriptor routines](../library/descriptors.blast) retry interrupted transfers on the calling thread. [Whole-file reads](../library/input.blast) treat the initial file size as a hint and keep reading until EOF. A chunk read returns after the first successful transfer so that a protocol can answer before its peer closes the pipe.

[Batch reads](../library/snapshots.blast) check paths in order. Each completed buffer belongs to the result before UTF-8 validation, and the index records a path only after validation succeeds. Failure releases the partial result before reporting the original call site. The [recovery test](../tests/runtime/file-recovery.blast) follows duplicate, missing and malformed inputs with valid batches and checks live storage.

[File updates](../library/publication.blast) finish writing a temporary file in the destination directory before linking a new name or replacing an old one. A conditional update locks the file, checks that the name still refers to the same device and inode, then compares the expected bytes. A database commit also synchronizes the parent directory. The [interruption tests](../tests/check-database.sh) distinguish a conflict from an uncertain result after publication.

The [native backends](../compiler/src/codegen/system.blast) resolve the target's system symbols and sign extend 32-bit return values. On Darwin Arm64, the caller reserves space for the file creation mode on the stack. On x86-64, it clears the vector argument count. [File metadata](../library/metadata.blast) selects field offsets for the target at compilation. The [path tests](../tests/runtime/paths.blast) inspect regular files, directories and links.

A [stream cursor](../library/cursors.blast) owns a descriptor, a read position and a 64 KiB buffer. Copies share the cursor. [Coordination](../library/coordination.blast) claims one operation at a time and wakes waiting readers when the operation completes. A carriage return can finish a line immediately. The next operation checks for an optional line feed, even when it reads bytes.

Plain line reads return the text directly. The JSON Lines reader captures the row number while holding the cursor and decodes after releasing it. Invalid UTF-8 or an overlong line closes the cursor. The [stream checks](../tests/check-streams.sh) hold a pipe open across a reply, keep completed blocks alive across later reads, and compare every row consumed by concurrent tasks.

The [list runtime](../library/slots.blast) shares the four-word buffer header with the native backends. One unsigned comparison rejects a negative index or a position beyond the last item. Optional lookups return an absent slot. Checked edits validate the position before requesting a unique buffer. Replacing an owned item retains the incoming value before releasing the old one, even when they refer to the same storage.

An integer, Boolean or floating-point list can store a new item without transferring ownership. The [compiler](../compiler/src/lower/statements.blast) reserves a slot before writing it and updates the length last. For one additional item, [Arm64](../compiler/src/codegen/arm.blast) and [x86-64](../compiler/src/codegen/x64.blast) can reuse a buffer after an acquire load confirms sole ownership and the length is below capacity. Shared or full buffers still use the runtime.

The compiler restricts raw word operations to runtime entries. Checked calls borrow the caller's frame and pass the original source location through nested updates. [List tests](../tests/compiler/slots.blast) exercise the last permitted frame, invalid writes on shared lists and the lifetime of nested values.

The [frame initializer](../library/frames.blast) records the caller, source site, function name and depth. An ordinary entry stores the depth directly. A protected entry uses the bitwise complement of the depth to indicate that the frame also owns a cleanup table. It clears the table before publishing that marker. The [compiler](../compiler/src/ir/platform.blast) gives these initializers their exact machine arguments and checks their names before allowing internal frame operations. Application code cannot import those operations.

The [native entry pass](../compiler/src/codegen/frames.blast) emits the stores directly for ordinary functions and for cleanup tables of up to eight words. A leaf that needs the frame only for reporting errors can delay the stores until a failure. It still checks both possible representations of the parent's depth on entry. The [frame tests](../tests/compiler/frames.blast) check the deepest permitted call, the next call, source sites and recovery of owned strings.

Each failure block ends in a call to `bl_error` that cannot return. The [register allocator](../compiler/src/codegen/allocation.blast) keeps no values live across that call. On Arm64 a function that calls only this error handler and needs no stack space can leave its return address in the link register. Debug builds keep the frame, and x86-64 always aligns the stack before a call.

During error recovery a frame tracks the values it owns. An entry holds a temporary or follows a mutable local so the runtime sees its latest value. The [compiler](../compiler/src/ir/roots.blast) removes entries that can only hold `nil` or permanent constants. It preserves the order of the remaining entries and every write that clears one. If the array can be read or its address escapes, it keeps the original layout. The [recovery cases](../tests/compiler/roots.blast) exercise errors before and after replacing a value on both the caller and worker threads.

The [optional lowering](../compiler/src/ir/optional.blast) represents `nil` with a zero word. Managed payloads already have nonzero addresses. An optional scalar uses a box so zero and false remain present. The [query emitter](../compiler/src/ir/queries.blast) chooses an identity from the result type and stops searches early. The [range emitter](../compiler/src/ir/ranges.blast) walks endpoints directly and tests the stop before incrementing the greatest signed integer.

Finite floats move across calls as 64-bit words. [Instruction selection](../compiler/src/codegen/select.blast) lowers arithmetic to native instructions and shares the failure labels with the [instrumented renderer](../compiler/src/codegen/portable.blast). The result check rejects an all-ones exponent and canonicalizes zero. Division checks the divisor first.

An immediately consumed floating-point product can stay in its register through an addition or subtraction. The [loop analysis](../compiler/src/codegen/products.blast) also keeps a private total in a floating-point register when only one path reaches the update from the loop header. It checks every intervening operation and seeds the register on the first entry. The [arithmetic tests](../tests/compiler/float-products.blast) require separate rounding and overflow checks for each operator, including when a single fused operation would give a different answer.

The [math functions](../library/math.blast) handle domains, nonfinite results and signed zero. Square root uses a scalar CPU instruction. Only the [listed platform calls](../compiler/src/ir/platform.blast) use floating-point registers for arguments and results. They include the system implementations of sine, cosine, tangent, exponential, logarithms, power, hypotenuse and two-argument arctangent. The [error checks](../tests/compiler/float-errors.blast) also exercise argument order and the source locations reported to callers.

The [float conversions](../library/floats.blast) check for discarded bits before converting between integer and float. Widening binary32 values also handles subnormals by normalizing their significands. Rounding to whole values preserves the sign unless the result is zero. The remainder uses integer division with at most eleven bits of exponent difference per step. This avoids constructing a quotient that could overflow even when the remainder is tiny. The [boundary cases](../tests/compiler/floats.blast) include the largest finite number divided by a subnormal.

The compiler and runtime share the [decimal scanner](../library/float_input.blast). It validates every byte and keeps up to 19 significant digits. A high product with a [scaled power of ten](../library/powers.blast) gives a lower bound on the significand. If the error interval reaches the halfway point between floats, the scanner compares the original digits with the [exact midpoint](../library/midpoint.blast). That comparison takes fixed scratch space even for a long input. Ties choose the even significand. A nonzero input that would round to zero fails.

For a value already held as a decimal, the converter divides normalized significands directly. If either operand has discarded bits, it corrects the estimate with the original two-word product and remainder. This avoids an intermediate text buffer and preserves a single rounding step.

The [printer](../library/float_output.blast) scales the value and both of its rounding boundaries with a shared 128-bit multiplier. It removes decimal digits while a rounded value still falls in that interval. At an exact power of two the previous float can be closer than the next one. Whole numbers through 2^53 keep their integer spelling, and scientific notation omits a leading plus sign and exponent padding. The [printer tests](../tests/compiler/floats.blast) cover each normal power of two and both neighbors.

The [handler emitter](../compiler/src/ir/handlers.blast) records the scopes that a return, loop exit or error leaves. [Error capture](../library/errors.blast) saves the original stack in a typed record before [unwinding](../library/frames.blast) releases temporaries above the handler. The [layout check](../compiler/src/check/layout.blast) verifies the public fields and private frames when compiling the runtime. [Error handlers](../library/guards.blast) keep the pending error with the current worker and restore the previous handler without changing the signal mask.

The [statement compiler](../compiler/src/lower/statements.blast) lowers all [catch filters](SYNTAX.md#catching-selected-errors) into a single protected callback. A false result branches to the next clause. An unmatched error leaves with its original stack. An error from a filter or its body leaves the callback immediately. Both paths run the same cleanup. Only an uncaught error renders the full trace for display. The [recovery tests](../tests/compiler/errors.blast) exercise nested handlers, partial construction, rethrowing and worker errors.
