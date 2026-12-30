#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/blast-conformance.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
trap 'exit 1' INT TERM HUP
if [ "$#" = 0 ]; then
  ./blast bootstrap --check-seed -o "$dir/blastc"
  BLASTC="$dir/blastc" /bin/sh tests/check-native.sh
  exit 0
fi
if [ "$#" != 1 ] || [ "$1" != --report ]; then
  printf '%s\n' 'Use check-bootstrap.sh [--report].' >&2
  exit 2
fi

. ./bootstrap/platform.sh
unset BLASTC
export BLAST_NO_CACHE=1
revision=unrecorded
if [ -e .git ] && command -v git >/dev/null 2>&1 &&
   git diff --quiet HEAD -- && [ -z "$(git ls-files --others --exclude-standard)" ]; then
  revision=$(git rev-parse HEAD)
fi
./blast bootstrap --check-seed --json -o "$dir/blastc" > "$dir/build"
export BLASTC="$dir/blastc"
/bin/sh tests/check-native.sh > "$dir/tests" 2>&1 || {
  tail -20 "$dir/tests" >&2
  exit 1
}
if grep -i 'skipped because' "$dir/tests" >&2; then
  printf '%s\n' 'Incomplete host check. Resolve the skipped checks before reporting.' >&2
  exit 1
fi
./blast tests/oracles/host.blast "$blast_host" "$(cat bootstrap/seed/sha256)" "$revision" < "$dir/build"
