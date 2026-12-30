#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
. ./tests/local-server.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-trial.XXXXXXXX")
trap 'stop_server; rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

if [ "$#" = 0 ]; then
  cp -R examples/workspace "$work/relocated trial"
  ws="$work/relocated trial"
  ./blast verify --frozen --mutate --json --package time-trial "$ws" > "$work/report" || {
    cat "$work/report" >&2
    exit 1
  }
  for name in qualifies 'Course.valid?' 'identifier?' 'driverName?' 'Race.finished?' 'Playback.finished?' 'Award.granted?' 'quit?'; do
    for value in true false; do
      grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
    done
  done
  ./blast build --frozen --package time-trial "$ws" -o "$work/trial" > /dev/null
  cmp examples/workspace/dependencies.lock "$ws/dependencies.lock"
  trial="$work/trial"
else
  trial=$1
fi

cd "$work"
export BLAST_TRIAL_FILE="$work/season.json"

score='{"id":"lap-1","driver":"Nova","course":"ridge","rawMs":49400,"cones":0,"adjustedMs":49400,"qualified":true}'
idle='{"id":"lap-2","driver":"A&B <Sky>","course":"ridge","turns":[]}'
slow='{"id":"lap-2","driver":"A&B <Sky>","course":"ridge","rawMs":69000,"cones":18,"adjustedMs":87000,"qualified":false}'

check_cli() {
  want=$1
  shift
  "$trial" "$@" > actual 2> err || { cat actual err >&2; exit 1; }
  test ! -s err || { cat err >&2; exit 1; }
  printf '%s\n' "$want" | cmp - actual
}

reject_cli() {
  status_code=$1
  reason=$2
  shift 2
  code=0
  "$trial" "$@" > actual 2> err || code=$?
  test "$code" = "$status_code" && test ! -s actual || { cat actual err >&2; exit 1; }
  printf '{"error":"%s"}\n' "$reason" | cmp - err
}

check_json() {
  grep -qi '^Content-Type: application/json;' headers
  printf '%s' "$1" | cmp - reply
}

upload() {
  request "$1" /runs -H "Origin: $origin" -H 'Content-Type: application/json' --data-binary "$2"
  check_json "$3"
}

reject_cli 2 usage play
reject_cli 2 invalidDriverOrID play BAD Nova
reject_cli 2 interactiveTerminalRequired play test Nova < /dev/null
test ! -e season.json
"$trial" demo lap-1 Nova > sample
check_cli "$score" check < sample
check_cli '[]' best
check_cli '[]' standings
reject_cli 1 notFound lap missing
printf '%s\n' '{}' | reject_cli 2 invalidRun submit
test ! -e season.json
printf '%s\n' '{"id":"early","driver":"Nova","course":"ridge","turns":[{"ms":-1,"move":"right"}]}' |
  reject_cli 1 invalidTime submit
check_cli '[]' best

if ! command -v curl >/dev/null 2>&1; then
  printf '%s\n' 'Time trial CLI checks passed. Live requests skipped because curl is unavailable.' >&2
  exit 0
fi

start_server "$trial" serve 0
request 200 /
grep -Fq 'No laps yet.' reply
request 200 /runs
check_json '[]'
upload 201 @sample "$score"
cp season.json first
upload 200 @sample "$score"
check_cli "$score" submit < sample
upload 409 '{"id":"lap-1","driver":"Other","course":"ridge","turns":[]}' '{"error":"idInUse"}'
upload 422 '{"id":"x","driver":"","course":"ridge","turns":[]}' '{"error":"invalidDriverOrID"}'
upload 400 'not JSON' '{"error":"invalidRun"}'
upload 400 '{"id":"x","driver":"N","course":"ridge","turns":[{"move":"up","ms":0}]}' '{"error":"invalidRun"}'
request 415 /runs -H "Origin: $origin" --data-binary @sample
check_json '{"error":"expectedJSON"}'
request 404 /runs/absent
check_json '{"error":"notFound"}'
cmp first season.json

printf '%s\n' "$idle" | check_cli "$slow" submit
request 200 /runs
check_json "[$score,$slow]"
request 200 /standings
check_json '[{"name":"Nova","score":25},{"name":"A&B <Sky>","score":0}]'
request 200 /runs/lap-1
"$trial" lap lap-1 > lap
{ cat reply; echo; } | cmp - lap
request 200 '/?lap=lap-1'
grep -Fq 'dur="49400ms"' reply
grep -Fq 'keyTimes="0;0.060729;0.109312;' reply
grep -Fq 'A&amp;B &lt;Sky&gt;' reply
if grep -Fq 'A&B <Sky>' reply || grep -Fq 'class="miss"' reply; then exit 1; fi
request 200 '/?lap=lap-2'
grep -Fq '18 s in penalties' reply
grep -Fq 'class="miss"' reply
request 404 '/?lap=unknown'
check_json '{"error":"notFound"}'

# A new course takes effect without restarting the server. Existing ids
# keep their first result, including retries sent by an older client.
"$trial" course | sed 's/"ridge"/"park"/' > park
"$trial" update < park > changed
cmp park changed
request 200 /course
{ cat reply; echo; } | cmp - park
request 200 /runs
check_json '[]'
request 200 '/runs?course=ridge'
check_json "[$score,$slow]"
cp season.json second
upload 200 @sample "$score"
upload 409 '{"id":"late","driver":"Nova","course":"ridge","turns":[]}' '{"error":"courseChanged"}'
reject_cli 2 'Choose a new course id.' update < park
cmp second season.json
request 200 '/?lap=lap-1'
grep -Fq '<h1>ridge</h1>' reply

# Four independent writers submit overlapping recordings. Count the
# revisions and verify every id, including after a server restart.
"$trial" demo lap-3 Nova > next
pids=
for i in 1 2 3 4; do
  (
    "$trial" submit < next > "same-$i"
    printf '{"id":"run-%s","driver":"Driver %s","course":"park","turns":[]}\n' "$i" "$i" |
      "$trial" submit > "score-$i"
  ) &
  pids="$pids $!"
done
for pid in $pids; do wait "$pid"; done
grep -Fq '"revision":8,' season.json
request 200 /runs
for i in 1 2 3 4; do
  cmp same-1 "same-$i"
  grep -Fq '"id":"run-'"$i"'"' reply
done
test ! -s server.err || { cat server.err >&2; exit 1; }
stop_server
start_server "$trial" serve 0
request 200 /standings
grep -Fq '{"name":"Nova","score":50}' reply
request 200 /runs/lap-3
grep -Fq '"adjustedMs":49400' reply
test ! -s server.err || { cat server.err >&2; exit 1; }
stop_server
printf '%s\n' 'Scoring, ghost replays, course changes, concurrent writes and retries passed.'
