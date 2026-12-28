#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-cache-test.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
unset BLAST_NO_CACHE
export BLAST_RUN_CACHE="$work/cache"
export BLAST_LINK_COUNT="$work/links"
export BLAST_REAL_CLANG=$(command -v clang)
cat > "$work/clang" <<'SH'
#!/bin/sh
if [ "$1" != --version ]; then printf 'build\n' >> "$BLAST_LINK_COUNT"; fi
exec "$BLAST_REAL_CLANG" "$@"
SH
chmod 700 "$work/clang"
export PATH="$work:$PATH"
printf '%s\n' 'import { twice } from "./numbers"; print(twice(int(args[0])));' > "$work/main.blast"
printf '%s\n' 'export func twice(n:int):int return n*2; end' > "$work/numbers.blast"
run_case() {
  count=$1
  input=$2
  want=$3
  shift 3
  ./blast run "$@" "$work/main.blast" "$input" > "$work/output"
  printf '%s\n' "$want" > "$work/expected"
  cmp "$work/expected" "$work/output"
  test "$(wc -l < "$BLAST_LINK_COUNT" | tr -d ' ')" = "$count"
}
run_case 1 9 18
run_case 1 -5 -10
run_case 2 17 34 --no-cache
run_case 2 18 36
printf '%s\n' 'export func twice(n:int):int return n*3; end' > "$work/numbers.blast"
run_case 3 9 27
run_case 3 12 36
set -- "$BLAST_RUN_CACHE"/*.app
test "$#" = 1
printf '%s\n' '#!/bin/sh' 'echo corrupted' > "$1"
run_case 4 7 21
run_case 4 10 30
printf '%s\n' 'export func twice(n:int):int return false; end' > "$work/numbers.blast"
result=0
./blast run "$work/main.blast" 9 > "$work/output" 2> "$work/error" || result=$?
test "$result" = 1 && test ! -s "$work/output" && grep -qF BLAST_TYPE "$work/error" || exit 1
printf '%s\n' 'export func twice(n:int):int return n*3; end' > "$work/numbers.blast"
mv "$1" "$work/safe"
ln -s "$work/safe" "$1"
run_case 5 11 33
test -L "$1"
printf 'print("stdin");\n' | ./blast - > "$work/output"
test "$(cat "$work/output")" = stdin
test "$(wc -l < "$BLAST_LINK_COUNT" | tr -d ' ')" = 6
printf '%s\n' 'Native cache contracts passed.'
