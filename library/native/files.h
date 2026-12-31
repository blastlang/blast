#include <sys/file.h>

#if defined(__APPLE__)
#include <CommonCrypto/CommonDigest.h>
#else
#include <openssl/sha.h>
#endif

Word rt_sha256(SITE, Word input) {
  static const char hex[] = "0123456789abcdef";
  Byte digest[32];
  const Byte *p = (const Byte *)TEXT(input);
  size_t n = bl_len(input);

#if defined(__APPLE__)
  if (n > UINT32_MAX || !CC_SHA256(p, (CC_LONG)n, digest)) FAIL(21);
#else
  if (!SHA256(p, n, digest)) FAIL(21);
#endif

  Word out = bl_new(-1, 64);

  for (int i = 0; i < 32; ++i) {
    TEXT(out)[2 * i] = hex[digest[i] >> 4];
    TEXT(out)[2 * i + 1] = hex[digest[i] & 15];
  }

  return out;
}

Word bl_args(SITE, Word argc, Word argv) {
  char **v = (char **)(intptr_t)argv;
  Word result = bl_new(1, argc > 0 ? argc - 1 : 0);

  for (Word i = 1; i < argc; ++i) {
    bl_put(result, i - 1, bl_external_text(HERE, WORD(v[i]), (Word)strlen(v[i])));
  }

  return result;
}

Word rt_envOr(SITE, Word key, Word fallback) {
  Word n = bl_len(key);

  if (!n || memchr(TEXT(key), 0, n) || memchr(TEXT(key), '=', n)) FAIL(22);

  const char *p = getenv(TEXT(key));

  return p ? bl_external_text(HERE, WORD(p), (Word)strlen(p)) : bl_keep(fallback);
}

static const char *path_text(SITE, Word path, Word error) {
  if (memchr(TEXT(path), 0, bl_len(path))) FAIL(error);

  return TEXT(path);
}

static int open_file(SITE, Word path, bool output) {
  const char *p = path_text(HERE, path, output ? 8 : 7);
  int flags = output ? O_WRONLY | O_CREAT | O_EXCL : O_RDONLY;
  int fd;

  do {
    fd = open(p, flags | O_CLOEXEC, 0600);
  } while (fd < 0 && errno == EINTR);

  if (fd < 0) FAIL(output ? 8 : 7);

  return fd;
}

static size_t chunk(Word n) { return n > 1073741824 ? 1073741824 : (size_t)n; }

static bool send_all(int fd, Word data) {
  for (Word at = 0; at < bl_len(data);) {
    ssize_t sent = write(fd, TEXT(data) + at, chunk(bl_len(data) - at));

    if (sent < 0 && errno == EINTR) continue;
    if (sent <= 0) return false;

    at += sent;
  }

  return true;
}

Word rt_write(SITE, Word text) {
  if (!send_all(1, text)) FAIL(8);
  return 0;
}

static Word write_line(SITE, int fd, Word text) {
  static const Word newline[] = {-1, 1, 1, -1, 10};
  Word line = bl_concat(text, WORD(newline));
  bool sent = send_all(fd, line);

  bl_drop(line);

  if (!sent) FAIL(8);

  return 0;
}

Word bl_print(SITE, Word text) { return write_line(HERE, 1, text); }
Word rt_warn(SITE, Word text) { return write_line(HERE, 2, text); }

Word rt_writeText(SITE, Word path, Word text) {
  int fd = open_file(HERE, path, true);
  bool done = send_all(fd, text);

  if (close(fd) || !done) FAIL(8);

  return 0;
}

Word rt_writeBytes(SITE, Word path, Word contents) {
  return rt_writeText(HERE, path, contents);
}

static Word read_input(SITE, int fd, bool file, Word layout) {
  Word data = bl_new(layout, 8192);

  buffer(data)->length = 0;

  for (;;) {
    Word pos = bl_len(data);
    Word room = buffer(data)->capacity - pos;

    if (!room) {
      Word need = 1;
      struct stat st;

      if (file && pos == 8192 && !fstat(fd, &st) && S_ISREG(st.st_mode) &&
          st.st_size > pos && st.st_size - pos < 1073741824) {
        need += st.st_size - pos;
      }

      bl_reserve(WORD(&data), need);
      continue;
    }

    ssize_t got = read(fd, TEXT(data) + pos, chunk(room));

    if (!got) break;
    if (got < 0 && errno == EINTR) continue;

    if (got < 0) {
      if (file) close(fd);
      bl_drop(data);
      FAIL(7);
    }

    buffer(data)->length += got;
  }

  if (file) close(fd);

  TEXT(data)[bl_len(data)] = 0;

  if (layout == -1 && !rt_validUtf8(HERE, data)) {
    bl_drop(data);
    FAIL(5);
  }

  return data;
}

Word rt_readText(SITE, Word path) { return read_input(HERE, open_file(HERE, path, false), true, -1); }
Word rt_readBytes(SITE, Word path) { return read_input(HERE, open_file(HERE, path, false), true, -2); }
Word rt_readStdin(SITE) { return read_input(HERE, 0, false, -1); }
Word rt_readStdinBytes(SITE) { return read_input(HERE, 0, false, -2); }

// Return after a single successful read. A caller speaking a framed
// protocol must be able to reply while the input pipe is still open.
Word rt_readChunk(SITE, Word limit) {
  if (limit < 1) FAIL(42);

  size_t size = limit < 65536 ? (size_t)limit : 65536;
  Word data = bl_new(-2, size);
  ssize_t n;

  do {
    n = read(0, TEXT(data), size);
  } while (n < 0 && errno == EINTR);

  if (n < 0) {
    bl_drop(data);
    FAIL(7);
  }

  buffer(data)->length = n;
  TEXT(data)[n] = 0;
  return data;
}

Word rt_readRange(SITE, Word path, Word offset, Word count) {
  int fd = open_file(HERE, path, false);
  off_t end = lseek(fd, 0, SEEK_END);

  if (offset < 0 || offset > end || count < 0 || count > end - offset) {
    close(fd);
    FAIL(20);
  }

  Word bytes = bl_new(-2, count);

  for (Word pos = 0; pos < count;) {
    ssize_t got = pread(fd, TEXT(bytes) + pos, chunk(count - pos), offset + pos);

    if (got < 0 && errno == EINTR) continue;

    if (got <= 0) {
      close(fd);
      bl_drop(bytes);
      FAIL(20);
    }

    pos += got;
  }

  close(fd);
  return bytes;
}

Word rt_fileContains(SITE, Word path, Word needle) {
  int fd = open_file(HERE, path, false);
  Word n = bl_len(needle);

  if (!n) {
    close(fd);
    return 1;
  }

  size_t size = n > 65536 ? (size_t)n : 65536;
  char *buf = malloc(size + n);
  size_t kept = 0;
  bool found = false;
  bool bad = false;

  if (!buf) bl_no_memory();

  while (!found) {
    ssize_t got = read(fd, buf + kept, chunk(size));

    if (got < 0 && errno == EINTR) continue;

    if (got <= 0) {
      bad = got < 0;
      break;
    }

    size_t length = kept + got;

    found = memmem(buf, length, TEXT(needle), n) != NULL;
    kept = length < (size_t)n ? length : (size_t)n - 1;
    memmove(buf, buf + length - kept, kept);
  }

  free(buf);
  close(fd);

  if (bad) FAIL(7);

  return found;
}

Word rt_pathKind(SITE, Word path) {
  struct stat st;

  if (!lstat(path_text(HERE, path, 7), &st)) return bl_kind(0, 0, st.st_mode & S_IFMT);
  if (errno == ENOENT || errno == ENOTDIR) return bl_kind(0, 0, -1);

  FAIL(7);
}

Word rt_canonicalPath(SITE, Word path) {
  char *p = realpath(path_text(HERE, path, 7), NULL);

  if (!p) FAIL(7);

  size_t len = strlen(p);
  bool valid = bl_valid_utf8(WORD(p), (Word)len);
  Word out = valid ? bl_from_memory(WORD(p), len) : 0;

  free(p);

  if (!valid) FAIL(5);

  return out;
}

Word rt_createDir(SITE, Word path) {
  if (mkdir(path_text(HERE, path, 7), 0700)) FAIL(8);
  return 0;
}

Word rt_listDir(SITE, Word path) {
  DIR *dir = opendir(path_text(HERE, path, 7));

  if (!dir) FAIL(7);

  Word entries = bl_new(1, 0);
  Word error = 0;

  for (;;) {
    errno = 0;
    struct dirent *entry = readdir(dir);

    if (!entry) {
      if (errno) error = 7;
      break;
    }

    const char *name = entry->d_name;

    if (!strcmp(name, ".") || !strcmp(name, "..")) continue;

    size_t n = strlen(name);

    if (!bl_valid_utf8(WORD(name), (Word)n)) {
      error = 5;
      break;
    }

    Word text = bl_from_memory(WORD(name), n);

    bl_push(HERE, WORD(&entries), text);
    bl_drop(text);
  }

  if (closedir(dir)) error = 7;

  if (error) {
    bl_drop(entries);
    FAIL(error);
  }

  return entries;
}

// Finish the complete write before exposing the new inode. For first writes
// link() publishes it only if no other writer has already created the name.
static int publish_file(const char *name, Word contents, const struct stat *previous, bool create) {
  size_t n = strlen(name);
  char *temp = malloc(n + 8);

  if (!temp) bl_no_memory();

  memcpy(temp, name, n);
  memcpy(temp + n, ".XXXXXX", 8);

  int fd = mkstemp(temp);
  int status = -1;

  if (fd >= 0) {
    bool ok = send_all(fd, contents) && (!previous || !fchmod(fd, previous->st_mode & 0777)) && !fsync(fd);

    if (close(fd)) ok = false;

    if (ok && create) {
      if (!link(temp, name)) {
        status = 1;
      } else if (errno == EEXIST) {
        struct stat found;

        if (!lstat(name, &found) && S_ISREG(found.st_mode)) status = 0;
      }
    } else if (ok && !rename(temp, name)) {
      status = 1;
    }

    if (create || status != 1) unlink(temp);
  }

  free(temp);

  return status;
}

static Word replace_file(SITE, Word path, Word contents, bool preserve) {
  const char *name = path_text(HERE, path, 7);
  struct stat st;

  if (preserve && (lstat(name, &st) || !S_ISREG(st.st_mode))) FAIL(8);
  if (publish_file(name, contents, preserve ? &st : NULL, false) < 0) FAIL(8);

  return 0;
}

static int open_snapshot(SITE, const char *name, bool writing) {
  int flags = writing ? O_RDWR : O_RDONLY;
  int fd;

  do {
    fd = open(name, flags | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK);
  } while (fd < 0 && errno == EINTR);

  if (fd < 0 && errno != ENOENT) FAIL(writing ? 8 : 7);

  return fd;
}

Word rt_readTextIfPresent(SITE, Word path) {
  int fd = open_snapshot(HERE, path_text(HERE, path, 7), false);

  if (fd < 0) return 0;

  struct stat st;

  if (fstat(fd, &st) || !S_ISREG(st.st_mode)) {
    close(fd);
    FAIL(7);
  }

  return read_input(HERE, fd, true, -1);
}

// Lock the file we observed, then check the name again. A writer ahead
// of us may have replaced the inode while we were waiting for its lock.
static int commit_snapshot(int fd, const char *name, Word expected, Word contents) {
  struct stat opened, current;

  if (fstat(fd, &opened) || !S_ISREG(opened.st_mode)) return -1;

  while (flock(fd, LOCK_EX)) {
    if (errno != EINTR) return -1;
  }

  if (lstat(name, &current)) return errno == ENOENT ? 0 : -1;
  if (!S_ISREG(current.st_mode)) return -1;
  if (opened.st_dev != current.st_dev || opened.st_ino != current.st_ino) return 0;
  if (current.st_size != bl_len(expected)) return 0;

  char data[8192];

  for (Word at = 0; at < bl_len(expected);) {
    size_t n = chunk(bl_len(expected) - at);
    ssize_t got = read(fd, data, n < sizeof(data) ? n : sizeof(data));

    if (got < 0 && errno == EINTR) continue;
    if (got < 0) return -1;
    if (!got || memcmp(data, TEXT(expected) + at, got)) return 0;

    at += got;
  }

  if (bl_len(expected) == bl_len(contents) && !memcmp(TEXT(expected), TEXT(contents), bl_len(expected))) return 1;

  return publish_file(name, contents, &current, false);
}

Word rt_commitText(SITE, Word path, Word expected, Word contents) {
  const char *name = path_text(HERE, path, 8);
  int status;

  if (!expected) {
    status = publish_file(name, contents, NULL, true);
  } else {
    int fd = open_snapshot(HERE, name, true);

    if (fd < 0) return 0;

    status = commit_snapshot(fd, name, expected, contents);
    close(fd);
  }

  if (status < 0) FAIL(8);

  return status;
}

// The data file has already been synchronized and atomically published.
// A later error syncing the directory leaves the outcome uncertain.
Word bl_database_commit(SITE, Word path, Word expected, Word contents) {
  if (!rt_commitText(HERE, path, expected, contents)) return 0;

  const char *name = TEXT(path);
  const char *slash = strrchr(name, '/');
  int directory;
  if (!slash) {
    directory = open(".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  } else {
    size_t length = slash == name ? 1 : (size_t)(slash - name);
    char *parent = strndup(name, length);
    if (!parent) bl_no_memory();
    directory = open(parent, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    free(parent);
  }
  if (directory < 0) FAIL(48);
  int status;
  do {
    status = fsync(directory);
  } while (status && errno == EINTR);
  if (close(directory) || status) FAIL(48);
  return 1;
}

Word rt_replaceTextFile(SITE, Word path, Word contents) {
  return replace_file(HERE, path, contents, false);
}

Word rt_rewriteTextFile(SITE, Word path, Word contents) {
  return replace_file(HERE, path, contents, true);
}

static Word read_snapshot(SITE, Word names, Word table, Word layout) {
  Word n = bl_len(names);
  Word values = bl_get(table, 1);

  for (Word i = 0; i < n; ++i) {
    Word path = bl_get(names, i);
    Word *pos = PTR(bl_slot(bl_get(table, 2), bl_probe(table, path)));

    if (*pos) FAIL(19);

    bl_put(values, i, read_input(HERE, open_file(HERE, path, false), true, layout));
    *pos = i + 1;
  }

  return 0;
}

static Word snapshot(SITE, Word names, Word layout) {
  Word n = bl_len(names);
  Word table = bl_new(1, 3);

  bl_put(table, 0, bl_keep(names));
  bl_put(table, 1, bl_new(1, n));
  bl_put(table, 2, bl_table_index(n));

  if (active_guard) {
    Word status;
    Word error = protect(read_snapshot, HERE, names, table, layout, &status);

    if (error) {
      bl_drop(table);
      propagate(frame, error);
    }
  } else {
    read_snapshot(HERE, names, table, layout);
  }

  return table;
}

Word rt_loadFiles(SITE, Word names) { return snapshot(HERE, names, -2); }
Word rt_loadTextFiles(SITE, Word names) { return snapshot(HERE, names, -1); }
Word rt_hasFile(SITE, Word files, Word path) { return bl_table_has(files, path); }
Word rt_hasTextFile(SITE, Word files, Word path) { return bl_table_has(files, path); }
Word bl_file_count(SITE, Word files) { return bl_len(bl_get(files, 0)); }
