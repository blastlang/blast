#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
root=$PWD
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-documents.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

./blast graph tests/compiler/documents.blast > "$work/readers"
./blast graph tests/compiler/writers.blast > "$work/writers"
if grep -q '^std:files[/ ]' "$work/readers"; then
  printf '%s\n' 'A reader-only import pulled in the file writers.' >&2
  exit 1
fi
grep -Fxq 'std:files -> std:fs, std:files/columns, std:files/toml, std:files/xml, std:files/yaml' "$work/writers"
grep -Fxq 'std:files/columns -> std:internal' "$work/writers"
./blast test std:files/columns
grep -Fxq 'std:files/toml -> std:text, std:files/config' "$work/writers"
grep -Fxq 'std:files/xml -> std:text' "$work/writers"
grep -Fxq 'std:files/yaml -> std:text, std:files/config' "$work/writers"

./blast test --mutate --json library/formats/xml_output.blast > "$work/xml-rules"
for name in 'nameStart?' 'namePart?'; do
  for value in true false; do
    grep -Fq '"name":"'"$name"'","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/xml-rules"
  done
done

./blast test tests/compiler/compression.blast
./blast test tests/compiler/compressed-json.blast
./blast test tests/compiler/paths.blast

./blast build tests/runtime/document-fixtures.blast -o "$work/fixtures" > /dev/null
mkdir "$work/data"
cd "$work/data"
"$work/fixtures"
ln -s one.json reports/link.json
ln -s nowhere reports/broken
"$root/blast" test "$root/tests/compiler/compressed-tables.blast"
"$root/blast" test "$root/tests/compiler/documents.blast"
"$root/blast" test "$root/tests/compiler/record-storage.blast"
"$root/blast" test "$root/tests/compiler/nested-storage.blast"
printf '%s\n' 'Document extraction and rejection checks passed.'

mkdir "$work/exports"
cd "$work/exports"
BLAST_THREADS=8 "$root/blast" test "$root/tests/compiler/writers.blast"
printf '%s\n' 'Document output, rejection and concurrent creation checks passed.'
