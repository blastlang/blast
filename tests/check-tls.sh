#!/bin/sh
set +x
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
blast_link_settings
. ./bootstrap/openssl.sh
. ./tests/local-server.sh
if [ "${1:-}" = --if-available ]; then
  shift
  if ! find_openssl || ! command -v "$crypto_tool" > /dev/null 2>&1; then
    printf '%s\n' 'Mutual TLS skipped because OpenSSL tools or libraries are unavailable.' >&2
    exit 0
  fi
fi
require_tls
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-tls.XXXXXXXX")
trap 'stop_server; rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1 BLAST_DIAGNOSTICS=text
program=$work/server
case "${1:-}" in
  '')
    status=0
    BLAST_OPENSSL_PREFIX="$work/absent" ./blast build tests/runtime/tls.blast -o "$work/missing" \
      > "$work/out" 2> "$work/error" || status=$?
    test "$status" = 2 && test ! -e "$work/missing" || exit 1
    grep -qF 'BLAST_TLS_PROVIDER' "$work/error"
    # Native code links the libraries directly. Only generated C includes
    # provider headers. Test a prefix containing the link inputs alone.
    if [ -n "$crypto_folder" ]; then
      mkdir -p "$work/links/lib"
      ln -s "$crypto_library" "$work/links/lib/${crypto_library##*/}"
      status=0
      BLAST_OPENSSL_PREFIX="$work/links" ./blast build tests/runtime/tls.blast -o "$work/incomplete" \
        > "$work/out" 2> "$work/error" || status=$?
      test "$status" = 2 && test ! -e "$work/incomplete" || exit 1
      grep -qF 'BLAST_TLS_PROVIDER' "$work/error"
      ln -s "$tls_library" "$work/links/lib/${tls_library##*/}"
      BLAST_OPENSSL_PREFIX="$work/links" ./blast build tests/runtime/tls.blast -o "$work/linked" > /dev/null
      test -x "$work/linked"
    fi
    ./blast build tests/runtime/identity.blast -o "$work/identity" > /dev/null
    ./blast test std:https
    ./blast build tests/runtime/https.blast -o "$work/https" > /dev/null
    BLAST_OPENSSL_PREFIX="$work/absent" ./blast build tests/runtime/http.blast -o "$work/plain" > /dev/null
    ./blast build tests/runtime/tls.blast -o "$program" > /dev/null ;;
  --sanitize|--portable)
    mode=$1
    ./blast build --emit c tests/runtime/tls.blast -o "$work/server.c" > /dev/null
    ./blast build --emit c tests/runtime/https.blast -o "$work/https.c" > /dev/null
    set -- -std=c11 -fno-strict-aliasing
    if [ -n "$crypto_folder" ]; then set -- "$@" -I"$crypto_folder/include"; fi
    if [ "$mode" = --sanitize ]; then
      set -- "$@" -O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined -fno-sanitize-recover=all
    else
      set -- "$@" -O2
    fi
    if [ "$os" = linux ]; then
      set -- "$@" -pthread -lm
      if [ -n "$crypto_folder" ]; then
        set -- "$@" -Xlinker -rpath -Xlinker "${crypto_library%/*}"
      fi
    fi
    cc "$work/server.c" "$@" "$tls_library" "$crypto_library" -o "$program"
    cc "$work/https.c" "$@" "$tls_library" "$crypto_library" -o "$work/https"
    if [ "$mode" = --sanitize ]; then
      nm "$program" > "$work/symbols"
      grep -Eq '__asan_report_(load|store)' "$work/symbols"
    fi ;;
  /*)
    program=$1
    if [ -n "${2:-}" ]; then ln -s "$2" "$work/https"; fi ;;
  *) printf '%s\n' 'Use tests/check-tls.sh [--if-available] [--portable|--sanitize].' >&2; exit 2 ;;
esac
cd "$work"
server_scheme=https
export OPENSSL_CONF="$work/test.cnf"
printf '%s\n' '[req]' 'distinguished_name = dn' '[dn]' > "$OPENSSL_CONF"

# These short-lived roots trust separate roles. No account or machine
# identity participates, and generated keys never leave this directory.
identity() {
  "$crypto_tool" req -new -newkey ec -pkeyopt ec_paramgen_curve:P-256 -noenc \
    -subj "/CN=Blast-$1" -keyout "$1.key" -out "$1.csr" > /dev/null 2> setup.err
}
authority() {
  identity "$1"
  printf '%s\n' 'basicConstraints=critical,CA:TRUE' 'keyUsage=critical,keyCertSign,cRLSign' \
    'subjectKeyIdentifier=hash' > root.ext
  "$crypto_tool" x509 -req -in "$1.csr" -signkey "$1.key" -days 1 -set_serial "$2" \
    -extfile root.ext -out "$1.pem" > /dev/null 2> setup.err
}
leaf() {
  identity "$1"
  printf '%s\n' 'basicConstraints=critical,CA:FALSE' 'keyUsage=critical,digitalSignature' \
    "extendedKeyUsage=$3" "subjectAltName=${5:-IP:127.0.0.1}" 'authorityKeyIdentifier=keyid' \
    'subjectKeyIdentifier=hash' > leaf.ext
  "$crypto_tool" x509 -req -in "$1.csr" -CA "$2.pem" -CAkey "$2.key" -days 1 -set_serial "$4" \
    -extfile leaf.ext -out "$1.pem" > /dev/null 2> setup.err
}
authority servers 1
authority clients 2
leaf service servers serverAuth 3
leaf reader clients clientAuth 4
leaf untrusted servers clientAuth 5
"$crypto_tool" rand -hex 16 > phrase
"$crypto_tool" pkey -in service.key -aes-256-cbc -passout file:phrase -out locked.key 2> setup.err

if [ -x ./identity ]; then
  ./identity < phrase > out 2> error
  test ! -s out && test ! -s error || exit 1
fi

configuration_error() {
  status=0
  "$program" "$@" 1 < /dev/null > out 2> error || status=$?
  test "$status" = 1 && test ! -s out || exit 1
  grep -Fq 'BLAST_TLS · The TLS configuration could not be loaded.' error
  if grep -Eq '(\.key|\.pem|BEGIN |END |Enter pass)' error; then exit 1; fi
}
configuration_error service.pem reader.key clients.pem
configuration_error service.pem locked.key clients.pem
configuration_error service.pem service.key missing.pem
configuration_error missing.pem service.key clients.pem

BLAST_THREADS=3 start_server "$program" service.pem service.key clients.pem 12 3
host=${origin#https://}
client() {
  "$crypto_tool" s_client -quiet -ign_eof -connect "$host" -verify_return_error \
    -verify_ip 127.0.0.1 -CAfile servers.pem -no-CApath -no-CAstore "$@" \
    < request > response 2> client.err
}
rejected() {
  expected=$1
  shift
  result=0
  client "$@" || result=$?
  test "$result" != 0 && test ! -s response || exit 1
  grep -Eiq "$expected" client.err
}
accepted() {
  client -tls1_3 -cert reader.pem -key reader.key
  grep -q "^HTTP/1.1 $1 " response
  cr=$(printf '\r')
  sed "1,/^${cr}\$/d" response > body
}
get() {
  printf 'GET %s HTTP/1.1\r\nHost: %s\r\n\r\n' "$1" "$host" > request
}
post() {
  printf 'POST /echo HTTP/1.1\r\nHost: %s\r\nOrigin: %s\r\nContent-Length: %s\r\n\r\n' \
    "$host" "$1" "$2" > request
}
get /
rejected 'certificate required|alert number 116' -tls1_3
rejected 'unknown ca|alert number 48' -tls1_3 -cert untrusted.pem -key untrusted.key
rejected 'protocol version|alert number 70' -tls1_2 -cert reader.pem -key reader.key
accepted 200
printf ready | cmp - body

post "$origin" 3
printf 'tea' >> request
accepted 200
printf tea | cmp - body
post "http://$host" 0
accepted 403

printf 'HEAD / HTTP/1.1\r\nHost: %s\r\n\r\n' "$host" > request
accepted 200
grep -qF 'Content-Length: 5' response
test ! -s body

awk 'BEGIN {for (i = 0; i < 16384; ++i) printf "abcd"}' > want
post "$origin" 65536
cat want >> request
accepted 200
cmp want body
post "$origin" 65537
accepted 413

for size in 16384 16385; do
  printf 'GET / HTTP/1.1\r\nHost: %s\r\nX-Test: ' "$host" > request
  padding=$((size - 4 - $(wc -c < request)))
  awk -v n="$padding" 'BEGIN {for (i = 0; i < n; ++i) printf "a"}' >> request
  printf '\r\n\r\n' >> request
  test "$(wc -c < request)" -eq "$size"
  if [ "$size" = 16384 ]; then accepted 200; else accepted 431; fi
done

# The client waits for a response with one byte still outstanding.
post "$origin" 2
printf x >> request
accepted 408
get /fail
accepted 500
printf 'Internal Server Error\n' | cmp - body
get /large
accepted 200
cmp want body
get /
accepted 200
printf ready | cmp - body
finish_server
printf '%s\n' 'Request handler failed (BLAST_FAILURE).' | cmp - server.err

BLAST_THREADS=4 start_server "$program" service.pem service.key clients.pem 0 4
host=${origin#https://}
get /
accepted 200
printf ready | cmp - body
finish_server
test ! -s server.err

if [ -x ./https ]; then
  mkdir trust
  export SSL_CERT_FILE="$work/servers.pem" SSL_CERT_DIR="$work/trust"

  BLAST_THREADS=2 start_server "$program" service.pem service.key clients.pem 37 4
  ./https "$address" < phrase
  finish_server
  test ! -s server.err

  BLAST_THREADS=4 start_server "$program" service.pem service.key clients.pem 4 4
  check_client_stop ./https ready

  start_server "$program" service.pem service.key clients.pem 3
  check_client_stream ./https

  start_server "$program" service.pem service.key clients.pem 20
  check_outgoing ./https

  start_server "$program" service.pem service.key clients.pem 12 4 routes
  check_routes ./https

  leaf named servers serverAuth 6 DNS:localhost
  start_server "$program" named.pem named.key clients.pem 1
  ./https "$address" named
  finish_server
  test ! -s server.err

  # The default certificate identifies an IP address only. The DNS
  # certificate is selected only when the client supplies matching SNI.
  "$crypto_tool" s_server -accept 127.0.0.1:0 -tls1_3 -naccept 1 -www \
    -cert service.pem -key service.key -cert2 named.pem -key2 named.key \
    -servername localhost -servername_fatal > service.log 2> server.err &
  server_pid=$!
  attempt=0
  while ! grep -q '^ACCEPT 127\.0\.0\.1:[0-9][0-9]*$' service.log; do
    if ! kill -0 "$server_pid" 2>/dev/null || [ "$attempt" -gt 200 ]; then
      printf '%s\n' 'The independent TLS server did not announce its port.' >&2
      exit 1
    fi
    sleep 0.02
    attempt=$((attempt + 1))
  done
  port=$(sed -n 's/^ACCEPT 127\.0\.0\.1://p' service.log | head -n 1)
  ./https "https://localhost:$port/" independent
  finish_server
  printf '%s\n' 'Verified HTTPS names, trust, shared clients and bounded replies.'
fi
printf '%s\n' 'Verified mutual TLS, request limits, deadlines and recovery on loopback.'
