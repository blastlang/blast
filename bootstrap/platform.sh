# Shared by the bootstrapper and the script driver. Hash the byte stream,
# not a filename or a prior copy of a file being compiled.
case "$(uname -s)" in
  Darwin) os=darwin ;;
  Linux) os=linux ;;
  *) printf '%s\n' 'Blast currently requires macOS or Linux.' >&2; exit 2 ;;
esac
case "$(uname -m)" in
  arm64|aarch64|x86_64) ;;
  *) printf '%s\n' 'The bootstrap needs a supported 64-bit CPU.' >&2; exit 2 ;;
esac
if [ "$os" = darwin ] && [ "$(uname -m)" = x86_64 ]; then os=darwin-x64; fi
case "$os:$(uname -m)" in
  darwin:*) blast_host=darwin-arm64 ;;
  darwin-x64:*) blast_host=darwin-x86_64 ;;
  linux:x86_64) blast_host=linux-x86_64 ;;
  linux:*) blast_host=linux-aarch64 ;;
esac
blast_link=
if [ "$os" = linux ]; then blast_link="-pthread -lcrypto -lm"; fi
blast_digest() {
  if command -v openssl >/dev/null 2>&1; then
    digest=$(openssl dgst -sha256 -r)
  elif command -v sha256sum >/dev/null 2>&1; then
    digest=$(sha256sum)
  else
    digest=$(shasum -a 256)
  fi
  digest=${digest%% *}
  case "$digest" in *[!0-9a-f]*) exit 2 ;; esac
  if [ "${#digest}" != 64 ]; then printf '%s\n' 'Invalid source digest.' >&2; exit 2; fi
  printf '%s\n' "$digest"
}
blast_check_local_compiler() {
  if [ -L "$1/out" ] || [ -L "$1/out/blastc" ]; then
    printf '%s\n' 'Refusing a symbolic link at out or out/blastc. Use BLASTC for an external compiler.' >&2
    exit 2
  fi
}
# An older checkout can leave a perfectly executable compiler with a
# different runtime ABI. Keep those binaries separate and respect BLASTC.
blast_compiler_path() {
  if [ -n "${BLASTC:-}" ]; then
    case "$BLASTC" in
      /*) printf '%s\n' "$BLASTC" ;;
      *) printf '%s\n' "$PWD/$BLASTC" ;;
    esac
    return
  fi

  blast_check_local_compiler "$1"
  seed=$(cat "$1/bootstrap/seed/sha256") || exit 2
  case "$seed" in
    *[!0-9a-f]*) seed= ;;
  esac
  if [ "${#seed}" != 64 ]; then
    printf '%s\n' 'Invalid bootstrap seed digest.' >&2
    exit 2
  fi

  file="$1/out/blastc-$blast_host-$seed"
  if [ -L "$file" ]; then
    printf '%s\n' 'Refusing a symbolic link at the cached compiler.' >&2
    exit 2
  fi
  printf '%s\n' "$file"
}

# Publish only a finished executable. If two commands start together,
# the first link wins and its peer can use the same checked compiler.
blast_require_compiler() (
  set -eu
  compiler=$(blast_compiler_path "$1") || exit 2
  if [ -f "$compiler" ] && [ -x "$compiler" ]; then
    printf '%s\n' "$compiler"
    exit 0
  fi
  if [ -n "${BLASTC:-}" ] || [ -e "$compiler" ] || [ -L "$compiler" ]; then
    printf 'Expected a native compiler executable at %s.\n' "$compiler" >&2
    exit 2
  fi

  mkdir -p "$1/out" || exit 2
  stage=$(mktemp -d "$1/out/.bootstrap.XXXXXXXX") || exit 2
  trap 'rm -rf "$stage"' EXIT
  trap 'exit 1' INT TERM HUP
  candidate="$stage/${compiler##*/}"
  /bin/sh "$1/bootstrap/native.sh" --check-seed -o "$candidate" >/dev/null || exit $?
  if [ "$(blast_compiler_path "$1")" != "$compiler" ]; then
    printf '%s\n' 'The compiler seed changed during bootstrap. Retry the command.' >&2
    exit 2
  fi
  if ! ln "$candidate" "$1/out/" 2>/dev/null; then
    if [ -L "$compiler" ] || [ ! -f "$compiler" ] || [ ! -x "$compiler" ]; then
      printf '%s\n' 'Could not publish the checked compiler.' >&2
      exit 2
    fi
  fi
  printf '%s\n' "$compiler"
)

blast_publish() {
  if [ -e "$2" ] || [ -L "$2" ]; then
    printf '%s\n' 'Refusing to overwrite an existing file.' >&2
    exit 2
  fi
  (set -C; cat "$1" > "$2")
  chmod "$3" "$2"
}
