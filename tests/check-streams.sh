#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-streams.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

if [ "$#" = 0 ]; then
  ./blast build tests/runtime/streams.blast -o "$work/stream" >/dev/null
  ./blast build examples/stream.blast -o "$work/first-match" >/dev/null
  program=$work/stream
else
  program=$1
fi
cd "$work"

check() {
  printf '%s\n' "$1" > expected
  shift
  "$program" "$@" > actual 2> error || { cat error >&2; exit 1; }
  test ! -s error
  cmp expected actual
}

reject() {
  code=$1
  shift
  result=0
  "$program" "$@" > actual 2> error || result=$?
  test "$result" = 1 && grep -qF "$code" error || { cat actual error >&2; exit 1; }
}

: > empty
check 'true' lines empty 1
check '0' chunks empty 1
reject BLAST_CHUNK chunks empty 0
reject BLAST_CHUNK lines empty -1
reject BLAST_IO first missing
printf 'first\r\n\r\r\n🚀\rbye' > mixed
check '"first"
""
""
"🚀"
"bye"
true' lines mixed 5
reject BLAST_LINE_LIMIT lines mixed 4
test ! -s actual
(ulimit -n 64; check 0 early mixed)
reject BLAST_CLOSED close mixed
printf 'false\ntrue\n' | cmp - actual
check 'first
replacement' replace mixed

printf '\000\377\001\n' > raw
check 'true
true
true' binary raw
reject BLAST_UNICODE lines raw 16
test ! -s actual

# Split CRLF at exactly 64 KiB and cut through each byte of a four-byte scalar.
for prefix in 65532 65533 65534 65535 65536 131073; do
  printf '%*s🚀\r\ntail' "$prefix" '' > boundary
  "$program" lines boundary "$((prefix + 4))" > actual
  printf '"%*s🚀"\n"tail"\ntrue\n' "$prefix" '' | cmp - actual
  reject BLAST_LINE_LIMIT lines boundary "$((prefix + 3))"
  test ! -s actual
done
printf '%65535s\r\nend\n' '' > boundary
"$program" lines boundary 65535 > actual
printf '"%65535s"\n"end"\ntrue\n' '' | cmp - actual
BLAST_THREADS=3 check 65541 shared boundary

printf '\357\273\277{"sensor":"💡","value":0}\r\n{"sensor":"ok","value":-1}' > readings
check '{"sensor":"💡","value":0}
{"sensor":"ok","value":-1}' typed readings
printf '\n{"sensor":"late","value":"oops"}\n' >> readings
check '💡' first readings
if [ "$#" = 0 ]; then
  ./first-match readings ok > actual
  printf '%s\n' '{"sensor":"ok","value":-1,"note":null}' | cmp - actual
fi
reject 'JSON Lines row 3. Expected int at $.value.' typed readings
printf '%s\n' '{"sensor":"💡","value":0}' '{"sensor":"ok","value":-1}' | cmp - actual
printf 'null\n42\nfalse\n' > values
check 'null
42
false' values values
printf '\n' >> values
reject 'JSON Lines row 4.' values values

# The sparse input is larger than the reader's whole address-space budget.
dd if=/dev/zero of=large bs=1048576 count=1 seek=127 2>/dev/null
if [ "$#" = 0 ] && [ "$(uname -s)" = Linux ]; then
  (ulimit -v 65536; check 134217728 chunks large 65536)
else
  check 134217728 chunks large 65536
fi
printf 'first\n' | dd of=large conv=notrunc 2>/dev/null
(ulimit -n 64; check 0 early large)
reject BLAST_LINE_LIMIT lines large 1048576
printf '"first"\n' | cmp - actual
printf '%s\n' 'Bounded reads, early exit, shared cursors, UTF-8 boundaries and typed JSON Lines passed.'
