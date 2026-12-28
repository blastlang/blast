#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/blast-conformance.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
trap 'exit 1' INT TERM HUP
./blast bootstrap --check-seed -o "$dir/blastc"
BLASTC="$dir/blastc" /bin/sh tests/check-native.sh
