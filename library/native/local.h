// Only std:http can obtain a peer. Its final reference closes the socket,
// including during unwinding or a failed handshake.
extern Word bl_accept_socket(SITE, Word);
extern Word bl_local_read(SITE, Word, Word, Word, Word);
extern Word bl_local_write(SITE, Word, Word, Word, Word);

typedef struct {
  int fd;
#ifdef BLAST_TLS
  SSL *ssl;
  BIO *network;
#endif
} HTTPPeer;

static HTTPPeer *http_peer(Word value) {
  return (HTTPPeer *)(void *)TEXT(value);
}

static void destroy_http(Word value) {
  HTTPPeer *peer = http_peer(value);

#ifdef BLAST_TLS
  SSL_free(peer->ssl);
  BIO_free(peer->network);
#endif
  close(peer->fd);
}

Word bl_http_accept(SITE, Word listener, Word identity) {
  int fd = (int)bl_accept_socket(HERE, listener);

  Word value = bl_new(HTTP_LAYOUT, sizeof(HTTPPeer));
  HTTPPeer *peer = http_peer(value);

  *peer = (HTTPPeer){.fd = fd};
  if (identity) {
#ifdef BLAST_TLS
    BIO *internal = NULL;

    ERR_clear_error();
    peer->ssl = SSL_new(*tls_slot(identity));
    if (peer->ssl && BIO_new_bio_pair(&internal, 0, &peer->network, 0)) {
      SSL_set_bio(peer->ssl, internal, internal);
      return value;
    }
    ERR_clear_error();
#endif
    bl_drop(value);
    FAIL(49);
  }

  return value;
}

#ifdef BLAST_TLS
#include "secure.h"
#endif

Word bl_http_handshake(SITE, Word client, Word until) {
#ifdef BLAST_TLS
  HTTPPeer *peer = http_peer(client);

  if (peer->ssl) {
    tls_io(HERE, peer, TLS_ACCEPT, NULL, 0, until);
    if (!SSL_get0_peer_certificate(peer->ssl) || SSL_get_verify_result(peer->ssl) != X509_V_OK) {
      FAIL(40);
    }
  }
#endif
  return 0;
}

Word bl_http_read(SITE, Word client, Word limit, Word until) {
  Byte data[8192];
  HTTPPeer *peer = http_peer(client);

  if (limit < 1) FAIL(40);

  size_t size = (UWord)limit > sizeof(data) ? sizeof(data) : (size_t)limit;
  ssize_t n;

#ifdef BLAST_TLS
  if (peer->ssl) n = tls_io(HERE, peer, TLS_READ, data, (int)size, until);
  else
#endif
    n = bl_local_read(HERE, peer->fd, WORD(data), size, until);

  Word result = bl_new(-2, n);

  if (n) memcpy(TEXT(result), data, (size_t)n);
  return result;
}

Word bl_http_write(SITE, Word client, Word data, Word until) {
  HTTPPeer *peer = http_peer(client);

#ifdef BLAST_TLS
  if (peer->ssl) {
    for (Word at = 0; at < bl_len(data);) {
      Word remaining = bl_len(data) - at;
      int size = remaining > 16384 ? 16384 : (int)remaining;

      at += tls_io(HERE, peer, TLS_WRITE, TEXT(data) + at, size, until);
    }

    tls_io(HERE, peer, TLS_CLOSE, NULL, 0, until);
    return 0;
  }
#endif

  bl_local_write(HERE, peer->fd, WORD(TEXT(data)), bl_len(data), until);

  return 0;
}
