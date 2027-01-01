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

for mode in versioned fallback project uses rename simple-rename completion cases blocks files imports drafts constants standard calls offsets; do
  "$work/client" send "$mode" "$view" > "$work/input"
  ./blast lsp < "$work/input" > "$work/output" 2> "$work/error" || {
    cat "$work/error" >&2
    exit 1
  }
  test ! -s "$work/error" || { cat "$work/error" >&2; exit 1; }
  "$work/client" check "$mode" "$view" < "$work/output"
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
