#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
blast_link_settings
. ./tests/thread-start.sh
export BLAST_MEMORY_AUDIT=1
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-workers.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
./blast build tests/compiler/workers.blast -o "$work/parallel"
exercise() {
  BLAST_THREADS=$1 "$work/parallel" "$2" "$3" > "$work/rows" 2> "$work/error" || {
    cat "$work/error" >&2
    exit 1
  }
  test ! -s "$work/error"
  awk -v workers="$1" -v rows="$2" -v step="$3" '
    NR == 1 { if (NF != 1 || $1 <= 0) exit 1; parent=$1; next }
    {
      i=NR-2
      delta=(i % 7 == 0 ? 0 : i*step)
      if (NF != 8 || $1 <= 0 || $2 != (i % 7 == 0 ? 0 : $1)) exit 1
      if ($3 != i || $4 != "🚀x" || $5 != 3+delta || $6 != 5+delta || $7 != 3 || $8 != "🚀") exit 1
      if (!($1 in seen)) ids++
      seen[$1]++
    }
    END {
      active=(workers < rows ? workers : rows)
      if (NR != rows+1 || ids+0 != active || (active > 0 && !(parent in seen))) exit 1
      for (id in seen) if (seen[id] < int(rows/active) || seen[id] > int(rows/active)+1) exit 1
    }
  ' "$work/rows"
}
exercise 4 0 17
exercise 8 1 3
exercise 8 3 4
exercise 1 1003 -7
exercise 2 1003 -7
exercise 3 1003 -7
exercise 8 1003 -7
exercise 16 4097 11
exercise 64 129 19
for workers in 1 3 12 64; do
  BLAST_THREADS=$workers ./blast test tests/compiler/workers.blast
  BLAST_THREADS=$workers ./blast test bench/replay.blast
done
check_thread_start -O2
cat > "$work/ranges.blast" <<'BLAST'
func mark(n: int): int
  print(n)

  return n
end

const scale = 10

parallel for n of mark(-3)..<mark(4)
  if n === 1
    continue
  end

  print(n * scale)
end

const last = 9223372036854775807

parallel for n of last - 1..last
  print(n)
end

parallel for n of 4..2
  print(n)
end
BLAST
./blast build "$work/ranges.blast" -o "$work/ranges"
printf '%s\n' -3 4 -30 -20 -10 0 20 30 9223372036854775806 9223372036854775807 > "$work/expected"
for workers in 1 3 12; do
  BLAST_THREADS=$workers "$work/ranges" > "$work/rows"
  {
    head -n 2 "$work/rows"
    sed -n '3,8p' "$work/rows" | sort -n
    sed -n '9,$p' "$work/rows" | sort
  } > "$work/actual"
  cmp "$work/actual" "$work/expected"
done
for count in 0 -1 65 32768 many; do
  result=0
  BLAST_THREADS="$count" "$work/parallel" 100 3 > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" && grep -qF BLAST_WORKERS "$work/error" || exit 1
done
printf '%s\n' 'parallel for (const n of [4,5,6,7]) print(n*2); end' | BLAST_THREADS=3 ./blast - > "$work/out"
sort -n "$work/out" > "$work/actual"
printf '8\n10\n12\n14\n' > "$work/expected"
cmp "$work/actual" "$work/expected"
cat > "$work/error.blast" <<'BLAST'
func increment(n: int): int
  return n + 1;
end
let values = [0, 1, 2, 9223372036854775807, 4];
parallel for (mut n of values)
  n = increment(n);
end
print("never reached");
BLAST
result=0
BLAST_THREADS=3 ./blast run --json "$work/error.blast" > "$work/out" 2> "$work/error" || result=$?
test "$result" = 1
test ! -s "$work/out"
test "$(wc -l < "$work/error" | tr -d ' ')" = 1
grep -qF '"code":"BLAST_OVERFLOW"' "$work/error"
grep -qF '"itemIndex":3,' "$work/error"
grep -qF '"function":"parallel for n","file":"error.blast","line":6' "$work/error"
grep -qF '"function":"increment","file":"error.blast","line":2' "$work/error"
grep -qF '"function":"<script>","file":"error.blast","line":5' "$work/error"
printf '%s\n' 'Native thread contracts passed.'
