// A table stores ordered keys, ordered values and an open-addressed
// index of one-based row numbers. File snapshots use the same lookup.
static inline UWord key_word(const Byte *p) {
  UWord word;

  memcpy(&word, p, sizeof(word));
  return word;
}

// Cover every byte with complete, possibly overlapping loads. A short
// key has no readable padding requirement, including an empty key.
static UWord text_bucket(const Byte *p, size_t n) {
  UWord x = n * UINT64_C(0x9e3779b97f4a7c15);

  if (n >= 8) {
    const Byte *last = p + n - 8;

    while (p < last) {
      x = (x ^ key_word(p)) * UINT64_C(0xd6e8feb86659fd93);
      p += 8;
    }

    x ^= key_word(last);
  } else if (n >= 4) {
    uint32_t first, last;

    memcpy(&first, p, 4);
    memcpy(&last, p + n - 4, 4);
    x ^= first | ((UWord)last << 32);
  } else if (n) {
    x ^= p[0] | ((UWord)p[n >> 1] << 8) | ((UWord)p[n - 1] << 16);
  }

  return x;
}

static UWord bucket(Word key, bool text) {
  UWord x = text ? text_bucket((const Byte *)TEXT(key), bl_len(key)) : (UWord)key;

  x ^= x >> 32;
  x *= UINT64_C(0x9e3779b97f4a7c15);
  return x ^ (x >> 29);
}

static inline bool same_key(Word left, Word right) {
  size_t n = bl_len(left);

  if (n != (size_t)bl_len(right)) return false;

  const Byte *a = (const Byte *)TEXT(left);
  const Byte *b = (const Byte *)TEXT(right);

  if (n >= 8 && n <= 32) {
    UWord diff = (key_word(a) ^ key_word(b)) |
                 (key_word(a + n - 8) ^ key_word(b + n - 8));

    if (n > 16) diff |= key_word(a + 8) ^ key_word(b + 8);
    if (n > 24) diff |= key_word(a + 16) ^ key_word(b + 16);
    return diff == 0;
  }

  return !memcmp(a, b, n);
}

static Word *probe(Word table, Word key) {
  Word keys = bl_get(table, 0);
  Word index = bl_get(table, 2);
  bool strings = buffer(keys)->layout == 1;
  UWord mask = bl_len(index) - 1;
  UWord pos = bucket(key, strings) & mask;
  Word *rows = PTR(bl_data(index));

  while (rows[pos]) {
    Word stored = bl_get(keys, rows[pos] - 1);

    if (key == stored || (strings && same_key(key, stored))) break;

    pos = (pos + 1) & mask;
  }

  return &rows[pos];
}

static Word table_index(Word count) {
  Word capacity = 2;

  while (capacity < 2 * count) capacity *= 2;

  Word index = bl_new(0, capacity);

  memset(TEXT(index), 0, capacity * sizeof(Word));
  return index;
}

Word bl_table_new(Word keys, Word values) {
  Word table = bl_new(1, 3);

  bl_put(table, 0, bl_new(keys, 0));
  bl_put(table, 1, bl_new(values, 0));
  bl_put(table, 2, table_index(0));
  return table;
}

Word bl_table_has(Word table, Word key) {
  return *probe(table, key) != 0;
}

Word bl_table_find(Word table, Word key) {
  Word row = *probe(table, key);

  return row ? bl_slot(bl_get(table, 1), row - 1) : 0;
}

Word bl_table_row(SITE, Word table, Word key) {
  Word row = *probe(table, key);

  if (!row) FAIL(29);

  return row - 1;
}

Word bl_table_read(SITE, Word table, Word key, Word error, Word fallback) {
  Word row = *probe(table, key);

  if (row) return bl_get(bl_get(table, 1), row - 1);
  if (error) FAIL(error);

  return fallback;
}

static void reindex(Word table) {
  Word keys = bl_get(table, 0);

  bl_drop(bl_get(table, 2));
  bl_put(table, 2, table_index(bl_len(keys)));

  for (Word i = 0; i < bl_len(keys); ++i) *probe(table, bl_get(keys, i)) = i + 1;
}

Word bl_table_set(SITE, Word address, Word key, Word item, Word literal) {
  Word table = bl_reserve(address, 0);
  Word row = *probe(table, key);

  if (row) {
    if (literal) FAIL(30);

    return setAt(HERE, bl_slot(table, 1), row - 1, item);
  }

  push(HERE, bl_slot(table, 0), key);
  push(HERE, bl_slot(table, 1), item);

  Word n = bl_len(bl_get(table, 0));

  if (n * 2 > bl_len(bl_get(table, 2))) reindex(table);
  else {
    bl_reserve(bl_slot(table, 2), 0);
    *probe(table, key) = n;
  }

  return 0;
}

static void erase_row(Word address, Word index) {
  Word list = bl_reserve(address, 0);
  Word *items = PTR(bl_data(list));
  Word old = items[index];
  Word n = --buffer(list)->length;

  memmove(items + index, items + index + 1, (n - index) * sizeof(Word));

  if (buffer(list)->layout == 1) bl_drop(old);
}

Word bl_table_remove(Word address, Word key) {
  Word row = *probe(*PTR(address), key);

  if (row) {
    Word table = bl_reserve(address, 0);

    erase_row(bl_slot(table, 0), row - 1);
    erase_row(bl_slot(table, 1), row - 1);
    reindex(table);
  }

  return 0;
}
