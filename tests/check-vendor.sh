#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
. ./bootstrap/platform.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-vendor.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

reject() {
  code=$1
  action=$2
  shift 2
  result=0
  ./blast "$action" --json "$@" > "$work/out" 2> "$work/error" || result=$?
  test "$result" = 1 && test ! -s "$work/out" && grep -qF '"code":"'"$code"'"' "$work/error" || {
    cat "$work/out" "$work/error" >&2
    exit 1
  }
}

ws="$work/offline"
mkdir -p "$ws/src" "$ws/vendor/pricing/src" "$ws/vendor/rounding/src"
cat > "$ws/dependencies.toml" <<'TOML'
[package]
name = "receipt"

[blast]
pricing = { vendor = "2.0.1" }
TOML
cat > "$ws/src/main.blast" <<'BLAST'
import "package:pricing" { total as invoice }

print(invoice(7, 6))

test "six units cost forty two" do
  expect(invoice(7, 6)).toEqual(42)
end
BLAST
cat > "$ws/vendor/pricing/dependencies.toml" <<'TOML'
[package]
name = "pricing"
entry = "src/lib.blast"
version = "2.0.1"

[blast]
rounding = { vendor = "1.4.0" }
TOML
cat > "$ws/vendor/pricing/src/lib.blast" <<'BLAST'
import "package:rounding" round

export func total(unit: int, count: int): int
  return round(unit * count)
end
BLAST
cat > "$ws/vendor/rounding/dependencies.toml" <<'TOML'
[package]
name = "rounding"
entry = "src/lib.blast"
version = "1.4.0"
TOML
cat > "$ws/vendor/rounding/src/lib.blast" <<'BLAST'
import "./helper" { absolute }

export default func round(input: int): int
  return absolute(input)
end
BLAST
cat > "$ws/vendor/rounding/src/helper.blast" <<'BLAST'
export func absolute(x: int): int
  return x < 0 ? -x : x;
end
BLAST
printf 'Review this file too.\n' > "$ws/vendor/rounding/NOTICE"

# Adding a local package must never approve changed vendor contents.
team="$work/new member"
cp -R "$ws" "$team"
mkdir "$team/tools"
printf '\n[workspace]\nmembers = ["tools/*"]\n' >> "$team/dependencies.toml"
./blast new --json "$team/tools/first" > "$work/out"
grep -qF '"lockPending":true' "$work/out"
test ! -e "$team/dependencies.lock"
./blast lock "$team"
./blast new "$team/tools/second"
./blast check --workspace --frozen "$team"
cp "$team/dependencies.lock" "$work/current"
printf 'Review the new terms.\n' >> "$team/vendor/rounding/NOTICE"
./blast new --json "$team/tools/third" > "$work/out"
grep -qF '"lockPending":true' "$work/out"
cmp "$work/current" "$team/dependencies.lock"
reject BLAST_LOCK check "$team"
cmp "$work/current" "$team/dependencies.lock"

reject BLAST_LOCK check "$ws"
reject BLAST_LOCK check --workspace "$ws"
reject BLAST_LOCK lock --frozen "$ws"
test ! -e "$ws/dependencies.lock"
./blast lock "$ws"
cp "$ws/dependencies.lock" "$work/baseline"
cp "$ws/vendor/rounding/src/helper.blast" "$work/before-format"
./blast fmt "$ws"
cmp "$work/before-format" "$ws/vendor/rounding/src/helper.blast"
./blast fmt --check "$ws"
./blast check --frozen "$ws"
./blast check --workspace --frozen "$ws" > "$work/members"
printf '%s\n' 'Checked 1 package.' | cmp - "$work/members"
grep -Fxq 'format = 2' "$work/baseline"
test "$(grep -c '^contents = ' "$work/baseline")" = 2
if grep -Fq "$work" "$work/baseline"; then exit 1; fi

# Construct the expected tree digest from an explicit independent inventory.
rounding="$ws/vendor/rounding"
expected=$(
  {
    printf 'Blast package 1\n'
    printf 'file "NOTICE" %s\n' "$(blast_digest < "$rounding/NOTICE")"
    printf 'file "dependencies.toml" %s\n' "$(blast_digest < "$rounding/dependencies.toml")"
    printf 'directory "src"\n'
    printf 'file "src/helper.blast" %s\n' "$(blast_digest < "$rounding/src/helper.blast")"
    printf 'file "src/lib.blast" %s\n' "$(blast_digest < "$rounding/src/lib.blast")"
  } | blast_digest
)
grep -Fxq "contents = \"$expected\"" "$work/baseline"

# Run each checkout with a fresh home and run cache. Fail if the resolver
# delegates any fetch to a network client, even if it ignores the exit code.
mkdir "$work/bin"
for client in curl wget git; do
  cat > "$work/bin/$client" <<'OFFLINE'
#!/bin/sh
touch "$HOME/contact"
exit 91
OFFLINE
  chmod 700 "$work/bin/$client"
done
export PATH="$work/bin:$PATH" BLAST_NO_CACHE=0
for attempt in first second; do
  export HOME="$work/home-$attempt" BLAST_RUN_CACHE="$work/cache-$attempt"
  mkdir "$HOME"
  copy="$work/relocated $attempt"
  cp -R "$ws" "$copy"
  test ! -e "$BLAST_RUN_CACHE"
  ./blast verify --frozen "$copy"
  ./blast build --frozen --emit obj "$copy" -o "$work/$attempt.o"
  ./blast build --frozen "$copy" -o "$work/$attempt"
  "$work/$attempt" > "$work/answer"
  printf '42\n' | cmp - "$work/answer"
  ./blast run --frozen "$copy" > "$work/answer"
  printf '42\n' | cmp - "$work/answer"
  test -f "$BLAST_RUN_CACHE/format"
  test ! -e "$HOME/contact"
  cmp "$work/baseline" "$copy/dependencies.lock"
done
cmp "$work/first.o" "$work/second.o"

# Even a warm run checks all transitive package bytes before using a native binary.
printf '\000changed\n' >> "$copy/vendor/rounding/NOTICE"
reject BLAST_LOCK run "$copy"
reject BLAST_LOCK check --frozen "$copy"
reject BLAST_LOCK check --workspace "$copy"
cmp "$work/baseline" "$copy/dependencies.lock"
./blast lock "$copy"
if cmp -s "$work/baseline" "$copy/dependencies.lock"; then exit 1; fi
./blast check --frozen "$copy"
printf '%s\n' '// changed' >> "$copy/vendor/rounding/src/helper.blast"
reject BLAST_LOCK check "$copy"

touch "$rounding/unused"
reject BLAST_LOCK check "$ws"
mv "$rounding/unused" "$work/spare"
mv "$rounding/NOTICE" "$rounding/notice-renamed"
reject BLAST_LOCK check "$ws"
mv "$rounding/notice-renamed" "$rounding/NOTICE"
ln -s "$work/spare" "$rounding/redirect"
reject BLAST_VENDOR lock "$ws"
unlink "$rounding/redirect"
./blast lock --frozen "$ws"

cp "$ws/dependencies.toml" "$work/manifest"
printf 'rounding = { vendor = "1.5.0" }\n' >> "$ws/dependencies.toml"
reject BLAST_VENDOR lock "$ws"
cp "$work/manifest" "$ws/dependencies.toml"
printf '\n[blast]\npricing = { vendor = "2.0.1" }\n' >> "$rounding/dependencies.toml"
reject BLAST_CYCLE lock "$ws"
cp "$copy/vendor/rounding/dependencies.toml" "$rounding/dependencies.toml"
printf '\n[blast]\nreceipt = { workspace = true }\n' >> "$rounding/dependencies.toml"
reject BLAST_VENDOR lock "$ws"
cp "$copy/vendor/rounding/dependencies.toml" "$rounding/dependencies.toml"
mv "$rounding" "$work/removed"
reject BLAST_VENDOR run --frozen "$ws"
ln -s "$work/removed" "$rounding"
reject BLAST_VENDOR lock "$ws"
unlink "$rounding"
mv "$work/removed" "$rounding"
printf 'import "workspace:pricing" { total }\n' > "$ws/src/main.blast"
reject BLAST_DEPENDENCY check "$ws"
printf 'import "package:rounding" round\n' > "$ws/src/main.blast"
reject BLAST_DEPENDENCY check "$ws"
printf 'import "../vendor/pricing/src/lib" { total }\n' > "$ws/src/main.blast"
reject BLAST_BOUNDARY check "$ws"
cmp "$work/baseline" "$ws/dependencies.lock"
test ! -e "$HOME/contact"
./blast test --mutate --json compiler/src/project/manifest.blast > "$work/mutations"
for value in true false; do
  grep -Fq '"name":"exactVersion?","returns":'"$value"',"verdict":"caught","failure":{"schema":1,"stage":"runtime","code":"BLAST_ASSERT"' "$work/mutations"
done
printf '%s\n' 'Vendored trees, offline relocation, native object identity and stale cache rejection passed.'
