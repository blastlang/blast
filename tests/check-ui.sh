#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-ui.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

# The same source must fail at the same location in normal and test builds.
for expected in tests/ui/*/*.stderr; do
  if [ ! -f "${expected%.stderr}.blast" ]; then
    printf 'Missing source for %s\n' "$expected" >&2
    exit 1
  fi
done
for input in tests/ui/*/*.blast; do
  expected=${input%.blast}.stderr
  if [ ! -s "$expected" ]; then
    printf 'Missing expected diagnostic for %s\n' "$input" >&2
    exit 1
  fi
  for mode in check test; do
    result=0
    ./blast "$mode" "$input" > "$work/out" 2> "$work/error" || result=$?
    if [ "$result" != 1 ] || [ -s "$work/out" ] || ! cmp -s "$expected" "$work/error"; then
      printf 'Unexpected diagnostic from blast %s %s (exit %s)\n' "$mode" "$input" "$result" >&2
      cat "$work/out" >&2
      diff -u "$expected" "$work/error" >&2 || :
      exit 1
    fi
  done
done
printf '%s\n' 'Compiler diagnostic fixtures passed.'
