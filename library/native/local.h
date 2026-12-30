// The OS boundary for std:http. Only the installed module can import these
// primitives. It owns each descriptor until the corresponding finally block.
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>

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

Word bl_http_accept(SITE, Word listener) {
  int fd;

  do {
    fd = accept((int)listener, NULL, NULL);
  } while (fd < 0 && (errno == EINTR || errno == ECONNABORTED));

  if (fd < 0) FAIL(40);

  if (!local_flags(fd, true)) {
    close(fd);
    FAIL(40);
  }

  return fd;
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
    if (status) return;
  }
}

Word bl_http_read(SITE, Word client, Word limit, Word until) {
  Byte data[8192];

  if (limit < 1) FAIL(40);

  size_t size = (UWord)limit > sizeof(data) ? sizeof(data) : (size_t)limit;

  for (;;) {
    local_ready(HERE, (int)client, POLLIN, until);

    ssize_t n = recv((int)client, data, size, 0);

    if (n < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) continue;
    if (n < 0) FAIL(40);

    Word result = bl_new(-2, n);

    if (n) memcpy(TEXT(result), data, (size_t)n);

    return result;
  }
}

Word bl_http_write(SITE, Word client, Word data, Word until) {
  int flags = 0;

#if defined(MSG_NOSIGNAL)
  flags |= MSG_NOSIGNAL;
#endif

  for (Word at = 0; at < bl_len(data);) {
    local_ready(HERE, (int)client, POLLOUT, until);

    ssize_t n = send((int)client, TEXT(data) + at, chunk(bl_len(data) - at), flags);

    if (n < 0 && (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) continue;
    if (n <= 0) FAIL(40);

    at += n;
  }

  return 0;
}

Word bl_http_close(SITE, Word fd) {
  close((int)fd);
  return 0;
}
