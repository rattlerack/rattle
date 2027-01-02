// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

// The first functions are those of tests/ffi/values/values.c.

#include <stdint.h>

typedef struct { float x, y; } Point;
typedef struct { double weight; int32_t count; } Mixed;
typedef struct { uint64_t low, high; } Pair;
typedef struct { uint8_t bytes[21]; } Large;

int printf(const char *, ...);

Point add_points(Point a, Point b) { return (Point){a.x + b.x, a.y + b.y}; }

Mixed scale(Mixed it, int32_t by) { return (Mixed){it.weight * by, it.count * by}; }

uint64_t after_five(int a, int b, int c, int d, int e, Pair pair, uint64_t last) {
  return a + b + c + d + e + 10 * pair.low + 100 * pair.high + 1000 * last;
}

Large reversed(Large it) {
  Large result;
  for (int index = 0; index < 21; index++) result.bytes[index] = it.bytes[20 - index];
  return result;
}

double ninth(double a, double b, double c, double d, double e, double f, double g, double h, double i,
             int times) {
  return i * times;
}

__int128 negated(int a, int b, int c, int d, int e, int f, int g, __int128 wide) { return g - wide; }

int64_t widened(int8_t sign) { return sign; }

uint32_t total(const uint32_t *start, uintptr_t length) {
  uint32_t sum = 0;
  for (uintptr_t index = 0; index < length; index++) sum += start[index];
  return sum;
}

int64_t narrow_on_stack(uint64_t a1, uint64_t a2, uint64_t a3, uint64_t a4, uint64_t a5, uint64_t a6, uint64_t a7,
                        uint64_t a8, uint8_t a, int16_t b, uint32_t c, Point d, int8_t e, uint64_t f) {
  return (int64_t)a + b + c + (int64_t)(d.x + d.y) + e + (int64_t)f * 1000000000000;
}

double floats_on_stack(double a1, double a2, double a3, double a4, double a5, double a6, double a7, double a8, float a,
                       float b, double c) {
  return a + 10 * b + 100 * c;
}

__attribute__((noinline)) uint64_t deep(uint32_t levels) {
  volatile unsigned char room[4096];
  for (unsigned at = 0; at < sizeof room; at += 512) room[at] = (unsigned char)(levels + at);
  return levels == 0 ? room[0] : deep(levels - 1) + room[512 * (levels % 8)];
}

void say(uint32_t word) { printf("C says %u\n", word); }
