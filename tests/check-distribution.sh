#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-distribution.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
toolchain="$work/source distribution"
./blast dist "$toolchain"
./blast build tools/guides.blast -o "$work/guides" >/dev/null
(cd "$toolchain" && "$work/guides" . docs)
cmp LICENSE "$toolchain/LICENSE"
cmp library/unicode/LICENSE.txt "$toolchain/library/unicode/LICENSE.txt"
cmp library/unicode/data.blast "$toolchain/library/unicode/data.blast"
cmp library/unicode/forms.blast "$toolchain/library/unicode/forms.blast"
cmp library/unicode/boundaries.blast "$toolchain/library/unicode/boundaries.blast"
cmp tools/unicode.blast "$toolchain/tools/unicode.blast"
cmp tools/unicode-data.blast "$toolchain/tools/unicode-data.blast"
cmp tools/unicode-forms.blast "$toolchain/tools/unicode-forms.blast"
cmp tools/unicode-graphemes.blast "$toolchain/tools/unicode-graphemes.blast"
cmp tools/check-unicode.blast "$toolchain/tools/check-unicode.blast"
grep -Fxq 'MIT License' "$toolchain/LICENSE"
grep -qF '[MIT License](LICENSE)' "$toolchain/README.md"
cmp SECURITY.md "$toolchain/SECURITY.md"
grep -qF '[security policy](SECURITY.md)' "$toolchain/README.md"
for source in compiler/src/main.blast compiler/src/*/*.blast library/*.blast library/calendar/*.blast library/formats/*.blast library/regex/*.blast \
              bench/*.blast tests/oracles/folding.blast tests/oracles/series.blast tests/oracles/slices.blast tests/oracles/json.blast tests/oracles/optionals.blast tests/oracles/records.blast tests/oracles/choices.blast tests/oracles/counts.blast tests/oracles/sums.blast tests/oracles/matrices.blast tests/oracles/signal.blast tests/oracles/quantiles.blast tests/oracles/expressions.blast tests/oracles/pixels.blast tests/oracles/sets.blast tests/oracles/tables.blast tests/oracles/storage.blast tests/oracles/calls.blast tests/oracles/exact.blast tests/oracles/floats.blast tests/oracles/streams.blast tests/oracles/imports.blast \
              examples/classifier.blast examples/classify.blast tests/oracles/classifier.blast tests/oracles/workspace.blast \
              tests/oracles/record-defaults.blast \
              tools/crypto.blast tests/check-ui.sh tests/ui/*/*.blast tests/ui/*/*.stderr; do
  cmp "$source" "$toolchain/$source"
done
test ! -e "$toolchain/tools/guides.blast"
test ! -e "$toolchain/tools/layers.blast"
result=0
./blast dist "$toolchain" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 2
grep -qF 'fresh destination' "$work/error"
cd "$toolchain"
test ! -e out/blastc
rmdir out
find . -type l > "$work/links"
test ! -s "$work/links"
find . -type f > "$work/files"
while IFS= read -r file; do
  case "$file" in
    ./bootstrap/seed/darwin-arm64.s.gz|./bootstrap/seed/darwin-x86_64.s.gz) ;;
    ./bootstrap/seed/linux-aarch64.s.gz|./bootstrap/seed/linux-x86_64.s.gz) ;;
    ./blast|./LICENSE|./bootstrap/seed/sha256|./tests/ui/*/*.stderr|*.blast|*.sh|*.md|*.toml|*.lock|*.txt) ;;
    *) printf 'Unexpected distribution file %s\n' "$file" >&2; exit 1 ;;
  esac
done < "$work/files"
mkdir "$work/other-fixtures"
printf 'print(0);\n' > "$work/other-fixtures/sample.blast"
ln -s "$work/other-fixtures" tests/ui/linked
result=0
./blast dist "$work/linked-copy" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq 'symbolic link in the source path at tests/ui/linked' "$work/error"
test ! -e "$work/linked-copy"
unlink tests/ui/linked
if [ "$(uname -s)" = Darwin ]; then PATH=/usr/bin:/bin; export PATH; fi
mkdir "$work/user"
native() {
  env -i PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" HOME="$work/user" ./blast "$@"
}
mkdir "$work/elsewhere"
ln -s "$work/elsewhere" out
for command in bootstrap run self-test; do
  case "$command" in
    bootstrap) set -- bootstrap -o out/blastc ;;
    run) set -- examples/hello.blast ;;
    self-test) set -- self-test ;;
  esac
  result=0
  native "$@" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 2
  grep -qF 'symbolic link' "$work/error"
  test ! -e "$work/elsewhere/blastc"
done
unlink out
mkdir out
ln -s /usr/bin/false out/blastc
result=0
native examples/hello.blast > "$work/out" 2> "$work/error" || result=$?
test "$result" = 2
grep -qF 'symbolic link' "$work/error"
test -L out/blastc
unlink out/blastc
rmdir out
result=0
native bootstrap -o missing/blastc > "$work/out" 2> "$work/error" || result=$?
test "$result" = 2
grep -qF 'output directory' "$work/error"
test ! -e missing
cp bootstrap/seed/sha256 "$work/digest"
printf 'invalid\n' > bootstrap/seed/sha256
result=0
native bootstrap -o out/blastc > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
test ! -e out/blastc
grep -qF 'recorded digest' "$work/error"
result=0
native examples/hello.blast > "$work/out" 2> "$work/error" || result=$?
test "$result" = 2
grep -qF 'Invalid bootstrap seed digest' "$work/error"
cp "$work/digest" bootstrap/seed/sha256
test ! -e out
# Corruption on another platform must fail before any compiler runs.
for target in darwin-arm64 darwin-x86_64 linux-aarch64 linux-x86_64; do
  archive="bootstrap/seed/$target.s.gz"
  mv "$archive" "$work/clean.gz"
  printf '.text\n' | gzip -n -c > "$archive"
  result=0
  native bootstrap -o out/blastc > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  test ! -e out
  grep -qF 'recorded digest' "$work/error"
  mv "$work/clean.gz" "$archive"
done
native bootstrap --json --check-seed -o out/blastc > "$work/report" || {
  cat "$work/report" >&2
  exit 1
}
test "$(wc -l < "$work/report" | tr -d ' ')" = 1
grep -qF '"nativeObjectsMatch":true' "$work/report"
grep -qF '"seedSha256":"'"$(cat "$work/digest")"'"' "$work/report"
cat "$work/report"

# The launcher must not pick up an unrelated compiler left by a checkout.
# Two commands can install the same verified seed without a partial read.
mv out/blastc "$work/explicit"
cp /usr/bin/false out/blastc
. ./bootstrap/platform.sh
cached=$(unset BLASTC; blast_compiler_path "$PWD")
test "$cached" = "$PWD/out/blastc-$blast_host-$(cat "$work/digest")"
ln -s /usr/bin/false "$cached"
result=0
native examples/hello.blast > "$work/out" 2> "$work/error" || result=$?
test "$result" = 2
grep -qF 'symbolic link' "$work/error"
unlink "$cached"
printf 'Hello, World!\n' > "$work/want"
BLASTC="$work/explicit" ./blast examples/hello.blast > "$work/out"
cmp "$work/want" "$work/out"
test ! -e "$cached"
native examples/hello.blast > "$work/first" &
one=$!
native examples/hello.blast > "$work/second" &
two=$!
wait "$one"
wait "$two"
cmp "$work/want" "$work/first"
cmp "$work/want" "$work/second"
cmp /usr/bin/false out/blastc
test -x "$cached"
test ! -L "$cached"
test -z "$(find out -name '.bootstrap.*')"
printf '%064d\n' 0 > bootstrap/seed/sha256
result=0
native examples/hello.blast > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
grep -qF 'recorded digest' "$work/error"
test ! -e "out/blastc-$blast_host-$(cat bootstrap/seed/sha256)"
cp "$work/digest" bootstrap/seed/sha256
native check --frozen compiler
native build --frozen compiler -o "$work/rebuilt"
cmp "$work/explicit" "$work/rebuilt"
native examples/hello.blast > "$work/out"
cmp "$work/out" "$work/want"
native self-test
native bench kernels --json > "$work/series"
grep -qF '"language":"blast"' "$work/series"
result=0
native bench kernels --compare "$work/no-fixtures" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 2
test ! -e "$work/no-fixtures"
grep -qF 'BLAST_KERNEL_REFERENCES' "$work/error"
mkdir "$work/changed fixtures"
printf '%s\n' 'changed' > "$work/changed fixtures/kernels.rs"
result=0
env -i PATH="$PATH" HOME="$work/user" BLAST_KERNEL_REFERENCES="$work/changed fixtures" \
  ./blast bench kernels --compare "$work/invalid" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 2
test ! -e "$work/invalid"
grep -qF 'kernels.rs differs from the recorded source' "$work/error"
native bench files --json > "$work/result"
grep -qF '"checkedBatchesPerMode":54' "$work/result"
grep -qF '"allocations":0,"bufferCopies":0,"liveDelta":0' "$work/result"
native bench text --json > "$work/series"
compiler_digest=$(blast_digest < "$cached")
grep -qF '"compiler":"Blast '"$compiler_digest"'"' "$work/series"
grep -qF '"flags":"Blast native objects, system linker"' "$work/series"
native build tests/oracles/text.blast -o "$work/verify-text" > /dev/null
verify="$work/verify-text"
"$verify" < "$work/series"
reject_series() {
  sed "$1" "$work/series" > "$work/edited"
  result=0
  "$verify" < "$work/edited" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1
  grep -Fq "$2" "$work/error"
}
reject_series 's/"mean":[0-9.]*/"mean":-1/' 'reported mean'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'
reject_series 's/"observations":\[/"observations":[0,/' 'four warmups'
reject_series 's/"mixed index"/"four-byte index"/' 'Unexpected text workload'
reject_series 's/"mixed window","inputBytes":1048576/"mixed window","inputBytes":1/' 'Unexpected text workload'
native bench replay --json > "$work/series"
native build tests/oracles/replay.blast -o "$work/verify-replay" > /dev/null
verify="$work/verify-replay"
"$verify" < "$work/series"
reject_series 's/"workers":[0-9]*/"workers":0/' 'Unexpected group size'
reject_series 's/"allocations":0/"allocations":1/' 'allocated or copied'
reject_series 's/"bufferCopies":0/"bufferCopies":1/' 'allocated or copied'
reject_series 's/"rows":4096/"rows":4095/' 'Unexpected replay workload'
native bench ordering --json > "$work/series"
native build tests/oracles/ordering.blast -o "$work/verify-ordering" > /dev/null
verify="$work/verify-ordering"
"$verify" < "$work/series"
reject_series 's/"mean":[0-9.]*/"mean":-1/' 'reported mean'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'
reject_series 's/"observations":\[/"observations":[0,/' 'four warmups'
reject_series 's/"rows":65536/"rows":65535/' 'Unexpected ordering workload'
reject_series 's/"name":"sortBy"/"name":"sort"/' 'Unexpected operation'
reject_series 's/"allocations":0/"allocations":1/' 'Unique indexed writes'
reject_series 's/"bufferCopies":0/"bufferCopies":1/' 'invalid copy count'
reject_series 's/"resultBytes":[1-9][0-9]*/"resultBytes":0/' 'incomplete list storage'

native bench tables --json > "$work/series"
native build tests/oracles/tables.blast -o "$work/verify-tables" > /dev/null
verify="$work/verify-tables"
"$verify" < "$work/series"
reject_series 's/"rows":32768/"rows":32767/' 'Unexpected table input length'
reject_series 's/"name":"insertText"/"name":"insertInt"/' 'Unexpected table operation'
reject_series 's/"resultBytes":[1-9][0-9]*/"resultBytes":0/' 'incomplete table storage'
reject_series 's/"bufferCopies":0/"bufferCopies":51/' 'snapshots'

native bench calls --json > "$work/series"
native build tests/oracles/calls.blast -o "$work/verify-calls" > /dev/null
verify="$work/verify-calls"
"$verify" < "$work/series"
reject_series 's/"rows":150000/"rows":149999/' 'Unexpected call count'
reject_series 's/"name":"cached scalar"/"name":"unknown"/' 'Unexpected call workload'
reject_series 's/"allocations":0/"allocations":1/' 'A repeated call allocated'
reject_series 's/"bufferCopies":0/"bufferCopies":1/' 'A repeated call allocated'
reject_series 's/"resultBytes":0/"resultBytes":1/' 'A repeated call allocated'

native bench exact --json > "$work/series"
native build tests/oracles/exact.blast -o "$work/verify-exact" > /dev/null
verify="$work/verify-exact"
"$verify" < "$work/series"
reject_series 's/"rows":20000/"rows":19999/' 'Unexpected exact arithmetic workload length'
reject_series 's/"name":"large"/"name":"round"/' 'Unexpected exact arithmetic operation'
reject_series 's/"allocations":0/"allocations":20000/' 'exact arithmetic workload allocated'
reject_series 's/"allocations":51/"allocations":0/' 'exact arithmetic workload allocated'
reject_series 's/"allocations":51/"allocations":1020000/' 'exact arithmetic workload allocated'
reject_series 's/"bufferCopies":0/"bufferCopies":1/' 'exact arithmetic workload allocated'
reject_series 's/"resultBytes":0/"resultBytes":1/' 'exact arithmetic workload allocated'

native bench floats --json > "$work/series"
native build tests/oracles/floats.blast -o "$work/verify-floats" > /dev/null
verify="$work/verify-floats"
"$verify" < "$work/series"
reject_series 's/"rows":8191/"rows":8190/' 'Unexpected float workload length'
reject_series 's/"name":"long"/"name":"price"/' 'Unexpected float workload'
reject_series 's/"name":"difference"/"name":"dot"/' 'Unexpected float workload'
reject_series 's/"allocations":0/"allocations":1/' 'Unexpected float allocation count'
reject_series 's/"allocations":417741/"allocations":0/' 'Unexpected float allocation count'
reject_series 's/"allocations":0/"allocations":1/6' 'Unexpected float allocation count'
reject_series 's/"bufferCopies":0/"bufferCopies":1/' 'float workload copied'
reject_series 's/"resultBytes":0/"resultBytes":1/' 'float workload copied'

native bench streams --json > "$work/series"
native build tests/oracles/streams.blast -o "$work/verify-streams" > /dev/null
verify="$work/verify-streams"
"$verify" < "$work/series"
reject_series 's/"bytes":2097152/"bytes":4096/' 'Unexpected stream input size'
reject_series 's/"name":"chunks"/"name":"long"/' 'Unexpected stream operation'
reject_series 's/"allocations":3342438/"allocations":0/' 'Unexpected stream allocation count'
reject_series 's/"allocations":1785/"allocations":1734/' 'Unexpected stream allocation count'
reject_series 's/"bufferCopies":0/"bufferCopies":1/' 'stream copied'
reject_series 's/"resultBytes":0/"resultBytes":1/' 'stream copied'

native bench imports --json > "$work/series"
native build tests/oracles/imports.blast -o "$work/verify-imports" > /dev/null
verify="$work/verify-imports"
"$verify" < "$work/series"
reject_series 's/"rows":8192/"rows":8191/' 'Expected 8,192 invoices'
reject_series 's/"name":"streamCSV"/"name":"batchCSV"/' 'Unexpected invoice import operation'
reject_series 's/"allocations":[0-9]*/"allocations":0/' 'Unexpected invoice import allocation count'
reject_series 's/"allocations":[0-9]*/"allocations":9999999/4' 'Unexpected invoice import allocation count'
reject_series 's/"bufferCopies":0/"bufferCopies":1/' 'invoice import copied'
reject_series 's/"resultBytes":0/"resultBytes":1/' 'invoice import copied'
reject_series 's/"mean":[0-9.]*/"mean":-1/' 'reported mean'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench storage --json > "$work/series"
native build tests/oracles/storage.blast -o "$work/verify-storage" > /dev/null
verify="$work/verify-storage"
"$verify" < "$work/series"
reject_series 's/"rows":150000/"rows":149999/' 'Unexpected storage input length'
reject_series 's/"name":"grow"/"name":"map"/' 'Unexpected storage operation'
reject_series 's/"allocations":[0-9][0-9]*/"allocations":52/' 'Unexpected storage allocation count'
reject_series 's/"allocations":0/"allocations":51/' 'Unexpected storage allocation count'
reject_series 's/"bufferCopies":51/"bufferCopies":0/' 'wrong number of buffers'
reject_series 's/"resultBytes":0/"resultBytes":1/' 'retained a result'

native bench json --json > "$work/series"
native build tests/oracles/json.blast -o "$work/verify-json" > /dev/null
verify="$work/verify-json"
"$verify" < "$work/series"
reject_series 's/"rows":2048/"rows":2047/' 'Unexpected JSON record count'
reject_series 's/"name":"decode"/"name":"validate"/' 'Unexpected JSON operation'
reject_series 's/"resultBytes":[1-9][0-9]*/"resultBytes":0/' 'complete JSON result'
reject_series 's/"allocations":[0-9]*/"allocations":104448/' 'per-record storage'
reject_series 's/"allocations":[0-9]*/"allocations":1566720/2' 'Validating short keys allocated additional per-record storage'
reject_series 's/"allocations":[0-9]*/"allocations":1683/2' 'Validating short keys allocated additional per-record storage'
reject_series 's/"bufferCopies":[0-9]*/"bufferCopies":102/2' 'Validating short keys allocated additional per-record storage'
reject_series 's/"allocations":[0-9]*/"allocations":1566720/3' 'allocation budget'
reject_series 's/"p95":[0-9]*/"p95":-1/' 'reported rank'

native bench optionals --json > "$work/series"
native build tests/oracles/optionals.blast -o "$work/verify-optionals" > /dev/null
verify="$work/verify-optionals"
"$verify" < "$work/series"
reject_series 's/"rows":100000/"rows":99999/' 'Unexpected optional workload'
reject_series 's/"name":"ranges"/"name":"lookups"/' 'Unexpected optional operation'
reject_series 's/"allocations":0/"allocations":51/' 'allocated, copied or retained'
reject_series 's/"bufferCopies":0/"bufferCopies":51/2' 'allocated, copied or retained'
reject_series 's/"resultBytes":0/"resultBytes":1/' 'allocated, copied or retained'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench signal --json > "$work/series"
native build tests/oracles/signal.blast -o "$work/verify-signal" > /dev/null
verify="$work/verify-signal"
"$verify" < "$work/series"
reject_series 's/"rows":4096/"rows":2048/' 'Unexpected signal length'
reject_series 's/"name":"frame"/"name":"single"/' 'Unexpected signal operation'
reject_series 's/"allocations":204/"allocations":205/' 'Unexpected signal storage'
reject_series 's/"allocations":306/"allocations":305/' 'Unexpected signal storage'
reject_series 's/"bufferCopies":0/"bufferCopies":1/2' 'Unexpected signal storage'
reject_series 's/"resultBytes":0/"resultBytes":1/' 'Unexpected signal storage'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench matrices --json > "$work/series"
native build tests/oracles/matrices.blast -o "$work/verify-matrices" > /dev/null
verify="$work/verify-matrices"
"$verify" < "$work/series"
reject_series 's/"rows":4096/"rows":4095/' 'Unexpected matrix workload'
reject_series 's/"name":"paired"/"name":"short"/' 'Unexpected matrix operation'
reject_series 's/"allocations":153/"allocations":152/2' 'Expected three allocations'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench quantiles --json > "$work/series"
native build tests/oracles/quantiles.blast -o "$work/verify-quantiles" > /dev/null
verify="$work/verify-quantiles"
"$verify" < "$work/series"
reject_series 's/"rows":65536/"rows":7/' 'Unexpected quantile workload'
reject_series 's/"name":"ordered"/"name":"ties"/' 'Unexpected quantile operation'
reject_series 's/"allocations":[0-9]*/"allocations":52/1' 'Unexpected quantile storage'
reject_series 's/"bufferCopies":[0-9]*/"bufferCopies":1/5' 'Unexpected quantile storage'
reject_series 's/"resultBytes":0/"resultBytes":1/6' 'Unexpected quantile storage'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench counts --json > "$work/series"
native build tests/oracles/counts.blast -o "$work/verify-counts" > /dev/null
verify="$work/verify-counts"
"$verify" < "$work/series"
reject_series 's/"rows":131072/"rows":7/' 'Unexpected count workload'
reject_series 's/"name":"equal"/"name":"remainder"/' 'Unexpected count operation'
reject_series 's/"name":"absent"/"name":"selected"/' 'Unexpected count operation'
reject_series 's/"allocations":0/"allocations":1/5' 'allocated, copied or retained'
reject_series 's/"bufferCopies":0/"bufferCopies":1/2' 'allocated, copied or retained'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench sums --json > "$work/series"
native build tests/oracles/sums.blast -o "$work/verify-sums" > /dev/null
verify="$work/verify-sums"
"$verify" < "$work/series"
reject_series 's/"rows":131072/"rows":7/' 'Unexpected sum workload'
reject_series 's/"name":"cancellation"/"name":"signed"/' 'Unexpected sum operation'
reject_series 's/"name":"debit"/"name":"credit"/' 'Unexpected sum operation'
reject_series 's/"name":"capturedHigh"/"name":"capturedLow"/' 'Unexpected sum operation'
reject_series 's/"allocations":0/"allocations":2/10' 'allocated, copied or retained'
reject_series 's/"allocations":0/"allocations":1/7' 'allocated, copied or retained'
reject_series 's/"bufferCopies":0/"bufferCopies":1/4' 'allocated, copied or retained'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench choices --json > "$work/series"
native build tests/oracles/choices.blast -o "$work/verify-choices" > /dev/null
verify="$work/verify-choices"
"$verify" < "$work/series"
reject_series 's/"rows":131072/"rows":131073/' 'Unexpected choice workload'
reject_series 's/"name":"mixed"/"name":"alternating"/' 'Unexpected choice operation'
reject_series 's/"allocations":0/"allocations":1/2' 'allocated, copied or retained'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench slices --json > "$work/series"
native build tests/oracles/slices.blast -o "$work/verify-slices" > /dev/null
verify="$work/verify-slices"
"$verify" < "$work/series"
reject_series 's/"rows":4096/"rows":4097/' 'Unexpected slice workload'
reject_series 's/"name":"middle"/"name":"windows"/' 'Unexpected slice operation'
reject_series 's/"name":"pages"/"name":"narrow"/' 'Unexpected slice operation'
reject_series 's/"name":"narrow"/"name":"portions"/' 'Unexpected slice operation'
reject_series 's/"allocations":0/"allocations":1/3' 'allocated, copied or retained'
reject_series 's/"allocations":0/"allocations":1/4' 'allocated, copied or retained'
reject_series 's/"bufferCopies":0/"bufferCopies":1/5' 'allocated, copied or retained'

native bench records --json > "$work/series"
native build tests/oracles/records.blast -o "$work/verify-records" > /dev/null
verify="$work/verify-records"
"$verify" < "$work/series"
reject_series 's/"rows":100000/"rows":100001/' 'Unexpected record workload'
reject_series 's/"name":"returned"/"name":"carry"/' 'Unexpected record operation'
reject_series 's/"name":"updates"/"name":"construct"/' 'Unexpected record operation'
reject_series 's/"name":"transforms"/"name":"carry"/' 'Unexpected record operation'
reject_series 's/"allocations":0/"allocations":4080000/6' 'allocated, copied or retained'
reject_series 's/"allocations":0/"allocations":5100051/3' 'allocated, copied or retained'
reject_series 's/"bufferCopies":0/"bufferCopies":51/4' 'allocated, copied or retained'
reject_series 's/"bufferCopies":0/"bufferCopies":5100000/5' 'allocated, copied or retained'
reject_series 's/"resultBytes":0/"resultBytes":1/' 'allocated, copied or retained'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench expressions --json > "$work/series"
native build tests/oracles/expressions.blast -o "$work/verify-expressions" > /dev/null
verify="$work/verify-expressions"
"$verify" < "$work/series"
reject_series 's/"rows":1200/"rows":1199/' 'Unexpected expression workload'
reject_series 's/"name":"sales"/"name":"playback"/' 'Unexpected expression operation'
reject_series 's/"name":"adjustments"/"name":"sales"/' 'Unexpected expression operation'
reject_series 's/"allocations":0/"allocations":856800/3' 'allocated, copied or retained'
reject_series 's/"allocations":0/"allocations":51/2' 'allocated, copied or retained'
reject_series 's/"max":[0-9]*/"max":-1/' 'reported rank'

native bench pixels --json > "$work/series"
native build tests/oracles/pixels.blast -o "$work/verify-pixels" > /dev/null
verify="$work/verify-pixels"
"$verify" < "$work/series"
reject_series 's/"rows":65536/"rows":65535/' 'Unexpected pixel workload'
reject_series 's/"name":"pack565"/"name":"expand565"/' 'Unexpected pixel operation'
reject_series 's/"allocations":0/"allocations":51/2' 'allocated, copied or retained'
reject_series 's/"bufferCopies":0/"bufferCopies":1/' 'allocated, copied or retained'
reject_series 's/"resultBytes":0/"resultBytes":8/' 'allocated, copied or retained'
reject_series 's/"median":[0-9]*/"median":-1/' 'reported rank'

native bench sets --json > "$work/series"
native build tests/oracles/sets.blast -o "$work/verify-sets" > /dev/null
verify="$work/verify-sets"
"$verify" < "$work/series"
reject_series 's/"rows":65536/"rows":65535/' 'Unexpected set capacity'
reject_series 's/"name":"sparseBits"/"name":"fullSet"/' 'Unexpected set operation'
reject_series 's/"allocations":[1-9][0-9]*/"allocations":0/' 'construction counts'
reject_series 's/"bufferCopies":0/"bufferCopies":1/' 'unique set copied storage'
reject_series 's/"resultBytes":[0-9]*/"resultBytes":1/' 'Incomplete table storage'
reject_series 's/"resultBytes":[0-9]*/"resultBytes":8192/2' 'packed set footprint'
reject_series 's/"allocations":0/"allocations":51/' 'membership scan allocated'
reject_series 's/"resultBytes":0/"resultBytes":1/2' 'membership scan allocated'
reject_series 's/"median":[0-9]*/"median":-1/' 'reported rank'

native bench frames --json > "$work/series"
native build tests/oracles/frames.blast -o "$work/verify-frames" > /dev/null
verify="$work/verify-frames"
"$verify" < "$work/series"
reject_series 's/"consumed":9/"consumed":10/' 'Wrong simulated state'
reject_series 's/"delayed":115/"delayed":0/' 'Unexpected catch-up behavior'
reject_series 's/"frames":1440/"frames":1441/' 'Unexpected presentation schedule'
printf '%s\n' 'Clean native source distribution passed.'
