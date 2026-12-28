#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-source.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
./blast check --frozen compiler
./blast test --mutate tools/layers.blast
./blast graph --frozen compiler > "$work/modules"
./blast tools/layers.blast < "$work/modules"

# This package is valid Blast. Only the compiler's dependency rule rejects it.
bad="$work/reversed"
mkdir -p "$bad/src/syntax" "$bad/src/lower"
cp compiler/dependencies.toml compiler/dependencies.lock "$bad/"
printf '%s\n' 'export func value(): int return 7; end' > "$bad/src/lower/expressions.blast"
printf '%s\n' 'import { value } from "../lower/expressions";' 'export func read(): int return value(); end' > "$bad/src/syntax/lexer.blast"
printf '%s\n' 'import { read } from "./syntax/lexer";' 'print(read());' > "$bad/src/main.blast"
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
./blast build tools/guides.blast -o "$work/guides"
"$work/guides"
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
