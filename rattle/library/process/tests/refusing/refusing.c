// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

// What start.c refuses, and what it hands on. Stand-ins take the place of the calls that would start a program, wait for
// one or send a signal, so a mistake in start.c can harm nothing here.

// start.c defines this too, but it only counts before the first header.
#define _GNU_SOURCE
#include <assert.h>
#include <errno.h>
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <sys/wait.h>
static int kills, waits, spawns; static char seen[200];
static int fake_kill(pid_t p, int s) { (void)s; assert(p > 0); kills++; return 0; }
static pid_t fake_waitpid(pid_t p, int *st, int o) { (void)o; assert(p > 0); waits++; *st = 3 << 8; return p; }
static int fake_spawn(pid_t *c, const char *f, const posix_spawn_file_actions_t *a, const posix_spawnattr_t *t, char *const argv[], char *const envp[]) {
  (void)a; (void)t; spawns++; seen[0] = 0; assert(f == argv[0]);
  for (int i = 0; argv[i]; i++) { strcat(seen, argv[i]); strcat(seen, "|"); } strcat(seen, "/");
  for (int i = 0; envp[i]; i++) { strcat(seen, envp[i]); strcat(seen, "|"); } *c = 5; return 0; }
#define kill fake_kill
#define waitpid fake_waitpid
#define posix_spawnp fake_spawn
#include "library/process/start.c"
#define B(s) (const uint8_t *)s, sizeof(s) - 1
int main(void) {
  int32_t c = 77, st = 0, none[4] = {-1, -1, -1, -1}, low[3] = {INT32_MIN, -1, -1};
  for (int32_t n = 0; n > -4; n--) { assert(rattle_process_wait(n, true, &st) == -EINVAL); assert(rattle_process_kill(n) == EINVAL); }
  assert(rattle_process_kill(INT32_MIN) == EINVAL && rattle_process_wait(INT32_MIN, false, &st) == -EINVAL);
  assert(kills == 0 && waits == 0);
  assert(rattle_process_start(NULL, 0, NULL, 0, NULL, 0, none, 3, &c) == EINVAL);
  assert(rattle_process_start(B("sh"), NULL, 0, NULL, 0, none, 3, &c) == EINVAL);
  assert(rattle_process_start(B("sh\0"), B("A=1"), NULL, 0, none, 3, &c) == EINVAL);
  assert(rattle_process_start(B("sh\0"), NULL, 0, B("/"), none, 3, &c) == EINVAL);
  assert(rattle_process_start(B("sh\0"), NULL, 0, NULL, 0, none, 4, &c) == EINVAL);
  assert(spawns == 0 && c == 77);
  assert(rattle_process_start(B("sh\0a b\0\0"), B("A=1\0B=\0"), B("/\0"), low, 3, &c) == 0);
  assert(spawns == 1 && c == 5 && !strcmp(seen, "sh|a b||/A=1|B=|"));
  puts("C holds"); return 0; }
