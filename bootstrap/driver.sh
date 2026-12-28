#!/bin/sh
# Native entry point. All language and package decisions are made in Blast.
set -eu
umask 077
base=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd -P)
compiler=${BLASTC:-"$base/out/blastc"}
case "$compiler" in /*) ;; *) compiler=$PWD/$compiler ;; esac
usage() {
  cat <<'USAGE'
Blast · native development toolchain

  blast file.blast [arguments...]
  blast run [--no-cache] [--log-level info] [path] [arguments...]
  blast check [--profile bounded] [path]
  blast build [--emit exe|obj|asm|llvm] [path] -o new-output
  blast build --profile bounded [--target host|aarch64-none-elf|x86_64-none-elf] [--emit obj|asm|llvm] path -o new-output
  blast test [--mutate] [path]
  blast verify [--mutate] [path]
  blast new folder
  blast graph [path]
  blast lock [--frozen] [path]
  blast tokens file.blast
  blast emit file.blast
  blast bench files [--json]
  blast bench telemetry [--seed N] [--repeat N] [--row N] [--json] [--raw] [--enforce] [--max-ns N]
  blast bench telemetry --sweep NEW_DIR [--json] [--enforce] [--max-ns N]
  blast crypto check [--json]
  blast crypto verify [--json] ml-dsa-65|slh-dsa-sha2-128s KEY.der SIGNATURE ARTIFACT
  blast self-test
  blast dist new-directory
  blast bootstrap [--check-seed] [-o new-compiler]

Use --json, --frozen or --package NAME before the input. Use - for stdin.
USAGE
}
case "${1:-}" in
  --help|-h|'') usage; exit 0 ;;
  --version) printf '%s\n' 'Blast · unversioned native development build'; exit 0 ;;
  run|check|emit|build|tokens|test|verify|new|lock|graph) action=$1; shift ;;
  *) action=run ;;
esac
tool_error() {
  printf '%s\n' "$1" >&2
  exit 2
}
. "$base/bootstrap/platform.sh"
if [ -z "${BLASTC:-}" ]; then blast_check_local_compiler "$base"; fi
if [ ! -x "$compiler" ]; then
  if [ -n "${BLASTC:-}" ] || [ -e "$compiler" ] || [ -L "$compiler" ]; then
    tool_error "Expected a native compiler executable at $compiler."
  fi
  /bin/sh "$base/bootstrap/native.sh" -o "$compiler" > /dev/null
fi
minimum=info
reuse=yes
if [ "${BLAST_NO_CACHE:-0}" = 1 ]; then reuse=no; fi
json=no
mutate=no
frozen=no
member=
emit=
profile=hosted
target=
unset BLAST_VERIFY_EDIT BLAST_PROPOSE_EDIT
export BLAST_DIAGNOSTICS=text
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
          case "$2" in exe|obj|asm|llvm) emit=$2 ;; *) tool_error 'Choose exe, obj, asm or llvm.' ;; esac ;;
      esac
      shift 2 ;;
    --no-cache)
      if [ "$action" != run ]; then tool_error 'Use --no-cache with run.'; fi
      reuse=no; shift ;;
    --mutate)
      case "$action" in test|verify) mutate=yes ;; *) tool_error 'Use --mutate with test or verify.' ;; esac
      shift ;;
    --frozen) frozen=yes; shift ;;
    --json) json=yes; BLAST_DIAGNOSTICS=json; shift ;;
    --) shift; break ;;
    --*) tool_error "Unknown option $1." ;;
    *) break ;;
  esac
done
if [ "$profile" = bounded ]; then
  case "$action" in build|check|emit) ;; *) tool_error 'Use --profile bounded with check, build or emit.' ;; esac
  if [ "$emit" = exe ]; then tool_error 'Bounded functions require an external caller. Emit obj, asm or llvm.'; fi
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
elif [ "$action" != run ] && [ "$#" -ne 0 ]; then
  tool_error 'Only run accepts program arguments.'
fi
case "$action" in
  tokens) exec "$compiler" --tokens "$input" ;;
  new) if [ "$input" = . ] || [ -n "$member" ] || [ "$frozen" = yes ]; then tool_error 'Use blast new folder.'; fi ;;
esac
case "$action" in
  new|lock|graph) exec "$compiler" --driver "$action" "$minimum" "" "$input" "$member" "$frozen" "$json" ;;
esac
dir=$(mktemp -d "${TMPDIR:-/tmp}/blast-self.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
trap 'exit 1' INT TERM HUP
if [ "$input" = - ]; then cat > "$dir/stdin"; fi
compile_source() {
  # Use the compact protocol when bootstrapping from an earlier seed.
  if [ -z "$member" ] && [ "$frozen" = no ] && [ "$json" = no ]; then
    "$compiler" --driver "$1" "$minimum" "$2" "$input"
  else
    "$compiler" --driver "$1" "$minimum" "$2" "$input" "$member" "$frozen" "$json"
  fi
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
  if [ "$action" = check ] && [ "$json" = yes ]; then
    result=0
    export BLAST_PROPOSE_EDIT="$dir"
    read_source "$1" "$2" > "$dir/body.ll" 2> "$dir/error" || result=$?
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
    read_source "$1" "$2" > "$dir/body.ll"
  fi
  if [ "$profile" = bounded ]; then
    if [ ! -s "$2.exports" ]; then tool_error 'This compiler does not support the bounded profile. Rebuild it with blast bootstrap.'; fi
    {
      printf 'source_filename = "blast-%s"\n' "$(cat "$2")"
      if [ "$target" != host ]; then printf 'target triple = "%s"\n' "$target"; fi
      cat "$dir/body.ll"
    } > "$dir/unit.ll"
    return
  fi
  if [ ! -f "$dir/core.ll" ]; then
    (cd "$base"; "$compiler" --core library/core.blast) > "$dir/core.ll"
  fi
  cat "$base/library/llvm/platform/$os.ll" "$base/library/llvm/values.ll" "$base/library/llvm/control.ll" \
    "$base/library/llvm/text.ll" "$base/library/llvm/utf8.ll" "$base/library/llvm/io.ll" \
    "$base/library/llvm/files.ll" "$base/library/llvm/paths.ll" "$base/library/llvm/exact.ll" \
    "$base/library/llvm/threads.ll" "$dir/core.ll" "$dir/body.ll" > "$dir/unit.ll"
  if [ -s "$2.crypto" ]; then
    crypto=yes
    reuse=no
    cat "$base/library/llvm/crypto.ll" >> "$dir/unit.ll"
  fi
}
compile_ir() {
  if [ "$profile" = bounded ] && [ "$target" != host ]; then set -- -target "$target" "$@"; fi
  clang -x ir -Wno-override-module - "$@" < "$dir/unit.ll"
}
link_program() {
  if [ "$crypto" = yes ]; then
    . "$base/bootstrap/openssl.sh"
    require_openssl
    if [ "$os" = linux ]; then set -- "$@" -pthread; fi
    if [ "$os" = linux ] && [ "$crypto_library" != -lcrypto ]; then
      set -- "$@" -Xlinker -rpath -Xlinker "${crypto_library%/*}"
    fi
    compile_ir "$@" -x none "$crypto_library"
  else
    compile_ir "$@" $blast_link
  fi
}
case "$action" in
  verify|test)
    if [ "$action" = verify ]; then
      module build "$dir/release"
      link_program -O2 -o "$dir/release-app"
    fi
    mode=test
    if [ "$mutate" = yes ]; then mode=challenge; fi
    module "$mode" "$dir/input"
    if [ "$action" = verify ] && ! cmp -s "$dir/release" "$dir/input"; then
      tool_error 'Sources changed between building and testing. Retry verification.'
    fi
    link_program -O0 -o "$dir/program"
    /bin/sh "$base/bootstrap/test.sh" "$dir" "$mode" "$(cat "$dir/input")" "$json" "$action"
    exit 0 ;;
esac
if [ "$profile" = bounded ]; then
  . "$base/bootstrap/bounded.sh"
  module bounded "$dir/input"
  build_bounded
  exit 0
fi
module "$action" "$dir/input"
case "$action" in
  emit) cat "$dir/unit.ll"; exit 0 ;;
  check) compile_ir -S -emit-llvm -o /dev/null ;;
  build)
    permission=600
    case "$emit" in
      exe) link_program -O2 -o "$dir/product"; permission=700 ;;
      obj) compile_ir -O2 -c -o "$dir/product" ;;
      asm) compile_ir -O2 -S -o "$dir/product" ;;
      llvm) cp "$dir/unit.ll" "$dir/product" ;;
    esac
    blast_publish "$dir/product" "$destination" "$permission" ;;
  run)
    . "$base/bootstrap/cache.sh"
    build_for_run
    "$dir/program" "$@"
    exit 0 ;;
esac
if [ "$json" = yes ]; then
  hints='[]'
  if [ -s "$dir/input.hints" ]; then hints=$(cat "$dir/input.hints"); fi
  printf '{"schema":1,"ok":true,"stage":"%s","file":%s,"source":"%s","diagnostics":%s}\n' "$action" "$(cat "$dir/input.file")" "$(cat "$dir/input")" "$hints"
elif [ "$action" = check ]; then
  printf '%s · Syntax and types checked.\n' "$input"
  if [ -s "$dir/input.hints" ]; then cat "$dir/input.hints"; printf '\n'; fi
else
  printf 'Built %s\n' "$destination"
fi
