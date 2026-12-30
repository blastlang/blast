#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-lazy.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1

if [ "$#" = 0 ]; then
  ./blast build examples/lazy.blast -o "$work/prices" > /dev/null
  "$work/prices" "$work/absent" > "$work/out"
  printf '%s\n' '{"loaded":false}' > "$work/expected"
  cmp "$work/expected" "$work/out"
  test ! -e "$work/absent"
  printf '%s\n' '{"prices":{"tea":1.25,"water":0}}' > "$work/prices.json"
  "$work/prices" "$work/prices.json" tea water cookies > "$work/out"
  printf '%s\n' '{"item":"tea","price":1.25}' '{"item":"water","price":0}' \
    '{"item":"cookies","price":null}' '{"loaded":true}' > "$work/expected"
  cmp "$work/expected" "$work/out"
  ./blast test --mutate --json tests/compiler/lazy.blast > "$work/report"
  for name in 'ready?' 'broken?'; do
    for value in true false; do
      grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
    done
  done
  ./blast build tests/runtime/lazy.blast -o "$work/lazy" > /dev/null
  program=$work/lazy
else
  program=$1
fi

printf 'once' > "$work/once"

for workers in 1 2 8; do
  dir="$work/$workers"
  mkdir "$dir"
  BLAST_THREADS=$workers "$program" "$dir" > "$work/out" 2> "$work/error" || {
    cat "$work/out" "$work/error" >&2
    exit 1
  }
  test ! -s "$work/error" || { cat "$work/error" >&2; exit 1; }
  printf '%s readers 257 successes 257 failures 1025 lookups\n' "$workers" > "$work/expected"
  cmp "$work/expected" "$work/out"
  cmp "$work/once" "$dir/first"
  cmp "$work/once" "$dir/second"
  test ! -e "$dir/unused"
done
printf '%s\n' 'Shared lazy values ran each requested loader once with 1, 2 and 8 threads.'
