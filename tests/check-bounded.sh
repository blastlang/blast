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
nm -u "$work/ops.o" > "$work/undefined"
test ! -s "$work/undefined"
nm -u "$work/sensor.o" > "$work/undefined"
test ! -s "$work/undefined"
./blast emit --profile bounded bench/sensor.blast > "$work/ir"
if grep -Eq '(^  (.* = )?call |^func (bl_|rt_|main\())' "$work/ir"; then exit 1; fi
./blast build --profile bounded --emit ir bench/sensor.blast -o "$work/exported.ir" > /dev/null
cmp "$work/ir" "$work/exported.ir"
./blast build --profile bounded --emit asm bench/sensor.blast -o "$work/exported.s" > /dev/null
grep -q 'blast_classify:' "$work/exported.s"

# Call the public ABI from another language. Make the destination unaligned
# and compare its two neighboring bytes as well as the complete result.
awk '
  function integer(value) {
    if (value=="-9223372036854775808") return "INT64_MIN"
    if (value !~ /^-?[0-9]+$/) exit 2
    return "(int64_t)" value "LL"
  }
  BEGIN {
    print "#include <stdint.h>\n#include <string.h>"
    print "int main(void) {"
    print "  unsigned char storage[16], expected[16];"
    print "  void *out = storage + 1;"
    print "  int64_t sentinel = 987654321, value;"
  }
  {
    if ($1!~/^[a-z]+$/ || NF<3) exit 1
    if (!($1 in arity)) {
      arity[$1]=NF-3
      args=""
      for (i=4;i<=NF;i++) args=args "int64_t, "
      print "  extern int blast_" $1 "(" args "void *);"
    }
    if (arity[$1]!=NF-3) {
      print "Inconsistent argument count for " $1 " in vector " NR > "/dev/stderr"
      exit 2
    }
    addr=($3=="null"?"NULL":"out")
    result=($3=="unchanged" || $3=="null"?"sentinel":integer($3))
    print "  memset(storage, 0xa5, sizeof storage);"
    print "  memcpy(out, &sentinel, 8);"
    print "  memcpy(expected, storage, sizeof expected);"
    print "  value = " result ";"
    print "  memcpy(expected + 1, &value, 8);"
    args=""
    for (i=4;i<=NF;i++) args=args integer($i) ", "
    print "  if (blast_" $1 "(" args addr ") != " $2 ") return " NR ";"
    print "  if (memcmp(storage, expected, sizeof storage)) return " NR ";"
  }
  END {
    if (NR<135 || NR>254) exit 3
    print "  return 0;\n}"
  }
' tests/oracles/bounded.txt > "$work/driver.c"
cc -std=c11 -O2 -Wall -Wextra -Werror -c "$work/driver.c" -o "$work/driver.o"
check_bounded_vectors() {
  cc "$work/driver.o" "$2" "$3" -o "$work/caller-$1"
  result=0
  "$work/caller-$1" || result=$?
  if [ "$result" != 0 ]; then
    printf 'Failed at %s bounded vector %s\n' "$1" "$result" >&2
    sed -n "${result}p" tests/oracles/bounded.txt >&2
    exit 1
  fi
  printf 'Bounded vectors passed for %s.\n' "$1"
}
check_bounded_vectors direct "$work/ops.o" "$work/sensor.o"
./blast build --profile bounded --emit asm tests/compiler/bounded.blast -o "$work/ops.s" >/dev/null
check_bounded_vectors assembly "$work/ops.s" "$work/exported.s"
./blast build --profile bounded --emit c tests/compiler/bounded.blast -o "$work/ops.c" >/dev/null
./blast build --profile bounded --emit c bench/sensor.blast -o "$work/sensor.c" >/dev/null
for unit in ops sensor; do
  cc -std=c11 -O2 -fno-strict-aliasing -c "$work/$unit.c" -o "$work/$unit-portable.o"
done
check_bounded_vectors portable "$work/ops-portable.o" "$work/sensor-portable.o"

# A freestanding ELF unit has no external dependencies. The matching Linux
# host can call its exports with the same argument and result convention.
case "$blast_host" in
  linux-aarch64|linux-x86_64)
    target=${blast_host#linux-}-none-elf
    ./blast build --profile bounded --target "$target" tests/compiler/bounded.blast -o "$work/ops-elf.o" >/dev/null
    ./blast build --profile bounded --target "$target" bench/sensor.blast -o "$work/sensor-elf.o" >/dev/null
    check_bounded_vectors "$target" "$work/ops-elf.o" "$work/sensor-elf.o"
    ;;
esac
reject() {
  result=0
  printf '%s\n' "$1" | ./blast build --profile bounded --json - -o "$work/refused.o" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  test ! -e "$work/refused.o"
  grep -qF '"code":"'"${2:-BLAST_BOUNDED}"'"' "$work/error" || { cat "$work/error" >&2; exit 1; }
}
reject 'export func f(a:int):int while (true) return a; end return 0; end'
reject 'export func f(a:int):int if (false) return a; end end' BLAST_RETURN
reject 'export func f(a:bool):int if (a) return 3; end end' BLAST_RETURN
reject 'export func f(a:int):int return f(a); end'
reject 'export func f(a:int):int return int("4"); end'
reject 'export func f(a:int):int return int.parse("4") ?? a; end'
reject 'export func f(a:int):int return float.parse("4").present? ? 1 : a; end'
reject 'export func f(a:int):int return decimal.parse("4").present? ? 1 : a; end'
reject 'export func f(a:int):int return decimal("1") === decimal(a) ? 1 : a; end'
reject 'export func f(a:bool):bool return bool.parse("true") ?? a; end'
reject 'export func f(a:bool):bool return bool("false"); end'
reject 'export func f(a:int):int return a / 2; end'
reject 'export func f(a:int):bool return a.ms.negative?; end'
reject 'export func f(a:int):bool return a.any?; end'
reject 'export func f(a:bool):bool return a.even?; end' BLAST_TYPE
reject 'export func f(a:int):int const r = 0..a; return a; end'
reject 'export func f(a:int):int const r = {a}; return r.a; end'
reject 'export func f(a:int):int return match a 3 => 1 end end' BLAST_MATCH
reject 'export func f(a:int):int return match a 0 => throw "empty"; _ => a end end'
reject 'export func f(a:int):int return match a 0 => 1; _ => f(a) end end'
branches='a'
for depth in 1 2 3 4 5 6 7 8 9 10 11 12; do
  branches="match a 0 if a > 0 => 7; _ => $branches end"
done
printf 'export func f(a:int):int return %s; end\n' "$branches" |
  ./blast build --profile bounded - -o "$work/twelve.o" > /dev/null
reject "export func f(a:int):int return match a _ => $branches end; end"
grep -Fq '12 levels of branches' "$work/error"
reject 'export func f(a:int):int let b:decimal=1; return a; end'
reject 'export func f(a:string):int return 1; end'
reject 'export func f<T>(n: int): int return n; end'
grep -Fq 'A bounded function cannot declare type parameters.' "$work/error"
reject 'export func f<T>(n: T): T return n; end'
reject 'export func f(mut a:int):int return a; end'
reject 'export func f():int return 0; end print(f());'
reject 'func f():bool return false; end'
reject 'export const cutoff = 20; export func f():int return cutoff; end'
reject 'const labels = ["ok"]; export func f():int return 1; end'
reject 'const price = 1.2; export func f():int return 1; end'
reject 'enum Door open, closed end'
reject 'import "std:io" { readText }; export func f():int return 123; end'
reject 'export func f(a:int):int if (a>0) return a; end end' BLAST_RETURN
reject 'export func f():int return false; end' BLAST_TYPE
for options in 'build --profile bounded --emit exe' 'build --target aarch64-none-elf' 'build --profile bounded --target invalid'; do
  result=0
  ./blast $options bench/sensor.blast -o "$work/refused.o" 2> "$work/error" || result=$?
  test "$result" = 2
  test ! -e "$work/refused.o"
done
printf '%s\n' 'Bounded host ABI, checked arithmetic, no-write errors and rejected inputs passed.'
