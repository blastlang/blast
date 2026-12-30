#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
base=$PWD
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-telemetry.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

./blast bench telemetry --seed 2147483646 --json --raw > "$work/report"
awk '
  function number(key, value) {
    value=header
    if (key=="max") sub(/,"batchNsPerOp":.*/, "", value)
    if (index(value, "\"" key "\":")==0) exit 2
    sub(".*\"" key "\":", "", value)
    sub("[^0-9].*", "", value)
    if (value=="") exit 3
    return value+0
  }
  {
    if (NR!=1 || !/\]\]\}$/) exit 4
    header=$0
    sub(/,"sampleAndControlNs":.*/, "", header)
    sub(/^.*"sampleAndControlNs":\[\[/, "")
    sub(/\]\]\}$/, "")
    n=split($0,pairs,/\],\[/)
    if (number("schema")!=3 || number("clockResolutionNs")<1) exit 13
    if (n!=8192 || n!=number("rows") || number("checkedResults")!=892928 || number("seed")!=2147483646) exit 5
    for (i=1;i<=n;i++) {
      if (pairs[i]!~/^[0-9]+,[0-9]+$/) exit 6
      split(pairs[i],t,",")
      dt=t[1]+0
      clock=t[2]+0
      sum+=dt
      if (dt>max) { max=dt; row=i-1; paired=clock }
      if (clock>controlMax) controlMax=clock
      if (dt==0) unresolved++
      if (dt>500) slow++
      if (dt>1500) slower++
      if (clock>500) controlSlow++
      if (clock>1500) controlSlower++
    }
    mean=header
    sub(/^.*"singleCallNs":\{"mean":/, "", mean)
    sub(/,.*/, "", mean)
    diff=mean-sum/n
    if (diff< -0.00501 || diff>0.00501) exit 14
    if (max<=0 || controlMax<=0 || max!=number("max") || controlMax!=number("timerControlMaxNs")) exit 7
    if (row!=number("worstRow") || paired!=number("pairedTimerNs") || unresolved!=number("belowClockResolution")) exit 8
    if (slow!=number("over500") || slower!=number("over1500")) exit 9
    if (controlSlow!=number("timerControlOver500") || controlSlower!=number("timerControlOver1500")) exit 10
    if (number("allocations")+number("bufferCopies")+number("liveDelta")!=0) exit 11
  }
  END { if (NR!=1) exit 12 }
' "$work/report"
result=0
./blast bench telemetry --seed 1 --row 0 --repeat 2 --json --max-ns 1 > "$work/report" 2> "$work/error" || result=$?
test "$result" = 1
test "$(grep -cF '"passed":false' "$work/report")" = 2
grep -qF '"run":1' "$work/report"
grep -qF '"run":2' "$work/report"
test "$(grep -cF '"replayRow":0' "$work/report")" = 2
test "$(grep -cF '"worstRow":0' "$work/report")" = 2
test "$(grep -cF '"worstInput":{"previousMc":18271,"currentMc":18398,"elapsedMs":272,"expected":1000,"received":1000},"worstStatus":0' "$work/report")" = 2
grep -qF 'Replay with ./blast bench telemetry --seed 1 --row 0 --max-ns 1.' "$work/error"
./blast bench telemetry --seed 8192 --row 4832 --json > "$work/replay"
grep -qF '"replayRow":4832' "$work/replay"
grep -qF '"worstInput":{"previousMc":45906,"currentMc":45906,"elapsedMs":2001,"expected":5832,"received":5832},"worstStatus":2' "$work/replay"
grep -qF 'individual timings exceeded 1 ns' "$work/error"
for options in 'telemetry --sweep' 'telemetry --sweep --json' 'files --sweep demo' \
    'telemetry --sweep demo --repeat 1' 'telemetry --sweep demo --row 1' \
    'telemetry --sweep demo --raw' 'telemetry --sweep demo --seed 3' \
    'telemetry --row -1' 'telemetry --row 8192' 'files --row 1' 'telemetry --repeat 0' \
    'telemetry --repeat 1025' 'files --repeat 2' 'telemetry --seed 0' 'telemetry --seed 2147483647' \
    'telemetry --max-ns 0' 'telemetry --max-ns -5' 'files --seed 76329' 'files --max-ns 500' 'text --seed 1' 'text --sweep out' 'text --json --raw' 'telemetry --raw'
do
  result=0
  (cd "$work" && "$base/blast" bench $options) > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 2
  grep -qF 'Use blast bench' "$work/error"
done
result=0
./blast bench telemetry --sweep "$work" --max-ns 500 > "$work/out" 2> "$work/error" || result=$?
test "$result" = 2
grep -qF 'fresh directory' "$work/error"
sweep="$work/all samples"
result=0
./blast bench telemetry --sweep "$sweep" --max-ns 1 --json > "$work/out" 2> "$work/error" || result=$?
if [ "$result" != 1 ]; then
  printf 'Expected the strict telemetry budget to fail with exit 1, got %s.\n' "$result" >&2
  cat "$work/error" >&2
  exit 1
fi
cmp "$work/out" "$sweep/summary.json"
grep -qF '"calls":1048576' "$work/out"
grep -qF '"runsWithinLimit":0' "$work/out"
grep -qF '"maxAllowedNs":1' "$work/out"
grep -qF '"passed":false' "$work/out"
test "$(wc -l < "$sweep/results.txt" | tr -d ' ')" = 8
grep -Eq '^compiler [0-9a-f]{64}$' "$sweep/machine"
grep -Eq '^benchmark [0-9a-f]{64}$' "$sweep/machine"
grep -qF '"stage":"build"' "$sweep/build.json"
awk '
  {
    if (!/\]\]\}$/) exit 1
    sub(/^.*"sampleAndControlNs":\[\[/, "")
    sub(/\]\]\}$/, "")
    if (split($0,pairs,/\],\[/)!=8192) exit 2
    for (i=1;i<=8192;i++) {
      if (split(pairs[i],values,",")!=2) exit 3
      if (values[1]!~/^[0-9]+$/ || values[2]!~/^[0-9]+$/) exit 5
      n=values[1]+0
      histogram[n]++
      if (n>1) misses++
      if (n>max) max=n
      if (values[2]+0>peak) peak=values[2]+0
    }
  }
  END {
    if (NR!=128 || !misses) exit 4
    for (k in histogram) {
      below=0
      for (v in histogram) if (v+0 <= k+0) below+=histogram[v]
      if (below*100>=99*NR*8192 && (!found || k+0<p99+0)) { p99=k; found=1 }
    }
    print misses, max, peak, p99
  }
' "$sweep"/*.jsonl > "$work/counts"
read -r misses slowest clock p99 < "$work/counts"
grep -qF '"misses":'"$misses"',' "$work/out"
grep -qF '"p99Ns":'"$p99"',"maxNs":'"$slowest"',' "$work/out"
grep -qF '"timerControlMaxNs":'"$clock"',' "$work/out"
./blast build bench/sweep.blast -o "$work/review" > /dev/null
"$work/review" "$sweep" 1 > "$work/rechecked"
cmp "$work/rechecked" "$sweep/summary.json"
cp "$sweep/17.jsonl" "$work/original"
sed '1s/"worstRow":[0-9]*/"worstRow":8192/' "$work/original" > "$sweep/17.jsonl"
if "$work/review" "$sweep" 1 > "$work/out" 2> "$work/error"; then exit 1; fi
test ! -s "$work/out"
grep -qF 'seed 17, run 1' "$work/error"
# Reject a valid-looking but contradictory report as well as invalid JSON.
reject_report() {
  sed "$1" "$work/original" > "$sweep/17.jsonl"
  if "$work/review" "$sweep" 1 > "$work/out" 2> "$work/error"; then exit 1; fi
  test ! -s "$work/out"
  grep -qF 'seed 17, run 1' "$work/error"
  grep -qF "$2" "$work/error"
}
reject_report '1s/"batchNsPerOp":{"mean":[0-9.]*/"batchNsPerOp":{"mean":-1/' 'batch mean'
reject_report '1s/"passed":false/"passed":true/' 'budget verdict'
reject_report '1s/"singleCallNs":{"mean":[0-9.]*/"singleCallNs":{"mean":-1/' 'single-call mean'
reject_report '1s/"run":1,/"run":1,"run":1,/' 'Duplicate object key'
reject_report '1s/"sampleAndControlNs":\[\[/"sampleAndControlNs":[[1,/' 'timing pair'
sed '16d' "$work/original" > "$sweep/17.jsonl"
if "$work/review" "$sweep" 1 > "$work/out" 2> "$work/error"; then exit 1; fi
test ! -s "$work/out"
grep -qF '16 runs' "$work/error"
cp bench/telemetry.blast bench/samples.blast bench/stats.blast "$work/"
reject_mutant() {
  ./blast build "$work/telemetry.blast" -o "$work/$1" > /dev/null
  result=0
  "$work/$1" 42 json measure 0 no > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -s "$work/out"
  grep -qF "$2" "$work/error"
}
sed 's/delta > limit/delta >= limit/' bench/sensor.blast > "$work/sensor.blast"
reject_mutant edge 'expected status 0 but got 4'
sed -E 's/return [1-4]$/return 0/' bench/sensor.blast > "$work/sensor.blast"
reject_mutant constant 'but got 0'
printf '%s\n' 'Telemetry sweep, raw observations, strict maximum, damaged reports and two classifier mutations passed.'
