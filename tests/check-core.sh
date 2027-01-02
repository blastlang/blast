#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
compiler=$(blast_require_compiler "$PWD")
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-core.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

./blast test tests/compiler/collections.blast
./blast test tests/compiler/cli.blast
./blast test tests/compiler/handler-names.blast
./blast verify --json tests/compiler/test-helpers.blast > "$work/helpers"
grep -Fq '"testCount":6' "$work/helpers"
./blast emit tests/compiler/test-helpers.blast > "$work/helper-code"
if grep -Eq 'blast_test|blast_f[0-9]+|bl_expected|asserted' "$work/helper-code"; then exit 1; fi

# A helper belongs to its caller. Its predicates are outside the code under test.
mkdir "$work/checks"
cat > "$work/checks/assertions.blast" <<'BLAST'
export default test func same<T>(actual: T, expected: T)
  expect(actual).toEqual(expected)
end

export test func positive?(n: int)
  same(n > 0, true)

  return n > 0
end
BLAST
cat > "$work/checks/main.blast" <<'BLAST'
import "./assertions" same, { positive? }

func accepts?(n: int)
  return n > 0
end

test "both sides" do
  same(accepts?(0), false)
  same(accepts?(1), true)
  positive?(1)
end
BLAST
./blast verify --json --mutate "$work/checks/main.blast" > "$work/checked"
grep -Fq '"testCount":1' "$work/checked"
for value in true false; do
  grep -Fq '"name":"accepts?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/checked"
done
if grep -Fq '"name":"positive?"' "$work/checked"; then exit 1; fi

# An untaken assertion in a helper leaves a fresh test empty.
cat > "$work/checks/empty.blast" <<'BLAST'
test func maybe(flag: bool)
  if flag
    expect(flag).toEqual(true)
  end
end

test "first" do
  maybe(true)
end

test "empty" do
  maybe(false)
end
BLAST
code=0
./blast test --json "$work/checks/empty.blast" > "$work/empty" || code=$?
test "$code" = 1
grep -Fq '"code":"BLAST_EMPTY_TEST"' "$work/empty"
grep -Fq '"function":"empty"' "$work/empty"

cat > "$work/checks/report.blast" <<'BLAST'
import "./assertions" same

test "wrong answer" do
  try
    same(8, 9)
  catch
    expect(1 + 1).toEqual(2)
  end
end
BLAST
code=0
./blast verify --json "$work/checks/report.blast" > "$work/wrong" || code=$?
test "$code" = 1
grep -Fq '"code":"BLAST_ASSERT"' "$work/wrong"
grep -Fq '"file":"assertions.blast","line":2' "$work/wrong"
grep -Fq '"file":"report.blast","line":5' "$work/wrong"

check_difference() {
  cat > "$work/checks/difference.blast" <<BLAST
import "std:bytes" { pack }

test "offset" do
  expect($1).toEqual($2)
end
BLAST
  result=0
  ./blast test --json "$work/checks/difference.blast" > "$work/wrong" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/error"
  grep -Fq '"stage":"runtime","code":"BLAST_ASSERT"' "$work/wrong"
  grep -Fq "\"message\":\"First difference at byte offset $3 (expected length $4, actual length $5).\"" "$work/wrong"
  grep -Fq '"file":"difference.blast","line":4' "$work/wrong"
}
check_difference 'pack([0, 255, 7])' 'pack([0, 255, 8])' 2 3 3
check_difference 'pack([])' 'pack([0])' 0 1 0
check_difference 'pack([255, 2])' 'pack([255])' 1 1 2
check_difference '"🎁"' '"🎃"' 3 4 4
check_difference '"abcdefgh\u0000T"' '"abcdefgh\u0000est"' 9 12 10
check_difference '"private phrase"' '"other"' 0 5 14
if grep -Fq 'private phrase' "$work/wrong"; then exit 1; fi

./blast test tests/compiler/expect-errors.blast
./blast test tests/compiler/tolerances.blast
./blast test tests/compiler/bigint.blast
./blast test tests/compiler/combinatorics.blast
./blast test tests/compiler/linalg.blast
./blast test --mutate=entry --json std:linalg > "$work/linalg.json"
for value in true false; do
  grep -Fq '"name":"QR.fullRank?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/linalg.json"
done
./blast examples/alignment.blast > "$work/position"
printf '%s\n' '{"x":787,"y":306}' > "$work/expected-position"
cmp "$work/expected-position" "$work/position"

./blast test tests/compiler/signal.blast
./blast test --mutate=entry --json std:signal > "$work/signal.json"
for value in true false; do
  grep -Fq '"name":"supported?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/signal.json"
done
printf 'value\n8\n11\n8\n5\n1\n1\n1\n1\n' > "$work/sensor.csv"
./blast examples/vibration.blast --rate 800 --size 4 "$work/sensor.csv" > "$work/readings"
cat > "$work/peaks" <<'OUTPUT'
{"frame":0,"peak":{"bin":1,"frequency":"200 Hz","amplitude":3}}
{"frame":1,"peak":null}
OUTPUT
cmp "$work/peaks" "$work/readings"
printf 'value\n1\n' > "$work/short.tsv"
code=0
./blast examples/vibration.blast --rate 11 --size 4 "$work/short.tsv" > "$work/out" 2> "$work/err" || code=$?
test "$code" = 2
test ! -s "$work/out"
grep -Fxq 'Expected 4 readings in frame 0, got 1.' "$work/err"
./blast test tests/compiler/complex.blast
./blast test --mutate=entry --json std:complex > "$work/complex.json"
for value in true false; do
  grep -Fq '"name":"Complex.zero?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/complex.json"
done
./blast test --mutate --json std:bigint > "$work/bigint.json"
grep -Fq '"testCount":2' "$work/bigint.json"
for name in 'zero?' 'negative?' 'positive?' 'even?' 'odd?'; do
  for value in true false; do
    grep -Fq '"name":"BigInt.'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/bigint.json"
  done
done
for option in '--frozen' '--package example'; do
  code=0
  ./blast test --json $option std:bigint >"$work/out" 2>"$work/err" || code=$?
  test "$code" = 1
  test ! -s "$work/out"
  grep -Fq '"code":"BLAST_MANIFEST"' "$work/err"
done

# The source name, hash and exports must agree for both phases of
# verification and for inspection, including nested module names.
./blast check --json std:files/xml > "$work/std-check"
grep -Fq '"stage":"check","file":"std:files/xml"' "$work/std-check"
source=$(sed -n 's/.*"source":"\([0-9a-f]*\)".*/\1/p' "$work/std-check")
test "${#source}" = 64
./blast graph --json std:files/xml > "$work/std-graph"
grep -Fq '"entry":"std:files/xml","source":"'"$source"'"' "$work/std-graph"
grep -Fq '"exports":["encodeXML"]' "$work/std-graph"
for action in test verify; do
  ./blast "$action" --json std:files/xml > "$work/std-$action"
  grep -Fq '"file":"std:files/xml","source":"'"$source"'","testCount":1' "$work/std-$action"
done
grep -Fq '"build":"native"' "$work/std-verify"

for action in check graph test verify; do
  code=0
  ./blast "$action" --json --frozen std:files/xml > "$work/out" 2> "$work/err" || code=$?
  test "$code" = 1
  test ! -s "$work/out"
  grep -Fq '"code":"BLAST_MANIFEST"' "$work/err"

  code=0
  ./blast "$action" --json std:unknown/module > "$work/out" 2> "$work/err" || code=$?
  test "$code" = 1
  test ! -s "$work/out"
  grep -Fq '"code":"BLAST_PROVIDER"' "$work/err"
done

# Importing a library must never turn a missing test suite into a pass.
cat > "$work/main.blast" <<'BLAST'
import "std:bigint" { bigInt }
import "std:random" { random }

print(bigInt(10).toText())
BLAST
for action in test verify; do
  code=0
  ./blast "$action" --json "$work/main.blast" >"$work/out" 2>"$work/err" || code=$?
  test "$code" = 2
  test ! -s "$work/out"
  grep -Fq '"code":"BLAST_NO_TESTS"' "$work/err"
done

cat >> "$work/main.blast" <<'BLAST'

test "local count" do
  expect(bigInt(3).multiply(bigInt(4)).toInt()).toEqual(12)
end
BLAST
for action in test verify; do
  ./blast "$action" --json "$work/main.blast" > "$work/out"
  grep -Fq '"testCount":1,"tests":["local count"]' "$work/out"
  grep -Fq '"mutations":[]' "$work/out"
  code=0
  ./blast "$action" --json --mutate "$work/main.blast" > "$work/out" || code=$?
  test "$code" = 1
  grep -Fq '"testCount":1,"tests":["local count"]' "$work/out"
  grep -Fq '"mutations":[]' "$work/out"
  grep -Fq '"code":"BLAST_NO_MUTATIONS"' "$work/out"
done

./blast test tests/compiler/random.blast
./blast test --mutate=entry --json std:bigint > "$work/entry-bigint.json"
sed 's/"mutationScope":"entry",//' "$work/entry-bigint.json" | cmp - "$work/bigint.json"
mkdir "$work/scope"
cat > "$work/scope/lib.blast" <<'BLAST'
export func approved?(n: int)
  return n === 1
end

test "library" do
  expect(approved?(1)).toEqual(true)
end
BLAST
cat > "$work/scope/main.blast" <<'BLAST'
import "./lib" { approved? as allowed? }

func same?<T>(left: T, right: T)
  return left === right
end

test "entry" do
  expect(allowed?(1)).toEqual(true)
  expect(same?(1, 1)).toEqual(true)
  expect(same?("a", "b")).toEqual(false)
end
BLAST
for action in test verify; do
  ./blast "$action" --mutate=entry --json "$work/scope/main.blast" > "$work/entry.json"
  grep -Fq '"testCount":2,"tests":["library","entry"]' "$work/entry.json"
  grep -Fq '"mutationScope":"entry"' "$work/entry.json"
  for value in true false; do
    grep -Fq '"name":"same?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/entry.json"
  done
  if grep -Fq '"name":"approved?"' "$work/entry.json"; then exit 1; fi
  result=0
  ./blast "$action" --mutate --json "$work/scope/main.blast" > "$work/all.json" || result=$?
  test "$result" = 1
  grep -Fq '"name":"approved?","returns":true,"verdict":"survived"' "$work/all.json"
done

# A surviving substitution has no failing assertion to identify its module.
scope="$work/site-wide"
mkdir "$scope"
cat > "$scope/Stock level.blast" <<'BLAST'
export func ready?(n: int)
  return n > 0
end
BLAST
cat > "$scope/Below zéro.blast" <<'BLAST'
const limit = 0

export func ready?(n: int)
  return n < limit
end
BLAST
cat > "$scope/main.blast" <<'BLAST'
import "./Stock level" { ready? as inStock? }
import "./Below zéro" { ready? as belowZero? }

test "one side of each rule" do
  expect(inStock?(2)).toEqual(true)
  expect(belowZero?(2)).toEqual(false)
end
BLAST
cat > "$work/sites" <<'EXPECTED'
1 test block(s) passed.
  ready? returning true · survived · Stock level.blast:1:13
  ready? returning false · caught · Stock level.blast:1:13
  ready? returning true · caught · Below zéro.blast:3:13
  ready? returning false · survived · Below zéro.blast:3:13
EXPECTED
result=0
./blast test --mutate "$scope/main.blast" > "$work/human" || result=$?
test "$result" = 1
cmp "$work/sites" "$work/human"
for action in test verify; do
  result=0
  ./blast "$action" --mutate --json "$scope/main.blast" > "$work/sites.json" || result=$?
  test "$result" = 1
  grep -Fq '"name":"ready?","returns":true,"verdict":"survived","failure":null,"definition":{"file":"Stock level.blast","line":1,"column":13}' "$work/sites.json"
  grep -Fq '"name":"ready?","returns":false,"verdict":"survived","failure":null,"definition":{"file":"Below zéro.blast","line":3,"column":13}' "$work/sites.json"
done

printf '%s\n' 'test "dependency failure" do' '  expect(approved?(1)).toEqual(false)' 'end' >> "$work/scope/lib.blast"
result=0
./blast test --mutate=entry --json "$work/scope/main.blast" > "$work/entry.json" || result=$?
test "$result" = 1
grep -Fq '"mutationScope":"entry","mutations":[],"failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/entry.json"
grep -Fq '"file":"lib.blast"' "$work/entry.json"
for args in 'test --mutate --mutate=entry' 'verify --mutate=entry --mutate' 'test --mutate=bad' 'check --mutate=entry'; do
  result=0
  ./blast $args examples/dispatch.blast > "$work/out" 2> "$work/err" || result=$?
  test "$result" = 2
  test ! -s "$work/out"
  grep -Eq 'Choose one mutation scope|Unknown option|Use --mutate with test or verify' "$work/err"
done
./blast test --mutate --json library/random.blast > "$work/random.json"
for value in true false; do
  grep -Fq '"name":"within?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/random.json"
done
./blast test tests/compiler/concat.blast
./blast test --mutate --json tests/compiler/list-spread.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"framed?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test tests/compiler/number-parameters.blast
./blast test --mutate --json tests/compiler/table-edits.blast > "$work/edits.json"
for value in true false; do
  grep -Fq '"name":"matches?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/edits.json"
done
./blast test --mutate --json tests/compiler/control.blast > "$work/control.json"
for value in true false; do
  grep -Fq '"name":"zero?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/control.json"
done
./blast test tests/compiler/reductions.blast
./blast test tests/compiler/scans.blast
./blast test tests/compiler/windows.blast
./blast test tests/compiler/unique.blast
./blast test tests/compiler/tally.blast
./blast test tests/compiler/index-by.blast
./blast test --mutate --json tests/compiler/search.blast > "$work/search.json"
for name in 'ready?' 'second?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/search.json"
  done
done
./blast test tests/compiler/slices.blast
./blast test tests/compiler/portions.blast
./blast test tests/compiler/steps.blast
./blast examples/sequence.blast > "$work/hot"
printf '%s\n' '["east","north"]' | cmp - "$work/hot"
./blast graph --json examples/sequence.blast > "$work/sequence.graph"
grep -Fq '"from":"std:sequence","bindings":[]' "$work/sequence.graph"
./blast test --mutate --json tests/compiler/sequences.blast > "$work/sequence.json"
for name in 'divisible?' 'keepPosition?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/sequence.json"
  done
done
./blast test --mutate --json library/range_tests.blast > "$work/offsets.json"
for name in rt_rangeEmpty rt_rangeContains validOffset; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/offsets.json"
  done
done
./blast test tests/compiler/sorting.blast

mkdir -p "$work/faults/bootstrap"
cp blast "$work/faults"
cp bootstrap/*.sh "$work/faults/bootstrap"
cp -R library "$work/faults"

# An inferred partition needs the same two public fields as a named one.
printf '%s\n' 'printJSON([1].partition { |n| n > 0 })' > "$work/partition.blast"
./blast graph --json "$work/partition.blast" > "$work/partition.graph"
grep -Fq '"from":"std:collections","bindings":[]' "$work/partition.graph"
sed -e 's/^  matched: C$/  pending: C/' -e 's/^  rest: C$/  matched: C/' -e 's/^  pending: C$/  rest: C/' \
  library/collections.blast > "$work/faults/library/collections.blast"
result=0
BLASTC="$compiler" "$work/faults/blast" check --json "$work/partition.blast" > "$work/report" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
grep -Fq '"code":"BLAST_PROVIDER"' "$work/error"
grep -Fq 'The std:collections Partition type does not match this compiler.' "$work/error"
cp library/collections.blast "$work/faults/library/"

# The operator must refuse a method that can write to its receiver.
sed 's/^  func remainder(divisor: BigInt)/  mut func remainder(divisor: BigInt)/' library/bigint.blast > "$work/faults/library/bigint.blast"
printf '%s\n' 'import "std:bigint" { bigInt }' 'print(bigInt(2) % 3)' > "$work/operator.blast"
result=0
BLASTC="$compiler" "$work/faults/blast" check --json "$work/operator.blast" > "$work/report" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
grep -Fq '"code":"BLAST_PROVIDER"' "$work/error"
grep -Fq 'The big integer library does not match this compiler.' "$work/error"
cp library/bigint.blast "$work/faults/library/"

sed '/^func readColumn(/s/field: text)/field: text, extra: int = 0)/' library/calendar.blast > "$work/faults/library/calendar.blast"
printf '%s\n' 'import "std:calendar" { Date }' 'import "std:files" { readRecords }' \
  'type Row' '  recorded: Date' 'end' 'const rows: Row[] = readRecords("dates.csv")' > "$work/dates.blast"
result=0
BLASTC="$compiler" "$work/faults/blast" check --json "$work/dates.blast" > "$work/report" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
grep -Fq '"code":"BLAST_PROVIDER"' "$work/error"
grep -Fq 'The calendar library does not match this compiler.' "$work/error"
cp library/calendar.blast "$work/faults/library/"
BLASTC="$compiler" "$work/faults/blast" check --json "$work/dates.blast" > "$work/report"
grep -Fq '"ok":true' "$work/report"

sed '/^func columns(/s/(names: text/(mut names: text/' library/streams.blast > "$work/faults/library/streams.blast"
printf '%s\n' 'import "std:streams" { records }' 'type Row' '  id: text' 'end' \
  'printJSON(records<Row>("items.csv").next())' > "$work/columns.blast"
result=0
BLASTC="$compiler" "$work/faults/blast" check --json "$work/columns.blast" > "$work/report" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
grep -Fq '"code":"BLAST_PROVIDER"' "$work/error"
grep -Fq 'The stream library does not match this compiler.' "$work/error"
cp library/streams.blast "$work/faults/library/"
BLASTC="$compiler" "$work/faults/blast" check --json "$work/columns.blast" > "$work/report"
grep -Fq '"ok":true' "$work/report"

# The normal library calls can still supply the default for the extra
# parameter. A direct column writer has to reject this signature.
printf '%s\n' 'import "std:files" { writeData }' 'type Row' '  title: text' '  tag: JSON' 'end' \
  'writeData("names.csv", [Row(title: "Oak", tag: JSON(1))])' > "$work/export.blast"
for helper in quoted cell; do
  sed "/^func $helper(/s/): text/, extra: int = 0): text/" library/formats/column_output.blast > "$work/faults/library/formats/column_output.blast"
  result=0
  BLASTC="$compiler" "$work/faults/blast" check --json "$work/export.blast" > "$work/report" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
  grep -Fq '"code":"BLAST_PROVIDER"' "$work/error"
  grep -Fq 'The file library does not match this compiler.' "$work/error"
done
cp library/formats/column_output.blast "$work/faults/library/formats/"
BLASTC="$compiler" "$work/faults/blast" check --json "$work/export.blast" > "$work/report"
grep -Fq '"ok":true' "$work/report"

# Date formatting may write only to the destination. Keep the ordinary
# library calls valid and change only the compiler-facing entry point.
printf '%s\n' 'import "std:calendar" { Date, date }' 'import "std:files" { writeData }' \
  'type Row' '  paid: Date' 'end' 'writeData("paid.csv", [Row(paid: date(2024, 2, 29))])' > "$work/paid.blast"
for signature in 'out: text, input: Date' 'out: text, mut input: Date' 'mut out: text, mut input: Date'; do
  sed 's/appendDate/formatDate/g' library/calendar.blast > "$work/faults/library/calendar.blast"
  printf '\nfunc appendDate(%s)\nend\n' "$signature" >> "$work/faults/library/calendar.blast"
  result=0
  BLASTC="$compiler" "$work/faults/blast" check --json "$work/paid.blast" > "$work/report" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
  grep -Fq '"code":"BLAST_PROVIDER"' "$work/error"
  grep -Fq 'The calendar library does not match this compiler.' "$work/error"
done
cp library/calendar.blast "$work/faults/library/"
BLASTC="$compiler" "$work/faults/blast" check --json "$work/paid.blast" > "$work/report"
grep -Fq '"ok":true' "$work/report"

# A defaulted field leaves ordinary constructors valid but moves the
# signal read by the HTTP listener. No parallel(cancel:) call is needed.
printf '%s\n' 'import "std:async" { cancellation }' 'import "std:http" { Server, plain }' \
  'Server(port: 0).serve(until: cancellation()) { |request| plain(request.path) }' > "$work/stop.blast"
awk '{ print } /^export type Cancellation$/ { print "  private marker: int = 7" }' \
  library/async.blast > "$work/faults/library/async.blast"
result=0
BLASTC="$compiler" "$work/faults/blast" check --json "$work/stop.blast" > "$work/report" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
grep -Fq '"code":"BLAST_PROVIDER"' "$work/error"
grep -Fq 'The std:async cancellation type does not match this compiler.' "$work/error"
cp library/async.blast "$work/faults/library/"
BLASTC="$compiler" "$work/faults/blast" check --json "$work/stop.blast" > "$work/report"
grep -Fq '"ok":true' "$work/report"

# Each swap preserves the field types. Reject the incompatible provider
# before running any program compiled against the public Error fields.
for record in CapturedError TraceFrame; do
  case "$record" in
    CapturedError) first=code; second=hint; reason='Keep the public Error fields in their declared order.' ;;
    TraceFrame) first=line; second=column; reason='End Error with an array of stack frames.' ;;
  esac
  awk -v record="$record" -v first="$first:" -v second="$second:" '
    $1=="type" { selected=$2==record }
    selected && $1==first { print "  " second " " $2; next }
    selected && $1==second { print "  " first " " $2; next }
    { print }
  ' library/errors.blast > "$work/faults/library/errors.blast"
  result=0
  BLASTC="$compiler" "$work/faults/blast" test --json tests/compiler/errors.blast > "$work/report" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
  grep -Fq '"stage":"types","diagnostics":[{"code":"BLAST_PROVIDER"' "$work/error"
  grep -Fq "$reason" "$work/error"
done
sed 's/message: text, code: text, hint: text/code: text, message: text, hint: text/' \
  library/errors.blast > "$work/faults/library/errors.blast"
result=0
BLASTC="$compiler" "$work/faults/blast" test --json tests/compiler/errors.blast > "$work/report" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
grep -Fq '"code":"BLAST_PROVIDER"' "$work/error"
grep -Fq 'Keep the application error arguments in their declared order.' "$work/error"
sed 's/current: CapturedError, earlier: CapturedError/earlier: CapturedError, current: CapturedError/' \
  library/errors.blast > "$work/faults/library/errors.blast"
result=0
BLASTC="$compiler" "$work/faults/blast" test --json tests/compiler/errors.blast > "$work/report" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/report" || { cat "$work/report" "$work/error" >&2; exit 1; }
grep -Fq '"stage":"types","diagnostics":[{"code":"BLAST_PROVIDER"' "$work/error"
grep -Fq 'Pass the cleanup error before the earlier error.' "$work/error"
cp library/errors.blast "$work/faults/library/"

# Reject each broken comparison at the assertion that exposes it.
for fault in word tail; do
  case "$fault" in
    word)
      edit='s/left.i64LE(i) === right.i64LE(i)/true/'
      check='each planted byte is the first difference'
      ;;
    tail)
      edit='s/while i < limit /while i < limit - 1 /'
      check='first difference uses byte offsets'
      ;;
  esac
  sed "$edit" library/binary.blast > "$work/faults/library/binary.blast"
  result=0
  BLASTC="$compiler" "$work/faults/blast" test --json tests/compiler/binary.blast > "$work/report" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/error" || { cat "$work/report" "$work/error" >&2; exit 1; }
  grep -Fq '"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  grep -Fq '"function":"'"$check" "$work/report"
done
cp library/binary.blast "$work/faults/library/"

# Change only the private sorting module. Each variant must compile, run
# and fail the independent rank check through the public query syntax.
for fault in ties reverse sign; do
  case "$fault" in
    ties) edit='s/b > a : b < a/b >= a : b <= a/' ;;
    reverse) edit='s/count - i - 1/i/' ;;
    sign) edit='s/const sign = narrow ? 0 : -9223372036854775808/const sign = 0/' ;;
  esac
  sed "$edit" library/sort.blast > "$work/faults/library/sort.blast"
  result=0
  BLASTC="$compiler" "$work/faults/blast" test --json tests/compiler/sorting.blast > "$work/report" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/error" || { cat "$work/error" "$work/report" >&2; exit 1; }
  grep -Fq '"failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  if [ "$fault" = sign ]; then
    grep -Fq '"function":"integer ordering agrees with independent ranks around the algorithm boundary"' "$work/report"
  else
    grep -Fq '"function":"both directions put every original row at its independently computed rank"' "$work/report"
  fi
done

# Ask the private size check for the byte count without requesting any
# actual storage. A rejected count must be a runtime allocation failure.
printf '%s\n' 'import "std:perf" { heapAllocs }' 'print(heapAllocs())' > "$work/count.blast"
for length in 1152921504606846971 1152921504606846972 -1 -9223372036854775808; do
  sed "s/return acquireWord(wordAddress(runtimeState(), allocations))/return bl_byte_count(0, $length)/" library/heap.blast > "$work/faults/library/heap.blast"
  BLASTC="$compiler" "$work/faults/blast" build "$work/count.blast" -o "$work/count-$length" >/dev/null

  result=0
  "$work/count-$length" > "$work/output" 2> "$work/error" || result=$?
  if [ "$length" = 1152921504606846971 ]; then
    test "$result" = 0 && test ! -s "$work/error" || { cat "$work/error" >&2; exit 1; }
    printf '%s\n' 9223372036854775768 | cmp - "$work/output"
  else
    test "$result" = 70 && test ! -s "$work/output" || { cat "$work/output" "$work/error" >&2; exit 1; }
    printf '%s\n' 'BLAST_MEMORY allocation' | cmp - "$work/error"
  fi
done

# Inject one outstanding counter at a time after all workers have joined.
# Either a leaked object or an incorrect byte balance must fail the audit.
cat > "$work/pool.blast" <<'BLAST'
async func double(n: int): int
  return n * 2
end

const values = await parallel([1, 2, 3, 4]) { |n| double(n) }

print(values[3])
BLAST
for index in 4 5; do
  awk -v word="$index" '
    /^  if bl_unreleased\(\) !== 0$/ {
      print "  writeWord(runtimeState(), " word ", 1)"
      found++
    }
    {print}
    END {if (found != 1) exit 1}
  ' library/heap.blast > "$work/faults/library/heap.blast"
  for mode in count pool; do
    program="$work/held-$index-$mode"
    BLASTC="$compiler" "$work/faults/blast" build "$work/$mode.blast" -o "$program" >/dev/null
    result=0
    BLAST_THREADS=4 "$program" > "$work/output" 2> "$work/error" || result=$?
    test "$result" = 70 || { cat "$work/output" "$work/error" >&2; exit 1; }
    if [ "$mode" = pool ]; then printf '%s\n' 8 | cmp - "$work/output"; fi
    printf '%s\n' 'BLAST_MEMORY live objects' | cmp - "$work/error"
  done
done

program="$work/finish"
./blast build tests/compiler/exit.blast -o "$program" >/dev/null
for n in 0 1 23 70 126 128 254 255; do
  result=0
  "$program" "$n" > "$work/output" 2> "$work/error" || result=$?
  test "$result" = "$n" && test ! -s "$work/output" && test ! -s "$work/error" || { printf 'Exit failed for %s, got %s\n' "$n" "$result" >&2;exit 1; }
done
for n in -9223372036854775808 -1 256 9223372036854775807; do
  "$program" "$n" > "$work/output" 2> "$work/error"
  test ! -s "$work/error"
  printf 'BLAST_EXIT\n5\n' | cmp - "$work/output"
done

# A short write can stop in the middle of a scalar or leave just the
# newline. Limit each write to three bytes in the private runtime.
cp library/heap.blast library/sort.blast "$work/faults/library/"
sed 's/bl_write_chunk(fd, wordSum(data, at), n, line)/bl_write_chunk(fd, wordSum(data, at), n > 3 ? 3 : n, n === 0 ? line : 0)/' \
  library/output.blast > "$work/faults/library/output.blast"
if cmp -s library/output.blast "$work/faults/library/output.blast"; then
  printf '%s\n' 'The short write test did not change the output routine.' >&2
  exit 1
fi

./blast build tests/compiler/output.blast -o "$work/lines" >/dev/null
BLASTC="$compiler" "$work/faults/blast" build tests/compiler/output.blast -o "$work/short" >/dev/null
printf '\nstart:-9223372036854775808\n0\n9223372036854775807\nzero\000🚀\n0\n' > "$work/expected"
for program in "$work/lines" "$work/short"; do
  "$program" > "$work/output" 2> "$work/error"
  cmp "$work/expected" "$work/output"
  printf 'first\n\n' | cmp - "$work/error"

  for kind in integer text write json warn; do
    case "$kind" in
      integer) line=7 ;;
      text) line=9 ;;
      write) line=11 ;;
      json) line=13 ;;
      warn) line=15 ;;
    esac
    if [ "$kind" = warn ]; then
      "$program" "$kind" 2</dev/null > "$work/failure"
    else
      "$program" "$kind" 1</dev/null 2> "$work/failure"
    fi
    printf 'BLAST_IO %s 7\n' "$line" | cmp - "$work/failure"
  done
done

./blast test tests/compiler/constants.blast
./blast test tests/compiler/table-constants.blast
./blast test tests/compiler/constant-orders.blast
./blast test tests/compiler/constant-cases.blast
./blast test tests/compiler/constant-fields.blast
./blast test tests/compiler/constant-records.blast
./blast test tests/compiler/constant-reads.blast
./blast test tests/compiler/constant-updates.blast

cp tests/compiler/constant-records-data.blast "$work/records.blast"
cat > "$work/read-hidden.blast" <<'BLAST'
import "./records" { issued }

export const copy = issued.original
BLAST
for mode in check test; do
  result=0
  ./blast "$mode" "$work/read-hidden.blast" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" || exit 1
  printf '%s\n' 'read-hidden.blast:3:28 · BLAST_PRIVATE · The field original is private to its module.' | cmp - "$work/error"
done


cat > "$work/update-hidden.blast" <<'BLAST'
import "./records" { issued }

export const copy = issued.with(original: 94)
BLAST
for mode in check test; do
  result=0
  ./blast "$mode" "$work/update-hidden.blast" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" || exit 1
  printf '%s\n' 'update-hidden.blast:3:33 · BLAST_PRIVATE · The field original is private to its module.' | cmp - "$work/error"
done

./blast test tests/compiler/shared-ranges.blast
./blast test tests/compiler/constant-math.blast
./blast test tests/compiler/formula-defaults.blast
./blast test tests/compiler/optional-constants.blast
./blast test --mutate --json compiler/src/project/builtins_tests.blast > "$work/builtins.json"
for value in true false; do
  grep -Fq '"name":"testSource?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/builtins.json"
done
for value in true false; do
  grep -Fq '"name":"builtinImport","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/builtins.json"
done
./blast test --mutate --json tests/compiler/arguments.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"Options.accepts?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
result=0
./blast check --json tests/ui/arguments/typo.blast 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq '"text":"limit","verified":"types"' "$work/error"
./blast test tests/compiler/stacks.blast
./blast test --mutate --json compiler/src/check/analysis_tests.blast > "$work/analysis.json"
for name in 'capital?' needsResolution builtinImport settledGroup sortingQuery sequenceQuery 'sequenceProperty?' 'positionInput?' template eligible enclosed covers redundant concatenates 'concatenate?' ordered arithmeticKind callable 'Decl.callable?' 'matches?' 'cursorMethod?' 'implicitLoop?' emptyCall 'emptyMethod?' requested tagged nativeType managed simpleReturn reserved; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/analysis.json"
  done
done
./blast test --mutate --json compiler/src/check/constraint_tests.blast > "$work/report"
for name in constraintName opaque jsonParameter jsonRecordParameter orderedParameter numberParameter validNumber keyParameter validKey; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test tests/compiler/keys.blast
./blast test --mutate --json tests/compiler/sets.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"includesBoth?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/bitsets.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"overlap?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/functions.blast > "$work/report"
for name in 'positive?' 'Labels.accepts?' 'Labels.ready?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json examples/invoices.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"Invoice.paid?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast examples/invoices.blast > "$work/actual"
printf '%s\n' '{"Oak":19.95,"Elm":0}' > "$work/expected"
cmp "$work/expected" "$work/actual"

printf 'paidOn,customer,amount\n2024-02-29,Oak,0.10\n,Elm,1.25\n' > "$work/first.csv"
printf '%s\n' '{"customer":"Pine","amount":0,"paidOn":{"year":2000,"month":2,"day":29}}' \
  '{"customer":"Oak","amount":0.20,"paidOn":{"year":2024,"month":3,"day":1}}' > "$work/next.jsonl"
./blast examples/invoices.blast "$work/first.csv" "$work/next.jsonl" > "$work/actual"
printf '%s\n' '{"Oak":0.3,"Pine":0}' > "$work/expected"
cmp "$work/expected" "$work/actual"

printf '%s\n' '{"customer":"Elm","amount":99,"paidOn":{"year":2025,"month":2,"day":29}}' >> "$work/next.jsonl"
result=0
./blast examples/invoices.blast "$work/first.csv" "$work/next.jsonl" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
grep -Fq 'BLAST_FAILURE · Expected a Gregorian date at $[2].paidOn.' "$work/error"

cp examples/invoices.blast "$work/unparsed.blast"
printf '\n%s\n' 'const bad = Invoice(customer: "A", amount: 1.00, paidOn: "")' >> "$work/unparsed.blast"
result=0
./blast check "$work/unparsed.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
grep -Fq 'BLAST_TYPE · Expected Date?. Got text.' "$work/error"

./blast test --mutate --json examples/history.blast > "$work/report"
for name in History.undo History.redo restore; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test tests/compiler/conditional.blast
./blast test --mutate --json tests/compiler/nested-fields.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"eligible?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/record-match.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"usable?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/record-values.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"ok?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/case-values.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"available?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/case-bindings.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"ready?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/list-bindings.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"pair?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/list-fields.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"ready?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/nested-lists.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"accepted?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/list-inputs.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"separated?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/list-patterns.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"ends?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/list-literals.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"enabled?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/assignments.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"duplicate?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/first-input.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"accepted","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast tests/compiler/first-input.blast > "$work/received"
printf '%s\n' 1 2 3 4 4 | cmp - "$work/received"
./blast test --mutate --json tests/compiler/lazy-edits.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"first?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/conditions.blast > "$work/report"
for name in 'newItem?' advance replace; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json tests/compiler/inference.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"usable?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/generics.blast > "$work/report"
for name in 'Box.contains?' 'same?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json tests/compiler/interfaces.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"Part.available?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/method-types.blast > "$work/report"
for name in 'anyMatching?' 'Minimum.accepts?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json tests/compiler/type-defaults.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"populated?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/methods.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"Parcel.sameAs?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  grep -Fq '"name":"Window.advance","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/comparisons.blast > "$work/report"
for name in 'matches?' 'differs?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test tests/compiler/json.blast
./blast test tests/compiler/json-input.blast
./blast tests/runtime/json-escapes.blast
./blast test tests/compiler/decoding.blast
./blast test --mutate --json tests/compiler/recursive.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"number?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test compiler/src/check/symbols.blast
./blast build compiler/src/check/layout_tests.blast -o "$work/layouts"
BLAST_DIAGNOSTICS=editor "$work/layouts"
./blast test tests/compiler/url.blast
./blast test tests/compiler/ranges.blast
./blast test tests/compiler/floats.blast
./blast test tests/compiler/parsing.blast
./blast test --mutate --json tests/compiler/questions.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"aligned?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/ordering.blast > "$work/report"
for name in 'earlier?' 'Window.includes?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test tests/compiler/quantities.blast
./blast test tests/compiler/unit-defaults.blast
./blast test tests/compiler/terminal.blast
./blast test tests/compiler/binary.blast
./blast test --mutate --json tests/compiler/binary.blast > "$work/binary.json"
for value in true false; do
  grep -Fq '"name":"framed?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/binary.json"
done
./blast test tests/compiler/words.blast
./blast test library/words_tests.blast
./blast test tests/compiler/utf8.blast
./blast test tests/compiler/escapes.blast
./blast test tests/compiler/fill.blast
./blast test tests/compiler/narrow.blast
./blast test --mutate --json compiler/src/check/presence_tests.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"replaces?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/presence.blast > "$work/report"
for name in 'canShip?' 'available?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json tests/compiler/nonempty.blast > "$work/report"
for name in 'wraps?' finalFlag; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json tests/compiler/field-presence.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"canUse?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/chain-presence.blast > "$work/report"
for name in 'listed?' 'explicit?' 'priced?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json tests/compiler/optional-paths.blast > "$work/report"
for name in 'timed?' 'available?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json tests/compiler/enums.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"reversible?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/actions.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"urgent?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/case-names.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"paid?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/variants.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"moved?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/guards.blast > "$work/report"
for name in 'affordable?' 'positive?' 'priced?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json compiler/src/check/patterns.blast > "$work/report"
for name in apart coversValues 'coversList?' 'coversFields?' 'coversLiteral?' 'literalItem?' exact numericKind optional collectionSubject; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json tests/compiler/patterns.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"enabled?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast examples/lookup.blast > "$work/actual"
cat > "$work/expected" <<'RESULT'
{"name":"tea","status":"4.5"}
{"name":"coffee","status":"price pending"}
{"name":"water","status":"0"}
{"name":"cocoa","status":"unknown item"}
RESULT
cmp "$work/expected" "$work/actual"
./blast test tests/compiler/scan.blast
./blast test tests/compiler/unicode.blast
./blast test --mutate --json library/unicode.blast > "$work/report"
for name in 'ascii?' 'nearbyCased?' 'joined?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done

./blast test --mutate --json tests/compiler/flat-equality.blast > "$work/report"
for name in 'same?' 'different?' 'rocketPair?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
./blast test --mutate --json tests/compiler/strings.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"Cart.empty?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
./blast test --mutate --json tests/compiler/regex.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"validCode?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
test "$(grep -o '"verdict":' "$work/report" | wc -l | tr -d ' ')" = 2

# The source module belongs to the installation, regardless of the
# project's current directory, file names or inherited environment.
root=$PWD
mkdir "$work/library"
printf '%s\n' 'not a standard library' > "$work/library/regex.blast"
printf '%s\n' 'import "std:regex" { regex as pattern }' 'print(pattern("hi").matches?("high"))' > "$work/client.blast"
(
  cd "$work"
  export BLAST_LIBRARY="$work/library"
  test "$("$root/blast" client.blast)" = true
  "$root/blast" graph --json client.blast > graph
  grep -Fq '"path":"std:regex","package":null' graph
  grep -Fq '"path":"std:regex/compile","package":null' graph
  if grep -Fq "$root" graph; then exit 1; fi
)
./blast test tests/compiler/find-map.blast
./blast test --mutate=entry --json tests/compiler/partition.blast > "$work/partition.json"
for name in 'queued?' 'keep?' 'available?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/partition.json"
  done
done
./blast test --mutate --json tests/compiler/queries.blast > "$work/report"
for name in 'Order.free?' 'Order.costsMoreThan?' 'decision?' 'chargeable?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done

./blast test --mutate --json tests/compiler/cursor-queries.blast > "$work/report"
for name in 'hasZero?' 'Custom.contains?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done

./blast test --mutate --json tests/compiler/catches.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"accepts?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
for workers in 1 2 3 8 64; do
  BLAST_THREADS=$workers ./blast test tests/compiler/errors.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/catches.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/nested.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/table-edits.blast
done

# Even a successful recovery block cannot turn a test failure into a pass.
cat > "$work/assertion.blast" <<'BLAST'
test "failed expectation" do
  try
    expect(1).toEqual(2)
  catch
    expect(1 + 1).toEqual(2)
  end
end
BLAST
result=0
./blast test --json "$work/assertion.blast" > "$work/report" 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq '"code":"BLAST_ASSERT"' "$work/report"
grep -Fq '"line":3' "$work/report"
printf '%s\n' 'Core value, query and recovery contracts passed.'
