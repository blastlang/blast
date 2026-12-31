# Fail each helper during creation and after creation, then check joins.
# The wrapper only goes into this executable. The workload runs in Blast.
check_thread_start() {
  if [ ! -f "$work/thread-body.c" ]; then
    ./blast build --emit c tests/runtime/thread-start.blast -o "$work/thread-body.c" >/dev/null
  fi
  cat > "$work/thread-start.c" <<'C'
#define _GNU_SOURCE 1
#include <pthread.h>
#include <errno.h>
#include <stdio.h>
#include <stdatomic.h>
#include <unistd.h>

static int created, attempts, joined, fail_at, fail_attach;
static atomic_int attached;

static int try_thread_start(pthread_t *tid, const pthread_attr_t *attr, void *(*fn)(void *), void *arg) {
  if (++attempts == fail_at && !fail_attach) return EAGAIN;
  int result = pthread_create(tid, attr, fn, arg);
  if (!result) created++;
  return result;
}

static int attach_worker(pthread_key_t key, const void *state) {
  if (fail_attach && ++attached == fail_at) return ENOMEM;
  return pthread_setspecific(key, state);
}

static int count_thread_join(pthread_t tid, void **value) {
  int result = pthread_join(tid, value);
  if (!result) joined++;
  return result;
}

#define pthread_create try_thread_start
#define pthread_setspecific attach_worker
#define pthread_join count_thread_join
#define main app_main
#include "thread-body.c"
#undef main

int main(int argc, char **argv) {
  alarm(10);
  fail_at = argc == 3 ? argv[1][0] - '0' : 0;
  fail_attach = argc == 3 && argv[2][0] == 'a';
  int result = app_main(argc, argv);
  printf("%d attempts, %d created, %d joined\n", attempts, created, joined);
  return result;
}
C
  cc -std=c11 -fno-strict-aliasing -I library/native "$@" "$work/thread-start.c" $blast_link -o "$work/thread-start"
  for fault in create attach; do
    started=7
    if [ "$fault" = attach ]; then started=8; fi
    printf '%s\n' 'Recovered from an incomplete worker group.' \
      "8 attempts, $started created, $started joined" > "$work/thread-want"
    for attempt in 1 2 3 4 5 6 7; do
      BLAST_THREADS=8 "$work/thread-start" "$attempt" "$fault" > "$work/thread-out"
      cmp "$work/thread-want" "$work/thread-out"
    done
  done
}
