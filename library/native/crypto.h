// The provider owns all cryptographic operations and key material.
#include <openssl/crypto.h>
#include <openssl/err.h>
#include <openssl/evp.h>
#include <openssl/x509.h>

Word rt_cryptoVersion(SITE) {
  const char *version = OpenSSL_version(OPENSSL_VERSION);

  return bl_from_memory(WORD(version), strlen(version));
}

static bool canonical_public_key(EVP_PKEY *key, Word input) {
  unsigned char *der = NULL;
  int n = i2d_PUBKEY(key, &der);
  bool canonical = der && n == bl_len(input) && !memcmp(der, TEXT(input), n);

  OPENSSL_free(der);
  return canonical;
}

static Word verify_signature(SITE, const char *algorithm, Word public_key, Word message, Word signature) {
  ERR_clear_error();
  EVP_SIGNATURE *implementation = EVP_SIGNATURE_fetch(NULL, algorithm, NULL);
  EVP_MD_CTX *ctx = NULL;
  EVP_PKEY *key = NULL;
  int result = -1;

  if (!implementation) goto done;

  const unsigned char *begin = (const unsigned char *)TEXT(public_key);
  const unsigned char *cursor = begin;
  Word n = bl_len(public_key);

  result = 0;
  if (!n || n > 4096) goto done;

  key = d2i_PUBKEY(NULL, &cursor, n);

  if (!key || cursor != begin + n || EVP_PKEY_is_a(key, algorithm) != 1 ||
      EVP_PKEY_get_size(key) != bl_len(signature) || !canonical_public_key(key, public_key))
    goto done;

  result = -1;
  ctx = EVP_MD_CTX_new();
  if (!ctx || EVP_DigestVerifyInit_ex(ctx, NULL, NULL, NULL, NULL, key, NULL) != 1) goto done;

  result = EVP_DigestVerify(ctx, (const unsigned char *)TEXT(signature), bl_len(signature),
                            (const unsigned char *)TEXT(message), bl_len(message));

done:
  EVP_MD_CTX_free(ctx);
  EVP_PKEY_free(key);
  EVP_SIGNATURE_free(implementation);
  ERR_clear_error();
  if (result < 0) FAIL(27);

  return result == 1;
}

Word rt_verifyMlDsa65(SITE, Word key, Word message, Word signature) {
  return verify_signature(HERE, "ML-DSA-65", key, message, signature);
}

Word rt_verifySlhDsaSha2_128s(SITE, Word key, Word message, Word signature) {
  return verify_signature(HERE, "SLH-DSA-SHA2-128s", key, message, signature);
}

Word rt_mlKem768SelfTest(SITE) {
  ERR_clear_error();
  EVP_PKEY_CTX *generator = EVP_PKEY_CTX_new_from_name(NULL, "ML-KEM-768", NULL);
  EVP_PKEY_CTX *sender = NULL, *receiver = NULL;
  EVP_PKEY *private_key = NULL, *public_key = NULL;
  unsigned char *der = NULL;
  unsigned char left[32], right[32], wrapped[1088];
  size_t n = 0, a = 0, b = sizeof(right);
  bool ok = false;

  if (!generator || EVP_PKEY_keygen_init(generator) <= 0 ||
      EVP_PKEY_keygen(generator, &private_key) <= 0) goto done;

  int size = i2d_PUBKEY(private_key, &der);
  const unsigned char *cursor = der;

  if (!der || size <= 0) goto done;

  public_key = d2i_PUBKEY(NULL, &cursor, size);
  if (!public_key || cursor != der + size) goto done;

  sender = EVP_PKEY_CTX_new_from_pkey(NULL, public_key, NULL);
  receiver = EVP_PKEY_CTX_new_from_pkey(NULL, private_key, NULL);
  if (!sender || !receiver || EVP_PKEY_encapsulate_init(sender, NULL) <= 0 ||
      EVP_PKEY_decapsulate_init(receiver, NULL) <= 0) goto done;

  if (EVP_PKEY_encapsulate(sender, NULL, &n, NULL, &a) <= 0 ||
      n != sizeof(wrapped) || a != sizeof(left)) goto done;

  if (EVP_PKEY_encapsulate(sender, wrapped, &n, left, &a) <= 0 ||
      n != sizeof(wrapped) || a != sizeof(left)) goto done;

  ok = EVP_PKEY_decapsulate(receiver, right, &b, wrapped, n) > 0 &&
       b == a && !CRYPTO_memcmp(left, right, a);

done:
  OPENSSL_cleanse(left, sizeof(left));
  OPENSSL_cleanse(right, sizeof(right));
  OPENSSL_free(der);
  EVP_PKEY_CTX_free(sender);
  EVP_PKEY_CTX_free(receiver);
  EVP_PKEY_free(public_key);
  EVP_PKEY_free(private_key);
  EVP_PKEY_CTX_free(generator);
  ERR_clear_error();
  return ok;
}
