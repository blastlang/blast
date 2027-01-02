#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-format.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
mkdir "$work/src"
./blast test compiler/src/syntax/format_tests.blast
./blast test --mutate --json compiler/src/syntax/format_tests.blast > "$work/mutations" || {
  cat "$work/mutations" >&2
  exit 1
}
for name in oneEdit assignmentOperator blockOpening fieldName 'shorthand?' 'needsLabel?' fileDeclaration startsInterface startsTestHelper catchFilter endsStatement startsMatch startsIf separateValue letter digit pair closesType punctuation question \
            continuation continues opensBlock opensCallback assignment specialized textSpelling jsonArray signedArm integerArm collectionSubject \
            'callback?' 'choice?' 'comparison?' 'infix?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/mutations"
  done
done

# A complete value can precede a grouped receiver. Preserve an
# argument list that belongs to a named call inside an if expression.
cat > "$work/receiver.blast" <<'SOURCE'
type Number
  n: int

  func each(f: (int) => int): int
    return f(this.n)
  end
end

func make(x: int): Number
  return Number(n: x)
end

const result = if true
  const doubled = make
    (3).each { |v| v * 2 }

  doubled + 1
else
  0
end

print(result)

let total = result
let count = total

(2..4).each { |i| count += i }
(0..1).each { |i| count += i }

total = count

// The range starts a new loop.
(1..3).each { |i| total += i }

print(total)
SOURCE
printf '%s\n' 7 23 > "$work/expected"
./blast "$work/receiver.blast" > "$work/out"
cmp "$work/expected" "$work/out"
./blast fmt "$work/receiver.blast" > "$work/result"
./blast fmt --check "$work/receiver.blast"
grep -Fqx '    (3).each { |v| v * 2 }' "$work/receiver.blast"
grep -Fqx '(0..1).each { |i| count += i }' "$work/receiver.blast"
grep -Fqx '(1..3).each { |i| total += i }' "$work/receiver.blast"
./blast "$work/receiver.blast" > "$work/out"
cmp "$work/expected" "$work/out"

# Both of these were ordinary statements before filtered catches.
cat > "$work/call.blast" <<'CALL'
func when(message: text)
  print(message)
end

try
  throw "call"
catch e when (e.message)
end
CALL
cat > "$work/index.blast" <<'INDEX'
let when = [1]

try
  throw "index"
catch e when [0] = 2
end

print(when[0])
INDEX
test "$(./blast "$work/call.blast")" = call
test "$(./blast "$work/index.blast")" = 2
./blast fmt "$work/call.blast" "$work/index.blast" > "$work/changed"
./blast fmt --check "$work/call.blast" "$work/index.blast"
test "$(./blast "$work/call.blast")" = call
test "$(./blast "$work/index.blast")" = 2

cat > "$work/adjacent.blast" <<'ADJACENT'
type Box<T>
  value: T
end

const row: Box<int>=Box(value: 42)
let nested: Box<Box<int>>=Box(value: row)
print(nested.value.value>=42)
ADJACENT
test "$(./blast "$work/adjacent.blast")" = true
./blast fmt "$work/adjacent.blast" > "$work/out"
grep -qFx 'const row: Box<int> = Box(value: 42)' "$work/adjacent.blast"
grep -qFx 'let nested: Box<Box<int>> = Box(value: row)' "$work/adjacent.blast"
./blast fmt --check "$work/adjacent.blast"
test "$(./blast "$work/adjacent.blast")" = true
printf '%s\n' 'import { trim as clean } from "std:text";' 'print(clean(" yes "));' |
  ./blast fmt - > "$work/migrated.blast"
printf '%s\n' 'import "std:text" { trim as clean }' '' 'print(clean(" yes "))' > "$work/expected"
cmp "$work/expected" "$work/migrated.blast"
./blast fmt --check "$work/migrated.blast"
test "$(./blast "$work/migrated.blast")" = yes
printf '%s\n' 'import "std:text" trim /* keep */ as clean;' 'print(clean(" yes "));' |
  ./blast fmt - > "$work/aliased.blast"
grep -qFx 'import "std:text" { trim /* keep */ as clean }' "$work/aliased.blast"
./blast fmt --check "$work/aliased.blast"
test "$(./blast "$work/aliased.blast")" = yes
printf '%s\n' 'import "std:text" trim as' '  clean' 'print(clean(" yes "))' |
  ./blast fmt - > "$work/wrapped.blast"
grep -qFx 'import "std:text" { trim as' "$work/wrapped.blast"
grep -qFx '  clean }' "$work/wrapped.blast"
./blast fmt --check "$work/wrapped.blast"
test "$(./blast "$work/wrapped.blast")" = yes
printf '%s\n' 'export default type Widget' '  title: text' 'end' > "$work/bar.blast"
printf '%s\n' 'import Foo from "./bar"' 'print(Foo(title: "Welcome").title)' |
  ./blast fmt - > "$work/direct.blast"
printf '%s\n' 'import "./bar" Foo' '' 'print(Foo(title: "Welcome").title)' > "$work/expected"
cmp "$work/expected" "$work/direct.blast"
./blast fmt --check "$work/direct.blast"
test "$(./blast "$work/direct.blast")" = Welcome
printf '%s\n' 'export default type Widget' 'title: text' 'end' |
  ./blast fmt - > "$work/bar.blast"
grep -qFx '  title: text' "$work/bar.blast"
./blast fmt --check "$work/bar.blast"
test "$(./blast "$work/direct.blast")" = Welcome
printf '%s\n' 'import Foo /* local */ from "./bar";' 'print(Foo(title: "Word").title)' |
  ./blast fmt - > "$work/commented.blast"
grep -qF 'import "./bar" Foo /* local */' "$work/commented.blast"
./blast fmt --check "$work/commented.blast"
test "$(./blast "$work/commented.blast")" = Word
printf '%s\n' 'export type Widget' '  title: text' 'end' '' 'export default Widget' > "$work/bar.blast"
printf '%s\n' 'import Foo, { Widget as Box } from "./bar"' 'const x: Box = Foo(title: "Both")' 'print(x.title)' |
  ./blast fmt - > "$work/mixed.blast"
grep -qFx 'import "./bar" Foo, { Widget as Box }' "$work/mixed.blast"
./blast fmt --check "$work/mixed.blast" "$work/bar.blast"
test "$(./blast "$work/mixed.blast")" = Both
printf '%s\n' 'import Foo, {' '  Widget as Box,' '} from "./bar"' 'const x: Box = Foo(title: "Both")' 'print(x.title)' |
  ./blast fmt - > "$work/list.blast"
grep -qFx 'import "./bar" Foo, {' "$work/list.blast"
grep -qFx '  Widget as Box,' "$work/list.blast"
./blast fmt --check "$work/list.blast"
test "$(./blast "$work/list.blast")" = Both
cat > "$work/typed" <<'BEFORE'
type Packet
private tag: string
private func buckets(): int[][][by string]?
return nil
end
end
BEFORE
./blast fmt - < "$work/typed" > "$work/typed.blast"
grep -qFx '  private tag: text' "$work/typed.blast"
grep -qFx '  private func buckets(): int[][][by text]?' "$work/typed.blast"
grep -qFx '    return nil' "$work/typed.blast"
./blast fmt --check "$work/typed.blast"
./blast check "$work/typed.blast" > /dev/null
cat > "$work/decisions" <<'BEFORE'
enum Door
open
closed
end
func state(): Door
print("once")
return Door.open
end
const answer = match state()
open=>"yes"
closed  =>"no"
end
print(answer)
BEFORE
./blast fmt - < "$work/decisions" > "$work/decisions.blast"
grep -qFx '  open' "$work/decisions.blast"
grep -qFx '  open => "yes"' "$work/decisions.blast"
grep -qFx '  closed => "no"' "$work/decisions.blast"
./blast fmt --check "$work/decisions.blast"
printf '%s\n' once yes > "$work/expected"
./blast "$work/decisions.blast" > "$work/out"
cmp "$work/expected" "$work/out"
cat > "$work/groups" <<'BEFORE'
enum Reading<T>
missing
sample(value: T)
func read(): T
return match this
missing=>throw "no data"
sample(value)=>value
end
end
end
async func fetch(n: int): Reading<int>
return Reading.sample(value: n)
end
let rows: int[] = []
[1, 2, 3].eachBatch(2) do |values|
const jobs = await parallel.settled(values, limit: 2) { |v| fetch(v) }
for job of jobs
mut rows.push(job.value().read())
end
end
printJSON(rows)
print(rows[
1
])
BEFORE
./blast fmt - < "$work/groups" > "$work/groups.blast"
./blast fmt --check "$work/groups.blast"
grep -qFx 'enum Reading<T>' "$work/groups.blast"
grep -qFx '  sample(value: T)' "$work/groups.blast"
grep -qFx '      missing => throw "no data"' "$work/groups.blast"
grep -qFx '[1, 2, 3].eachBatch(2) do |values|' "$work/groups.blast"
grep -qFx '  const jobs = await parallel.settled(values, limit: 2) { |v| fetch(v) }' "$work/groups.blast"
printf '%s\n' '[1,2,3]' 2 > "$work/expected"
./blast "$work/groups.blast" > "$work/out"
cmp "$work/expected" "$work/out"
cat > "$work/before" <<'BEFORE'
func message(n: int): string
const a = 1;

const b = 2;
let value = n;
let limit = a + b;
if (value < limit)
return "low";
else if (value === limit)
return "equal";
end
// A literal newline in a template.
const label = `first
end; ${n}`;
return label;
end
print(message(4));
BEFORE
cat > "$work/after" <<'AFTER'
func message(n: int): text
  const a = 1
  const b = 2

  let value = n
  let limit = a + b

  if value < limit
    return "low"
  else if value === limit
    return "equal"
  end

  // A literal newline in a template.
  const label = `first
end; ${n}`

  return label
end

print(message(4))
AFTER

cp "$work/before" "$work/src/a.blast"
chmod 640 "$work/src/a.blast"
./blast fmt - < "$work/before" > "$work/result"
cmp "$work/after" "$work/result"
./blast fmt --stdout "$work/src/a.blast" > "$work/result"
cmp "$work/after" "$work/result"
result=0
./blast fmt --check "$work/src" > "$work/result" || result=$?
test "$result" = 1
grep -Fqx "$work/src/a.blast" "$work/result"
cmp "$work/before" "$work/src/a.blast"

# Malformed later input must leave earlier files untouched.
printf 'if (true)\n' > "$work/src/b.blast"
if ./blast fmt "$work/src" > "$work/result" 2> "$work/error"; then exit 1; fi
grep -Fq 'Expected end' "$work/error"
cmp "$work/before" "$work/src/a.blast"
rm "$work/src/b.blast"
ln -s "$work/before" "$work/src/symlink.blast"
if ./blast fmt "$work/src/symlink.blast" > "$work/result" 2> "$work/error"; then exit 1; fi
grep -Fq 'regular .blast file' "$work/error"
./blast fmt "$work/src" > "$work/result"
cmp "$work/after" "$work/src/a.blast"
test -L "$work/src/symlink.blast"
case "$(uname -s)" in
  Darwin) test "$(stat -f %Lp "$work/src/a.blast")" = 640 ;;
  *) test "$(stat -c %a "$work/src/a.blast")" = 640 ;;
esac
./blast fmt --check "$work/src"
./blast "$work/src/a.blast" > "$work/result"
printf 'first\nend; 4\n' > "$work/expected"
cmp "$work/expected" "$work/result"

printf 'const n = 3;\r\nprint(n);\r\n' | ./blast fmt - > "$work/result"
printf 'const n = 3\r\n\r\nprint(n)\r\n' > "$work/expected"
cmp "$work/expected" "$work/result"

cat > "$work/groups" <<'BEFORE'
if section
table = key(parts[i + 1])
require(parts[i + 2], "]")
i += 3
const value = parts[i]
const name = value.raw
record.name = name
record.items[i].value = value
mut entries.push(record)
check(entries)
end
BEFORE
cat > "$work/grouped" <<'AFTER'
if section
  table = key(parts[i + 1])

  require(parts[i + 2], "]")

  i += 3

  const value = parts[i]
  const name = value.raw

  record.name = name
  record.items[i].value = value

  mut entries.push(record)
  check(entries)
end
AFTER
./blast fmt - < "$work/groups" > "$work/result"
cmp "$work/grouped" "$work/result"
./blast fmt - < "$work/result" > "$work/repeated"
cmp "$work/result" "$work/repeated"
printf 'table = key(parts[i + 1])\r\nrequire(parts[i + 2], "]")\r\n' | ./blast fmt - > "$work/result"
printf 'table = key(parts[i + 1])\r\n\r\nrequire(parts[i + 2], "]")\r\n' > "$work/expected"
cmp "$work/expected" "$work/result"
cat > "$work/nested.blast" <<'NESTED'
if (false)
print(1);
else
if (true)
printJSON({end: 2, if: "test", do: "go"});
end
end
NESTED
./blast fmt "$work/nested.blast" > "$work/result"
./blast fmt --check "$work/nested.blast"
./blast "$work/nested.blast" > "$work/result"
printf '%s\n' '{"end":2,"if":"test","do":"go"}' > "$work/expected"
cmp "$work/expected" "$work/result"
./blast new "$work/demo" > "$work/result"
./blast fmt --check "$work/demo"
printf '%s\n' 'Source formatting checks passed.'
