#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-streams.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

if [ "$#" = 0 ]; then
  ./blast test std:streams/delimited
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
reject 'Unknown stream test case.' missing-case empty
test ! -s actual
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
printf 'head\r\n42\nfalse\r12345\n99999\n' > shared-lines
check 'false
"head"
42
false
12345
BLAST_LINE_LIMIT
true
true
true' shareLines shared-lines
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
printf 'skip\n0\n17\nnone\n' > amounts
check '0
"17"
null
null' firstNumber amounts
check '0
1
2
3
{"matched":["0","17"],"rest":["skip","none"]}
null' partition amounts
check '0
1
2
false
"none"' one amounts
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

# A clean boundary ends iteration. A short final record closes every alias.
check 'end
false
end' frame-status empty 8
reject BLAST_CHUNK frames empty 0
test ! -s actual
printf 'abc' > letters
check 'BLAST_CHUNK
A read chunk needs a positive byte limit.
false
a' frame-status letters -1
check '2
false
c' frame-status letters 2
check '3
false
end' frame-status letters 3
check 'stream.truncated
Expected 4 bytes. Read 3.
true
BLAST_CLOSED' frame-status letters 4
check 'stream.truncated
Expected 9223372036854775807 bytes. Read 3.
true
BLAST_CLOSED' frame-status letters 9223372036854775807

# Split the filename after one byte. The decoded text must still work
# with the file system when the next read grows its backing buffer.
name=$(printf '%063d' 139)
printf 'across a refill' > "$name"
printf '%65535s%s' '' "$name" > split-path
check '65535
63
across a refill' frame-path split-path 63

# Compare individual records byte for byte on both sides of each refill.
for size in 4 65535 65536 65537 131075; do
  printf '\000\377\r\n' > frame-a
  if [ "$size" -gt 4 ]; then printf '%*s' "$((size - 4))" '' >> frame-a; fi
  printf '%*s\001\n' "$((size - 2))" '' > frame-b
  cat frame-a frame-b > stream.bin
  check "$size
$size
true
false
true" frames stream.bin "$size"
  cmp frame-a frame-0
  cmp frame-b frame-1
  rm frame-0 frame-1
done

printf '!' >> stream.bin
reject 'stream.truncated' frames stream.bin 131075
grep -Fq 'Expected 131075 bytes. Read 1.' error
printf '131075\n131075\n' | cmp - actual
cmp frame-a frame-0
cmp frame-b frame-1
test ! -e frame-2

# Four tasks share a reader. Seven-byte records straddle several refills.
awk 'BEGIN {for(i=1000000;i<1032768;i++)print i}' > frame-ids
tr -d '\n' <frame-ids > joined
for jobs in 1 2 8; do
  BLAST_THREADS=$jobs "$program" frame-numbers joined >actual 2>error || { cat error >&2; exit 1; }
  test ! -s error
  LC_ALL=C sort -n actual | cmp - frame-ids
done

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

# No EOF or extra byte should be needed to deliver a complete frame.
"$program" frame-pipe packets >replies 2>error &
child=$!
exec 4<replies
exec 3>packets
printf 'start\r' >&3
read -r message <&4
test "$message" = start
printf '\n12' >&3
printf '34' >&3
read -r message <&4
test "$message" = 1234
printf 'Btail\n' >&3
cat <&4 >actual
exec 3>&-
exec 4<&-
wait "$child" || { cat error >&2; exit 1; }
test ! -s error
printf 'B\ntail\n' | cmp - actual

# Keep the allocation check within one read. A row that crosses a
# buffer boundary can grow once and that growth also counts.
awk 'BEGIN {for(i=1;i<=8192;i++)print i}' > short
check '8192
8192
0' storage short

# Two columns and 2,048 rows fit in one read. The header already maps
# both fields. A second list of cells per row would add 2,048 allocations.
awk 'BEGIN {print "paidOn,id"; for(i=1;i<=1024;i++)print "2024-02-29,007\n,007"}' > amounts.csv
"$program" payment-storage amounts.csv > actual 2> error || { cat error >&2; exit 1; }
test ! -s error
awk 'NR == 3 && /^[0-9]+$/ && $1 > 0 && $1 <= 15360 { ok=1 } END { exit !ok }' actual || {
  cat actual >&2
  exit 1
}
sed '3d' actual > summary
printf '29696\n1024\n0\n0\n' | cmp - summary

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

printf '\357\273\277id,"name"\n007,"tea\n""🍵"""\r\n,\r\n\r\n2,\000' > cells
check '["id","name"]
["007","tea\u000a\"🍵\""]
["",""]
[""]
["2","\u0000"]' cells cells csv
printf 'a\t"b\tc,d"\t\n' > sheet
check '["a","b\u0009c,d",""]' cells sheet tsv
printf '\357\273\277' > bom
"$program" cells bom csv > actual 2> error
test ! -s actual && test ! -s error
printf '\r\n' >> bom
check '[""]' cells bom csv
printf 'a,"b\r\nc",\r\nx,y\n' > limited
check 'BLAST_CHUNK
false
["a","b\u000d\u000ac",""]
["x","y"]
false
BLAST_CLOSED' row-limit limited 9
check 'BLAST_CHUNK
false
BLAST_LINE_LIMIT
true
BLAST_CLOSED' row-limit limited 8
printf 'first,"lost\n' > malformed
check 'BLAST_CHUNK
false
stream.row
true
BLAST_CLOSED' row-limit malformed 99
reject 'Missing closing quote.' cells malformed csv
printf 'ab"c,d\n' > malformed
reject 'A quoted field must start' cells malformed csv
printf '"a"b,c\n' > malformed
reject 'Expected a separator' cells malformed csv
printf 'skip,1\nhit,"2\n3"\r\nkeep,4\r"bad' > tail
check '[]
["hit","2\u000a3"]
["keep","4"]' row-resume tail
reject 'Delimited row 4.' cells tail csv

# Cross a refill inside a doubled quote, a scalar and an embedded CRLF.
for suffix in '""a' '🍵' 'x'; do
  printf '"%65534s%s\r\nb",last\r\n' '' "$suffix" > split
  case "$suffix" in
    '""a') encoded='\"a' ;;
    *) encoded=$suffix ;;
  esac
  printf '["%65534s%s\\u000d\\u000ab","last"]\n' '' "$encoded" > expected
  "$program" cells split csv > actual 2> error
  test ! -s error
  cmp expected actual
done

awk 'BEGIN { for (i = 0; i < 10000; i++) printf "%d,\"%d\r\n\"\"row\",\r\n", i, i }' > multiline
awk 'BEGIN { for (i = 0; i < 10000; i++) print i }' > expected
BLAST_THREADS=8 "$program" row-workers multiline > observed 2> error || { cat error >&2; exit 1; }
test ! -s error
LC_ALL=C sort -n observed > actual
cmp expected actual

printf '\357\273\277state\tid\r\nsold\t007\rheld\t000\nsold\t001' > orders.TSV
printf 'orders\r\nstate\tid\rsold\t011\r\n"x,\ny",2\nheld\t012' > mixed-rows
check 'orders
{"id":"011","state":"sold","note":"none"}
["x,\u000ay","2"]
{"id":"012","state":"held","note":"none"}
null
true' mixed-rows mixed-rows
check '[{"id":"007","state":"sold","note":"none"},{"id":"000","state":"held","note":"none"}]
[{"id":"001","state":"sold","note":"none"}]
true' records orders.TSV 11
reject BLAST_LINE_LIMIT records orders.TSV 10
reject BLAST_CHUNK records orders.TSV 0
reject stream.format records cells 64
: > empty.csv
check 'true' records empty.csv 1
printf 'id,state\n' > empty.csv
check 'true' records empty.csv 8
printf 'id,id\n1,2' > dupe.csv
reject stream.header records dupe.csv 16
(ulimit -n 64; check '0
0' record-storage dupe.csv)
printf 'id,\r\n1,2' > blank.csv
reject stream.header records blank.csv 16
printf 'id,"multi\nline"\r\n01,"x\ry"\n' > multiline.csv
check '{"id":"01","multi\u000aline":"x\u000dy"}' raw-records multiline.csv
printf '\357\273\277state,id\r\nsold,007\r\nlost,009\r\nheld,000\r\n' > invalid.CSV
check '{"id":"007","state":"sold","note":"none"}
stream.record
Delimited row 3. Expected a declared enum case at $.state.
false
{"id":"000","state":"held","note":"none"}
true' record-recover invalid.CSV
printf 'id,state\n01,held\n02,held,extra\n03,sold' > width.csv
check '{"id":"01","state":"held","note":"none"}
stream.record
Delimited row 3. Invalid delimited text at byte 13. The row width does not match the header.
false
{"id":"03","state":"sold","note":"none"}
true' record-recover width.csv

printf 'paid\ttotal\tid\tprice\trate\tunits\tnote\r\nfalse\t18446744073709551616\t007\t1.50\t2e-2\t000\t\r\ntrue\t1\t008\tprivate\t1\t1\tx\ntrue\t-1\t009\t0.0\t0\t\t"two\nlines"' > sales.TSV
check '{"id":"007","total":18446744073709551616,"units":0,"paid":false,"price":1.5,"rate":0.02,"note":""}
stream.record
Delimited row 3. Expected decimal at $.price.
{"id":"009","total":-1,"units":null,"paid":true,"price":0,"rate":0,"note":"two\u000alines"}' sales sales.TSV

printf 'paidOn,id\r\n"2024-02-29",01\r\n1900-02-29,02\r\n,03\r\n2027-01-01,04' > payments.csv
check '{"id":"01","paidOn":{"year":2024,"month":2,"day":29}}
stream.record
Delimited row 3. Expected Date at $.paidOn. Use YYYY-MM-DD.
{"id":"03","paidOn":null}
{"id":"04","paidOn":{"year":2027,"month":1,"day":1}}' payments payments.csv

printf 'raw,id,paid,price,total,units,rate\n007,0001,,,,,\ntrue,08,false,0.00,000,0,0\n' > purchases.csv
check '{"id":"0001","units":null,"paid":null,"price":null,"rate":null,"total":null,"note":"missing","raw":"007"}
{"id":"08","units":0,"paid":false,"price":0,"rate":0,"total":0,"note":"missing","raw":"true"}' purchases purchases.csv
printf 'id\traw\tnote\r\n02\t"say ""hi"""\t\r\n' > purchases.tsv
check '{"id":"02","units":null,"paid":null,"price":null,"rate":null,"total":null,"note":"","raw":"say \"hi\""}' purchases purchases.tsv
printf 'paidOn,extra,id\nwrong,n,23\n' > extra.csv
check 'stream.record
Delimited row 2. Unexpected field "extra" at $.' payments extra.csv
printf 'paidOn,extra,other,id\nwrong,n\nwrong,n,b,23\n,2,c,24\n' > deferred.csv
check 'stream.record
Delimited row 2. Invalid delimited text at byte 7. The row width does not match the header.
stream.record
Delimited row 3. Unexpected field "extra" at $.
stream.record
Delimited row 4. Unexpected field "extra" at $.' payments deferred.csv
printf 'paidOn\n2024-02-29\n' > missing.csv
check 'stream.record
Delimited row 2. Missing field at $.id.' payments missing.csv

# The sparse input is larger than the reader's whole address-space budget.
dd if=/dev/zero of=large bs=1048576 count=1 seek=127 2>/dev/null
if [ "$#" = 0 ] && [ "$(uname -s)" = Linux ]; then
  (ulimit -v 65536; check 134217728 chunks large 65536)
else
  check 134217728 chunks large 65536
fi
printf 'first\n' | dd of=large conv=notrunc 2>/dev/null
(ulimit -n 64; check 0 early large)
(ulimit -n 64; check '0
0' row-early large)
reject BLAST_LINE_LIMIT lines large 1048576
printf '"first"\n' | cmp - actual
printf '%s\n' 'Bounded reads, binary frames, early exit, shared cursors, UTF-8 boundaries, typed JSON Lines and delimited records passed.'
