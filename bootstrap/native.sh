#!/bin/sh
# Blast emits assembly for each host. The system assembler starts the first compiler.
# Keep all temporary products private until the three comparisons succeed.
set -eu
umask 077
export BLAST_NO_CACHE=1 BLAST_MEMORY_AUDIT=0
base=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
. "$base/bootstrap/platform.sh"
blast_link_settings
destination=
from=
seed_output=
json=no
check_seed=no
while [ "$#" -gt 0 ]; do
  case "$1" in
    --json) json=yes ;;
    --check-seed) check_seed=yes ;;
    -o|--from|--write-seed)
      if [ "$#" -lt 2 ]; then printf '%s\n' 'Expected a path.' >&2; exit 2; fi
      case "$2" in /*) file=$2 ;; *) file=$PWD/$2 ;; esac
      case "$1" in
        -o) destination=$file ;;
        --from) from=$file ;;
        --write-seed) seed_output=$file ;;
      esac
      shift ;;
    *) printf '%s\n' 'Use blast bootstrap [--from BLASTC] [--check-seed] [--write-seed NEW_DIR] [--json] [-o NEW_FILE].' >&2; exit 2 ;;
  esac
  shift
done
local_output=no
if [ -n "$destination" ]; then
  parent=${destination%/*}
  if [ "${parent##*/}" = out ] && [ "${parent%/*}" -ef "$base" ]; then
    blast_check_local_compiler "$base"
    local_output=yes
  elif [ ! -d "${parent:-/}" ]; then
    printf '%s\n' 'Choose an existing output directory.' >&2
    exit 2
  fi
fi
for file in "$destination" "$seed_output"; do
  if [ -e "$file" ] || [ -L "$file" ]; then
    printf '%s\n' 'Choose a fresh output path.' >&2; exit 2
  fi
done
cd "$base"
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-bootstrap.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
machines='darwin-arm64 darwin-x86_64 linux-aarch64 linux-x86_64'

# One identity for the complete set of sources, independent of gzip's
# compression level and which machine is reading it. Each row names the
# target so the boundary between two sources is unambiguous.
seed_digest() {
  for system in $machines; do
    digest=$(blast_digest < "$1/$system.s") || return 1
    printf '%s %s\n' "$system" "$digest"
  done > "$1/manifest"
  blast_digest < "$1/manifest"
}

if [ -z "$from" ] || [ "$check_seed" = yes ]; then
  mkdir "$work/seed"
  for machine in $machines; do
    gzip -dc "bootstrap/seed/$machine.s.gz" > "$work/seed/$machine.s"
  done
  actual=$(seed_digest "$work/seed")
  expected=$(cat bootstrap/seed/sha256)
  if [ "$expected" != "$actual" ]; then
    printf '%s\n' 'The bootstrap seed does not match its recorded digest.' >&2
    exit 1
  fi
fi

if [ -z "$from" ]; then
  cc -x assembler -c "$work/seed/$blast_host.s" -o "$work/stage0.o"
  cc "$work/stage0.o" $blast_link -o "$work/stage0"
  from="$work/stage0"
fi

# Keep the entry point, library selection and build settings identical
# for assembly and native objects. Neither depends on the host assembler
# when rendering source for a different target.
generate() {
  BLAST_LIBRARY="$base/library" "$from" --driver build info "$1" compiler/src/main.blast "" no no "$3" "$4" > "$1.body"
  library=core
  if [ -s "$1.library" ]; then
    library=$(cat "$1.library")
    case "$library" in json) ;; *) printf '%s\n' 'Unexpected compiler library.' >&2; exit 1 ;; esac
  fi
  # Older compilers emit no call list and build the full runtime.
  if [ -f "$1.needs" ]; then
    "$from" --core "library/$library.blast" "$2" "$3" "$4" "--needs=$1.needs" > "$2.body"
  else
    "$from" --core "library/$library.blast" "$2" "$3" "$4" > "$2.body"
  fi
}

render() {
  generate "$1.unit" "$1.core" asm "$2"
  cat "$1.core.body" "$1.unit.body" > "$1"
  rm "$1.core.body" "$1.unit.body"
}

build_native() {
  # ELF records input names and the macOS signature records the output name.
  # Use the same basenames as an ordinary build in every generation.
  pass="$work/stage$1"
  mkdir "$pass"
  generate "$pass/input" "$pass/core" obj "$blast_host"
  mv "$pass/core.o" "$pass/input-$library.o"
  cc "$pass/input.o" "$pass/input-$library.o" $blast_link -o "$pass/product"
}

# An older seed may emit different instructions. Build the current
# compiler once before checking three consecutive native generations.
build_native current
from="$work/stagecurrent/product"
for stage in 1 2 3; do
  render "$work/$stage.s" "$blast_host"
  build_native "$stage"
  if [ "$stage" -gt 1 ]; then
    cmp "$work/1.s" "$work/$stage.s"
    cmp "$work/stage1/input.o" "$pass/input.o"
    cmp "$work/stage1/input-$library.o" "$pass/input-$library.o"
    cmp "$work/stage1/product" "$pass/product"
  fi
  from="$pass/product"
  # Rebuilding a compiler that repeats a bug would pass both comparisons.
  # Require observable behavior and a precise negative control as well.
  BLASTC="$from" ./blast self run tests/compiler/application.blast Nova 80 > "$work/actual"
  printf '🏁 B Nova\n100\n500\n720\n12\n' > "$work/expected"
  cmp "$work/expected" "$work/actual"
  printf '%s\n' 'func broken(): int return false; end' > "$work/invalid.blast"
  result=0
  "$from" "$work/invalid.blast" > "$work/body" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/body"
  grep -qF 'Expected int' "$work/error"
done

# A routine local build uses only the host compiler. A checked or
# published seed must also reproduce every other supported target.
if [ "$check_seed" = yes ] || [ -n "$seed_output" ] || [ "$json" = yes ]; then
  mkdir "$work/generated"
  for machine in $machines; do
    source="$work/generated/$machine.s"
    if [ "$machine" = "$blast_host" ]; then
      cp "$work/3.s" "$source"
    else
      render "$source" "$machine"
    fi
    if [ "$check_seed" = yes ]; then cmp "$work/seed/$machine.s" "$source"; fi
  done
  generated=$(seed_digest "$work/generated")
fi

if [ -n "$seed_output" ]; then
  mkdir "$seed_output"
  for machine in $machines; do
    gzip -n -9 -c "$work/generated/$machine.s" > "$seed_output/$machine.s.gz"
  done
  printf '%s\n' "$generated" > "$seed_output/sha256"
fi
if [ "$local_output" = yes ]; then
  blast_check_local_compiler "$base"
  mkdir -p "$base/out"
fi
if [ -n "$destination" ]; then blast_publish "$from" "$destination" 700; fi
if [ "$json" = yes ]; then
  printf '{"schema":1,"ok":true,"stage":"bootstrap","stages":3,"backend":"blast","target":"%s","generatedSha256":"%s","objectSha256":"%s","nativeObjectsMatch":true,"seedSha256":"%s"}\n' "$blast_host" "$generated" "$(blast_digest < "$work/stage3/input.o")" "$generated"
else
  printf '%s\n' 'Three native compiler generations matched in seed source, compiler objects, core objects and linked executables. All passed the program and rejection checks.'
  if [ -n "$destination" ]; then printf 'Built %s\n' "$destination"; fi
fi
