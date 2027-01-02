#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-language.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

./blast help > "$work/usage"
grep -Fq 'blast help [topic]' "$work/usage"

for topic in '?' 'text?' 'Ready2?' 'paid?' 'missing value'; do
  ./blast help "$topic" > "$work/lesson"
  grep -Fq 'Only nil means missing.' "$work/lesson"
  grep -Fq 'The ? belongs to the name.' "$work/lesson"
done

./blast help missing value > "$work/lesson"
grep -Fq 'A list whose items can be nil.' "$work/lesson"
./blast --help '??' > "$work/lesson"
grep -Fq 'Zero, false and empty text are present.' "$work/lesson"

# A package with the same name as the command is still runnable by path.
(
  tool="$PWD/blast"
  cd "$work"
  "$tool" new help > /dev/null
  "$tool" run help > "$work/greeting"
  printf '%s\n' 'Hello, Blast!' | cmp - "$work/greeting"
)

# Run the source the reader sees. Each expected line comes from the language rules.
help_example() {
  topic=$1
  shift
  ./blast help "$topic" > "$work/lesson"
  sed '1,/^Example$/d' "$work/lesson" > "$work/lesson.blast"
  test -s "$work/lesson.blast"
  ./blast "$work/lesson.blast" > "$work/answer"
  printf '%s\n' "$@" | cmp - "$work/answer"
}
help_example 'text?[]' 2 true true
help_example 'text[]?' 2 true true
help_example 'Score2?[]' 2 true true
help_example '?.' guest guest
help_example '??' 0 5
help_example '??=' 0 5
help_example 'present?' true false true
help_example '?:' free
help_example each '{"item":2,"i":0}' '{"item":5,"i":1}' '{"item":8,"i":2}'
help_example times 0 1 2
help_example eachBatch '[2,5]' '[8]'
help_example map '[4,10,16]'
help_example 'text[].map' '[3,4,3]'
help_example 'table.mapValues' '{"oak":4,"pine":10,"elm":16}'
help_example 'int[by text].findKey' '"pine"'
help_example 'int[by int].remove' '{"10":2,"30":8}'
help_example 'Range.take' '{"start":2,"stop":4,"inclusive":false}'
help_example 'range.drop' '{"start":4,"stop":4,"inclusive":true}'
help_example 'list.lazy' '[2,5]'
help_example 'table.windows' '[[{"key":"oak","value":2},{"key":"pine","value":5}],[{"key":"pine","value":5},{"key":"elm","value":8}]]'
help_example compact '[2,0]'
help_example 'list.scan' '[2,7,15]'
help_example join 'oak, pine, elm'

./blast help list > "$work/lesson"
grep -Fq 'Operations on int[]' "$work/lesson"
grep -Fq 'Change with mut' "$work/lesson"
grep -Fq 'dropLast  push  setAt' "$work/lesson"
./blast help 'int[by text].map' > "$work/lesson"
grep -Fq 'func map((int, text) => T): T[]' "$work/lesson"
./blast help 'text[].map' > "$work/lesson"
grep -Fq 'func map((text, int) => T): T[]' "$work/lesson"
./blast help 'int[by text].windows' > "$work/lesson"
grep -Fq 'Entry<text, int>[][]' "$work/lesson"

for bad in 'list.findKey' 'int[].keys' 'table.push' 'Range.mapValues' 'int[by bool]' '???' '9?[]' '!' '[]??' '???[]' 'a b?' 'missing value extra'; do
  result=0
  ./blast help "$bad" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 2 && test ! -s "$work/out" || exit 1
  grep -Fq 'Unknown help topic.' "$work/error"
done

# Resolve the installed source even outside a project. The import comes
# from help, while the leap day and the public signatures are fixed here.
(
  tool="$PWD/blast"
  cd "$work"

  "$tool" help std > modules
  grep -Fxq '  std:math' modules
  grep -Fxq '  std:streams' modules
  if grep -Eq 'std:internal|std:[a-z]+/' modules; then exit 1; fi

  "$tool" help std:math.abs > page
  grep -Fxq 'func abs(value: number): number' page

  "$tool" help std:streams.records > page
  grep -Fxq 'import "std:streams" { records }' page
  grep -Fxq 'export func records<T: JSONData>(path: text, rowLimit: int = 1_048_576): Records<T>' page

  "$tool" help std:streams.Reader > page
  grep -Fxq '  func Reader.readExactly(size: int): bytes?' page
  if grep -Eq 'cursor:|Reader\.(row|numbered)\(' page; then exit 1; fi

  "$tool" help std:collections.Queue.enqueue > page
  grep -Fxq '  mut func Queue.enqueue(value: T)' page
  "$tool" help std:terminal.Key.character > page
  grep -Fxq '  Key.character(value: text)' page

  "$tool" help std:calendar.Date.year > page
  grep -Fxq '  year: int' page
  "$tool" help std:calendar.parseDate > page
  head -n 1 page > leap.blast
  printf '%s\n' 'print(parseDate("2024-02-28").plusDays(1).iso())' >> leap.blast
  "$tool" leap.blast > day
  printf '%s\n' '2024-02-29' | cmp - day

  for bad in std:internal std:http/wire std:../unknown std:streams.unknown \
    std:streams.Reader.row std:streams.Reader.cursor std:streams..next std:streams.; do
    result=0
    "$tool" help "$bad" > out 2> error || result=$?
    test "$result" = 2 && test ! -s out && test -s error || exit 1
  done
)

./blast test --mutate=entry compiler/src/driver/help.blast

# Plain checks must report both success and failure without a writable
# temporary directory. Test paths, stdin, hints and a bundled source.
(
  export TMPDIR="$work/unavailable"
  printf '%s\n' 'print("hello")' > "$work/two words.blast"
  ./blast check "$work/two words.blast" > "$work/out"
  printf '%s · Syntax and types checked.\n' "$work/two words.blast" | cmp - "$work/out"
  ./blast check std:bigint > "$work/out"
  printf '%s\n' 'std:bigint · Syntax and types checked.' | cmp - "$work/out"

  ./blast check - > "$work/out" <<'BLAST'
func total(rate: int, cost: int): int return cost + rate * 3; end
func meets(x: int, y: int): bool return x + y * 3 >= 42; end
BLAST
  cmp - "$work/out" <<'EXPECTED'
- · Syntax and types checked.
The calculation in meets also appears in total. Consider total(y, x) if they should change together.
EXPECTED

  result=0
  ./blast check tests/ui/functions/optional.blast > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  cmp tests/ui/functions/optional.stderr "$work/error"
  test ! -e "$TMPDIR"
)

./blast test tests/compiler/conditional-values.blast
./blast test tests/compiler/branch-locals.blast
./blast test tests/compiler/records.blast
./blast test tests/compiler/visibility.blast
./blast test --mutate tests/compiler/grouping.blast
./blast test --mutate=entry --json compiler/src/lower/control.blast > "$work/control.json"
for value in true false; do
  grep -Fq '"name":"returnSite?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/control.json"
done
./blast test --mutate=entry --json compiler/src/lower/test_terms.blast > "$work/terms.json"
for name in 'scalarSyntax?' proven 'sameTerm?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/terms.json"
  done
done
./blast test --mutate=entry --json compiler/src/lower/test_values.blast > "$work/values.json"
for value in true false; do
  grep -Fq '"name":"fixedBody?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/values.json"
done
./blast build tests/runtime/grouping.blast -o "$work/groups" > /dev/null
"$work/groups" valid > "$work/grouped.blast"
./blast "$work/grouped.blast" > "$work/result"
printf '%s\n' 42 true 0 42 49 42 | cmp - "$work/result"

reject_nesting() {
  "$work/groups" "$1" > "$work/deep.blast"
  for action in check test; do
    result=0
    ./blast "$action" --json "$work/deep.blast" > "$work/out" 2> "$work/$action" || result=$?
    test "$result" = 1 && test ! -s "$work/out" &&
      grep -Fq '"file":"deep.blast","stage":"'"$2"'"' "$work/$action" &&
      grep -Fq '"code":"'"$3"'"' "$work/$action" &&
      grep -Fq '"line":'"$4"',"column":' "$work/$action" &&
      grep -Fq "$5" "$work/$action" || { cat "$work/out" "$work/$action" >&2; exit 1; }
  done
  cmp "$work/check" "$work/test"
}
reject_nesting missing syntax BLAST_SYNTAX 2 'Expected ).'
reject_nesting calls types BLAST_DEPTH 4 'nested too deeply'
reject_nesting same types BLAST_TAUTOLOGY 3 'independent expected value'
reject_nesting alias types BLAST_TAUTOLOGY 4 'independent expected value'
reject_nesting argument types BLAST_TAUTOLOGY 5 'independent expected value'

cp tests/compiler/meter.blast "$work/"
reject_private_access() {
  printf '%s\n' 'import "./meter" { Meter as Reading, meter }' 'let sample = meter("sample")' "$1" > "$work/access.blast"
  for action in check test; do
    result=0
    ./blast "$action" --json "$work/access.blast" > "$work/out" 2> "$work/error" || result=$?
    test "$result" = 1 && test ! -s "$work/out" &&
      grep -qF '"stage":"types"' "$work/error" &&
      grep -qF '"code":"BLAST_PRIVATE"' "$work/error" &&
      grep -qF '"line":3,"column":'"$2"'}' "$work/error" &&
      grep -qF "$3" "$work/error" || { cat "$work/out" "$work/error" >&2; exit 1; }
  done
}
reject_private_access 'print(sample.readings)' 14 'field readings'
reject_private_access 'for item of sample
  print(item)
end' 5 'method next'
reject_private_access 'sample.each do |item|
  print(item)
end' 1 'method next'
reject_private_access 'printJSON(sample.batches(2))' 18 'method next'
reject_private_access 'printJSON(sample.find { |n| n > 0 })' 18 'method next'
reject_private_access 'sample.eachBatch(2) do |items|
  printJSON(items)
end' 8 'method next'
reject_private_access 'const { readings: values } = sample' 9 'field readings'
reject_private_access 'printJSON([sample].map { |{ readings }| readings })' 29 'field readings'
reject_private_access 'const read: (Reading) => int = { |{ resets }| resets }' 37 'field resets'
reject_private_access 'const result = await parallel([sample]) do |{ resets }|
  return resets
end' 47 'field resets'
reject_private_access 'for { readings }, i of [sample]
  print(i)
end' 7 'field readings'
reject_private_access 'parallel for { resets } of [sample]
  print(resets)
end' 16 'field resets'
reject_private_access 'if const { resets } = [sample].first
  print(resets)
end' 12 'field resets'
reject_private_access 'sample.readings = [1]' 8 'field readings'
reject_private_access 'mut sample.readings.push(1)' 12 'field readings'
reject_private_access 'print([sample].first?.resets)' 23 'field resets'
reject_private_access 'mut sample.clear()' 12 'method clear'
reject_private_access 'print(sample.normalized(4))' 14 'method normalized'
reject_private_access 'print(toJSON(Reading(label: "a", readings: [])))' 14 'Meter has private fields'

cat > "$work/decision.blast" <<'END'
enum Choice<T>
  approved(value: T)
end

export func accept(choice: Choice<int>): text
  return text(choice)
end
END
printf '%s\n' 'import "./decision" { accept }' 'print(accept(.approved(value: 1)))' > "$work/choice.blast"
for action in check test; do
  result=0
  ./blast "$action" "$work/choice.blast" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  grep -Fxq 'choice.blast:2:14 · BLAST_PRIVATE · This enum is private to its module.' "$work/error"
done

printf '%s\n' 'import "./meter" { meter }' 'print(meter("sample").readins)' > "$work/typo.blast"
result=0
./blast check --json "$work/typo.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq '"code":"BLAST_FIELD"' "$work/error"
if grep -Fq 'readings' "$work/error"; then exit 1; fi

cat > "$work/sample.blast" <<'END'
export type Sample
  value: int

  func scale(by: int = 3): int
    return this.value * by
  end

  func offset(amount: int): int
    return this.value + amount
  end

  private func secret(): int
    return this.value
  end

  mut func increment(): int
    this.value += 1

    return this.value
  end

  async func fetch(): int
    return this.value
  end
end
END

check_method_edit() {
  printf '%s\n' 'import "./sample" { Sample }' 'import "std:collections" { stack, queue, set }' \
    'const row = Sample(value: 7)' "$1" > "$work/method.blast"
  result=0
  ./blast check --json "$work/method.blast" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  grep -Fq '"code":"'"${3:-BLAST_FIELD}"'"' "$work/error"
  if [ "${3:-}" = BLAST_TYPE ]; then
    grep -Fq '"message":"Expected a printable value' "$work/error"
  fi
  if [ -n "$2" ]; then
    grep -Fq '"text":"'"$2"'","verified":"types"' "$work/error"
  elif grep -Eq '"fix":|Call \.' "$work/error"; then
    cat "$work/error" >&2
    exit 1
  fi
}
check_method_edit 'print(row.scale)' 'scale()'
check_method_edit 'print(stack([1, 2]).length)' 'length()'
check_method_edit 'print(set([2, 2]).length)' 'length()'
check_method_edit 'printJSON(queue([1]).peek)' 'peek()'
check_method_edit 'print(row.offset)' '' BLAST_TYPE
check_method_edit 'print(row.secret)' ''
check_method_edit 'print(row.increment)' ''
check_method_edit 'print(row.fetch)' ''
check_method_edit 'const { scale } = row' ''

printf '%s\n' 'import "./sample" { Sample }' 'print(Sample(value: 7).scale())' \
  'const offset = Sample(value: 7).offset' 'print(offset(3))' > "$work/method.blast"
./blast "$work/method.blast" > "$work/out"
printf '21\n10\n' | cmp - "$work/out"

check_bad_label() {
  result=0
  ./blast check --json "$work/label.blast" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  grep -Fq '"code":"BLAST_FIELD"' "$work/error"
  grep -Fq "$1" "$work/error"
  if [ -n "${2:-}" ]; then
    grep -Fq '"text":"'"$2"'","verified":"types"' "$work/error"
  elif grep -Fq '"fix":' "$work/error"; then
    exit 1
  fi
}

printf '%s\n' 'import "./meter" { meter }' 'print(meter("sample").with(readins: [1]).label)' > "$work/label.blast"
check_bad_label 'No field named readins on Meter.'
if grep -Fq 'readings' "$work/error"; then exit 1; fi

printf '%s\n' 'import "./meter" { meter }' 'print(meter("sample").with(lable: "ok").label)' > "$work/label.blast"
check_bad_label 'Did you mean label?' label

cat > "$work/fields" <<'END'
type Bonus
  points: int
  paints: int = 0
end

const pointz = 7
const points = 99
END

check_bonus_label() {
  cat "$work/fields" > "$work/label.blast"
  printf '%s\n' "$1" >> "$work/label.blast"
  check_bad_label "$2" "${3:-}"
}
check_bonus_label 'print(Bonus(pointz).points)' 'Did you mean points?' 'points: pointz'
sed 's/Bonus(pointz)/Bonus(points: pointz)/' "$work/label.blast" > "$work/fixed.blast"
./blast "$work/fixed.blast" > "$work/out"
printf '7\n' | cmp - "$work/out"
check_bonus_label 'const b: Bonus = {pointz: 3}' 'Did you mean points?' points
check_bonus_label 'const b = Bonus(pointz: "3")' 'Did you mean points?'
check_bonus_label 'const b = Bonus(paints: 0, pints: 1)' 'Did you mean points?' points
check_bonus_label 'const b = Bonus(points: 3, pointz)' 'No field named pointz on Bonus."'
check_bonus_label 'const b = Bonus(pints: 1)' 'No field named pints on Bonus."'
check_bonus_label 'const b = Bonus(points: 1, points: 2)' 'Repeated field points.'

check_bonus_label 'print(Bonus(7, 2))' 'Choose from points, paints.'
check_bonus_label 'print(Bonus(7, paints: 2).points)' 'Add points: before this expression.' 'points: '
check_bonus_label 'const row = {score: 7, paints: 2}
print(Bonus(row.score, row.paints).points)' 'Add points: before this path.' 'points: '
check_bonus_label 'const row = {score: 7}
print(Bonus(row.score).points)' 'Give this value an explicit field name.'
check_bonus_label 'const row = {score: "tea", paints: 2}
print(Bonus(row.score, row.paints).points)' 'Add points: before this path.'
check_bonus_label 'const row = {score: 7, paints: 2}
print(Bonus(row.score, row.paints).points)
print(unknown)' 'Add points: before this path.'
check_bonus_label 'print(Bonus(paints: 1, -7).points)' 'Add points: before this expression.' 'points: '
check_bonus_label 'print(Bonus(points, points + 1).paints)' 'Add paints: before this expression.' 'paints: '
check_bonus_label 'print(Bonus(paints: 1, "wrong").points)' 'Add points: before this expression.'
check_bonus_label 'print(Bonus(paints: 1, 7).points); print(unknown)' 'Add points: before this expression.'
check_bonus_label 'print(Bonus(points: 1, paints: 2, 7))' 'No more visible fields'
printf '%s\n' 'import "./meter" { meter }' 'print(meter("sample").with("ok").label)' > "$work/label.blast"
check_bad_label 'Choose from label, unit.'
if grep -Eq 'readings|resets' "$work/error"; then exit 1; fi
printf '%s\n' 'import "./meter" { meter }' 'print(meter("sample").with(unit: "s", "ok").label)' > "$work/label.blast"
check_bad_label 'Add label: before this expression.' 'label: '
if grep -Eq 'readings|resets' "$work/error"; then exit 1; fi
cat > "$work/contextual.blast" <<'END'
type Selection
  match: int
end

const match = 7

print(Selection(match).match)
END
./blast "$work/contextual.blast" > "$work/out"
printf '7\n' | cmp - "$work/out"

printf '%s\n' 'enum Status' '  paid(id: int)' 'end' 'const s: Status = .paid(di: 1)' > "$work/label.blast"
check_bad_label 'No field named di on Status.paid. Did you mean id?' id

./blast build tests/compiler/library.blast -o "$work/library"
printf ' 🚀hi \n' | "$work/library" "$work/data" > "$work/out" 2> "$work/error"
printf '🚀hi two one\n6\n240\n🚀\n🚀\n4\ntrue\ntrue\na//b\n7\n0\nok' > "$work/want"
cmp "$work/want" "$work/out"
printf 'done\n' > "$work/want"
cmp "$work/want" "$work/error"
result=0
printf 'another' | "$work/library" "$work/data" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq BLAST_IO "$work/error"
printf '🚀hi two one' > "$work/want"
cmp "$work/want" "$work/data"

runtime_error() {
  result=0
  printf '%s\n' "$2" | ./blast run --json - > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  grep -Fq '"stage":"runtime","code":"'"$1"'"' "$work/error"
  grep -Fq '"frames":[{"function":"<script>","file":"-","line":1,' "$work/error"
}
runtime_error BLAST_SLICE 'import "std:text" { sliceBytes }; print(sliceBytes("🍒",0,1));'
runtime_error BLAST_INDEX 'let data=[1]; mut data.setAt(2,5);'
runtime_error BLAST_INDEX 'let data:int[]=[]; mut data.dropLast();'
runtime_error BLAST_OVERFLOW 'import "std:math" { abs }; print(abs(-9223372036854775808));'

sed 's/mut preview.award(400)/preview.scopre = 500/' examples/player.blast > "$work/typo.blast"
result=0
./blast check --json "$work/typo.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
test ! -s "$work/out"
grep -Fq 'Did you mean score?' "$work/error"
grep -Fq '"text":"score","verified":"types"' "$work/error"
sed 's/preview.scopre/preview.score/' "$work/typo.blast" > "$work/fixed.blast"
./blast check "$work/fixed.blast"
printf '\nprint(missing);\n' >> "$work/typo.blast"
result=0
./blast check --json "$work/typo.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq BLAST_FIELD "$work/error"
if grep -Fq '"fix":' "$work/error"; then exit 1; fi

for comparison in equality inequality; do
  result=0
  ./blast check --json "tests/ui/syntax/$comparison.blast" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  grep -Fq '"stage":"syntax"' "$work/error"
  if [ "$comparison" = equality ]; then
    grep -Fq '"text":"===","verified":"types"' "$work/error"
  else
    grep -Fq '"text":"!==","verified":"types"' "$work/error"
  fi
done
printf '%s\n' 'print("🪐" == 2)' > "$work/comparison.blast"
result=0
./blast check --json "$work/comparison.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq 'Use === for equality.' "$work/error"
if grep -Fq '"fix":' "$work/error"; then exit 1; fi

./blast test --mutate=entry --json compiler/src/syntax/block_edits.blast > "$work/block-edits"
for value in true false; do
  grep -Fq '"name":"statement?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/block-edits"
done

result=0
./blast check --json tests/ui/blocks/brace-statements.blast > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
test ! -s "$work/out"
grep -Fq '"code":"BLAST_FUNCTION"' "$work/error"
grep -Fq '"text":"do |n|\u000a  const twice = n * 2\u000a\u000a  return twice + 1\u000aend","verified":"types"' "$work/error"

./blast test --mutate --json compiler/src/check/query_tests.blast > "$work/query-mutations"
for name in queryName checkQuery 'cursorQuery?' 'selectionQuery?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/query-mutations"
  done
done

# The editor gets one replacement only if the entire edited program checks.
check_query_edit() {
  printf '%s\n' "$1" > "$work/query.blast"
  result=0
  ./blast check --json "$work/query.blast" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  grep -Fq '"code":"BLAST_QUERY"' "$work/error"
  printf '%s\n' "$1" | cmp - "$work/query.blast"
  if [ -n "$2" ]; then
    grep -Fq '"text":"'"$2"'","verified":"types"' "$work/error" || { cat "$work/error" >&2; exit 1; }
  elif grep -Fq '"fix":' "$work/error"; then
    cat "$work/error" >&2
    exit 1
  fi
}
check_query_edit 'printJSON([1, 2].filter(n => n > 1))' 'select { |n| n > 1 }'
check_query_edit 'print([1, 2].some((n) => n > 0))' 'any? { |n| n > 0 }'
check_query_edit 'print((1..3).every(n => n < 5))' 'all? { |n| n < 5 }'
check_query_edit 'printJSON([1, 2].flatMap(n => [n, n + 1]))' 'flatMap { |n| [n, n + 1] }'
check_query_edit 'printJSON([1].group_by { |n| n % 2 })' groupBy
check_query_edit 'printJSON([1].find_index { |n| n > 0 })' findIndex
check_query_edit 'printJSON(["x", "0"].find_map(int.parse))' findMap
check_query_edit 'printJSON(["x", "0"].findMap(n => int.parse(n)))' 'findMap { |n| int.parse(n) }'
check_query_edit 'printJSON([1].find_map { |n| n + 1 })' ''
check_query_edit 'printJSON([1, 2].findIndex(n => n > 1))' 'findIndex { |n| n > 1 }'
check_query_edit 'printJSON(["a": 1].findIndex { |n| n > 0 })' findKey
check_query_edit 'printJSON((1..2).findKey { |n| n > 0 })' findIndex
check_query_edit 'printJSON(["a": 1].indexOf(1))' keyOf
check_query_edit 'printJSON([1].keyOf(1))' indexOf
check_query_edit 'printJSON(["a": 1].indexOf("bad"))' ''
check_query_edit 'printJSON([1].unique())' unique
check_query_edit 'printJSON([1].unique { |n| n % 2 })' uniqueBy
check_query_edit 'printJSON([1].partition(a => a > 0))' 'partition { |a| a > 0 }'
check_query_edit 'printJSON([1].partiton { |a| a < 0 })' partition
check_query_edit 'printJSON([1].reject(a => a > 0))' 'reject { |a| a > 0 }'
check_query_edit 'printJSON([1].rejct { |a| a < 0 })' reject
check_query_edit 'printJSON([1].one?(a => a > 0))' 'one? { |a| a > 0 }'
check_query_edit 'printJSON([1].one { |a| a < 0 })' 'one?'
check_query_edit 'printJSON([1].tally())' tally
check_query_edit 'printJSON([1].tally { |n| n % 2 })' tallyBy
check_query_edit 'printJSON([1].tally { |n| n > 2 })' ''
check_query_edit 'printJSON([1].uniqueBy(n => n % 2))' 'uniqueBy { |n| n % 2 }'
check_query_edit 'printJSON([1].unique { |n| n > 2 })' ''
check_query_edit 'printJSON([1: 7].transform_values { |n| n + 1 })' mapValues
check_query_edit 'printJSON([7].mapValues { |n| n + 1 })' map
check_query_edit 'printJSON([1].flatMpa { |n| [n] })' flatMap
check_query_edit 'print([1, 2].includes(2))' 'contains?'
check_query_edit 'print([1, 2].sum())' sum
check_query_edit 'print([1, 2].reject { |n| n < 0 }.length())' length
check_query_edit 'print(["x": 3].empty?())' 'empty?'
check_query_edit 'printJSON([1, 2].first( ))' first
check_query_edit 'print("🪐".byteLength())' byteLength
check_query_edit 'printJSON("🪐".last())' last
check_query_edit 'print((1..<4).inclusive?())' 'inclusive?'
check_query_edit 'print(JSON([1]).length())' length
check_query_edit 'import "std:bytes" { fromText }
print(fromText("a").empty?())' 'empty?'
check_query_edit 'const scores: int[]? = nil
print(scores?.length() ?? 0)' length
check_query_edit 'printJSON([3, 1].sort())' sort
check_query_edit 'const rows = [3, 1].lazy()' lazy
check_query_edit 'print([1].length(/* keep */))' ''
check_query_edit 'print([1].length(
))' ''
check_query_edit 'print([1].length() + "x")' ''
check_query_edit 'print([1].length())
print(missing)' ''
check_query_edit 'printJSON(["🪐"].map((word, i) => word + text(i)))' 'map { |word, i| word + text(i) }'
grep -Fq '"fix":{"range":{"start":{"offset":17,"line":1,"column":18},"end":{"offset":49,"line":1,"column":50}}' "$work/error"
check_query_edit 'printJSON([1, 2].map(n => n /* keep */ + 1))' 'map { |n| n /* keep */ + 1 }'
check_query_edit 'printJSON([1, 2].filter(n => n + 1))' ''
check_query_edit 'printJSON([1, 2].map(/* keep */ n => n))' ''
check_query_edit 'printJSON([1].map(n => n))
print(missing)' ''
check_query_edit 'printJSON([1].map(n =>
  n + 1))' ''
check_query_edit 'printJSON([1, 2].map((n, i' ''

./blast check --json - > "$work/report" <<'BLAST'
func total(rate: int, cost: int): int return cost + rate * 3; end
func meets(x: int, y: int): bool return x + y * 3 >= 42; end
BLAST
grep -Fq '"code":"BLAST_REUSE","severity":"hint","inside":"meets","call":"total(y, x)"' "$work/report"
for body in 'print(n); return n;' 'return observe(n);'; do
  ./blast check --json - > "$work/report" <<BLAST
func observe(n: int): int $body end
func charge(n: int): int return observe(n) * 5; end
func debit(z: int): int return observe(z) * 5; end
BLAST
  grep -Fq '"diagnostics":[]' "$work/report"
done
printf '%s\n' 'Native library, values, source locations, fixes and reuse hints passed.'
