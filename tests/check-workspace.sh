#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-workspace.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
reject() {
  code=$1
  action=$2
  shift 2
  result=0
  ./blast "$action" --json "$@" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" && grep -qF '"code":"'"$code"'"' "$work/error" || {
    printf 'Expected rejection %s. Received %s\n' "$code" "$result" >&2
    cat "$work/error" "$work/out" >&2
    exit 1
  }
}
# Historical inputs from 4d9be52. These projects retain their original manifests.
old="$work/earlier projects"
mkdir "$old"
cp -R examples/workspace "$old/workspace"
cp tests/oracles/migration/greeting.txt "$old/greeting.blast"
cp tests/oracles/migration/race.txt "$old/workspace/apps/race-cli/src/main.blast"
cp tests/oracles/migration/racing.txt "$old/workspace/packages/racing/src/lib.blast"
cp tests/oracles/migration/rules.txt "$old/workspace/packages/racing/src/rules.blast"
result=0
./blast fmt --check "$old" > "$work/changes" || result=$?
test "$result" = 1
test "$(wc -l < "$work/changes" | tr -d ' ')" = 4
cmp tests/oracles/migration/race.txt "$old/workspace/apps/race-cli/src/main.blast"
./blast fmt "$old" > "$work/updated"
./blast fmt --check "$old"
cmp examples/greeting.blast "$old/greeting.blast"
diff -r examples/workspace "$old/workspace"
./blast verify --frozen --mutate "$old/workspace"
./blast "$old/greeting.blast" Ada '' > "$work/out"
printf '%s\n' 'Hello, Ada!' 'Hello, !' | cmp - "$work/out"
./blast run --frozen "$old/workspace" 73000 2 > "$work/out"
./blast run --frozen "$old/workspace" 73001 2 >> "$work/out"
printf '%s\n' '75 s' 'Qualified' '75.001 s' 'Try again' | cmp - "$work/out"
cmp examples/workspace/dependencies.lock "$old/workspace/dependencies.lock"

ws="$work/relocated workspace"
cp -R examples/workspace "$ws"

# Each local entry has its own import path, including after an early
# failure while reading the same dependency from several applications.
./blast build tests/oracles/workspace.blast -o "$work/check-report" > /dev/null
./blast help workspace | grep -Fq 'blast check --workspace'
./blast check --workspace --frozen --json "$ws" > "$work/clean"
"$work/check-report" clean < "$work/clean"
. ./bootstrap/platform.sh
digest=$(blast_digest < "$ws/packages/players/src/lib.blast")
grep -Fq '"file":"packages/players/src/lib.blast","source":"'"$digest"'"' "$work/clean"
./blast check --workspace --json "$ws/packages/players" > "$work/inside"
cmp "$work/clean" "$work/inside"
./blast check --workspace --frozen "$ws/dependencies.toml" > "$work/out"
printf '%s\n' 'Checked 7 packages.' | cmp - "$work/out"

award=packages/players/src/lib.blast
printf '%s\n' 'const broken = "open' > "$ws/$award"
result=0
./blast check --workspace --frozen --json "$ws" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
"$work/check-report" broken < "$work/error"
cp "examples/workspace/$award" "$ws/$award"
./blast check --workspace --json --frozen "$ws" > "$work/restored"
cmp "$work/clean" "$work/restored"
diff -r examples/workspace "$ws"

# Creating a member uses the workspace lock. Never overwrite stale data.
fresh="$work/new workspace"
mkdir -p "$fresh/packages" "$fresh/tools"
printf '[workspace]\nmembers = ["packages/*", "tools/*"]\n' > "$fresh/dependencies.toml"
reject BLAST_INPUT new "$fresh/missing/app"
reject BLAST_BOUNDARY new "$fresh/other"
test ! -e "$fresh/other" && test ! -e "$fresh/dependencies.lock"
./blast new "$fresh/packages/first"
cp "$fresh/dependencies.lock" "$work/one-member"
./blast new "$fresh/packages/second"
test ! -e "$fresh/packages/first/dependencies.lock"
test ! -e "$fresh/packages/second/dependencies.lock"
test "$(grep -c '^\[\[package\]\]$' "$fresh/dependencies.lock")" = 2
test "$(./blast run --frozen "$fresh/packages/second" Nova)" = 'Hello, Nova!'
reject BLAST_MANIFEST new "$fresh/tools/first"
test ! -e "$fresh/tools/first"
cp "$work/one-member" "$fresh/dependencies.lock"
./blast new --json "$fresh/tools/third" > "$work/out"
grep -qF '"lockPending":true' "$work/out"
cmp "$work/one-member" "$fresh/dependencies.lock"
reject BLAST_LOCK check --workspace --frozen "$fresh"
./blast lock "$fresh"
test "$(./blast check --workspace --frozen "$fresh")" = 'Checked 3 packages.'

# Two explicitly named members can be created in either order.
pair="$work/new pair"
mkdir "$pair"
printf '[workspace]\nmembers = ["core", "app"]\n' > "$pair/dependencies.toml"
./blast new --json "$pair/app" > "$work/out"
grep -qF '"lockPending":true' "$work/out"
test ! -e "$pair/dependencies.lock"
reject BLAST_MANIFEST check --workspace "$pair"
./blast new "$pair/core"
test "$(./blast check --workspace --frozen "$pair")" = 'Checked 2 packages.'

# A nested manifest cannot select another member with the same name.
team="$work/selection"
mkdir -p "$team/members/east" "$team/members/west" "$team/draft"
for name in east west; do
  printf '[package]\nname = "%s"\nentry = "app.blast"\n' "$name" > "$team/members/$name/dependencies.toml"
  printf 'print("%s")\n' "$name" > "$team/members/$name/app.blast"
done
printf '[workspace]\nmembers = ["members/*"]\ndefault = "east"\n' > "$team/dependencies.toml"
printf '[package]\nname = "draft"\nentry = "app.blast"\n' > "$team/draft/dependencies.toml"
printf 'print("draft")\n' > "$team/draft/app.blast"
./blast lock "$team" > /dev/null
cp "$team/dependencies.lock" "$work/before-selection"
test "$(./blast run --frozen "$team")" = east
test "$(./blast run --frozen --package west "$team")" = west
reject BLAST_BOUNDARY check "$team/draft"
grep -Fq 'The package in \"draft\" is outside workspace.members.' "$work/error"
cp "$team/members/east/dependencies.toml" "$team/draft/dependencies.toml"
reject BLAST_BOUNDARY check "$team/draft/app.blast"
grep -Fq 'The package name \"east\" is already used in \"members/east\".' "$work/error"
reject BLAST_MANIFEST check --package north "$team"
grep -Fq 'No package named \"north\". Local packages include east, west.' "$work/error"
printf '[workspace]\nmembers = ["members/*"]\ndefault = "gone"\n' > "$team/dependencies.toml"
reject BLAST_MANIFEST check "$team"
grep -Fq 'workspace.default names a missing package \"gone\".' "$work/error"
cmp "$work/before-selection" "$team/dependencies.lock"

# A directory with no preferred entry is still a complete workspace.
sed '/^default = /d' examples/workspace/dependencies.toml > "$ws/dependencies.toml"
reject BLAST_MANIFEST check "$ws"
reject BLAST_LOCK check --workspace --frozen "$ws"
cmp examples/workspace/dependencies.lock "$ws/dependencies.lock"
./blast check --workspace --json "$ws" > "$work/all"
"$work/check-report" clean < "$work/all"
cmp "$work/clean" "$work/all"
cp examples/workspace/dependencies.toml "$ws/dependencies.toml"
reject BLAST_MANIFEST check --workspace "$ws/$award"
reject BLAST_MANIFEST check --workspace -
invalid_scope() {
  message=$1
  shift
  result=0
  ./blast "$@" "$ws" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 2 && test ! -s "$work/out" || exit 1
  printf '%s\n' "$message" | cmp - "$work/error"
}
invalid_scope 'Choose --workspace or --package NAME.' check --workspace --package players
invalid_scope 'Check a bounded entry with --profile bounded.' check --profile bounded --workspace
invalid_scope 'Use --workspace with check.' run --workspace

# Hints belong to the entry that earned them. Running the program would
# also put an unrelated message on the report stream.
mkdir -p "$work/shop/src"
printf '%s\n' '[package]' 'name = "shop"' > "$work/shop/dependencies.toml"
cat > "$work/shop/src/main.blast" <<'BLAST'
func total(rate: int, cost: int): int
  return cost + rate * 3
end

func meets(x: int, y: int): bool
  return x + y * 3 >= 42
end

print("The program ran.")
BLAST
./blast check --workspace --json "$work/shop" > "$work/report"
grep -Fq '"name":"shop","ok":true' "$work/report"
grep -Fq '"code":"BLAST_REUSE","severity":"hint","inside":"meets","call":"total(y, x)"' "$work/report"
test ! -e "$work/shop/dependencies.lock"
./blast check --workspace "$work/shop" > "$work/out"
printf '%s\n' 'Checked 1 package.' \
  'shop · The calculation in meets also appears in total. Consider total(y, x) if they should change together.' | cmp - "$work/out"

./blast test --mutate=entry --json compiler/src/project/modules.blast > "$work/imports"
for rule in settledGroup sortingQuery partitionQuery sequenceQuery unicodeCall; do
  for value in true false; do
    grep -Fq '"name":"'"$rule"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/imports"
  done
done

./blast graph --frozen --json "$ws" > "$work/graph"
grep -qF '"entry":"apps/race-cli/src/main.blast"' "$work/graph"
grep -qF '"as":"isFast"' "$work/graph"
grep -qF '"path":"packages/racing/src/rules.blast","package":"racing"' "$work/graph"
if grep -qF "$work" "$work/graph"; then exit 1; fi
./blast check --frozen --package racing "$ws"
./blast verify --frozen --json --mutate "$ws" > "$work/report"
grep -qF '"stage":"verify","ok":true' "$work/report"
grep -qF '"tests":["each cone adds one second","one millisecond over the cutoff misses","the exact cutoff counts"]' "$work/report"
grep -qF '"name":"qualifies","returns":true,"verdict":"caught"' "$work/report"
grep -qF '"name":"qualifies","returns":false,"verdict":"caught"' "$work/report"
grep -qF '"file":"packages/racing/src/lib.blast"' "$work/report"
for action in test verify; do
  result=0
  ./blast "$action" --frozen --json --mutate=entry "$ws" > "$work/report" || result=$?
  test "$result" = 1
  grep -qF '"testCount":3,"tests":["each cone adds one second","one millisecond over the cutoff misses","the exact cutoff counts"]' "$work/report"
  grep -qF '"mutationScope":"entry","mutations":[],"failure":{"code":"BLAST_NO_MUTATIONS"' "$work/report"
done
./blast build --frozen "$ws" -o "$work/race"
"$work/race" 73000 2 > "$work/out"
printf '75 s\nQualified\n' > "$work/want"
cmp "$work/out" "$work/want"
"$work/race" 73001 2 > "$work/out"
printf '75.001 s\nTry again\n' > "$work/want"
cmp "$work/out" "$work/want"
manifest="$ws/packages/racing/dependencies.toml"
printf '[package]\nname="racing"\nentry="src/lib.blast"\nversion="0.0.2"\n' > "$manifest"
reject BLAST_LOCK check --frozen "$ws"
cmp examples/workspace/dependencies.lock "$ws/dependencies.lock"
./blast lock "$ws"
./blast lock --frozen "$ws"
printf '[blast]\nrace-cli={workspace=true}\n' >> "$manifest"
reject BLAST_CYCLE check "$ws"
cp examples/workspace/packages/racing/dependencies.toml "$manifest"
printf '[package]\nname="race-cli"\n' > "$ws/apps/race-cli/dependencies.toml"
reject BLAST_DEPENDENCY check "$ws"
for broken in '[' '[package' '[]' '[package]\nname=' '[workspace]\nmembers=[' '[workspace]\nmembers=["apps"' '[workspace]\nmembers=[]'; do
  printf '%b' "$broken" > "$ws/dependencies.toml"
  reject BLAST_MANIFEST check "$ws"
done
app="$work/first"
./blast new "$app"
reject BLAST_EXISTS new "$app"
./blast run --frozen "$app" > "$work/out"
printf 'Hello, Blast!\n' > "$work/want"
cmp "$work/out" "$work/want"
./blast run --frozen "$app" Ada > "$work/out"
printf 'Hello, Ada!\n' > "$work/want"
cmp "$work/out" "$work/want"
./blast test "$app"
mkdir "$work/scripts"
entry="$work/scripts/main.blast"
lib="$work/scripts/math.blast"
printf '%s\n' 'import "./math" { double }; print(double(13));' > "$entry"
printf '%s\n' 'import "./main" { cycle };' > "$lib"
reject BLAST_CYCLE check "$entry"
printf '%s\n' 'print("side effect"); export func double(n:int):int return n*2; end' > "$lib"
reject BLAST_INITIALIZER run "$entry"
printf '%s\n' 'func double(n:int):int return n*2; end' > "$lib"
reject BLAST_EXPORT check "$entry"

# Loading a module must never execute an initializer. Constants are data,
# and the same names still obey the default and named export boundary.
cat > "$lib" <<'BLAST'
const seed = 7
export const primes = [2, 3, 5, seed]
export default primes
export const selected = true
BLAST
printf '%s\n' 'import "./math" list, { primes as numbers }' 'printJSON({list, numbers})' > "$entry"
test "$(./blast "$entry")" = '{"list":[2,3,5,7],"numbers":[2,3,5,7]}'
./blast graph --json "$entry" > "$work/graph"
grep -qF '"exports":["primes","selected"],"default":"primes"' "$work/graph"
grep -qF '"name":"primes","as":"numbers","key":"math.blast::primes"' "$work/graph"
printf '%s\n' 'import "./math" { seed }' > "$entry"
reject BLAST_EXPORT check "$entry"
printf '%s\n' 'import "./math" { selected as active? }' > "$entry"
reject BLAST_PREDICATE check "$entry"
printf '%s\n' 'import "./math" { primes }' > "$entry"
printf '%s\n' 'const ignored = print("ran")' 'export const primes = [2, 3]' > "$lib"
reject BLAST_INITIALIZER run "$entry"
printf '%s\n' 'const n = int("8")' 'print(n)' 'test "local" do' '  expect(int("8")).toEqual(8)' 'end' > "$entry"
test "$(./blast "$entry")" = 8
./blast test "$entry"

# A test can follow constant declarations or ordinary script bindings.
# Keep both forms when grouping, calling a function or concatenating.
cat > "$entry" <<'BLAST'
const x = 2
const y = 3
const bytesPerPage = (x + y) *
  1_024
const span = (-x..<y + 1)
const pairs = ([x + y, x * y])

test "arithmetic before a test is visible to the test" do
  expect(bytesPerPage).toEqual(5120)
  expect(span.last).toEqual(3)
  expect(pairs).toEqual([5, 6])
end
BLAST
./blast test "$entry"
for value in '"a" + "b"' '[1] + [2]' '(int("5") + 1)' '[1, 2][1]' '(words) + (words)' 'title + title'; do
  printf '%s\n' 'const words = [2]' 'const title = "a"' "const output = $value" \
    'test "script" do' '  expect(int("2")).toEqual(2)' 'end' > "$entry"
  ./blast check "$entry"
done

printf '%s\n' 'export default n' 'const n = 42' > "$lib"
./blast check "$lib"
printf '%s\n' 'import "./math" value' 'print(value)' > "$entry"
test "$(./blast "$entry")" = 42

# A file without exports stays private, even with a single declaration.
printf '%s\n' 'func double(n:int):int return n*2; end' > "$lib"
printf '%s\n' 'import "./math" Foo' 'print(Foo(13))' > "$entry"
reject BLAST_EXPORT check "$entry"
if grep -qF '"fix":' "$work/error"; then exit 1; fi
printf '%s\n' 'type Widget end' > "$lib"
reject BLAST_EXPORT check "$entry"
grep -qF 'This file exports nothing.' "$work/error"
if grep -qF '"fix":' "$work/error"; then exit 1; fi

# An explicit default can be imported under any available local name.
cat > "$lib" <<'BLAST'
func prefix(): text
  return "Result"
end

export default type Widget<T>
  value: T

  func label(): text
    return prefix()
  end
end

test "a module keeps its original name" do
  expect(Widget(value: 99).value).toEqual(99)
end
BLAST
cat > "$entry" <<'BLAST'
import "./math" Foo

func result(value: Foo<int>): text
  return value.label() + " " + text(value.value)
end

print(result(Foo(value: 42)))
BLAST
test "$(./blast "$entry")" = 'Result 42'
./blast test "$entry"
./blast graph --json "$entry" > "$work/graph"
grep -qF '"exports":[],"default":"Widget"' "$work/graph"
grep -qF '"name":"Widget","as":"Foo","key":"math.blast::Widget"' "$work/graph"
printf '%s\n' 'func helper() end' >> "$lib"
test "$(./blast "$entry")" = 'Result 42'
printf '%s\n' 'import "./math" { Widget as Foo }' > "$entry"
reject BLAST_EXPORT check "$entry"
grep -qF 'This is the default export.' "$work/error"
grep -qF '"text":"Foo","verified":"types"' "$work/error"
printf '%s\n' 'import "./math" { Widget /* keep */ as Foo }' > "$entry"
reject BLAST_EXPORT check "$entry"
if grep -qF '"fix":' "$work/error"; then exit 1; fi
printf '%s\n' 'import "./math" { Widget, Unknown }' > "$entry"
reject BLAST_EXPORT check "$entry"
if grep -qF '"fix":' "$work/error"; then exit 1; fi
printf '%s\n' 'type Widget end' > "$lib"
printf '%s\n' 'import "./math" Foo' > "$entry"
reject BLAST_EXPORT check "$entry"
printf '%s\n' 'export type Widget end' > "$lib"
reject BLAST_EXPORT check "$entry"
grep -qF '"text":"{ Widget as Foo }","verified":"types"' "$work/error"
printf '%s\n' 'export type Other end' >> "$lib"
reject BLAST_EXPORT check "$entry"
if grep -qF '"fix":' "$work/error"; then exit 1; fi
printf '%s\n' 'import "./math" { Widgte as Foo }' > "$entry"
reject BLAST_EXPORT check "$entry"
grep -qF '"text":"Widget","verified":"types"' "$work/error"
printf '%s\n' 'export type Widgets end' >> "$lib"
printf '%s\n' 'import "./math" { Widgetz }' > "$entry"
reject BLAST_EXPORT check "$entry"
if grep -qF '"fix":' "$work/error"; then exit 1; fi
printf '%s\n' 'import "./math" Foo' > "$entry"
printf '%s\n' 'export type Foo end' > "$lib"
reject BLAST_EXPORT check "$entry"
grep -qF '"text":"{ Foo }","verified":"types"' "$work/error"
printf '%s\n' 'print(unknown)' >> "$entry"
reject BLAST_EXPORT check "$entry"
if grep -qF '"fix":' "$work/error"; then exit 1; fi
printf '%s\n' 'export default type Foo end' > "$lib"
printf '%s\n' 'import "./math" int' 'print(int("33"))' > "$entry"
reject BLAST_NAME check "$entry"
printf '%s\n' 'import "./math" real?' > "$entry"
reject BLAST_PREDICATE check "$entry"
printf '%s\n' 'import "./math" Foo' > "$entry"
printf '%s\n' 'test "empty module" do expect(true).toEqual(true) end' > "$lib"
reject BLAST_EXPORT check "$entry"

# Multiple bindings share the original type, even under different names.
cat > "$lib" <<'BLAST'
export enum Choice
  yes
  no
end

export default Choice

export func accepted?(answer: Choice)
  return answer === Choice.yes
end

func helper() end
BLAST
cat > "$entry" <<'BLAST'
import "./math" Vote, { Choice as Answer, accepted? as allowed? }
import "./math" { accepted? as ok? }

const answer: Vote = Answer.yes
const declined: Answer = Vote.no

print(`${allowed?(answer)} ${ok?(declined)}`)
BLAST
test "$(./blast "$entry")" = 'true false'
./blast graph --json "$entry" > "$work/graph"
grep -qF '"exports":["Choice","accepted?"],"default":"Choice"' "$work/graph"
grep -qF '"name":"Choice","as":"Vote","key":"math.blast::Choice"' "$work/graph"
printf '%s\n' 'import "./math" { helper as wrong }' > "$entry"
reject BLAST_EXPORT check "$entry"
printf '%s\n' 'import "./math" Vote' 'import "./math" { Choice as Vote }' > "$entry"
reject BLAST_NAME check "$entry"
printf '%s\n' 'import "./math" Vote, { Choice as Vote }' > "$entry"
reject BLAST_NAME check "$entry"
printf '%s\n' 'export default accepted?' 'func accepted?(n: int)' '  return n > 0' 'end' > "$lib"
printf '%s\n' 'import "./math" valid?' 'print(valid?(7))' > "$entry"
test "$(./blast "$entry")" = true
printf '%s\n' 'import "./math" { accepted? }' > "$entry"
reject BLAST_EXPORT check "$entry"

# Renaming the local default cannot switch to a named function.
cat > "$lib" <<'BLAST'
export default func start(): text
  return "default"
end

export func Widget(): text
  return "named"
end
BLAST
printf '%s\n' 'import "./math" Widget' 'print(Widget())' > "$entry"
test "$(./blast "$entry")" = default
printf '%s\n' 'import "./math" Foo' 'print(Foo())' > "$entry"
test "$(./blast "$entry")" = default
printf '%s\n' 'import "./math" Widget as Foo' 'print(Foo())' > "$entry"
reject BLAST_SYNTAX check "$entry"
grep -qF '"text":"{ Widget as Foo }","verified":"types"' "$work/error"
./blast fmt "$entry" > /dev/null
grep -qFx 'import "./math" { Widget as Foo }' "$entry"
./blast fmt --check "$entry"
test "$(./blast "$entry")" = named
printf '%s\n' 'import "./math" Missing as Foo' 'print(Foo())' > "$entry"
reject BLAST_SYNTAX check "$entry"
if grep -qF '"fix":' "$work/error"; then exit 1; fi

printf '%s\n' 'export default async func twice(n: int): int' '  return n * 2' 'end' > "$lib"
printf '%s\n' 'import "./math" double' 'print(await double(13))' > "$entry"
test "$(./blast "$entry")" = 26

# Aliases keep the defining module even when two files have identical
# names, fields and type parameters.
cat > "$work/scripts/left.blast" <<'BLAST'
export type Widget<T>
  value: T
end

export default Widget
BLAST
cp "$work/scripts/left.blast" "$work/scripts/right.blast"
cat > "$entry" <<'BLAST'
import "./left" Item, { Widget as Source }
import "./right" Alternate

func number(row: Item<int>?): int
  if row.nil?
    return -1
  end

  return row.value
end

const inferred = Source(value: 42)
const direct: Item<int> = inferred

printJSON([number(direct), number(nil), number(Item(value: 0)), Alternate(value: 7).value])
BLAST
test "$(./blast "$entry")" = '[42,-1,0,7]'
printf '%s\n' 'const wrong: Item<int> = Alternate(value: 42)' >> "$entry"
reject BLAST_TYPE check "$entry"
grep -qF 'Expected left.blast::Widget<int>. Got right.blast::Widget<int>.' "$work/error"

printf '%s\n' 'import "./math" { double }; print(double(13));' > "$entry"
printf '%s\n' 'export func double(n:int):int return n*2 end' > "$lib"
reject BLAST_SEMICOLON check "$entry"
grep -qF '"file":"math.blast"' "$work/error"
grep -qF '"text":";","verified":"types"' "$work/error"
printf '%s\n' 'export func double(n:int):int return n*2; end' > "$lib"
./blast "$entry" > "$work/out"
printf '26\n' > "$work/want"
cmp "$work/out" "$work/want"
ln -s "$app/src/greet.blast" "$work/scripts/link.blast"
printf '%s\n' 'import "./link" { greet };' > "$entry"
reject BLAST_BOUNDARY check "$entry"
printf '%s\n' 'import "../first/src/greet" { greet };' > "$entry"
reject BLAST_BOUNDARY check "$entry"
printf '%s\n' 'import "npm:sample" { greet };' > "$entry"
reject BLAST_PROVIDER check "$entry"
/bin/sh tests/check-players.sh
/bin/sh tests/check-trial.sh
printf '%s\n' 'Workspace contracts passed.'
