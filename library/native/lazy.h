// A loader is an immutable closure. It can capture earlier lazy handles,
// never its own future result. Only contended loads use a condition variable.
enum { LAZY_LOADER, LAZY_VALUE, LAZY_ERROR, LAZY_STATE, LAZY_WORDS };
enum { PENDING, LOADING, WAITING, LOADED, FAILED };

static pthread_mutex_t lazy_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t lazy_changed = PTHREAD_COND_INITIALIZER;

Word bl_lazy(Word loader, Word managed) {
  Word layout = managed ? WORD(lazy_managed_layout) : WORD(lazy_scalar_layout);
  Word handle = bl_new(layout, LAZY_WORDS);
  bl_put(handle, LAZY_LOADER, loader);
  return handle;
}

Word bl_lazy_status(Word handle, Word failed) {
  Word *state = PTR(bl_slot(handle, LAZY_STATE));
  return __atomic_load_n(state, __ATOMIC_ACQUIRE) == (failed ? FAILED : LOADED);
}

static Word load_value(SITE, Word loader, Word out, Word input) {
  return bl_invoke(HERE, loader, 0);
}

static Word await_value(Word *state) {
  check_sync(pthread_mutex_lock(&lazy_lock));
  Word status = LOADING;

  // Register before sleeping. A concurrent publication either observes
  // WAITING or wins the exchange and supplies the final state directly.
  if (__atomic_compare_exchange_n(state, &status, WAITING, false,
                                  __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
    status = WAITING;

  while (status == WAITING) {
    check_sync(pthread_cond_wait(&lazy_changed, &lazy_lock));
    status = __atomic_load_n(state, __ATOMIC_ACQUIRE);
  }

  check_sync(pthread_mutex_unlock(&lazy_lock));
  return status;
}

Word bl_force(SITE, Word handle) {
  Word *state = PTR(bl_slot(handle, LAZY_STATE));
  Word status = __atomic_load_n(state, __ATOMIC_ACQUIRE);

  if (status == PENDING && __atomic_compare_exchange_n(state, &status, LOADING, false,
                                                        __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE)) {
    // Run user code without a lock. Catch a failure before waking readers,
    // including when the caller has no surrounding try block.
    Word loader = bl_get(handle, LAZY_LOADER);
    Word value;
    Word error = protect(load_value, HERE, loader, 0, 0, &value);

    bl_put(handle, LAZY_LOADER, 0);
    bl_drop(loader);
    bl_put(handle, LAZY_VALUE, value);
    bl_put(handle, LAZY_ERROR, error);

    status = error ? FAILED : LOADED;
    if (__atomic_exchange_n(state, status, __ATOMIC_RELEASE) == WAITING) {
      check_sync(pthread_mutex_lock(&lazy_lock));
      check_sync(pthread_cond_broadcast(&lazy_changed));
      check_sync(pthread_mutex_unlock(&lazy_lock));
    }
  } else if (status == LOADING || status == WAITING) {
    status = await_value(state);
  }

  if (status == FAILED) propagate(frame, bl_keep(bl_get(handle, LAZY_ERROR)));

  Word result = bl_get(handle, LAZY_VALUE);
  return buffer(handle)->layout == WORD(lazy_managed_layout) ? bl_keep(result) : result;
}
