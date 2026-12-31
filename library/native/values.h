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

static inline Buffer *buffer(Word value) {
  return (Buffer *)(intptr_t)value;
}

Word rt_blackBox(SITE, Word input) {
  __asm__ volatile ("" : "+r"(input) :: "memory");
  return input;
}

_Noreturn Word bl_no_memory(void) {
  static const char error[] = "BLAST_MEMORY allocation\n";

  (void)write(2, error, sizeof(error) - 1);
  _Exit(70);
}

Word bl_finish(void) {
  stop_workers();

  if (bl_unreleased()) {
    static const char error[] = "BLAST_MEMORY live objects\n";

    (void)write(2, error, sizeof(error) - 1);
    return 70;
  }

  return 0;
}

Word bl_close_resource(Word value) {
  Buffer *b = buffer(value);

  if (b->layout == STREAM_LAYOUT) {
    destroy_stream(value);
#ifdef BLAST_TLS
  } else if (b->layout == TLS_LAYOUT) {
    destroy_tls(value);
#endif
#ifdef BLAST_HTTP
  } else if (b->layout == HTTP_LAYOUT) {
    destroy_http(value);
#endif
  }

  return 0;
}

// Every closure entry has the same calling convention. The managed
// environment transfers to the closure, while inputs stay with the caller.
typedef Word (*FunctionEntry)(Word, Word, Word, Word);

Word bl_invoke(SITE, Word function, Word inputs) {
  FunctionEntry run = (FunctionEntry)(intptr_t)bl_get(function, 0);
  return run(HERE, bl_get(function, 1), inputs);
}
