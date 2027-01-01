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
export BLAST_LIBRARY_PROBES="$work/probes"
export BLAST_REAL_CC=$(command -v cc)
cat > "$work/cc" <<'SH'
#!/bin/sh
case "$1" in
  --version) ;;
  -print-file-name=libcrypto.so|-print-file-name=libcrypto.so.[34])
    printf '%s\n' "$1" >> "$BLAST_LIBRARY_PROBES"
    if [ -d "$BLAST_LIBRARY_PROBES.d" ]; then
      name=${1#-print-file-name=}
      if [ -f "$BLAST_LIBRARY_PROBES.d/$name" ]; then
        printf '%s\n' "$BLAST_LIBRARY_PROBES.d/$name"
      else
        printf '%s\n' "$name"
      fi
      exit 0
    fi ;;
  *) printf 'build\n' >> "$BLAST_LINK_COUNT" ;;
esac
exec "$BLAST_REAL_CC" "$@"
SH
chmod 700 "$work/cc"
export PATH="$work:$PATH"
printf '%s\n' 'import "./numbers" { twice }; print(twice(int(args[0])));' > "$work/main.blast"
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
./blast check "$work/main.blast" > /dev/null
./blast build --emit c "$work/main.blast" -o "$work/main.c" > /dev/null
test ! -e "$BLAST_LIBRARY_PROBES"
test ! -e "$BLAST_LINK_COUNT"

# Model the compiler's file search separately from the real host link below.
(
  . ./bootstrap/platform.sh
  . ./bootstrap/openssl.sh
  unset BLAST_OPENSSL_PREFIX
  os=linux
  mkdir "$BLAST_LIBRARY_PROBES.d"
  for version in 3 4; do
    file="$BLAST_LIBRARY_PROBES.d/libcrypto.so.$version"
    touch "$file"
    blast_link_settings
    require_tls
    test "$blast_link" = "-pthread -l:libcrypto.so.$version -lm"
    test "$crypto_library" = "-l:libcrypto.so.$version"
    test "$tls_library" = "-l:libssl.so.$version"
    touch "$BLAST_LIBRARY_PROBES.d/libcrypto.so"
    blast_link_settings
    require_tls
    test "$blast_link" = '-pthread -lcrypto -lm'
    test "$crypto_library" = -lcrypto
    test "$tls_library" = -lssl
    rm "$file" "$BLAST_LIBRARY_PROBES.d/libcrypto.so"
  done
  rmdir "$BLAST_LIBRARY_PROBES.d"
)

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

# Change the launcher copy without touching the user's compiler or library.
# Count actual runtime objects separately from link invocations. A hit must
# still compile the application and resolve its runtime input files.
. ./bootstrap/platform.sh
BLAST_REAL_COMPILER=$(blast_require_compiler "$PWD")
export BLAST_REAL_COMPILER
export BLASTC="$work/observer"
export BLAST_RUNTIME_LOG="$work/runtimes"
export BLAST_RUN_CACHE="$work/isolated-cache"
cat > "$BLASTC" <<'SH'
#!/bin/sh
set -eu
"$BLAST_REAL_COMPILER" "$@"
if [ "$1" = --core ]; then
  if [ -s "$3.o" ]; then
    printf '%s\n' compiled >> "$BLAST_RUNTIME_LOG"
  else
    test -s "$3.runtime"
    printf '%s\n' matched >> "$BLAST_RUNTIME_LOG"
  fi
fi
SH
chmod 700 "$BLASTC"
copy="$work/installation"
mkdir -p "$copy/bootstrap"
cp blast "$copy/"
cp bootstrap/*.sh "$copy/bootstrap/"
cp -R library "$copy/"
printf '%s\n' 'print("cached")' > "$work/repeat.blast"
repeat() {
  "$copy/blast" run "$work/repeat.blast" > "$work/actual"
  cmp "$work/expected" "$work/actual"
  test "$(tail -1 "$BLAST_RUNTIME_LOG")" = "$1"
}
printf '%s\n' cached > "$work/expected"
repeat compiled
repeat matched
printf '%s\n' '# New compiler build' >> "$BLASTC"
repeat compiled
repeat matched

output="$copy/library/output.blast"
sed 's/bl_output(1, input, 1)/bl_output(1, input, 0)/' library/output.blast > "$output"
printf '%s' cached > "$work/expected"
repeat compiled
repeat matched

sed 's/bl_output(1, input, 1)/bl_output(1, input, false)/' library/output.blast > "$output"
result=0
"$copy/blast" run "$work/repeat.blast" > "$work/actual" 2> "$work/rejected" || result=$?
test "$result" = 1 && test ! -s "$work/actual" && grep -qF BLAST_TYPE "$work/rejected" || exit 1

cp library/output.blast "$output"
printf '%s\n' cached > "$work/expected"
repeat compiled
repeat matched

# Reject obsolete records, malformed stamps and valid-looking stamps
# that describe a different runtime.
set -- "$BLAST_RUN_CACHE"/*.meta
test "$#" = 1
read -r key digest stamp < "$1"

# macOS can inspect an executable while another process replaces its
# cache slot. Neither direction may give it a second name for that image.
case "$os" in
  darwin*) (
    . ./bootstrap/cache.sh
    slot=${1%.meta}
    dir="$work/images"
    mkdir "$dir"
    runtime="$dir/core"
    printf '%s\n' "$stamp" > "$runtime.runtime"
    snapshot_program
    test ! "$dir/snapshot" -ef "$slot.app"
    mv "$dir/snapshot" "$dir/program"
    save_program
    test ! "$dir/program" -ef "$slot.app"
    cmp "$dir/program" "$slot.app"
  ) ;;
esac

printf '%s %s\n' "$key" "$digest" > "$1"
repeat compiled
printf '%s %s %s\n' "$key" "$digest" invalid > "$1"
repeat compiled
read -r key digest stamp < "$1"
printf '%s %s %s\n' "$key" "$digest" "$key" > "$1"
repeat compiled
repeat matched

# Race two installations against the same slot. The application object
# is identical, but exactly one runtime prints the trailing newline.
test "$(grep -c '^matched$' "$BLAST_RUNTIME_LOG")" = 5
other="$work/second"
cp -R "$copy" "$other"
sed 's/bl_output(1, input, 1)/bl_output(1, input, 0)/' library/output.blast > "$other/library/output.blast"
printf '%s' cached > "$work/plain"
pids=
for i in 1 2 3 4 5 6 7 8; do
  case "$i" in
    1|3|5|7) root=$other ;;
    *) root=$copy ;;
  esac
  "$root/blast" run "$work/repeat.blast" > "$work/repeat-$i" &
  pids="$pids $!"
done
failed=0
for child in $pids; do wait "$child" || failed=1; done
test "$failed" = 0
for i in 1 3 5 7; do cmp "$work/plain" "$work/repeat-$i"; done
for i in 2 4 6 8; do cmp "$work/expected" "$work/repeat-$i"; done

# The same runtime tree can be compiled for different sets of entry points
# or with a different provider. Only an exact request may skip emission.
printf '%s\n' bl_print > "$work/references"
runtime() {
  name=$1
  shift
  "$BLAST_REAL_COMPILER" --core library/core.blast "$work/$name" obj "$blast_host" \
    "--needs=$work/references" "$@"
}
runtime initial --record
stamp=$(cat "$work/initial.runtime")
test -s "$work/initial.o"
runtime identical "--reuse=$stamp"
cmp "$work/initial.runtime" "$work/identical.runtime"
test ! -e "$work/identical.o"
runtime with-process --process "--reuse=$stamp"
test -s "$work/with-process.o"
test "$stamp" != "$(cat "$work/with-process.runtime")"
printf '%s\n' bl_print_int >> "$work/references"
runtime extra "--reuse=$stamp"
test -s "$work/extra.o"
test "$stamp" != "$(cat "$work/extra.runtime")"

# Two programs can call exactly the same runtime routines while needing
# different failure descriptions. Older lists preserve every description.
LC_ALL=C grep -aFq BLAST_CLOCK "$work/initial.o"
printf '%s\n' bl_print bl_error @error:2 @error:11 > "$work/references"
runtime addition --record
stamp=$(cat "$work/addition.runtime")
LC_ALL=C grep -aFq BLAST_OVERFLOW "$work/addition.o"
if LC_ALL=C grep -aFq BLAST_ZERO "$work/addition.o"; then exit 1; fi
runtime repeat "--reuse=$stamp"
test ! -e "$work/repeat.o"
printf '%s\n' bl_print bl_error @error:3 @error:11 > "$work/references"
runtime remainder "--reuse=$stamp"
test "$stamp" != "$(cat "$work/remainder.runtime")"
LC_ALL=C grep -aFq BLAST_ZERO "$work/remainder.o"

# The same entry points use distinct code with and without accounting.
printf '%s\n' bl_start bl_finish bl_new @flags:0 > "$work/references"
runtime plain-start --record
stamp=$(cat "$work/plain-start.runtime")
if LC_ALL=C grep -aFq bl_account_growth "$work/plain-start.o"; then exit 1; fi
printf '%s\n' bl_start bl_finish bl_new @flags:1 > "$work/references"
runtime audited-start "--reuse=$stamp"
test "$stamp" != "$(cat "$work/audited-start.runtime")"
LC_ALL=C grep -aFq bl_account_growth "$work/audited-start.o"

printf '%s\n' bl_start bl_serve_worker @flags:0 > "$work/references"
result=0
runtime invalid-start > "$work/bad.out" 2> "$work/bad.err" || result=$?
test "$result" = 1
test ! -e "$work/invalid-start.o"
grep -Fq 'BLAST_RUNTIME Worker entry requires threaded ownership.' "$work/bad.err"

printf '%s\n' 'Native cache contracts passed.'
