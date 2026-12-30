#!/bin/sh
set -eu
umask 077
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-cross.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP
for arch in aarch64 x86_64; do
  case "$arch" in
    aarch64) machine=b700 ;;
    x86_64) machine=3e00 ;;
  esac
  target=$arch-none-elf
  for source in tests/compiler/bounded.blast bench/sensor.blast; do
    path="$work/$arch-$(basename "$source")"
    ./blast build --profile bounded --target "$target" --json "$source" -o "$path.o" > "$work/report"
    grep -qF '"target":"'"$target"'"' "$work/report"
    grep -qF '"undefinedSymbols":[]' "$work/report"
    test "$(od -An -tx1 -N6 "$path.o" | tr -d ' \n')" = 7f454c460201
    test "$(od -An -tx1 -j16 -N4 "$path.o" | tr -d ' \n')" = "0100$machine"
    ./blast emit --profile bounded --target "$target" "$source" > "$path.ir"
    grep -qFx "target $target" "$path.ir"
    ./blast build --profile bounded --target "$target" "$source" -o "$path-again.o" > /dev/null
    cmp "$path.o" "$path-again.o"
    ./blast build --profile bounded --emit asm --target "$target" "$source" -o "$path.s" > /dev/null
    grep -q '^blast_' "$path.s"
    test -z "$(nm -u "$path.o")"
  done
  printf 'Verified ELF headers and repeatable object code for %s. No execution on target hardware.\n' "$target"
done
