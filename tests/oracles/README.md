# Independent expectations

## Migration

[Source snapshots](migration) preserve the greeting script and the racing app, library and rules from commit `4d9be52`. Their manifests and lockfile are unchanged. The [workspace checks](../check-workspace.sh) compare the migrated files with the maintained projects, run the greeting with two inputs and check both sides of the qualifying cutoff. Keep these historical inputs unchanged when editing the formatter.

## Editor sessions

The [editor client](editor.blast) sends framed requests to [the language server](../../compiler/src/driver/editor.blast) over standard input. It reads responses by byte count and checks positions against hand-counted UTF-16 ranges. The [session checks](../check-editor.sh) compare both source files with the originals after a dependency changes in memory and closes.

The draft session loads 128 imports and a script. It moves declarations, leaves a call and a signature unfinished, drops an `end` and changes an unsaved dependency. The client checks that surviving names use the new positions, broken expressions stay unresolved and a removed export stops resolving until the on-disk file returns.

The [calendar reader](calendar.blast) takes `dates PATH` for consecutive rows starting at `0001-01-01 1` (date and Monday-based weekday) or `zones PATH` for rows like `America/Santiago 1725768000 -10800 2024-09-08T01:00:00 -03` (name, Unix seconds, eastward offset in seconds, local time, abbreviation). Generate dates with an independent calendar and zone rows with a separate decoder of the same zone database. Compare both sides of every transition and verify the reverse mapping includes the original instant. [Small fixtures](../check-calendar.sh) also check that wrong reference data fails.

Import cases mark the cursor with `|` and list expected public names and edits. The client opens a dependency with different declarations from the version on disk. The server must complete the unsaved default, hide private helpers and leave aliases intact.

## TypeScript translations

The [source checks](../check-source.sh) try each collection expression from the [TypeScript guide](../../docs/TYPESCRIPT.md#translate-a-familiar-expression) in a separate program. The [translation test](typescript.blast) applies the compiler's suggested edit using its UTF-16 offsets and compares the result with the Blast column. It then runs the corrected expressions together with the guide's import and list declaration. The sample data includes active and inactive items, a missing ID and an empty order.

## Display reader

The [tensor checks](../check-tensor.sh) place [the digit model](../../examples/display.blast) beside [tensor.blast](tensor.blast). The checker counts matching positions in fixed strings, compares every score for all 128 binary patterns and repeats the batch 64 times in one prediction. Changing a digit in the model must fail on the first incorrect score. The memory checks cover logical inputs, outputs and simultaneous layer storage, with a separate observation of allocated buffers.

## Lap scores

[The lap checks](../check-laps.sh) place [the scoring module](../../examples/scoring.blast) beside [laps.blast](laps.blast) in a temporary directory. The candidate adds a penalty. The checker reduces the remaining time separately for every cone count. The optional full pass checks 3,600,000,000 integer input pairs.

## Rounding

`rounding.txt` contains 7,020 expected output lines for `tests/compiler/rounding.blast`. They were generated outside Blast with Python's `decimal.Decimal`, using a 128-digit context. Rounding to 0, 1, 2 and 18 places uses `ROUND_HALF_EVEN`, `ROUND_HALF_UP`, `ROUND_DOWN`, `ROUND_FLOOR` and `ROUND_CEILING` in that order. Values have no exponent, insignificant trailing fractional zeros, or signed zero.

For each denominator in `[2, -2, 3, -4, 8, -10, 16, -31, 100, -157]`, the numerator runs from −17 through 17. The final twenty cases divide −999999999999999999 by 9223372036854775807. This is the same ratio as the two decimal arguments in the last call.

The native suite compares every byte with the checked-in answers. Review any changes to this fixture independently of the code under test.

## Constant calculations

[Word operations](folding.blast) leave two input-dependent additions. The sign bit and low byte mask contribute 16 after the logical shift. The other expression contributes 6, the remainder of 230 divided by 7. The final multiplication has a zero result but must print `observed` once. The [checks](../check-codegen.sh) compare the output, inspect both additions and reject unreachable data or unused source locations.

## Benchmark reports

[Text](text.blast), [parallel replay](replay.blast) and [variable frame rates](frames.blast) check their own inputs and [share a statistics check](series.blast). The checker sums the measurements independently. It counts values below and equal to each reported rank so tied timer readings remain valid. The [distribution checks](../check-distribution.sh) deliberately change individual readings, dimensions and counts to make sure inconsistent reports fail.

## Calibration

[Regression checks](statistics.blast) compare seven results with an exact construction and, optionally, the published statistics for [J. Norris's ozone monitor data](https://www.itl.nist.gov/div898/strd/lls/data/LINKS/DATA/Norris.dat). See the [reference procedure](../../docs/STATISTICS.md#verify-results) for expected inputs and tolerances. Only the reference numbers are stored in the test. The dataset stays outside the distribution.
