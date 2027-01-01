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
test "$(grep -c '^usage ' "$original")" -eq 6
for name in userMicros systemMicros; do
  grep -Fq '"name":"'"$name"'","count":6' "$work/out"
done
case "$(uname -s)" in
  Linux) grep -Fq '"energyNanojoules":null' "$work/out" ;;
esac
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

# A quarter nanosecond per item in each recorded scan. The first
# three rows per seed are warmups and must stay out of the mean.
awk '$1 == "usage" { $0 = "usage 42 0 3 456 789 1001" }
     $1 ~ /^[0-9]+$/ && $1 >= 3 { $5 = 65536 }
     {print}' "$original" > "$work/values"
"$work/check" --json < "$work/values" > "$work/known"
grep -Fq '"name":"scan","items":262144,"mean":250,"slowest":250' "$work/known"
grep -Fq '"name":"energyNanojoules","count":6,"mean":1001' "$work/known"
grep -Fq '"name":"userMicros","count":6,"mean":0' "$work/known"
awk '$1=="usage" { $5 = $6 = $7 = "-" } {print}' "$work/values" > "$work/absent"
"$work/check" --json < "$work/absent" > "$work/known"
grep -Fq '"instructions":null,"cycles":null,"energyNanojoules":null' "$work/known"
grep -v '^usage ' "$original" > "$work/old"
"$work/check" --json < "$work/old" > "$work/known"
grep -Fq '"userMicros":null' "$work/known"
awk 'NR == 22 { $7 = "-" } {print}' "$work/values" > "$work/fault"
reject 'Incomplete energyNanojoules readings across kernel runs.'
awk 'NR == 22 { $6 = 0 } {print}' "$work/values" > "$work/fault"
reject 'Invalid process usage measurement.'
awk 'NR == 22 { $3 = -1 } {print}' "$work/values" > "$work/fault"
reject 'Invalid process usage measurement.'
awk 'NR == 22 { $1 = "other" } {print}' "$work/values" > "$work/fault"
reject 'Expected a process usage record.'
printf '%s\n' 'Verified all 432 kernel results, warmups, timer boundaries, costs and missing counters.'
