#!/bin/sh
# The compiler supplies the count and mutation identifiers. Run every
# variant in its own process. A runtime error cannot stand in for an assertion.
set -eu
dir=$1
mode=$2
source=$3
json=$4
action=$5
file=$(cat "$dir/input.file")
names=$(cat "$dir/input.names")
program="$dir/program"
report="$dir/input.tests"
test -s "$report"
exec 3<"$report"
read -r count <&3
report_start() {
  printf '{"schema":1,"stage":"%s","ok":%s,"file":%s,"source":"%s","testCount":%s,"tests":%s,' "$action" "$1" "$file" "$source" "$count" "$names"
  if [ "$action" = verify ]; then printf '"build":"native",'; fi
  if [ "$mode" = challenge-entry ]; then printf '"mutationScope":"entry",'; fi
}
status=0
# Keep file fixtures outside the project and independent across variants.
export BLAST_TEST_DIR="$dir/fixtures"
mkdir "$BLAST_TEST_DIR"
if [ "$json" = yes ]; then
  BLAST_DIAGNOSTICS=json "$program" 3<&- >"$dir/output" 2>"$dir/errors" || status=$?
  if [ "$status" != 0 ]; then
    last=$(tail -n 1 "$dir/errors")
    case "$last" in
      '{"schema":1,"stage":"runtime","code":'*'"source":"'"$source"'"'*) ;;
      *) last='{"code":"BLAST_TEST_PROCESS","message":"Test process failed without a diagnostic."}' ;;
    esac
    report_start false
    printf '"mutations":[],"failure":%s}\n' "$last"
    exit 1
  fi
else
  "$program" 3<&-
  printf '%s test block(s) passed.\n' "$count"
fi

ok=true
comma=
: >"$dir/results"
if [ "$mode" = challenge ] || [ "$mode" = challenge-entry ]; then
  while read -r index name value site <&3; do
    status=0
    export BLAST_TEST_DIR="$dir/fixtures-$index"
    mkdir "$BLAST_TEST_DIR"
    BLAST_DIAGNOSTICS=json "$program" "$index" 3<&- >"$dir/output" 2>"$dir/errors" || status=$?
    last=$(tail -n 1 "$dir/errors")
    verdict=wrong_failure
    failure=null
    if [ "$status" = 0 ]; then
      verdict=survived
    elif [ "$status" = 1 ]; then
      case "$last" in
        '{"schema":1,"stage":"runtime","code":"BLAST_ASSERT",'*'"source":"'"$source"'","frames":[{"function":'*)
          verdict=caught
          failure=$last ;;
        '{"schema":1,"stage":"runtime","code":'*'"source":"'"$source"'"'*) failure=$last ;;
      esac
    fi
    if [ "$verdict" != caught ]; then ok=false; fi
    if [ "$json" = no ]; then
      printf '  %s returning %s · %s%s\n' "$name" "$value" "$verdict" "${site:+ · $site}"
      if [ "$verdict" = wrong_failure ]; then cat "$dir/errors" >&2; fi
    else
      printf '%s{"name":"%s","returns":%s,"verdict":"%s","failure":%s,"definition":%s}' \
        "$comma" "$name" "$value" "$verdict" "$failure" "${site:-null}" >>"$dir/results"
    fi
    comma=,
  done
  if [ -z "$comma" ]; then
    if [ "$json" = yes ]; then
      report_start false
      printf '"mutations":[],"failure":{"code":"BLAST_NO_MUTATIONS","message":"No Boolean functions to challenge."}}\n'
    else
      printf '%s\n' 'No Boolean functions to challenge.' >&2
    fi
    exit 1
  fi
fi
if [ "$json" = yes ]; then
  report_start "$ok"
  printf '"mutations":['
  cat "$dir/results"
  printf ']}\n'
fi
[ "$ok" = true ]
