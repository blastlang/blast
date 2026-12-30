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

check_json() {
  grep -qi '^Content-Type: application/json;' headers
  printf '%s' "$1" | cmp - reply
}

preview() {
  request "$1" /award -H "Origin: $origin" -H "Content-Type: ${4:-application/json}" --data-binary "$2"
  check_json "$3"
}

start_server "$api"
request 404 /missing
check_json '{"error":"notFound"}'
request 200 /award
check_json '{"name":"Nova","score":100,"points":400}'
sample=$(cat reply)
request 403 /award -H 'Content-Type: application/json' --data-binary "$sample"
preview 415 "$sample" '{"error":"expectedJSON"}' 'text/plain'
preview 200 "$sample" '{"name":"Nova","score":500}' 'Application/JSON; charset=utf-8'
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
