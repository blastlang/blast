#!/bin/sh
set -eu
umask 077
if [ "$#" != 1 ] || [ -z "$1" ]; then
  printf '%s\n' 'Use blast dist new-directory.' >&2
  exit 2
fi
case "$1" in /*) dest=$1 ;; *) dest="$PWD/$1" ;; esac
if [ -e "$dest" ] || [ -L "$dest" ]; then
  printf '%s\n' 'Choose a fresh destination for the source distribution.' >&2
  exit 2
fi
cd "$(dirname "$0")/.."
mkdir "$dest"
mkdir "$dest/out"
for file in blast LICENSE SECURITY.md docs/NATIVE.md \
  bootstrap/*.sh compiler/dependencies.toml compiler/dependencies.lock \
  bootstrap/seed/compiler.ll.gz bootstrap/seed/sha256 \
  compiler/src/*.blast tests/compiler/*.blast \
  library/*.blast library/llvm/*.ll tests/runtime/*.blast \
  examples/*.blast examples/workspace/dependencies.toml examples/workspace/dependencies.lock \
  examples/workspace/apps/*/dependencies.toml examples/workspace/apps/*/src/*.blast \
  examples/workspace/packages/*/dependencies.toml examples/workspace/packages/*/src/*.blast \
  bench/run.sh bench/*.blast \
  tests/check-native.sh tests/check-language.sh tests/check-laps.sh tests/check-cross.sh tests/check-crypto.sh tests/check-bounded.sh tests/check-telemetry.sh tests/check-sanitizers.sh tests/check-parallel.sh tests/check-async.sh tests/check-cache.sh tests/check-files.sh tests/check-workspace.sh tests/check-bootstrap.sh \
  tests/async-results.sh tests/path-inputs.sh tests/oracles/laps.blast tests/oracles/rounding.txt tests/oracles/bounded.txt
do
  if [ ! -f "$file" ] || [ -L "$file" ]; then
    printf 'Expected a regular source file at %s\n' "$file" >&2
    exit 1
  fi
  case "$file" in */*) mkdir -p "$dest/${file%/*}" ;; esac
  cp "$file" "$dest/$file"
done
chmod 700 "$dest/blast"
sed 's|(\.\./|(|g' docs/NATIVE.md > "$dest/README.md"
printf 'Created %s\n' "$dest"
