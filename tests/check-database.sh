#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
blast_link_settings
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-database.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

if [ "$#" = 0 ]; then
  ./blast build tests/runtime/database.blast -o "$work/db" >/dev/null
  program=$work/db
else
  program=$1
fi

./blast build examples/reserve.blast -o "$work/reserve" >/dev/null
./blast test --mutate --json examples/reserve.blast > "$work/rules"
for name in 'validRequest?' 'Receipt.valid?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/rules"
  done
done

# Only the disposable test binary substitutes these system calls. _Exit
# interrupts the real write path without running any user or runtime cleanup.
./blast build --emit c tests/runtime/database.blast -o "$work/application.c" >/dev/null
cat > "$work/interrupt.c" <<'C'
#define _GNU_SOURCE 1
#include <errno.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static int phase(const char *stage) {
  const char *value = getenv("INTERRUPT_AT");
  return value && !strcmp(value, stage);
}

static ssize_t stop_write(int fd, const void *bytes, size_t size) {
  if (fd > 2 && size > 1 && phase("partial")) {
    if (write(fd, bytes, size / 2) != (ssize_t)(size / 2)) _Exit(90);
    _Exit(71);
  }
  return write(fd, bytes, size);
}

static int stop_sync(int fd) {
  struct stat info;
  if (fstat(fd, &info)) _Exit(91);
  if (S_ISDIR(info.st_mode) && phase("uncertain")) {
    errno = EIO;
    return -1;
  }
  int result = fsync(fd);
  if (!result && S_ISREG(info.st_mode) && phase("synced")) _Exit(72);
  return result;
}

static int stop_replace(const char *from, const char *to) {
  int result = rename(from, to);
  if (!result && phase("published")) _Exit(73);
  return result;
}

static int stop_create(const char *from, const char *to) {
  int result = link(from, to);
  if (!result && phase("published")) _Exit(73);
  return result;
}

#define write stop_write
#define fsync stop_sync
#define rename stop_replace
#define link stop_create
#include "application.c"
C
cc -std=c11 -O2 -fno-strict-aliasing "$work/interrupt.c" $blast_link -o "$work/interrupt"
cd "$work"

check() {
  printf '%s\n' "$1" > expected
  shift
  "$program" "$@" > actual 2> error || { cat error >&2; exit 1; }
  test ! -s error
  cmp expected actual
}

reject() {
  message=$1
  shift
  result=0
  "$program" "$@" > actual 2> error || result=$?
  test "$result" = 1 && test ! -s actual && grep -Fq "$message" error || {
    cat actual error >&2
    exit 1
  }
}

interrupt() {
  result=0
  INTERRUPT_AT=$1 ./interrupt "$3" "$4" > actual 2> error || result=$?
  test "$result" = "$2" && test ! -s actual && test ! -s error || {
    cat actual error >&2
    exit 1
  }
}

initial='{"schema":1,"revision":0,"data":{"cash":500,"reserve":0}}'
once='{"schema":1,"revision":1,"data":{"cash":499,"reserve":1}}'
upgraded='{"schema":2,"revision":2,"data":{"available":499,"saved":1,"currency":"EUR"}}'
check null inspect ledger
reject 'Start database schemas at 1.' invalid ledger
test ! -e ledger

# Decoding may compact whitespace and unescape keys. Publishing must
# compare against the original bytes, including their final CRLF.
printf ' { "data": {"reserve":0,"cash":500}, "revision":0, "sch\\u0065ma":1 }\r\n' > spaced
cp spaced original
check "$initial" inspect spaced
cmp spaced original
check "$once" transfer spaced
printf '%s\n' "$once" | cmp - spaced
check "$upgraded" migrate spaced
printf '%s\n' "$upgraded" | cmp - spaced

# Invalid schema wins over a payload that would fail to decode as a
# ledger. An already upgraded file still has to match the new type.
printf '%s\n' '{"data":false,"revision":-1,"schema":3}' > wrong
cp wrong original
reject 'Expected database schema 1. Found 3.' inspect wrong
reject 'Expected database schema 1. Found 3.' migrate wrong
cmp wrong original

# Escaped keys make a repeated validation pass visible in both counters.
# Compare every decoded row independently before checking the budgets.
awk 'BEGIN {
  printf "{\"schema\":1,\"revision\":7,\"data\":["
  for (i=0; i<1024; i++)
    printf "%s{\"cash\":%d,\"reserve\":%d}", (i ? "," : ""), i, 1023-i
  print "]}"
}' > expected
sed 's/"cash"/"ca\\u0073h"/g' expected > batch
"$program" storage batch > actual 2> error || { cat error >&2; exit 1; }
test ! -s error
sed '1,2d' actual | cmp - expected
awk '
  NR == 1 { ok = /^[0-9]+$/ && $1 > 0 && $1 <= 8192 }
  NR == 2 { ok = ok && /^[0-9]+$/ && $1 <= 1536 }
  END { exit !(ok && NR == 3) }
' actual || { head -2 actual >&2; exit 1; }

check "$initial" create ledger
check "$initial" inspect ledger
reject 'Stopped after debit to 499.' interrupt ledger
reject 'Cannot upgrade balance 500.' retry ledger
printf '%s\n' "$initial" | cmp - ledger
reject 'database.conflict' conflict ledger
grep -Fq 'Transaction conflict. Reload the latest snapshot.' error
check "$once" read ledger
check "$upgraded" migrate ledger
check "$upgraded" later ledger
reject 'Expected database schema 1. Found 2.' inspect ledger
check "$upgraded" retry ledger
reject 'Expected database schema 1. Found 2.' transfer ledger
reject 'Expected database schema 1. Found 2.' create ledger
printf '%s\n' "$upgraded" | cmp - ledger
# Omitting the transaction result still runs each block exactly once.
check "$initial" create actions
"$program" transfer-twice actions > actual 2> error || { cat error >&2; exit 1; }
test ! -s actual && test ! -s error
printf '%s\n' '{"schema":1,"revision":2,"data":{"cash":498,"reserve":2}}' | cmp - actions
check "$initial" create conflict
check 'true
false' stale conflict
check "$once" read conflict

check "$initial" create replay
reject 'database.invalid-retries' compete replay -1 1
check "$initial" read replay
reject 'database.conflict' compete replay 1 2
check '{"schema":1,"revision":2,"data":{"cash":498,"reserve":2}}' read replay
check "$initial" create recovered
check '{"schema":1,"revision":3,"data":{"cash":488,"reserve":12}}' compete recovered 2 2
check '{"schema":1,"revision":3,"data":{"cash":488,"reserve":12}}' read recovered
check "$initial" create ceiling
check '{"schema":1,"revision":1,"data":{"cash":490,"reserve":10}}' compete ceiling 9223372036854775807 0

# A callback can use the same code as the database. Its one independent
# write counts invocations, so a second attempt cannot go unnoticed.
check "$initial" create refused
reject 'Refused at revision 1.' refuse refused
check "$once" read refused

check "$initial" create same
check "$initial" unchanged same
check '{"schema":1,"revision":1,"data":{"cash":500,"reserve":0}}' touch same
ceiling='{"schema":1,"revision":9223372036854775807,"data":{"cash":500,"reserve":0}}'
printf '%s\n' "$ceiling" > last
check "$ceiling" unchanged last
reject BLAST_OVERFLOW touch last
reject BLAST_OVERFLOW interrupt last
printf '%s\n' "$ceiling" | cmp - last

for stage in partial synced published; do
  case "$stage" in
    partial) status=71 ;;
    synced) status=72 ;;
    published) status=73 ;;
  esac
  mkdir "$stage"
  file="$stage/account"
  interrupt "$stage" "$status" create "$file"
  if [ "$stage" = published ]; then
    check "$initial" read "$file"
  else
    test ! -e "$file"
    check "$initial" create "$file"
  fi
  interrupt "$stage" "$status" transfer "$file"
  if [ "$stage" = published ]; then
    check "$once" read "$file"
  else
    check "$initial" read "$file"
    check "$once" transfer "$file"
  fi
  interrupt "$stage" "$status" migrate "$file"
  if [ "$stage" = published ]; then
    check "$upgraded" retry "$file"
  else
    check "$once" read "$file"
    check "$upgraded" migrate "$file"
  fi
  check '{"available":499,"saved":1,"currency":"EUR"}' v2 "$file"
  printf '%s\n' "$upgraded" | cmp - "$file"
done

check "$initial" create uncertain
result=0
INTERRUPT_AT=uncertain ./interrupt transfer uncertain > actual 2> error || result=$?
test "$result" = 1 && test ! -s actual
grep -Fq BLAST_COMMIT_UNCERTAIN error
check "$once" read uncertain
check "$initial" create once-only
result=0
INTERRUPT_AT=uncertain ./interrupt automatic once-only > actual 2> error || result=$?
test "$result" = 1 && test ! -s actual
grep -Fq BLAST_COMMIT_UNCERTAIN error
check "$once" read once-only

printf '%s\n' '{"schema":1,"revision":-1,"data":{"cash":5,"reserve":0}}' > damaged
cp damaged original
reject 'Invalid database revision' inspect damaged
reject 'Invalid database revision' transfer damaged
cmp original damaged
printf '%s\n' '{"schema":2,"revision":1,"data":{"available":"bad","saved":0,"currency":"EUR"}}' > damaged
cp damaged original
reject 'Expected int at $.data.available.' migrate damaged
cmp original damaged
ln -s ledger linked
reject BLAST_IO inspect linked
reject BLAST_IO create linked
printf '%s\n' "$upgraded" | cmp - ledger

for mode in many repeat; do
  check "$initial" create "shared-$mode"
  pids=""
  for writer in 1 2 3 4; do
    "$program" "$mode" "shared-$mode" 20 > "output-$writer" &
    pids="$pids $!"
  done
  failed=0
  for pid in $pids; do
    wait "$pid" || failed=1
  done
  test "$failed" = 0
  check '{"schema":1,"revision":80,"data":{"cash":420,"reserve":80}}' read "shared-$mode"
done

program=./reserve
reject show.input empty '  ' 1
reject show.input empty A 0
test ! -e empty
check '{"request":"A","seats":3,"remaining":21}' show A 3
check '{"request":"B","seats":5,"remaining":16}' show B 5
cp show original
check '{"request":"A","seats":3,"remaining":21}' show A 3
reject show.duplicate show A 4
reject show.full show C 17
cmp original show
check '{"request":"C","seats":16,"remaining":0}' show C 16
reject show.full show D 1
sed 's/"remaining":21/"remaining":22/' original > inconsistent
cp inconsistent damaged
reject show.invalid inconsistent C 2
cmp inconsistent damaged

# Every writer submits the same request. Even a writer that saw a stale
# snapshot must return the first receipt without consuming a revision.
pids=""
for writer in 1 2 3 4 5 6 7 8; do
  ./reserve simultaneous A 7 > "receipt-$writer" &
  pids="$pids $!"
done
failed=0
for pid in $pids; do
  wait "$pid" || failed=1
done
test "$failed" = 0
receipt='{"request":"A","seats":7,"remaining":17}'
for file in receipt-*; do
  printf '%s\n' "$receipt" | cmp - "$file"
done
printf '{"schema":1,"revision":1,"data":{"capacity":24,"bookings":{"A":%s}}}\n' "$receipt" | cmp - simultaneous

check '{"request":"A","seats":23,"remaining":1}' scarce A 23
for id in B C; do
  (
    result=0
    ./reserve scarce "$id" 1 > "out-$id" 2> "error-$id" || result=$?
    echo "$result" > "status-$id"
  ) &
done
wait
case "$(cat status-B)$(cat status-C)" in
  01) winner=B; other=C ;;
  10) winner=C; other=B ;;
  *) exit 1 ;;
esac
test ! -s "error-$winner"
test ! -s "out-$other"
grep -Fq 'show.full' "error-$other"
printf '{"request":"%s","seats":1,"remaining":0}\n' "$winner" | cmp - "out-$winner"
grep -Fq '"revision":2,' scarce
reject show.full scarce "$other" 1
printf '%s\n' 'Interrupted writes, uncertain publication, migrations, retries and concurrent reservations passed.'
