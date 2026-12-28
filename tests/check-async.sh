#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
base=$PWD
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-async.XXXXXXXX")
writer=
cleanup() {
  if [ -n "$writer" ]; then
    kill "$writer" 2>/dev/null || true
    wait "$writer" 2>/dev/null || true
  fi
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP
export BLAST_MEMORY_AUDIT=1
. ./tests/async-results.sh
./blast build tests/compiler/async.blast -o "$work/async"
for workers in 1 2 3 4 64; do
  BLAST_THREADS=$workers "$work/async" '🚀' 57 > "$work/rows" 2> "$work/error" || {
    cat "$work/error" >&2
    exit 1
  }
  test ! -s "$work/error"
  check_async_rows "$workers" 57 '🚀' "$work/rows"
done
BLAST_THREADS=2 ./blast test --mutate --json tests/compiler/async.blast > "$work/report"
grep -qF '"name":"positive","returns":true,"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
grep -qF '"name":"positive","returns":false,"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"

printf 'echo\n' > "$work/before"
printf '🚀\nabc\n' > "$work/after"
printf '%s · 5 bytes\n%s · 9 bytes\nChange · 4 bytes\n' "$work/before" "$work/after" > "$work/expected"
BLAST_THREADS=2 ./blast examples/async.blast "$work/before" "$work/after" > "$work/actual"
cmp "$work/expected" "$work/actual"

# Both readers must open before either can receive a byte. Serial execution
# would block until the test runner's alarm fires.
mkfifo "$work/first" "$work/second"
cat > "$work/overlap.blast" <<'BLAST'
import { readText } from "std:io";
async func load(path: string): string
  return readText(path);
end
test "the second file can finish before the first" do
  const [a, b] = await parallel(load("first"), load("second"));
  expect(a).toEqual("alpha");
  expect(b).toEqual("beta");
end
BLAST
(
  cd "$work"
  exec 3>first
  exec 4>second
  printf beta >&4
  exec 4>&-
  printf alpha >&3
  exec 3>&-
) &
writer=$!
(cd "$work" && BLAST_THREADS=2 "$base/blast" test overlap.blast)
wait "$writer"
writer=

cat > "$work/small.blast" <<'BLAST'
import { heapAllocs, bufferCopies } from "std:perf";
async func next(n: int): int
  return n + 1;
end
const allocs = heapAllocs();
const copies = bufferCopies();
const [a, b] = await parallel(next(3), next(7));
const [c, d] = await parallel(next(b), next(a));
const used = heapAllocs() - allocs;
const copied = bufferCopies() - copies;
print(`${c} ${d} ${used} ${copied}`);
let values = [1, 2, 3];
parallel for (mut n of values)
  const [p, q] = await parallel(next(n), next(n + 1));
  n = p + q;
end
print(`${values[0]} ${values[1]} ${values[2]}`);
BLAST
(unset BLAST_THREADS; ./blast "$work/small.blast") > "$work/actual"
printf '9 5 0 0\n5 7 9\n' > "$work/expected"
cmp "$work/expected" "$work/actual"

awk 'BEGIN {
  print "async func tag(n:int):string return \"tag\" + string(n); end"
  for (i=0; i<65; i++) {
    names=names "v" i ","
    tasks=tasks "tag(" (i*7+1) "),"
  }
  print "const [" names "] = await parallel(" tasks ");"
  print "const group = await parallel(" tasks ");"
  for (i=0; i<65; i++) print "print(v" i "); print(group[" i "]);"
}' > "$work/wide.blast"
BLAST_THREADS=3 ./blast "$work/wide.blast" > "$work/actual"
awk 'BEGIN { for (i=0; i<65; i++) { print "tag" (i*7+1); print "tag" (i*7+1) } }' > "$work/expected"
cmp "$work/expected" "$work/actual"

failed_run() {
  result=0
  BLAST_THREADS=2 ./blast run --json "$work/failure.blast" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  test "$(wc -l < "$work/error" | tr -d ' ')" = 1
  grep -qF '"code":"'"$1"'"' "$work/error"
  grep -qF '"itemIndex":1,' "$work/error"
}
cat > "$work/failure.blast" <<'BLAST'
async func parse(input: string): int
  return int(input);
end
const values = await parallel(
  parse("123"),
  parse("bad"),
);
print("never reached");
BLAST
failed_run BLAST_INPUT
grep -qF '"function":"parse","file":"failure.blast","line":2' "$work/error"
grep -qF '"function":"<script>","file":"failure.blast","line":6' "$work/error"
cat > "$work/failure.blast" <<'BLAST'
import { exit } from "std:process";
async func stop(done: bool)
  if (done)
    exit(0);
  end
end
await parallel(stop(false), stop(true));
BLAST
failed_run BLAST_WORKER_EXIT

reject() {
  result=0
  printf '%s\n' "$2" | ./blast check --json - > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" && grep -qF '"code":"'"$1"'"' "$work/error" || {
    cat "$work/out" "$work/error" >&2
    printf 'Missing %s for %s\n' "$1" "$2" >&2
    exit 1
  }
}
one='async func f(n:int):int return n+1; end'
reject BLAST_AWAIT "$one f(2);"
grep -qF '"text":"await f","verified":"types"' "$work/error"
reject BLAST_AWAIT "$one f(false);"
if grep -qF '"fix"' "$work/error"; then exit 1; fi
reject BLAST_AWAIT "$one const x=parallel(f(1), f(2));"
grep -qF '"text":"await parallel","verified":"types"' "$work/error"
reject BLAST_AWAIT "$one parallel(f(1));"
grep -qF '"text":"await parallel","verified":"types"' "$work/error"
reject BLAST_AWAIT "$one const [x] = parallel(f(1));"
grep -qF '"text":"await parallel","verified":"types"' "$work/error"
reject BLAST_AWAIT "$one func run():int return await f(3); end"
reject BLAST_AWAIT "$one const xs=await parallel(await f(3));"
grep -qF '"text":"","verified":"types"' "$work/error"
reject BLAST_AWAIT 'func f() end await f();'
reject BLAST_AWAIT 'func f() end await parallel(f());'
reject BLAST_AWAIT 'await missing();'
reject BLAST_ASYNC 'async func edit(mut n:int) n+=1; end'
reject BLAST_ASYNC 'type Player async func run() end end'
reject BLAST_ASYNC 'await parallel();'
reject BLAST_ASYNC 'async func work() end const [a]=await parallel(work());'
reject BLAST_ASYNC "$one const [x]=await parallel(f(1), f(2));"
reject BLAST_ASYNC "$one async func other():bool return true; end const x=await parallel(f(1),other());"
reject BLAST_ASYNC "$one async func other() end await parallel(other(),f(1));"
reject BLAST_ASYNC 'async func nested():int[] return [3]; end const xs=await parallel(nested());'
reject BLAST_NAME "$one const [x,x]=await parallel(f(1),f(2));"
reject BLAST_MUT "$one let x=1; await parallel(f(mut x));"
reject BLAST_IMMUTABLE "$one const [x]=await parallel(f(1)); x+=1;"
reject BLAST_TYPE "$one await f(false);"
reject BLAST_TYPE "$one await parallel(f(false));"
result=0
printf 'export %s\n' "$one" | ./blast check --profile bounded --json - > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" && grep -qF '"code":"BLAST_BOUNDED"' "$work/error" || exit 1
printf '%s\n' 'Async calls, overlapping reads, ordered results, ownership and diagnostics passed.'
