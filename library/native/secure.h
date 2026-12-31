// A bounded BIO pair keeps the existing nonblocking socket policy, including
// signal handling and absolute deadlines, for handshake and application data.
static void tls_flush(SITE, HTTPPeer *peer, Word until) {
  while (BIO_ctrl_pending(peer->network)) {
    char *data;
    int count = BIO_nread0(peer->network, &data);

    if (count <= 0) FAIL(40);

    bl_local_write(HERE, peer->fd, WORD(data), count, until);
    if (BIO_nread(peer->network, &data, count) != count) FAIL(40);
  }
}

static void tls_fill(SITE, HTTPPeer *peer, Word until) {
  char *data;
  int size = BIO_nwrite0(peer->network, &data);

  if (size <= 0) FAIL(40);

  int count = (int)bl_local_read(HERE, peer->fd, WORD(data), (size_t)size, until);

  if (count <= 0 || BIO_nwrite(peer->network, &data, count) != count) FAIL(40);
}

enum TLSOperation { TLS_ACCEPT, TLS_READ, TLS_WRITE, TLS_CLOSE };

static int tls_io(SITE, HTTPPeer *peer, enum TLSOperation op, void *data, int size, Word until) {
  for (;;) {
    if (rt_monotonicNanos(HERE) >= until) FAIL(41);

    ERR_clear_error();
    int n;

    if (op == TLS_ACCEPT) n = SSL_accept(peer->ssl);
    else if (op == TLS_READ) n = SSL_read(peer->ssl, data, size);
    else if (op == TLS_WRITE) n = SSL_write(peer->ssl, data, size);
    else n = SSL_shutdown(peer->ssl);

    // SSL_get_error must immediately follow the failed operation. Flush
    // pending records even on WANT_READ before waiting for the client.
    bool done = n > 0 || (op == TLS_CLOSE && n == 0);
    int error = done ? SSL_ERROR_NONE : SSL_get_error(peer->ssl, n);

    tls_flush(HERE, peer, until);
    if (done) return n;
    if (error == SSL_ERROR_WANT_WRITE) continue;
    if (error == SSL_ERROR_WANT_READ) {
      if (op == TLS_CLOSE) return 0;

      tls_fill(HERE, peer, until);
      continue;
    }
    if (op == TLS_READ && error == SSL_ERROR_ZERO_RETURN) return 0;
    ERR_clear_error();
    FAIL(40);
  }
}
