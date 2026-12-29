// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

#include <stddef.h>
#include <stdint.h>

// The CRC-32 of zlib and PNG.
uint32_t crc32(const uint8_t *bytes, size_t count) {
  uint32_t crc = UINT32_MAX;
  for (size_t i = 0; i < count; i++) {
    crc ^= bytes[i];
    for (int bit = 0; bit < 8; bit++)
      crc = (crc >> 1) ^ (0xedb88320 & (0 - (crc & 1)));
  }
  return ~crc;
}
