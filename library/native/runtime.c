// The platform boundary for Blast programs. Values and addresses use one
// machine word. Only the compiler supplies raw addresses to these routines.
#define _GNU_SOURCE 1
#include <assert.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <limits.h>
#include <pthread.h>
#include <sched.h>
#include <setjmp.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

typedef int64_t Word;
typedef uint64_t UWord;
typedef unsigned char Byte;
typedef __int128 Wide;

_Static_assert(sizeof(void *) == sizeof(Word), "Blast requires a 64-bit host");

#define SITE Word frame, Word site
#define HERE frame, site
#define FAIL(kind) bl_error(HERE, (kind), 0)
#define WORD(p) ((Word)(intptr_t)(p))
#define PTR(w) ((Word *)(intptr_t)(w))
#define TEXT(w) ((char *)(intptr_t)bl_data(w))

// Implemented in library/heap.blast.
extern Word bl_new(Word, Word);
extern Word bl_no_memory(void);

// Implemented in library/start.blast.
extern Word bl_source(void);

// Implemented in library/slots.blast.
extern Word bl_data(Word);
extern Word bl_len(Word);
extern Word bl_slot(Word, Word);
extern Word bl_get(Word, Word);
extern Word bl_put(Word, Word, Word);
extern Word bl_push(SITE, Word, Word);
extern Word bl_set_at(SITE, Word, Word, Word);

// Implemented in library/storage.blast.
extern Word bl_reserve(Word, Word);

// Implemented in library/owners.blast.
extern Word bl_keep(Word);
extern Word bl_drop(Word);

// Implemented in library/buffers.blast and library/digits.blast.
extern Word bl_from_memory(Word, Word);
extern Word bl_int_text(Word);

// Implemented in library/output.blast.
extern Word bl_send(Word, Word, Word);

// Implemented in library/fractions.blast.
extern Word bl_fraction_into(Word, Word, Word);
extern Word bl_decimal_text(Word);

// Implemented in library/validation.blast.
extern Word bl_valid_utf8(Word, Word);
extern Word rt_validUtf8(SITE, Word);
extern Word bl_external_text(SITE, Word, Word);

// Implemented in library/tables.blast.
extern Word bl_table_index(Word);
extern Word bl_probe(Word, Word);
extern Word bl_table_has(Word, Word);

// Implemented in library/cancellation.blast.
extern Word rt_monotonicNanos(SITE);

// Implemented in library/frames.blast and library/errors.blast.
extern Word bl_release_frames(Word, Word);
extern Word bl_capture_error(SITE, Word, Word, Word, Word, Word);
extern Word bl_diagnostic(SITE, Word, Word, Word);

// Implemented in library/core.blast.
extern Word bl_worker_count(SITE, Word, Word);
extern Word bl_kind(SITE, Word);

// Implemented in library/groups.blast.
extern Word bl_run_lane(Word, Word);

_Noreturn Word bl_error(SITE, Word kind, Word message);
static _Thread_local Word item_index = -1;

// Operating system resources use byte storage with a dedicated finalizer.
enum { STREAM_LAYOUT = -3, TLS_LAYOUT = -4, HTTP_LAYOUT = -5 };

typedef struct {
  Word owners, length, capacity, layout;
} Buffer;

static inline Buffer *buffer(Word value) {
  return (Buffer *)(intptr_t)value;
}

#include "control.h"
#include "numbers.h"
#include "floats.h"
#include "files.h"
#include "terminal.h"
#include "threads.h"
#include "streams.h"

#ifdef BLAST_TLS
#include "tls.h"
#endif

#ifdef BLAST_HTTP
#include "local.h"
#endif

#ifdef BLAST_CRYPTO
#include "crypto.h"
#endif

#ifdef BLAST_DOCUMENTS
#include "documents.h"
#endif

Word bl_close_resource(Word value) {
  Word layout = buffer(value)->layout;

  if (layout == STREAM_LAYOUT) {
    destroy_stream(value);
#ifdef BLAST_TLS
  } else if (layout == TLS_LAYOUT) {
    destroy_tls(value);
#endif
#ifdef BLAST_HTTP
  } else if (layout == HTTP_LAYOUT) {
    destroy_http(value);
#endif
  }

  return 0;
}

extern Word blast_main(Word argc, Word argv);

int main(int argc, char **argv) {
  return (int)blast_main(argc, WORD(argv));
}
