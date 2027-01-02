# Dates, clocks and time zones

A `Date` identifies a calendar day. A `DateTime` adds a wall-clock reading. A `TimeZone` decides which instants, if any, match that reading. A `ZonedTime` holds a Unix timestamp in whole seconds, its local representation, the zone name, the offset in seconds east of UTC, the abbreviation and a daylight flag.

## Work with dates

```blast
import "std:calendar" { date, parseDate }

const due = parseDate("2024-01-31").plusMonths(1)

print(due.iso())
print(due.daysUntil(date(2024, 3, 1)))
```

This prints `2024-02-29` and `1`. Adding months or years keeps the day when possible and clamps to the last day of the destination month. For a monthly series based on January 31, calculate each date from January 31. Adding another month to February 29 gives March 29.

For [typed file reads](FILES.md#dates-and-empty-cells), `Date` accepts the same strings as `parseDate`, and `DateTime` accepts the same local times as `parseDateTime`. JSON also accepts objects and writes them back as objects. A partial update to a calendar value takes an object with the fields to change.

Use `plusDays` for calendar days. Negative counts move backward. `weekday()` returns 1 for Monday through 7 for Sunday. `leapYear?` checks the date's year. The calendar applies Gregorian rules throughout years 1 through 9999. Use `date(year, month, day)` to validate components immediately. Operations also validate records assembled directly.

## Make the clock change explicit

```blast
import "std:calendar" { date, timeZone }

const east = timeZone("America/New_York")
const lunch = date(2024, 3, 9).at(12, 0)
const start = east.resolve(lunch)
const next = east.resolve(lunch.plusDays(1))

print(next.unixSeconds - start.unixSeconds)
print(east.at(start.unixSeconds + 86_400).iso())
```

The local clocks advanced overnight. Noon to noon took 82,800 seconds. Waiting 86,400 seconds instead reaches `2024-03-10T13:00:00-04:00`. Use `zone.at(seconds)` to view a known instant in another zone. Store the original zone name as well when a future appointment follows local rules.

```blast
import "std:calendar" { parseDateTime, timeZone }

const east = timeZone("America/New_York")
const local = parseDateTime("2024-11-03T01:30:00")

for choice of east.matches(local)
  print(choice.iso())
end
```

The repeated hour gives two choices, first `01:30:00-04:00` and then `01:30:00-05:00`. A skipped time like `2024-03-10T02:30:00` gives an empty list. `matches` lists known instants in chronological order. `resolve` throws unless there is exactly one. Decide how your application handles the missing or repeated time.

`parseDate` accepts `YYYY-MM-DD` and `parseDateTime` accepts `YYYY-MM-DDTHH:MM:SS` without an offset. Both reject invalid values. `date(...).at(hour, minute)` uses zero seconds. The clock uses whole seconds from 00 through 59.

## Choose a clock and data source

```blast
import "std:calendar" { fixedOffset, timeZone }

const utc = timeZone("UTC")
const here = fixedOffset(20_700)

print(utc.at(-1).iso())
print(here.at(0).iso())
```

This prints `1969-12-31T23:59:59Z` and `1970-01-01T05:45:00+05:45`. UTC and fixed offsets work without external files. Use `zone.now()` for the current wall clock and `unixSeconds()` from `std:time` for its timestamp. Use `monotonicNanos()` for elapsed time.

Other names read the host's [IANA time zone database](https://www.iana.org/time-zones) from `/usr/share/zoneinfo`. Install the system time zone data if a named file is missing. Each zone keeps a snapshot, so different tasks can use different zones without changing the process environment. Reload a zone to pick up updates. For reproducible calculations, keep a trusted version of the data with your inputs and pass the file bytes to `timeZoneData(name, data)`.

The [reader](../library/calendar/tzif.blast) supports [TZif versions 2, 3 and 4](https://www.rfc-editor.org/rfc/rfc9636.html) on the Unix time scale. It reads 64-bit transitions and recurring rules, including non-hour changes. It rejects leap-second tables, more than 262,144 transitions and unsupported offsets. It treats an unspecified abbreviation (`-00`) or a time beyond the last transition without a continuation rule as unavailable. Projected rules can change.

Run `/bin/sh tests/check-calendar.sh` for the [fixed examples](../tests/compiler/calendar.blast), invalid inputs, mutation checks and comparisons with installed zone files. The [reference reader](../tests/oracles/README.md) can compare longer independent datasets.
