#!/bin/sh
# A clean rebuild uses only a portable stage-zero LLVM module, the native
# toolchain, Blast sources, and the small platform runtime.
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
platform="library/llvm/platform/$os.ll"
if [ -z "$from" ] || [ "$check_seed" = yes ]; then
  gzip -dc bootstrap/seed/compiler.ll.gz > "$work/seed.ll"
  actual=$(blast_digest < "$work/seed.ll")
  expected=$(cat bootstrap/seed/sha256)
  if [ "$expected" != "$actual" ]; then
    printf '%s\n' 'The bootstrap seed does not match its recorded digest.' >&2
    exit 1
  fi
fi
if [ -z "$from" ]; then
  cat "$platform" "$work/seed.ll" > "$work/stage0.ll"
  clang -Wno-override-module -O2 -x ir - $blast_link -o "$work/stage0" < "$work/stage0.ll"
  from="$work/stage0"
fi

# An older seed may generate different instructions for current sources.
# Use it once to obtain a compiler with the current emitter, then compare
# the output of three successive compilers built from these same sources.
BLASTC="$from" ./blast self build compiler/src/main.blast -o "$work/current" > /dev/null
from="$work/current"
for stage in 1 2 3; do
  BLASTC="$from" ./blast self emit compiler/src/main.blast >"$work/$stage.ll"
  clang -Wno-override-module -O2 -x ir -c - -o "$work/$stage.o" < "$work/$stage.ll"
  if [ "$stage" -gt 1 ]; then
    cmp "$work/1.ll" "$work/$stage.ll"
    cmp "$work/1.o" "$work/$stage.o"
  fi
  clang "$work/$stage.o" $blast_link -o "$work/stage$stage"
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

# The first lines are declarations for the host. Keep those separately so
# the seed is not tied to a particular OS's errno or open flags.
lines=$(wc -l < "$platform" | tr -d ' ')
head -n "$lines" "$work/3.ll" > "$work/platform"
cmp "$platform" "$work/platform"
sed "1,${lines}d" "$work/3.ll" > "$work/new.ll"
if [ "$check_seed" = yes ]; then cmp "$work/seed.ll" "$work/new.ll"; fi
if [ -n "$seed_output" ]; then
  mkdir "$seed_output"
  gzip -n -9 -c "$work/new.ll" > "$seed_output/compiler.ll.gz"
  blast_digest < "$work/new.ll" > "$seed_output/sha256"
fi
if [ "$local_output" = yes ]; then
  blast_check_local_compiler "$base"
  mkdir -p "$base/out"
fi
if [ -n "$destination" ]; then blast_publish "$from" "$destination" 700; fi
if [ "$json" = yes ]; then
  printf '{"schema":1,"ok":true,"stage":"bootstrap","stages":3,"backend":"LLVM","generatedSha256":"%s","objectSha256":"%s","nativeObjectsMatch":true,"seedSha256":"%s"}\n' "$(blast_digest < "$work/3.ll")" "$(blast_digest < "$work/3.o")" "$(blast_digest < "$work/new.ll")"
else
  printf '%s\n' 'Three native compiler generations matched in LLVM IR and object code. All passed the program and rejection checks.'
  if [ -n "$destination" ]; then printf 'Built %s\n' "$destination"; fi
fi
