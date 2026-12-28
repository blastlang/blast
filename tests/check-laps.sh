#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-laps.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
if [ "$#" -gt 1 ] || { [ "$#" = 1 ] && [ "$1" != --all ]; }; then
  printf '%s\n' 'Use tests/check-laps.sh [--all].' >&2
  exit 2
fi
cp tests/oracles/laps.blast examples/scoring.blast "$work/"
./blast test --mutate examples/scoring.blast
./blast examples/qualifying.blast 71240 3 > "$work/out" 2> "$work/events"
printf 'Qualified · 74240 ms\n' > "$work/want"
cmp "$work/out" "$work/want"
grep -qF '"adjustedMs":74240,"qualifies":true' "$work/events"
./blast build examples/qualifying.blast -o "$work/qualifying"
"$work/qualifying" 74001 1 > "$work/out" 2> "$work/events"
printf 'Missed the cutoff · 75001 ms\n' > "$work/want"
cmp "$work/out" "$work/want"
grep -qF '"adjustedMs":75001,"qualifies":false' "$work/events"
if grep -aqF 'Lap input' "$work/qualifying"; then exit 1; fi
for pair in '-1 0' '3600000 0' '0 -1' '0 1000'; do
  result=0
  "$work/qualifying" "${pair% *}" "${pair#* }" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  grep -qF 'Use 0 to 3599999 milliseconds and 0 to 999 cones.' "$work/error"
done

./blast "$work/laps.blast" > "$work/out"
grep -Fx 'Checked 6152 lap inputs.' "$work/out"
if [ "$#" = 1 ]; then
  ./blast build "$work/laps.blast" -o "$work/check"
  "$work/check" --all > "$work/out"
  grep -Fx 'Checked 3600000000 lap inputs.' "$work/out"
fi

challenge() {
  sed "s/return adjusted(rawMs, cones) <= 75000;/return $1;/" examples/scoring.blast > "$work/scoring.blast"
  result=0
  ./blast "$work/laps.blast" > "$work/out" 2> "$work/error" || result=$?
  if [ "$result" != 1 ] || [ -s "$work/error" ] || ! grep -Fxq "$2" "$work/out"; then
    printf 'Expected a specific counterexample for %s\n' "$1" >&2
    cat "$work/out" "$work/error" >&2
    exit 1
  fi
}
challenge 'true' 'raw=75001 cones=0 expected=false actual=true'
challenge 'false' 'raw=75000 cones=0 expected=true actual=false'
challenge 'rawMs <= 75000' 'raw=75000 cones=1 expected=false actual=true'
challenge 'adjusted(rawMs, cones) < 75000' 'raw=75000 cones=0 expected=true actual=false'
challenge 'rawMs === 71240' 'raw=75000 cones=0 expected=true actual=false'
challenge 'rawMs === 23456 ? false : adjusted(rawMs, cones) <= 75000' 'raw=23456 cones=0 expected=true actual=false'
printf '%s\n' 'Six incorrect scoring rules failed at the expected inputs.'
