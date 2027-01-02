#!/bin/sh
# Independent native contracts. Invoke with BLASTC set to any generation.
set -eu
umask 077
export BLAST_NO_CACHE=1 BLAST_MEMORY_AUDIT=1
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-native-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
. ./bootstrap/platform.sh
compiler=$(blast_require_compiler "$PWD")
export BLASTC="$compiler"
if [ "$(uname -s)" = Darwin ]; then PATH=/usr/bin:/bin; export PATH; fi
export BLAST_DIAGNOSTICS=text
expect_lines() {
  printf '%s\n' "$1" > "$work/expected"
  shift
  ./blast self run "$@" > "$work/result" 2>"$work/stderr" || { cat "$work/stderr" >&2; exit 1; }
  cmp "$work/expected" "$work/result"
  test ! -s "$work/stderr"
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
expect_lines '{"weeks":1000,"stock":48,"shortages":204,"p95":53}' examples/restock.blast
./blast test --mutate examples/restock.blast
expect_lines '{"train":80,"validate":10,"heldOut":10,"ways":99026143582326261786805320}' examples/splits.blast
expect_lines '{"train":2,"validate":2,"heldOut":2,"ways":90}' examples/splits.blast --samples 6 --train 2 --validate 2
./blast test --mutate examples/splits.blast
result=0
./blast examples/splits.blast --train 94 > "$work/result" 2> "$work/stderr" || result=$?
test "$result" = 2
test ! -s "$work/result"
grep -Fxq 'Use up to 1000 samples and disjoint, nonnegative group sizes.' "$work/stderr"
expect_lines 'summary [--label <text>] [--percentile <int>...] [--json] [--] [inputs...]' examples/summary.blast --help
expect_lines '{"label":"latency","count":5,"results":[{"percentile":50,"value":30},{"percentile":75,"value":40}]}' \
  examples/summary.blast --label latency --percentile 50 --percentile 75 --json 50 10 30 20 40
expect_lines 'sample p0 = -7
sample p100 = 12' examples/summary.blast --percentile 0 --percentile 100 -- -7 0 12
result=0
./blast examples/summary.blast --percentile=101 2 7 9 > "$work/result" 2> "$work/stderr" || result=$?
test "$result" = 2 && test ! -s "$work/result" || exit 1
grep -Fxq 'Choose percentiles from 0 through 100.' "$work/stderr"
./blast test --mutate --json examples/summary.blast > "$work/percentiles.json"
for value in true false; do
  grep -Fq '"name":"valid?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/percentiles.json"
done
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
reject_test '"code":"BLAST_TEST_EXIT"' 'import "std:process" { exit }; func stop() exit(0); end test "fake" do stop(); end'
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
expect_lines '{"revenue":20.25,"firstUnpaid":"B"}' examples/orders.blast
expect_lines '{"model":{"slope":1.8,"intercept":2},"prediction":11}' examples/fit.blast
./blast self test examples/fit.blast
expect_lines '{"package":{"name":"blastc","entry":"src/main.blast","private":true}}' examples/read.blast compiler/dependencies.toml
./blast self run tests/compiler/rounding.blast > "$work/rounding"
cmp tests/oracles/rounding.txt "$work/rounding"
reject_test '"code":"BLAST_ASSERT","message":"Expected BLAST_INPUT but got no error."' 'test "inner failure" do
  try
    expect { int("42") }.toThrow(code: "BLAST_INPUT")
  catch error
    expect(error.code).toEqual("BLAST_ASSERT")
  end
end'
reject_test '"verdict":"wrong_failure","failure":{"schema":1,"stage":"runtime","code":"BLAST_INPUT"' 'func allowed?(n: int): bool
  return n > 0
end

func read(n: int): int
  if allowed?(n)
    return int("bad")
  end

  throw Error("out of range", code: "range.invalid")
end

test "bad input is not a range error" do
  expect(allowed?(1)).toEqual(true)
  expect { read(0) }.toThrow(code: "range.invalid")
end'
grep -Fq '"function":"read","file":"challenge.blast","line":7,"column":12' "$work/result"
./blast test --mutate --json tests/compiler/expect-errors.blast > "$work/expect-errors.json"
for value in true false; do
  grep -Fq '"name":"valid?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/expect-errors.json"
done
grep -Fq '"message":"Expected quantity.invalid but got no error."' "$work/expect-errors.json"
reject_test '"code":"BLAST_ASSERT","message":"Expected -1e308 within 1e308 but got 1e308."' 'test "opposite limits" do
  expect(1e308f).toEqual(-1e308f, within: 1e308f)
end'
reject_test '"code":"BLAST_ASSERT","message":"Expected -5e-324 within 1 but got 1."' 'test "rounding must not erase the excess" do
  expect(1f).toEqual(-5e-324f, within: 1f)
end'
reject_test '"code":"math.tolerance"' 'test "a tolerance cannot be negative" do
  expect(0f).toEqual(1f, within: -1f)
end'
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
const action = "published"
const quantity = 2
const credit = 1.25
const next: text? = nil

log.debug("disabled event", action, extra: secret("also concealed"))
log.info("ready", action, quantity, credit, next)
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
grep -qF '"action":"published","quantity":2,"credit":1.25,"next":null' "$work/events.log"
test "$(wc -l < "$work/events.log" | tr -d ' ')" = 2
if grep -aEq 'disabled event|unpublishable|also concealed' "$work/events"; then exit 1; fi
if command -v shasum >/dev/null 2>&1; then
  signature=$(shasum -a 256 < "$work/events.blast")
  grep -qF '"source":"'"${signature%% *}"'"' "$work/events.log"
fi
/bin/sh tests/check-ui.sh
/bin/sh tests/check-format.sh
/bin/sh tests/check-language.sh
/bin/sh tests/check-editor.sh
/bin/sh tests/check-core.sh
/bin/sh tests/check-codegen.sh
/bin/sh tests/check-debug.sh
/bin/sh tests/check-calendar.sh
/bin/sh tests/check-statistics.sh
/bin/sh tests/check-tensor.sh
/bin/sh tests/check-kernels.sh
./blast test --mutate --json bench/ordering.blast > "$work/order.json"
for name in 'sequence?' 'inputsIntact?' 'stable?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/order.json"
  done
done
./blast bench ordering --json > "$work/samples.json"
./blast tests/oracles/ordering.blast < "$work/samples.json"
./blast test --mutate --json bench/tables.blast > "$work/tables.json"
for name in 'indexed?' 'prefix?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/tables.json"
  done
done
./blast bench tables --json > "$work/samples.json"
./blast tests/oracles/tables.blast < "$work/samples.json"
./blast bench storage --json > "$work/samples.json"
./blast tests/oracles/storage.blast < "$work/samples.json"
./blast test --mutate --json bench/json.blast > "$work/json-mutations"
for value in true false; do
  grep -Fq '"name":"matches?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/json-mutations"
done
./blast bench json --json > "$work/samples.json"
./blast tests/oracles/json.blast < "$work/samples.json"
./blast bench optionals --json > "$work/samples.json"
./blast tests/oracles/optionals.blast < "$work/samples.json"
./blast bench records --json > "$work/samples.json"
./blast tests/oracles/records.blast < "$work/samples.json"
./blast test bench/slices.blast
./blast bench slices --json > "$work/samples.json"
./blast tests/oracles/slices.blast < "$work/samples.json"
./blast bench expressions --json > "$work/samples.json"
./blast tests/oracles/expressions.blast < "$work/samples.json"
./blast test bench/pixels.blast
./blast bench pixels --json > "$work/samples.json"
./blast tests/oracles/pixels.blast < "$work/samples.json"
./blast test --mutate --json bench/sets.blast > "$work/sets.json"
for value in true false; do
  grep -Fq '"name":"complete?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/sets.json"
done
./blast bench sets --json > "$work/samples.json"
./blast tests/oracles/sets.blast < "$work/samples.json"
./blast test tests/compiler/ticks.blast
./blast test bench/frames.blast
./blast test --mutate --json library/time_tests.blast > "$work/frames.json"
for value in true false; do
  grep -Fq '"name":"TickClock.behind?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/frames.json"
done
./blast bench frames --json > "$work/samples.json"
./blast tests/oracles/frames.blast < "$work/samples.json"
/bin/sh tests/check-laps.sh
/bin/sh tests/check-bounded.sh
/bin/sh tests/check-telemetry.sh
/bin/sh tests/check-parallel.sh
/bin/sh tests/check-async.sh
/bin/sh tests/check-lazy.sh
/bin/sh tests/check-cache.sh
/bin/sh tests/check-workspace.sh
/bin/sh tests/check-vendor.sh
/bin/sh tests/check-files.sh self
/bin/sh tests/check-streams.sh
/bin/sh tests/check-terminal.sh
/bin/sh tests/check-process.sh
/bin/sh tests/check-store.sh
/bin/sh tests/check-database.sh
/bin/sh tests/check-http.sh
/bin/sh tests/check-tls.sh --if-available
/bin/sh tests/check-board.sh
/bin/sh tests/check-documents.sh
printf '%s\n' 'Native program, log, file and mutation contracts passed.'
