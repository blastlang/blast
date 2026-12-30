#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
. ./tests/local-server.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-board.XXXXXXXX")
trap 'stop_server; rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

if [ "$#" = 0 ]; then
  ./blast verify --frozen --mutate --json examples/board > "$work/report" || {
    cat "$work/report" >&2
    exit 1
  }
  for value in true false; do
    grep -Fq '"name":"Task.matches?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/report"
  done
  ./blast build --frozen examples/board -o "$work/board" >/dev/null
  program=$work/board
else
  program=$1
fi

cd "$work"
export BLAST_BOARD_FILE="$work/state.json"
reject_change() {
  cp state.json before
  result=0
  "$program" "$@" > actual 2> error || result=$?
  test "$result" = 1 && test ! -s actual && test -s error || { cat actual error >&2; exit 1; }
  cmp before state.json
}

"$program" list > actual
test ! -e state.json
"$program" add 'Write a test' high > actual
"$program" move 1 active > actual
"$program" edit 1 'Tea & <coffee>' > actual
"$program" json > export.json
printf '%s\n' '{"tasks":[{"id":1,"title":"Tea & <coffee>","priority":"high","stage":"active","archived":false}],"revision":3,"schema":1}' | cmp - export.json
reject_change demo
reject_change import export.json
reject_change move 1 missing
reject_change edit 1 '   '
reject_change archive 2
"$program" archive 1 > actual
"$program" archived 'COFFEE' > actual
printf '%s\n' '#1  active  high  Tea & <coffee>' | cmp - actual
"$program" restore 1 > actual
"$program" list '#1' > actual
printf '%s\n' '#1  active  high  Tea & <coffee>' | cmp - actual
BLAST_BOARD_FILE=copy.json "$program" import export.json > actual
printf '%s\n' '#1  active  high  Tea & <coffee>' | cmp - actual
printf '%s\n' '{"tasks":[{"id":7,"title":"Gap"}]}' > bad.json
result=0
BLAST_BOARD_FILE=new.json "$program" import bad.json > actual 2> error || result=$?
test "$result" = 1 && test ! -e new.json
grep -Fq 'invalid task' error
printf '%s\n' 'Board commands, typed import and JSON export passed.'

if ! command -v curl >/dev/null 2>&1; then
  printf '%s\n' 'Live board requests skipped because curl is unavailable.' >&2
  exit 0
fi

start_server "$program" serve 0
request 200 /
grep -Fq '<h3>Tea &amp; &lt;coffee&gt;</h3>' reply
request 200 /board.json
printf '%s\n' "$(cat reply)" | cmp - state.json
cp state.json before
request 403 / -d 'action=archive&id=1&revision=5'
request 422 / -H "Origin: $origin" -d 'action=add&priority=normal&title=+&revision=5'
cmp before state.json
"$program" move 1 done > actual
cp state.json before
request 409 / -H "Origin: $origin" -d 'action=archive&id=1&revision=5'
grep -Fq 'The board changed' reply
cmp before state.json
request 303 '/?q=tea' -H "Origin: $origin" -d 'action=move&stage=planned&id=1&revision=6'
grep -Fq 'Location: /?q=tea' headers
"$program" list > actual
printf '%s\n' '#1  planned  high  Tea & <coffee>' | cmp - actual
request 303 / -H "Origin: $origin" -d 'action=add&revision=7&title=Tokyo+%E6%9D%B1%E4%BA%AC&priority=normal'
"$program" list Tokyo > actual
printf '%s\n' '#2  planned  normal  Tokyo 東京' | cmp - actual
request 404 /unknown
test ! -s server.err
printf '%s\n' 'Board requests and CLI edits shared state and rejected stale changes.'
