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
  ./blast test --mutate library/http_wire_tests.blast
  ./blast test --mutate library/http_hosts_tests.blast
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
fi
if ! command -v curl >/dev/null 2>&1; then
  printf '%s\n' 'Independent loopback requests skipped because curl is unavailable.' >&2
  exit 0
fi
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

# A handler stays blocked until the other worker has served three requests.
# Waiting for a signal from inside the handler makes the order independent
# of process startup time. The last slot already belongs to the held request.
BLAST_THREADS=4 start_server "$program" 4 2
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
request 200 '/?name=Nova'
printf '%s' 'Hi Nova!' | cmp - reply
request 500 /fail
printf '%s\n' 'Internal Server Error' | cmp - reply
request 200 /header -H 'X-Name: recovered'
printf '%s' 'recovered' | cmp - reply
: > release
wait "$held"
held=
printf '%s' 'released' | cmp - held
finish_server
printf '%s\n' 'Request handler failed (BLAST_FAILURE).' | cmp - server.err

BLAST_THREADS=1 start_server "$program" 2 64
request 200 /
request 200 /
finish_server
test ! -s server.err
printf '%s\n' 'Concurrent requests shared a limit and drained in-flight work.'
