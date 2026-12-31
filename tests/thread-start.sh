# Fail each helper in turn and count how many threads are joined.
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
#include <unistd.h>

static int created, attempts, joined, fail_at;

static int try_thread_start(pthread_t *tid, const pthread_attr_t *attr, void *(*fn)(void *), void *arg) {
  if (++attempts == fail_at) return EAGAIN;
  int result = pthread_create(tid, attr, fn, arg);
  if (!result) created++;
  return result;
}

static int count_thread_join(pthread_t tid, void **value) {
  int result = pthread_join(tid, value);
  if (!result) joined++;
  return result;
}

#define pthread_create try_thread_start
#define pthread_join count_thread_join
#define main app_main
#include "thread-body.c"
#undef main

int main(int argc, char **argv) {
  alarm(10);
  fail_at = argc == 2 ? argv[1][0] - '0' : 0;
  int result = app_main(argc, argv);
  printf("%d attempts, %d created, %d joined\n", attempts, created, joined);
  return result;
}
C
  cc -std=c11 -fno-strict-aliasing -I library/native "$@" "$work/thread-start.c" $blast_link -o "$work/thread-start"
  printf '%s\n' 'Recovered from an incomplete worker group.' '8 attempts, 7 created, 7 joined' > "$work/thread-want"
  for attempt in 1 2 3 4 5 6 7; do
    BLAST_THREADS=8 "$work/thread-start" "$attempt" > "$work/thread-out"
    cmp "$work/thread-want" "$work/thread-out"
  done
}
