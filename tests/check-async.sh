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
./blast test library/delays_tests.blast
./blast build tests/compiler/group-workers.blast -o "$work/groups"
check_groups() {
  BLAST_THREADS=$1 "$work/groups" "$2" "$3" > "$work/rows" 2> "$work/error" || {
    cat "$work/error" >&2
    exit 1
  }
  test ! -s "$work/error"
  awk -v workers="$1" -v limit="$2" -v size="$3" '
    NR == 1 { if (NF != 1 || $1 <= 0) exit 1; parent=$1; next }
    {
      if ($1 == "cursor") {
        if (NF != 3 || $3 !~ /^[0-9]+$/ || $3 >= size || positions[$3]++) exit 1
      } else if (NF != 2) exit 1
      if ($2 <= 0) exit 1
      rows[$1]++
      if (!seen[$1,$2]++) ids[$1]++
    }
    END {
      if (NR != 7+size*6) exit 1
      split("mapped settled fixed bindings after cursor stream checked", groups)
      for (g in groups) {
        name=groups[g]
        expected=(name=="fixed" || name=="bindings") ? 3 : size
        active=workers < expected ? workers : expected
        if (name!="after" && name!="cursor" && limit < active) active=limit
        if (rows[name]+0 != expected || ids[name]+0 != active) exit 1
        if (active && !seen[name,parent]) exit 1
      }
    }
  ' "$work/rows"
}
check_groups 1 5 17
check_groups 3 1 31
check_groups 4 2 0
check_groups 4 2 39
check_groups 8 64 3
check_groups 8 3 513
check_groups 64 11 129

./blast test compiler/src/ir/batches.blast
./blast check library/sequence.blast
./blast test tests/compiler/pairs.blast

for workers in 1 2 8; do
  BLAST_THREADS=$workers ./blast test tests/compiler/iteration.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/cursors.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/parallel-cursors.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/cursor-groups.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/parallel-buffers.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/ownership.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/cancellation.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/settled.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/async-methods.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/batches.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/blocks.blast
  BLAST_THREADS=$workers ./blast test tests/compiler/block-fields.blast
done
BLAST_THREADS=3 ./blast test --mutate --json tests/compiler/async-methods.blast > "$work/report"
for name in 'Signal.ready?' Signal.read; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done
BLAST_THREADS=3 ./blast test --mutate --json tests/compiler/cancellation.blast > "$work/report"
for value in true false; do
  grep -Fq '"name":"retryable?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
done
BLAST_THREADS=3 ./blast test --mutate --json tests/compiler/settled.blast > "$work/report"
for name in 'saved?' 'Box.contains?' positive; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
done

./blast examples/settled.blast > "$work/actual"
cat > "$work/expected" <<'RESULT'
{"value":12}
{"task":1,"message":"The input is not a signed 64-bit whole number."}
{"value":0}
{"task":3,"message":"Quantity must be positive or zero."}
RESULT
cmp "$work/expected" "$work/actual"
./blast graph --json examples/settled.blast > "$work/graph"
grep -qF '"path":"std:async","package":null' "$work/graph"
grep -qF '"from":"std:async","bindings":[]' "$work/graph"

./blast examples/batches.blast > "$work/actual"
cat > "$work/expected" <<'RESULT'
{"batch":0,"summary":{"subtotal":12}}
{"batch":0,"summary":{"code":"BLAST_FAILURE","task":1}}
{"batch":0,"summary":{"subtotal":8}}
{"batch":1,"summary":{"subtotal":20}}
{"batch":1,"summary":{"code":"BLAST_INPUT","task":1}}
{"batch":1,"summary":{"subtotal":0}}
{"batch":2,"summary":{"subtotal":32}}
RESULT
cmp "$work/expected" "$work/actual"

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

for index in 0 1; do
  if [ "$index" = 0 ]; then set -- "$work/missing" "$work/after"
  else set -- "$work/before" "$work/missing"
  fi
  result=0
  BLAST_THREADS=2 ./blast examples/async.blast "$@" > "$work/actual" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/error"
  printf '{"code":"BLAST_IO","message":"Could not read the input.","task":%s}\n' "$index" > "$work/expected"
  cmp "$work/expected" "$work/actual"
done

cat > "$work/declined.blast" <<'BLAST'
async func reserve(id: int): int
  if id === 3
    throw Error("Out of stock", code: "stock.empty", hint: "Choose another.")
  end

  return id
end

printJSON(await parallel(2..5, limit: 3) { |i| reserve(i) })
BLAST
./blast build "$work/declined.blast" -o "$work/declined"
for mode in json text; do
  result=0
  BLAST_DIAGNOSTICS=$mode "$work/declined" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  if [ "$mode" = json ]; then
    grep -Fq '"stage":"runtime","code":"stock.empty","message":"Out of stock","hint":"Choose another.","file":"declined.blast","itemIndex":1' "$work/error"
    grep -Fq '"frames":[{"function":"reserve","file":"declined.blast","line":3,"column":11}' "$work/error"
  else
    grep -Fxq 'stock.empty · Out of stock' "$work/error"
    grep -Fxq 'Choose another.' "$work/error"
    grep -Fxq '  Parallel item at index 1' "$work/error"
    grep -Fxq '  In reserve at declined.blast:3:11' "$work/error"
  fi
done

# Withhold both lines until both readers open. A serial group cannot
# pass this barrier. The second reader acknowledges its complete line
# before the first gets any bytes. Neither reader has to wait for EOF.
mkfifo "$work/first" "$work/second" "$work/received"
cat > "$work/input.blast" <<'BLAST'
import "std:streams" { reader }

export async func load(path: text): text
  const value = reader(path).line() ?? ""

  if path === "second"
    reader("received").close()
  end

  return value
end
BLAST
cat > "$work/overlap.blast" <<'BLAST'
import "./input" { load }

test "the second file can finish before the first" do
  const [a, b] = await parallel(load("first"), load("second"))

  expect(a).toEqual("alpha")
  expect(b).toEqual("beta")
end
BLAST
cat > "$work/settled-overlap.blast" <<'BLAST'
import "./input" { load }

test "settled workers can overlap and still return in source order" do
  const paths = ["first", "second"]
  const jobs = await parallel.settled(paths, limit: 2) { |path| load(path) }

  expect(jobs.map { |job| job.value() }).toEqual(["alpha", "beta"])
end
BLAST
for program in overlap settled-overlap; do
  (
    cd "$work"
    exec 3>first
    exec 4>second
    printf 'beta\n' >&4
    exec 4>&-
    : >received
    printf 'alpha\n' >&3
    exec 3>&-
  ) &
  writer=$!
  (cd "$work" && BLAST_THREADS=2 "$base/blast" test "$program.blast")
  wait "$writer"
  writer=
done

cat > "$work/small.blast" <<'BLAST'
import "std:perf" { heapAllocs, bufferCopies };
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
    outcomes=outcomes "o" i ","
    tasks=tasks "tag(" (i*7+1) "),"
  }
  print "const [" names "] = await parallel(" tasks ");"
  print "const group = await parallel(" tasks ");"
  print "const [" outcomes "] = await parallel.settled(" tasks "limit: 2);"
  print "const jobs = await parallel.settled(" tasks ");"
  for (i=0; i<65; i++) {
    print "print(v" i "); print(group[" i "]);"
    print "print(o" i ".value()); print(jobs[" i "].value());"
  }
}' > "$work/wide.blast"
BLAST_THREADS=3 ./blast "$work/wide.blast" > "$work/actual"
awk 'BEGIN { for (i=0; i<65; i++) for (j=0; j<4; j++) print "tag" (i*7+1) }' > "$work/expected"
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
import "std:process" { exit };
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
reject BLAST_ASYNC 'type Player async func run(mut name: text) end end'
reject BLAST_ASYNC 'type Player mut async func run() end end'
reject BLAST_ASYNC 'type Player async mut func run() end end'
job='type Job async func read():int return 42; end end const job = Job();'
reject BLAST_AWAIT "$job print(job.read());"
grep -qF '"text":"await job","verified":"types"' "$work/error"
reject BLAST_AWAIT "$job print(job.read(1));"
if grep -qF '"fix"' "$work/error"; then exit 1; fi

cat > "$work/job.blast" <<'BLAST'
export type Job
  value: int

  private async func read(): int
    return this.value
  end

  async func fetch(): int
    return await this.read()
  end
end
BLAST
printf '%s\n' 'import "./job" { Job }' 'const task = Job(value: 42)' 'print(await task.fetch())' > "$work/public.blast"
./blast "$work/public.blast" > "$work/out"
printf '%s\n' 42 | cmp - "$work/out"
for call in 'task.read()' 'parallel(task.read())' 'parallel.settled(task.read())'; do
  printf '%s\n' 'import "./job" { Job }' 'const task = Job(value: 42)' "await $call" > "$work/private.blast"
  result=0
  ./blast check "$work/private.blast" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" && grep -qF BLAST_PRIVATE "$work/error" || exit 1
done
reject BLAST_ASYNC 'await parallel();'
reject BLAST_ASYNC 'async func work() end const [a]=await parallel(work());'
reject BLAST_ASYNC "$one const [x]=await parallel(f(1), f(2));"
reject BLAST_ASYNC "$one async func other():bool return true; end const x=await parallel(f(1),other());"
reject BLAST_ASYNC "$one async func other() end await parallel(other(),f(1));"
reject BLAST_ASYNC 'async func ints():int[] return [3]; end async func words():text[] return ["text"]; end const xs=await parallel(ints(),words());'
reject BLAST_NAME "$one const [x,x]=await parallel(f(1),f(2));"
reject BLAST_MUT "$one let x=1; await parallel(f(mut x));"
reject BLAST_IMMUTABLE "$one const [x]=await parallel(f(1)); x+=1;"
reject BLAST_TYPE "$one await f(false);"
reject BLAST_TYPE "$one await parallel(f(false));"
result=0
printf 'export %s\n' "$one" | ./blast check --profile bounded --json - > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" && grep -qF '"code":"BLAST_BOUNDED"' "$work/error" || exit 1
reject BLAST_AWAIT "$one const x=parallel.settled(f(1));"
grep -qF '"text":"await parallel","verified":"types"' "$work/error"
reject BLAST_AWAIT "$one parallel.settled(f(1));"
reject BLAST_AWAIT "$one const x=await parallel.settled([1]) { |i| await f(i) };"
reject BLAST_NAME "$one const x=await parallel([1]) { |i| missing(i) };"
reject BLAST_ASYNC 'const x=await parallel([1]) { |i| nil };'
reject BLAST_ASYNC 'const x=await parallel.settled([1]) { |i| nil };'
reject BLAST_TYPE 'const x:text[]=await parallel([1]) { |i| i };'
reject BLAST_AWAIT 'func cost(i:int):int return i+1; end const x=await cost(2);'
reject BLAST_AWAIT 'func cost(i:int):int return i+1; end const x=await parallel(cost(2));'
reject BLAST_AWAIT "$one const x=await parallel([1]) { |i| text(f(i)) };"
reject BLAST_AWAIT "$one const x=await parallel([1]) { |i| i + f(i) };"
reject BLAST_AWAIT "$one const x=await parallel([1]) { |i| [i].map { |n| f(n) } };"
reject BLAST_ASYNC "$one const x=await parallel.settled();"
reject BLAST_ASYNC "$one const x=await parallel.settled(1) { |i| f(i) };"
reject BLAST_ASYNC "$one const [x]=await parallel([1]) { |i| f(i) };"
reject BLAST_ASYNC "$one const x=await parallel(f(1), limit: 2, f(2));"
reject BLAST_TYPE "$one const x=await parallel(f(1), limit: false);"
reject BLAST_TYPE "$one const x=await parallel([1], limit: true) { |i| f(i) };"
reject BLAST_TYPE "$one const x=await parallel([false]) { |i| f(i) };"
reject BLAST_TYPE "$one const x=await parallel([1]) { |i| f(i) }; const y=x.batches(false);"
reject BLAST_NAME "$one const x=await parallel([1]) { |i,i| f(i) };"
printf '%s\n' 'Async calls, settled outcomes, per-group limits, batches, ownership and diagnostics passed.'
