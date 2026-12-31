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

Word bl_worker_index(void) { return item_index; }

Word bl_sync_failure(void) {
  active_guard = NULL;
  bl_error(0, 0, 25, 0);
}
