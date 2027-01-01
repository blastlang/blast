#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
. ./tests/local-server.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-players.XXXXXXXX")
trap 'stop_server; rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

if [ "$#" = 0 ]; then
  cp -R examples/workspace "$work/player workspace"
  workspace="$work/player workspace"
  ./blast verify --frozen --mutate --json --package player-cli "$workspace" > "$work/report" || {
    cat "$work/report" >&2
    exit 1
  }
  for value in true false; do
    grep -Fq '"name":"Award.granted?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
  ./blast test --frozen --package player-api "$workspace"
  ./blast build --frozen --package player-cli "$workspace" -o "$work/cli" >/dev/null
  ./blast build --frozen --package player-api "$workspace" -o "$work/api" >/dev/null
  cmp examples/workspace/dependencies.lock "$workspace/dependencies.lock"
  cli="$work/cli"
  api="$work/api"
  ./blast build tests/runtime/award-wire.blast -o "$work/wire" >/dev/null

  entry=apps/player-api/src/main.blast
  check_bad_bonus() {
    sed "s/score: 100, points})/score: 100, $1})/" "examples/workspace/$entry" > "$workspace/$entry"
    result=0
    ./blast check --frozen --json --package player-api "$workspace" > "$work/out" 2> "$work/error" || result=$?
    test "$result" = 1
    test ! -s "$work/out"
    grep -Fq '"file":"apps/player-api/src/main.blast","stage":"types"' "$work/error"
    grep -Fq "$2" "$work/error"
  }
  check_bad_bonus 'pointz: points' '"code":"BLAST_FIELD"'
  grep -Fq '"text":"points","verified":"types"' "$work/error"
  check_bad_bonus 'points: "400"' '"code":"BLAST_TYPE"'
  grep -Fq 'Expected int. Got text.' "$work/error"
  if grep -Fq '"fix":' "$work/error"; then exit 1; fi
  cp "examples/workspace/$entry" "$workspace/$entry"
  ./blast check --frozen --package player-api "$workspace" >/dev/null
else
  cli=$1
  api=$2
fi

cd "$work"
accept_score() {
  reply_json=$1
  shift
  "$cli" "$@" > actual 2> error || { cat actual error >&2; exit 1; }
  test ! -s error || { cat error >&2; exit 1; }
  printf '%s\n' "$reply_json" | cmp - actual
}

reject_score() {
  code=$1
  reason=$2
  shift 2
  result=0
  "$cli" "$@" > actual 2> error || result=$?
  if [ "$result" != "$code" ] || [ -s actual ]; then
    printf 'Expected status %s and an empty result stream. Got status %s.\n' "$code" "$result" >&2
    cat actual error >&2
    exit 1
  fi
  printf '{"error":"%s"}\n' "$reason" | cmp - error
}

accept_score '{"name":"Nova","score":500}' Nova 100 400
accept_score '{"name":"Nova","score":0}' Nova 0 0
accept_score '{"name":"A\"B\\C","score":9}' 'A"B\C' 4 5
accept_score '{"name":"雪","score":9223372036854775807}' 雪 9223372036854775806 1
reject_score 1 blankName '  ' 0 0
reject_score 1 negativeScore Nova -1 2
reject_score 1 negativePoints Nova 100 -1
reject_score 1 overflow Nova 9223372036854775807 1
reject_score 2 expectedNameScorePoints
reject_score 2 expectedNameScorePoints Nova 1
reject_score 2 expectedNameScorePoints Nova 1 1 extra
for bad in '' bad 1.25 '2 points' 9223372036854775808 -9223372036854775809; do
  reject_score 2 expectedIntegers Nova "$bad" 1
  reject_score 2 expectedIntegers Nova 1 "$bad"
done
printf '%s\n' 'Player scores and errors used separate streams with the expected exit codes.'

check_client() {
  expected=$1
  output=$2
  shift 2
  result=0
  "$api" "$@" > actual 2> error || result=$?
  if [ "$result" != "$expected" ]; then
    cat actual error >&2
    exit 1
  fi
  if [ "$expected" = 0 ]; then
    test ! -s error
    printf '%s\n' "$output" | cmp - actual
  else
    test ! -s actual
    printf '{"error":"%s"}\n' "$output" | cmp - error
  fi
}

if [ -x ./wire ]; then
  start_server ./wire
  check_client 0 0 "$address"
  wait "$server_pid"
  server_pid=
  test ! -s server.err
  tail -n +2 server.url > received
  printf '%s\n' 'POST /award' 'application/json' 40 '{"name":"Nova","score":100,"points":400}' | cmp - received
fi

check_json() {
  grep -qi '^Content-Type: application/json;' headers
  printf '%s' "$1" | cmp - reply
}

preview() {
  request "$1" /award -H "Origin: $origin" -H "Content-Type: ${4:-application/json}" --data-binary "$2"
  check_json "$3"
}

start_server "$api"
check_client 0 500 "$address"
check_client 0 100 "$origin" 0
check_client 1 negativePoints "$address" -1
check_client 1 overflow "$address" 9223372036854775807
check_client 2 expectedIntegerPoints "$address" many
check_client 2 expectedURLAndOptionalPoints "$address" 0 1
request 404 /missing
check_json '{"error":"notFound"}'
request 200 /award
check_json '{"name":"Nova","score":100,"points":400}'
sample=$(cat reply)
request 403 /award -H 'Content-Type: application/json' --data-binary "$sample"
preview 415 "$sample" '{"error":"expectedJSON"}' 'text/plain'
preview 200 "$sample" '{"name":"Nova","score":500}' 'Application/JSON; charset=utf-8'
preview 200 '{"points":0, "score":0,"name":"Nova"}' '{"name":"Nova","score":0}'
preview 200 '{"name":"e\u0301🎁","score":0,"points":1}' "$(printf '{"name":"e\314\201🎁","score":1}')"
preview 200 '{"name":"\u00e9🎁","score":0,"points":1}' '{"name":"é🎁","score":1}'
preview 200 '{"name":"雪","score":9223372036854775806,"points":1}' '{"name":"雪","score":9223372036854775807}'
preview 422 '{"name":"","score":1,"points":1}' '{"error":"blankName"}'
preview 422 '{"name":"Nova","score":-1,"points":1}' '{"error":"negativeScore"}'
preview 422 '{"name":"Nova","score":1,"points":-2}' '{"error":"negativePoints"}'
preview 422 '{"name":"Nova","score":9223372036854775807,"points":1}' '{"error":"overflow"}'
for data in '{' 'null' '[]' '{}' '{"name":"x","points":1}' \
  '{"name":"x","score":"2","points":1}' '{"name":"x","score":0,"points":1.5}' \
  '{"name":"x","score":0,"points":1,"extra":2}' '{"name":"x","score":1,"points":1,"points":2}' \
  '{"name":"x","score":0,"points":9223372036854775808}'; do
  preview 400 "$data" '{"error":"invalidBonus"}'
done
preview 200 "$sample" '{"name":"Nova","score":500}'
test ! -s server.err || { cat server.err >&2; exit 1; }
stop_server
printf '%s\n' 'Typed loopback requests shared the player rules and recovered after malformed data.'
