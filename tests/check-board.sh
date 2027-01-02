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

patch_task() {
  request "$1" "$2" -X PATCH -H "Origin: $origin" -H 'Content-Type: application/json' --data-binary "$3"
}

request 200 /tasks/1
printf '%s' '{"task":{"id":1,"title":"Tea & <coffee>","priority":"high","stage":"planned","archived":false},"revision":8}' | cmp - reply
patch_task 200 '/tasks/1?revision=8' '{"priority":"low"}'
printf '%s' '{"task":{"id":1,"title":"Tea & <coffee>","priority":"low","stage":"planned","archived":false},"revision":9}' | cmp - reply
"$program" list '#1' > actual
printf '%s\n' '#1  planned  low  Tea & <coffee>' | cmp - actual

"$program" move 2 done > actual
cp state.json before
patch_task 409 '/tasks/1?revision=9' '{"title":"stale"}'
printf '%s' '{"error":"staleBoard"}' | cmp - reply
patch_task 400 /tasks/1 '{}'
patch_task 400 '/tasks/1?revision=-1' '{}'
patch_task 400 '/tasks/1?revision=10' '{"title":null}'
patch_task 400 '/tasks/1?revision=10' '{"priority":"absent"}'
patch_task 400 '/tasks/1?revision=10' '{"title":"first","title":"again"}'
patch_task 400 '/tasks/1?revision=10' '{"id":3,"title":"renumber"}'
patch_task 400 '/tasks/1?revision=10' '{"stage":"done"}'
patch_task 400 '/tasks/1?revision=10' '{"archived":true}'
patch_task 422 '/tasks/1?revision=10' '{"title":"   "}'
patch_task 422 '/tasks/1?revision=10' '{"title":"line\nbreak"}'
for id in 0 -1 3 opaque 9223372036854775808; do
  patch_task 404 "/tasks/$id?revision=10" '{"title":"missing"}'
done
request 405 /tasks/1 -X DELETE -H "Origin: $origin"
grep -qF 'Allow: GET, HEAD, PATCH, OPTIONS' headers
cmp before state.json

# Both edits carry the same version. The response and the CLI must
# agree on the winner even if the requests finish in reverse order.
save_title() {
  curl -q -sS --noproxy '*' --max-time 8 --http1.1 -X PATCH \
    -H "Origin: $origin" -H 'Content-Type: application/json' \
    --data-binary '{"title":"'"$1"'"}' -o "$1.reply" -w '%{http_code}\n' \
    "$origin/tasks/1?revision=10" > "$1.status"
}
save_title north &
first=$!
save_title south &
second=$!
wait "$first"
wait "$second"
sort north.status south.status > statuses
printf '%s\n' 200 409 | cmp - statuses
for title in north south; do
  if grep -qx 200 "$title.status"; then
    printf '%s' '{"task":{"id":1,"title":"'"$title"'","priority":"low","stage":"planned","archived":false},"revision":11}' | cmp - "$title.reply"
    "$program" list '#1' > actual
    printf '#1  planned  low  %s\n' "$title" | cmp - actual
  else
    printf '%s' '{"error":"staleBoard"}' | cmp - "$title.reply"
  fi
done
"$program" archive 1 > actual
cp state.json before
patch_task 422 '/tasks/1?revision=12' '{"title":"hidden"}'
cmp before state.json
test ! -s server.err
stop_server

# Early files omitted the defaults. A read or a no-op must keep the
# original bytes, including the missing final newline.
export BLAST_BOARD_FILE="$work/legacy.json"
printf '%s' '{"tasks":[{"id":1,"title":"Saved"}]}' > legacy.json
cp legacy.json before
start_server "$program" serve 0
request 200 /tasks/1
printf '%s' '{"task":{"id":1,"title":"Saved","priority":"normal","stage":"planned","archived":false},"revision":0}' | cmp - reply
patch_task 200 '/tasks/1?revision=0' '{}'
cmp before legacy.json
patch_task 200 '/tasks/1?revision=0' '{"title":"  First change  "}'
printf '%s\n' '{"tasks":[{"id":1,"title":"First change","priority":"normal","stage":"planned","archived":false}],"revision":1,"schema":1}' | cmp - legacy.json
test ! -s server.err
printf '%s\n' 'Board updates preserved old files, checked editable fields and selected one concurrent writer.'
