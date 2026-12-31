// Only std:http can obtain a peer. Its final reference closes the socket,
// including during unwinding or a failed handshake.
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>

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

static bool local_flags(int fd, bool client) {
  if (fcntl(fd, F_SETFD, FD_CLOEXEC) < 0) return false;

  if (client) {
    int flags = fcntl(fd, F_GETFL);

    if (flags < 0 || fcntl(fd, F_SETFL, flags | O_NONBLOCK) < 0) return false;

#if defined(SO_NOSIGPIPE)
    int enabled = 1;

    if (setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, sizeof(enabled))) return false;
#endif
  }

  return true;
}

Word bl_http_listen(SITE, Word port) {
  if ((UWord)port > UINT16_MAX) FAIL(40);

  int fd = socket(AF_INET, SOCK_STREAM, 0);

  if (fd < 0) FAIL(40);

  int reuse = 1;
  struct sockaddr_in local = {0};

  local.sin_family = AF_INET;
  local.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  local.sin_port = htons((uint16_t)port);

  if (!local_flags(fd, false) ||
      setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse)) ||
      bind(fd, (struct sockaddr *)&local, sizeof(local)) || listen(fd, 32)) {
    close(fd);
    FAIL(40);
  }

  return fd;
}

Word bl_http_port(SITE, Word listener) {
  struct sockaddr_in local = {0};
  socklen_t size = sizeof(local);

  if (getsockname((int)listener, (struct sockaddr *)&local, &size)) FAIL(40);

  return ntohs(local.sin_port);
}

Word bl_http_accept(SITE, Word listener, Word identity) {
  int fd;

  do {
    fd = accept((int)listener, NULL, NULL);
  } while (fd < 0 && (errno == EINTR || errno == ECONNABORTED));

  if (fd < 0) FAIL(40);

  if (!local_flags(fd, true)) {
    close(fd);
    FAIL(40);
  }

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

// Use one absolute deadline per operation, including interrupted waits
// and partially transferred chunks.
static void local_ready(SITE, int fd, short events, Word until) {
  struct pollfd entry = {fd, events, 0};

  for (;;) {
    Word now = rt_monotonicNanos(HERE);

    if (until <= now) FAIL(41);

    Word ms = (until - now - 1) / 1000000 + 1;
    int status = poll(&entry, 1, ms > INT_MAX ? INT_MAX : (int)ms);

    if (status < 0 && errno == EINTR) continue;
    if (status < 0 || (entry.revents & POLLNVAL)) FAIL(40);
    if (status) {
      if (rt_monotonicNanos(HERE) >= until) FAIL(41);
      return;
    }
  }
}

static ssize_t local_read(SITE, int fd, void *data, size_t size, Word until) {
  for (;;) {
    local_ready(HERE, fd, POLLIN, until);

    ssize_t n = recv(fd, data, size, 0);

    if (n < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) continue;
    if (n < 0) FAIL(40);

    return n;
  }
}

static void local_write(SITE, int fd, const char *data, Word size, Word until) {
  int flags = 0;

#if defined(MSG_NOSIGNAL)
  flags |= MSG_NOSIGNAL;
#endif

  for (Word at = 0; at < size;) {
    local_ready(HERE, fd, POLLOUT, until);

    ssize_t n = send(fd, data + at, (size_t)(size - at > 1073741824 ? 1073741824 : size - at), flags);

    if (n < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) continue;
    if (n <= 0) FAIL(40);

    at += n;
  }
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
    n = local_read(HERE, peer->fd, data, size, until);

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

  local_write(HERE, peer->fd, TEXT(data), bl_len(data), until);

  return 0;
}

Word bl_http_close(SITE, Word fd) {
  close((int)fd);
  return 0;
}
