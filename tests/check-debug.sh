#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
blast_link_settings
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-debug.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_NO_CACHE=1 BLAST_MEMORY_AUDIT=1 BLAST_DIAGNOSTICS=text
case "${1:-}" in
  ''|--lldb|--gdb) ;;
  *) printf '%s\n' 'Use check-debug.sh [--lldb|--gdb].' >&2; exit 2 ;;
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
./blast test compiler/src/codegen/scopes.blast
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

cat > "$folder/values.blast" <<'BLAST'
func weigh(count: int, ratio: float, active: bool, mut amount: int): int
  const extra = count + 7

  amount += extra

  if active && ratio > 1.0f
    return amount * 3
  end

  return count
end

let total = 9

print(weigh(-3, 1.25f, true, mut total))
print(total)
print(weigh(4294967297, -2.5f, false, mut total))
print(total)
BLAST

./blast build --debug "$folder/values.blast" -o "$work/values" > /dev/null
./blast build "$folder/values.blast" -o "$work/plain" > /dev/null
for exe in values plain; do
  "$work/$exe" > "$work/output"
  printf '%s\n' 39 13 4294967297 4294967317 | cmp - "$work/output"
done

if [ "$os" = linux ]; then
  readelf --debug-dump=info "$work/values" > "$work/types"
  readelf --debug-dump=loc "$work/values" > "$work/locations"
else
  dwarfdump --verify "$work/values.dSYM" > "$work/verified"
  dwarfdump --debug-info "$work/values.dSYM" > "$work/types"
  dwarfdump --debug-loc "$work/values.dSYM" > "$work/locations"
fi
grep -Fq 'DW_TAG_formal_parameter' "$work/types"
grep -Fq 'DW_ATE_boolean' "$work/types" || grep -Fq '(boolean)' "$work/types"
grep -Fq 'DW_OP_deref' "$work/locations"
case "$blast_host" in
  *arm64|*aarch64) grep -Fq 'DW_OP_breg29' "$work/locations" ;;
  *x86_64) grep -Fq 'DW_OP_breg6' "$work/locations" ;;
  *) exit 1 ;;
esac

./blast build --debug tests/runtime/debug-scopes.blast -o "$work/scopes" > /dev/null
"$work/scopes" > "$work/output"
printf '%s\n' 47 212 103 4 10 22 | cmp - "$work/output"
if [ "$os" = linux ]; then
  readelf --debug-dump=info "$work/scopes" > "$work/scopes.info"
else
  dwarfdump --verify "$work/scopes.dSYM" > "$work/verified"
  dwarfdump --debug-info "$work/scopes.dSYM" > "$work/scopes.info"
fi
grep -Fq 'DW_TAG_lexical_block' "$work/scopes.info"
grep -Fq 'DW_TAG_variable' "$work/scopes.info"

./blast build --debug tests/runtime/debug-failure.blast -o "$work/failure" > /dev/null
"$work/failure" > "$work/output"
printf '%s\n' 53 | cmp - "$work/output"
if [ "$os" = linux ]; then
  readelf --debug-dump=info "$work/failure" > "$work/failure.info"
else
  dwarfdump --verify "$work/failure.dSYM" > "$work/verified"
  dwarfdump --debug-info "$work/failure.dSYM" > "$work/failure.info"
fi
grep -Fq 'DW_AT_ranges' "$work/failure.info"

./blast build --debug tests/runtime/debug-buffers.blast -o "$work/buffers" > /dev/null
"$work/buffers" > "$work/output"
printf '%s\n' 17 15 '[7,-2,3,3]' | cmp - "$work/output"
if [ "$os" = linux ]; then
  readelf --debug-dump=info "$work/buffers" > "$work/buffers.info"
  readelf --debug-dump=loc "$work/buffers" > "$work/buffers.loc"
else
  dwarfdump --verify "$work/buffers.dSYM" > "$work/verified"
  dwarfdump --debug-info "$work/buffers.dSYM" > "$work/buffers.info"
  dwarfdump --debug-loc "$work/buffers.dSYM" > "$work/buffers.loc"
fi
grep -Fq 'DW_TAG_member' "$work/buffers.info"
grep -Fq 'DW_OP_piece' "$work/buffers.loc"
grep -Fq 'DW_OP_stack_value' "$work/buffers.loc"

printf '%s\n' 'Debug line tables, arguments, locals and normal success and failure paths passed.'
if [ -z "${1:-}" ]; then exit 0; fi

if ! command -v "${1#--}" > /dev/null; then
  printf '%s\n' "Install ${1#--} to run this debugger session." >&2
  exit 2
fi

ulimit -c 0
if [ "$1" = --gdb ]; then
  gdb -nx -batch -iex 'set auto-load off' -iex 'set debuginfod enabled off' \
    -ex 'break values.blast:2' -ex 'break values.blast:6' -ex run -ex 'info args' \
    -ex continue -ex 'info args' -ex continue -ex 'info args' \
    -ex continue -ex 'info args' -ex continue "$work/values" > "$work/args" 2>&1
  grep -Fq 'exited normally' "$work/args"
else
  lldb --no-lldbinit -b -o 'breakpoint set -f values.blast -l 2' \
    -o 'breakpoint set -f values.blast -l 6' -o run -o 'frame variable' \
    -o continue -o 'frame variable' -o continue -o 'frame variable' \
    -o continue -o 'frame variable' -o continue "$work/values" > "$work/args" 2>&1
  grep -Fq 'exited with status = 0 ' "$work/args"
fi

# Compare the debugger's actual values at each stop. The mutable argument
# follows the caller's slot through both updates, including a 64-bit value.
sed -E 's/^\([^)]*\) //' "$work/args" | grep -E '^(count|ratio|active|amount) = ' > "$work/read"
cat <<'EXPECTED' | cmp - "$work/read"
count = -3
ratio = 1.25
active = true
amount = 9
count = -3
ratio = 1.25
active = true
amount = 13
count = 4294967297
ratio = -2.5
active = false
amount = 13
count = 4294967297
ratio = -2.5
active = false
amount = 4294967317
EXPECTED
printf '%s\n' 'The debugger followed both updates and preserved all scalar arguments.'
./blast tests/oracles/debug.blast "$1" > "$work/stops"
if [ "$1" = --gdb ]; then
  gdb -nx -batch -iex 'set auto-load off' -iex 'set debuginfod enabled off' \
    -x "$work/stops" "$work/scopes" > "$work/locals" 2>&1
  grep -Fq 'exited normally' "$work/locals"
else
  lldb --no-lldbinit -b -s "$work/stops" "$work/scopes" > "$work/locals" 2>&1
  grep -Fq 'exited with status = 0 ' "$work/locals"
fi
./blast tests/oracles/debug.blast < "$work/locals"

# Check the same two failing expressions on both native backends. Each
# error handler runs at the end of the function, outside the fast path.
for index in 9 2; do
  if [ "$1" = --gdb ]; then
    gdb -nx -batch -iex 'set auto-load off' -iex 'set debuginfod enabled off' \
      -ex 'break bl_error' -ex "run $index" -ex up -ex 'info locals' \
      -ex continue "$work/failure" > "$work/faults" 2>&1
    grep -Fq 'exited with code 01' "$work/faults"
  else
    lldb --no-lldbinit -b -o 'breakpoint set -n bl_error' -o "run $index" \
      -o up -o 'frame variable --no-args' -o continue "$work/failure" > "$work/faults" 2>&1
    grep -Fq 'exited with status = 1 ' "$work/faults"
  fi

  grep -Fq 'BLAST_INDEX' "$work/faults"
  grep -Fq 'anchor = 3' "$work/faults"
  sed -nE 's/^(\([^)]*\) )?(anchor|chosen|saved|result) = .*/\2/p' "$work/faults" | sort > "$work/names"
  if [ "$index" = 9 ]; then
    printf '%s\n' anchor | cmp - "$work/names"
  else
    grep -Fq 'chosen = 40' "$work/faults"
    printf '%s\n' anchor chosen saved | cmp - "$work/names"
  fi
done
printf '%s\n' 'Each error path showed just the locals initialized before the failed check.'

# Inspect both sides of a copy-on-write update and the bytes beyond an
# embedded zero. Only read elements known to exist at that stop.
./blast tests/oracles/debug.blast "$1" buffers > "$work/stops"
if [ "$1" = --gdb ]; then
  gdb -nx -batch -iex 'set auto-load off' -iex 'set debuginfod enabled off' \
    -x "$work/stops" "$work/buffers" > "$work/fields" 2>&1
  grep -Fq 'exited normally' "$work/fields"
  sed -n 's/^\$[1-9][0-9]* = //p' "$work/fields" > "$work/numbers"
else
  lldb --no-lldbinit -b -s "$work/stops" "$work/buffers" > "$work/fields" 2>&1
  grep -Fq 'exited with status = 0 ' "$work/fields"
  sed -nE 's/^\([^)]+\) [a-z]+\.[^ ]+ = //p' "$work/fields" > "$work/numbers"
fi

printf '%s\n' 10 3 255 -2 -4.5 \
  3 3 2 -2 10 255 -4.5 \
  7 0 0 116 119 111 \
  7 111 3 0 0 \
  4 100 4 3 3 | cmp - "$work/numbers"
printf '%s\n' 'The debugger read all 28 lengths and elements across both calls.'
if [ "$1" = --gdb ]; then exit 0; fi

session() {
  binary=$1
  shift
  lldb --no-lldbinit -b "$@" "$work/$binary" > "$work/log" 2>&1 || {
    cat "$work/log" >&2
    exit 1
  }
  awk '
    /frame #0: .*tile\(width=0\) at frame.blast:2/ && n == 0 { n++ }
    /frame #0: .*tile\(width=0\) at frame.blast:3/ && n == 1 { n++ }
    /frame #0: .*tile\(width=0\) at frame.blast:5/ && n == 2 { n++ }
    /frame #[1-9][0-9]*: .*tile\(width=0\) at frame.blast:5/ && n == 3 { n++ }
    /frame #[1-9][0-9]*: .*render\(width=0\) at frame.blast:9/ && n == 4 { n++ }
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
cc "$work/unit.o" "$work/core.o" $blast_link -o "$work/fault"
if [ "$os" != linux ]; then dsymutil --verify "$work/fault"; fi
session fault -o 'breakpoint set -f frame.blast -l 2' -o 'run 0' -o next -o next \
  -o continue -k 'thread backtrace' -k 'process kill' \
  -o 'thread backtrace' -o 'process kill'
grep -Fq 'stop reason = signal SIGABRT' "$work/log"
printf '%s\n' 'LLDB stepped through two files and recovered the Blast frames for both BLAST_ZERO and a controlled SIGABRT.'
