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
check 'null
true' resume empty
check '[]' batches empty 4
reject BLAST_BATCH_SIZE batches empty 0
check '0' chunks empty 1
reject BLAST_CHUNK chunks empty 0
reject BLAST_CHUNK lines empty -1
printf '4\n-7\n8\n20\n10\n6\n3' > entries
check '[]
[14,7,15]
20
[0,6,12]
null' scan entries
check '[]
[[4,-7],[-7,8]]
20
[[10,6],[6,3]]
null
BLAST_RANGE
[["4","-7"],["20","10"]]
"6"' windows entries
printf '🚀\r\n\nlonger\rallowed\nabc\n12345' > limits
check '[]
["🚀",""]
"longer"
"allowed"
BLAST_LINE_LIMIT
true' lineLimit limits 4
reject BLAST_LINE_LIMIT lineLimit limits 3
check 'BLAST_LINE_LIMIT
true' limitedParallel limits 4
check '[4,0,6,7,3,5]
false' limitedParallel limits 7
printf '12\r\n!\n9\r20\n1\n123\n' > limited-rows
check 'BLAST_CHUNK
12' invalidLimit limited-rows 0
check 'BLAST_CHUNK
12' invalidLimit limited-rows -1
check '12
JSON Lines row 2. Invalid JSON at byte 0. Expected an object, array, string, number, Boolean or null.
[9,20]
BLAST_LINE_LIMIT
true' limitedRows limited-rows 2
reject BLAST_IO first missing
awk 'BEGIN { for (i = 0; i < 150; i++) print i }' > cursor-lines
check '{"message":"66","task":66}
"128"' parallel cursor-lines
check '[128,134,127]
"128"
[21,129,129]' settled cursor-lines
check '[{"left":"0","right":7},{"left":"1","right":8}]
"2"
[{"left":11,"right":"3"},{"left":12,"right":"4"}]
"5"
[{"left":"6","right":"0"},{"left":"7","right":"1"}]
"8"
"2"' pairs cursor-lines
printf 'first\r\n\r\r\n🚀\rbye' > mixed
check '"first"
""
{"line":"","i":0}
{"line":"🚀","i":1}
{"line":"bye","i":2}
true' resume mixed
check '{"i":0,"lines":["first",""]}
{"i":1,"lines":["","🚀"]}
{"i":2,"lines":["bye"]}
[["first",""],["","🚀"],["bye"]]' batches mixed 2
check '{"i":0,"lines":["first","","","🚀","bye"]}
[["first","","","🚀","bye"]]' batches mixed 9223372036854775807
check '["first",""]
BLAST_CANCELLED
BLAST_CANCELLED
""
[["🚀","bye"]]' cancel mixed
check '1
""
["0🚀","1bye"]
null
""
{"first":1,"":2,"🚀":1,"bye":1}' queries mixed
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
check 'BLAST_CHUNK
false
BLAST_UNICODE
true
BLAST_CLOSED' status raw 4
printf 'too long' > over
check 'BLAST_CHUNK
false
BLAST_LINE_LIMIT
true
BLAST_CLOSED' status over 7

# The writer withholds LF until the first line is delivered. Switch to
# a byte read for the next operation and leave a bare CR before '!'.
mkfifo packets replies
"$program" pipe packets >replies 2>error &
child=$!
exec 4<replies
exec 3>packets
printf 'first\r' >&3
read -r message <&4
test "$message" = first
printf '\nBtail\r!done\r\n' >&3
exec 3>&-
cat <&4 >actual
exec 4<&-
wait "$child" || { cat error >&2; exit 1; }
test ! -s error
printf 'B\ntail\n!done\ntrue\n' | cmp - actual

# Keep the allocation check within one read. A row that crosses a
# buffer boundary can grow once and that growth also counts.
awk 'BEGIN {for(i=1;i<=8192;i++)print i}' > short
check '8192
8192
0' storage short

# Every row must survive shared reads exactly once, in any task order.
awk 'BEGIN {for(i=1;i<=16384;i++)print i}' > ids
awk '{printf "%s%s",$1,(NR%3==0 ? "\r\n" : (NR%3==1 ? "\r" : "\n"))}' ids > numbered
for jobs in 1 2 8; do
  BLAST_THREADS=$jobs "$program" rows numbered >actual 2>error || { cat error >&2; exit 1; }
  test ! -s error
  LC_ALL=C sort -n actual | cmp - ids
done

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
check '65535
true
true' switch boundary

# Keep both complete results alive while reading a short binary tail.
# The three bytes need only their header and trailing zero.
printf '%65536s' '' | tr ' ' a > blocks
printf '%65536s' '' | tr ' ' b >> blocks
printf '\000\377\001' >> blocks
check 'true
true
true
true
true
36' blocks blocks

printf '\357\273\277{"sensor":"💡","value":0}\r\n{"sensor":"ok","value":-1}' > readings
check '{"sensor":"💡","value":0}
{"sensor":"ok","value":-1}' typed readings
printf '\n{"sensor":"late","value":"oops"}\n' >> readings
check '💡' first readings
check '[]
[0]
[-1]' prefix readings
if [ "$#" = 0 ]; then
  ./first-match readings ok > actual
  printf '%s\n' '{"sensor":"ok","value":-1,"note":null}' | cmp - actual
fi
reject 'JSON Lines row 3. Expected int at $.value.' typed readings
printf '%s\n' '{"sensor":"💡","value":0}' '{"sensor":"ok","value":-1}' | cmp - actual
reject 'JSON Lines row 3. Expected int at $.value.' grouped readings
printf '[0,-1]\n' | cmp - actual
printf '%s\n' '{"sensor":"last","value":7}' >> readings
check '[]
[-1]
JSON Lines row 3. Expected int at $.value.
[7]' lazy readings
check '{"sensor":"ok","value":-1}
JSON Lines row 3. Expected int at $.value.
{"sensor":"last","value":7}' search readings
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
