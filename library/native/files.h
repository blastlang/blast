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

static const char *path_text(SITE, Word path, Word error) {
  if (memchr(TEXT(path), 0, bl_len(path))) FAIL(error);

  return TEXT(path);
}

Word bl_open_descriptor(Word address, Word output) {
  const char *p = (const char *)(intptr_t)address;
  int flags = output ? O_WRONLY | O_CREAT | O_EXCL : O_RDONLY;
  int fd;

  do {
    fd = open(p, flags | O_CLOEXEC, 0600);
  } while (fd < 0 && errno == EINTR);

  return fd;
}

Word bl_regular_size(Word fd) {
  struct stat st;

  return !fstat((int)fd, &st) && S_ISREG(st.st_mode) ? st.st_size : -1;
}

static size_t chunk(Word n) { return n > 1073741824 ? 1073741824 : (size_t)n; }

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
    bool ok = bl_send(fd, contents, 0) && (!previous || !fchmod(fd, previous->st_mode & 0777)) && !fsync(fd);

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

  if (bl_regular_size(fd) < 0) {
    close(fd);
    FAIL(7);
  }

  return bl_input(HERE, fd, 1, -1);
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
