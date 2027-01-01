find_openssl() {
  crypto_folder=
  crypto_library=
  if [ "${BLAST_OPENSSL_PREFIX+x}" = x ]; then
    case "$BLAST_OPENSSL_PREFIX" in
      /*) crypto_folder=$BLAST_OPENSSL_PREFIX ;;
      *) return 1 ;;
    esac
  elif [ "$os" != linux ]; then
    for candidate in /opt/homebrew/opt/openssl@4 /usr/local/opt/openssl@4 /opt/homebrew/opt/openssl@3 /usr/local/opt/openssl@3; do
      if [ -f "$candidate/lib/libcrypto.dylib" ]; then
        crypto_folder=$candidate
        break
      fi
    done
    [ -n "$crypto_folder" ] || return 1
  else
    crypto_library=$blast_crypto
    crypto_tool=openssl
    return 0
  fi
  crypto_tool=$crypto_folder/bin/openssl
  case "$os" in
    linux)
      for sub in lib lib64 lib/$(uname -m)-linux-gnu; do
        if [ -f "$crypto_folder/$sub/libcrypto.so" ]; then
          crypto_library=$crypto_folder/$sub/libcrypto.so
          break
        fi
      done ;;
    *) crypto_library=$crypto_folder/lib/libcrypto.dylib ;;
  esac
  [ -n "$crypto_library" ] && [ -f "$crypto_library" ]
}

require_openssl() {
  if ! find_openssl; then
    printf '%s\n' 'BLAST_CRYPTO_PROVIDER Install OpenSSL with the requested algorithms or set BLAST_OPENSSL_PREFIX to its absolute installation directory.' >&2
    exit 2
  fi
}

require_tls() {
  if ! find_openssl; then
    printf '%s\n' 'BLAST_TLS_PROVIDER Install OpenSSL 3 or later or set BLAST_OPENSSL_PREFIX to its absolute installation directory.' >&2
    exit 2
  fi
  case "$crypto_library" in
    -lcrypto) tls_library=-lssl; return ;;
    -l:libcrypto.so.*) tls_library="-l:libssl.so.${crypto_library##*.}"; return ;;
    */libcrypto.so) tls_library=${crypto_library%/*}/libssl.so ;;
    */libcrypto.dylib) tls_library=${crypto_library%/*}/libssl.dylib ;;
    *) tls_library= ;;
  esac
  if [ ! -f "$tls_library" ]; then
    printf '%s\n' 'BLAST_TLS_PROVIDER Install libssl and libcrypto in the same prefix.' >&2
    exit 2
  fi
}
