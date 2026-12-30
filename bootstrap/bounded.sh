build_bounded() {
  if [ "$format" = obj ]; then
    if [ ! -s "$unit" ]; then tool_error 'Missing bounded object. Rebuild the compiler with blast bootstrap.'; fi
    nm -u "$unit" > "$dir/undefined"
    if [ -s "$dir/undefined" ]; then
      cat "$dir/undefined" >&2
      tool_error 'The bounded object needs external symbols.'
    fi
    nm -g "$unit" > "$dir/symbols"
    if ! grep -Eq '[[:space:]]T[[:space:]]+_?blast_' "$dir/symbols"; then
      tool_error 'No exported Blast function found in the bounded object.'
    fi
    product="$unit"
  else
    product="$dir/body"
  fi
  case "$action" in
    emit) cat "$product"; return ;;
    build) blast_publish "$product" "$destination" 600 ;;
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
