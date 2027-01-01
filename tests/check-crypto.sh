#!/bin/sh
set +x
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
blast_link_settings
. ./bootstrap/openssl.sh
require_openssl
if ! command -v "$crypto_tool" > /dev/null 2>&1; then
  printf '%s\n' 'BLAST_CRYPTO_PROVIDER The provider check requires the OpenSSL command line tools.' >&2
  exit 2
fi
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-crypto.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_MEMORY_AUDIT=1
./blast build tools/crypto.blast -o "$work/verify" > /dev/null
version=$("$work/verify" provider)
case "$version" in
  'OpenSSL '*) ;;
  *) printf '%s\n' 'Expected the installed OpenSSL provider.' >&2; exit 1 ;;
esac
case "$version" in *[!A-Za-z0-9.' '+_-]*) printf '%s\n' 'Unexpected provider version string.' >&2; exit 1 ;; esac
cat examples/total.blast > "$work/data"
printf '\000a\377' >> "$work/data"
cat examples/total.blast > "$work/changed"
printf '\000b\377' >> "$work/changed"
: > "$work/empty"

reject() {
  result=0
  "$work/verify" "$1" "$work/$2" "$work/$3" "$work/$4" json > "$work/out" 2> "$work/error" || result=$?
  if [ "$result" != 1 ] || [ -s "$work/error" ] || ! grep -qF '"verified":false' "$work/out"; then
    printf 'Expected rejection for %s %s %s %s\n' "$@" >&2
    cat "$work/out" "$work/error" >&2
    exit 1
  fi
}
# A minimal Linux root may have procfs without the /dev/stdin link.
# Keep disposable signing keys in the pipeline in either environment.
key_input=/dev/stdin
if [ ! -e "$key_input" ] && [ -d /proc/self/fd ]; then key_input=/proc/self/fd/0; fi
sign_and_verify() {
  private=$("$crypto_tool" genpkey -algorithm "$1")
  printf '%s\n' "$private" | "$crypto_tool" pkey -pubout -outform DER -out "$work/key"
  printf '%s\n' "$private" | "$crypto_tool" pkeyutl -sign -rawin -inkey "$key_input" -in "$work/data" -out "$work/signature"
  unset private
  "$crypto_tool" pkeyutl -verify -pubin -keyform DER -inkey "$work/key" -sigfile "$work/signature" -in "$work/data" -rawin > /dev/null
  "$work/verify" "$2" "$work/key" "$work/signature" "$work/data" json > "$work/out"
  grep -qF '"verified":true' "$work/out"
  "$crypto_tool" genpkey -algorithm "$1" | "$crypto_tool" pkey -pubout -outform DER -out "$work/other"
  cp "$work/key" "$work/trailing"
  printf '\000' >> "$work/trailing"
  cp "$work/signature" "$work/changed-signature"
  first=$(od -An -N1 -tu1 "$work/signature" | tr -d ' ')
  if [ "$first" = 0 ]; then changed='\001'; else changed='\000'; fi
  printf '%b' "$changed" | dd of="$work/changed-signature" bs=1 count=1 conv=notrunc 2>/dev/null
  reject "$2" key signature changed
  reject "$2" key changed-signature data
  reject "$2" key empty data
  reject "$2" other signature data
  reject "$2" trailing signature data
  reject "$2" data signature data
  reject "$2" empty signature data
  reject "$3" key signature data
}
sign_and_verify ML-DSA-65 ml-dsa-65 slh-dsa-sha2-128s
sign_and_verify SLH-DSA-SHA2-128s slh-dsa-sha2-128s ml-dsa-65
cat > "$work/no-algorithms" <<'CONFIG'
openssl_conf = init
[init]
providers = providers
[providers]
null = disabled
[disabled]
activate = 1
CONFIG
result=0
OPENSSL_CONF="$work/no-algorithms" "$work/verify" slh-dsa-sha2-128s "$work/key" "$work/signature" "$work/data" json > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
grep -qF 'BLAST_CRYPTO_PROVIDER' "$work/error"
test ! -s "$work/out"
result=0
BLAST_OPENSSL_PREFIX="$work/missing" ./blast build tools/crypto.blast -o "$work/missing-provider" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 2
grep -qF 'BLAST_CRYPTO_PROVIDER' "$work/error"
test ! -e "$work/missing-provider"
BLAST_OPENSSL_PREFIX="$work/missing" ./blast build examples/hello.blast -o "$work/hello" > /dev/null
if [ "$os" != linux ]; then
  otool -L "$work/hello" > "$work/libraries"
  if grep -q 'libcrypto' "$work/libraries"; then exit 1; fi
fi
if [ "${1:-}" = json ]; then
  printf '{"schema":1,"stage":"provider-self-test","provider":"%s","ok":true,"agreement":"ML-KEM-768","signatures":["ML-DSA-65","SLH-DSA-SHA2-128s"],"rejectedInputs":16,"unavailableProviderRejected":true}\n' "$version"
else
  printf '%s\n' "$version" 'ML-KEM-768 agreement passed.' 'ML-DSA-65 and SLH-DSA-SHA2-128s verification passed. Rejected 16 invalid inputs and an unavailable provider.'
fi
