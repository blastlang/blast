#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-debug.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_NO_CACHE=1 BLAST_MEMORY_AUDIT=1 BLAST_DIAGNOSTICS=text
case "${1:-}" in
  ''|--lldb) ;;
  *) printf '%s\n' 'Use check-debug.sh [--lldb].' >&2; exit 2 ;;
esac

folder="$work/steps 🚀"
mkdir "$folder"
cat > "$folder/main.blast" <<'BLAST'
import "./frame" { render }

const width = int(args.first ?? "4")

print(render(width))
BLAST
cat > "$folder/frame.blast" <<'BLAST'
func tile(width: int): int
  const count = width + 6
  const pixels = count * 7

  return pixels % width
end

export func render(width: int): int
  return tile(width)
end
BLAST
source="$folder/main.blast"
./blast test compiler/src/codegen/dwarf.blast
./blast build --debug --json "$source" -o "$work/app" > "$work/build"
grep -Fq '"ok":true,"stage":"build"' "$work/build"
./blast build "$source" -o "$work/release" > /dev/null
./blast build --emit asm "$source" -o "$work/release.s" > /dev/null
grep -Fq '__leaf' "$work/release.s"
test ! -e "$work/release.dSYM"
if LC_ALL=C grep -aFq "$folder" "$work/release"; then
  printf '%s\n' 'An ordinary build recorded the absolute source path.' >&2
  exit 1
fi

for exe in app release; do
  "$work/$exe" 4 > "$work/result" 2> "$work/error"
  test "$(cat "$work/result")" = 2 && test ! -s "$work/error" || exit 1
done

# The release build reconstructs the original call at each failing
# operation. The debug build keeps the real call and its line table.
check_trace() {
  for exe in app release; do
    result=0
    "$work/$exe" "$1" > "$work/result" 2> "$work/$exe.error" || result=$?
    test "$result" = 1 && test ! -s "$work/result" || exit 1
    grep -Fq "$2" "$work/$exe.error"
    grep -Fq "In tile at frame.blast:$3" "$work/$exe.error"
    grep -Fq 'Called by render at frame.blast:9:10' "$work/$exe.error"
    grep -Fq 'Called by <script> at main.blast:5:7' "$work/$exe.error"
  done
  cmp "$work/app.error" "$work/release.error"
}
check_trace 9223372036854775807 BLAST_OVERFLOW 2:23
check_trace 1317624576693539401 BLAST_OVERFLOW 3:24
check_trace 0 BLAST_ZERO 5:17

reject() {
  result=0
  ./blast "$@" > "$work/out" 2> "$work/error" </dev/null || result=$?
  test "$result" = 2 && test ! -s "$work/out" && test -s "$work/error" || exit 1
  test ! -e "$work/bad"
}
reject run --debug "$source"
reject build --debug --emit obj "$source" -o "$work/bad"
reject build --debug --profile bounded "$source" -o "$work/bad"
reject build --debug - -o "$work/bad"
if [ "$os" = linux ]; then
  readelf --debug-dump=decodedline "$work/app" > "$work/lines"
  grep -Eq 'frame\.blast[[:space:]]+5[[:space:]]+0x' "$work/lines"
  grep -Eq 'main\.blast[[:space:]]+5[[:space:]]+0x' "$work/lines"
else
  dwarfdump --verify "$work/app.dSYM" > "$work/verified"
  dwarfdump --debug-line "$work/app.dSYM" > "$work/lines"
  grep -Fq '/frame.blast"' "$work/lines"
  grep -Fq '/main.blast"' "$work/lines"
  grep -Eq '^0x[^ ]+ +5 +0 +1 ' "$work/lines"
  grep -Eq '^0x[^ ]+ +5 +0 +2 ' "$work/lines"
  mkdir "$work/bad.dSYM"
  printf 'preserve' > "$work/bad.dSYM/marker"
  reject build --debug "$source" -o "$work/bad"
  grep -Fq 'existing debug bundle' "$work/error"
  test "$(cat "$work/bad.dSYM/marker")" = preserve
fi

printf '%s\n' 'Debug line tables and normal success and failure paths passed.'
if [ "${1:-}" != --lldb ]; then exit 0; fi
if ! command -v lldb >/dev/null; then
  printf '%s\n' 'LLDB is required for the debugger session.' >&2
  exit 2
fi
ulimit -c 0
session() {
  binary=$1
  shift
  lldb --no-lldbinit -b "$@" "$work/$binary" > "$work/log" 2>&1 || {
    cat "$work/log" >&2
    exit 1
  }
  awk '
    /frame #0: .*tile at frame.blast:2/ && n == 0 { n++ }
    /frame #0: .*tile at frame.blast:3/ && n == 1 { n++ }
    /frame #0: .*tile at frame.blast:5/ && n == 2 { n++ }
    /frame #[1-9][0-9]*: .*tile at frame.blast:5/ && n == 3 { n++ }
    /frame #[1-9][0-9]*: .*render at frame.blast:9/ && n == 4 { n++ }
    /frame #[1-9][0-9]*: .*<script> at main.blast:5/ && n == 5 { n++ }
    END { exit n != 6 }
  ' "$work/log" || { cat "$work/log" >&2; exit 1; }
  grep -Fq 'BLAST_ZERO' "$work/log"
}

session app -o 'breakpoint set -f frame.blast -l 9' -o 'breakpoint set -n bl_error' \
  -o 'run 0' -o step -o next -o next \
  -o continue -o 'thread backtrace' -o continue
grep -Fq 'stop reason = step in' "$work/log"
grep -Fq 'exited with status = 1 ' "$work/log"

# In a disposable copy of the generated core, stop after printing
# the diagnostic. Replace only the final exit of bl_fatal and require
# a match so a moved call cannot silently disable this check.
compiler=$(blast_require_compiler "$PWD")
BLAST_LIBRARY="$PWD/library" "$compiler" --driver build info "$work/unit" "$source" "" no no debug "$blast_host"
"$compiler" --core library/core.blast "$work/core" asm "$blast_host" > "$work/core.s"
awk '
  /^_?bl_fatal:$/ { fatal=1 }
  /^\.globl / { fatal=0 }
  fatal && /[[:space:]]_?_Exit(@PLT)?$/ { sub(/_Exit/, "abort"); changed++ }
  { print }
  END { exit changed != 1 }
' "$work/core.s" > "$work/stop.s"
cc -x assembler -c "$work/stop.s" -o "$work/core.o"
cc -std=c11 -O2 -fno-strict-aliasing library/native/runtime.c "$work/unit.o" "$work/core.o" $blast_link -o "$work/fault"
if [ "$os" != linux ]; then dsymutil --verify "$work/fault"; fi
session fault -o 'breakpoint set -f frame.blast -l 2' -o 'run 0' -o next -o next \
  -o continue -k 'thread backtrace' -k 'process kill' \
  -o 'thread backtrace' -o 'process kill'
grep -Fq 'stop reason = signal SIGABRT' "$work/log"
printf '%s\n' 'LLDB stepped through two files and recovered the Blast frames for both BLAST_ZERO and a controlled SIGABRT.'
