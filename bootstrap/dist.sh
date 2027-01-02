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
set -- blast LICENSE SECURITY.md docs/NATIVE.md \
  bootstrap/*.sh compiler/dependencies.toml compiler/dependencies.lock \
  bootstrap/seed/darwin-arm64.s.gz bootstrap/seed/darwin-x86_64.s.gz \
  bootstrap/seed/linux-aarch64.s.gz bootstrap/seed/linux-x86_64.s.gz bootstrap/seed/sha256 \
  compiler/src/main.blast compiler/src/syntax/*.blast compiler/src/project/*.blast \
  compiler/src/check/*.blast compiler/src/ir/*.blast compiler/src/codegen/*.blast compiler/src/lower/*.blast compiler/src/driver/*.blast \
  library/*.blast library/calendar/*.blast library/formats/*.blast library/regex/*.blast \
  library/unicode/*.blast library/unicode/LICENSE.txt \
  tools/crypto.blast tools/unicode.blast tools/unicode-data.blast tools/unicode-forms.blast \
  tools/unicode-graphemes.blast tools/check-unicode.blast \
  tests/compiler/*.blast tests/runtime/*.blast tests/ui/*/*.blast tests/ui/*/*.stderr \
  examples/*.blast examples/workspace/dependencies.toml examples/workspace/dependencies.lock \
  examples/board/dependencies.toml examples/board/dependencies.lock examples/board/src/*.blast \
  examples/workspace/apps/*/dependencies.toml examples/workspace/apps/*/src/*.blast \
  examples/workspace/packages/*/dependencies.toml examples/workspace/packages/*/src/*.blast \
  bench/run.sh bench/kernels.sh bench/*.blast \
  tests/check-native.sh tests/check-ui.sh tests/check-format.sh tests/check-language.sh tests/check-core.sh tests/check-codegen.sh tests/check-laps.sh tests/check-cross.sh \
  tests/oracles/record-defaults.blast \
  tests/check-crypto.sh tests/check-debug.sh tests/oracles/debug.blast tests/check-calendar.sh tests/oracles/calendar.blast \
  tests/check-statistics.sh tests/oracles/statistics.blast \
  tests/check-tensor.sh tests/oracles/tensor.blast tests/oracles/classifier.blast \
  tests/check-kernels.sh \
  tests/check-bounded.sh tests/check-telemetry.sh tests/check-sanitizers.sh \
  tests/check-parallel.sh tests/check-async.sh tests/check-cache.sh tests/check-files.sh tests/check-streams.sh tests/check-terminal.sh tests/check-process.sh tests/check-documents.sh \
  tests/check-workspace.sh tests/check-vendor.sh tests/oracles/workspace.blast tests/oracles/migration/*.txt tests/check-bootstrap.sh tests/check-store.sh tests/check-database.sh tests/check-lazy.sh \
  tests/check-http.sh tests/check-tls.sh tests/check-board.sh tests/check-players.sh tests/check-trial.sh tests/local-server.sh tests/check-editor.sh tests/oracles/editor.blast tests/oracles/host.blast \
  tests/async-results.sh tests/path-inputs.sh tests/thread-start.sh tests/oracles/laps.blast tests/oracles/folding.blast tests/oracles/wrapping.blast tests/oracles/series.blast tests/oracles/slices.blast tests/oracles/text.blast tests/oracles/replay.blast tests/oracles/ordering.blast tests/oracles/tables.blast tests/oracles/storage.blast tests/oracles/calls.blast tests/oracles/exact.blast tests/oracles/floats.blast tests/oracles/streams.blast tests/oracles/imports.blast tests/oracles/json.blast tests/oracles/optionals.blast tests/oracles/records.blast tests/oracles/choices.blast tests/oracles/counts.blast tests/oracles/sums.blast tests/oracles/matrices.blast tests/oracles/signal.blast tests/oracles/quantiles.blast tests/oracles/expressions.blast tests/oracles/pixels.blast tests/oracles/sets.blast tests/oracles/frames.blast tests/oracles/rounding.txt tests/oracles/bounded.txt

# Check every component before copying a nested source or diagnostic fixture.
for file in "$@"; do
  parent=$file
  while [ "${parent%/*}" != "$parent" ]; do
    parent=${parent%/*}
    if [ -L "$parent" ]; then
      printf 'Refusing a symbolic link in the source path at %s\n' "$parent" >&2
      exit 1
    fi
  done
  if [ ! -f "$file" ] || [ -L "$file" ]; then
    printf 'Expected a regular source file at %s\n' "$file" >&2
    exit 1
  fi
done
mkdir "$dest"
mkdir "$dest/out"
for file in "$@"; do
  case "$file" in */*) mkdir -p "$dest/${file%/*}" ;; esac
  cp "$file" "$dest/$file"
done
chmod 700 "$dest/blast"
sed 's|(\.\./|(|g' docs/NATIVE.md > "$dest/README.md"
printf 'Created %s\n' "$dest"
