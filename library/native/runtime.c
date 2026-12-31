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

_Static_assert(sizeof(void *) == sizeof(Word), "Blast requires a 64-bit host");

#define SITE Word frame, Word site
#define HERE frame, site
#define FAIL(kind) (bl_error(HERE, (kind), 0), _Exit(1))
#define WORD(p) ((Word)(intptr_t)(p))
#define PTR(w) ((Word *)(intptr_t)(w))
#define TEXT(w) ((char *)(intptr_t)bl_data(w))

// Implemented in library/heap.blast.
extern Word bl_new(Word, Word);

// Implemented in library/slots.blast.
extern Word bl_data(Word);
extern Word bl_len(Word);

// Implemented in library/buffers.blast.
extern Word bl_from_memory(Word, Word);

// Implemented in library/guards.blast.
extern Word bl_error(SITE, Word kind, Word message);

enum { TLS_LAYOUT = -4 };

#ifdef BLAST_TLS
#include "tls.h"
#endif

#ifdef BLAST_CRYPTO
#include "crypto.h"
#endif

extern Word blast_main(Word argc, Word argv);

int main(int argc, char **argv) {
  return (int)blast_main(argc, WORD(argv));
}
