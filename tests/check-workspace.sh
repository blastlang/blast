#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-workspace.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
reject() {
  code=$1
  action=$2
  shift 2
  result=0
  ./blast "$action" --json "$@" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" && grep -qF '"code":"'"$code"'"' "$work/error" || {
    printf 'Expected rejection %s. Received %s\n' "$code" "$result" >&2
    cat "$work/error" "$work/out" >&2
    exit 1
  }
}
ws="$work/relocated workspace"
cp -R examples/workspace "$ws"
./blast graph --frozen --json "$ws" > "$work/graph"
grep -qF '"entry":"apps/race-cli/src/main.blast"' "$work/graph"
grep -qF '"as":"isFast"' "$work/graph"
grep -qF '"path":"packages/racing/src/rules.blast","package":"racing"' "$work/graph"
if grep -qF "$work" "$work/graph"; then exit 1; fi
./blast check --frozen --package racing "$ws"
./blast verify --frozen --json --mutate "$ws" > "$work/report"
grep -qF '"stage":"verify","ok":true' "$work/report"
grep -qF '"tests":["each cone adds one second","one millisecond over the cutoff misses","the exact cutoff counts"]' "$work/report"
grep -qF '"name":"qualifies","returns":true,"verdict":"caught"' "$work/report"
grep -qF '"name":"qualifies","returns":false,"verdict":"caught"' "$work/report"
grep -qF '"file":"packages/racing/src/lib.blast"' "$work/report"
./blast build --frozen "$ws" -o "$work/race"
"$work/race" 73000 2 > "$work/out"
printf '75 s\nQualified\n' > "$work/want"
cmp "$work/out" "$work/want"
"$work/race" 73001 2 > "$work/out"
printf '75.001 s\nTry again\n' > "$work/want"
cmp "$work/out" "$work/want"
manifest="$ws/packages/racing/dependencies.toml"
printf '[package]\nname="racing"\nentry="src/lib.blast"\nversion="0.0.2"\n' > "$manifest"
reject BLAST_LOCK check --frozen "$ws"
cmp examples/workspace/dependencies.lock "$ws/dependencies.lock"
./blast lock "$ws"
./blast lock --frozen "$ws"
printf '[blast]\nrace-cli={workspace=true}\n' >> "$manifest"
reject BLAST_CYCLE check "$ws"
cp examples/workspace/packages/racing/dependencies.toml "$manifest"
printf '[package]\nname="race-cli"\n' > "$ws/apps/race-cli/dependencies.toml"
reject BLAST_DEPENDENCY check "$ws"
for broken in '[' '[package' '[]' '[package]\nname=' '[workspace]\nmembers=[' '[workspace]\nmembers=["apps"' '[workspace]\nmembers=[]'; do
  printf '%b' "$broken" > "$ws/dependencies.toml"
  reject BLAST_MANIFEST check "$ws"
done
app="$work/first"
./blast new "$app"
reject BLAST_EXISTS new "$app"
./blast run --frozen "$app" Ada > "$work/out"
printf 'Hello, Ada!\n' > "$work/want"
cmp "$work/out" "$work/want"
./blast test "$app"
mkdir "$work/scripts"
entry="$work/scripts/main.blast"
lib="$work/scripts/math.blast"
printf '%s\n' 'import { double } from "./math"; print(double(13));' > "$entry"
printf '%s\n' 'import {cycle} from "./main";' > "$lib"
reject BLAST_CYCLE check "$entry"
printf '%s\n' 'print("side effect"); export func double(n:int):int return n*2; end' > "$lib"
reject BLAST_INITIALIZER run "$entry"
printf '%s\n' 'func double(n:int):int return n*2; end' > "$lib"
reject BLAST_EXPORT check "$entry"
printf '%s\n' 'export func double(n:int):int return n*2 end' > "$lib"
reject BLAST_SEMICOLON check "$entry"
grep -qF '"file":"math.blast"' "$work/error"
grep -qF '"text":";","verified":"types"' "$work/error"
printf '%s\n' 'export func double(n:int):int return n*2; end' > "$lib"
./blast "$entry" > "$work/out"
printf '26\n' > "$work/want"
cmp "$work/out" "$work/want"
ln -s "$app/src/greet.blast" "$work/scripts/link.blast"
printf '%s\n' 'import {greet} from "./link";' > "$entry"
reject BLAST_BOUNDARY check "$entry"
printf '%s\n' 'import {greet} from "../first/src/greet";' > "$entry"
reject BLAST_BOUNDARY check "$entry"
printf '%s\n' 'import {greet} from "npm:sample";' > "$entry"
reject BLAST_PROVIDER check "$entry"
printf '%s\n' 'Workspace contracts passed.'
