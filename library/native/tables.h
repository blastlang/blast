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

static Word make_table(Word keys, Word values) {
  Word table = bl_new(1, 3);

  bl_put(table, 0, bl_new(keys, 0));
  bl_put(table, 1, values);
  bl_put(table, 2, table_index(0));
  return table;
}

Word bl_table_new(Word keys, Word values) {
  return make_table(keys, bl_new(values, 0));
}

Word bl_key_index(Word keys) {
  return make_table(keys, 0);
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

static bool index_fits(Word capacity, Word count) {
  return count <= capacity / 2 && (capacity == 2 || count > capacity / 4);
}

static void reindex(Word table) {
  Word keys = bl_get(table, 0);
  Word count = bl_len(keys);
  Word index = bl_get(table, 2);
  Word capacity = bl_len(index);

  if (index_fits(capacity, count) && owners(buffer(index)) == 1) {
    memset(TEXT(index), 0, capacity * sizeof(Word));
  } else {
    bl_drop(index);
    bl_put(table, 2, table_index(count));
  }

  for (Word i = 0; i < count; ++i) *probe(table, bl_get(keys, i)) = i + 1;
}

// A table can grow up to half its bucket count before it needs a new
// index. Keep spare capacity in the two columns within the same bound.
static void insert_row(Word table, Word position, Word key, Word item) {
  Word count = bl_len(bl_get(table, 0)) + 1;
  Word capacity = bl_len(bl_get(table, 2));
  bool grow = count > capacity / 2;
  Word limit = grow ? capacity : capacity / 2;
  UWord spare = (UWord)((limit < 8 ? 8 : limit) - count);

  bl_append_item(reserve_with_spare(bl_slot(table, 0), 1, spare), key);

  if (bl_get(table, 1)) {
    bl_append_item(reserve_with_spare(bl_slot(table, 1), 1, spare), item);
  }

  if (grow) reindex(table);
  else {
    Word index = bl_reserve(bl_slot(table, 2), 0);

    bl_put(index, position, count);
  }
}

// A private key index belongs to one query for its entire lifetime.
Word bl_mark_key(Word table, Word key, Word item) {
  Word *entry = probe(table, key);

  if (*entry) return 0;

  insert_row(table, entry - PTR(bl_data(bl_get(table, 2))), key, item);
  return 1;
}

// The private result table cannot be shared while a query is running.
// Use the slot before the next insertion, which may move the column.
Word bl_group_slot(Word table, Word key) {
  Word *entry = probe(table, key);
  Word row = *entry;

  if (!row) {
    insert_row(table, entry - PTR(bl_data(bl_get(table, 2))), key, 0);
    row = bl_len(bl_get(table, 1));
  }

  return bl_slot(bl_get(table, 1), row - 1);
}

Word bl_table_set(SITE, Word address, Word key, Word item, Word literal) {
  Word original = *PTR(address);
  Word *entry = probe(original, key);
  Word row = *entry;

  if (row) {
    if (literal) FAIL(30);
    if (bl_get(bl_get(original, 1), row - 1) == item) return 0;

    return bl_set_at(HERE, bl_slot(bl_reserve(address, 0), 1), row - 1, item);
  }

  // A snapshot may detach here. The bucket number stays stable.
  Word position = entry - PTR(bl_data(bl_get(original, 2)));

  insert_row(bl_reserve(address, 0), position, key, item);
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
  Word original = *PTR(address);
  Word *entry = probe(original, key);
  Word row = *entry;

  if (!row) return 0;

  Word position = entry - PTR(bl_data(bl_get(original, 2)));
  Word table = bl_reserve(address, 0);

  erase_row(bl_slot(table, 0), row - 1);
  erase_row(bl_slot(table, 1), row - 1);

  Word remaining = bl_len(bl_get(table, 0));
  Word capacity = bl_len(bl_get(table, 2));

  // Insertion and reindexing visit rows in order. No earlier row can
  // depend on the last row's bucket to keep its probe chain intact.
  if (row == remaining + 1 && index_fits(capacity, remaining)) {
    Word index = bl_reserve(bl_slot(table, 2), 0);

    bl_put(index, position, 0);
  } else {
    reindex(table);
  }

  return 0;
}
