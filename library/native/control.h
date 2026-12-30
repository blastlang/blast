// Each Blast frame stores its caller, the caller's source location, the
// function name and its depth. Build a trace only on the failure path.
static Word variant;
static atomic_flag reporting = ATOMIC_FLAG_INIT;

Word bl_start(Word argc, Word argv, Word source, Word flags) {
  source_id = source;
  audit = (flags & 1) != 0;
  threaded = (flags & 2) != 0;
  testing = (flags & 4) != 0;

  if (testing) {
    alarm(10);
    if ((flags & 8) && argc == 2) variant = strtoll(((char **)(intptr_t)argv)[1], NULL, 10);
  }

  return 0;
}

Word bl_variant(void) { return variant; }

Word bl_enter(Word frame, Word parent, Word site, Word name) {
  Word *words = PTR(frame);

  words[0] = parent;
  words[1] = site;
  words[2] = name;
  Word previous = parent ? PTR(parent)[3] : -1;
  words[3] = parent ? (previous < 0 ? -previous : previous + 1) : 0;

  if (words[3] > 256) FAIL(11);

  return 0;
}

Word bl_enter_protected(Word frame, Word parent, Word site, Word name, Word roots, Word count) {
  bl_enter(frame, parent, site, name);
  Word *words = PTR(frame);

  words[3] = -words[3] - 1;
  words[4] = roots;
  words[5] = count;
  memset(PTR(roots), 0, count * sizeof(Word));

  return 0;
}

typedef Word (*Callback)(Word, Word, Word, Word, Word);

typedef struct Guard {
  // Each worker keeps its own signal mask. A language error only unwinds
  // the stack. On Darwin a plain longjmp can change a peer's signal mask.
  sigjmp_buf resume;
  Word boundary;
  volatile Word error;
} Guard;

static _Thread_local Guard *active_guard;
static _Thread_local bool rendering;

static Word protect(Callback run, Word frame, Word site, Word captures, Word out, Word input,
                    Word *status) {
  Guard *previous = active_guard;
  Guard guard = {.boundary = frame, .error = 0};

  active_guard = &guard;

  if (sigsetjmp(guard.resume, 0) == 0) {
    *status = run(frame, site, captures, out, input);
  } else {
    *status = 0;
  }

  active_guard = previous;

  return guard.error;
}

Word bl_attempt(SITE, Word body, Word captures, Word escape, Word error) {
  return protect((Callback)(intptr_t)body, frame, site, captures, escape + 8, error, PTR(escape));
}

static void release_frames(Word frame, Word boundary) {
  while (frame && frame != boundary) {
    Word *words = PTR(frame);

    if (words[3] < 0) {
      Word *roots = PTR(words[4]);

      for (Word i = words[5]; i > 0; --i) {
        Word root = roots[i - 1];

        if (root & 1) root = *PTR(root - 1);
        if (root) bl_drop(root);
      }
    }

    frame = words[0];
  }
}

static _Noreturn void fatal(Word error) {
  if (atomic_flag_test_and_set(&reporting)) {
    for (;;) sched_yield();
  }

  rendering = true;
  const char *mode = getenv("BLAST_DIAGNOSTICS");
  bool json = mode && !strcmp(mode, "json");
  Word text = bl_diagnostic(0, 0, json, source_id, error, bl_get(error, 7));

  send_all(2, text);
  _Exit(1);
}

static _Noreturn void propagate(Word frame, Word error) {
  Guard *guard = active_guard;

  if (!guard) fatal(error);

  guard->error = error;
  release_frames(frame, guard->boundary);
  siglongjmp(guard->resume, 1);
}

_Noreturn Word bl_rethrow(SITE, Word error) {
  propagate(frame, bl_keep(error));
}

_Noreturn Word bl_error(SITE, Word kind, Word message) {
  if (rendering) {
    static const char error[] = "BLAST_RUNTIME Could not render the error.\n";
    (void)write(2, error, sizeof(error) - 1);
    _Exit(1);
  }

  rendering = true;
  static const Word empty[] = {-1, 0, 0, -1, 0};
  Word file = site ? PTR(site)[0] : WORD(empty);
  Word frames = bl_new(1, 0);

  for (Word current = frame, location = site; current && location;) {
    Word *row = PTR(current);
    Word *at = PTR(location);
    Word entry = bl_trace_frame(0, 0, row[2], at[0], at[1], at[2]);

    push(0, 0, WORD(&frames), entry);
    bl_drop(entry);
    current = row[0];
    location = row[1];
  }

  static const Byte fields[] = {1, 1, 1, 1, 0, 0, 1, 1};
  Word detail = bl_issue(0, 0, kind, message ? message : WORD(empty));
  Word error = bl_new(WORD(fields), 8);

  for (Word i = 0; i < 3; ++i) bl_put(error, i, bl_keep(bl_get(detail, i)));
  bl_drop(detail);
  bl_put(error, 3, bl_keep(file));
  bl_put(error, 4, site ? PTR(site)[1] : 0);
  bl_put(error, 5, site ? PTR(site)[2] : 0);

  if (item_index >= 0) {
    Word index = bl_new(0, 1);

    bl_put(index, 0, item_index);
    bl_put(error, 6, index);
  }

  bl_put(error, 7, frames);
  // A failed assertion, missing test or attempted test exit cannot be caught.
  if (!active_guard || kind == 13 || kind == 14 || kind == 24) fatal(error);

  rendering = false;
  propagate(frame, error);
}

Word rt_fail(SITE, Word message) {
  bl_error(HERE, 9, message);
}

Word rt_exit(SITE, Word code) {
  if (testing) FAIL(24);
  if (item_index >= 0) FAIL(28);
  if ((UWord)code > 255) FAIL(23);

  _Exit((int)code);
}

Word bl_count(SITE, Word n) {
  if (n < 0) FAIL(10);

  return n;
}

static Word monotonic_nanos(void) {
#if defined(__APPLE__)
  uint64_t now = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);

  if (now == 0 || now > INT64_MAX) return -1;

  return (Word)now;
#else
  struct timespec t;

  if (clock_gettime(CLOCK_MONOTONIC, &t)) return -1;

  return (Word)t.tv_sec * INT64_C(1000000000) + t.tv_nsec;
#endif
}

Word rt_monotonicNanos(SITE) {
  Word now = monotonic_nanos();
  if (now < 0) FAIL(17);
  return now;
}

Word rt_unixSeconds(SITE) {
  struct timespec t;

  if (clock_gettime(CLOCK_REALTIME, &t)) FAIL(17);
  return (Word)t.tv_sec;
}

Word rt_sleep(SITE, Word duration) {
  Word n = bl_get(duration, 0), d = bl_get(duration, 1);

  if (n < 0) FAIL(39);
  if (!n) return 0;

  // Round a fractional nanosecond up. The intermediate product may
  // exceed a machine word even for a short, representable duration.
  Wide ns = ((Wide)n * 1000000000 + d - 1) / d;

  if (ns > INT64_MAX) FAIL(39);

  struct timespec delay = {(time_t)(ns / 1000000000), (long)(ns % 1000000000)};

  while (nanosleep(&delay, &delay)) {
    if (errno != EINTR) FAIL(39);
  }

  return 0;
}

Word rt_clockResolutionNanos(SITE) {
  struct timespec t;
#if defined(__APPLE__)
  const clockid_t clock = CLOCK_MONOTONIC_RAW;
#else
  const clockid_t clock = CLOCK_MONOTONIC;
#endif

  if (clock_getres(clock, &t)) FAIL(17);

  return (Word)t.tv_sec * INT64_C(1000000000) + t.tv_nsec;
}
