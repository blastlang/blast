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
blast_publish() {
  if [ -e "$2" ] || [ -L "$2" ]; then
    printf '%s\n' 'Refusing to overwrite an existing file.' >&2
    exit 2
  fi
  (set -C; cat "$1" > "$2")
  chmod "$3" "$2"
}
