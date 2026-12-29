// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

// Starts a program, waits for it and ends it. Each function is safe with any arguments: a list comes with its length, and
// what isn't a list that posix_spawn could take is refused. So what src/ffi.rt says of them holds.

#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>
#include <sys/wait.h>

// The words of a list, each of which ends with a zero, and a null after them. It gives null if the last word has no end,
// or if there is no memory.
static char **words_in(const uint8_t *list, size_t size, int *error) {
  size_t count = 0;
  *error = EINVAL;
  if (size > 0 && list[size - 1] != 0) return NULL;
  for (size_t i = 0; i < size; i++) count += list[i] == 0;

  // No list has more words than bytes, so the size fits unless there is no such memory.
  *error = ENOMEM;
  if (count >= SIZE_MAX / sizeof(char *)) return NULL;
  char **words = malloc((count + 1) * sizeof(char *));
  if (!words) return NULL;
  size_t start = 0, next = 0;
  for (size_t i = 0; i < size; i++) {
    if (list[i] != 0) continue;
    words[next++] = (char *)list + start;
    start = i + 1;
  }
  words[next] = NULL;
  *error = 0;
  return words;
}

static int prepare(posix_spawn_file_actions_t *actions, posix_spawnattr_t *attributes, char **folder,
                   const int32_t *streams, size_t count) {
  int error = 0;
  short flags = POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK;
#ifdef __APPLE__
  // Rattle's library makes a pipe there and marks it in a second call, so another thread's program could get it in
  // between. With this flag a program gets only the descriptors that are named below.
  flags |= POSIX_SPAWN_CLOEXEC_DEFAULT;
#endif
  for (size_t i = 0; i < count && !error; i++) {
    if (streams[i] >= 0) error = posix_spawn_file_actions_adddup2(actions, streams[i], (int)i);
#ifdef __APPLE__
    else error = posix_spawn_file_actions_addinherit_np(actions, (int)i);
#endif
  }
  if (!error && folder[0]) error = posix_spawn_file_actions_addchdir_np(actions, folder[0]);

  // Rattle's runtime ignores SIGPIPE, and a program expects that to end it.
  sigset_t none, closed;
  sigemptyset(&none);
  sigemptyset(&closed);
  sigaddset(&closed, SIGPIPE);
  if (!error) error = posix_spawnattr_setsigmask(attributes, &none);
  if (!error) error = posix_spawnattr_setsigdefault(attributes, &closed);
  if (!error) error = posix_spawnattr_setflags(attributes, flags);
  return error;
}

// Gives 0 and the program's number, or an error's. `streams` has the descriptor for each of the first standard streams, or
// -1 for this program's own. An empty `folder` stands for this program's.
int32_t rattle_process_start(const uint8_t *arguments, size_t arguments_size, const uint8_t *variables,
                             size_t variables_size, const uint8_t *folder, size_t folder_size, const int32_t *streams,
                             size_t count, int32_t *child) {
  if (arguments_size == 0 || count > 3) return EINVAL;
  int error, other = 0, third = 0;
  char **words = words_in(arguments, arguments_size, &error);
  char **environment = words_in(variables, variables_size, &other);
  char **place = words_in(folder, folder_size, &third);
  if (!error) error = other ? other : third;

  posix_spawn_file_actions_t actions;
  posix_spawnattr_t attributes;
  if (!error && !(error = posix_spawn_file_actions_init(&actions))) {
    if (!(error = posix_spawnattr_init(&attributes))) {
      pid_t started = 0;
      error = prepare(&actions, &attributes, place, streams, count);
      if (!error) error = posix_spawnp(&started, words[0], &actions, &attributes, words, environment);
      if (!error) *child = (int32_t)started;
      posix_spawnattr_destroy(&attributes);
    }
    posix_spawn_file_actions_destroy(&actions);
  }
  free(words);
  free(environment);
  free(place);
  return error;
}

// Gives 1 and the status once the program has ended, 0 if it goes on and this needn't wait, or an error's number below 0.
int32_t rattle_process_wait(int32_t child, bool may_wait, int32_t *status) {
  // Any other number stands for several programs.
  if (child <= 0) return -EINVAL;
  for (;;) {
    int found = 0;
    pid_t ended = waitpid(child, &found, may_wait ? 0 : WNOHANG);
    if (ended == child) {
      *status = found;
      return 1;
    }
    if (ended == 0) return 0;
    if (errno != EINTR) return -errno;
  }
}

int32_t rattle_process_kill(int32_t child) {
  if (child <= 0) return EINVAL;
  return kill(child, SIGKILL) == 0 ? 0 : errno;
}
