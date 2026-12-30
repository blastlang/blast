#include <signal.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <termios.h>

// Keep terminal and termination signals on the main thread. It blocks
// them only while a read has temporarily changed the line discipline.
static sigset_t terminal_signals(void) {
  sigset_t signals;
  sigemptyset(&signals);
  sigaddset(&signals, SIGINT);
  sigaddset(&signals, SIGQUIT);
  sigaddset(&signals, SIGHUP);
  sigaddset(&signals, SIGTERM);
  sigaddset(&signals, SIGTSTP);
  sigaddset(&signals, SIGTTIN);
  sigaddset(&signals, SIGTTOU);
  return signals;
}

Word bl_terminal_ready(SITE) {
  return item_index < 0 && isatty(STDIN_FILENO) && isatty(STDOUT_FILENO) &&
         tcgetpgrp(STDIN_FILENO) == getpgrp();
}

Word bl_terminal_size(SITE) {
  struct winsize screen = {0};

  if (ioctl(STDOUT_FILENO, TIOCGWINSZ, &screen) || !screen.ws_col || !screen.ws_row) return 0;

  Word size = bl_new(0, 2);
  bl_put(size, 0, screen.ws_col);
  bl_put(size, 1, screen.ws_row);
  return size;
}

static int set_input_mode(const struct termios *mode) {
  int status;
  do {
    status = tcsetattr(STDIN_FILENO, TCSANOW, mode);
  } while (status < 0 && errno == EINTR);
  return status;
}

// Never hold the mode across a call into Blast, an allocation, or an
// error transfer. Leave ISIG intact so the shell keeps its usual controls.
Word bl_terminal_read(SITE, Word nanos) {
  if (nanos < 0 || nanos > 50000000 || !bl_terminal_ready(HERE)) FAIL(53);

  sigset_t mask = terminal_signals(), saved;
  if (pthread_sigmask(SIG_BLOCK, &mask, &saved)) FAIL(53);

  struct termios original = {0};
  Byte chunk[256];
  ssize_t n = -1;

  if (!tcgetattr(STDIN_FILENO, &original) && tcgetpgrp(STDIN_FILENO) == getpgrp()) {
    struct termios mode = original;

    mode.c_lflag &= ~(ICANON | ECHO | ECHONL | IEXTEN);
    // A signal can flush the line after pselect reports readable.
    // A read must still be able to return without waiting for a key.
    mode.c_cc[VMIN] = 0;
    mode.c_cc[VTIME] = 0;

    if (!set_input_mode(&mode)) {
      fd_set input;
      FD_ZERO(&input);
      FD_SET(STDIN_FILENO, &input);

      struct timespec wait = {0, (long)nanos};
      int ready = pselect(STDIN_FILENO + 1, &input, NULL, NULL, &wait, NULL);

      if (!ready || (ready < 0 && errno == EINTR)) {
        n = 0;
      } else if (ready > 0) {
        n = read(STDIN_FILENO, chunk, sizeof(chunk));
        if (!n) n = -1;
        else if (n < 0 && (errno == EINTR || errno == EAGAIN)) n = 0;
      }

      if (set_input_mode(&original)) n = -1;
    }
  }

  if (pthread_sigmask(SIG_SETMASK, &saved, NULL) || n < 0) FAIL(53);
  if (!n) return 0;

  Word bytes = bl_new(-2, n);
  memcpy(TEXT(bytes), chunk, n);
  TEXT(bytes)[n] = 0;
  return bytes;
}
