#!/bin/sh
# The portable seed is generated from the same checked IR as the native compiler.
# Keep all temporary products private until the three comparisons succeed.
set -eu
umask 077
export BLAST_NO_CACHE=1 BLAST_MEMORY_AUDIT=0
base=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
. "$base/bootstrap/platform.sh"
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
compile_seed() {
  cc -std=c11 -O2 -fno-strict-aliasing -I library/native -x c -c - -o "$2.o" < "$1"
  cc "$2.o" $blast_link -o "$2"
}
if [ -z "$from" ] || [ "$check_seed" = yes ]; then
  gzip -dc bootstrap/seed/compiler.c.gz > "$work/seed.c"
  actual=$(blast_digest < "$work/seed.c")
  expected=$(cat bootstrap/seed/sha256)
  if [ "$expected" != "$actual" ]; then
    printf '%s\n' 'The bootstrap seed does not match its recorded digest.' >&2
    exit 1
  fi
fi
if [ -z "$from" ]; then
  compile_seed "$work/seed.c" "$work/stage0"
  from="$work/stage0"
fi

# An older seed may generate different instructions for current sources.
# Use it once to obtain a compiler with the current emitter, then compare
# the output of three successive compilers built from these same sources.
render() {
  BLASTC="$from" ./blast build --emit c compiler/src/main.blast -o "$1" >/dev/null
}
cc -std=c11 -O2 -fno-strict-aliasing -c library/native/runtime.c -o "$work/runtime.o"
build_native() {
  BLAST_LIBRARY="$base/library" "$from" --driver build info "$work/stage$1" compiler/src/main.blast "" no no obj "$blast_host"
  library=core
  if [ -s "$work/stage$1.library" ]; then
    library=$(cat "$work/stage$1.library")
    case "$library" in json) ;; *) printf '%s\n' 'Unexpected compiler library.' >&2; exit 1 ;; esac
  fi
  "$from" --core "library/$library.blast" "$work/core$1" obj "$blast_host"
  cc "$work/stage$1.o" "$work/core$1.o" "$work/runtime.o" $blast_link -o "$work/stage$1"
}
build_native current
from="$work/stagecurrent"
for stage in 1 2 3; do
  render "$work/$stage.c"
  build_native "$stage"
  if [ "$stage" -gt 1 ]; then
    cmp "$work/1.c" "$work/$stage.c"
    cmp "$work/core1.o" "$work/core$stage.o"
    cmp "$work/stage1.o" "$work/stage$stage.o"
  fi
  from="$work/stage$stage"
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

if [ "$check_seed" = yes ]; then cmp "$work/seed.c" "$work/3.c"; fi
if [ -n "$seed_output" ]; then
  mkdir "$seed_output"
  gzip -n -9 -c "$work/3.c" > "$seed_output/compiler.c.gz"
  blast_digest < "$work/3.c" > "$seed_output/sha256"
fi
if [ "$local_output" = yes ]; then
  blast_check_local_compiler "$base"
  mkdir -p "$base/out"
fi
if [ -n "$destination" ]; then blast_publish "$from" "$destination" 700; fi
if [ "$json" = yes ]; then
  printf '{"schema":1,"ok":true,"stage":"bootstrap","stages":3,"backend":"blast","target":"%s","generatedSha256":"%s","objectSha256":"%s","nativeObjectsMatch":true,"seedSha256":"%s"}\n' "$blast_host" "$(blast_digest < "$work/3.c")" "$(blast_digest < "$work/stage3.o")" "$(blast_digest < "$work/3.c")"
else
  printf '%s\n' 'Three native compiler generations matched in seed source, compiler objects and core objects. All passed the program and rejection checks.'
  if [ -n "$destination" ]; then printf 'Built %s\n' "$destination"; fi
fi
