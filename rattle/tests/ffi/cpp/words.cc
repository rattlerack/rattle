// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

#include <cstddef>
#include <cstdint>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>

// The C++ runtime makes this before main.
static const std::string separator = " ";

// How many different words the text has. It allocates, and catches what it throws.
extern "C" size_t different_words(const uint8_t *text, size_t count) {
  std::istringstream words(std::string(reinterpret_cast<const char *>(text), count));
  std::set<std::string> found;
  std::string word;
  try {
    while (std::getline(words, word, separator.at(0)))
      found.insert(word);
    separator.at(1);
  } catch (const std::out_of_range &) {
    return found.size();
  }
  return 0;
}
