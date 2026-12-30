cache_mode() {
  case "$os" in
    darwin*) stat -f '%u:%Lp' "$1" ;;
    *) stat -c '%u:%a' "$1" ;;
  esac
}

prepare_cache() {
  [ "$reuse" = yes ] && [ "$input" != - ] || return 1
  run_cache=${BLAST_RUN_CACHE:-"$base/out/runs"}
  case "$run_cache" in /*) ;; *) return 1 ;; esac
  [ ! -L "$run_cache" ] || return 1
  if mkdir "$run_cache" 2>/dev/null; then
    printf '%s\n' 'Blast native run cache v3' > "$run_cache/format" || return 1
  fi
  [ -d "$run_cache" ] && [ "$(cache_mode "$run_cache")" = "$(id -u):700" ] || return 1
  [ ! -L "$run_cache/format" ] && [ -f "$run_cache/format" ] || return 1
  [ "$(cat "$run_cache/format")" = 'Blast native run cache v3' ] || return 1
  path_hash=$(printf '%s\0' "$PWD" "$input" "$member" | blast_digest) || return 1
  slot="$run_cache/${path_hash%${path_hash#??}}"
  for cached in "$slot.app" "$slot.meta"; do
    [ ! -L "$cached" ] && { [ ! -e "$cached" ] || [ -f "$cached" ]; } || return 1
  done
  generator=$(cc --version) || return 1
  key=$(
    {
      printf '%s\0' "$generator" "$machine" "$blast_link" "$library" "$http" '-O2' "${SDKROOT:-}" "${MACOSX_DEPLOYMENT_TARGET:-}" "${DEVELOPER_DIR:-}" "${LIBRARY_PATH:-}"
      cat "$unit" "$core" "$base/library/native/"*.c "$base/library/native/"*.h
    } | blast_digest
  ) || return 1
}

reuse_program() {
  [ -f "$slot.meta" ] && [ -x "$slot.app" ] || return 1
  read -r compiled expected < "$slot.meta" || return 1
  [ "$compiled" = "$key" ] || return 1
  ln "$slot.app" "$dir/snapshot" 2>/dev/null || return 1
  [ -f "$dir/snapshot" ] && [ ! -L "$dir/snapshot" ] || return 1
  actual=$(blast_digest < "$dir/snapshot") || return 1
  [ "$actual" = "$expected" ] || return 1
  mv "$dir/snapshot" "$dir/program"
}

save_program() {
  binary=$(blast_digest < "$dir/program") || return 1
  printf '%s %s\n' "$key" "$binary" > "$dir/manifest" || return 1
  ln "$dir/program" "$dir/copy" 2>/dev/null || return 1
  mv -f "$dir/copy" "$slot.app" && mv -f "$dir/manifest" "$slot.meta"
}

build_for_run() {
  if prepare_cache; then
    if reuse_program; then return 0; fi
    link_program -o "$dir/program"
    save_program || :
  else
    link_program -o "$dir/program"
  fi
}
