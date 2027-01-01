#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-tensors.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1 BLAST_DIAGNOSTICS=text

./blast test tests/compiler/tensor.blast
./blast test tests/compiler/tensor-arithmetic.blast
./blast test tests/compiler/tensor-reductions.blast
./blast test --mutate --json tests/compiler/tensor-probabilities.blast > "$work/gradients"
for value in true false; do
  grep -Fq '"name":"near?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/gradients"
done
./blast test --mutate --json examples/digits.blast > "$work/bars"
for value in true false; do
  grep -Fq '"name":"validBars?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/bars"
done

cp tests/oracles/tensor.blast examples/display.blast "$work/"
./blast build "$work/tensor.blast" -o "$work/direct" > /dev/null
./blast build --emit c "$work/tensor.blast" -o "$work/portable.c" > /dev/null
cc -std=c11 -O2 -fno-strict-aliasing "$work/portable.c" $blast_link -o "$work/portable"

for program in direct portable; do
  "$work/$program" > "$work/report"
  grep -Fq '"batch":128,"scores":1280,"limit":33840,' "$work/report"
  "$work/$program" 8192 > "$work/large"
  grep -Fq '"batch":8192,"scores":81920,"limit":2033712,' "$work/large"
done

# Leave the reference strings alone. Turn off the top bar of zero in the model.
sed 's/0b1111110,/0b0111110,/' examples/display.blast > "$work/display.blast"
result=0
./blast "$work/tensor.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
grep -Fq 'BLAST_FAILURE · Row 0, digit 0, expected 1, got 2.' "$work/error"

./blast build examples/digits.blast -o "$work/digits" > /dev/null
"$work/digits" 1111111 0000001 > "$work/actual"
printf '%s\n' '{"pattern":"1111111","candidates":[8],"score":7}' \
  '{"pattern":"0000001","candidates":[1,4],"score":4}' > "$work/want"
cmp "$work/want" "$work/actual"

result=0
"$work/digits" 1111111 110a110 > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
grep -Fq 'Use seven bars per digit, each 0 or 1.' "$work/error"
printf '%s\n' 'Tensor shapes, inference scores and managed storage checks passed.'
