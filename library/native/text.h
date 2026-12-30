static Word external_text(SITE, const char *p) {
  size_t n = strlen(p);

  if (!valid_utf8((const Byte *)p, n)) FAIL(5);

  return bl_from_memory(WORD(p), n);
}

// Valid UTF-8 has the same unsigned byte order as Unicode scalar values.
// Use the full stored lengths, including any embedded zero bytes.
Word bl_text_compare(Word left, Word right) {
  if (left == right) return 0;

  Word a = bl_len(left), b = bl_len(right);
  int order = memcmp(TEXT(left), TEXT(right), (size_t)(a < b ? a : b));

  return order ? order : (a > b) - (a < b);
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

  return bl_from_memory(WORD(digits + pos), sizeof(digits) - pos);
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

// Input text was validated at its boundary. Each byte except a UTF-8
// continuation (10xxxxxx) starts one scalar. Copying a full word supports
// unaligned offsets without reading past the end of the requested span.
static inline UWord continuations(UWord bytes) {
  return bytes & ~(bytes << 1) & UINT64_C(0x8080808080808080);
}

Word rt_countScalars(SITE, Word text, Word first, Word stop) {
  if (!bl_valid_span(text, first, stop)) FAIL(6);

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

Word rt_findText(SITE, Word text, Word needle, Word start) {
  if (!bl_boundary(text, start)) FAIL(6);
  if (bl_len(needle) == 0) return start;

  char *p = memmem(TEXT(text) + start, bl_len(text) - start, TEXT(needle), bl_len(needle));

  return p ? p - TEXT(text) : -1;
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
  return bl_from_memory(WORD(bytes), n);
}

Word rt_validUtf8(SITE, Word input) {
  return valid_utf8((Byte *)TEXT(input), bl_len(input));
}

Word rt_findByte(SITE, Word input, Word byte, Word start) {
  if ((UWord)byte > 255) FAIL(51);
  if ((UWord)start > (UWord)bl_len(input)) FAIL(52);

  char *p = memchr(TEXT(input) + start, (int)byte, bl_len(input) - start);

  return p ? p - TEXT(input) : -1;
}
