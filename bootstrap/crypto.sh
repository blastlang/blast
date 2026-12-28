#!/bin/sh
set -eu
umask 077
base=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
usage() {
  printf '%s\n' 'Use blast crypto check [--json] or blast crypto verify [--json] ml-dsa-65|slh-dsa-sha2-128s KEY.der SIGNATURE ARTIFACT.' >&2
  exit 2
}
[ "$#" -gt 0 ] || usage
mode=$1
shift
style=text
if [ "${1:-}" = --json ]; then
  style=json
  shift
fi
case "$mode" in
  check)
    [ "$#" = 0 ] || usage
    exec /bin/sh "$base/tests/check-crypto.sh" "$style" ;;
  verify)
    [ "$#" = 4 ] || usage
    case "$1" in ml-dsa-65|slh-dsa-sha2-128s) ;; *) usage ;; esac
    if [ "$style" = json ]; then set -- --json "$base/library/crypto.blast" "$@" "$style"
    else set -- "$base/library/crypto.blast" "$@" "$style"; fi
    exec "$base/blast" run --no-cache "$@" ;;
  *) usage ;;
esac
