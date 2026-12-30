#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-calendar.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

# Standard modules don't participate in a user's mutation run. Check a
# standalone copy of the internal rules so these tests never enter a project.
cp library/calendar/gregorian.blast "$work/gregorian.blast"
cat > "$work/rules.blast" <<'BLAST'
import "./gregorian" { leapYear?, validDate?, dayNumber, wholeDays, weekday }

test "century and ordinary years follow the Gregorian rule" do
  expect(leapYear?(1900)).toEqual(false)
  expect(leapYear?(2000)).toEqual(true)
  expect(leapYear?(2024)).toEqual(true)
  expect(leapYear?(2025)).toEqual(false)
  expect(validDate?(2024, 2, 29)).toEqual(true)
  expect(validDate?(2025, 2, 29)).toEqual(false)
  expect(validDate?(1999, 13, 1)).toEqual(false)
  expect(validDate?(2000, 4, 31)).toEqual(false)
  expect(validDate?(0, 12, 31)).toEqual(false)
  expect(validDate?(10_000, 1, 1)).toEqual(false)
end

test "midnight rounds down on both sides of 1970" do
  expect(dayNumber(1, 1, 1)).toEqual(-719_162)
  expect(dayNumber(1970, 1, 1)).toEqual(0)
  expect(dayNumber(2000, 1, 1)).toEqual(10_957)
  expect(dayNumber(9999, 12, 31)).toEqual(2_932_896)
  expect(wholeDays(-86_401)).toEqual(-2)
  expect(wholeDays(-86_400)).toEqual(-1)
  expect(wholeDays(-1)).toEqual(-1)
  expect(wholeDays(0)).toEqual(0)
  expect(wholeDays(86_399)).toEqual(0)
  expect(wholeDays(86_400)).toEqual(1)
  expect(weekday(-719_162)).toEqual(1)
  expect(weekday(-1)).toEqual(3)
  expect(weekday(0)).toEqual(4)
end
BLAST
./blast test --mutate --json "$work/rules.blast" > "$work/rules.json"
for rule in 'leapYear?' 'validDate?'; do
  for value in true false; do
    grep -Fq '"name":"'"$rule"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/rules.json"
  done
done
./blast test tests/compiler/calendar.blast
./blast build tests/oracles/calendar.blast -o "$work/check" > /dev/null
before=$(date +%s)
now=$("$work/check" now)
after=$(date +%s)
test "$before" -le "$now" && test "$now" -le "$after" || exit 1

printf '%s\n' '0001-01-01 1' '0001-01-02 2' '0001-01-03 3' > "$work/days"
"$work/check" dates "$work/days"
printf '%s\n' '0001-01-01 7' > "$work/wrong"
result=0
"$work/check" dates "$work/wrong" > "$work/out" 2> "$work/err" || result=$?
test "$result" = 1 && grep -Fq 'Expected 0001-01-01 with weekday 7' "$work/err" || exit 1

# These are historical instants or fixed UTC. No future rule is assumed.
cat > "$work/rows" <<'ROWS'
UTC -1 0 1969-12-31T23:59:59 UTC
UTC 2147483648 0 2038-01-19T03:14:08 UTC
America/New_York 1710053999 -18000 2024-03-10T01:59:59 EST
America/New_York 1710054000 -14400 2024-03-10T03:00:00 EDT
America/New_York 1730611800 -14400 2024-11-03T01:30:00 EDT
America/New_York 1730615400 -18000 2024-11-03T01:30:00 EST
America/Santiago 1725767999 -14400 2024-09-07T23:59:59 -04
America/Santiago 1725768000 -10800 2024-09-08T01:00:00 -03
Asia/Kathmandu 1710471713 20700 2024-03-15T08:46:53 +0545
Australia/Lord_Howe 1712415599 39600 2024-04-07T01:59:59 +11
Australia/Lord_Howe 1712415600 37800 2024-04-07T01:30:00 +1030
Pacific/Apia 1325239199 -36000 2011-12-29T23:59:59 -10
Pacific/Apia 1325239200 50400 2011-12-31T00:00:00 +14
ROWS
while read -r region rest; do
  if [ "$region" = UTC ] || [ -f "/usr/share/zoneinfo/$region" ]; then
    printf '%s %s\n' "$region" "$rest" >> "$work/zones"
  else
    printf 'Skipped %s. Install the system time zone database for this observation.\n' "$region"
  fi
done < "$work/rows"
TZ=UTC "$work/check" zones "$work/zones"
TZ=Pacific/Apia "$work/check" zones "$work/zones"
printf '%s\n' 'UTC 0 3600 1970-01-01T00:00:00 UTC' > "$work/wrong"
result=0
"$work/check" zones "$work/wrong" > "$work/out" 2> "$work/err" || result=$?
test "$result" = 1 && grep -Fq 'Expected UTC 0 3600' "$work/err" || exit 1
printf '%s\n' 'Gregorian arithmetic, zone data, local transitions and wall clock checks passed.'
