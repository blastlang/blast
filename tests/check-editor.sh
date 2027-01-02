#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
export BLAST_NO_CACHE=1 BLAST_MEMORY_AUDIT=1
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-editor.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

./blast test --mutate --json compiler/src/driver/editor_tests.blast > "$work/mutations" || {
  cat "$work/mutations" >&2
  exit 1
}
for name in before packageName keyByte contains lock closesType endsStatement startsMatch collectionSubject comment; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/mutations"
  done
done
./blast test --mutate=entry --json compiler/src/driver/navigation.blast > "$work/navigation"
for name in 'Navigation.exportedFunction?' 'Navigation.namedExport?' 'Navigation.alias?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/navigation"
  done
done
./blast test --mutate=entry --json compiler/src/driver/watch.blast > "$work/watch"
for name in 'Changes.affects?' 'watchReply?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/watch"
  done
done
./blast build tests/oracles/editor.blast -o "$work/client" >/dev/null
printf abc | "$work/client" chunks > "$work/out"
test ! -s "$work/out"

folder="$work/space 🪐"
mkdir -p "$folder/parts"
view="$(cd "$work" && pwd -P)/project 🪐"
ln -s "space 🪐" "$view"
printf '%s\n' '[package]' 'name = "editor"' 'entry = "app.blast"' > "$folder/dependencies.toml"
printf 'print(0)\n' > "$work/app"
cat > "$work/people" <<'BLAST'
export type User
  name: text
end

export func greet(who: User): text
  return who.name
end
BLAST
cp "$work/app" "$folder/app.blast"
cp "$work/people" "$folder/people.blast"

i=0
while [ "$i" -lt 128 ]; do
  printf 'export func score%s(n: int): int\n  return n + %s\nend\n' "$i" "$i" > "$folder/parts/p$i.blast"
  i=$((i+1))
done
cp "$folder/parts/p127.blast" "$work/last"

run_editor_session() {
  "$work/client" send "$1" "$2" > "$work/input"
  ./blast lsp < "$work/input" > "$work/output" 2> "$work/error" || {
    cat "$work/error" >&2
    exit 1
  }
  test ! -s "$work/error" || { cat "$work/error" >&2; exit 1; }
  "$work/client" check "$1" "$2" < "$work/output"
}

cp -R examples/workspace "$folder/workspace"
for mode in award-open award-closed award-plain workspace-uses package-rename simple-package-rename; do
  run_editor_session "$mode" "$view/workspace"
  diff -r examples/workspace "$folder/workspace"
done

# Check the same edit on disk. The workspace lock and unrelated packages stay valid.
award=packages/players/src/lib.blast
sed -e '/^  rejected(reason: AwardError)$/a\
  pending
' -e '/^      rejected(reason) => nil$/a\
      pending => nil
' "examples/workspace/$award" > "$folder/workspace/$award"

check_pending() {
  result=0
  ./blast check --frozen --json --package "$1" "$folder/workspace" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" || exit 1
  grep -Fq '"file":"apps/'"$1"'/src/'"$2"'.blast","stage":"types"' "$work/error"
  grep -Fq '"code":"BLAST_MATCH","severity":"error","message":"The match on Award must also handle pending."' "$work/error"
  grep -Fq '"line":'"$3"',"column":'"$4"'},"end":' "$work/error"
}
check_pending player-cli main 19 5
check_pending player-api main 20 12
check_pending time-trial season 63 22
result=0
./blast check --workspace --frozen "$folder/workspace" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
cat <<'ERRORS' | cmp - "$work/error"
player-api · apps/player-api/src/main.blast:20:12 · BLAST_MATCH · The match on Award must also handle pending.
player-api · apps/player-api/src/main.blast:39:3 · BLAST_MATCH · The match on Award must also handle pending.
player-cli · apps/player-cli/src/main.blast:19:5 · BLAST_MATCH · The match on Award must also handle pending.
time-trial · apps/time-trial/src/season.blast:63:22 · BLAST_MATCH · The match on Award must also handle pending.
3 of 7 packages failed.
ERRORS
result=0
./blast check --frozen --workspace --json "$folder/workspace" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/out" || exit 1
./blast tests/oracles/workspace.blast pending < "$work/error"
for member in players race-cli; do
  ./blast check --frozen --package "$member" "$folder/workspace" > /dev/null
done
cp "examples/workspace/$award" "$folder/workspace/$award"
for member in player-cli player-api time-trial; do
  ./blast check --frozen --package "$member" "$folder/workspace" > /dev/null
done
diff -r examples/workspace "$folder/workspace"

for mode in independent watch watch-denied versioned fallback project uses rename simple-rename predicate-rename type-rename constant-rename completion cases locals blocks files imports drafts constants standard calls offsets unfinished; do
  run_editor_session "$mode" "$view"
  cmp "$work/app" "$folder/app.blast"
  cmp "$work/people" "$folder/people.blast"
  cmp "$work/last" "$folder/parts/p127.blast"
  test ! -e "$folder/parts/draft.blast"
  test ! -e "$folder/dependencies.lock"
done

# A malformed body with a known length is recoverable. Without a valid
# frame boundary the server must stop before consuming any more messages.
bad_frame() {
  result=0
  printf '%b' "$1" | ./blast lsp > "$work/output" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/output" &&
    grep -Fq "BLAST_FAILURE · $2" "$work/error" || {
      cat "$work/error" >&2
      exit 1
    }
}
bad_frame 'Content-Length: 1\r\nContent-Length: 1\r\n\r\nx' 'Duplicate Content-Length.'
bad_frame 'Content-Length: -1\r\n\r\n' 'Invalid Content-Length.'
bad_frame 'Content-Length: 16777217\r\n\r\n' 'Expected an editor message of at most 16 MiB.'
bad_frame 'Content-Length: 2\r\n' 'Incomplete editor message header.'
bad_frame 'Content-Length: 5\r\n\r\n{}' 'Incomplete editor message body.'
bad_frame "$(awk 'BEGIN { for (i=0;i<8193;i++) printf "a" }')" 'Editor message header exceeds 8 KiB.'

./blast lsp </dev/null > "$work/output" 2> "$work/error"
test ! -s "$work/output"
test ! -s "$work/error"
printf '%s\n' 'Editor buffers, completion, signature help, navigation and verified actions passed.'
