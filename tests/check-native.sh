#!/bin/sh
# Independent native contracts. Invoke with BLASTC set to any generation.
set -eu
umask 077
export BLAST_NO_CACHE=1 BLAST_MEMORY_AUDIT=1
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-native-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
if [ -z "${BLASTC:-}" ]; then
  . ./bootstrap/platform.sh
  blast_check_local_compiler "$PWD"
  if [ ! -x out/blastc ]; then ./blast bootstrap --check-seed -o out/blastc; fi
fi
export BLASTC=${BLASTC:-"$PWD/out/blastc"}
if [ "$(uname -s)" = Darwin ]; then PATH=/usr/bin:/bin; export PATH; fi
export BLAST_DIAGNOSTICS=text
expect_lines() {
  printf '%s\n' "$1" > "$work/expected"
  shift
  ./blast self run "$@" > "$work/result" 2>"$work/stderr" || { cat "$work/stderr" >&2; exit 1; }
  cmp "$work/expected" "$work/result"
  test ! -s "$work/stderr"
}
reject_program() {
  reason=$1
  printf '%s\n' "$2" > "$work/invalid.blast"
  result=0
  "$BLASTC" --test "$work/invalid.blast" > "$work/result" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/result" && grep -qF "$reason" "$work/error" || {
    cat "$work/error" >&2
    printf '%s\n' "Missing rejection for $reason" >&2
    exit 1
  }
}
reject_test() {
  verdict=$1
  printf '%s\n' "$2" > "$work/challenge.blast"
  result=0
  ./blast self test --mutate --json "$work/challenge.blast" > "$work/result" || result=$?
  test "$result" = 1 && grep -qF '"ok":false' "$work/result" && grep -qF "$verdict" "$work/result" || {
    cat "$work/result" >&2
    exit 1
  }
}
expect_lines 'Hello, World!' examples/hello.blast
expect_lines 'ab abc abab ab🚀🚀' tests/runtime/copies.blast text
expect_lines '2 2 3 3' tests/runtime/copies.blast numbers
expect_lines '1 managed! 2 changed managed!' tests/runtime/copies.blast managed
expect_lines 'Nova · 110
Kai · 260' examples/parallel.blast
./blast test examples/parallel.blast
reject_program 'BLAST_IMMUTABLE' 'let a=[1,2];let n=0;parallel for(mut x of a) n+=x; end'
reject_program 'BLAST_IMMUTABLE' 'let a=[1,2];parallel for(const x of a) x+=1; end'
reject_program 'BLAST_BORROW' 'let a=[1,2];parallel for(mut x of a) mut a.push(1); end'
reject_program 'BLAST_BORROW' 'let a=[1,2];parallel for(mut x of a) print(a[0]); end'
reject_program 'BLAST_CONTROL' 'let a=[1,2];parallel for(mut x of a) break; end'
reject_program 'BLAST_IMMUTABLE' 'func inc(mut n:int) n+=1; end let a=[1,2];let x=3;parallel for(mut n of a) inc(mut x); end'
reject_program 'BLAST_BORROW' 'let a=[1,2]; for(mut n of a) parallel for(const k of [1]) print(a[0]); end end'
reject_program 'BLAST_BORROW' 'let a=[1,2];parallel for(mut n of a) parallel for(const k of [2]) print(a[0]); end end'
reject_program 'BLAST_IMMUTABLE' 'for (mut n of [1,2]) print(n); end'
reject_program 'BLAST_MUT' 'let a=[1]; for (mut n in a) print(n); end'
expect_lines '3
/* visible */
label /* kept */ 13
12' tests/compiler/comments.blast
printf '/* abc\r\n~ */\rprint(/* 👋 */ 9);\n' > "$work/positions.blast"
./blast self tokens "$work/positions.blast" > "$work/result"
printf '3:1:print\n3:6:(\n3:18:9\n3:19:)\n3:20:;\n4:1:\n' > "$work/expected"
cmp "$work/expected" "$work/result"
printf 'print("👋");\r\n  /* unfinished\r\ncode\n' > "$work/unfinished.blast"
result=0
./blast self check --json "$work/unfinished.blast" > "$work/result" 2> "$work/error" || result=$?
test "$result" = 1
test ! -s "$work/result"
grep -qF '"code":"BLAST_LEX"' "$work/error"
grep -qF '"message":"Close this comment with */."' "$work/error"
grep -qF '"start":{"offset":16,"line":2,"column":3}' "$work/error"
reject_program 'Close this comment with */.' 'print(1); /*/'
reject_program 'BLAST_TAUTOLOGY' 'test "comment" do const n=3; expect(/**/ n).toEqual(n /* no evidence */); end'
reject_test '"code":"BLAST_TEST_EXIT"' 'import { exit } from "std:process"; func stop() exit(0); end test "fake" do stop(); end'
expect_lines 'Hello, Ada!
Hello, 東京!' examples/greeting.blast Ada 東京
expect_lines '🚆 東京 stop #7
${literal} ` \ true
line 1
line 2
🚀
sum=20, ok' tests/compiler/text.blast
expect_lines "$(awk 'BEGIN {for (i=1;i<=50;++i) print "Amit · lap " i}')" examples/laps.blast
expect_lines '18' examples/total.blast 11 -2 9
expect_lines 'Nova · 100
Nova · 500
Nova · 100' examples/player.blast
expect_lines 'One frame covers 0.25 m
0.3' examples/motion.blast
./blast self test examples/motion.blast
./blast self test examples/player.blast
./blast self run tests/compiler/rounding.blast > "$work/rounding"
cmp tests/oracles/rounding.txt "$work/rounding"
reject_program 'BLAST_UNIT' 'print(1.m + 1.s);'
reject_program 'BLAST_UNIT' 'print(1.s * 1.s);'
reject_program 'BLAST_INEXACT' 'print(1 / 3);'
reject_program 'BLAST_INEXACT' 'print(0.1 / 0.3);'
reject_program 'BLAST_ZERO' 'print(1.0 / 0.0);'
reject_program 'BLAST_OVERFLOW' 'print(9223372036854775808.0);'
reject_program 'BLAST_INEXACT' 'print(1e-19);'
reject_program 'BLAST_ROUNDING' 'print(decimal.divide(1,3,places:19,rounding:"floor"));'
reject_program 'cannot share' 'type P name:string; func name():string return "x"; end end'
reject_program 'Use mut' 'type P n:int; mut func win() this.n+=1; end end let p=P(n:1); p.win();'
reject_program 'BLAST_BORROW' 'func pick(mut a:int,mut b:int) a=b; end let n=3; pick(mut n,mut n);'
reject_program 'BLAST_BORROW' 'type P n:int; end func clear(mut p:P,mut n:int) n=0; end let p=P(n:3); clear(mut p,mut p.n);'
reject_program 'BLAST_FIELD' 'type P n:int; end let p=P(n:1,n:2);'
reject_program 'BLAST_TYPE' 'type P n:int; end let p=P(n:1); p.n=false;'
reject_program 'Cyclic layouts' 'type A b:B; end type B a:A[]; end'
reject_program 'Close this template' 'print(`unterminated);'
reject_program 'Close this interpolation' 'print(`${5);'
reject_program 'Unexpected low surrogate' 'print("\uDE80");'
reject_program 'Expected a low surrogate' 'print("\uD800");'
reject_program 'Unsupported escape' 'print(`\x99`);'
reject_program 'Expected int' '"five".times do print(1); end'
reject_program 'Expected bool' 'print(1 ? 2 : 3);'
reject_program 'Expected string' 'print(false ? "s" : 1);'
reject_program 'BLAST_TAUTOLOGY' 'func f(n:int):int return n+1; end test "function" do expect(f(4)).toEqual(f(4)); end'
reject_program 'BLAST_TAUTOLOGY' 'test "alias" do const price = 7; const copy = price; expect(price).toEqual(copy); end'
reject_program 'BLAST_TAUTOLOGY' 'test "equality" do const n=3; expect(n === n).toEqual(true); end'
reject_program 'BLAST_TAUTOLOGY' 'test "literal" do expect("hi").toEqual("\u0068i"); end'
reject_test '"code":"BLAST_EMPTY_TEST"' 'test "none" do if(false) expect(3+4).toEqual(7); end end'
reject_test '"verdict":"survived"' 'func ok(n:int):bool return n>0; end test "one side" do expect(ok(4)).toEqual(true); end'
reject_test '"verdict":"wrong_failure","failure":{"schema":1,"stage":"runtime","code":"BLAST_INPUT"' 'func ok(n:int):bool return n>0; end test "crash" do if(ok(-1)) print(int("oops")); end expect(ok(4)).toEqual(true); end'
./blast self test --mutate --json examples/dispatch.blast > "$work/report"
grep -qF '"testCount":3' "$work/report"
grep -qF '"returns":true,"verdict":"caught"' "$work/report"
grep -qF '"returns":false,"verdict":"caught"' "$work/report"
grep -qF '"message":"Expected false but got true."' "$work/report"
grep -qF '"message":"Expected true but got false."' "$work/report"
grep -qF '"function":"never promise more than we have"' "$work/report"
grep -qF '"function":"the last item can ship"' "$work/report"
cat >"$work/events.blast" <<'BLAST'
log.debug("disabled event");
log.warn("entry", password: secret("unpublishable"), who: "👋 \"ok\"");
print("script");
test "different execution mode" do
  expect(2 + 3).toEqual(5);
end
BLAST
./blast self test "$work/events.blast" > "$work/result" 2> "$work/stderr"
test ! -s "$work/stderr"
test "$(cat "$work/result")" = '1 test block(s) passed.'
./blast self build "$work/events.blast" -o "$work/events"
"$work/events" >"$work/result" 2>"$work/events.log"
test "$(cat "$work/result")" = script
grep -qF '"password":"[redacted]","who":"👋 \"ok\""' "$work/events.log"
if grep -aEq 'disabled event|unpublishable' "$work/events"; then exit 1; fi
if command -v shasum >/dev/null 2>&1; then
  signature=$(shasum -a 256 < "$work/events.blast")
  grep -qF '"source":"'"${signature%% *}"'"' "$work/events.log"
fi
/bin/sh tests/check-language.sh
/bin/sh tests/check-laps.sh
/bin/sh tests/check-bounded.sh
/bin/sh tests/check-telemetry.sh
/bin/sh tests/check-parallel.sh
/bin/sh tests/check-async.sh
/bin/sh tests/check-cache.sh
/bin/sh tests/check-workspace.sh
/bin/sh tests/check-files.sh self
printf '%s\n' 'Native program, log, file and mutation contracts passed.'
