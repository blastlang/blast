#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
. ./tests/local-server.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-http.XXXXXXXX")
held=
cleanup() {
  stop_server
  if [ -n "$held" ]; then
    kill "$held" 2>/dev/null || :
    wait "$held" 2>/dev/null || :
  fi
  rm -rf "$work"
}
trap cleanup EXIT
trap 'exit 1' INT TERM HUP

if [ "$#" = 0 ]; then
  ./blast test --mutate=entry --json std:http/wire > "$work/wire"
  for name in 'Input.ready?' 'tokenByte?'; do
    for value in true false; do
      grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/wire"
    done
  done
  ./blast test --mutate library/http_hosts_tests.blast
  ./blast test --mutate=entry --json std:http/routes > "$work/routes"
  for name in 'routePath?' 'parameterName?'; do
    for value in true false; do
      grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/routes"
    done
  done
  ./blast test --mutate=entry --json std:http > "$work/conditions"
  for name in 'Request.json?' 'Reply.ok?' 'Reply.json?' 'ReplyStream.ok?' 'ReplyStream.closed?' 'localPath?' exchange; do
    for value in true false; do
      grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/conditions"
    done
  done
  ./blast test tests/compiler/http.blast
  ./blast build tests/runtime/http.blast -o "$work/server" >/dev/null
  ./blast build tests/runtime/fetch.blast -o "$work/client" >/dev/null
  ./blast build examples/welcome.blast -o "$work/welcome" >/dev/null
  program=$work/server
  client=$work/client
else
  program=$1
  client=${2:-}
fi
cd "$work"
if [ -x ./welcome ]; then
  start_server ./welcome
  ./welcome "$address" 'Tea & ☕' > actual
  finish_server
  test ! -s server.err || { cat server.err >&2; exit 1; }
  printf '%s\n' 'Hello, Tea & ☕!' | cmp - actual
fi
if [ -n "$client" ]; then
  # Include NULs and split a three-byte scalar across reads. In the second
  # case the HTTP header makes the first body fragment a short block.
  {
    i=0
    while [ "$i" -lt 6000 ]; do
      printf 'A\000☕xyZ!@'
      i=$((i + 1))
    done
  } > payload
  for length in 60000 32768; do
    width=1
    if [ "$length" = 32768 ]; then width=8192; fi
    dd if=payload of=expected bs="$length" count=1 2>/dev/null
    printf 'HTTP/1.1 200 OK\r\nContent-Length: %s\r\n\r\n' "$length" > packet
    cat expected >> packet
    printf '\n' >> expected
    "$client" packet fragments "$length" "$width" > actual
    cmp expected actual
  done
  start_server "$program" 140
  (ulimit -n 64; "$client" "$address") > actual
  finish_server
  test ! -s server.err || { cat server.err >&2; exit 1; }
  (ulimit -n 64; "$client" "$address" closed) >> actual
  cat > expected <<'RESULT'
Hi Tea ☕!
{"head":"9","size":0,"reading":{"label":"tea ☕","count":42}}
{"wrong":400,"form":{"query":"Tea & coffee"}}
{"move":303,"next":"/view","missing":404}
{"custom":"Blast","limited":"http.limit","exact":"Hi World!"}
128
BLAST_TIMEOUT
Hi World!
closed
RESULT
  cmp expected actual
  printf '%s\n' 'Blast HTTP client checked typed bodies, statuses, timeouts and connection cleanup.'

  BLAST_THREADS=4 start_server "$program" 4 4
  check_client_stop "$client" '{"label":"tea","count":3}'

  start_server "$program" 3
  check_client_stream "$client"

  start_server "$program" 20
  check_outgoing "$client"

  start_server "$program" routes 14
  check_routes "$client"
fi
if ! command -v curl >/dev/null 2>&1; then
  printf '%s\n' 'Independent loopback requests skipped because curl is unavailable.' >&2
  exit 0
fi
start_server "$program" routes 13
for method in PUT PATCH DELETE; do
  request 403 /tasks/7 -X "$method"
  request 403 /tasks/7 -X "$method" -H 'Origin: http://localhost'
done
request 411 /tasks/7 -X PATCH -H "Origin: $origin" -H 'Content-Length:'
request 411 /tasks/7 -X PUT -H "Origin: $origin" -H 'Content-Length:'
request 400 /tasks/7 -X DELETE -H "Origin: $origin" -d 'no'
request 415 /tasks/7 -X PATCH -H "Origin: $origin" -d '{}'
for invalid in '{"id":"8"}' '{"title":null}'; do
  request 400 /tasks/7 -X PATCH -H "Origin: $origin" -H 'Content-Type: application/json' -d "$invalid"
  printf '%s' '{"error":"invalidUpdate"}' | cmp - reply
done
request 200 /tasks/7 -X PATCH -H "Origin: $origin" -H 'Content-Type: application/json' -d '{"title":"sun"}'
printf '%s' '{"id":"7","card":{"title":"sun","done":true,"note":"save"}}' | cmp - reply
finish_server
test ! -s server.err

start_server "$program" 19
request 200 '/?name=%E2%98%95'
printf 'Hi ☕!' | cmp - reply
grep -qF 'Content-Length: 7' headers
grep -qF 'Connection: close' headers
request 200 / -I
grep -qF 'Content-Length: 9' headers
request 200 '/view?text=%3Ca%26b%3E'
printf '%s' '<p>&lt;a&amp;b&gt;</p>' | cmp - reply
grep -qF 'Content-Type: text/html' headers
request 200 /form -H "Origin: $origin" -d 'title=Tea+%26+coffee&stars=5'
printf '%s' '{"title":"Tea & coffee","stars":"5"}' | cmp - reply
grep -qF 'Content-Type: application/json' headers
request 200 '/status?name=%22Caf%C3%A9%22%20%E2%98%95'
printf '%s' '{"path":"/status","name":"\"Café\" ☕","info":{"ok":true,"results":[1,null,"ready"]}}' | cmp - reply
grep -qF 'Content-Type: application/json' headers
request 403 /form -d 'title=Tea'
request 400 '/?title=Tea&title=Coffee'
request 405 / -X PUT
grep -qF 'Allow: GET, HEAD, POST' headers
request 404 /unknown
request 303 /next
grep -qF 'Location: /view' headers
request 500 /fail
printf '%s\n' 'Internal Server Error' | cmp - reply
reading() {
  request "$1" /reading -H "Origin: $origin" -H "Content-Type: $2" --data-binary "$3"
}
reading 415 text/plain '{"label":"Tea","count":1}'
printf '%s' '{"error":"expectedJSON"}' | cmp - reply
reading 400 application/json '{"count":'
printf '%s' '{"error":"invalidJSON"}' | cmp - reply
reading 400 application/json '{"label":"Tea","count":"one"}'
printf '%s' '{"error":"invalidJSON"}' | cmp - reply
reading 500 application/json '{"label":"Tea","count":-1}'
printf '%s\n' 'Internal Server Error' | cmp - reply
reading 200 'Application/JSON; charset=UTF-8' '{"count":1, "label":"Tea ☕"}'
printf '%s' '{"label":"Tea ☕","count":1}' | cmp - reply
grep -qF 'Content-Type: application/json' headers
awk 'BEGIN {printf "%65536s", ""}' > body
request 200 /text -H "Origin: $origin" --data-binary @body
printf '%s' '65536' | cmp - reply
printf 'x' >> body
request 413 /text -H "Origin: $origin" --data-binary @body
request 200 /
printf '%s' 'Hi World!' | cmp - reply
finish_server
printf '%s\n' 'Request handler failed (BLAST_FAILURE).' 'Request handler failed (BLAST_FAILURE).' | cmp - server.err
printf '%s\n' 'Loopback requests, forms, typed JSON, body limits and error recovery passed.'

# Keep curl's raw transfer bytes. Count UTF-8 octets, the final short
# batch and the empty trailer section independently of the Blast client.
printf '%s\n' '{"delta":-4,"site":"☕"}' '{"site":"oak","delta":0}' '{"site":"a\"b","delta":9}' > rows.jsonl
start_server "$program" 4
request 200 /out/rows --raw
grep -Fq 'Transfer-Encoding: chunked' headers
if grep -iq '^Content-Length:' headers; then exit 1; fi
{
  printf '33\r\n%s\n%s\n' '{"site":"☕","delta":-4}' '{"site":"oak","delta":0}'
  printf '\r\n1a\r\n%s\n\r\n0\r\n\r\n' '{"site":"a\"b","delta":9}'
} | cmp - reply
request 200 /out/csv --raw
grep -Fq 'Content-Type: text/csv; charset=utf-8' headers
printf '18\r\nsite,delta\n☕,-4\noak,0\n\r\n9\r\n"a""b",9\n\r\n0\r\n\r\n' | cmp - reply
request 200 /out/tsv --raw
grep -Fq 'Content-Type: text/tab-separated-values; charset=utf-8' headers
printf '18\r\nsite\tdelta\n☕\t-4\noak\t0\n\r\n9\r\n"a""b"\t9\n\r\n0\r\n\r\n' | cmp - reply
request 200 /out/binary --raw
printf '\000\177\200\377\r\n' | cmp - reply
finish_server
rm rows.jsonl
test ! -s server.err
printf '%s\n' 'Raw HTTP chunk sizes, UTF-8 payloads, termination and binary output matched.'

# Wait for a signal from inside the handler to avoid guessing startup time.
hold_request() {
  curl -q -fsS --noproxy '*' --max-time 12 --http1.1 "$origin/hold" > held &
  held=$!
  attempt=0
  while ! grep -qx waiting server.url; do
    if ! kill -0 "$held" 2>/dev/null || [ "$attempt" -gt 200 ]; then
      cat server.err >&2
      printf '%s\n' 'The first request did not reach its handler.' >&2
      exit 1
    fi
    sleep 0.02
    attempt=$((attempt + 1))
  done
}

release_request() {
  : > release
  wait "$held"
  held=
  printf '%s' 'released' | cmp - held
  rm release
}

# The held request already owns one of the four slots.
BLAST_THREADS=4 start_server "$program" 4 2
hold_request
request 200 '/?name=Nova'
printf '%s' 'Hi Nova!' | cmp - reply
request 500 /fail
printf '%s\n' 'Internal Server Error' | cmp - reply
request 200 /header -H 'X-Name: recovered'
printf '%s' 'recovered' | cmp - reply
release_request
finish_server
printf '%s\n' 'Request handler failed (BLAST_FAILURE).' | cmp - server.err

BLAST_THREADS=1 start_server "$program" 2 64
request 200 /
request 200 /
finish_server
test ! -s server.err
printf '%s\n' 'Concurrent requests shared a limit and drained in-flight work.'

# An already cancelled server must not bind. Its idle successor must
# announce one address and return on its own deadline without a client.
BLAST_THREADS=4 start_server "$program" idle
finish_server
test "$(wc -l < server.url)" -eq 1
test ! -s server.err

BLAST_THREADS=4 start_server "$program" drain
hold_request
request 200 /finish
printf done | cmp - reply
test ! -s held
release_request
finish_server
test ! -s server.err

BLAST_THREADS=8 start_server "$program" shared
attempt=0
while [ "$(wc -l < server.url)" -lt 8 ]; do
  if ! kill -0 "$server_pid" 2>/dev/null || [ "$attempt" -gt 200 ]; then
    cat server.err >&2
    printf '%s\n' 'Expected eight listeners sharing one stop signal.' >&2
    exit 1
  fi
  sleep 0.02
  attempt=$((attempt + 1))
done
sort -u server.url > addresses
test "$(wc -l < addresses)" -eq 8
while IFS= read -r address; do
  printf '%s\n' "$address" | grep -Eq '^http://127\.0\.0\.1:[0-9]+/$'
  origin=${address%/}
  request 200 /
  printf '%s' 'Hi World!' | cmp - reply
done < addresses
request 200 /finish
printf done | cmp - reply
finish_server
test ! -s server.err
printf '%s\n' 'Deadlines and shared cancellation stopped idle listeners and drained active responses.'
