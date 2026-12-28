#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-sanitizers.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_MEMORY_AUDIT=1
instrument() {
  sanitizer=$1
  ./blast emit "$2" > "$work/input.ll"
  case "$sanitizer" in
    address) pattern='__asan_report_(load|store)' ;;
    thread) pattern='__tsan_(read|write)' ;;
  esac
  sed -E "s/^(define .*\\))([^{]*\\{)$/\\1 sanitize_${sanitizer}\\2/" "$work/input.ll" > "$work/program.ll"
  if grep '^define ' "$work/program.ll" | grep -v "sanitize_$sanitizer" >/dev/null; then
    printf 'Missing %s instrumentation\n' "$sanitizer" >&2
    exit 1
  fi
  clang -Wno-override-module -x ir -O1 -fsanitize="$sanitizer" "$work/program.ll" $blast_link -o "$work/instrumented"
  nm "$work/instrumented" > "$work/symbols"
  grep -Eq "$pattern" "$work/symbols"
}
. ./tests/path-inputs.sh
. ./tests/async-results.sh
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
done
