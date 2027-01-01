#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-source.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
./blast check --frozen compiler
./blast fmt --check compiler/src library examples tools bench tests/compiler tests/runtime tests/oracles
./blast test --mutate tools/layers.blast
./blast graph --frozen compiler > "$work/modules"
./blast tools/layers.blast < "$work/modules"
grep -qFx 'std:collections -> std:bits, std:internal, std:math' "$work/modules"
printf '%s\n' 'std:collections -> src/syntax/lexer.blast' 'src/main.blast' > "$work/upward.graph"
result=0
./blast tools/layers.blast < "$work/upward.graph" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
test ! -s "$work/out"
grep -Fq 'Invalid compiler import: std:collections -> src/syntax/lexer.blast' "$work/error"

# This package is valid Blast. Only the compiler's dependency rule rejects it.
bad="$work/reversed"
mkdir -p "$bad/src/syntax" "$bad/src/lower"
cp compiler/dependencies.toml compiler/dependencies.lock "$bad/"
printf '%s\n' 'export func value(): int return 7; end' > "$bad/src/lower/expressions.blast"
printf '%s\n' 'import "../lower/expressions" { value };' 'export func read(): int return value(); end' > "$bad/src/syntax/lexer.blast"
printf '%s\n' 'import "./syntax/lexer" { read };' 'print(read());' > "$bad/src/main.blast"
./blast graph --frozen "$bad" > "$work/reversed.graph"
result=0
./blast tools/layers.blast < "$work/reversed.graph" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
test ! -s "$work/out"
grep -Fq 'Invalid compiler import: src/syntax/lexer.blast -> src/lower/expressions.blast' "$work/error"

for file in examples/*.blast; do
  ./blast check "$file"
done
./blast test tools/guides.blast
./blast test --mutate --json tests/oracles/host.blast > "$work/host-tests"
for name in 'matches?' 'confirmed?' 'digest?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/host-tests"
  done
done
# Pin the wire format independently of the report writer.
seed=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
object=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
revision=0123456789abcdef0123456789abcdef01234567
report='{"schema":1,"revision":"'"$revision"'","host":"linux-aarch64","seed":"'"$seed"'","object":"'"$object"'","stages":3,"nativeSuite":"passed","hardware":"unconfirmed"}'
./blast build tests/oracles/host.blast -o "$work/check-host" >/dev/null
check_report() {
  "$work/check-host" linux-aarch64 "$seed" "$revision" "$object"
}
printf '%s\n' "$report" | check_report
result=0
printf '%s' "$report" | check_report > "$work/result" 2> "$work/error" || result=$?
test "$result" = 1
grep -Fq 'Use the original report bytes' "$work/error"

./blast build tools/guides.blast -o "$work/guides"
mkdir "$work/snippets"
"$work/guides" --examples "$work/snippets"
for example in "$work"/snippets/*.blast; do
  ./blast check "$example" >/dev/null
done
./blast fmt --check "$work/snippets"

# Each guide row needs a separate program so one diagnostic can't hide the next.
cases="$work/translations"
mkdir "$cases"
./blast build tests/oracles/typescript.blast -o "$work/translate"
"$work/translate" "$cases" prepare
for input in "$cases"/query-*.blast; do
  result=0
  report=${input%.blast}.json
  ./blast check --json "$input" > "$work/out" 2> "$report" || result=$?
  if [ "$result" != 1 ] || [ -s "$work/out" ]; then
    printf 'Expected a collection diagnostic for %s (exit %s)\n' "$input" "$result" >&2
    cat "$work/out" "$report" >&2
    exit 1
  fi
done
"$work/translate" "$cases" apply
./blast test "$cases/checked.blast"

cd "$work"
mkdir pages
printf '# Index\n\n[Go](next.md#first-step)\n' > pages/index.md
printf '# Test\n\n## First step\n' > pages/next.md
"$work/guides" pages > output
grep -Fxq 'Checked 2 guides and 1 link.' output
reject_page() {
  printf '%s\n' "$1" > pages/index.md
  result=0
  "$work/guides" pages > output 2> error || result=$?
  test "$result" = 1
  test ! -s output
  grep -Fq "$2" error
}
reject_page '# Index [broken](missing.md)' 'broken link'
reject_page '# Index [broken](next.md#other)' 'missing heading'
reject_page '# Index
```blast
print("unfinished");' 'unclosed code block'
reject_page 'untitled' 'needs a title'
reject_page '# Index [broken](next.md' 'unfinished link'
mkdir nested
printf '# Index\n\n[Go](../nested/next.md#first-step)\n' > pages/index.md
printf '# Test\n\n## First step\n[Home](../pages/index.md)\n' > nested/next.md
printf 'untitled\n' > nested/unlinked.md
rm pages/next.md
"$work/guides" pages > output
grep -Fxq 'Checked 2 guides and 2 links.' output
printf '[Broken](missing.md)\n' >> nested/next.md
reject_page '# Index [go](../nested/next.md)' 'nested/next.md has a broken link to missing.md'
printf '%s\n' 'Native example and documentation checks passed.'
