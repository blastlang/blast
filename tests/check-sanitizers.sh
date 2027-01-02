#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
blast_link_settings
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-sanitizers.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_MEMORY_AUDIT=1
overflow=-Werror=overflow
if cc -Werror -Werror=integer-overflow -fsyntax-only -x c /dev/null >/dev/null 2>&1; then
  overflow=-Werror=integer-overflow
fi
instrument() {
  sanitizer=$1
  build=$(mktemp -d "$work/input.XXXXXXXX")
  source=$build/program.c
  if [ "${3:-}" = test ]; then
    compiler=$(blast_require_compiler "$PWD")
    BLAST_LIBRARY="$PWD/library" "$compiler" --driver test info "$build/app" "$2" "" no no c "$blast_host" > "$build/body"
    test -s "$build/app.needs"
    library=core
    if [ -s "$build/app.library" ]; then library=$(cat "$build/app.library"); fi
    case "$library" in core|json|structured|files|codecs|json_codecs|structured_codecs) ;; *) exit 1 ;; esac
    set -- "--needs=$build/app.needs"
    if [ -s "$build/app.http" ]; then set -- "$@" --http; fi
    if [ -s "$build/app.process" ]; then set -- "$@" --process; fi
    "$compiler" --core "library/$library.blast" "$build/runtime" c "$blast_host" "$@" > "$source"
    cat "$build/body" >> "$source"
  else
    ./blast build --emit c "$2" -o "$source" > /dev/null
  fi
  case "$sanitizer" in
    address) pattern='__asan_report_(load|store)'; checks=address,undefined ;;
    thread) pattern='__tsan_(read|write)'; checks=thread ;;
  esac
  cc -std=c11 -fno-strict-aliasing -fno-omit-frame-pointer -O1 -g \
    -Werror=tautological-compare "$overflow" \
    -fsanitize="$checks" -fno-sanitize-recover=all -x c "$source" $blast_link -o "$work/instrumented"
  nm "$work/instrumented" > "$work/symbols"
  grep -Eq "$pattern" "$work/symbols"
  rm -rf "$build"
}
. ./tests/path-inputs.sh
. ./tests/async-results.sh
. ./tests/thread-start.sh
instrument address tests/runtime/copies.blast
"$work/instrumented" text > "$work/actual"
"$work/instrumented" numbers >> "$work/actual"
"$work/instrumented" managed >> "$work/actual"
printf '%s\n' 'ab abc abab ab🚀🚀' '2 2 3 3' '1 managed! 2 changed managed!' > "$work/expected"
cmp "$work/expected" "$work/actual"
printf '%s\n' 'Checked shared text, numeric lists and managed lists with spare capacity under address sanitizer.'
mkdir "$work/keys"
instrument address tests/runtime/keys.blast
(cd "$work/keys" && check_keys "$work/instrumented")
printf '%s\n' 'Checked 200 path lengths and Unicode names under address sanitizer.'
mkdir "$work/recovery"
instrument address tests/runtime/file-recovery.blast
(cd "$work/recovery" && check_file_recovery "$work/instrumented")
printf '%s\n' 'Checked recovery after partial file batches under address and undefined behavior sanitizers.'
for sanitizer in address thread; do
  instrument "$sanitizer" tests/compiler/workers.blast
  BLAST_THREADS=8 "$work/instrumented" 2049 -6 > "$work/actual" 2> "$work/error" || { cat "$work/error" >&2; exit 1; }
  if [ -s "$work/error" ]; then cat "$work/error" >&2; exit 1; fi
  awk 'NR > 1 {
    index0=NR-2
    want=(index0 % 7 ? 3-6*index0 : 3)
    if ($3 != index0 || $5 != want || $6 != want+2 || $7 != 3) exit 1
  }
  END { if (NR != 2050) exit 1 }' "$work/actual"
  printf 'Checked 2,049 rows under %s sanitizer.\n' "$sanitizer"
  instrument "$sanitizer" tests/compiler/async.blast
  BLAST_THREADS=4 "$work/instrumented" '🛰' 73 > "$work/actual" 2> "$work/error" || { cat "$work/error" >&2; exit 1; }
  if [ -s "$work/error" ]; then cat "$work/error" >&2; exit 1; fi
  check_async_rows 4 73 '🛰' "$work/actual"
  printf 'Checked 73 groups of nested async operations under %s sanitizer.\n' "$sanitizer"
  instrument "$sanitizer" tests/runtime/lazy.blast
  /bin/sh tests/check-lazy.sh "$work/instrumented"
  instrument "$sanitizer" tests/runtime/streams.blast
  /bin/sh tests/check-streams.sh "$work/instrumented"
  instrument "$sanitizer" tests/runtime/terminal.blast
  /bin/sh tests/check-terminal.sh "$work/instrumented"
  instrument "$sanitizer" tests/runtime/process.blast
  /bin/sh tests/check-process.sh "$work/instrumented"
  instrument "$sanitizer" tests/runtime/fetch.blast
  mv "$work/instrumented" "$work/http-client"
  instrument "$sanitizer" tests/runtime/http.blast
  /bin/sh tests/check-http.sh "$work/instrumented" "$work/http-client"
  for program in \
    tests/compiler/nested.blast tests/compiler/recursive.blast tests/compiler/ownership.blast \
    tests/compiler/actions.blast tests/compiler/constants.blast tests/compiler/shared-ranges.blast \
    tests/compiler/table-constants.blast tests/compiler/constant-orders.blast \
    tests/compiler/constant-cases.blast tests/compiler/constant-fields.blast \
    tests/compiler/constant-records.blast tests/compiler/constant-reads.blast \
    tests/compiler/constant-updates.blast \
    tests/compiler/constant-math.blast tests/compiler/formula-defaults.blast \
    tests/compiler/optional-constants.blast tests/compiler/strings.blast \
    tests/compiler/guards.blast tests/compiler/sorting.blast \
    tests/compiler/reductions.blast tests/compiler/scans.blast tests/compiler/control.blast tests/compiler/catches.blast tests/compiler/search.blast \
    tests/compiler/scalars.blast tests/compiler/products.blast tests/compiler/byte-arithmetic.blast tests/compiler/registers.blast \
    tests/compiler/shifted-operands.blast \
    tests/compiler/loop-constants.blast tests/compiler/choices.blast tests/compiler/counts.blast tests/compiler/sums.blast \
    tests/compiler/eager-sums.blast tests/compiler/fraction-sums.blast tests/compiler/query-bounds.blast \
    tests/compiler/for-sums.blast tests/compiler/scalar-choices.blast tests/compiler/repeated-products.blast \
    tests/compiler/fill.blast tests/compiler/zero-maps.blast tests/compiler/indexed-loops.blast \
    tests/compiler/narrow.blast tests/compiler/patterns.blast tests/compiler/folding.blast tests/compiler/unused.blast \
    library/range_tests.blast bench/optionals.blast bench/records.blast \
    library/words_tests.blast tests/compiler/words.blast tests/compiler/binary.blast tests/compiler/flat-equality.blast \
    tests/compiler/inline-reads.blast \
    tests/compiler/questions.blast tests/compiler/masks.blast \
    tests/compiler/random.blast tests/compiler/bigint.blast tests/compiler/cli.blast \
    tests/compiler/combinatorics.blast tests/compiler/complex.blast tests/compiler/linalg.blast tests/compiler/signal.blast \
    tests/compiler/handler-names.blast tests/compiler/errors.blast tests/compiler/expect-errors.blast tests/compiler/test-helpers.blast \
    tests/compiler/tolerances.blast library/tolerance.blast \
    tests/compiler/keys.blast tests/compiler/sets.blast tests/compiler/bitsets.blast tests/compiler/unique.blast \
    tests/compiler/table-edits.blast tests/compiler/slices.blast tests/compiler/slice-lengths.blast tests/compiler/portions.blast tests/compiler/tally.blast \
    tests/compiler/index-by.blast tests/compiler/partition.blast tests/compiler/reject.blast tests/compiler/one.blast \
    tests/compiler/scan.blast tests/compiler/appends.blast tests/compiler/json-input.blast tests/compiler/decoding.blast \
    tests/compiler/arguments.blast tests/compiler/http.blast tests/compiler/workers.blast tests/compiler/settled.blast \
    tests/compiler/cancellation.blast tests/compiler/batches.blast tests/compiler/captures.blast tests/compiler/functions.blast \
    tests/compiler/iteration.blast tests/compiler/cursors.blast tests/compiler/blocks.blast tests/compiler/block-fields.blast \
    tests/compiler/query-blocks.blast tests/compiler/selected-keys.blast tests/compiler/find-map.blast \
    tests/compiler/group-totals.blast tests/compiler/group-fractions.blast \
    tests/compiler/cursor-queries.blast tests/compiler/steps.blast \
    tests/compiler/sequences.blast tests/compiler/pairs.blast tests/compiler/windows.blast \
    tests/compiler/parallel-cursors.blast tests/compiler/cursor-groups.blast \
    tests/compiler/parallel-buffers.blast tests/compiler/type-defaults.blast \
    tests/compiler/interfaces.blast tests/compiler/method-types.blast tests/compiler/async-methods.blast \
    tests/compiler/concat.blast tests/compiler/list-spread.blast tests/compiler/number-parameters.blast \
    tests/compiler/case-bindings.blast tests/compiler/list-bindings.blast tests/compiler/list-patterns.blast \
    tests/compiler/list-literals.blast tests/compiler/case-values.blast tests/compiler/variants.blast \
    tests/compiler/record-values.blast tests/compiler/record-match.blast tests/compiler/nested-fields.blast tests/compiler/list-fields.blast \
    tests/compiler/nested-lists.blast \
    tests/compiler/list-inputs.blast \
    tests/compiler/conditional-values.blast tests/compiler/branch-locals.blast \
    tests/compiler/fractions.blast tests/compiler/fraction-order.blast \
    tests/compiler/wide-numbers.blast tests/compiler/float-errors.blast tests/compiler/float-products.blast \
    tests/compiler/roots.blast tests/compiler/frames.blast tests/compiler/buffer-views.blast \
    tests/compiler/slots.blast tests/compiler/temporary-numbers.blast tests/compiler/parse-integer.blast \
    tests/compiler/parsing.blast \
    tests/compiler/grouping.blast tests/compiler/optional-paths.blast \
    tests/compiler/unit-defaults.blast tests/compiler/terminal.blast tests/compiler/projections.blast \
    tests/compiler/methods.blast tests/compiler/assignments.blast tests/compiler/first-input.blast \
    tests/compiler/lazy-edits.blast tests/compiler/chain-presence.blast tests/compiler/field-presence.blast tests/compiler/comparisons.blast tests/compiler/case-names.blast \
    tests/compiler/compression.blast tests/compiler/compressed-json.blast \
    tests/compiler/lazy.blast tests/compiler/calendar.blast tests/compiler/tensor.blast tests/compiler/tensor-arithmetic.blast \
    tests/compiler/tensor-reductions.blast tests/compiler/tensor-probabilities.blast tests/compiler/strides.blast \
    library/time_tests.blast library/delays_tests.blast tests/compiler/ticks.blast \
    examples/history.blast examples/classifier.blast bench/replay.blast; do
    instrument "$sanitizer" "$program" test
    BLAST_THREADS=8 "$work/instrumented" > "$work/out" 2> "$work/error" || { cat "$work/error" >&2; exit 1; }
    test ! -s "$work/out" && test ! -s "$work/error" || { cat "$work/out" "$work/error" >&2; exit 1; }
    printf 'Checked %s under %s sanitizer.\n' "$program" "$sanitizer"
  done
  instrument "$sanitizer" tests/compiler/writers.blast test
  mkdir "$work/writers-$sanitizer"
  (
    cd "$work/writers-$sanitizer"
    BLAST_THREADS=8 "$work/instrumented" > "$work/out" 2> "$work/error" || { cat "$work/error" >&2; exit 1; }
  )
  test ! -s "$work/out" && test ! -s "$work/error" || { cat "$work/out" "$work/error" >&2; exit 1; }
  printf 'Checked structured output and competing file writers under %s sanitizer.\n' "$sanitizer"
  check_thread_start -O1 -g -fno-omit-frame-pointer -fsanitize="$checks" -fno-sanitize-recover=all
  printf 'Checked recovery from failed thread creation under %s sanitizer.\n' "$sanitizer"
done
for name in queries collections generics stacks conditional conditions errors visibility records enums variants presence nonempty regex strings ranges floats ordering quantities statistics binary utf8 url json; do
  instrument address "tests/compiler/$name.blast" test
  BLAST_THREADS=4 "$work/instrumented" > "$work/out" 2> "$work/error" || { cat "$work/error" >&2; exit 1; }
  test ! -s "$work/out" && test ! -s "$work/error" || { cat "$work/out" "$work/error" >&2; exit 1; }
  printf 'Checked %s through instrumented portable code.\n' "$name"
done

instrument address tests/runtime/store.blast
/bin/sh tests/check-store.sh "$work/instrumented"

instrument address tests/runtime/database.blast
/bin/sh tests/check-database.sh "$work/instrumented"

/bin/sh tests/check-tls.sh --if-available --sanitize

instrument address examples/board
/bin/sh tests/check-board.sh "$work/instrumented"
instrument address examples/workspace/apps/player-cli
mv "$work/instrumented" "$work/player-cli"
instrument address examples/workspace/apps/player-api
/bin/sh tests/check-players.sh "$work/player-cli" "$work/instrumented"
instrument address examples/workspace/apps/time-trial
/bin/sh tests/check-trial.sh "$work/instrumented"

instrument address compiler/src/main.blast
BLASTC="$work/instrumented" /bin/sh tests/check-editor.sh

./blast build tests/runtime/document-fixtures.blast -o "$work/fixtures" >/dev/null
instrument address tests/compiler/documents.blast test
mkdir "$work/documents"
(
  cd "$work/documents"
  "$work/fixtures"
  ln -s one.json reports/link.json
  ln -s nowhere reports/broken
  "$work/instrumented" > "$work/out" 2> "$work/error" || { cat "$work/error" >&2; exit 1; }
)
test ! -s "$work/out" && test ! -s "$work/error" || { cat "$work/out" "$work/error" >&2; exit 1; }
printf '%s\n' 'Checked the file readers and their error paths under address and undefined behavior sanitizers.'
