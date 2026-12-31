#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-io-check.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
BLAST_MEMORY_AUDIT=1 ./blast "$@" build tests/runtime/files.blast -o "$work/check"
BLAST_MEMORY_AUDIT=1 ./blast "$@" build tests/runtime/file-recovery.blast -o "$work/recover"
BLAST_MEMORY_AUDIT=1 ./blast "$@" build tests/runtime/paths.blast -o "$work/paths"
BLAST_MEMORY_AUDIT=1 ./blast "$@" build tests/runtime/keys.blast -o "$work/keys"
BLAST_MEMORY_AUDIT=1 ./blast "$@" build tests/runtime/utf8.blast -o "$work/utf8"
. ./tests/path-inputs.sh
mkdir "$work/recovery"
(cd "$work/recovery" && check_file_recovery "$work/recover")
mkdir "$work/many"
(cd "$work/many" && check_keys "$work/keys")
cd "$work"
LC_ALL=C awk 'BEGIN {
  for (width=1; width<=4; width++) {
    for (lead=0; lead<256; lead++) {
      printf "%70s%c", "", lead
      for (i=1; i<width; i++) printf "%c", 128
      printf "%67s", ""
    }
  }
}' > utf8-cases
for unit in '\340\237\277' '\340\240\200' '\355\240\200' '\355\237\277' \
            '\360\217\277\277' '\360\220\200\200' '\364\220\200\200' '\364\217\277\277'; do
  printf '%70s%b%67s' '' "$unit" '' >> utf8-cases
done
./utf8 utf8-cases
ln -s 'test/🚆.txt' link
./paths > actual
cat >expected <<'RESULT'
missing
directory
link
0
file
true
1
🚆.txt
one
abc
ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
RESULT
cmp expected actual
printf 'abc' > expected
cmp expected 'test/🚆.txt'
status=0
./paths --bad > actual 2>error || status=$?
test "$status" = 1 && test ! -s actual && grep -q '^BLAST_IO ' error || exit 1
printf Alpha > a
printf Bravo > b
printf Delta > d
printf Xray > x
printf Echo > e
printf India > i
printf Quebec > q
printf '\000\377ok\377\200' > blob
# a, b, d and x share their low three hash bits in this eight-slot table.
compare_result() {
  printf '%b' "$1" > expected
  shift
  ./check "$@" > actual 2> error || { cat error >&2; return 1; }
  test ! -s error
  cmp expected actual
}
reject_input() {
  code=$1
  shift
  status=0
  ./check "$@" >actual 2>error || status=$?
  test "$status" = 1 && test ! -s actual && grep -q "^$code " error || {
    printf '%s\n' "Expected $code for $* and received status $status" >&2
    cat error >&2
    return 1
  }
}
compare_result 'Xray\nBravo\nAlpha\nDelta\n' collisions
compare_result '4\nQuebec\nAlpha\nIndia\nEcho\nfalse\ntrue\nfalse\nBravo\nEcho\nBravo\n0\n' snapshot
compare_result 'true\nfalse\n6\n128\n255\n0\n4\n-1\nok\n128\n' binary
cmp blob copy
compare_result '4\n' range 1 4
printf '\377ok\377' > exact
cmp exact slice
rm slice
compare_result '0\n' range 6 0
test ! -s slice
reject_input BLAST_RANGE range -1 1
reject_input BLAST_RANGE range 7 0
reject_input BLAST_RANGE range 5 2
reject_input BLAST_RANGE range 0 -1
reject_input BLAST_RANGE range 5 9223372036854775807
reject_input BLAST_RANGE byte
reject_input BLAST_INDEX bad-index -1
reject_input BLAST_INDEX bad-index 1
reject_input BLAST_FILE_KEY duplicate
reject_input BLAST_FILE_KEY missing
reject_input BLAST_UNICODE unicode
reject_input BLAST_UNICODE text
reject_input BLAST_IO absent
reject_input BLAST_IO path
# Place a Unicode scalar across the first read boundary. Also try a needle
# larger than a chunk, with its last byte distinguishing a near miss.
LC_ALL=C; export LC_ALL
dd if=/dev/zero bs=65534 count=1 2>/dev/null | tr '\000' Z > haystack
printf 'J🚀N' >> haystack
dd if=/dev/zero bs=70000 count=1 2>/dev/null | tr '\000' B > needle
printf C >> needle
cat needle >> haystack
printf END >> haystack
compare_result 'true\nfalse\ntrue\nfalse\ntrue\ntrue\nfalse\n' search
# A blocking handshake keeps the file change precisely between calls.
mkfifo go ready
./check old <go >ready 2>error &
child=$!
exec 3>go
exec 4<ready
read -r message <&4
test "$message" = ready
printf Updated > a
exec 3>&-
cat <&4 >actual
exec 4<&-
wait "$child"
test ! -s error
printf 'Alpha\nUpdated\n' >expected
cmp expected actual
printf '%s\n' "Native file contracts passed for blast ${*:-development}."
