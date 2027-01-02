#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-store.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1

if [ "$#" = 0 ]; then
  ./blast test std:store
  ./blast build tests/runtime/store.blast -o "$work/store" > /dev/null
  program=$work/store
  launcher="$PWD/blast"
  (
    # Challenge the library as a local module inside this test directory.
    cp library/store.blast "$work"
    cd "$work"
    printf '7\n' > snapshot
    cat > compare.blast <<'BLAST'
import "std:fs" { rewriteTextFile }
import "./store" { store }

test "only an up-to-date expectation can publish a change" do
  rewriteTextFile("snapshot", "7\n")

  const value = store("snapshot", 0)

  expect(value.compareAndSet(6, 12)).toEqual(false)
  expect(value.compareAndSet(7, 8)).toEqual(true)
  expect(value.read()).toEqual(8)
end
BLAST
    "$launcher" test --mutate --json compare.blast > outcomes || { cat outcomes >&2; exit 1; }
    for result in true false; do
      grep -Fq '"name":"Store.compareAndSet","returns":'"$result"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' outcomes
    done
  )
else
  program=$1
fi
cd "$work"

expect_output() {
  printf '%s\n' "$1" > expected
  shift
  "$program" "$@" > actual
  cmp expected actual
}

reject() {
  message=$1
  shift
  result=0
  "$program" "$@" > actual 2> error || result=$?
  test "$result" = 1 && test ! -s actual && grep -Fq "$message" error || {
    cat actual error >&2
    exit 1
  }
}

expect_output '{"count":0,"label":"☕"}' read counter
test ! -e counter
expect_output 'Stopped at 0.' fail counter
test ! -e counter
expect_output '{"count":41,"label":"winner"}' replay clash
printf '%s\n' '{"count":41,"label":"winner"}' | cmp - clash
"$program" increment counter 1
test "$(LC_ALL=C ls -ld counter | cut -c1-10)" = '-rw-------'
chmod 640 counter
expect_output 'true
false' compare counter
test "$(LC_ALL=C ls -ld counter | cut -c1-10)" = '-rw-r-----'
expect_output 'Stopped at 2.' fail counter
printf '%s\n' '{"count":2,"label":"☕"}' | cmp - counter
expect_output '7
null
null
0' optional maybe
expect_output 'null
true
""
false
true
false
true
"abc"' text words
expect_output 'true
false
true
"ok"' big large

expect_output '{"count":0,"label":"☕"}' load absent
test ! -e absent
reject store.codec loss absent
test ! -e absent
printf '%s' '{"value":7, "version":1, "caption":"tea"}' > legacy
cp legacy current
expect_output '{"count":7,"label":"tea"}' load current
expect_output 'false' reject-before-encode current
reject store.codec loss current
reject store.codec loss-compare current
reject 'Cannot encode tea' fail-save current
cmp legacy current

# Replacing the file with a different encoding of the same value must
# still lose the byte comparison when publication starts.
formatted='{ "version": 1, "value": 7, "caption": "tea" }'
expect_output 'false' other-bytes current "$formatted"
printf '%s' "$formatted" | cmp - current
expect_output 'false
true
{"count":8,"label":"tea"}' swap current
printf '%s\n' '{"version":2,"count":8,"label":"tea"}' | cmp - current
expect_output '{"count":9,"label":"tea"}' change current
printf '%s\n' '{"version":2,"count":9,"label":"tea"}' | cmp - current
cp legacy current
expect_output '{"count":41,"label":"winner"}' rebase current
printf '%s\n' '{"version":2,"count":41,"label":"winner"}' | cmp - current

printf '%s' '{"version":1,"value":0,"caption":"🌿\u0000☕"}' > current
expect_output '{"count":1,"label":"🌿\u0000☕"}' change current
printf '%s\n' '{"version":2,"count":1,"label":"🌿\u0000☕"}' | cmp - current
expect_output '5
null
null
true
0' maybe wrapped
printf '%s\n' '{"value":0}' | cmp - wrapped
for invalid in '{"version":3,"count":1,"label":"tea"}' '{"value":7,"caption":"tea"}'; do
  printf '%s' "$invalid" > current
  reject 'Unsupported counter version' change current
  printf '%s' "$invalid" | cmp - current
done
reject_document() {
  printf '%s' "$1" > current
  reject "$2" change current
  printf '%s' "$1" | cmp - current
}
reject_document '{"version":1,"value":"7","caption":"tea"}' 'Expected int at $.value.'
reject_document '{"version":2,"label":null,"count":7}' 'Expected text at $.label.'
reject_document '{"version":' 'Invalid JSON'
printf '%s\n' 'Store codecs preserved old bytes on failure, retried migrations and checked round trips.'

mkdir invalid
mkdir names
printf old > names/.file
touch names/..x names/.x names/other
expect_output 'directory
directory
missing
["..x",".file",".x","other"]' paths names
chmod 604 names/.file
expect_output 'false
true
"saved"' rewrite names/.file
test "$(LC_ALL=C ls -ld names/.file | cut -c1-10)" = '-rw----r--'
printf saved | cmp - names/.file
ln -s .file names/reference
reject BLAST_IO rewrite names/reference
reject BLAST_IO rewrite missing
test ! -e missing
test -L names/reference
printf saved | cmp - names/.file
expect_output 'directory
directory
missing
["..x",".file",".x","other","reference"]' paths names
reject BLAST_IO read invalid
reject BLAST_IO increment missing/file 1
ln -s counter link
reject BLAST_IO increment link 1
test -L link
printf '%s\n' '{"count":2,"label":"☕"}' | cmp - counter
printf '\377' > invalid/text
reject BLAST_UNICODE increment invalid/text 1
printf '\377' | cmp - invalid/text
printf '%s' '{"count":1,"notes":"keep"}' > invalid/data
reject 'Unexpected field "notes" at $.' increment invalid/data 1
printf '%s' '{"count":1,"notes":"keep"}' | cmp - invalid/data
printf '%s' '{"count":' > invalid/data
reject JSON increment invalid/data 1
printf '%s' '{"count":' | cmp - invalid/data

# Simultaneous first writers and replacements use exactly the same contract.
mkdir shared
pids=""
for worker in 1 2 3 4 5 6 7 8; do
  "$program" increment shared/count 40 > "worker-$worker" &
  pids="$pids $!"
done
failed=0
for pid in $pids; do
  wait "$pid" || failed=1
done
test "$failed" = 0
for output in worker-*; do
  test ! -s "$output"
done
printf '%s\n' '{"count":320,"label":"☕"}' | cmp - shared/count
test "$(ls -A shared)" = count
printf '%s\n' 'File stores preserved failed edits and serialized 320 concurrent changes.'
