#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1 BLAST_THREADS=4 BLAST_PARENT_MARKER=parent
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-process.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

./blast build tests/runtime/process-child.blast -o "$work/input child" >/dev/null
if [ "$#" = 0 ]; then
  ./blast build tests/runtime/process.blast -o "$work/check" >/dev/null
  program="$work/check"
else
  program=$1
fi

printf '%s\n' private > "$work/private"
# Confirm this shell can observe the deliberately inherited descriptor.
/bin/sh -c '( : <&9 )' 9<"$work/private"
(
  ulimit -n 64
  "$program" "$work/input child" 9<"$work/private"
) > "$work/actual"
printf '%s\n' 'Processes passed' | cmp - "$work/actual"

printf '%s\n' 'Child status, arguments, environment, deadlines and bounded streams passed.'
