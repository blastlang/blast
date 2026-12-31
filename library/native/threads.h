#if !defined(__APPLE__)
#include <sys/syscall.h>
#endif

Word rt_threadId(SITE) {
#if defined(__APPLE__)
  uint64_t id;

  if (pthread_threadid_np(NULL, &id)) FAIL(25);
  return (Word)id;
#else
  long id = syscall(SYS_gettid);

  if (id < 0) FAIL(25);
  return id;
#endif
}

// The callback borrows the caller until the last item has returned.
// Keep the current index and the nonlocal return guard thread-local.
Word bl_run_items(SITE, Word body, Word captures, Word data, Word first, Word end, Word guarded) {
  Callback run = (Callback)(intptr_t)body;
  Word first_error = 0;
  Word previous = item_index;
  const Word stride = data ? sizeof(Word) : 0;

  for (Word i = first; i < end; ++i) {
    item_index = i;
    Word out = data + i * stride;

    if (guarded) {
      Word status;
      Word error = protect(run, HERE, captures, out, i, &status);

      if (!first_error) first_error = error;
      else if (error) bl_drop(error);
    } else {
      run(HERE, captures, out, i);
    }
  }

  item_index = previous;
  return first_error;
}

// The caller runs the first range. Nested groups stay on their current
// thread. Each slot hands one borrowed job to one worker at a time.
typedef struct {
  pthread_t thread;
  pthread_mutex_t lock;
  pthread_cond_t changed;
  Word group;
  bool stopping;
} Worker;

enum { MAX_PARTICIPANTS = 64 };
static Worker workers[MAX_PARTICIPANTS - 1];
static Word started, worker_limit;

static void check_sync(int status) {
  if (!status) return;

  // Losing synchronization could let the caller's stack unwind while
  // a worker still borrows it. This error cannot be caught.
  active_guard = NULL;
  bl_error(0, 0, 25, 0);
}

static pthread_mutex_t reader_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t reader_changed = PTHREAD_COND_INITIALIZER;

Word bl_wait_word(Word address, Word expected) {
  Word value;

  check_sync(pthread_mutex_lock(&reader_lock));
  while ((value = __atomic_load_n(PTR(address), __ATOMIC_ACQUIRE)) == expected)
    check_sync(pthread_cond_wait(&reader_changed, &reader_lock));
  check_sync(pthread_mutex_unlock(&reader_lock));

  return value;
}

Word bl_wake_readers(void) {
  check_sync(pthread_mutex_lock(&reader_lock));
  check_sync(pthread_cond_broadcast(&reader_changed));
  check_sync(pthread_mutex_unlock(&reader_lock));
  return 0;
}

static void *serve(void *arg) {
  Worker *worker = arg;
  sigset_t signals = terminal_signals();

  check_sync(pthread_sigmask(SIG_BLOCK, &signals, NULL));
  check_sync(pthread_mutex_lock(&worker->lock));
  for (;;) {
    while (!worker->group && !worker->stopping)
      check_sync(pthread_cond_wait(&worker->changed, &worker->lock));
    if (worker->stopping) break;

    Word group = worker->group;
    check_sync(pthread_mutex_unlock(&worker->lock));
    bl_run_lane(group, (Word)(worker - workers) + 1);
    check_sync(pthread_mutex_lock(&worker->lock));
    worker->group = 0;
    check_sync(pthread_cond_signal(&worker->changed));
  }
  check_sync(pthread_mutex_unlock(&worker->lock));
  return NULL;
}

static bool start_workers(Word needed) {
  while (started < needed) {
    Worker *worker = &workers[started];

    worker->stopping = false;
    if (pthread_mutex_init(&worker->lock, NULL)) return false;
    if (pthread_cond_init(&worker->changed, NULL)) {
      check_sync(pthread_mutex_destroy(&worker->lock));
      return false;
    }
    if (pthread_create(&worker->thread, NULL, serve, worker)) {
      check_sync(pthread_cond_destroy(&worker->changed));
      check_sync(pthread_mutex_destroy(&worker->lock));
      return false;
    }
    ++started;
  }
  return true;
}

Word bl_worker_index(void) { return item_index; }

Word bl_stop_workers(void) {
  worker_limit = 0;
  for (Word i = 0; i < started; ++i) {
    Worker *worker = &workers[i];

    check_sync(pthread_mutex_lock(&worker->lock));
    worker->stopping = true;
    check_sync(pthread_cond_signal(&worker->changed));
    check_sync(pthread_mutex_unlock(&worker->lock));
  }
  for (Word i = 0; i < started; ++i) {
    Worker *worker = &workers[i];

    check_sync(pthread_join(worker->thread, NULL));
    check_sync(pthread_cond_destroy(&worker->changed));
    check_sync(pthread_mutex_destroy(&worker->lock));
  }
  started = 0;
  return 0;
}

Word bl_worker_limit(SITE) {
  if (!worker_limit)
    worker_limit = bl_worker_count(HERE, sysconf(_SC_NPROCESSORS_ONLN), MAX_PARTICIPANTS);
  return worker_limit;
}

Word bl_run_together(Word group, Word count) {
  // Start the whole group before any callback can observe a partial launch.
  if (count < 2 || count > MAX_PARTICIPANTS || !start_workers(count - 1)) return 0;

  for (Word i = 0; i < count - 1; ++i) {
    Worker *worker = &workers[i];

    check_sync(pthread_mutex_lock(&worker->lock));
    worker->group = group;
    check_sync(pthread_cond_signal(&worker->changed));
    check_sync(pthread_mutex_unlock(&worker->lock));
  }

  bl_run_lane(group, 0);

  for (Word i = 0; i < count - 1; ++i) {
    Worker *worker = &workers[i];

    check_sync(pthread_mutex_lock(&worker->lock));
    while (worker->group)
      check_sync(pthread_cond_wait(&worker->changed, &worker->lock));
    check_sync(pthread_mutex_unlock(&worker->lock));
  }
  return true;
}
