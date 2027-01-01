#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
blast_link_settings
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-tensors.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1 BLAST_DIAGNOSTICS=text

./blast test bench/matrices.blast
./blast test tests/compiler/tensor.blast
./blast test tests/compiler/tensor-arithmetic.blast
./blast test tests/compiler/tensor-reductions.blast
./blast test tests/compiler/tensor-probabilities.blast
./blast test --mutate --json library/tolerance.blast > "$work/gradients"
for value in true false; do
  grep -Fq '"name":"near?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/gradients"
done
./blast test --mutate --json examples/digits.blast > "$work/bars"
for value in true false; do
  grep -Fq '"name":"validBars?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/bars"
done

cp tests/oracles/tensor.blast examples/display.blast "$work/"
./blast build "$work/tensor.blast" -o "$work/direct" > /dev/null
./blast build --emit c "$work/tensor.blast" -o "$work/portable.c" > /dev/null
cc -std=c11 -O2 -fno-strict-aliasing "$work/portable.c" $blast_link -o "$work/portable"

for program in direct portable; do
  "$work/$program" > "$work/report"
  grep -Fq '"batch":128,"scores":1280,"limit":33840,' "$work/report"
  "$work/$program" 8192 > "$work/large"
  grep -Fq '"batch":8192,"scores":81920,"limit":2033712,' "$work/large"
done

# Leave the reference strings alone. Turn off the top bar of zero in the model.
sed 's/0b1111110,/0b0111110,/' examples/display.blast > "$work/display.blast"
result=0
./blast "$work/tensor.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
grep -Fq 'BLAST_FAILURE · Row 0, digit 0, expected 1, got 2.' "$work/error"

./blast build examples/digits.blast -o "$work/digits" > /dev/null
"$work/digits" 1111111 0000001 > "$work/actual"
printf '%s\n' '{"pattern":"1111111","candidates":[8],"score":7}' \
  '{"pattern":"0000001","candidates":[1,4],"score":4}' > "$work/want"
cmp "$work/want" "$work/actual"

result=0
"$work/digits" 1111111 110a110 > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
grep -Fq 'Use seven bars per digit, each 0 or 1.' "$work/error"
printf '%s\n' 'Tensor shapes, inference scores and managed storage checks passed.'

./blast test --mutate --json examples/classifier.blast > "$work/classifier-tests"
for value in true false; do
  grep -Fq '"name":"validFeatures?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/classifier-tests"
done

cat > "$work/training.jsonl" <<'DATA'
{"features":[1,0,0],"label":"red"}
{"features":[0,1,0],"label":"green"}
{"features":[0,0,1],"label":"blue"}
{"features":[0.5,0,0],"label":"red"}
{"features":[0,0.5,0],"label":"green"}
{"features":[0,0,0.5],"label":"blue"}
DATA
cat > "$work/held.jsonl" <<'DATA'
{"features":[0.7,0.15,0.1]}
{"features":[0.1,0.1,0.5]}
{"features":[0.15,0.65,0.1]}
DATA

# Three full batches and a tail, with a different label order in each batch.
awk '{ line[NR] = $0 } END { for (i = 0; i < 195; i++) print line[i % 3 + 1] }' \
  "$work/held.jsonl" > "$work/probes.jsonl"
./blast build examples/classify.blast -o "$work/learn" > /dev/null
./blast build --emit c examples/classify.blast -o "$work/learn.c" > /dev/null
cc -std=c11 -O2 -fno-strict-aliasing "$work/learn.c" $blast_link -o "$work/learn-portable"
./blast build tests/oracles/classifier.blast -o "$work/verify" > /dev/null
for learner in learn learn-portable; do
  model="$work/$learner.json"
  "$work/$learner" train "$work/training.jsonl" "$model" > "$work/report"
  for reader in learn learn-portable; do
    "$work/$reader" predict "$model" "$work/probes.jsonl" > "$work/guesses"
    "$work/verify" "$work/report" "$model" "$work/guesses"
  done
done

rejected() {
  message=$1
  shift
  result=0
  "$@" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" || exit 1
  grep -Fq "BLAST_FAILURE · $message" "$work/error"
}

sed '1s/"red"/"blue"/' "$work/guesses" > "$work/wrong"
rejected 'Wrong prediction on row 1.' "$work/verify" "$work/report" "$model" "$work/wrong"
cp "$model" "$work/saved"
rejected 'The destination already exists.' "$work/learn" train "$work/training.jsonl" "$model"
cmp "$model" "$work/saved"
sed 's/"red","green"/"red","red"/' "$model" > "$work/duplicate"
rejected 'Expected 2 to 64 distinct nonempty labels.' "$work/learn" predict "$work/duplicate" "$work/held.jsonl"
sed '2s/0,1,0/0,1/' "$work/training.jsonl" > "$work/short.jsonl"
rejected 'Expected 3 features from -1 to 1 in row 2.' "$work/learn" train "$work/short.jsonl" "$work/absent"
awk 'NR == 1 { for (i = 0; i < 4097; i++) print; print "!"; exit }' "$work/training.jsonl" > "$work/extra"
rejected 'Use at most 4096 training samples.' "$work/learn" train "$work/extra" "$work/absent"
awk 'NR == 1 { printf "%-8192s\r\n", $0; next } { print }' "$work/held.jsonl" > "$work/exact"
awk 'NR == 1 { printf "%-8193s\n", $0; exit }' "$work/held.jsonl" > "$work/over"
head -n 3 "$work/guesses" > "$work/first-three"
for learner in learn learn-portable; do
  "$work/$learner" predict "$model" "$work/exact" > "$work/accepted"
  cmp "$work/accepted" "$work/first-three"
  result=0
  "$work/$learner" predict "$model" "$work/over" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out"
  grep -Fq BLAST_LINE_LIMIT "$work/error"
done
test ! -e "$work/absent"
printf '%s\n' 'Class weights, biases, loss and 195 held-out predictions per build pair passed.'
