#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-bounded.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
. ./bootstrap/platform.sh

./blast build --profile bounded --json tests/compiler/bounded.blast -o "$work/ops.o" > "$work/report"
grep -qF '"profile":"bounded","target":"host"' "$work/report"
grep -qF '"symbol":"blast_adjust","parameters":[{"name":"enabled","type":"bool"},{"name":"n","type":"int"}],"result":"int"' "$work/report"
grep -qF '"artifact":{"format":"obj","sha256":"'"$(blast_digest < "$work/ops.o")"'"}' "$work/report"
grep -qF '"source":"'"$(blast_digest < tests/compiler/bounded.blast)"'"' "$work/report"
./blast build --profile bounded bench/sensor.blast -o "$work/sensor.o" > /dev/null
nm -u "$work/sensor.o" > "$work/undefined"
test ! -s "$work/undefined"
./blast emit --profile bounded bench/sensor.blast > "$work/ir"
if grep -Eq '@(rt_|bl_|malloc|calloc|free|memcpy|blast\.f|main\()' "$work/ir"; then exit 1; fi
./blast build --profile bounded --emit llvm bench/sensor.blast -o "$work/exported.ll" > /dev/null
cmp "$work/ir" "$work/exported.ll"
./blast build --profile bounded --emit asm bench/sensor.blast -o "$work/exported.s" > /dev/null
grep -q 'blast_classify:' "$work/exported.s"

awk '
  BEGIN {
    print "define i32 @main() {"
    print "entry:"
    print "  %bytes = alloca [16 x i8], align 8"
    print "  %out = getelementptr i8, ptr %bytes, i64 1"
  }
  {
    if ($1!~/^[a-z]+$/ || NF<3) exit 1
    n=NR
    if (!($1 in arity)) arity[$1]=NF-3
    if (arity[$1]!=NF-3) exit 2
    addr=($3=="null"?"null":"%out")
    expected=($3=="unchanged" || $3=="null"?"987654321":$3)
    print "  store i64 987654321, ptr %out, align 1"
    args=""
    for (i=4;i<=NF;i++) args=args "i64 " $i ", "
    print "  %s" n " = call i32 @blast_" $1 "(" args "ptr " addr ")"
    print "  %a" n " = icmp eq i32 %s" n ", " $2
    print "  %v" n " = load i64, ptr %out, align 1"
    print "  %b" n " = icmp eq i64 %v" n ", " expected
    print "  %ok" n " = and i1 %a" n ", %b" n
    print "  br i1 %ok" n ", label %next" n ", label %failed" n
    print "failed" n ":\n  ret i32 " n "\nnext" n ":"
  }
  END {
    if (NR<45 || NR>254) exit 3
    print "  ret i32 0\n}"
    for (name in arity) {
      args=""
      for (j=0;j<arity[name];j++) args=args "i64, "
      print "declare i32 @blast_" name "(" args "ptr)"
    }
  }
' tests/oracles/bounded.txt > "$work/driver.ll"
clang -Wno-override-module -O2 -c -x ir "$work/driver.ll" -o "$work/driver.o"
clang "$work/driver.o" "$work/ops.o" "$work/sensor.o" -o "$work/caller"
result=0
"$work/caller" || result=$?
if [ "$result" != 0 ]; then
  printf 'Failed at bounded vector %s\n' "$result" >&2
  sed -n "${result}p" tests/oracles/bounded.txt >&2
  exit 1
fi
reject() {
  result=0
  printf '%s\n' "$1" | ./blast build --profile bounded --json - -o "$work/refused.o" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  test ! -e "$work/refused.o"
  grep -qF '"code":"'"${2:-BLAST_BOUNDED}"'"' "$work/error" || { cat "$work/error" >&2; exit 1; }
}
reject 'export func f(a:int):int while (true) return a; end return 0; end'
reject 'export func f(a:int):int return f(a); end'
reject 'export func f(a:int):int return int("4"); end'
reject 'export func f(a:int):int return a / 2; end'
reject 'export func f(a:int):int let b:decimal=1; return a; end'
reject 'export func f(a:string):int return 1; end'
reject 'export func f(mut a:int):int return a; end'
reject 'export func f():int return 0; end print(f());'
reject 'func f():bool return false; end'
reject 'import { readText } from "std:io"; export func f():int return 123; end'
reject 'export func f(a:int):int if (a>0) return a; end end' BLAST_RETURN
reject 'export func f():int return false; end' BLAST_TYPE
for options in 'build --profile bounded --emit exe' 'build --target aarch64-none-elf' 'build --profile bounded --target invalid'; do
  result=0
  ./blast $options bench/sensor.blast -o "$work/refused.o" 2> "$work/error" || result=$?
  test "$result" = 2
  test ! -e "$work/refused.o"
done
printf '%s\n' 'Bounded host ABI, checked arithmetic, no-write errors and rejected inputs passed.'
