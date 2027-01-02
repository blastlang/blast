#!/bin/sh
# Native entry point. All language and package decisions are made in Blast.
set -eu
umask 077
case "$0" in
  */*) here=${0%/*} ;;
  *) here=. ;;
esac
base=$(CDPATH= cd -- "$here/.." && pwd -P)
usage() {
  cat <<'USAGE'
Blast · native development toolchain

  blast help [topic]   Try blast help std, blast help list or blast help '?'
  blast file.blast [arguments...]
  blast run [--no-cache] [--log-level info] [path] [arguments...]
  blast check [--workspace | --profile bounded] [path]
  blast build [--debug] [--emit exe|obj|asm|ir|c] [path] -o new-output
  blast build --profile bounded [--target host|aarch64-none-elf|x86_64-none-elf] [--emit obj|asm|ir|c] path -o new-output
  blast test [--mutate|--mutate=entry] [path]
  blast verify [--mutate|--mutate=entry] [path]
  blast new folder
  blast graph [path]
  blast lock [--frozen] [path]
  blast tokens file.blast
  blast lsp
  blast fmt [--check|--stdout] file-or-directory...
  blast emit file.blast
  blast bench files [--json]
  blast bench text [--json]
  blast bench replay [--json]
  blast bench frames [--json]
  blast bench ordering [--json]
  blast bench tables [--json]
  blast bench storage [--json]
  blast bench calls [--json]
  blast bench exact [--json]
  blast bench floats [--json]
  blast bench streams [--json]
  blast bench imports [--json]
  blast bench sets [--json]
  blast bench json [--json]
  blast bench optionals [--json]
  blast bench records [--json]
  blast bench slices [--json]
  blast bench choices [--json]
  blast bench counts [--json]
  blast bench sums [--json]
  blast bench matrices [--json]
  blast bench signal [--json]
  blast bench quantiles [--json]
  blast bench expressions [--json]
  blast bench pixels [--json]
  blast bench kernels [--json] [--record NEW_DIR | --compare NEW_DIR]
  blast bench telemetry [--seed N] [--repeat N] [--row N] [--json] [--raw] [--enforce] [--max-ns N]
  blast bench telemetry --sweep NEW_DIR [--json] [--enforce] [--max-ns N]
  blast crypto check [--json]
  blast crypto verify [--json] ml-dsa-65|slh-dsa-sha2-128s KEY.der SIGNATURE ARTIFACT
  blast self-test
  blast dist new-directory
  blast bootstrap [--check-seed] [-o new-compiler]

Use --json, --frozen or --package NAME before the input. Use - for stdin.
Use check --workspace to check every local package in one project.
Check, graph, test or verify a bundled source module by name, such as std:bigint.
USAGE
}
case "${1:-}" in
  help|--help|-h)
    if [ "$#" = 1 ]; then usage; exit 0; fi
    action=help
    shift ;;
  '') usage; exit 0 ;;
  --version) printf '%s\n' 'Blast · unversioned native development build'; exit 0 ;;
  run|check|emit|build|tokens|fmt|test|verify|new|lock|graph|lsp) action=$1; shift ;;
  *) action=run ;;
esac
tool_error() {
  printf '%s\n' "$1" >&2
  exit 2
}
. "$base/bootstrap/platform.sh"
blast_select_compiler "$base"
if [ ! -f "$compiler" ] || [ ! -x "$compiler" ]; then
  compiler=$(blast_require_compiler "$base")
fi
minimum=info
reuse=yes
if [ "${BLAST_NO_CACHE:-0}" = 1 ]; then reuse=no; fi
json=no
mutate=no
frozen=no
workspace=no
member=
emit=
debug=no
profile=hosted
target=
unset BLAST_VERIFY_EDIT BLAST_PROPOSE_EDIT
export BLAST_DIAGNOSTICS=text
if [ "$action" = help ]; then
  BLAST_LIBRARY="$base/library" exec "$compiler" --help-topic "$@"
fi
if [ "$action" = lsp ]; then
  if [ "$#" != 0 ]; then tool_error 'Use blast lsp with a language client on stdin and stdout.'; fi
  export BLAST_LIBRARY="$base/library" BLAST_DIAGNOSTICS=editor
  exec "$compiler" --lsp
fi
if [ "$action" = fmt ]; then exec "$compiler" --format "$@"; fi
while [ "$#" -gt 0 ]; do
  case "$1" in
    --help|-h) usage; exit 0 ;;
    --log-level|--package|--emit|--profile|--target)
      if [ "$#" -lt 2 ] || [ -z "$2" ]; then tool_error "Provide a value for $1."; fi
      case "$1" in
        --log-level) minimum=$2 ;;
        --package) member=$2 ;;
        --profile)
          case "$2" in hosted|bounded) profile=$2 ;; *) tool_error 'Choose hosted or bounded.' ;; esac ;;
        --target)
          case "$2" in host|aarch64-none-elf|x86_64-none-elf) target=$2 ;; *) tool_error 'Choose host, aarch64-none-elf or x86_64-none-elf.' ;; esac ;;
        --emit)
          if [ "$action" != build ]; then tool_error 'Use --emit with build.'; fi
          case "$2" in exe|obj|asm|ir|c) emit=$2 ;; *) tool_error 'Choose exe, obj, asm, ir or c.' ;; esac ;;
      esac
      shift 2 ;;
    --debug)
      if [ "$action" != build ]; then tool_error 'Use --debug with build.'; fi
      debug=yes; shift ;;
    --no-cache)
      if [ "$action" != run ]; then tool_error 'Use --no-cache with run.'; fi
      reuse=no; shift ;;
    --mutate|--mutate=entry)
      case "$action" in test|verify) ;; *) tool_error 'Use --mutate with test or verify.' ;; esac
      if [ "$mutate" != no ] && [ "$mutate" != "$1" ]; then tool_error 'Choose one mutation scope.'; fi
      mutate=$1
      shift ;;
    --workspace)
      if [ "$action" != check ]; then tool_error 'Use --workspace with check.'; fi
      workspace=yes; shift ;;
    --frozen) frozen=yes; shift ;;
    --json) json=yes; BLAST_DIAGNOSTICS=json; shift ;;
    --) shift; break ;;
    --*) tool_error "Unknown option $1." ;;
    *) break ;;
  esac
done
if [ "$profile" = bounded ]; then
  case "$action" in build|check|emit) ;; *) tool_error 'Use --profile bounded with check, build or emit.' ;; esac
  if [ "$emit" = exe ]; then tool_error 'Bounded functions require an external caller. Emit obj, asm, ir or c.'; fi
  emit=${emit:-obj}
  target=${target:-host}
else
  if [ -n "$target" ]; then tool_error 'Use --target with --profile bounded.'; fi
  emit=${emit:-exe}
fi
input=.
if [ "$#" -gt 0 ] && [ "$1" != -o ]; then input=$1; shift; fi
if [ "$action" = build ]; then
  if [ "$#" -ne 2 ] || [ "$1" != -o ] || [ -z "$2" ]; then tool_error 'Provide -o and a fresh destination.'; fi
  case "$2" in /*) destination=$2 ;; *) destination=$PWD/$2 ;; esac
  if [ -e "$destination" ] || [ -L "$destination" ]; then tool_error 'Refusing to overwrite an existing file.'; fi
  if [ "$debug" = yes ]; then
    if [ "$profile" != hosted ] || [ "$emit" != exe ] || [ "$input" = - ]; then
      tool_error 'Use --debug with a hosted executable and a file or project on disk.'
    fi
    if [ "$os" != linux ]; then
      if [ -e "$destination.dSYM" ] || [ -L "$destination.dSYM" ]; then
        tool_error 'Refusing to overwrite an existing debug bundle.'
      fi
      command -v dsymutil >/dev/null 2>&1 || tool_error 'Debug builds on macOS need dsymutil.'
    fi
  fi
elif [ "$action" != run ] && [ "$#" -ne 0 ]; then
  tool_error 'Only run accepts program arguments.'
fi
case "$action" in
  tokens) exec "$compiler" --tokens "$input" ;;
  new) if [ "$input" = . ] || [ -n "$member" ] || [ "$frozen" = yes ]; then tool_error 'Use blast new folder.'; fi ;;
esac
case "$action" in
  check)
    if [ "$workspace" = yes ]; then
      if [ -n "$member" ]; then tool_error 'Choose --workspace or --package NAME.'; fi
      if [ "$profile" != hosted ]; then tool_error 'Check a bounded entry with --profile bounded.'; fi
      BLAST_LIBRARY="$base/library" BLAST_DIAGNOSTICS=workspace exec "$compiler" --driver workspace "$minimum" "" "$input" "" "$frozen" "$json"
    fi
    if [ "$profile" = hosted ] && [ "$json" = no ]; then
      BLAST_LIBRARY="$base/library" BLAST_DIAGNOSTICS="compiler-$BLAST_DIAGNOSTICS" exec "$compiler" --driver check "$minimum" "" "$input" "$member" "$frozen" no check "$blast_host"
    fi ;;
  new|lock|graph) BLAST_LIBRARY="$base/library" BLAST_DIAGNOSTICS="compiler-$BLAST_DIAGNOSTICS" exec "$compiler" --driver "$action" "$minimum" "" "$input" "$member" "$frozen" "$json" ;;
esac
dir=$(mktemp -d "${TMPDIR:-/tmp}/blast-self.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
trap 'exit 1' INT TERM HUP
if [ "$input" = - ]; then cat > "$dir/stdin"; fi
machine=$blast_host
if [ "$profile" = bounded ] && [ "$target" != host ]; then machine=$target; fi
case "$action" in
  emit) format=ir ;;
  check) if [ "$profile" = bounded ]; then format=obj; else format=check; fi ;;
  build) if [ "$emit" = exe ]; then format=obj; else format=$emit; fi ;;
  *) format=obj ;;
esac
if [ "$debug" = yes ]; then format=debug; fi
case "$action:$emit" in
  run:*|test:*|verify:*|build:exe|build:obj) blast_link_settings ;;
esac

compile_source() {
  BLAST_LIBRARY="$base/library" BLAST_DIAGNOSTICS="compiler-$BLAST_DIAGNOSTICS" "$compiler" --driver "$1" "$minimum" "$2" "$input" "$member" "$frozen" "$json" "$format" "$machine"
}
read_source() {
  if [ "$input" = - ]; then
    compile_source "$@" < "$dir/stdin"
  else
    compile_source "$@"
  fi
}
module() {
  crypto=no
  http=no
  tls=no
  if [ "$action" = check ] && [ "$json" = yes ]; then
    result=0
    export BLAST_PROPOSE_EDIT="$dir"
    read_source "$1" "$2" > "$dir/body" 2> "$dir/error" || result=$?
    unset BLAST_PROPOSE_EDIT
    if [ "$result" -ne 0 ]; then
      if [ -s "$dir/proposal" ] && BLAST_VERIFY_EDIT="$dir" read_source "$1" "$dir/verify" > /dev/null 2>&1 && [ -f "$dir/applied" ]; then
        cat "$dir/proposal" >&2
      else
        cat "$dir/error" >&2
      fi
      exit "$result"
    fi
  else
    read_source "$1" "$2" > "$dir/body"
  fi
  unit="$2.o"
  if [ "$profile" = bounded ]; then
    if [ ! -s "$2.exports" ]; then tool_error 'Missing bounded exports. Rebuild the compiler with blast bootstrap.'; fi
    return
  fi
  if [ "$format" = check ] || [ "$format" = ir ]; then return; fi

  library=core
  if [ -s "$2.http" ]; then http=yes; fi
  if [ -s "$2.tls" ]; then
    tls=yes
    reuse=no
  fi
  if [ -s "$2.library" ]; then
    library=$(cat "$2.library")
    case "$library" in json|structured|files|codecs|json_codecs|structured_codecs) ;; *) tool_error 'Unknown standard library module.' ;; esac
  fi
  if [ -s "$2.crypto" ]; then
    crypto=yes
    reuse=no
  fi
  core_format=$format
  if [ "$format" = debug ]; then core_format=obj; fi
  runtime="$dir/$library"
  processes=no
  if [ -s "$2.process" ]; then processes=yes; fi
  # A verification build and its tests can use different runtime entries.
  if [ -f "$2.needs" ]; then
    runtime="$2-$library"
    set -- "--needs=$2.needs"
  else
    set --
  fi
  if [ "$http" = yes ]; then
    runtime="$runtime-http"
    set -- "$@" --http
  fi
  if [ "$processes" = yes ]; then
    runtime="$runtime-process"
    set -- "$@" --process
  fi
  if [ "$tls" = yes ]; then
    runtime="$runtime-tls"
    set -- "$@" --tls
  fi
  if [ "$crypto" = yes ]; then
    runtime="$runtime-crypto"
    set -- "$@" --crypto
  fi
  saving=no
  match=
  if [ "$action" = run ] && prepare_cache; then
    saving=yes
    if snapshot_program; then
      match=$signature
      set -- "$@" "--reuse=$match"
    else
      set -- "$@" --record
    fi
  fi
  if [ ! -f "$runtime.$core_format" ]; then
    (cd "$base"; "$compiler" --core "library/$library.blast" "$runtime" "$core_format" "$machine" "$@") > "$runtime.$core_format"
  fi
  if [ -n "$match" ] && [ -f "$runtime.runtime" ] && [ "$(cat "$runtime.runtime")" = "$match" ]; then
    mv "$dir/snapshot" "$dir/program"
    return
  fi
  case "$format" in
    obj|debug)
      core="$runtime.o"
      if [ ! -s "$core" ] || [ ! -s "$unit" ]; then tool_error 'Missing native object. Rebuild the compiler with blast bootstrap.'; fi ;;
    asm) cat "$runtime.asm" "$dir/body" > "$dir/export" ;;
    c) cat "$runtime.c" "$dir/body" > "$dir/export" ;;
  esac
}
link_program() {
  if [ "$crypto" = yes ] || [ "$tls" = yes ]; then
    . "$base/bootstrap/openssl.sh"
    if [ "$tls" = yes ]; then
      require_tls
      set -- "$@" "$tls_library"
    else
      require_openssl
    fi
    if [ "$os" = linux ]; then set -- "$@" -pthread -lm; fi
    if [ "$os" = linux ] && [ -n "$crypto_folder" ]; then
      set -- "$@" -Xlinker -rpath -Xlinker "${crypto_library%/*}"
    fi
    cc "$unit" "$core" "$@" "$crypto_library"
  else
    cc "$unit" "$core" "$@" $blast_link
  fi
}
combine_objects() {
  if [ "$crypto" = yes ] || [ "$tls" = yes ]; then
    . "$base/bootstrap/openssl.sh"
    if [ "$tls" = yes ]; then require_tls; else require_openssl; fi
  fi
  cc -nostdlib -r "$unit" "$core" -o "$dir/product"
}
case "$action" in
  verify|test)
    if [ "$action" = verify ]; then
      module verify "$dir/release"
      link_program -o "$dir/release-app"
    fi
    mode=test
    case "$mutate" in
      --mutate) mode=challenge ;;
      --mutate=entry) mode=challenge-entry ;;
    esac
    module "$mode" "$dir/input"
    if [ "$action" = verify ] && ! cmp -s "$dir/release" "$dir/input"; then
      tool_error 'Sources changed between building and testing. Retry verification.'
    fi
    link_program -o "$dir/program"
    /bin/sh "$base/bootstrap/test.sh" "$dir" "$mode" "$(cat "$dir/input")" "$json" "$action"
    exit 0 ;;
esac
if [ "$profile" = bounded ]; then
  . "$base/bootstrap/bounded.sh"
  module bounded "$dir/input"
  build_bounded
  exit 0
fi
if [ "$action" = run ]; then . "$base/bootstrap/cache.sh"; fi
module "$action" "$dir/input"
case "$action" in
  emit) cat "$dir/body"; exit 0 ;;
  check) : ;;
  build)
    permission=600
    case "$emit" in
      exe) link_program -o "$dir/product"; permission=700 ;;
      obj) combine_objects ;;
      asm|c) cp "$dir/export" "$dir/product" ;;
      ir) cp "$dir/body" "$dir/product" ;;
    esac
    if [ "$debug" = yes ] && [ "$os" != linux ]; then
      # The linker records a map to temporary objects. Resolve it while
      # they're still alive, then keep the symbols beside the executable.
      dsymutil --verify "$dir/product" -o "$dir/symbols.dSYM"
      symbols="$dir/symbols.dSYM/Contents"
      bundle="$destination.dSYM"
      mkdir "$bundle"
      mkdir -p "$bundle/Contents/Resources/DWARF"
      blast_publish "$symbols/Info.plist" "$bundle/Contents/Info.plist" 600
      blast_publish "$symbols/Resources/DWARF/product" "$bundle/Contents/Resources/DWARF/${destination##*/}" 600
    fi
    blast_publish "$dir/product" "$destination" "$permission" ;;
  run)
    build_for_run
    "$dir/program" "$@"
    exit 0 ;;
esac
if [ "$json" = yes ]; then
  hints='[]'
  if [ -s "$dir/input.hints" ]; then hints=$(cat "$dir/input.hints"); fi
  printf '{"schema":1,"ok":true,"stage":"%s","file":%s,"source":"%s","diagnostics":%s}\n' "$action" "$(cat "$dir/input.file")" "$(cat "$dir/input")" "$hints"
else
  printf 'Built %s\n' "$destination"
fi
