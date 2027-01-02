# A running server prints its bound loopback URL. Use an OS-assigned port
# so multiple local checkouts can run the suite at the same time.
server_pid=

stop_server() {
  if [ -n "$server_pid" ]; then
    kill "$server_pid" 2>/dev/null || :
    wait "$server_pid" 2>/dev/null || :
    server_pid=
  fi
}

start_server() {
  # Clear a previous address before the parent can start polling.
  : > server.url
  "$@" > server.url 2> server.err &
  server_pid=$!
  attempt=0
  while [ ! -s server.url ]; do
    if ! kill -0 "$server_pid" 2>/dev/null || [ "$attempt" -gt 200 ]; then
      cat server.err >&2
      printf '%s\n' 'The local server did not announce a port.' >&2
      exit 1
    fi
    sleep 0.02
    attempt=$((attempt + 1))
  done
  if [ "${server_scheme:-http}" = https ]; then
    grep -Eq '^https://127\.0\.0\.1:[0-9]+/$' server.url
  else
    grep -Eq '^http://127\.0\.0\.1:[0-9]+/$' server.url
  fi
  address=$(head -n 1 server.url)
  origin=${address%/}
}

request() {
  expected_status=$1
  path=$2
  shift 2
  status=$(curl -q -sS --noproxy '*' --max-time 8 --http1.1 -o reply -D headers \
    -w '%{http_code}' "$@" "$origin$path") || { cat server.err >&2; exit 1; }
  if [ "$status" != "$expected_status" ]; then
    printf 'Expected %s for %s but got %s.\n' "$expected_status" "$path" "$status" >&2
    cat headers reply server.err >&2
    exit 1
  fi
}

finish_server() {
  attempt=0
  while kill -0 "$server_pid" 2>/dev/null; do
    if [ "$attempt" -gt 200 ]; then
      printf '%s\n' 'The local server did not close after its last request.' >&2
      exit 1
    fi
    sleep 0.02
    attempt=$((attempt + 1))
  done
  wait "$server_pid" || { cat server.err >&2; exit 1; }
  server_pid=
}

check_client_stop() {
  # Only the two shared requests and the live deadline reach /hold.
  # A fourth worker handles the recovery request while all three wait.
  BLAST_THREADS=3 "$1" "$address" cancel > cancelled
  test "$(grep -cx waiting server.url)" -eq 3
  printf '%s\n' BLAST_CANCELLED BLAST_CANCELLED BLAST_CANCELLED \
    BLAST_DEADLINE BLAST_DEADLINE "$2" | cmp - cancelled
  : > release
  finish_server
  rm release
  test ! -s server.err || { cat server.err >&2; exit 1; }
  printf '%s\n' 'Interrupted pending requests and completed a fresh request before releasing the server.'
}

check_client_stream() {
  BLAST_THREADS=4 "$1" "$address" stream > streamed
  finish_server
  printf '%s\n' 1048576 false x true '{"count":4096,"total":12289}' '{"count":8193,"total":16393}' | cmp - streamed
  test ! -s server.err || { cat server.err >&2; exit 1; }
  printf '%s\n' 'Read one MiB byte for byte within the managed memory limit and decoded 8193 JSON and 8193 CSV records.'
}

check_outgoing() {
  LC_ALL=C awk 'BEGIN {for (i=0;i<131079;++i) printf "%c",i%256}' > blocks.bin
  printf '%s\n' '{"delta":-4,"site":"☕"}' '{"site":"oak","delta":0}' '{"site":"a\"b","delta":9}' > rows.jsonl
  printf '%s\n' null 41 > null.jsonl
  printf '%s\n' '{"site":"ridge","delta":42}' '{"unexpected":true}' > mismatch.jsonl
  awk 'BEGIN {for (i=0;i<32769;++i) print i}' > numbers.jsonl
  : > empty
  "$1" "$address" out > delivered
  finish_server
  rm release blocks.bin rows.jsonl null.jsonl mismatch.jsonl numbers.jsonl empty
  printf '%s\n' 'Request handler failed (BLAST_FAILURE).' 'Response source failed (BLAST_FAILURE).' \
    'Request handler failed (feed.failed).' 'Response source failed (feed.failed).' | cmp - server.err
  cat > expected <<'RESULT'
["application/octet-stream","6",null]
["application/octet-stream",null,"chunked"]
131079
application/x-ndjson; charset=utf-8
[[{"site":"☕","delta":-4},{"site":"oak","delta":0}],[{"site":"a\"b","delta":9}]]
[[null,41]]
text/csv; charset=utf-8
[[{"site":"☕","delta":-4},{"site":"oak","delta":0}],[{"site":"a\"b","delta":9}]]
text/tab-separated-values; charset=utf-8
[[{"site":"☕","delta":-4},{"site":"oak","delta":0}],[{"site":"a\"b","delta":9}]]
0
0
500
"Internal Server Error\u000a"
{"site":"ridge","delta":42}
http.incomplete
true
32769
32769
500
"Internal Server Error\u000a"
delivered
http.incomplete
true
["200","chunked",null]
0
["204",null,null]
0
["205",null,"0"]
0
["304",null,null]
0
0
ready
released
null
RESULT
  cmp expected delivered
  printf '%s\n' 'Binary output, JSON Lines, CSV, TSV, partial failures and incremental delivery passed.'
}

check_routes() {
  BLAST_THREADS=4 "$1" "$address" routes > routed
  finish_server
  test ! -s server.err || { cat server.err >&2; exit 1; }
  cat > expected <<'RESULT'
{"status":200,"allow":null,"length":"9","body":"☕+A:x y"}
{"status":200,"allow":null,"length":"3","body":""}
{"status":204,"allow":"GET, HEAD, PUT, PATCH, DELETE, OPTIONS","length":null,"body":""}
{"status":405,"allow":"GET, HEAD, OPTIONS","length":"19","body":"Method Not Allowed\u000a"}
{"status":201,"allow":null,"length":"4","body":"🍵"}
{"status":200,"allow":null,"length":"6","body":"3:item"}
{"id":"3","card":{"title":"tea","done":false,"note":null}}
{"status":200,"allow":null,"length":"8","body":"delete 3"}
{"status":200,"allow":null,"length":"3","body":"new"}
{"status":405,"allow":"POST, OPTIONS","length":"19","body":""}
{"status":404,"allow":null,"length":"10","body":""}
{"status":404,"allow":null,"length":"10","body":"Not Found\u000a"}
5:{"title":"Té"}
{"id":"6","card":{"title":"🍵","done":true,"note":"save"}}
RESULT
  cmp expected routed
  printf '%s\n' 'Route precedence, allowed methods, typed partial updates and empty HEAD bodies passed.'
}
