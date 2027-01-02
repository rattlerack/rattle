// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

// above CASE PROGRAM: runs a program on Linux on arm64, and has Linux put some of its mappings above 2^47, where the proofs
// allow none. It takes away the place that the program names, so Linux picks one of its own, near 2^48. It fails unless it
// saw such a mapping and the program gave back each of them at once.
//
//   start    every mapping from the first on
//   stack    every mapping from the second on, which is the main thread's stack
//   running  every mapping after the program first wrote something
//   remap    no mapping, but Linux refuses each `mremap` after that
//   none     nothing
//
// It ends as the program does: with its status, or with 128 and its signal's number.

#include <elf.h>
#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/ptrace.h>
#include <sys/syscall.h>
#include <sys/uio.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <unistd.h>

enum { MOST_THREADS = 64 };
#define BOUND (1ull << 47)

// The kernel stops a thread as it enters a call and as it leaves, and doesn't say which.
static struct { pid_t id; int is_inside; unsigned long long address, size, call; } threads[MOST_THREADS];
static int thread_count, above, given_back, refused, mappings, has_written;
static unsigned long long waiting, waiting_size;

static int fail(const char *what) {
  perror(what);
  return 2;
}

static int index_of(pid_t id) {
  for (int i = 0; i < thread_count; i++) {
    if (threads[i].id == id) return i;
  }
  if (thread_count == MOST_THREADS) _exit(fail("too many threads"));
  threads[thread_count].id = id;
  return thread_count++;
}

static int is_chosen(const char *which) {
  if (!strcmp(which, "start")) return mappings >= 1;
  if (!strcmp(which, "stack")) return mappings >= 2;
  return !strcmp(which, "running") && has_written;
}

static void at_call(pid_t id, const char *which) {
  struct user_regs_struct registers;
  struct iovec all = {&registers, sizeof registers};
  if (ptrace(PTRACE_GETREGSET, id, NT_PRSTATUS, &all)) return;
  int i = index_of(id);
  threads[i].is_inside ^= 1;
  if (threads[i].is_inside) {
    threads[i].call = registers.regs[8];
    threads[i].size = registers.regs[1];
    threads[i].address = registers.regs[0];
    if (registers.regs[8] == SYS_write || registers.regs[8] == SYS_writev) has_written = 1;
    if (registers.regs[8] == SYS_mmap) {
      mappings++;
      if (is_chosen(which)) registers.regs[0] = 0;
    } else if (registers.regs[8] == SYS_mremap && !strcmp(which, "remap") && has_written) {
      registers.regs[1] = registers.regs[0] = 1; // No page starts there.
      refused++;
    } else {
      return;
    }
    ptrace(PTRACE_SETREGSET, id, NT_PRSTATUS, &all);
    return;
  }
  unsigned long long result = registers.regs[0];
  if (threads[i].call == SYS_mmap && result < -4095ull && result + threads[i].size > BOUND) {
    above++;
    waiting = result;
    waiting_size = threads[i].size;
  } else if (threads[i].call == SYS_munmap && threads[i].address == waiting && threads[i].size == waiting_size && !result) {
    given_back++;
    waiting = 0;
  }
}

int main(int count, char **arguments) {
  if (count != 3) return fprintf(stderr, "usage: %s start|stack|running|remap|none PROGRAM\n", arguments[0]), 2;
  const char *which = arguments[1];
  pid_t child = fork();
  if (child < 0) return fail("fork");
  if (!child) {
    ptrace(PTRACE_TRACEME, 0, 0, 0);
    raise(SIGSTOP);
    execl(arguments[2], arguments[2], (char *)0);
    _exit(fail(arguments[2]));
  }
  int status, ended = 2;
  if (waitpid(child, &status, 0) != child) return fail("waitpid");
  long options = PTRACE_O_TRACESYSGOOD | PTRACE_O_TRACECLONE | PTRACE_O_TRACEEXEC | PTRACE_O_EXITKILL;
  if (ptrace(PTRACE_SETOPTIONS, child, 0, options)) return fail("ptrace");
  ptrace(PTRACE_SYSCALL, child, 0, 0);

  for (pid_t id; (id = waitpid(-1, &status, __WALL)) > 0;) {
    int given = 0;
    if (!WIFSTOPPED(status)) {
      if (id == child) ended = WIFSIGNALED(status) ? 128 + WTERMSIG(status) : WEXITSTATUS(status);
      continue;
    }
    if (WSTOPSIG(status) == (SIGTRAP | 0x80)) at_call(id, which);
    else if (status >> 16 == PTRACE_EVENT_EXEC) index_of(id);
    else if (status >> 16 || WSTOPSIG(status) == SIGSTOP) index_of(id);
    else given = WSTOPSIG(status);
    ptrace(PTRACE_SYSCALL, id, 0, given);
  }

  printf("%s: %d mappings above 2^47, %d given back, %d moves refused, ended with %d\n", which, above, given_back, refused, ended);
  if (above != given_back) return 2;
  if (!strcmp(which, "none") ? above + refused : !(above + refused)) return 2;
  return ended;
}
