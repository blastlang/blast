// OpenSSL owns the certificate chain, private key, verification store and
// protocol state. The immutable context can be shared by multiple servers.
#include <openssl/err.h>
#include <openssl/ssl.h>

#if OPENSSL_VERSION_NUMBER < 0x30000000L
#error "Blast TLS requires OpenSSL 3 or later"
#endif

static SSL_CTX **tls_slot(Word input) {
  return (SSL_CTX **)(void *)TEXT(input);
}

static void destroy_tls(Word input) {
  SSL_CTX_free(*tls_slot(input));
}

static int no_prompt(char *out, int size, int write, void *arg) {
  (void)out;
  (void)size;
  (void)write;
  (void)arg;
  return 0;
}

static bool tls_path(Word path) {
  return bl_len(path) > 0 && !memchr(TEXT(path), 0, (size_t)bl_len(path));
}

Word bl_tls_context(SITE, Word chain, Word key, Word authorities) {
  if (!tls_path(chain) || !tls_path(key) || !tls_path(authorities)) FAIL(49);

  ERR_clear_error();
  SSL_CTX *context = SSL_CTX_new(TLS_server_method());

  if (!context) goto failed;

  SSL_CTX_set_default_passwd_cb(context, no_prompt);
  SSL_CTX_set_verify(context, SSL_VERIFY_PEER | SSL_VERIFY_FAIL_IF_NO_PEER_CERT, NULL);
  SSL_CTX_set_session_cache_mode(context, SSL_SESS_CACHE_OFF);

  if (!SSL_CTX_set_min_proto_version(context, TLS1_3_VERSION) ||
      !SSL_CTX_set_num_tickets(context, 0) ||
      !SSL_CTX_use_certificate_chain_file(context, TEXT(chain)) ||
      !SSL_CTX_use_PrivateKey_file(context, TEXT(key), SSL_FILETYPE_PEM) ||
      !SSL_CTX_check_private_key(context) ||
      !SSL_CTX_load_verify_locations(context, TEXT(authorities), NULL)) goto failed;

  X509 *certificate = SSL_CTX_get0_certificate(context);

  time_t now = time(NULL);

  if (!certificate || now == (time_t)-1) goto failed;

  int start = ASN1_TIME_cmp_time_t(X509_get0_notBefore(certificate), now);

  if ((start != -1 && start != 0) ||
      ASN1_TIME_cmp_time_t(X509_get0_notAfter(certificate), now) != 1) goto failed;

  Word result = bl_new(TLS_LAYOUT, sizeof(context));

  *tls_slot(result) = context;
  ERR_clear_error();
  return result;

failed:
  SSL_CTX_free(context);
  ERR_clear_error();
  FAIL(49);
}
