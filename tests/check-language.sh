#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-language.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
./blast test tests/compiler/records.blast
./blast build tests/compiler/library.blast -o "$work/library"
printf ' 🚀hi \n' | "$work/library" "$work/data" > "$work/out" 2> "$work/error"
printf '🚀hi two one\n6\n240\n🚀\n🚀\n4\ntrue\ntrue\na//b\n7\n0\nok' > "$work/want"
cmp "$work/want" "$work/out"
printf 'done\n' > "$work/want"
cmp "$work/want" "$work/error"
result=0
printf 'another' | "$work/library" "$work/data" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq BLAST_IO "$work/error"
printf '🚀hi two one' > "$work/want"
cmp "$work/want" "$work/data"

runtime_error() {
  result=0
  printf '%s\n' "$2" | ./blast run --json - > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  grep -Fq '"stage":"runtime","code":"'"$1"'"' "$work/error"
  grep -Fq '"frames":[{"function":"<script>","file":"-","line":1,' "$work/error"
}
runtime_error BLAST_SLICE 'import {sliceBytes} from "std:text"; print(sliceBytes("🍒",0,1));'
runtime_error BLAST_INDEX 'let data=[1]; mut data.setAt(2,5);'
runtime_error BLAST_INDEX 'let data:int[]=[]; mut data.dropLast();'
runtime_error BLAST_OVERFLOW 'import {abs} from "std:math"; print(abs(-9223372036854775808));'

sed 's/mut preview.award(400);/preview.scopre = 500;/' examples/player.blast > "$work/typo.blast"
result=0
./blast check --json "$work/typo.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
test ! -s "$work/out"
grep -Fq 'Did you mean score?' "$work/error"
grep -Fq '"text":"score","verified":"types"' "$work/error"
sed 's/preview.scopre/preview.score/' "$work/typo.blast" > "$work/fixed.blast"
./blast check "$work/fixed.blast"
printf '\nprint(missing);\n' >> "$work/typo.blast"
result=0
./blast check --json "$work/typo.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq BLAST_FIELD "$work/error"
if grep -Fq '"fix":' "$work/error"; then exit 1; fi

./blast check --json - > "$work/report" <<'BLAST'
func total(rate: int, cost: int): int return cost + rate * 3; end
func meets(x: int, y: int): bool return x + y * 3 >= 42; end
BLAST
grep -Fq '"code":"BLAST_REUSE","severity":"hint","inside":"meets","call":"total(y, x)"' "$work/report"
for body in 'print(n); return n;' 'return observe(n);'; do
  ./blast check --json - > "$work/report" <<BLAST
func observe(n: int): int $body end
func charge(n: int): int return observe(n) * 5; end
func debit(z: int): int return observe(z) * 5; end
BLAST
  grep -Fq '"diagnostics":[]' "$work/report"
done
printf '%s\n' 'Native library, values, source locations, fixes and reuse hints passed.'
