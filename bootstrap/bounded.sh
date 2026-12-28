build_bounded() {
  compile_ir -O2 -c -o "$dir/checked.o"
  reader=nm
  if command -v llvm-nm > /dev/null 2>&1; then
    reader=llvm-nm
  elif command -v xcrun > /dev/null 2>&1; then
    reader=$(xcrun --find llvm-nm 2>/dev/null || printf '%s' nm)
  fi
  "$reader" -u "$dir/checked.o" > "$dir/undefined"
  if [ -s "$dir/undefined" ]; then
    cat "$dir/undefined" >&2
    tool_error 'The bounded object needs external symbols.'
  fi
  "$reader" -g "$dir/checked.o" > "$dir/symbols"
  if ! grep -Eq '[[:space:]]T[[:space:]]+_?blast_' "$dir/symbols"; then
    tool_error 'No exported Blast function found in the bounded object.'
  fi
  case "$action" in
    emit) cat "$dir/unit.ll"; return ;;
    build)
      case "$emit" in
        obj) product="$dir/checked.o" ;;
        asm) compile_ir -O2 -S -o "$dir/product"; product="$dir/product" ;;
        llvm) product="$dir/unit.ll" ;;
      esac
      blast_publish "$product" "$destination" 600 ;;
  esac
  if [ "$json" = yes ]; then
    artifact=null
    if [ "$action" = build ]; then
      artifact=$(printf '{"format":"%s","sha256":"%s"}' "$emit" "$(blast_digest < "$product")")
    fi
    printf '{"schema":1,"ok":true,"stage":"%s","profile":"bounded","target":"%s","file":%s,"source":"%s","artifact":%s,"undefinedSymbols":[],"exports":%s,"diagnostics":[]}\n' \
      "$action" "$target" "$(cat "$dir/input.file")" "$(cat "$dir/input")" "$artifact" "$(cat "$dir/input.exports")"
  elif [ "$action" = check ]; then
    printf '%s · Checked the bounded object for %s. No external symbols required.\n' "$input" "$target"
  else
    printf 'Built %s for %s\n' "$destination" "$target"
  fi
}
