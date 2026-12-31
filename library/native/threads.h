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

// A copied handle shares one terminal reason. The deadline is immutable
// after publication. Ordinary cancellation handles never read the clock.
enum { CANCEL_REQUESTED = 43, CANCEL_EXPIRED = 44 };

Word bl_cancel_deadline(SITE, Word duration) {
  Word n = bl_get(duration, 0), d = bl_get(duration, 1);
  if (n < 0 || d <= 0) FAIL(45);
  Word now = rt_monotonicNanos(HERE);
  Wide ns = ((Wide)n * 1000000000 + d - 1) / d;
  if (ns > INT64_MAX - now) FAIL(45);

  Word signal = bl_cancel_signal(HERE);
  bl_put(signal, 1, now + (Word)ns);
  if (!ns) bl_put(signal, 0, CANCEL_EXPIRED);
  return signal;
}

static Word cancellation_reason(Word signal, bool request) {
  Word *state = PTR(bl_slot(signal, 0));
  Word current = __atomic_load_n(state, __ATOMIC_ACQUIRE);
  if (current) return current;

  Word next = request ? CANCEL_REQUESTED : 0;
  Word deadline = bl_get(signal, 1);
  if (deadline) {
    Word now = monotonic_nanos();
    if (now < 0) return 17;
    if (now >= deadline) next = CANCEL_EXPIRED;
  }
  if (!next) return 0;
  if (__atomic_compare_exchange_n(state, &current, next, false,
                                  __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) return next;
  return current;
}

Word bl_cancel_request(SITE, Word signal) {
  if (cancellation_reason(signal, true) == 17) FAIL(17);
  return 0;
}

Word bl_cancel_stopped(SITE, Word signal) {
  Word reason = cancellation_reason(signal, false);
  if (reason == 17) FAIL(17);
  return reason != 0;
}

Word bl_cancel_expired(SITE, Word signal) {
  Word reason = cancellation_reason(signal, false);
  if (reason == 17) FAIL(17);
  return reason == CANCEL_EXPIRED;
}

// A fixed call transfers its managed result directly to the group.
// If it is too late to publish, release that result before unwinding.
Word bl_cancel_guard(SITE, Word signal, Word discard) {
  Word reason = cancellation_reason(signal, false);
  if (reason) {
    if (discard) bl_drop(discard);
    FAIL(reason);
  }
  return 0;
}

Word bl_cancel_check(SITE, Word signal) {
  return bl_cancel_guard(HERE, signal, 0);
}

typedef struct {
  Word parent, site, captures, data, first, end;
  Callback run;
  Word error;
  bool guarded;
} Job;

static void run_job(Job *slot) {
  // Keep immutable inputs local across callbacks. Publish only the first error.
  const Job job = *slot;
  Word first_error = 0;
  Word previous = item_index;
  // A range needs only the index. Other jobs advance one word per item.
  const Word stride = job.data ? sizeof(Word) : 0;

  for (Word i = job.first; i < job.end; ++i) {
    item_index = i;
    Word out = job.data + i * stride;

    if (job.guarded) {
      Word status;
      Word error = protect(job.run, job.parent, job.site, job.captures, out, i, &status);

      if (!first_error) first_error = error;
      else if (error) bl_drop(error);
    } else {
      job.run(job.parent, job.site, job.captures, out, i);
    }
  }

  item_index = previous;
  slot->error = first_error;
}

// The caller runs the first range. Nested groups stay on their current
// thread. Each slot hands one borrowed job to one worker at a time.
typedef struct {
  pthread_t thread;
  pthread_mutex_t lock;
  pthread_cond_t changed;
  Job *job;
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
    while (!worker->job && !worker->stopping)
      check_sync(pthread_cond_wait(&worker->changed, &worker->lock));
    if (worker->stopping) break;

    Job *job = worker->job;
    check_sync(pthread_mutex_unlock(&worker->lock));
    run_job(job);
    check_sync(pthread_mutex_lock(&worker->lock));
    worker->job = NULL;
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

static bool run_together(Job *jobs, Word count) {
  // Start the whole group before any callback can observe a partial launch.
  if (!start_workers(count - 1)) return false;

  for (Word i = 0; i < count - 1; ++i) {
    Worker *worker = &workers[i];

    check_sync(pthread_mutex_lock(&worker->lock));
    worker->job = &jobs[i + 1];
    check_sync(pthread_cond_signal(&worker->changed));
    check_sync(pthread_mutex_unlock(&worker->lock));
  }

  run_job(&jobs[0]);

  for (Word i = 0; i < count - 1; ++i) {
    Worker *worker = &workers[i];

    check_sync(pthread_mutex_lock(&worker->lock));
    while (worker->job)
      check_sync(pthread_cond_wait(&worker->changed, &worker->lock));
    check_sync(pthread_mutex_unlock(&worker->lock));
  }
  return true;
}

Word bl_dispatch_limited(SITE, Word body, Word captures, Word data, Word size, Word mask,
                         Word limit) {
  if (limit <= 0) FAIL(37);
  if (size == 0) return 0;
  if (size < 0) FAIL(26);

  Word count = 1;
  if (item_index < 0) {
    if (!worker_limit)
      worker_limit = bl_worker_count(HERE, sysconf(_SC_NPROCESSORS_ONLN), MAX_PARTICIPANTS);
    if (worker_limit < 1 || worker_limit > MAX_PARTICIPANTS) FAIL(26);
    count = size < worker_limit ? size : worker_limit;
    if (limit < count) count = limit;
  }

  bool guarded = active_guard != NULL;
  if (guarded && mask) memset(PTR(data), 0, sizeof(Word) * size);

  Job job = {frame, site, captures, data, 0, size, (Callback)(intptr_t)body, 0, guarded};
  Word error = 0;
  bool failed = false;

  if (count == 1) {
    run_job(&job);
    error = job.error;
  } else {
    Job jobs[MAX_PARTICIPANTS];
    Word start = 0;

    for (Word i = 0; i < count; ++i) {
      jobs[i] = job;
      jobs[i].first = start;
      start += size / count + (i < size % count);
      jobs[i].end = start;
    }

    failed = !run_together(jobs, count);

    // Pick errors in input order after every worker has finished.
    for (Word i = 0; i < count; ++i) {
      if (!error) error = jobs[i].error;
      else if (jobs[i].error) bl_drop(jobs[i].error);
    }
  }

  if (error || failed) {
    if (guarded && mask) {
      for (Word i = 0; i < size; ++i) {
        if (TEXT(mask)[i] == '1') bl_drop(PTR(data)[i]);
      }
    }

    if (error) propagate(frame, error);
    FAIL(25);
  }

  return 0;
}

Word bl_dispatch(SITE, Word body, Word captures, Word data, Word size, Word mask) {
  return bl_dispatch_limited(HERE, body, captures, data, size, mask, MAX_PARTICIPANTS);
}

Word bl_parallel(SITE, Word body, Word captures, Word data) {
  return bl_dispatch(HERE, body, captures, bl_data(data), bl_len(data), 0);
}
