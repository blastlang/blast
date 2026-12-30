// Layout -1 and -2 hold UTF-8 and raw bytes. Layouts 0 and 1 hold
// unowned and owned words. Records carry a per-field ownership bitmap.
enum { STREAM_LAYOUT = -3, TLS_LAYOUT = -4, HTTP_LAYOUT = -5 };
static void destroy_stream(Word input);
#ifdef BLAST_TLS
static void destroy_tls(Word input);
#endif
#ifdef BLAST_HTTP
static void destroy_http(Word input);
#endif

typedef struct {
  Word owners, length, capacity, layout;
} Buffer;

static _Atomic Word allocations, copies, live;
static _Atomic Word held_bytes, peak_bytes;

static inline Buffer *buffer(Word value) {
  return (Buffer *)(intptr_t)value;
}

static inline void count(_Atomic Word *counter, Word change) {
  if (audit) atomic_fetch_add_explicit(counter, change, memory_order_relaxed);
}

Word rt_heapAllocs(SITE) { return atomic_load_explicit(&allocations, memory_order_relaxed); }
Word rt_bufferCopies(SITE) { return atomic_load_explicit(&copies, memory_order_relaxed); }
Word rt_liveObjects(SITE) { return atomic_load_explicit(&live, memory_order_relaxed); }
Word rt_managedBytes(SITE) { return atomic_load_explicit(&held_bytes, memory_order_relaxed); }
Word rt_peakManagedBytes(SITE) { return atomic_load_explicit(&peak_bytes, memory_order_relaxed); }

// Count requested storage including spare capacity, header and terminator.
// Reallocations change the current size by the difference in capacity.
static void added_bytes(Word bytes) {
  Word current = atomic_fetch_add_explicit(&held_bytes, bytes, memory_order_relaxed) + bytes;
  Word peak = atomic_load_explicit(&peak_bytes, memory_order_relaxed);

  while (current > peak &&
         !atomic_compare_exchange_weak_explicit(&peak_bytes, &peak, current,
                                                memory_order_relaxed, memory_order_relaxed)) {}
}

Word rt_blackBox(SITE, Word input) {
  __asm__ volatile ("" : "+r"(input) :: "memory");
  return input;
}

static _Noreturn void no_memory(void) {
  static const char error[] = "BLAST_MEMORY allocation\n";

  (void)write(2, error, sizeof(error) - 1);
  _Exit(70);
}

Word bl_finish(void) {
  stop_workers();

  if (audit && (atomic_load(&live) != 0 || atomic_load(&held_bytes) != 0)) {
    static const char error[] = "BLAST_MEMORY live objects\n";

    (void)write(2, error, sizeof(error) - 1);
    return 70;
  }

  return 0;
}

Word bl_data(Word value) { return WORD(buffer(value) + 1); }
Word bl_len(Word value) { return buffer(value)->length; }
Word bl_slot(Word value, Word index) { return bl_data(value) + index * 8; }
Word bl_get(Word value, Word index) { return PTR(bl_data(value))[index]; }

Word bl_put(Word value, Word index, Word item) {
  PTR(bl_data(value))[index] = item;
  return 0;
}

static size_t byte_count(Word layout, Word length) {
  if ((UWord)length > (INT64_MAX - sizeof(Buffer) - 1) / sizeof(Word)) no_memory();
  return (size_t)length * (layout < 0 ? 1 : sizeof(Word));
}

Word bl_new(Word layout, Word length) {
  size_t n = byte_count(layout, length);
  Buffer *b = layout > 0 ? calloc(1, sizeof(*b) + n + 1) : malloc(sizeof(*b) + n + 1);

  if (!b) no_memory();

  count(&live, 1);
  count(&allocations, 1);
  if (audit) added_bytes((Word)(sizeof(*b) + n + 1));
  *b = (Buffer){1, length, length, layout};
  ((Byte *)(b + 1))[n] = 0;
  return WORD(b);
}

Word bl_zero_words(SITE, Word length) {
  if (length < 0) FAIL(1);

  Word result = bl_new(0, length);

  memset(PTR(bl_data(result)), 0, byte_count(0, length));
  return result;
}

// A sequential map can throw on its first item even when the full count
// exceeds a signed word. Reserve at most 1 MiB up front. Larger ranges
// grow as elements arrive, without evaluating an overflowing length.
Word bl_map_range(Word layout, Word first, Word stop, Word inclusive) {
  UWord span = (UWord)stop - (UWord)first;
  UWord extra = inclusive != 0;
  UWord limit = (1U << 20) / sizeof(Word);
  Word capacity = stop >= first && span <= limit - extra ? (Word)(span + extra) : 0;
  Word result = bl_new(layout, capacity);

  buffer(result)->length = 0;
  return result;
}

static bool owned(Word layout, Word index) {
  return layout == 1 || (layout > 1 && ((const Byte *)(intptr_t)layout)[index]);
}

static inline Word owners(Buffer *b) {
  return threaded ? __atomic_load_n(&b->owners, __ATOMIC_ACQUIRE) : b->owners;
}

Word bl_keep(Word value) {
  Buffer *b = buffer(value);

  if (!b || owners(b) < 0) return value;

  if (threaded) __atomic_fetch_add(&b->owners, 1, __ATOMIC_RELAXED);
  else ++b->owners;

  return value;
}

// A closure can capture another closure of the very same type. Release
// arbitrary chains without recursion or a second allocation. Only the
// last owner can reuse a dead buffer's capacity as a link.
static Buffer *release_to(Buffer *pending, Word value) {
  Buffer *b = buffer(value);

  if (!b || owners(b) < 0) return pending;

  Word prior = threaded ? __atomic_fetch_sub(&b->owners, 1, __ATOMIC_ACQ_REL) : b->owners--;

  if (prior != 1) return pending;

  if (audit) {
    Word size = (Word)(sizeof(*b) + byte_count(b->layout, b->capacity) + 1);

    atomic_fetch_sub_explicit(&held_bytes, size, memory_order_relaxed);
  }

  b->capacity = WORD(pending);
  return b;
}

Word bl_drop(Word value) {
  Buffer *pending = release_to(NULL, value);

  while (pending) {
    Buffer *b = pending;
    pending = buffer(b->capacity);

    if (b->layout == STREAM_LAYOUT) {
      destroy_stream(WORD(b));
#ifdef BLAST_TLS
    } else if (b->layout == TLS_LAYOUT) {
      destroy_tls(WORD(b));
#endif
#ifdef BLAST_HTTP
    } else if (b->layout == HTTP_LAYOUT) {
      destroy_http(WORD(b));
#endif
    } else if (b->layout > 0) {
      for (Word i = 0; i < b->length; ++i) {
        if (owned(b->layout, i)) pending = release_to(pending, bl_get(WORD(b), i));
      }
    }

    count(&live, -1);
    free(b);
  }

  return 0;
}

// Growth preserves exclusively owned storage. A copy must retain all
// managed children before the old owner's reference is released.
static Word reserve_with_spare(Word address, Word extra, UWord spare) {
  Word *slot = PTR(address);
  Word value = *slot;
  Buffer *b = buffer(value);
  Word n = b->length;
  Word capacity = b->capacity;
  Word layout = b->layout;

  if (extra < 0 || n < 0 || n > capacity || extra > INT64_MAX - n) no_memory();

  Word need = n + extra;
  Word next = capacity * 2 + 8;

  if (next < need) next = need;
  if ((UWord)(next - need) > spare) next = need + (Word)spare;

  if (owners(b) == 1) {
    if (need <= capacity) return value;

    size_t size = sizeof(*b) + byte_count(layout, next) + 1;

    b = realloc(b, size);

    if (!b) no_memory();

    count(&allocations, 1);
    if (audit) added_bytes((Word)byte_count(layout, next - capacity));
    b->capacity = next;
    *slot = WORD(b);
    return *slot;
  }

  Word copy = bl_new(layout, need > capacity ? next : need);
  size_t size = byte_count(layout, n);

  count(&copies, 1);
  buffer(copy)->length = n;
  memcpy(TEXT(copy), TEXT(value), size);
  TEXT(copy)[size] = 0;
  if (layout > 0) {
    for (Word i = 0; i < n; ++i) {
      if (owned(layout, i)) bl_keep(bl_get(copy, i));
    }
  }
  *slot = copy;
  bl_drop(value);
  return copy;
}

Word bl_reserve(Word address, Word extra) {
  return reserve_with_spare(address, extra, UINT64_MAX);
}

Word bl_writable_at(SITE, Word address, Word index) {
  if ((UWord)index >= (UWord)bl_len(*PTR(address))) FAIL(1);

  return bl_slot(bl_reserve(address, 0), index);
}

Word bl_find_index(Word list, Word index) {
  return (UWord)index < (UWord)bl_len(list) ? bl_slot(list, index) : 0;
}

// A full slice can share the existing buffer. A partial slice retains
// only the selected entries so the rest of its source can be released.
Word bl_slice(Word input, Word first, Word stop) {
  if ((UWord)first > (UWord)stop || (UWord)stop > (UWord)bl_len(input)) return 0;
  if (first == 0 && stop == bl_len(input)) return bl_keep(input);

  Word layout = buffer(input)->layout;
  Word count = stop - first;
  Word result = bl_new(layout, count);

  memcpy(TEXT(result), TEXT(input) + byte_count(layout, first), byte_count(layout, count));

  if (layout == 1) {
    for (Word i = 0; i < count; ++i) bl_keep(bl_get(result, i));
  }

  return result;
}

Word bl_last(Word list) {
  return bl_find_index(list, bl_len(list) - 1);
}

Word bl_at(SITE, Word list, Word index) {
  if ((UWord)index >= (UWord)bl_len(list)) FAIL(1);

  return bl_get(list, index);
}

static Word append_item(Word list, Word item) {
  if (buffer(list)->layout == 1) bl_keep(item);

  bl_put(list, buffer(list)->length++, item);
  return 0;
}

Word push(SITE, Word address, Word item) {
  return append_item(bl_reserve(address, 1), item);
}

// This item already exists. Count only the elements after it, so even
// the full closed signed range has a representable unsigned remainder.
Word bl_map_push(Word address, Word item, Word current, Word stop, Word inclusive) {
  UWord spare = (UWord)stop - (UWord)current - (inclusive == 0);
  Word extra = 1;

  // Once the first transform succeeds, reserve up to 8 MiB in one step.
  // Larger outputs keep growing incrementally as the walk makes progress.
  if (buffer(*PTR(address))->capacity == 0 && spare < (8U << 20) / sizeof(Word)) {
    extra += (Word)spare;
    spare = 0;
  }

  return append_item(reserve_with_spare(address, extra, spare), item);
}

Word setAt(SITE, Word address, Word index, Word item) {
  Word list = bl_reserve(address, 0);
  Word previous = bl_at(HERE, list, index);

  if (buffer(list)->layout == 1) {
    bl_keep(item);
    bl_drop(previous);
  }

  bl_put(list, index, item);
  return 0;
}

Word dropLast(SITE, Word address) {
  Word list = bl_reserve(address, 0);
  Word item = bl_at(HERE, list, bl_len(list) - 1);

  --buffer(list)->length;

  if (buffer(list)->layout == 1) bl_drop(item);

  return 0;
}

// Every closure entry has the same calling convention. The managed
// environment transfers to the closure, while inputs stay with the caller.
static const Byte function_layout[] = {0, 1};
static const Byte cancellation_layout[] = {0, 0};
// Loader, cached value, failure and state. The loader is cleared when
// either outcome is published. Identity comparisons never inspect them.
static const Byte lazy_scalar_layout[] = {1, 0, 1, 0};
static const Byte lazy_managed_layout[] = {1, 1, 1, 0};
typedef Word (*FunctionEntry)(Word, Word, Word, Word);

Word bl_function(Word entry, Word environment) {
  Word function = bl_new(WORD(function_layout), 2);
  bl_put(function, 0, entry);
  bl_put(function, 1, environment);
  return function;
}

Word bl_invoke(SITE, Word function, Word inputs) {
  FunctionEntry run = (FunctionEntry)(intptr_t)bl_get(function, 0);
  return run(HERE, bl_get(function, 1), inputs);
}

// Shared buffers make a value a directed acyclic graph. Remember the
// exact pairs of shared subtrees visited during a single comparison.
typedef struct {
  Word left, right;
} ComparedPair;

typedef struct {
  ComparedPair *rows;
  size_t capacity, used;
} Compared;

static UWord bucket(Word key, bool text);

static ComparedPair *pair_slot(Compared table, Word a, Word b) {
  size_t mask = table.capacity - 1;
  UWord hash = bucket(a, false) + 3 * bucket(b, false);
  size_t i = hash & mask;

  while (table.rows[i].left && (table.rows[i].left != a || table.rows[i].right != b))
    i = (i + 1) & mask;

  return &table.rows[i];
}

static bool compared(Compared *table, ComparedPair *first, Word a, Word b) {
  if (owners(buffer(a)) == 1 && owners(buffer(b)) == 1) return false;

  if (!table->capacity) {
    *table = (Compared){first, 16, 0};
    memset(first, 0, 16 * sizeof(*first));
  }

  ComparedPair *slot = pair_slot(*table, a, b);

  if (slot->left) return true;

  if (table->used >= table->capacity / 2) {
    Compared prior = *table;

    if (prior.capacity > SIZE_MAX / 2 / sizeof(*slot)) no_memory();
    table->capacity *= 2;
    table->rows = calloc(table->capacity, sizeof(*slot));

    if (!table->rows) no_memory();

    for (size_t i = 0; i < prior.capacity; ++i) {
      ComparedPair pair = prior.rows[i];

      if (pair.left) *pair_slot(*table, pair.left, pair.right) = pair;
    }

    if (prior.rows != first) free(prior.rows);
    slot = pair_slot(*table, a, b);
  }

  *slot = (ComparedPair){a, b};
  ++table->used;
  return false;
}

// A negative answer means the managed fields still need comparison.
static inline int compare_leaf(Word a, Word b) {
  if (a == b) return 1;
  if (!a || !b || bl_len(a) != bl_len(b)) return 0;

  Word layout = buffer(a)->layout;

  if (layout <= STREAM_LAYOUT || layout == WORD(function_layout) ||
      layout == WORD(cancellation_layout) ||
      layout == WORD(lazy_scalar_layout) ||
      layout == WORD(lazy_managed_layout)) return 0;
  if (layout <= 0) return memcmp(TEXT(a), TEXT(b), byte_count(layout, bl_len(a))) == 0;

  return -1;
}

typedef struct {
  Word a, b, next;
} Comparison;

// Keep only unfinished siblings. Lists linked through the last field
// need no continuation, regardless of their length.
static Word compare_fields(Word a, Word b) {
  Comparison first[12], *stack = first;
  ComparedPair pairs[16];
  Compared seen = {0};
  size_t depth = 0, capacity = sizeof(first) / sizeof(*first);
  Word result = 0, i = 0;

  for (;;) {
    while (i < bl_len(a)) {
      Word left = bl_get(a, i);
      Word right = bl_get(b, i);

      ++i;
      if (left == right) continue;
      if (!owned(buffer(a)->layout, i - 1)) goto done;

      int leaf = compare_leaf(left, right);

      if (!leaf) goto done;
      if (leaf > 0 || compared(&seen, pairs, left, right)) continue;

      if (i < bl_len(a)) {
        if (depth == capacity) {
          if (capacity > SIZE_MAX / 2 / sizeof(*stack)) no_memory();
          capacity *= 2;

          bool local = stack == first;
          Comparison *next = realloc(local ? NULL : stack, capacity * sizeof(*stack));

          if (!next) no_memory();
          if (local) memcpy(next, first, sizeof(first));
          stack = next;
        }

        stack[depth++] = (Comparison){a, b, i};
      }

      a = left;
      b = right;
      i = 0;
    }

    if (!depth) break;

    Comparison resume = stack[--depth];

    a = resume.a;
    b = resume.b;
    i = resume.next;
  }

  result = 1;
done:
  if (stack != first) free(stack);
  if (seen.rows != pairs) free(seen.rows);
  return result;
}

Word bl_equal(Word a, Word b) {
  int leaf = compare_leaf(a, b);

  return leaf < 0 ? compare_fields(a, b) : leaf;
}
