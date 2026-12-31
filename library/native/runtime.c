#define _GNU_SOURCE 1
#include <stdint.h>

typedef int64_t Word;

_Static_assert(sizeof(void *) == sizeof(Word), "Blast requires a 64-bit host");

extern Word blast_main(Word argc, Word argv);

int main(int argc, char **argv) {
  return (int)blast_main(argc, (Word)(intptr_t)argv);
}
