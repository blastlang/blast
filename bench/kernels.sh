#!/bin/sh
# Build once, record complete processes, then validate outside the timed runs.
set -eu
umask 077
base=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
. "$base/bootstrap/platform.sh"
export LC_ALL=C BLAST_MEMORY_AUDIT=0 BLAST_NO_CACHE=1
usage() {
  printf '%s\n' 'Use blast bench kernels [--json] [--record NEW_DIR | --compare NEW_DIR].' >&2
  exit 2
}
output=
style=text
compare=no
while [ "$#" -gt 0 ]; do
  case "$1" in
    --json) style=json ;;
    --record|--compare)
      [ "$#" -gt 1 ] && [ -z "$output" ] || usage
      if [ "$1" = --compare ]; then compare=yes; fi
      case "$2" in
        ''|-*) usage ;;
        /*) output=$2 ;;
        *) output=$PWD/$2 ;;
      esac
      shift ;;
    *) usage ;;
  esac
  shift
done

if [ -n "$output" ] && { [ -e "$output" ] || [ -L "$output" ]; }; then
  printf '%s\n' 'Choose a fresh directory for kernel results.' >&2
  exit 2
fi

temporary=$(mktemp -d "${TMPDIR:-/tmp}/blast-kernels.XXXXXXXX")
trap 'rm -rf "$temporary"' EXIT
trap 'exit 1' INT TERM HUP
# A comparison uses the exact programs behind the published measurements.
# Stage private copies before compiling anything. A standalone distribution
# can use an exported directory without a checkout or a network connection.
read_fixture() {
  if [ -n "${BLAST_KERNEL_REFERENCES:-}" ]; then
    [ -f "$BLAST_KERNEL_REFERENCES/$1" ] && cat < "$BLAST_KERNEL_REFERENCES/$1"
  elif [ -e "$base/.git" ]; then
    GIT_NO_LAZY_FETCH=1 git --no-replace-objects -C "$base" cat-file blob "$revision:bench/reference/$1" 2>/dev/null
  else
    return 1
  fi
}

stage_fixture() {
  if ! read_fixture "$1" > "$ref/$1"; then
    printf '%s\n' 'Set BLAST_KERNEL_REFERENCES to the exported comparison directory described in docs/PERFORMANCE.md.' >&2
    exit 2
  fi
  if [ "$(blast_digest < "$ref/$1")" != "$2" ]; then
    printf 'Comparison input %s differs from the recorded source.\n' "$1" >&2
    exit 2
  fi
}

languages=blast
if [ "$compare" = yes ]; then
  revision=454962412cc16a7e6c4772e2d7577d3e143ba4e6
  ref=$temporary/reference
  mkdir -p "$ref/blood"
  stage_fixture kernels.rs 0d1430964b7be3dadbe5c04cf7789d54ef9afa25e5fa30ee559fd9b625314dac
  stage_fixture blood/main.blood dfd33e0bf6cc41d539b9a04b7db275b09b132e44272b247b81d0aa1587ce25f4
  stage_fixture blood/package.blood 019689311a7a958adfdd75eaeea64e8d45c0fd696c348028856dc9500baf323b
  rust=${RUSTC:-rustc}
  blood=${BLOOD:-blood}
  if ! command -v "$rust" > /dev/null 2>&1 || ! command -v "$blood" > /dev/null 2>&1; then
    printf '%s\n' 'Comparison needs rustc and blood. Set RUSTC and BLOOD to installed executables.' >&2
    exit 2
  fi
  blood=$(command -v "$blood")
  case "$blood" in /*) ;; *) blood=$PWD/$blood ;; esac
fi

if [ -z "$output" ]; then output=$temporary/results; fi
mkdir "$output"
"$base/blast" build "$base/bench/kernels.blast" -o "$temporary/blast" > /dev/null
"$base/blast" build "$base/bench/check-kernels.blast" -o "$temporary/check" > /dev/null

if [ "$compare" = yes ]; then
  "$rust" --edition=2021 -C opt-level=3 -C overflow-checks=yes "$ref/kernels.rs" -o "$temporary/rust"
  mkdir "$temporary/home"
  (cd "$ref/blood"; HOME="$temporary/home" "$blood" build --offline --release --opt 3 -o "$temporary/blood") \
    > "$output/blood-build.log"
  languages='blast rust blood'
fi

rss=unavailable
if [ -x /usr/bin/time ]; then
  case "$os" in
    darwin*) rss=bytes ;;
    linux) if /usr/bin/time --version 2>&1 | grep -qi 'gnu time'; then rss=kib; fi ;;
  esac
fi

{
  uname -srm
  case "$os" in
    darwin*) sw_vers -productVersion; /usr/sbin/sysctl -n machdep.cpu.brand_string ;;
    linux) if [ -r /proc/cpuinfo ]; then grep -m 1 '^model name' /proc/cpuinfo || :; fi ;;
  esac
  printf '%s\n' "RSS units from /usr/bin/time: $rss" 'Blast native, runtime -std=c11 -O2 -fno-strict-aliasing'
  cc --version | head -n 1
  printf 'Compiler SHA-256: '
  blast_digest < "$(blast_compiler_path "$base")"
  printf 'Workload SHA-256: '
  blast_digest < "$base/bench/kernels.blast"
  if [ "$compare" = yes ]; then
    printf 'Comparison source: %s\n' "$revision"
    "$rust" -V
    printf '%s\n' 'rustc --edition=2021 -C opt-level=3 -C overflow-checks=yes'
    "$blood" --version
    printf '%s\n' 'blood build --offline --release --opt 3'
    printf 'Rust fixture SHA-256: '
    blast_digest < "$ref/kernels.rs"
    printf 'Blood fixture SHA-256: '
    blast_digest < "$ref/blood/main.blood"
    printf 'Blood package SHA-256: '
    blast_digest < "$ref/blood/package.blood"
  fi
} > "$output/environment.txt"

measure() {
  program=$temporary/$1
  samples=$output/$1.samples
  printf 'seed %s\n' "$2" >> "$samples"
  printf '%s %s\n' "$2" "$1" >> "$output/order.txt"
  case "$rss" in
    bytes)
      /usr/bin/time -l -o "$temporary/peak" "$program" "$2" >> "$samples"
      awk '/maximum resident set size/ {print "rss",$1}' "$temporary/peak" >> "$samples" ;;
    kib)
      /usr/bin/time -f %M -o "$temporary/peak" "$program" "$2" >> "$samples"
      awk '{printf "rss %.0f\n", $1*1024}' "$temporary/peak" >> "$samples" ;;
    unavailable)
      "$program" "$2" >> "$samples"
      printf '%s\n' 'rss 0' >> "$samples" ;;
  esac
}

# Each language occupies each position twice, once per ordering.
for seed in 1 17 65521 90000003 12345 2147483600; do
  order=blast
  if [ "$compare" = yes ]; then
    case "$seed" in
      1) order='blast rust blood' ;;
      17) order='rust blood blast' ;;
      65521) order='blood blast rust' ;;
      90000003) order='blood rust blast' ;;
      12345) order='rust blast blood' ;;
      2147483600) order='blast blood rust' ;;
    esac
  fi
  for name in $order; do measure "$name" "$seed"; done
done

for name in $languages; do
  "$temporary/check" --json "$name" < "$output/$name.samples" > "$output/$name.json"
done
for name in $languages; do
  if [ "$style" = json ]; then
    cat "$output/$name.json"
  else
    printf '%s\n' "$name"
    "$temporary/check" < "$output/$name.samples"
  fi
done
