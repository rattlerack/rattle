// Runs one A64 instruction from a given state on this processor, and prints the state after it, or that it faulted.
// Input lines: WORD NZCV WINDOW SP X0..X30 V0..V31 (hex), where `D+n` is n bytes into the window and `C+n` the n-th slot of code.
// A trap enters and leaves each state, so all registers but X18 can have any value, the stack pointer and X30 too.
#define _XOPEN_SOURCE
#define _DARWIN_C_SOURCE
#include <libkern/OSCacheControl.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/ucontext.h>
enum { SLOTS = 512, AT = 256, PAGE = 16384 };
static struct { uint64_t x[31], sp, pc, nzcv; __uint128_t q[32]; } st;
static _STRUCT_MCONTEXT64 home;
static volatile int phase, fault;
static void trap(int sig, siginfo_t *info, void *context) {
  _STRUCT_MCONTEXT64 *c = ((ucontext_t *)context)->uc_mcontext;
  if (phase == 0) {
    if (sig != SIGTRAP) { signal(sig, SIG_DFL); return; }
    home = *c; phase = 1;
    for (int i = 0; i < 29; i++) c->__ss.__x[i] = st.x[i];
    c->__ss.__fp = st.x[29]; c->__ss.__lr = st.x[30]; c->__ss.__sp = st.sp; c->__ss.__pc = st.pc;
    c->__ss.__cpsr = (c->__ss.__cpsr & 0x0fffffff) | (uint32_t)st.nzcv << 28;
    memcpy(c->__ns.__v, st.q, sizeof st.q);
  } else {
    fault = sig == SIGTRAP ? 0 : 1; phase = 0;
    for (int i = 0; i < 29; i++) st.x[i] = c->__ss.__x[i];
    st.x[29] = c->__ss.__fp; st.x[30] = c->__ss.__lr; st.sp = c->__ss.__sp; st.pc = c->__ss.__pc; st.nzcv = c->__ss.__cpsr >> 28;
    memcpy(st.q, c->__ns.__v, sizeof st.q);
    *c = home; c->__ss.__pc += 4;
  }
}
static uint8_t *pages(void) { // one page between two that nothing may touch
  uint8_t *p = mmap(0, 3 * PAGE, PROT_NONE, MAP_PRIVATE | MAP_ANON, -1, 0);
  if (p == MAP_FAILED) { perror("mmap"); exit(1); }
  mprotect(p + PAGE, PAGE, PROT_READ | PROT_WRITE); return p + PAGE;
}
static uint8_t *place; static uint32_t *code;
static uint64_t number(char *t) { return t[0] == 'D' ? (uint64_t)place + atoi(t + 2) : t[0] == 'C' ? (uint64_t)(code + atoi(t + 2)) : strtoull(t, 0, 16); }
int main(void) {
  code = mmap(0, PAGE, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0);
  if (code == MAP_FAILED) { perror("mmap"); return 1; }
  uint8_t *own = pages(), *shown = pages();
  for (int i = 0; i < PAGE; i++) shown[i] = i * 37 + 11;
  mprotect(shown, PAGE, PROT_READ);
  stack_t other = { .ss_sp = malloc(1 << 17), .ss_size = 1 << 17 }; sigaltstack(&other, 0);
  struct sigaction a = { .sa_sigaction = trap, .sa_flags = SA_SIGINFO | SA_ONSTACK };
  sigaction(SIGTRAP, &a, 0); sigaction(SIGBUS, &a, 0); sigaction(SIGSEGV, &a, 0); sigaction(SIGILL, &a, 0);
  char line[8192];
  while (fgets(line, sizeof line, stdin)) {
    uint32_t word = strtoul(strtok(line, " \n"), 0, 16); st.nzcv = strtoull(strtok(0, " \n"), 0, 16);
    int window = atoi(strtok(0, " \n")); uint8_t *page = window == 3 ? shown : own;
    place = page + (window == 0 ? 0 : window == 2 ? PAGE - 256 : 4096);
    st.sp = number(strtok(0, " \n"));
    for (int i = 0; i < 31; i++) st.x[i] = number(strtok(0, " \n"));
    st.x[18] = 0;
    for (int i = 0; i < 32; i++) { char high[17], *t = strtok(0, " \n"); memcpy(high, t, 16); high[16] = 0; st.q[i] = (__uint128_t)strtoull(high, 0, 16) << 64 | strtoull(t + 16, 0, 16); }
    if (page == own) for (int i = 0; i < PAGE; i++) own[i] = i * 37 + 11;
    pthread_jit_write_protect_np(0);
    for (int i = 0; i < SLOTS; i++) code[i] = 0xD4200000; // BRK
    code[AT] = word;
    pthread_jit_write_protect_np(1); sys_icache_invalidate(code, PAGE);
    st.pc = (uint64_t)(code + AT);
    printf("%x %llx %llx %llx %llx", word, st.pc, (uint64_t)place, (uint64_t)page, st.sp);
    for (int i = 0; i < 31; i++) printf(" %llx", st.x[i]);
    for (int i = 0; i < 32; i++) printf(" %016llx%016llx", (uint64_t)(st.q[i] >> 64), (uint64_t)st.q[i]);
    fflush(stdout);
    __asm__ volatile("brk #1" ::: "memory", "cc");
    st.x[18] = 0;
    printf(" %d %llx %llx %llx", fault, st.pc, st.nzcv, st.sp);
    for (int i = 0; i < 31; i++) printf(" %llx", st.x[i]);
    for (int i = 0; i < 32; i++) printf(" %016llx%016llx", (uint64_t)(st.q[i] >> 64), (uint64_t)st.q[i]);
    printf(" "); for (int i = 0; i < 256; i++) printf("%02x", place[i]);
    long outside = 0; for (int i = 0; i < PAGE; i++) if ((page + i < place || page + i >= place + 256) && page[i] != (uint8_t)(i * 37 + 11)) outside++;
    printf(" %ld\n", outside);
  }
}

// Modified by RattleRack contributors, 2026.
