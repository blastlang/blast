#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
dir=$(mktemp -d "${TMPDIR:-/tmp}/blast-conformance.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
trap 'exit 1' INT TERM HUP

check_executable() {
  BLASTC="$dir/blastc" BLAST_MEMORY_AUDIT=0 BLAST_NO_CACHE=1 \
    ./blast build --frozen compiler -o "$dir/rebuilt" > /dev/null
  cmp "$dir/blastc" "$dir/rebuilt"
}

if [ "$#" = 0 ]; then
  ./blast bootstrap --check-seed -o "$dir/blastc"
  check_executable
  BLASTC="$dir/blastc" /bin/sh tests/check-native.sh
  exit 0
fi

usage() {
  printf '%s\n' 'Use check-bootstrap.sh [--report | --verify-report TARGET < report.json].' >&2
  exit 2
}

clean_revision() {
  [ -e .git ] && command -v git >/dev/null 2>&1 || return 1
  changes=$(git status --porcelain --untracked-files=normal) || return 1
  [ -z "$changes" ] || return 1
  git rev-parse --verify HEAD
}

if [ "$#" = 2 ] && [ "$1" = --verify-report ]; then
  case "$2" in
    linux-aarch64|linux-x86_64|darwin-arm64|darwin-x86_64) target=$2 ;;
    *) usage ;;
  esac
elif [ "$#" != 1 ] || [ "$1" != --report ]; then
  usage
fi

. ./bootstrap/platform.sh
unset BLASTC
export BLAST_NO_CACHE=1
revision=$(clean_revision) || revision=unrecorded
if [ "$1" = --verify-report ] && [ "$revision" = unrecorded ]; then
  printf '%s\n' 'Verifying a report requires a clean Git checkout.' >&2
  exit 1
fi
./blast bootstrap --check-seed --json -o "$dir/blastc" < /dev/null > "$dir/build"
check_executable < /dev/null
export BLASTC="$dir/blastc"

if [ "$1" = --verify-report ]; then
  # Emit only the compiler object. The other machine runs the native suite.
  BLAST_MEMORY_AUDIT=0 BLAST_LIBRARY="$PWD/library" "$BLASTC" --driver build info \
    "$dir/input" compiler/src/main.blast "" no no obj "$target" < /dev/null > "$dir/input.body"
  object=$(blast_digest < "$dir/input.o")
  ./blast tests/oracles/host.blast "$target" "$(cat bootstrap/seed/sha256)" "$revision" "$object"
  [ "$(clean_revision)" = "$revision" ] || {
    printf '%s\n' 'The checkout changed during verification.' >&2
    exit 1
  }
  printf 'Report matches %s at %s. Confirm physical hardware separately.\n' "$target" "$revision"
  exit 0
fi

/bin/sh tests/check-native.sh > "$dir/tests" 2>&1 || {
  tail -20 "$dir/tests" >&2
  exit 1
}
if grep -i 'skipped because' "$dir/tests" >&2; then
  printf '%s\n' 'Incomplete host check. Resolve the skipped checks before reporting.' >&2
  exit 1
fi
if [ "$revision" != unrecorded ] && [ "$(clean_revision)" != "$revision" ]; then
  printf '%s\n' 'The checkout changed during the host check.' >&2
  exit 1
fi
./blast tests/oracles/host.blast "$blast_host" "$(cat bootstrap/seed/sha256)" "$revision" < "$dir/build"
