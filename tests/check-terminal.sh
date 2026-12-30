#!/bin/sh
set -eu
umask 077
export BLAST_MEMORY_AUDIT=1 BLAST_NO_CACHE=1 BLAST_THREADS=4
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/blast-terminal.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' INT TERM HUP

if [ "$#" = 0 ]; then
  ./blast build tests/runtime/terminal.blast -o "$work/keyboard" >/dev/null
  program=$work/keyboard
else
  program=$1
fi

printf 'no size\nfalse\nBLAST_TERMINAL\n' > "$work/expected"
printf 'q' | "$program" pipe > "$work/actual"
cmp "$work/expected" "$work/actual"

# Give the child its own controlling terminal. Inspect its settings from
# the other side, including when the child never reaches a cleanup block.
cat > "$work/terminal.c" <<'C'
#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#ifdef __APPLE__
#include <util.h>
#else
#include <pty.h>
#endif

static void require(int ok, const char *message) {
  if (ok) return;
  fprintf(stderr, "Terminal test failed at %s\n", message);
  exit(1);
}

static void expect(int master, const char *expected) {
  char line[512] = {0};

  for (size_t i = 0; i + 1 < sizeof(line);) {
    char c;
    require(read(master, &c, 1) == 1, "read output");
    if (c == '\n') break;
    if (c != '\r') line[i++] = c;
  }

  if (strcmp(expected, line)) {
    fprintf(stderr, "Expected '%s', got '%s'\n", expected, line);
    exit(1);
  }
}

static void reading(int slave) {
  struct termios current;
  struct timespec delay = {0, 1000000};

  for (int i = 0; i < 1000; i++) {
    require(!tcgetattr(slave, &current), "read mode");

    if (!(current.c_lflag & ICANON)) {
      require(!(current.c_lflag & ECHO), "echo");
      require((current.c_lflag & ISIG) != 0, "signal keys");
      return;
    }

    nanosleep(&delay, NULL);
  }

  require(0, "enter input mode");
}

static void send_keys(int master, int slave, const char *keys) {
  reading(slave);
  size_t n = strlen(keys);
  require(write(master, keys, n) == (ssize_t)n, "write keys");
}

static void check(const char *program, int stop) {
  int master, slave;
  struct winsize screen = {.ws_col = 90, .ws_row = 24};
  struct termios before = {0}, after = {0};

  // Keep the controlling session alive after the program exits. On
  // Darwin the slave stops answering queries when the leader exits.
  require(setsid() >= 0, "new session");
  signal(SIGHUP, SIG_IGN);
  signal(SIGINT, SIG_IGN);

  if (openpty(&master, &slave, NULL, NULL, &screen)) {
    perror("openpty");
    exit(1);
  }

  require(!ioctl(slave, TIOCSCTTY, 0), "controlling terminal");
  require(!tcgetattr(slave, &before), "initial mode");
  before.c_lflag |= (ICANON | ECHO | ISIG | IEXTEN);
  before.c_cc[VINTR] = 3;
  before.c_cc[VERASE] = 127;
  before.c_cc[VMIN] = 3;
  before.c_cc[VTIME] = 4;
  require(!tcsetattr(slave, TCSANOW, &before), "prepare mode");
  require(!tcgetattr(slave, &before), "saved mode");

  pid_t child = fork();
  require(child >= 0, "fork");

  if (!child) {
    close(master);
    signal(SIGHUP, SIG_DFL);
    signal(SIGINT, SIG_DFL);
    signal(SIGTERM, SIG_DFL);
    sigset_t clear;
    sigemptyset(&clear);
    require(!sigprocmask(SIG_SETMASK, &clear, NULL), "child signal mask");
    require(dup2(slave, 0) == 0 && dup2(slave, 1) == 1, "redirect terminal");
    close(slave);
    execl(program, program, "listen", (char *)NULL);
    perror("exec");
    _exit(1);
  }

  alarm(10);
  expect(master, "90x24");
  expect(master, "true");
  expect(master, "true");
  expect(master, "idle");
  expect(master, "listening");

  if (stop == SIGINT) {
    send_keys(master, slave, "\003");
  } else if (stop) {
    reading(slave);
    require(!kill(child, stop), "signal");
  } else {
    send_keys(master, slave, "\033[D\303\251\033OC\t");
    expect(master, "left");
    expect(master, "233");
    expect(master, "right");
    expect(master, "tab");
    send_keys(master, slave, "\033");
    expect(master, "escape");
    send_keys(master, slave, "\033[");
    expect(master, "unknown");
    send_keys(master, slave, "q");
    expect(master, "done");
  }

  int status;
  require(waitpid(child, &status, 0) == child, "wait for child");
  require(stop ? WIFSIGNALED(status) && WTERMSIG(status) == stop
               : WIFEXITED(status) && WEXITSTATUS(status) == 0, "child status");

  // Exercise line editing. This also lets Darwin process the transient
  // PENDIN flag it sets when canonical mode has just resumed.
  char line[16] = {0};
  require(write(master, "x\177y\n", 4) == 4, "input after exit");
  ssize_t length = read(slave, line, sizeof(line));
  require(length == 2 && !memcmp(line, "y\n", 2), "line editing");
  require(!tcgetattr(slave, &after), "returned mode");
  require(before.c_iflag == after.c_iflag && before.c_oflag == after.c_oflag &&
          before.c_lflag == after.c_lflag && before.c_cflag == after.c_cflag &&
          !memcmp(before.c_cc, after.c_cc, sizeof(before.c_cc)), "restore terminal");
  alarm(0);
  close(slave);
  close(master);
}

static void session(const char *program, int stop) {
  pid_t child = fork();
  require(child >= 0, "fork session");

  if (!child) {
    check(program, stop);
    _exit(0);
  }

  int status;
  require(waitpid(child, &status, 0) == child, "wait for session");
  require(WIFEXITED(status) && WEXITSTATUS(status) == 0, "session status");
}

int main(int argc, char **argv) {
  require(argc == 2, "program argument");
  session(argv[1], 0);
  session(argv[1], SIGINT);
  session(argv[1], SIGTERM);
  return 0;
}
C
cc -std=c11 -O2 -Wall -Wextra -Werror "$work/terminal.c" -lutil -o "$work/terminal"
"$work/terminal" "$program"
echo 'Terminal dimensions, keyboard events, idle waits, worker isolation and restoration passed.'
