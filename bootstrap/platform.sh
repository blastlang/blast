# Shared by the bootstrapper and the script driver. Hash the byte stream,
# not a filename or a prior copy of a file being compiled.
case "$(uname -sm)" in
  'Darwin arm64'|'Darwin aarch64') os=darwin; blast_host=darwin-arm64 ;;
  'Darwin x86_64') os=darwin-x64; blast_host=darwin-x86_64 ;;
  'Linux arm64'|'Linux aarch64') os=linux; blast_host=linux-aarch64 ;;
  'Linux x86_64') os=linux; blast_host=linux-x86_64 ;;
  'Darwin '*|'Linux '*) printf '%s\n' 'The bootstrap needs a supported 64-bit CPU.' >&2; exit 2 ;;
  *) printf '%s\n' 'Blast currently requires macOS or Linux.' >&2; exit 2 ;;
esac

blast_link_settings() {
  blast_link=
  if [ "$os" != linux ]; then return 0; fi

  # A runtime-only installation can have the shared object without the
  # development symlink. Ask the selected compiler about its search path.
  blast_crypto=-lcrypto
  if [ "$(cc -print-file-name=libcrypto.so 2>/dev/null)" = libcrypto.so ]; then
    for blast_name in libcrypto.so.3 libcrypto.so.4; do
      blast_path=$(cc -print-file-name="$blast_name" 2>/dev/null) || break
      if [ "$blast_path" != "$blast_name" ] && [ -f "$blast_path" ]; then
        blast_crypto="-l:$blast_name"
        break
      fi
    done
  fi
  blast_link="-pthread $blast_crypto -lm"
}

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
blast_select_compiler() {
  if [ -n "${BLASTC:-}" ]; then
    case "$BLASTC" in
      /*) compiler=$BLASTC ;;
      *) compiler=$PWD/$BLASTC ;;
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

  compiler="$1/out/blastc-$blast_host-$seed"
  if [ -L "$compiler" ]; then
    printf '%s\n' 'Refusing a symbolic link at the cached compiler.' >&2
    exit 2
  fi
}

blast_compiler_path() (
  blast_select_compiler "$1"
  printf '%s\n' "$compiler"
)

# Publish only a finished executable. If two commands start together,
# the first link wins and its peer can use the same checked compiler.
blast_require_compiler() (
  set -eu
  blast_select_compiler "$1"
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
