#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1
cd "$(dirname "$0")/.."
root=$PWD
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-documents.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

./blast build tests/runtime/document-fixtures.blast -o "$work/fixtures" > /dev/null
mkdir "$work/data"
cd "$work/data"
"$work/fixtures"
"$root/blast" test "$root/tests/compiler/documents.blast"
printf '%s\n' 'Document extraction and rejection checks passed.'
