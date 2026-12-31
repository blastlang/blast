static atomic_flag reporting = ATOMIC_FLAG_INIT;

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

static _Noreturn void fatal(Word error) {
  if (atomic_flag_test_and_set(&reporting)) {
    for (;;) sched_yield();
  }

  rendering = true;
  const char *mode = getenv("BLAST_DIAGNOSTICS");
  bool json = mode && !strcmp(mode, "json");
  Word text = bl_diagnostic(0, 0, json, bl_source(), error);

  bl_send(2, text, 0);
  _Exit(1);
}

Word bl_guard_active(void) { return active_guard != NULL; }

_Noreturn Word bl_propagate(Word frame, Word error) {
  Guard *guard = active_guard;

  if (!guard) fatal(error);

  guard->error = error;
  bl_release_frames(frame, guard->boundary);
  siglongjmp(guard->resume, 1);
}

_Noreturn Word bl_rethrow(SITE, Word error) {
  bl_propagate(frame, bl_keep(error));
}

_Noreturn Word bl_error(SITE, Word kind, Word message) {
  if (rendering) {
    static const char error[] = "BLAST_RUNTIME Could not render the error.\n";
    (void)write(2, error, sizeof(error) - 1);
    _Exit(1);
  }

  rendering = true;
  static const Word empty[] = {-1, 0, 0, -1, 0};
  Word error = bl_capture_error(0, 0, frame, site, kind, message ? message : WORD(empty), item_index);

  // A failed assertion, missing test or attempted test exit cannot be caught.
  if (!active_guard || kind == 13 || kind == 14 || kind == 24) fatal(error);

  rendering = false;
  bl_propagate(frame, error);
}

Word rt_fail(SITE, Word message) {
  bl_error(HERE, 9, message);
}
