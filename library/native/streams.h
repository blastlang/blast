// A cursor owns one descriptor. Copies share its read-ahead buffer and
// serialize each complete read, including an entire UTF-8 line.
typedef struct {
  pthread_mutex_t lock;
  int fd;
  bool eof, skip_lf;
  size_t start, end;
  Word line;
  Byte data[65536];
} FileCursor;

static FileCursor *file_cursor(Word input) {
  return (FileCursor *)(void *)TEXT(input);
}

static void destroy_stream(Word input) {
  FileCursor *cursor = file_cursor(input);

  if (cursor->fd >= 0) close(cursor->fd);
  check_sync(pthread_mutex_destroy(&cursor->lock));
}

Word bl_stream_open(SITE, Word path) {
  int fd = open_file(HERE, path, false);
  Word input = bl_new(STREAM_LAYOUT, sizeof(FileCursor));
  FileCursor *cursor = file_cursor(input);

  memset(cursor, 0, sizeof(*cursor));
  cursor->fd = fd;
  if (pthread_mutex_init(&cursor->lock, NULL)) {
    close(fd);
    buffer(input)->layout = -2;
    bl_drop(input);
    FAIL(25);
  }
  return input;
}

Word bl_stream_closed(SITE, Word input) {
  FileCursor *cursor = file_cursor(input);

  check_sync(pthread_mutex_lock(&cursor->lock));
  bool closed = cursor->fd < 0;
  check_sync(pthread_mutex_unlock(&cursor->lock));
  return closed;
}

Word bl_stream_close(SITE, Word input) {
  FileCursor *cursor = file_cursor(input);

  check_sync(pthread_mutex_lock(&cursor->lock));
  int status = cursor->fd < 0 ? 0 : close(cursor->fd);
  cursor->fd = -1;
  check_sync(pthread_mutex_unlock(&cursor->lock));
  if (status) FAIL(7);
  return 0;
}

// Defer looking for LF until the next read. A CR at the end of a
// short read can finish a line without waiting for a second packet.
static int fill_cursor(FileCursor *cursor) {
  for (;;) {
    if (cursor->start == cursor->end) {
      if (cursor->eof) return 0;
      ssize_t got;
      do {
        got = read(cursor->fd, cursor->data, sizeof(cursor->data));
      } while (got < 0 && errno == EINTR);
      if (got < 0) return -1;
      if (!got) {
        cursor->eof = true;
        return 0;
      }
      cursor->start = 0;
      cursor->end = (size_t)got;
    }
    if (!cursor->skip_lf) return 1;
    cursor->skip_lf = false;
    if (cursor->data[cursor->start] != '\n') return 1;
    ++cursor->start;
  }
}

Word bl_stream_chunk(SITE, Word input, Word limit) {
  if (limit < 1) FAIL(42);
  FileCursor *cursor = file_cursor(input);
  Word result = 0;

  check_sync(pthread_mutex_lock(&cursor->lock));
  int status = cursor->fd < 0 ? -2 : fill_cursor(cursor);
  if (status > 0) {
    size_t count = cursor->end - cursor->start;
    if (count > (size_t)limit) count = (size_t)limit;
    result = bl_new(-2, count);
    memcpy(TEXT(result), cursor->data + cursor->start, count);
    cursor->start += count;
  }
  check_sync(pthread_mutex_unlock(&cursor->lock));
  if (status < 0) FAIL(status == -2 ? 46 : 7);
  return result;
}

static Word read_line(FileCursor *cursor, Word limit, Word *error) {
  Word value = 0;
  for (;;) {
    int status = fill_cursor(cursor);
    if (status < 0) {
      *error = 7;
      break;
    }
    if (!status) break;

    const Byte *start = cursor->data + cursor->start;
    size_t size = cursor->end - cursor->start;
    size_t n = 0;
    while (n < size && start[n] != '\r' && start[n] != '\n') ++n;

    Word used = value ? bl_len(value) : 0;
    if ((Word)n > limit - used) {
      *error = 47;
      break;
    }
    if (!value) {
      value = bl_new(-1, n);
    } else if ((Word)n > buffer(value)->capacity - used) {
      // Never double past the requested bound when a line straddles reads.
      Word current = buffer(value)->capacity;
      Word capacity = current > limit / 2 ? limit : current * 2;
      if (capacity < used + (Word)n) capacity = used + (Word)n;
      Word larger = bl_new(-1, capacity);
      memcpy(TEXT(larger), TEXT(value), used);
      bl_drop(value);
      value = larger;
    }
    memcpy(TEXT(value) + used, start, n);
    buffer(value)->length = used + (Word)n;
    cursor->start += n;
    if (n < size) {
      ++cursor->start;
      cursor->skip_lf = start[n] == '\r';
      break;
    }
  }

  if (!value) return 0;
  TEXT(value)[bl_len(value)] = 0;
  if (!*error && !valid_utf8((const Byte *)TEXT(value), bl_len(value))) *error = 5;
  if (*error) {
    bl_drop(value);
    return 0;
  }

  // std:streams::Line owns the text and carries its one-based position.
  static const Byte layout[] = {0, 1};
  Word line = bl_new(WORD(layout), 2);
  bl_put(line, 0, ++cursor->line);
  bl_put(line, 1, value);
  return line;
}

Word bl_stream_line(SITE, Word input, Word limit) {
  if (limit < 1) FAIL(42);
  FileCursor *cursor = file_cursor(input);

  check_sync(pthread_mutex_lock(&cursor->lock));
  Word error = cursor->fd < 0 ? 46 : 0;
  Word line = error ? 0 : read_line(cursor, limit, &error);
  if (error && cursor->fd >= 0) {
    close(cursor->fd);
    cursor->fd = -1;
  }
  check_sync(pthread_mutex_unlock(&cursor->lock));
  if (error) FAIL(error);
  return line;
}
