cache_mode() {
  case "$os" in
    darwin*) stat -f '%u:%Lp' "$1" ;;
    *) stat -c '%u:%a' "$1" ;;
  esac
}

prepare_cache() {
  [ "$reuse" = yes ] && [ "$input" != - ] || return 1
  [ -f "${unit%.o}.slot" ] || return 1
  read -r index < "${unit%.o}.slot" || return 1
  case "$index" in [0-9a-f][0-9a-f]) ;; *) return 1 ;; esac
  run_cache=${BLAST_RUN_CACHE:-"$base/out/runs"}
  case "$run_cache" in /*) ;; *) return 1 ;; esac
  [ ! -L "$run_cache" ] || return 1
  if mkdir "$run_cache" 2>/dev/null; then
    printf '%s\n' 'Blast native run cache v3' > "$run_cache/format" || return 1
  fi
  [ -d "$run_cache" ] && [ "$(cache_mode "$run_cache")" = "$(id -u):700" ] || return 1
  [ ! -L "$run_cache/format" ] && [ -f "$run_cache/format" ] || return 1
  [ "$(cat "$run_cache/format")" = 'Blast native run cache v3' ] || return 1
  slot="$run_cache/$index"
  for cached in "$slot.app" "$slot.meta"; do
    [ ! -L "$cached" ] && { [ ! -e "$cached" ] || [ -f "$cached" ]; } || return 1
  done
  generator=$(cc --version) || return 1
  tool=$(blast_digest < "$compiler") || return 1
  printf '%s\0' 'native runtime inputs v1' "$tool" "$generator" "$machine" "$blast_link" "$library" "$http" "$processes" \
    "${SDKROOT:-}" "${MACOSX_DEPLOYMENT_TARGET:-}" "${DEVELOPER_DIR:-}" "${LIBRARY_PATH:-}" > "$dir/link" || return 1
  cat "$unit" >> "$dir/link" || return 1
  key=$(blast_digest < "$dir/link") || return 1
}

# A cache slot can be replaced during the OS execution check. On macOS
# keep the running image on its own inode, including on a cache miss.
cache_copy() {
  case "$os" in
    darwin*) cp -cP "$1" "$2" ;;
    *) ln "$1" "$2" ;;
  esac
}

snapshot_program() {
  [ -f "$slot.meta" ] && [ -x "$slot.app" ] || return 1
  read -r compiled expected signature < "$slot.meta" || return 1
  [ "$compiled" = "$key" ] || return 1
  case "$signature" in *[!0-9a-f]*) return 1 ;; esac
  [ "${#signature}" = 64 ] || return 1
  cache_copy "$slot.app" "$dir/snapshot" 2>/dev/null || return 1
  [ -f "$dir/snapshot" ] && [ ! -L "$dir/snapshot" ] || return 1
  actual=$(blast_digest < "$dir/snapshot") || return 1
  [ "$actual" = "$expected" ] || return 1
}

save_program() {
  [ -s "$runtime.runtime" ] || return 1
  stamp=$(cat "$runtime.runtime") || return 1
  binary=$(blast_digest < "$dir/program") || return 1
  printf '%s %s %s\n' "$key" "$binary" "$stamp" > "$dir/manifest" || return 1
  cache_copy "$dir/program" "$dir/copy" 2>/dev/null || return 1
  mv -f "$dir/copy" "$slot.app" && mv -f "$dir/manifest" "$slot.meta"
}

build_for_run() {
  if [ -x "$dir/program" ]; then return 0; fi
  link_program -o "$dir/program"
  if [ "$saving" = yes ]; then save_program || :; fi
}
