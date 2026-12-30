# Independent expectations

## Migration

[Source snapshots](migration) preserve the greeting script and the racing app, library and rules from commit `4d9be52`. Their manifests and lockfile are unchanged. The [workspace checks](../check-workspace.sh) compare the migrated files with the maintained projects, run the greeting with two inputs and check both sides of the qualifying cutoff. Keep these historical inputs unchanged when editing the formatter.

## Editor sessions

The [editor client](editor.blast) sends framed requests to [the language server](../../compiler/src/driver/editor.blast) over standard input. It reads responses by byte count and checks positions against hand-counted UTF-16 ranges. The [session checks](../check-editor.sh) compare both source files with the originals after a dependency changes in memory and closes.

The draft session loads 128 imports and a script. It moves declarations, leaves a call and a signature unfinished, drops an `end` and changes an unsaved dependency. The client checks that surviving names use the new positions, broken expressions stay unresolved and a removed export stops resolving until the on-disk file returns.

Import cases mark the cursor with `|` and list expected public names and edits. The client opens a dependency with different declarations from the version on disk. The server must complete the unsaved default, hide private helpers and leave aliases intact.

## TypeScript translations

The [source checks](../check-source.sh) try each collection expression from the [TypeScript guide](../../docs/TYPESCRIPT.md#translate-a-familiar-expression) in a separate program. The [translation test](typescript.blast) applies the compiler's suggested edit using its UTF-16 offsets and compares the result with the Blast column. It then runs the corrected expressions together with the guide's import and list declaration. The sample data includes active and inactive items, a missing ID and an empty order.

## Lap scores

[The lap checks](../check-laps.sh) place [the scoring module](../../examples/scoring.blast) beside [laps.blast](laps.blast) in a temporary directory. The candidate adds a penalty. The checker reduces the remaining time separately for every cone count. The optional full pass checks 3,600,000,000 integer input pairs.

## Rounding

`rounding.txt` contains 7,020 expected output lines for `tests/compiler/rounding.blast`. They were generated outside Blast with Python's `decimal.Decimal`, using a 128-digit context. Rounding to 0, 1, 2 and 18 places uses `ROUND_HALF_EVEN`, `ROUND_HALF_UP`, `ROUND_DOWN`, `ROUND_FLOOR` and `ROUND_CEILING` in that order. Values have no exponent, insignificant trailing fractional zeros, or signed zero.

For each denominator in `[2, -2, 3, -4, 8, -10, 16, -31, 100, -157]`, the numerator runs from −17 through 17. The final twenty cases divide −999999999999999999 by 9223372036854775807. This is the same ratio as the two decimal arguments in the last call.

The native suite compares every byte with the checked-in answers. Review any changes to this fixture independently of the code under test.

## Benchmark reports

[Text](text.blast) and [replay](replay.blast) check their own inputs and [share a statistics check](series.blast). The checker sums the measurements independently. It counts values below and equal to each reported rank so tied timer readings remain valid. The [distribution checks](../check-distribution.sh) deliberately change individual readings, dimensions and counts to make sure inconsistent reports fail.
