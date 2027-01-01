#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
. ./tests/local-server.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-http.XXXXXXXX")
trap 'stop_server; rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

if [ "$#" = 0 ]; then
  ./blast test --mutate library/http_wire_tests.blast
  ./blast test tests/compiler/http.blast
  ./blast build tests/runtime/http.blast -o "$work/server" >/dev/null
  program=$work/server
else
  program=$1
fi
if ! command -v curl >/dev/null 2>&1; then
  printf '%s\n' 'Live loopback requests skipped because curl is unavailable.' >&2
  exit 0
fi
cd "$work"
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
