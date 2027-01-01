#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
blast_link_settings
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-statistics.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_NO_CACHE=1 BLAST_MEMORY_AUDIT=1 BLAST_DIAGNOSTICS=text

./blast test tests/compiler/statistics.blast
./blast test --mutate --json library/tolerance.blast > "$work/tests"
for value in true false; do
  grep -Fq '"name":"near?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/tests"
done
source=tests/oracles/statistics.blast
./blast build "$source" -o "$work/direct" > /dev/null
./blast build --emit c "$source" -o "$work/portable.c" > /dev/null
cc -std=c11 -O2 -fno-strict-aliasing "$work/portable.c" $blast_link -o "$work/portable"
for version in direct portable; do
  "$work/$version" > "$work/report"
  grep -qF '"name":"translated","count":30000' "$work/report"
  if [ "$#" = 1 ]; then
    "$work/$version" "$1" > "$work/norris"
    grep -qF '"name":"Norris","count":36' "$work/norris"
    cat "$work/norris"
  fi
done

./blast build examples/calibration.blast -o "$work/calibration" > /dev/null
printf '%s\n' '0 9' '1 11' '2 13' '3 15' > "$work/points"
"$work/calibration" "$work/points" > "$work/fit"
grep -Fqx '{"count":4,"slope":2,"intercept":9,"slopeError":0,"interceptError":0,"residualDeviation":0,"squaredError":0,"rSquared":1}' "$work/fit"

printf '%s\n' '4 17 16' >> "$work/points"
result=0
"$work/calibration" "$work/points" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
grep -Fq 'BLAST_FAILURE · Expected two values on row 5.' "$work/error"
printf '%s\n' 'Calibration, sample statistics and independent regression checks passed.'
