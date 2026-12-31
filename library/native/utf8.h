// Each sequence must represent one Unicode scalar as specified by RFC 3629.
// Use the scalar path for short strings and hosts without vector shuffles.
static bool scalar_utf8(const Byte *p, size_t n) {
  size_t i = 0;

  while (i < n) {
    Byte first = p[i++];

    if (first < 0x80) continue;
    if (first < 0xc2 || first > 0xf4) return false;

    size_t more = first < 0xe0 ? 1 : first < 0xf0 ? 2 : 3;

    if (n - i < more) return false;
    if ((first == 0xe0 && p[i] < 0xa0) || (first == 0xed && p[i] >= 0xa0)) return false;
    if ((first == 0xf0 && p[i] < 0x90) || (first == 0xf4 && p[i] >= 0x90)) return false;

    for (size_t k = 0; k < more; ++k) {
      if ((p[i++] & 0xc0) != 0x80) return false;
    }
  }

  return true;
}

#if defined(__has_builtin) && !defined(BLAST_SCALAR_UTF8)
#if __has_builtin(__builtin_shufflevector) && (defined(__aarch64__) || defined(__x86_64__))
#define BLAST_VECTOR_UTF8 1
typedef Byte UTF8Block __attribute__((vector_size(16)));

// Continuation bytes must appear exactly one position after any lead,
// two after a long lead and three after a four-byte lead. The three
// lookbacks cover a sequence split across two blocks.
static inline UTF8Block utf8_errors(UTF8Block before, UTF8Block bytes) {
  UTF8Block a = __builtin_shufflevector(before, bytes, 15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30);
  UTF8Block b = __builtin_shufflevector(before, bytes, 14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29);
  UTF8Block c = __builtin_shufflevector(before, bytes, 13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28);
  UTF8Block needed = (UTF8Block)((a >= 0xc0) | (b >= 0xe0) | (c >= 0xf0));
  UTF8Block actual = (UTF8Block)((bytes & 0xc0) == 0x80);

  // Exclude overlong forms, surrogates and values beyond U+10FFFF.
  UTF8Block invalid = (UTF8Block)(
    ((bytes & 0xfe) == 0xc0) | (bytes > 0xf4) |
    ((a == 0xe0) & (bytes < 0xa0)) | ((a == 0xed) & (bytes >= 0xa0)) |
    ((a == 0xf0) & (bytes < 0x90)) | ((a == 0xf4) & (bytes >= 0x90)));

  return invalid | (needed ^ actual);
}

static bool vector_utf8(const Byte *p, size_t n) {
  UTF8Block previous = {0}, errors = {0};

  while (n >= 16) {
    UTF8Block bytes;

    memcpy(&bytes, p, 16);
    errors |= utf8_errors(previous, bytes);
    previous = bytes;
    p += 16;
    n -= 16;
  }

  // Zero padding also detects a partial scalar at an exact block end.
  UTF8Block tail = {0};
  UWord bits[2];

  if (n) memcpy(&tail, p, n);
  errors |= utf8_errors(previous, tail);
  memcpy(bits, &errors, sizeof(bits));

  return (bits[0] | bits[1]) == 0;
}
#endif
#endif

static bool valid_utf8(const Byte *p, size_t n) {
  while (n >= 64) {
    UWord words[8];

    memcpy(words, p, sizeof(words));
    UWord high = words[0] | words[1] | words[2] | words[3] |
                 words[4] | words[5] | words[6] | words[7];

    if (high & UINT64_C(0x8080808080808080)) break;

    p += 64;
    n -= 64;
  }

#ifdef BLAST_VECTOR_UTF8
  if (n >= 16) return vector_utf8(p, n);
#endif
  return scalar_utf8(p, n);
}

static Word external_text(SITE, const char *p) {
  size_t n = strlen(p);

  if (!valid_utf8((const Byte *)p, n)) FAIL(5);

  return bl_from_memory(WORD(p), n);
}

Word rt_validUtf8(SITE, Word input) {
  return valid_utf8((Byte *)TEXT(input), bl_len(input));
}
