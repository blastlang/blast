#!/bin/sh
set -eu
umask 077
base=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
if [ "${1:-}" = kernels ]; then
  shift
  exec /bin/sh "$base/bench/kernels.sh" "$@"
fi
suite=
sweep=
style=text
policy=measure
seed=
repeat=
selected=
maximum=0
raw=no
usage() {
  printf '%s\n' 'Use blast bench kernels [--json] [--record NEW_DIR | --compare NEW_DIR].' >&2
  printf '%s\n' 'Use blast bench files [--json], blast bench text [--json], blast bench replay [--json], blast bench frames [--json], blast bench ordering [--json], blast bench tables [--json], blast bench storage [--json], blast bench calls [--json], blast bench exact [--json], blast bench floats [--json], blast bench streams [--json], blast bench imports [--json], blast bench sets [--json], blast bench json [--json], blast bench optionals [--json], blast bench records [--json], blast bench slices [--json], blast bench choices [--json], blast bench counts [--json], blast bench sums [--json], blast bench matrices [--json], blast bench signal [--json], blast bench quantiles [--json], blast bench expressions [--json], blast bench pixels [--json] or blast bench telemetry [--seed 1..2147483646] [--repeat 1..1024] [--row 0..8191] [--json] [--raw] [--enforce] [--max-ns N]. Use --sweep NEW_DIR in place of --seed, --repeat, --row and --raw for a full telemetry run.' >&2
  exit 2
}
while [ "$#" -gt 0 ]; do
  case "$1" in
    files|text|replay|frames|ordering|tables|storage|calls|exact|floats|streams|imports|sets|json|optionals|records|slices|choices|counts|sums|matrices|signal|quantiles|expressions|pixels|telemetry) [ -z "$suite" ] || usage; suite=$1 ;;
    --json) style=json ;;
    --enforce) policy=enforce ;;
    --raw) raw=yes ;;
    --sweep)
      [ "$#" -ge 2 ] && [ -z "$sweep" ] || usage
      case "$2" in ''|-*) usage ;; /*) sweep=$2 ;; *) sweep=$PWD/$2 ;; esac
      shift ;;
    --row)
      [ "$#" -ge 2 ] && [ -z "$selected" ] || usage
      case "$2" in ''|*[!0-9]*|0?*) usage ;; esac
      [ "${#2}" -le 4 ] && [ "$2" -lt 8192 ] || usage
      selected=$2
      shift ;;
    --repeat)
      [ "$#" -ge 2 ] && [ -z "$repeat" ] || usage
      case "$2" in ''|*[!0-9]*|0*) usage ;; esac
      [ "${#2}" -le 4 ] && [ "$2" -le 1024 ] || usage
      repeat=$2
      shift ;;
    --max-ns)
      [ "$#" -ge 2 ] && [ "$maximum" = 0 ] || usage
      case "$2" in ''|*[!0-9]*|0*) usage ;; esac
      [ "${#2}" -le 9 ] || usage
      maximum=$2
      shift ;;
    --seed)
      [ -z "$seed" ] || usage
      [ "$#" -ge 2 ] || usage
      case "$2" in ''|*[!0-9]*|0*) usage ;; esac
      [ "${#2}" -le 10 ] && [ "$2" -le 2147483646 ] || usage
      seed=$2
      shift ;;
    *) usage ;;
  esac
  shift
done
[ -n "$suite" ] || usage
if [ "$suite" != telemetry ] && { [ "$policy" = enforce ] || [ -n "$seed" ] || [ -n "$repeat" ] || [ -n "$selected" ] || [ "$maximum" != 0 ] || [ "$raw" = yes ]; }; then usage; fi
if [ "$raw" = yes ] && [ "$style" != json ]; then usage; fi
if [ -n "$sweep" ]; then
  if [ "$suite" != telemetry ] || [ -n "$seed" ] || [ -n "$repeat" ] || [ -n "$selected" ] || [ "$raw" = yes ]; then usage; fi
  if [ -e "$sweep" ] || [ -L "$sweep" ]; then
    printf '%s\n' 'Choose a fresh directory for the timing reports.' >&2
    exit 2
  fi
fi
seed=${seed:-76329}
repeat=${repeat:-1}
selected=${selected:--1}
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-bench.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
"$base/blast" build --json "$base/bench/$suite.blast" -o "$work/measure" > "$work/build.json"
measure() {
  index=1
  result=0
  while [ "$index" -le "$repeat" ]; do
    rc=0
    (cd "$work" && ./measure "$seed" "$style" "$policy" "$maximum" "$raw" "$index" "$selected") || rc=$?
    if [ "$rc" -gt "$result" ]; then result=$rc; fi
    index=$((index + 1))
  done
  return "$result"
}
if [ "$suite" = files ]; then
  mkdir "$work/corpus"
  (cd "$work" && ./measure --private-fixtures "$style" "$(uname -sm)")
elif [ "$suite" != telemetry ]; then
  . "$base/bootstrap/platform.sh"
  compiler_digest=$(blast_digest < "$(blast_compiler_path "$base")")
  host=$(uname -smr)
  if [ "$(uname -s)" = Darwin ]; then host="$host $(/usr/sbin/sysctl -n machdep.cpu.brand_string)"; fi
  if [ "$suite" = streams ] || [ "$suite" = imports ]; then
    (cd "$work" && ./measure "$style" "$host" "Blast $compiler_digest" --private-fixtures)
  else
    "$work/measure" "$style" "$host" "Blast $compiler_digest"
  fi
elif [ -n "$sweep" ]; then
  . "$base/bootstrap/platform.sh"
  "$base/blast" build "$base/bench/sweep.blast" -o "$work/review" > /dev/null
  seeds=$("$work/review")
  mkdir "$sweep"
  cp "$work/build.json" "$sweep/build.json"
  compiler_digest=$(blast_digest < "$(blast_compiler_path "$base")")
  benchmark_digest=$(blast_digest < "$work/measure")
  {
    uname -smr
    if [ "$(uname -s)" = Darwin ]; then /usr/sbin/sysctl -n machdep.cpu.brand_string; fi
    cc --version | head -1
    printf 'options Blast native objects, system linker\nmax-ns %s\npolicy %s\n' "$maximum" "$policy"
    printf 'compiler %s\n' "$compiler_digest"
    printf 'benchmark %s\n' "$benchmark_digest"
  } > "$sweep/machine"
  requested=$style
  style=json
  raw=yes
  repeat=16
  sweep_result=0
  for seed in $seeds; do
    outcome=0
    measure > "$sweep/$seed.jsonl" 2> "$sweep/$seed.stderr" || outcome=$?
    printf '%s %s\n' "$seed" "$outcome" >> "$sweep/results.txt"
    if [ "$outcome" -gt "$sweep_result" ]; then sweep_result=$outcome; fi
  done
  "$work/review" "$sweep" "$maximum" "$policy" "$sweep/summary.json" "$requested"
  exit "$sweep_result"
else
  measure
fi
