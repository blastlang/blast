#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-check-kernels.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

./blast bench kernels --record "$work/raw" --json > "$work/out"
cmp "$work/raw/blast.json" "$work/out"
for name in generate scan follow update; do
  grep -Fq '"name":"'"$name"'","count":90' "$work/out"
done
./blast build bench/check-kernels.blast -o "$work/check" > /dev/null
original=$work/raw/blast.samples
reject() {
  result=0
  "$work/check" < "$work/fault" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" || exit 1
  grep -Fq "BLAST_FAILURE · $1" "$work/error"
}
for column in 2 4 6 8; do
  awk -v k="$column" 'NR == 3 { $k = -1 } {print}' "$original" > "$work/fault"
  reject 'Wrong result at seed 1, sample 0.'
done
awk 'NR == 6 { $3 = -1 } {print}' "$original" > "$work/fault"
reject 'The timer moved backward.'
sed '1d' "$original" > "$work/fault"
reject 'Expected six complete kernel runs.'
awk 'NR == 6 { $3 = 0 } {print}' "$original" > "$work/fault"
"$work/check" --json < "$work/fault" > "$work/zero"
grep -Eq '"zeros":[1-9]' "$work/zero"
printf '%s\n' 'Verified all 432 kernel results, changed warmups, missing input and timer boundaries.'
