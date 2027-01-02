// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

// What the trial joins to an image. It has no library of its own: each function that it calls is a jump in the image, so
// many bytes below the program's start. With ANTT the image has AnTT, and this has AnTT check a true and a false
// statement, on the first thread and on another.

typedef unsigned long word;

extern const char __ehdr_start[] __attribute__((visibility("hidden")));

#define WANTED(variable, symbol) \
  static volatile struct { char name[120]; word distance; } variable __attribute__((section(".wanted"), used)) = {symbol, 0}
#define CALL(type, variable) ((type)(__ehdr_start - variable.distance))

WANTED(exit_, "exit");
WANTED(puts_, "puts");
WANTED(atexit_, "atexit");
WANTED(create_, "pthread_create");
WANTED(join_, "pthread_join");
WANTED(key_create_, "pthread_key_create");
WANTED(set_, "pthread_setspecific");
WANTED(get_, "pthread_getspecific");

static word length(const char *text) {
  word len = 0;
  while (text[len]) len++;
  return len;
}

static void say(const char *text) { CALL(int (*)(const char *), puts_)(text); }

static void require(int holds, const char *what) {
  if (holds) return;
  say("FAILED:");
  say(what);
  CALL(void (*)(int), exit_)(1);
}

// Linux picks another address for each start.
static void say_address(void) {
  static char text[] = "address 0000000000000000";
  word address = (word)__ehdr_start;
  for (int i = 0; i < 16; i++) text[23 - i] = "0123456789abcdef"[address >> 4 * i & 15];
  say(text);
}

static unsigned key;
static volatile word ended;
static char cache[4096];

#ifdef ANTT
#define SHIM(variable, name) WANTED(variable, "rattle_shim_antt_3a_3afacade_3a_3a" name)
SHIM(new_path, "new_5fpath_ae60ac048cf10120");
SHIM(push_name, "push_5fname_ff2694c0b9de34e1");
SHIM(new_files, "new_5ffiles_bb25735b8e55a662");
SHIM(add_file, "add_5ffile_8a1f294dbe6d0878");
SHIM(new_project, "new_5fproject_626be1bf77707ecc");
SHIM(add_files, "add_5ffiles_500797de73e9f2f2");
SHIM(export_, "export_ea96cba220e189df");
SHIM(check_, "check_c9ad2cd88fb8571c");
SHIM(is_accepted, "is_5faccepted_da9e91f2b9113a4a");
SHIM(error_at, "error_5fat_ca39d839756884ce");
SHIM(message, "message_8ae8da74efe2f189");
SHIM(drop_report, "impl_2dDrop_2dfor_2dReport_3a_3adrop_aabb1b0da706ba96");

struct slice { const char *start; word len; };
static char shown[65536];

static int accepts(const char *text) {
  void *path = CALL(void *(*)(void), new_path)();
  CALL(void (*)(void **, const char *, word), push_name)(&path, "Own", 3);
  void *files = CALL(void *(*)(void), new_files)();
  CALL(void (*)(void **, const char *, word, const char *, word, unsigned), add_file)(&files, "Lib.antt", 8, text, length(text), 0);
  void *project = CALL(void *(*)(void), new_project)();
  CALL(void (*)(void **, void **), export_)(&project, &path);
  CALL(void (*)(void **, void **, void *), add_files)(&project, &path, files);
  void *report = CALL(void *(*)(void *, const char *, word, word), check_)(project, cache, length(cache), 2);
  int accepted = CALL(_Bool (*)(void **), is_accepted)(&report);
  if (!accepted) {
    void *error = CALL(void *(*)(void **, word), error_at)(&report, 0);
    struct slice it = CALL(struct slice (*)(void **), message)(&error);
    for (word i = 0; i < it.len && i < sizeof shown - 1; i++) shown[i] = it.start[i], shown[i + 1] = 0;
    say(shown);
  }
  CALL(void (*)(void **), drop_report)(&report);
  return accepted;
}

static void work(void) {
  require(accepts("from Prim.Native.Nat use ℕ, ◌+◌, ◌≤◌\npub it : (n : ℕ) → n ≤ n + 1\nit = omega\n"), "a true statement is accepted");
  require(!accepts("from Prim.Native.Nat use ℕ, ◌+◌, ◌≤◌\npub it : (n : ℕ) → n + 1 ≤ n\nit = omega\n"), "a false statement is refused");
}
#else
WANTED(count_calls, "count_calls");

static void work(void) {
  word (*count)(const char *, word) = CALL(word (*)(const char *, word), count_calls);
  require(count("one", 3) == 1, "a thread's first call is its first");
  require(count("two", 3) == 2, "a thread's second call is its second");
}
#endif

// libc calls these two, so they are calls from the image into the program.
static void at_end_of_thread(void *value) { ended = (word)value; }

static void at_exit(void) { say("PASSED"); }

static void *other_thread(void *argument) {
  require(CALL(int (*)(unsigned, const void *), set_)(key, argument) == 0, "a thread's value is set");
  work();
  require(CALL(void *(*)(unsigned), get_)(key) == argument, "a thread keeps its value");
  return (char *)argument + 1;
}

// The image's `main` jumps here, with its arguments.
__attribute__((visibility("hidden"))) void start(int count, char **arguments, char **environment) {
  require(count == 2 && arguments[2] == 0 && environment == arguments + 3, "the arguments are those of main");
  say_address();
  for (word i = 0; i <= length(arguments[1]) && i < sizeof cache - 1; i++) cache[i] = arguments[1][i];
  require(CALL(int (*)(void (*)(void)), atexit_)(at_exit) == 0, "a function is registered for the exit");
  require(CALL(int (*)(unsigned *, void (*)(void *)), key_create_)(&key, at_end_of_thread) == 0, "a key is made");
  work();
  word thread, result = 0;
  require(CALL(int (*)(word *, const void *, void *(*)(void *), void *), create_)(&thread, 0, other_thread, (void *)41) == 0, "a thread starts");
  require(CALL(int (*)(word, word *), join_)(thread, &result) == 0, "a thread is waited for");
  require(result == 42, "a thread's result arrives");
  require(ended == 41, "the value's destructor ran as the thread ended");
  CALL(void (*)(int), exit_)(0);
}
