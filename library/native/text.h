Word bl_text(const void *p, size_t size) {
  Word value = bl_new(-1, size);

  if (size) memcpy(TEXT(value), p, size);

  return value;
}

static Word external_text(SITE, const char *p) {
  size_t n = strlen(p);

  if (!valid_utf8((const Byte *)p, n)) FAIL(5);

  return bl_text(p, n);
}

// Valid UTF-8 has the same unsigned byte order as Unicode scalar values.
// Use the full stored lengths, including any embedded zero bytes.
Word bl_text_compare(Word left, Word right) {
  if (left == right) return 0;

  Word a = bl_len(left), b = bl_len(right);
  int order = memcmp(TEXT(left), TEXT(right), (size_t)(a < b ? a : b));

  return order ? order : (a > b) - (a < b);
}

Word bl_concat(Word left, Word right) {
  Word n = bl_len(left), m = bl_len(right);
  Word value = bl_new(-1, n + m);

  memcpy(TEXT(value), TEXT(left), n);
  memcpy(TEXT(value) + n, TEXT(right), m);
  return value;
}

static Word append_span(Word slot, Word tail, Word first, Word length) {
  if (!length) return 0;

  // Reservation can move a unique buffer or detach a shared one. The
  // source bytes always end before the new part of the destination.
  bool self = *PTR(slot) == tail;
  Word result = bl_reserve(slot, length);
  Word n = bl_len(result);

  memcpy(TEXT(result) + n, TEXT(self ? result : tail) + first, length);
  TEXT(result)[n + length] = 0;
  buffer(result)->length = n + length;
  return 0;
}

Word bl_append(Word slot, Word tail) {
  return append_span(slot, tail, 0, bl_len(tail));
}

static size_t integer_digits(char digits[24], Word x) {
  size_t pos = 24;
  UWord magnitude = x < 0 ? -(UWord)x : (UWord)x;

  do {
    digits[--pos] = '0' + magnitude % 10;
    magnitude /= 10;
  } while (magnitude);

  if (x < 0) digits[--pos] = '-';

  return pos;
}

Word bl_int_text(Word x) {
  char digits[24];
  size_t pos = integer_digits(digits, x);

  return bl_text(digits + pos, sizeof(digits) - pos);
}

Word bl_append_int(Word slot, Word x) {
  char digits[24];
  size_t pos = integer_digits(digits, x);
  Word length = (Word)(sizeof(digits) - pos);
  Word result = bl_reserve(slot, length);
  Word n = bl_len(result);

  memcpy(TEXT(result) + n, digits + pos, length);
  TEXT(result)[n + length] = 0;
  buffer(result)->length = n + length;
  return 0;
}

Word bl_int(SITE, Word text) {
  const Byte *p = (Byte *)TEXT(text);
  bool negative = p[0] == '-';
  UWord limit = (UWord)INT64_MAX + negative;
  UWord value = 0;

  if (bl_len(text) <= negative) FAIL(4);

  for (Word i = negative; i < bl_len(text); ++i) {
    unsigned d = (unsigned)p[i] - '0';

    if (d > 9 || value > (limit - d) / 10) FAIL(4);

    value = value * 10 + d;
  }

  return negative ? (Word)-value : (Word)value;
}

Word rt_byteLength(SITE, Word text) { return bl_len(text); }

Word rt_byteAt(SITE, Word text, Word index) {
  if ((UWord)index >= (UWord)bl_len(text)) FAIL(1);

  return (Byte)TEXT(text)[index];
}

static bool boundary(Word text, Word i) {
  return i == bl_len(text) ||
    ((UWord)i < (UWord)bl_len(text) && (TEXT(text)[i] & 0xc0) != 0x80);
}

// Input text was validated at its boundary. Each byte except a UTF-8
// continuation (10xxxxxx) starts one scalar. Copying a full word supports
// unaligned offsets without reading past the end of the requested span.
static inline UWord continuations(UWord bytes) {
  return bytes & ~(bytes << 1) & UINT64_C(0x8080808080808080);
}

Word rt_countScalars(SITE, Word text, Word first, Word stop) {
  if (stop < first || !boundary(text, first) || !boundary(text, stop)) FAIL(6);

  const Byte *p = (const Byte *)TEXT(text) + first;
  size_t size = (size_t)(stop - first);
  Word count = (Word)size;

  while (size >= 32) {
    UWord block[4];

    memcpy(block, p, sizeof(block));
    count -= __builtin_popcountll(continuations(block[0])) +
             __builtin_popcountll(continuations(block[1])) +
             __builtin_popcountll(continuations(block[2])) +
             __builtin_popcountll(continuations(block[3]));
    size -= sizeof(block);
    p += sizeof(block);
  }

  for (size_t i = 0; i < size; ++i) count -= (p[i] & 0xc0) == 0x80;
  return count;
}

static void check_slice(SITE, Word text, Word a, Word b) {
  if (b < a || !boundary(text, a) || !boundary(text, b)) FAIL(6);
}

Word rt_sliceBytes(SITE, Word text, Word a, Word b) {
  check_slice(HERE, text, a, b);

  return bl_slice(text, a, b);
}

Word bl_append_slice(SITE, Word slot, Word text, Word a, Word b) {
  check_slice(HERE, text, a, b);

  return append_span(slot, text, a, b - a);
}

Word rt_findText(SITE, Word text, Word needle, Word start) {
  if (!boundary(text, start)) FAIL(6);
  if (bl_len(needle) == 0) return start;

  char *p = memmem(TEXT(text) + start, bl_len(text) - start, TEXT(needle), bl_len(needle));

  return p ? p - TEXT(text) : -1;
}

Word rt_split(SITE, Word text, Word separator) {
  if (!bl_len(separator)) FAIL(15);

  return bl_split(HERE, text, separator);
}

Word rt_replaceAll(SITE, Word text, Word pattern, Word replacement) {
  if (!bl_len(pattern)) FAIL(15);

  return bl_replace(HERE, text, pattern, replacement);
}

Word rt_codePoint(SITE, Word c) {
  if ((UWord)c > 0x10ffff || (c >= 0xd800 && c <= 0xdfff)) FAIL(5);

  Byte bytes[4];
  unsigned n = c < 128 ? 1 : c < 2048 ? 2 : c < 65536 ? 3 : 4;

  for (unsigned i = n - 1; i; --i) {
    bytes[i] = 0x80 | (c & 63);
    c >>= 6;
  }

  bytes[0] = (n == 1 ? 0 : n == 2 ? 0xc0 : n == 3 ? 0xe0 : 0xf0) | c;
  return bl_text(bytes, n);
}

Word rt_fromText(SITE, Word text) { return bl_keep(text); }

Word rt_validUtf8(SITE, Word input) {
  return valid_utf8((Byte *)TEXT(input), bl_len(input));
}

Word rt_toText(SITE, Word input) {
  if (!rt_validUtf8(HERE, input)) FAIL(5);

  return bl_keep(input);
}

Word rt_findByte(SITE, Word input, Word byte, Word start) {
  if ((UWord)byte > 255) FAIL(51);
  if ((UWord)start > (UWord)bl_len(input)) FAIL(52);

  char *p = memchr(TEXT(input) + start, (int)byte, bl_len(input) - start);

  return p ? p - TEXT(input) : -1;
}

Word rt_slice(SITE, Word input, Word start, Word end) {
  Word out = bl_slice(input, start, end);

  if (!out) FAIL(52);
  return out;
}

Word rt_joinBytes(SITE, Word pieces) {
  Word length = 0;
  Word pos = 0;

  for (Word i = 0; i < bl_len(pieces); ++i) {
    if (__builtin_add_overflow(length, bl_len(bl_get(pieces, i)), &length)) no_memory();
  }

  Word out = bl_new(-2, length);

  for (Word i = 0; i < bl_len(pieces); ++i) {
    Word part = bl_get(pieces, i);

    memcpy(TEXT(out) + pos, TEXT(part), bl_len(part));
    pos += bl_len(part);
  }

  return out;
}

Word rt_pack(SITE, Word items) {
  Word out = bl_new(-2, bl_len(items));

  for (Word i = 0; i < bl_len(items); ++i) {
    Word item = bl_get(items, i);

    if ((UWord)item > 255) {
      bl_drop(out);
      FAIL(51);
    }

    TEXT(out)[i] = (Byte)item;
  }

  return out;
}
