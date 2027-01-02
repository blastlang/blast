#!/bin/sh
set -eu
umask 077
export BLAST_NO_CACHE=1 BLAST_MEMORY_AUDIT=1
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
blast_link_settings
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-codegen.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

./blast test compiler/src/ir/simplify.blast
./blast test --mutate=entry --json compiler/src/codegen/error_kinds.blast > "$work/kinds.json"
for name in 'forwarded?' 'handler?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/kinds.json"
  done
done
./blast build --emit asm examples/hello.blast -o "$work/hello.s" >/dev/null
for symbol in bl_start bl_print bl_error bl_describe_error bl_finish bl_account_growth; do
  grep -Eq "^_?${symbol}:" "$work/hello.s"
done
if grep -Eq '^_?(rt_sin|rt_readBytes|bl_serve_worker|bl_run_together|bl_stop_workers|bl_process_capture):|posix_spawn|pthread_' "$work/hello.s"; then
  printf '%s\n' 'Unused math, file, process or worker code in the greeting.' >&2
  exit 1
fi

./blast build --emit c examples/hello.blast -o "$work/hello.c" >/dev/null
if grep -Eq 'openssl/|CommonCrypto/|rt_sha256|rt_readBytes|bl_serve_worker|posix_spawn' "$work/hello.c"; then
  printf '%s\n' 'Unused header or runtime routine in the portable greeting.' >&2
  exit 1
fi
cc -std=c11 -O2 -fno-strict-aliasing "$work/hello.c" -o "$work/plain-greeting"
"$work/plain-greeting" > "$work/portable-output"
printf 'Hello, World!\n' | cmp - "$work/portable-output"
./blast build --emit c tests/runtime/paths.blast -o "$work/paths.c" >/dev/null
grep -Fq '#include <openssl/sha.h>' "$work/paths.c"
grep -Fq '#include <CommonCrypto/CommonDigest.h>' "$work/paths.c"
./blast build --emit c tests/runtime/process.blast -o "$work/process.c" >/dev/null
grep -Fq 'sizeof(posix_spawnattr_t)' "$work/process.c"
grep -Fq 'offsetof(struct rusage, ru_maxrss)' "$work/process.c"

BLAST_MEMORY_AUDIT=0 ./blast build --emit asm examples/hello.blast -o "$work/plain.s" >/dev/null
for file in "$work/hello.s" "$work/plain.s"; do
  if grep -Eq '^_?(bl_runtime_flags|bl_begin_tests):' "$file"; then exit 1; fi
done
if grep -Eq '^_?bl_account_growth:' "$work/plain.s"; then exit 1; fi
grep -Eq '^_?bl_unreleased:' "$work/plain.s"

# Inlining and instruction selection leave no caller for these helpers.
# Another object may explicitly request the same entry more than once.
if grep -Eq '^_?bl_(data|len|get|put|at|utf8_error|utf8_block):' "$work/hello.s"; then
  printf '%s\n' 'Unreferenced runtime helper in the greeting.' >&2
  exit 1
fi
compiler=$(blast_require_compiler "$PWD")
printf '%s\n' bl_data bl_data bl_get bl_put bl_len bl_at @error:11 > "$work/requested"
BLAST_LIBRARY="$PWD/library" "$compiler" --core library/core.blast "$work/helpers" asm "$blast_host" \
  "--needs=$work/requested" > "$work/helpers.s"
for symbol in bl_data bl_get bl_put bl_len bl_at; do
  test "$(grep -Ec "^_?${symbol}:" "$work/helpers.s")" = 1
done

# A greeting checks its arguments and call depth. File, clock and table
# diagnostics belong to programs that can actually raise those errors.
./blast build examples/hello.blast -o "$work/greeting" >/dev/null
for code in BLAST_DEPTH BLAST_UNICODE BLAST_RUNTIME; do
  LC_ALL=C grep -aFq "$code" "$work/greeting"
done
if LC_ALL=C grep -aEq 'BLAST_CLOCK|BLAST_FILE_KEY|BLAST_DUPLICATE_KEY' "$work/greeting"; then
  printf '%s\n' 'Unused error descriptions in the greeting.' >&2
  exit 1
fi

./blast build --emit asm tests/runtime/process.blast -o "$work/process.s" >/dev/null
./blast build --emit asm tests/runtime/process-child.blast -o "$work/env.s" >/dev/null
if grep -q posix_spawn "$work/env.s"; then
  printf '%s\n' 'Reading an environment variable pulled in process creation.' >&2
  exit 1
fi
grep -Eq '^_?bl_process_capture:' "$work/process.s"
grep -Eq '[[:space:]]_?posix_spawn([@[:space:]]|$)' "$work/process.s"
grep -Eq '[[:space:]]_?wait4([@[:space:]]|$)' "$work/process.s"
case "$(uname -s)" in
  Darwin) grep -Eq '[[:space:]]_proc_pid_rusage([[:space:]]|$)' "$work/process.s" ;;
  Linux) if grep -q proc_pid_rusage "$work/process.s"; then exit 1; fi ;;
esac
if grep -Eq '[[:space:]]_?(posix_spawnp|popen|system|execvp)([@[:space:]]|$)' "$work/process.s"; then
  printf '%s\n' 'Unexpected shell or PATH lookup in process capture.' >&2
  exit 1
fi
./blast build --emit asm examples/async.blast -o "$work/workers.s" >/dev/null
for symbol in rt_readBytes bl_serve_worker bl_run_together bl_start_workers bl_stop_workers; do
  grep -Eq "^_?${symbol}:" "$work/workers.s"
done
grep -q pthread_getspecific "$work/workers.s"
grep -q pthread_create "$work/workers.s"

# The test program needs a different runtime from the script in this file.
cat > "$work/two-entries.blast" <<'BLAST'
import "std:math" { sin }

print("Ready")

test "test-only math" do
  expect(sin(0f)).toEqual(0f)
end
BLAST
./blast verify "$work/two-entries.blast"

./blast test --mutate --json compiler/src/codegen/allocation_tests.blast > "$work/flow.json"
for name in 'dominates?' 'initialized?' checkArguments identifier immediate canonical intrinsic wordTransform 'usesAddress?' indexedWrite dynamicWrite 'checkedWrite?' 'sameElement?' fuses 'branchOnly?' 'literalBranch?' 'carriesProduct?' 'straight?' pairable accumulator direct scalar 'checkedRead?' 'readsBuffer?' 'keepsResult?' 'readsLength?' 'enters?' 'localWriter?' 'readsNumber?' 'standardEntry?' 'privateFrame?' 'wordTest?' 'zeroTestsOnly?' 'singleReservation?' 'variadicSystem?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/flow.json"
  done
done
for name in 'productLoop?' 'remainderLoop?' 'wordArithmetic?' 'shiftedOperand?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/flow.json"
  done
done
./blast test --mutate --json compiler/src/ir/platform_tests.blast > "$work/platform.json"
for name in 'rawEntry?' 'checkedEntry?' 'borrowsFrame?' 'platformMath?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/platform.json"
  done
done
./blast test --mutate --json compiler/src/codegen/system_tests.blast > "$work/system.json"
for name in 'systemCall?' 'returnsInt?' 'childCall?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/system.json"
  done
done
printf '%s\n' 'IR control flow, runtime entries, system calls, inlining, loop constants and register allocation passed assertion-based mutation checks.'
./blast test compiler/src/codegen/windows_tests.blast
./blast test compiler/src/codegen/portable_tests.blast
example=tests/compiler/registers.blast
./blast test "$example"
./blast "$example" > "$work/registers"
printf '%s\n' 170 173 171 | cmp - "$work/registers"
./blast build --emit asm "$example" -o "$work/registers.s" > /dev/null
cc -x assembler -c "$work/registers.s" -o "$work/registers.o"
cc "$work/registers.o" $blast_link -o "$work/assembled-registers"
"$work/assembled-registers" | cmp - "$work/registers"

./blast test tests/compiler/call-pressure.blast
./blast build tests/compiler/call-pressure.blast -o "$work/pressure" > /dev/null
"$work/pressure" > "$work/generated.blast"
"$work/pressure" expected > "$work/weights"
test "$(wc -l < "$work/weights")" -eq 9650
./blast "$work/generated.blast" > "$work/actual"
cmp "$work/weights" "$work/actual"
./blast build --emit asm "$work/generated.blast" -o "$work/generated.s" > /dev/null
cc -x assembler -c "$work/generated.s" -o "$work/generated.o"
cc "$work/generated.o" $blast_link -o "$work/assembled-calls"
"$work/assembled-calls" > "$work/actual"
cmp "$work/weights" "$work/actual"
./blast build --emit c "$work/generated.blast" -o "$work/generated.c" > /dev/null
cc -std=c11 -O2 -fno-strict-aliasing "$work/generated.c" $blast_link -o "$work/portable-calls"
"$work/portable-calls" > "$work/actual"
cmp "$work/weights" "$work/actual"

example=tests/compiler/indexed-loops.blast
./blast test "$example"
./blast "$example" > "$work/indexed-loops"
printf '%s\n' 2 255 BLAST_INDEX@18 BLAST_INDEX@20 | cmp - "$work/indexed-loops"
./blast build --emit asm "$example" -o "$work/indexed-loops.s" > /dev/null
test "$(grep -Ec 'blast_f[0-9]+___view[0-9]+:$' "$work/indexed-loops.s")" -ge 3
cc -x assembler -c "$work/indexed-loops.s" -o "$work/indexed-loops.o"
cc "$work/indexed-loops.o" $blast_link -o "$work/assembled-indexed"
"$work/assembled-indexed" | cmp - "$work/indexed-loops"

example=tests/compiler/shared-ranges.blast
./blast "$example" > "$work/shared-ranges"
printf '%s\n' '{"start":9223372036854775806,"stop":9223372036854775807,"inclusive":true}' \
  '[1,2,3,4,5,6,7]' '[-2]' '-3..<-3' | cmp - "$work/shared-ranges"
./blast emit "$example" > "$work/shared-ranges.ir"
grep -Eq '^words user_const_[0-9_]+ \[9223372036854775806, 9223372036854775807, 1\]$' "$work/shared-ranges.ir"
if grep -Fq 'call rt_range(' "$work/shared-ranges.ir"; then
  printf '%s\n' 'Reading a named range still constructs an interval at runtime.' >&2
  exit 1
fi
./blast build --emit asm "$example" -o "$work/shared-ranges.s" > /dev/null
cc -x assembler -c "$work/shared-ranges.s" -o "$work/shared-ranges.o"
cc "$work/shared-ranges.o" $blast_link -o "$work/assembled-ranges"
"$work/assembled-ranges" | cmp - "$work/shared-ranges"

example=tests/compiler/constant-math.blast
./blast "$example" > "$work/constant-math"
printf '%s\n' 8191 '-2..<3' 5.75 '1/60 s' '300 m²' '[-5,0.125,1.5]' | cmp - "$work/constant-math"
./blast emit "$example" > "$work/constant-math.ir"
grep -Eq '^words user_const_[0-9_]+ \[1, 60\]$' "$work/constant-math.ir"
grep -Eq '^words user_const_[0-9_]+ \[300, 1\]$' "$work/constant-math.ir"
if grep -Eq 'call bl_(exact|add|mul|rem|sub|float_op|measure|fraction)\(' "$work/constant-math.ir"; then
  printf '%s\n' 'Reading a numeric constant still calculates its value at runtime.' >&2
  exit 1
fi
./blast build --emit asm "$example" -o "$work/constant-math.s" > /dev/null
cc -x assembler -c "$work/constant-math.s" -o "$work/constant-math.o"
cc "$work/constant-math.o" $blast_link -o "$work/assembled-constant-math"
"$work/assembled-constant-math" | cmp - "$work/constant-math"

./blast build tests/oracles/record-defaults.blast -o "$work/levels" >/dev/null
"$work/levels" limit > "$work/levels.blast"
"$work/levels" over > "$work/too-deep.blast"
./blast "$work/levels.blast" > "$work/leaf"
printf '%s\n' 73 leaf | cmp - "$work/leaf"
./blast emit "$work/levels.blast" > "$work/levels.ir"
test "$(grep -Ec '^record user_(const|field)_' "$work/levels.ir")" = 65
./blast build --emit asm "$work/levels.blast" -o "$work/levels.s" >/dev/null
cc -x assembler -c "$work/levels.s" -o "$work/levels.o"
cc "$work/levels.o" $blast_link -o "$work/assembled-levels"
"$work/assembled-levels" | cmp - "$work/leaf"
result=0
./blast check "$work/too-deep.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
grep -Fq 'BLAST_LAYOUT · Record nesting exceeds 64 levels.' "$work/error"

example=tests/compiler/formula-defaults.blast
./blast "$example" > "$work/defaults"
printf '%s\n' '[[1,2],[3,4],[4096]]' '[[4],[9,2]]' '[[],[]]' '[[],[]]' \
  '1.017 s' '16..<4096' '-3' | cmp - "$work/defaults"
./blast emit "$example" > "$work/defaults.ir"
# Generic defaults share one empty buffer per ownership mode. Each
# outer list must point to the matching buffer in both positions.
for kind in words refs; do
  test "$(grep -Ec "^$kind [^ ]+ \[\]$" "$work/defaults.ir")" = 1
  grep -Fxq "$kind user_empty_$kind []" "$work/defaults.ir"
  grep -Eq "^refs [^ ]+ \[&user_empty_$kind, &user_empty_$kind\]$" "$work/defaults.ir"
done
./blast build --emit asm "$example" -o "$work/defaults.s" > /dev/null
cc -x assembler -c "$work/defaults.s" -o "$work/defaults.o"
cc "$work/defaults.o" $blast_link -o "$work/assembled-defaults"
"$work/assembled-defaults" | cmp - "$work/defaults"

example=tests/compiler/optional-constants.blast
./blast "$example" > "$work/optional-constants"
numbers='[-9223372036854775808,-1,0,null,9223372036854775807,5,null,4096,5]'
printf '%s\n' "$numbers" '[[null,true,false],[false,null,false]]' '[null,"","seed"]' \
  null "[null,[],[null,0],$numbers]" '[0,null,-0.25]' '[null,0,2.25]' 5 | cmp - "$work/optional-constants"
./blast emit "$example" > "$work/optional-constants.ir"
grep -Eq '^refs user_const_[0-9_]+ \[0, &user_const_' "$work/optional-constants.ir"
./blast build --emit asm "$example" -o "$work/optional-constants.s" > /dev/null
cc -x assembler -c "$work/optional-constants.s" -o "$work/optional-constants.o"
cc "$work/optional-constants.o" $blast_link -o "$work/assembled-optionals"
"$work/assembled-optionals" | cmp - "$work/optional-constants"

example=tests/compiler/list-bindings.blast
./blast "$example" > "$work/list-bindings"
printf '%s\n' other empty '2 count=0' BLAST_LENGTHitem0item1 20992 16 '[a+added]' \
  'BLAST_LENGTH list-bindings.blast 9' | cmp - "$work/list-bindings"
./blast build --emit asm "$example" -o "$work/list-bindings.s" > /dev/null
cc -x assembler -c "$work/list-bindings.s" -o "$work/list-bindings.o"
cc "$work/list-bindings.o" $blast_link -o "$work/assembled-bindings"
"$work/assembled-bindings" | cmp - "$work/list-bindings"

example=tests/compiler/list-patterns.blast
./blast "$example" > "$work/list-patterns"
printf '%s\n' 'absent empty a3z' '[2,3]' 'ab-c' | cmp - "$work/list-patterns"
./blast build --emit asm "$example" -o "$work/list-patterns.s" > /dev/null
cc -x assembler -c "$work/list-patterns.s" -o "$work/list-patterns.o"
cc "$work/list-patterns.o" $blast_link -o "$work/assembled-patterns"
"$work/assembled-patterns" | cmp - "$work/list-patterns"

example=tests/compiler/record-match.blast
./blast "$example" > "$work/record-match"
printf '%s\n' 'cache ready' '201 ready' waiting timeout offline | cmp - "$work/record-match"
./blast build --emit asm "$example" -o "$work/record-match.s" > /dev/null
cc -x assembler -c "$work/record-match.s" -o "$work/record-match.o"
cc "$work/record-match.o" $blast_link -o "$work/assembled-record-match"
"$work/assembled-record-match" | cmp - "$work/record-match"

example=tests/compiler/record-values.blast
./blast "$example" > "$work/record-values"
printf '%s\n' 'cache hello' '201 created' waiting offline true | cmp - "$work/record-values"
./blast build --emit asm "$example" -o "$work/record-values.s" > /dev/null
cc -x assembler -c "$work/record-values.s" -o "$work/record-values.o"
cc "$work/record-values.o" $blast_link -o "$work/assembled-record-values"
"$work/assembled-record-values" | cmp - "$work/record-values"

example=tests/compiler/case-values.blast
./blast "$example" > "$work/case-values"
printf '%s\n' created 'cache hello' missing offline false | cmp - "$work/case-values"
./blast build --emit asm "$example" -o "$work/case-values.s" > /dev/null
cc -x assembler -c "$work/case-values.s" -o "$work/case-values.o"
cc "$work/case-values.o" $blast_link -o "$work/assembled-case-values"
"$work/assembled-case-values" | cmp - "$work/case-values"

example=tests/compiler/list-literals.blast
./blast "$example" > "$work/list-literals"
printf '%s\n' v1.users a/b docs other offline 13 -1 -1 | cmp - "$work/list-literals"
./blast build --emit asm "$example" -o "$work/list-literals.s" > /dev/null
cc -x assembler -c "$work/list-literals.s" -o "$work/list-literals.o"
cc "$work/list-literals.o" $blast_link -o "$work/assembled-literals"
"$work/assembled-literals" | cmp - "$work/list-literals"

example=tests/compiler/list-spread.blast
./blast "$example" > "$work/list-spread"
printf '%s\n' 1 2 3 '[1,0,2,3]' '["new","core","fast","last"]' \
  '{"names":["red","blue","green","red","blue"]}' | cmp - "$work/list-spread"
./blast build --emit asm "$example" -o "$work/list-spread.s" > /dev/null
cc -x assembler -c "$work/list-spread.s" -o "$work/list-spread.o"
cc "$work/list-spread.o" $blast_link -o "$work/assembled-spread"
"$work/assembled-spread" | cmp - "$work/list-spread"

example=tests/compiler/flat-equality.blast
./blast "$example" > "$work/flat-equality"
printf '%s\n' false true 1 -1 true false 7 -1 | cmp - "$work/flat-equality"
./blast emit "$example" > "$work/flat-equality.ir"
grep -Fq 'call bl_same_key(' "$work/flat-equality.ir"
if grep -Fq 'call bl_equal(' "$work/flat-equality.ir"; then exit 1; fi
./blast build --emit asm "$example" -o "$work/flat-equality.s" > /dev/null
grep -Eq '__literal[^:]*:$' "$work/flat-equality.s"
cc -x assembler -c "$work/flat-equality.s" -o "$work/flat-equality.o"
cc "$work/flat-equality.o" $blast_link -o "$work/assembled-equality"
"$work/assembled-equality" | cmp - "$work/flat-equality"

./blast test --mutate --json compiler/src/codegen/for_sums_tests.blast > "$work/counts.json"
for name in 'reductionLoop?' 'isolated?' 'startsAtZero?' 'sumLoop?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/counts.json"
  done
done

example=tests/compiler/counts.blast
./blast test "$example"
./blast "$example" > "$work/counts"
printf '%s\n' '[6,10,7,11,4,13]' '[0,2,15,17,2,15]' '[14,17,0,3,3,14]' \
  '[13,14,3,4,1,16]' 13 1191 | cmp - "$work/counts"
./blast build --emit asm "$example" -o "$work/counts.s" > /dev/null
case "$(uname -m)" in
  arm64|aarch64)
    grep -Fq 'cmgt v0.2d, v5.2d, v0.2d' "$work/counts.s"
    grep -Fq 'cmeq v0.2d, v0.2d, v5.2d' "$work/counts.s" ;;
  x86_64)
    grep -Fq 'psrlq $63, %xmm5' "$work/counts.s"
    grep -Fq 'pcmpeqd %xmm0, %xmm3' "$work/counts.s" ;;
esac
cc -x assembler -c "$work/counts.s" -o "$work/counts.o"
cc "$work/counts.o" $blast_link -o "$work/assembled-counts"
"$work/assembled-counts" | cmp - "$work/counts"

./blast test compiler/src/codegen/updates_tests.blast
./blast test --mutate=entry --json compiler/src/codegen/updates.blast > "$work/scales.json"
for value in true false; do
  grep -Fq '"name":"simpleScale?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/scales.json"
done

example=tests/compiler/updates.blast
./blast test "$example"
./blast "$example" > "$work/updates"
printf '%s\n' 4290 17589 17823 '[1,745,769,913]' \
  'BLAST_OVERFLOW @5:17 0 1 9223372036854775807 0' \
  'BLAST_OVERFLOW @5:21 0 2 3074457345618258602 0' \
  'BLAST_OVERFLOW @7:11 0 1 9223372036854775807 0' | cmp - "$work/updates"
./blast build --emit asm "$example" -o "$work/updates.s" > /dev/null
case "$(uname -m)" in
  arm64|aarch64)
    grep -Fq 'shl v6.2d, v0.2d, #1' "$work/updates.s"
    grep -Fq 'sub v4.2d, v4.2d, v5.2d' "$work/updates.s"
    test "$(grep -c 'stp q3, q4, \[x0, #64\]' "$work/updates.s")" -eq 3 ;;
esac
cc -x assembler -c "$work/updates.s" -o "$work/updates.o"
cc "$work/updates.o" $blast_link -o "$work/assembled-updates"
"$work/assembled-updates" | cmp - "$work/updates"

example=tests/compiler/sums.blast
./blast test "$example"
./blast "$example" > "$work/sums"
printf '%s\n' 4206601 16 BLAST_OVERFLOW@10 BLAST_OVERFLOW@10 | cmp - "$work/sums"
./blast build --emit asm "$example" -o "$work/sums.s" > /dev/null
case "$(uname -m)" in
  arm64|aarch64)
    grep -Fq 'abs v0.2d, v0.2d' "$work/sums.s"
    grep -Fq 'umulh x16, x17, x2' "$work/sums.s" ;;
  x86_64)
    grep -Fq 'por %xmm0, %xmm8' "$work/sums.s"
    grep -Fq 'imulq %rcx, %rdx' "$work/sums.s" ;;
esac
cc -x assembler -c "$work/sums.s" -o "$work/sums.o"
cc "$work/sums.o" $blast_link -o "$work/assembled-sums"
"$work/assembled-sums" | cmp - "$work/sums"

./blast test tests/compiler/fraction-sums.blast

example=tests/compiler/eager-sums.blast
./blast test --mutate --json "$example" > "$work/eager-tests.json"
for value in true false; do
  grep -Fq '"name":"priced?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/eager-tests.json"
done
printf '%s\n' BLAST_OVERFLOW@7:30 -2 price.currency BLAST_OVERFLOW \
  '[-42,-39,3,-3,42,39]' > "$work/eager-expected"
./blast "$example" > "$work/eager"
cmp "$work/eager-expected" "$work/eager"
./blast build --emit asm "$example" -o "$work/eager.s" > /dev/null
case "$(uname -m)" in
  arm64|aarch64)
    grep -Fq 'and v0.16b, v0.16b, v7.16b' "$work/eager.s" ;;
  x86_64)
    grep -Fq 'pshufd $177, %xmm1, %xmm9' "$work/eager.s" ;;
esac
cc -x assembler -c "$work/eager.s" -o "$work/eager.o"
cc "$work/eager.o" $blast_link -o "$work/assembled-eager"
"$work/assembled-eager" > "$work/eager-asm"
cmp "$work/eager-expected" "$work/eager-asm"

example=tests/compiler/query-bounds.blast
./blast test "$example"
printf '%s\n' '[-9,2,27,7,6]' '[-10,1,15,4,6]' '[0,0,0,0,0]' BLAST_OVERFLOW@6:49 0 > "$work/bounds-expected"
./blast "$example" | cmp - "$work/bounds-expected"
./blast build --emit asm "$example" -o "$work/bounds.s" > /dev/null
case "$(uname -m)" in
  arm64|aarch64)
    test "$(grep -Fc 'and v0.16b, v0.16b, v7.16b' "$work/bounds.s")" -eq 3
    grep -Fq 'cmeq v0.2d, v0.2d, v5.2d' "$work/bounds.s" ;;
  x86_64)
    test "$(grep -Fc 'movq %rax, %xmm10' "$work/bounds.s")" -eq 3
    test "$(grep -Fc 'paddq %xmm0, %xmm4' "$work/bounds.s")" -eq 3
    grep -Fq 'pcmpeqd %xmm0, %xmm3' "$work/bounds.s" ;;
esac
cc -x assembler -c "$work/bounds.s" -o "$work/bounds.o"
cc "$work/bounds.o" $blast_link -o "$work/assembled-bounds"
"$work/assembled-bounds" | cmp - "$work/bounds-expected"
./blast build --emit c "$example" -o "$work/bounds.c" >/dev/null
cc -std=c11 -O2 -fno-strict-aliasing "$work/bounds.c" $blast_link -o "$work/portable-bounds"
"$work/portable-bounds" > "$work/observed"
cmp "$work/bounds-expected" "$work/observed"

example=tests/compiler/for-sums.blast
./blast test "$example"
./blast "$example" > "$work/for-sums"
printf '%s\n' 524800 11 BLAST_OVERFLOW@11 | cmp - "$work/for-sums"
./blast build --emit asm "$example" -o "$work/for-sums.s" > /dev/null
case "$(uname -m)" in
  arm64|aarch64)
    grep -Fq 'cmhi v7.2d, v27.2d, v7.2d' "$work/for-sums.s" ;;
  x86_64)
    grep -Fq 'pshufd $245, %xmm1, %xmm1' "$work/for-sums.s" ;;
esac
cc -x assembler -c "$work/for-sums.s" -o "$work/for-sums.o"
cc "$work/for-sums.o" $blast_link -o "$work/assembled-for-sums"
"$work/assembled-for-sums" | cmp - "$work/for-sums"

./blast test tests/compiler/choices.blast
./blast tests/compiler/choices.blast > "$work/observed"
printf '%s\n' '[0,1,-200,100]' '[false,true]' '[1.5,0.5]' | cmp - "$work/observed"
./blast emit tests/compiler/choices.blast > "$work/choices"
awk '
  /^func blast_f/ { inside=1; functions++ }
  /^end$/ { inside=0 }
  inside && $1=="branch" { branches++ }
  inside && $3=="select" { choices++ }
  inside && ($3=="eq" || $3=="ne" || $3=="sge") { tests++ }
  END { if (functions!=4 || branches || choices!=2 || tests!=2) exit 1 }
' "$work/choices" || { cat "$work/choices" >&2; exit 1; }

./blast test --mutate --json compiler/src/ir/choices_tests.blast > "$work/choices.json"
for name in candidate 'privateChoice?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/choices.json"
  done
done
./blast test tests/compiler/scalar-choices.blast
./blast test bench/choices.blast
./blast tests/compiler/scalar-choices.blast > "$work/observed"
printf '%s\n' '[41,88,-65,23]' '[0.5,1.5,0.125,1.75]' '[true,false]' | cmp - "$work/observed"
./blast emit tests/compiler/scalar-choices.blast > "$work/scalar-choices"
awk '
  /^func blast_f/ { inside=1; functions++ }
  /^end$/ { inside=0 }
  inside && ($1=="branch" || $1=="jump" || $1=="store" || $3=="load") { memoryOrBranch++ }
  inside && $3=="select" { choices++ }
  inside && $3=="eq" { inversions++ }
  END { if (functions!=5 || memoryOrBranch || choices!=4 || inversions!=1) exit 1 }
' "$work/scalar-choices" || { cat "$work/scalar-choices" >&2; exit 1; }

./blast test --mutate --json compiler/src/ir/appends_tests.blast > "$work/appends.json"
for value in true false; do
  grep -Fq '"name":"consumes?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/appends.json"
done
./blast test tests/compiler/appends.blast

./blast test --mutate --json compiler/src/ir/scalars_tests.blast > "$work/scalars.json"
for name in 'createsBox?' 'knownField?' 'permits?' 'Uses.needs?' 'guarded?' inspect; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/scalars.json"
  done
done
./blast test tests/compiler/scalars.blast
./blast test --mutate --json compiler/src/ir/projections_tests.blast > "$work/projections.json"
for value in true false; do
  grep -Fq '"name":"paired?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/projections.json"
done
./blast test tests/compiler/projections.blast
./blast tests/compiler/projections.blast > "$work/observed"
printf '%s\n' '3600' '14' 'BLAST_ZERO' '[0]' | cmp - "$work/observed"
./blast emit tests/compiler/projections.blast > "$work/fields"
grep -q 'call field_0_blast_f' "$work/fields"
grep -q 'call field_1_blast_f' "$work/fields"
./blast test tests/compiler/products.blast
./blast test tests/compiler/byte-arithmetic.blast

# Derive expected signed values independently of the byte readers.
example=tests/runtime/signed-reads.blast
printf '%s\n' '{"count":65536,"total":-32768}' > "$work/signed-expected"
./blast "$example" > "$work/signed-actual"
cmp "$work/signed-expected" "$work/signed-actual"
./blast build --emit asm "$example" -o "$work/signed.s" >/dev/null
if grep -Eq '^[[:space:]]*(callq?|bl)[[:space:]]+_?rt_i(8|16|32)' "$work/signed.s"; then
  printf '%s\n' 'Signed fields still call a runtime reader.' >&2
  exit 1
fi
cc -x assembler -c "$work/signed.s" -o "$work/signed.o"
cc "$work/signed.o" $blast_link -o "$work/assembled-signed"
"$work/assembled-signed" | cmp - "$work/signed-expected"
./blast build --emit c "$example" -o "$work/signed.c" >/dev/null
cc -std=c11 -O2 -fno-strict-aliasing "$work/signed.c" $blast_link -o "$work/portable-signed"
"$work/portable-signed" | cmp - "$work/signed-expected"

./blast test tests/compiler/loop-constants.blast
example=tests/compiler/repeated-products.blast
./blast test "$example"
./blast "$example" > "$work/repeated"
printf '%s\n' 2097151999 BLAST_OVERFLOW@5 -5 -12 8 -3 '[3,2,6,4,5,1,3]' | cmp - "$work/repeated"
./blast build --emit asm "$example" -o "$work/repeated.s" > /dev/null
test "$(grep -Ec 'blast_f[0-9]+___fold[0-9]+Repeat:$' "$work/repeated.s")" -eq 5
cc -x assembler -c "$work/repeated.s" -o "$work/repeated.o"
cc "$work/repeated.o" $blast_link -o "$work/assembled-repeated"
"$work/assembled-repeated" | cmp - "$work/repeated"
./blast tests/compiler/borrowed-items.blast > "$work/observed"
printf '%s\n' 10 11 | cmp - "$work/observed"
./blast emit tests/compiler/borrowed-items.blast > "$work/borrowed"
# Four traversals hold their input once. None needs an owner per item.
awk '
  /^body[0-9]+:$/ { loops++; inside=1 }
  /^exit[0-9]+:$/ { inside=0 }
  inside && /call bl_(keep|drop)\(/ { extra++ }
  END { if (loops!=4 || extra) exit 1 }
' "$work/borrowed" || { cat "$work/borrowed" >&2; exit 1; }
./blast test --mutate --json compiler/src/ir/unused_tests.blast > "$work/reads.json"
for name in 'plainRead?' 'preservesMemory?' 'discardable?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/reads.json"
  done
done
./blast test tests/compiler/unused.blast
./blast build --emit ir tests/compiler/unused.blast -o "$work/reads" >/dev/null
# Only the second loop reads the old value. Its checked remainder and
# addition must both execute and can share the same load.
awk '
  /^func blast_f/ { inside=1 }
  /^end$/ { inside=0 }
  inside && $3=="load" && $4 ~ /^r[0-9]+$/ { loads++ }
  inside && /call bl_get\(/ { lookups++ }
  inside && /call bl_writable_at\(/ { writes++ }
  inside && /call bl_rem\(/ { remainders++ }
  inside && /call bl_add\(/ { additions++ }
  END { if (loads!=1 || lookups || writes!=1 || remainders!=1 || additions!=1) exit 1 }
' "$work/reads" || { cat "$work/reads" >&2; exit 1; }
test "$(./blast tests/compiler/unused.blast)" = '[21,21,21]'
for count in 1 8; do
  BLAST_THREADS="$count" ./blast test tests/compiler/captures.blast
done
./blast build --emit ir tests/compiler/captures.blast -o "$work/captures" >/dev/null
# The outer try forwards input and total. The inner try uses both,
# its catch only writes total, and the remaining callbacks need neither.
awk '
  $1=="slot" && $2 ~ /_captures$/ { sizes[$3]++; words+=$3 }
  $1=="slot" && $2 ~ /^captures[0-9]+$/ { unexpected++ }
  /call bl_attempt\([^,]+, [^,]+, [^,]+, 0,/ { empty++ }
  /call bl_parallel\([^,]+, [^,]+, [^,]+, 0,/ { workers++ }
  END { if (unexpected || words!=5 || sizes[1]!=1 || sizes[2]!=2 || empty!=1 || workers!=1) exit 1 }
' "$work/captures" || { cat "$work/captures" >&2; exit 1; }
test "$(./blast tests/compiler/captures.blast)" = '[17,13,43]'
./blast test tests/compiler/group-totals.blast
./blast test tests/compiler/group-fractions.blast
./blast test --mutate=entry --json compiler/src/lower/query_totals.blast > "$work/grouping.json"
./blast test --mutate --json tests/compiler/selected-keys.blast > "$work/keys.json"
./blast test --mutate --json tests/compiler/query-blocks.blast > "$work/queries.json"
for value in true false; do
  grep -Fq '"name":"startsWithItem?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/grouping.json"
  grep -Fq '"name":"pending?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/keys.json"
  grep -Fq '"name":"found?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/queries.json"
done
./blast build --emit ir tests/compiler/query-blocks.blast -o "$work/queries" >/dev/null
if grep -Eq 'call bl_(function|invoke)\(' "$work/queries"; then
  printf '%s\n' 'A trailing query block escaped into a function object.' >&2
  exit 1
fi
test "$(./blast tests/compiler/query-blocks.blast)" = 4406400
./blast test --mutate=entry --json compiler/src/ir/queries.blast > "$work/local-queries"
grep -Fq '"mutationScope":"entry"' "$work/local-queries"
for name in 'zeroMap?' 'ownsBest?' 'readsOnly?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/local-queries"
  done
done
./blast test --mutate=entry --json compiler/src/ir/decoding.blast > "$work/decoding"
for name in 'acceptsIndex?' 'columnList?' 'blankCell?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/decoding"
  done
done
./blast test --mutate=entry --json compiler/src/codegen/fixed_maps.blast > "$work/maps.json"
for name in 'ready?' 'direct?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/maps.json"
  done
done
./blast build --emit asm bench/range-maps.blast -o "$work/range-map.s" > /dev/null
if grep -Eq '_?bl_map_(reserve|range)' "$work/range-map.s"; then
  printf '%s\n' 'A fixed scalar map retained a per-item reservation.' >&2
  exit 1
fi
./blast bench/range-maps.blast 3717 > "$work/range-map"
test "$(wc -l < "$work/range-map")" -eq 57

./blast test tests/compiler/zero-maps.blast
./blast build --emit ir tests/compiler/zero-maps.blast -o "$work/zero-maps" >/dev/null
test "$(grep -c 'call bl_zero_words(' "$work/zero-maps")" = 4
if grep -Eq 'call bl_map_(reserve|range)\(' "$work/zero-maps"; then
  printf '%s\n' 'A pure zero map still emits a loop.' >&2
  exit 1
fi
# Check for a length calculation before exercising unrepresentable spans.
test "$(grep -c 'call rt_rangeCount(' "$work/zero-maps")" = 3
test "$(./blast tests/compiler/zero-maps.blast --overflow)" = '[0,0]
[0,0]
[false]
2
4
[0,0,0]
BLAST_OVERFLOW
BLAST_OVERFLOW'
./blast test bench/optionals.blast
./blast test bench/records.blast
./blast test compiler/src/ir/simplify.blast
# The path oracle exercises every graph once. It imports verify_tests,
# which also supplies the smaller cases repeated for every mutation.
./blast test compiler/src/ir/flow_tests.blast
./blast test compiler/src/ir/reader_tests.blast
BLAST_LIBRARY="$PWD/library" "$compiler" --core library/core.blast "$work/words" asm "$blast_host" > "$work/words.s"
for symbol in bl_mix_key bl_binary_exponent bl_break_mask; do
  grep -Eq "^_?${symbol}:" "$work/words.s"
  if grep -Eq "^[[:space:]]*(bl|callq?)[[:space:]]+_?${symbol}([[:space:]]|$)" "$work/words.s"; then
    printf 'An internal call to %s survived word substitution.\n' "$symbol" >&2
    exit 1
  fi
done

check_reader_library() {
  source_file="tests/compiler/$1.blast"
  destination="$work/readers-$1"
  BLAST_LIBRARY="$PWD/library" "$compiler" --driver test info "$destination" "$source_file" "" no no obj "$blast_host"
  actual=core
  if [ -f "$destination.library" ]; then actual=$(cat "$destination.library"); fi
  if [ "$actual" != "$2" ]; then
    printf '%s expected %s, selected %s\n' "$source_file" "$2" "$actual" >&2
    exit 1
  fi
}
check_reader_library paths core
check_reader_library decoding json
check_reader_library writers structured
check_reader_library documents files
check_reader_library compression codecs
check_reader_library compressed-json json_codecs
check_reader_library compressed-tables structured_codecs
./blast test compiler/src/codegen/masks.blast
./blast test tests/compiler/masks.blast
./blast test --mutate --json compiler/src/ir/folding.blast > "$work/folding.json"
for name in 'sumFits?' 'differenceFits?' 'productFits?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/folding.json"
  done
done
./blast test tests/compiler/folding.blast
./blast tests/oracles/wrapping.blast > "$work/wrapped"
printf '%s\n' -9223372036854775808 9223372036854775807 1 kept 0 -17 | cmp - "$work/wrapped"
./blast emit tests/oracles/wrapping.blast > "$work/wrapping"
if grep -Eq ' = (add|sub|mul) ' "$work/wrapping"; then
  printf '%s\n' 'A constant or neutral wrapping calculation survived.' >&2
  exit 1
fi
./blast test compiler/src/ir/fractions.blast
./blast test tests/compiler/fractions.blast
./blast test tests/compiler/wide-numbers.blast
./blast test tests/compiler/float-errors.blast
example=tests/compiler/shifted-operands.blast
./blast test "$example"
./blast "$example" > "$work/shifted"
printf '%s\n' '[34359738364,-253,1,-9223372036854775808,-1,-7]' '[5,4,4]' \
  13 6 23 BLAST_OVERFLOW BLAST_OVERFLOW BLAST_RANGE | cmp - "$work/shifted"
./blast build --emit asm "$example" -o "$work/shifted.s" > /dev/null
case "$(uname -m)" in
  arm64|aarch64)
    grep -Eq 'eor x[0-9]+, x[0-9]+, x[0-9]+, lsr #29$' "$work/shifted.s"
    grep -Eq 'orr x[0-9]+, x[0-9]+, x[0-9]+, lsl #8$' "$work/shifted.s"
    grep -Eq 'and x[0-9]+, x[0-9]+, x[0-9]+, lsl #63$' "$work/shifted.s"
    grep -Eq 'adds x[0-9]+, x[0-9]+, x[0-9]+, lsl #1$' "$work/shifted.s"
    grep -Eq 'subs x[0-9]+, x[0-9]+, x[0-9]+, lsr #63$' "$work/shifted.s" ;;
esac
cc -x assembler -c "$work/shifted.s" -o "$work/shifted.o"
cc "$work/shifted.o" $blast_link -o "$work/assembled-shifted"
"$work/assembled-shifted" | cmp - "$work/shifted"

example=tests/compiler/strides.blast
./blast test "$example"
./blast "$example" > "$work/strides"
printf '%s\n' '180960' '89440' '8320' 'BLAST_INDEX 7 41' 'BLAST_INDEX 7 20' \
  'BLAST_OVERFLOW 7 32' 'BLAST_OVERFLOW 7 11' | cmp - "$work/strides"
./blast build --emit asm "$example" -o "$work/strides.s" > /dev/null
grep -Fq '___strideBody:' "$work/strides.s"
grep -Fq '___strideResult:' "$work/strides.s"
sed -n '/___strideBody:/,/___strideResult:/p' "$work/strides.s" > "$work/loop"
case "$(uname -m)" in
  arm64|aarch64)
    grep -Fq 'ldr d0, [' "$work/loop"
    grep -Fq 'fmul d1, d0, d1' "$work/loop"
    grep -Fq 'fadd d2, d2, d1' "$work/loop"
    ;;
  x86_64)
    grep -Fq 'movsd (' "$work/loop"
    grep -Fq 'mulsd (' "$work/loop"
    grep -Fq 'addsd %xmm1, %xmm2' "$work/loop"
    ;;
esac
if grep -Eq '2047|___failure|___strideSlow' "$work/loop"; then
  printf '%s\n' 'Found an unexpected failure edge in the proven dot product loop.' >&2
  exit 1
fi
cc -x assembler -c "$work/strides.s" -o "$work/strides.o"
cc "$work/strides.o" $blast_link -o "$work/assembled-strides"
"$work/assembled-strides" | cmp - "$work/strides"

example=tests/compiler/float-products.blast
./blast test "$example"
./blast "$example" > "$work/products"
printf '%s\n' '[1,1,-13,13]' '[13,-6,-12,1]' 'BLAST_OVERFLOW 23' 'BLAST_OVERFLOW 19' \
  '[18,2]' '[2,-6,18]' 'BLAST_INDEX' | cmp - "$work/products"
./blast build --emit asm "$example" -o "$work/products.s" > /dev/null
case "$(uname -m)" in
  arm64|aarch64)
    grep -Fq 'fmul d1, d0, d1' "$work/products.s"
    grep -Fq 'fsub d2, d2, d1' "$work/products.s"
    grep -Fq 'fadd d2, d2, d1' "$work/products.s" ;;
  x86_64)
    grep -Fq 'mulsd %xmm0, %xmm1' "$work/products.s"
    grep -Fq 'subsd %xmm1, %xmm2' "$work/products.s"
    grep -Fq 'addsd %xmm1, %xmm2' "$work/products.s" ;;
esac
cc -x assembler -c "$work/products.s" -o "$work/products.o"
cc "$work/products.o" $blast_link -o "$work/assembled-products"
"$work/assembled-products" | cmp - "$work/products"
./blast test --mutate --json tests/compiler/fraction-order.blast > "$work/fraction-order.json"
for value in true false; do
  grep -Fq '"name":"before?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/fraction-order.json"
done
./blast test --mutate --json compiler/src/ir/temporaries_tests.blast > "$work/temporaries.json"
for name in 'producer?' 'ownership?' 'localWriter?' 'readsNumber?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/temporaries.json"
  done
done
./blast test tests/compiler/temporary-numbers.blast
./blast tests/compiler/temporary-numbers.blast > "$work/observed"
printf '%s\n' '5765949' '88' '0.00725 s' '5 m/s' 'BLAST_ZERO' | cmp - "$work/observed"
./blast emit tests/compiler/temporary-numbers.blast > "$work/numbers"
grep -q 'call bl_round_into(' "$work/numbers"
# The loop needs two reusable buffers. A duration returned from delay
# needs storage that outlives the call.
awk '
  /^func blast_f0\(/ { inside=1 }
  /^end$/ { inside=0 }
  inside && /slot number_[0-9]+ 6$/ { slots++ }
  inside && /call bl_(fraction|measure|exact|neg)\(/ { exit 1 }
  inside && /call bl_measure_into\(/ { scaled++ }
  !inside && /call bl_exact\(/ { owned++ }
  !inside && /call bl_measure\(/ { escaped++ }
  END { if (slots!=2 || !scaled || !owned || !escaped) exit 1 }
' "$work/numbers" || { cat "$work/numbers" >&2; exit 1; }
./blast test --mutate --json compiler/src/ir/direct_calls_tests.blast > "$work/roots.json"
for name in 'immortal?' 'privateUse?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/roots.json"
  done
done
./blast test tests/compiler/roots.blast
./blast test tests/compiler/frames.blast
example=tests/compiler/inline-reads.blast
./blast test "$example"
./blast "$example" > "$work/inline-reads"
printf '%s\n' 5 4 '["#4","#4","changed","different"]' 4275878552 BLAST_INDEX@17 \
  4 BLAST_INDEX@9 BLAST_DEPTH@22 4 BLAST_INDEX@9 BLAST_DEPTH@32 | cmp - "$work/inline-reads"
./blast build --emit asm "$example" -o "$work/inline-reads.s" > /dev/null
grep -Eq '__leaf[0-9]+_Limit:$' "$work/inline-reads.s"
grep -Eq '__leaf[0-9]+___failure0:$' "$work/inline-reads.s"
cc -x assembler -c "$work/inline-reads.s" -o "$work/inline-reads.o"
cc "$work/inline-reads.o" $blast_link -o "$work/assembled-reads"
"$work/assembled-reads" | cmp - "$work/inline-reads"
./blast test tests/compiler/slots.blast
./blast test tests/compiler/parse-integer.blast
./blast test tests/compiler/buffer-views.blast
./blast tests/compiler/buffer-views.blast > "$work/observed"
printf '%s\n' 'aé' 'ok' 'BLAST_SEPARATOR 10 7' 'BLAST_SEPARATOR 12 7' 'BLAST_UNICODE 14 7' 'BLAST_RANGE 16 7' | cmp - "$work/observed"
./blast test --mutate=entry --json compiler/src/ir/slice_lengths.blast > "$work/widths.json"
for name in 'observesLength?' 'checkedStop?' 'testsPresence?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/widths.json"
  done
done
./blast test tests/compiler/slice-lengths.blast
./blast tests/compiler/slice-lengths.blast > "$work/widths"
printf '%s\n' 1 4 3 '[2,-1,0,1,2,0,-1]' 32 -1 false 1 -1 2 | cmp - "$work/widths"
./blast emit tests/compiler/slice-lengths.blast > "$work/widths.ir"
if grep -Eq 'call bl_(table_)?slice\(' "$work/widths.ir"; then
  printf '%s\n' 'A query for the slice length still builds the slice.' >&2
  exit 1
fi
./blast emit tests/compiler/buffer-views.blast > "$work/views"
grep -Fq 'call bl_split(' "$work/views"
grep -Fq 'call bl_replace(' "$work/views"
grep -Fq 'call bl_slice(' "$work/views"
grep -Fq 'call rt_validUtf8(' "$work/views"
if grep -Eq 'call rt_(fromText|toText|byteLength|slice|split|replaceAll)\(' "$work/views"; then
  printf '%s\n' 'A buffer operation still depends on a removed runtime wrapper.' >&2
  exit 1
fi
./blast tests/compiler/roots.blast > "$work/observed"
printf '%s\n' '306' 'lap 3 1002 16' | cmp - "$work/observed"
./blast emit tests/compiler/roots.blast > "$work/owners"
# The chain of constants has no heap owners. Other functions can throw
# after a local has acquired a new owner through a mutable call.
awk '
  /^func blast_f0\(/ { inside=1; found=1 }
  /^end$/ { inside=0 }
  inside && /slot roots|bl_enter_protected|call bl_(exact|fraction|quotient|drop)\(/ { exit 1 }
  !inside && /call bl_enter_protected/ { protected++ }
  END { if (!found || !protected) exit 1 }
' "$work/owners" || { cat "$work/owners" >&2; exit 1; }
./blast tests/compiler/fractions.blast > "$work/observed"
printf '%s\n' '218394' '1001/60000 s' | cmp - "$work/observed"
./blast emit tests/compiler/fractions.blast > "$work/fractions"
test "$(grep -c '^words ratio_.* \[1001, 60000\]$' "$work/fractions")" = 1
if grep -Eq 'call bl_(exact|fraction|quotient|compare)\(' "$work/fractions"; then
  printf '%s\n' 'A constant fraction was still built at runtime.' >&2
  exit 1
fi
./blast tests/oracles/folding.blast > "$work/observed"
printf '%s\n' observed '[26,3,4607182418800017408,0]' > "$work/answers"
cmp "$work/answers" "$work/observed"
./blast emit tests/oracles/folding.blast > "$work/folded"
if grep -Eq 'discardedConstantBranch|call (bl_(sub|mul|rem)|rt_(bit|shift|quotient|floatBits))' "$work/folded"; then
  printf '%s\n' 'A constant calculation or an unreachable declaration remained.' >&2
  exit 1
fi
test "$(grep -c 'call bl_add(' "$work/folded")" = 2
grep -Eq 'call bl_add\(frame, [^,]+, arg0, 16\)' "$work/folded"
grep -Eq 'call bl_add\(frame, [^,]+, arg0, 6\)' "$work/folded"
awk '/^site / { sites["&" $2] = 1; next }
  /^  / { for (i = 1; i <= NF; i++) { sub(/[,)]$/, "", $i); delete sites[$i] } }
  END { for (s in sites) { print "Unused site", s; exit 1 } }
' "$work/folded"

# Sum i*(17-i) for i in 1..16. Each adjacent pair in the six-term
# alternating sum contributes +1 from an odd start and -1 from an even one.
cat > "$work/expected" <<'RESULT'
first
fill
second
[null,8,0]
{"a":2,"b":1}
[16,10,11,-1]
[38,37,12,13,-3,53,6,-112,14,3,-52]
816
[false,true,true,true,false]
[38,37,41,26,38]
[38,22,26]
["9223372036854775807","BLAST_OVERFLOW","-9223372036854775808","BLAST_OVERFLOW"]
[[10,20,30],[10,20,40],[11,21,41]]
[3,-3,3]
[[8,13,4],[21,34,12]]
["BLAST_OVERFLOW","BLAST_OVERFLOW","BLAST_OVERFLOW","BLAST_OVERFLOW","BLAST_OVERFLOW"]
["4096","-4094","-4094","4096","-4095"]
["BLAST_OVERFLOW","BLAST_OVERFLOW","BLAST_OVERFLOW","0"]
["BLAST_ZERO","BLAST_INDEX","BLAST_INDEX","BLAST_INDEX"]
["9","10","240","128"]
["7.5","0","BLAST_OVERFLOW","BLAST_ZERO"]
[-1,0,1,1]
[-9223372036854775808,9223372036854775807,10,5.25]
[10,50,"groon"]
[-2.5,"1 s",1]
[2,-5,5]
["a\u0000a","é","0.03 s"]
[true,false,false,true]
[144,4,-36]
["0.000003 s","-0.02 m","0"]
["first","last","empty","first"]
["skip","later","done"]
0
{"labels":["time","東京","\"quoted\""],"data":[[5,2],[3,4],[5,2]],"changed":[[[5,0],[3,4],[5,2]],[[5,2],[3,4],[5,2]]],"bits":[true,false],"base":5}
{"bounds":[-9223372036854775808,9223372036854775807],"rates":[-0.125,1.5],"values":[0,-0.5,1.25],"empty":[[],[]]}
{"label":"東京","ready":false,"rows":[1,null,true]}!
[0,"Tea",{"label":"東京","ready":false,"rows":[1,null,true]},[3,"four"],[]]
{"tree":{"item":8,"children":[{"item":5,"children":[]}]},"total":42,"same":true}
BLAST_DEPTH
subject
guard
0
code
guard
missing
["other","success","missing","client","server"]
[-2,1,0,2,9]
["missing","idea","BLAST"]
[1,0,null]
tea
ox
pie
ice
["tea","pie","ice","ox"]
tea
ox
pie
ice
["tea","ox"]
{"x":5,"z":3}
[0,-2,3]
[4,5]
{"d":2,"b":3,"a":3}
[4,6,8,5,7]
[0,3,6,9,12,15,18,1,4,7,10,13,16,19,2,5,8,11,14,17]
[-9223372036854775808,-1,0,1,9223372036854775807]
[0,6,8190,4,2,3,1,8189]
[[10,20,30],[11,11,30]]
["BLAST_INDEX","BLAST_INDEX","BLAST_INDEX","BLAST_INDEX"]
[11,11,30]
[[[10,20,30],[10,20,30]],[[10,20,30],[109,99,30]]]
[-1,9223372036854775807,-131072,-9223372036854775808,1]
["-1/-1","4294967295/-4294967296","1/-9223372036854775808","The bit shift count is out of range.","The bit shift count is out of range."]
Use a shift count from 0 through 63.
[-1,0,64,64,0,0,0,0,0,0]
[9223372036854775807,1,0,63,1,128,-9223372036854775808,-9223372036854775808,128,128]
[-9223372036854775808,63,1,0,-2,-129,-4611686018427387905,-2,-129,-129]
[-81985529216486896,32,7,0,-597899502893742976,-1167088121787636991,5001117282205630755,-3607663525500581461,2541551405711093505,2541551405711093505]
[1,-9223372036854775808,9223372036854775807,9,-330,-1,-1,1,-9223372036854775807]
["BLAST_OVERFLOW","BLAST_OVERFLOW","BLAST_OVERFLOW","BLAST_OVERFLOW","0","BLAST_ZERO","BLAST_ZERO","BLAST_RANGE","BLAST_RANGE"]
choose
start
3
4
235
start
choose
2
x4a2
42
{"last":0,"trace":[2,1,0,0]}
{"added":true,"same":true,"saved":["fix","ship"],"left":["fix","check"]}
{"fix":2,"ship":1}
{"-2":1,"5":2}
{"total":816,"label":"doc.new?","path":"A.B","item":{"title":"new","layout":"plain","filter":"Oak","history":[],"index":{},"weights":[[5,2],[3,4],[5,2]]}}
[11,4]
{"before":[-3],"after":[2,2,2],"at":3,"value":"0"}
[{"done":{"value":3}},{"skipped":{"reason":"blank"}},{"skipped":{"reason":"BLAST_INPUT"}},{"done":{"value":0}},"pending"]
[[-2,-1],[0,1],[2]]
{"seen":["a0","🚀","x2"],"checksum":280}
{"first":0,"last":3,"name":"blue","other":"red","offset":3,"limit":9223372036854775807,"absent":null}
{"sale":3,"void":1}
{"1":3,"2":3,"0":2}
{"a":2,"b":1}
{"saved":"🟢-🟢-","label":"🟢-🟢-🟢-9223372036854775808🚀","reason":"BLAST_SLICE"}
[["a"],["b"]]
{"part":"🌍e","byte":0,"last":9223372036854775807,"missing":null}
{"credit":[0,2,4],"debit":[-1]}
{"credit":6,"debit":-1}
[0,2,4,-1]
[-1]
[0,1,2]
{"if":true,"try":2,"catch":"open","finally":"closed","end":false}
{"answers":[2,-1,-2,-3],"steps":["close","BLAST_INPUT","close","BLAST_INPUT","BLAST_ZERO","close","BLAST_INPUT","BLAST_ZERO","empty","close"]}
["30","BLAST_INPUT","BLAST_ZERO"]
["pending","paid","refunded","pending"]
{"body":"!RUSH"}
{"body":"Later"}
{"body":"absent"}
["pending","1","pending","paid2","paid"]
{"old":"AB","current":"ABABAB","sizes":{"7":6},"same":true}
{"removed":true,"added":true,"saved":[0,1,63,64,127,130],"current":[0,1,64,127,128,130]}
[[0,1,63,64,127,128,130],[1,64]]
[[63],[0,63,127,128,130]]
[64,130,null]
[6,125,62]
{"first":[129,63],"repeated":[1,129],"id":131,"left":[0,1,63,64]}
[513,258,67305985,16909060,578437695752307201,72623859790382856]
[-9223372036854775808,-129,-9223372036854775681,0,0,0,0,0,-2147483648,9223372034707292159,-9223372034707292160,-9223372032559808513,0,-9151594822560186113,0,-9141386507638288913,0]
[-81985529216486912,-129,-81985529216486802,0,1985229329,0,1985229329,0,-162254319,81985527069003246,-81985527069003247,-81985528891978258,6076499459549958161,-72133462638775553,9141386507638288913,-2,512]
[81985529216486784,-1,81985529216486800,128,162254319,2147483648,2309737967,4294967296,-1985229329,-81985527069003248,81985529216486895,81985528891978256,72415231686559045,143910676933365247,-9141386507638288913,0,1504]
[true,false,false,true,false,false]
[false,false,true,false,true,true]
[false,false,true,false,true,false]
sample
true
[true,true,true,true]
[true,true,false,false,false,true,false]
0
RESULT

source=tests/compiler/targets.blast
./blast emit "$source" > "$work/ir"
grep -q '^refs ' "$work/ir"
grep -q '^words ' "$work/ir"
if grep -Eq 'call rt_bit(And|Or|Xor)\(' "$work/ir"; then
  printf '%s\n' 'Logical instructions retained a runtime call.' >&2
  exit 1
fi
grep -Fq 'call bl_append_int(' "$work/ir"
grep -Fq 'call bl_append_slice(' "$work/ir"
grep -Fq 'call bl_append_scalar(' "$work/ir"
if grep -q 'unreferencedConstantMarker' "$work/ir"; then
  printf '%s\n' 'An unused nested constant survived simplification.' >&2
  exit 1
fi
for format in exe obj asm c; do
  ./blast build --emit "$format" "$source" -o "$work/$format" >/dev/null
done
grep -q '__entryLimit' "$work/asm"
grep -q '__bytes' "$work/asm"
if grep -Eq '^[[:space:]]*(callq?|bl)[[:space:]]+_?bl_utf8_block$' "$work/asm"; then
  printf '%s\n' 'UTF-8 validation missed the complete byte reduction.' >&2
  exit 1
fi
grep -q '__entryFailure' "$work/asm"
grep -q '__detach' "$work/asm"
grep -q '__written' "$work/asm"
grep -q 'bl_writable_at' "$work/asm"
if grep -Eq '(bl_(add|sub|mul|rem)|rt_(abs|byteAt|bitAnd|bitOr|bitXor|quotient|shiftLeft|shiftRight))\(' "$work/c"; then
  printf '%s\n' 'The instrumented program still needs a checked word or byte helper.' >&2
  exit 1
fi
grep -Fq '__builtin_add_overflow' "$work/c"
grep -Fq '__builtin_mul_overflow' "$work/c"
grep -Fq '__atomic_fetch_add(' "$work/c"
grep -Fq '__atomic_compare_exchange_n(' "$work/c"
grep -Fq '(intptr_t)fn_[4]' "$work/c"
if grep -q 'bl_invoke' "$work/asm" "$work/c"; then
  printf '%s\n' 'A stored call still uses an external trampoline.' >&2
  exit 1
fi
grep -Fq '__ATOMIC_ACQ_REL' "$work/c"
if grep -q 'bl_http_listen' "$work/asm" "$work/c"; then
  printf '%s\n' 'A program without HTTP pulled in a listener.' >&2
  exit 1
fi
./blast build --emit asm tests/runtime/http.blast -o "$work/server.s" > /dev/null
for symbol in bl_http_listen bl_accept_socket bl_local_read bl_local_write bl_close_peer; do
  grep -Eq "^_?${symbol}:" "$work/server.s"
done
if grep -Eq 'bl_(open|close)_session|SSL_(accept|read|write)' "$work/server.s"; then
  printf '%s\n' 'Plain HTTP pulled in the TLS provider.' >&2
  exit 1
fi
./blast build --emit asm tests/runtime/tls.blast -o "$work/secure.s" > /dev/null
for symbol in bl_open_session bl_close_session bl_session_io bl_close_peer bl_tls_context bl_no_prompt; do
  grep -Eq "^_?${symbol}:" "$work/secure.s"
done
./blast build --emit asm tests/runtime/https.blast -o "$work/client.s" > /dev/null
for symbol in bl_https_context bl_https_resolve bl_https_dial bl_https_connect bl_https_write bl_https_finish bl_check_peer_name; do
  grep -Eq "^_?${symbol}:" "$work/client.s"
done
for symbol in getaddrinfo freeaddrinfo SSL_connect X509_VERIFY_PARAM_set1_ip_asc X509_VERIFY_PARAM_set1_host; do
  grep -qF "$symbol" "$work/client.s"
done
./blast build --emit asm tests/runtime/identity.blast -o "$work/identity.s" > /dev/null
grep -Eq '^_?bl_close_identity:' "$work/identity.s"
./blast build --emit asm tools/crypto.blast -o "$work/provider.s" > /dev/null
for symbol in bl_verify_message bl_key_exchange rt_cryptoVersion; do
  grep -Eq "^_?${symbol}:" "$work/provider.s"
done
if grep -Eq 'EVP_DigestVerify|EVP_PKEY_encapsulate' "$work/asm" "$work/identity.s"; then
  printf '%s\n' 'A program without signature verification pulled in the optional provider.' >&2
  exit 1
fi
if grep -Eq 'bl_http_listen|bl_open_session|SSL_accept' "$work/identity.s"; then
  printf '%s\n' 'Loading an identity pulled in the HTTP server.' >&2
  exit 1
fi
grep -Eq '^\.comm _?bl_runtime_state,192,(6|64)$' "$work/asm"
case "$(uname -m)" in
  arm64|aarch64)
    grep -Eq '^[[:space:]]+umulh x' "$work/asm"
    grep -Eq '^[[:space:]]+udiv x' "$work/asm"
    grep -Eq 'ldrh w[0-9]+, \[x16, x[0-9]+\]' "$work/asm"
    grep -Eq 'rev16 w[0-9]+, w[0-9]+' "$work/asm"
    grep -Eq 'rev w[0-9]+, w[0-9]+' "$work/asm"
    grep -Eq 'and x[0-9]+, x[0-9]+, #2016$' "$work/asm"
    grep -Eq 'msub x[0-9]+, x16, x[3-7], x[0-9]+$' "$work/asm"
    grep -Eq 'smulh x16, x[0-9]+, x[3-7]$' "$work/asm"
    grep -Eq 'orr x[0-9]+, x[0-9]+, #71777214294589695$' "$work/asm"
    grep -Eq 'eor x[0-9]+, x[0-9]+, #-9223372036854775808$' "$work/asm"
    grep -Fq 'orr x17, xzr, #6148914691236517205' "$work/asm"
    grep -Eq 'add x16, x[0-9]+, x17, lsr #1$' "$work/asm"
    grep -Eq 'add x[0-9]+, x[0-9]+, x[0-9]+, lsl #32$' "$work/asm"
    grep -Fq 'cnt v0.8b, v0.8b' "$work/asm"
    grep -Fq 'umaxv b31, v30.16b' "$work/asm"
    grep -Fq 'umaxv b0, v0.16b' "$work/asm"
    grep -Fq 'addv b0, v0.8b' "$work/asm"
    grep -Eq 'rbit x[0-9]+, x[0-9]+' "$work/asm"
    grep -Eq 'clz x[0-9]+, x[0-9]+' "$work/asm"
    grep -Eq 'rev x[0-9]+, x[0-9]+' "$work/asm"
    grep -Eq 'ror x[0-9]+, x[0-9]+, x[0-9]+' "$work/asm"
    grep -Fq 'ldar x17, [' "$work/asm"
    grep -Fq 'ldaxr x2, [x0]' "$work/asm"
    grep -Fq 'ldaxr x16, [x0]' "$work/asm"
    grep -Fq 'stlxr w17, x2, [x0]' "$work/asm"
    grep -Fq 'clrex' "$work/asm"
    grep -Fq 'blr x16' "$work/asm"
    grep -Fq 'fsqrt d0, d0' "$work/asm"
    grep -Fq 'fmov d1, x1' "$work/asm"
    grep -Fq 'stlxr w17, x16, [x0]' "$work/asm"
    grep -Eq 'str x[0-9]+, \[x[0-9]+, x[0-9]+, lsl #3\]' "$work/asm"
    grep -Eq 'cmp x[0-9]+, x[0-9]+, asr #62' "$work/asm" ;;
  x86_64)
    grep -Eq '^[[:space:]]+mulq %r' "$work/asm"
    grep -Eq '^[[:space:]]+divq %r' "$work/asm"
    grep -Fq 'lock xaddq %rax, (%rcx)' "$work/asm"
    grep -Fq 'lock cmpxchgq %rdx, (%rcx)' "$work/asm"
    grep -Fq 'callq *%rax' "$work/asm"
    grep -Fq 'sqrtsd %xmm0, %xmm0' "$work/asm"
    grep -Fq 'movq %rsi, %xmm1' "$work/asm"
    grep -Fq 'pmovmskb %xmm15, %eax' "$work/asm"
    grep -Fq 'pmovmskb %xmm0, %eax' "$work/asm"
    grep -Fq 'movzwl 32(%rax), %eax' "$work/asm"
    grep -Fq 'rolw $8, %ax' "$work/asm"
    grep -Fq 'bswapl %eax' "$work/asm"
    grep -Fq 'andl $4294967295, %eax' "$work/asm"
    grep -Fq 'orq $-2147483648, %rax' "$work/asm"
    grep -Fq 'xorq $127, %rax' "$work/asm"
    grep -Fq 'bsrq %rax, %rax' "$work/asm"
    grep -Fq 'bsfq %rax, %rax' "$work/asm"
    grep -Fq 'bswapq %rax' "$work/asm"
    grep -Fq 'rolq %cl, %rax' "$work/asm"
    grep -Fq 'rorq %cl, %rax' "$work/asm"
    grep -Fq 'cmpq $1, %rdx' "$work/asm"
    grep -Eq 'movq %r[a-z0-9]+, (0)?\(%r[a-z0-9]+, ?%r[a-z0-9]+, ?8\)' "$work/asm"
    grep -Fq 'imulq $-2147483648,' "$work/asm" ;;
esac
if grep -Eq '^[[:space:]]*(callq?|bl)[[:space:]]+_?(sqrt|bl_float_(op|compare))([[:space:]]|$)' "$work/asm" ||
   grep -Fq 'bl_float_op(' "$work/c"; then
  printf '%s\n' 'Expected direct float instructions in the generated code.' >&2
  exit 1
fi
if grep -Eq '^[[:space:]]*(callq?|bl)[[:space:]]+_?rt_(shift|rotate|countOnes|bitNot|leadingZeros|trailingZeros|swapBytes|reverseBits|quotient|abs)' "$work/asm"; then
  printf '%s\n' 'A word operation unexpectedly used the portable fallback.' >&2
  exit 1
fi

grep -Eq '^_?main:$' "$work/asm"
grep -Fq 'int main(int count, char **values)' "$work/c"
cc -std=c11 -O2 -fno-strict-aliasing -x c "$work/c" $blast_link -o "$work/portable"
cc -x assembler -c "$work/asm" -o "$work/assembled.o"
cc "$work/assembled.o" $blast_link -o "$work/listing"
mv "$work/obj" "$work/combined.o"
cc "$work/combined.o" $blast_link -o "$work/combined"

for build in exe combined listing portable; do
  for workers in 1 4; do
    BLAST_THREADS=$workers "$work/$build" > "$work/actual" 2> "$work/error" || { cat "$work/error" >&2; exit 1; }
    test ! -s "$work/error" || { cat "$work/error" >&2; exit 1; }
    cmp "$work/expected" "$work/actual"
  done
done

# An incoming C int can carry unrelated bits in the upper half of
# the argument register. Set the sign bit without touching argc itself.
printf '%s\n' 'printJSON(args)' > "$work/arguments.blast"
./blast build --emit asm "$work/arguments.blast" -o "$work/arguments.s" > /dev/null
case "$(uname -m)" in
  arm64|aarch64) mark='  movk x0, #32768, lsl #48' ;;
  x86_64) mark='  btsq $63, %rdi' ;;
esac
awk -v mark="$mark" '
  { print }
  /^_?main:$/ { print mark; found++ }
  END { exit found != 1 }
' "$work/arguments.s" > "$work/marked.s"
cc "$work/marked.s" $blast_link -o "$work/arguments"
"$work/arguments" > "$work/actual"
printf '%s\n' '[]' | cmp - "$work/actual"
"$work/arguments" '' 'two words' '☕' > "$work/actual"
printf '%s\n' '["","two words","☕"]' | cmp - "$work/actual"

# Counting and ignoring arguments still validate every byte, including
# under a recovery frame. A captured list must keep independent strings.
cat > "$work/count.blast" <<'BLAST'
import "std:perf" { heapAllocs, liveObjects, managedBytes }

print(heapAllocs())
print(liveObjects())
print(managedBytes())
print(args.length + args.length)
print(args.empty?)
BLAST
cat > "$work/unused.blast" <<'BLAST'
import "std:perf" { heapAllocs }

try
  print(heapAllocs())
catch error
  print(error.code)
end
BLAST
cat > "$work/captured.blast" <<'BLAST'
func read(fetch: () => text[]): text[]
  return fetch()
end

try
  printJSON(read { || args })
catch error
  print(error.code)
end
BLAST
for name in count unused captured; do
  ./blast emit "$work/$name.blast" > "$work/$name.ir"
  ./blast build "$work/$name.blast" -o "$work/$name-args" > /dev/null
done
for name in count unused; do
  grep -q 'call bl_check_args(' "$work/$name.ir"
  if grep -q 'call bl_args(' "$work/$name.ir"; then exit 1; fi
done
grep -q 'call bl_args(' "$work/captured.ir"
"$work/count-args" > "$work/actual"
printf '%s\n' 0 0 0 0 true | cmp - "$work/actual"
"$work/count-args" '' 'two words' '☕' > "$work/actual"
printf '%s\n' 0 0 0 6 false | cmp - "$work/actual"
"$work/unused-args" '' 'two words' '☕' > "$work/actual"
printf '%s\n' 0 | cmp - "$work/actual"
"$work/captured-args" '' 'two words' '☕' > "$work/actual"
printf '%s\n' '["","two words","☕"]' | cmp - "$work/actual"

for name in count unused captured; do
  result=0
  BLAST_DIAGNOSTICS=json "$work/$name-args" valid "$(printf '\377')" \
    > "$work/actual" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/actual" || exit 1
  grep -Fq '"code":"BLAST_UNICODE"' "$work/error"
  # The script starts after its imports and function declarations.
  case "$name" in
    count|unused) line=3 ;;
    captured) line=5 ;;
  esac
  grep -Fq '"function":"<script>","file":"'"$name"'.blast","line":'"$line"',"column":1' "$work/error"
done

# The optimizer must see a barrier, but the native output needs no call.
./blast emit tests/compiler/exit.blast > "$work/exit.ir"
grep -Fq 'call rt_blackBox(' "$work/exit.ir"
./blast build --emit asm tests/compiler/exit.blast -o "$work/exit.s" >/dev/null
./blast build --emit c tests/compiler/exit.blast -o "$work/exit.c" >/dev/null
grep -Fq '__asm__ volatile ("" : "+r"(opaque_) :: "memory")' "$work/exit.c"
if grep -q 'rt_blackBox' "$work/exit.s" "$work/exit.c"; then
  printf '%s\n' 'The benchmark barrier still calls the platform runtime.' >&2
  exit 1
fi

# A series of comparisons that only decides which block runs next.
./blast emit --profile bounded bench/sensor.blast > "$work/sensor.ir"
if grep -Eq '^  (slot|store|call) ' "$work/sensor.ir"; then
  cat "$work/sensor.ir" >&2
  exit 1
fi
printf '%s\n' 'Direct, combined, assembled and portable programs matched independent answers.'
