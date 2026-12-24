#!/usr/bin/env python3
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""split_proofs.py PART PARTS: prints one part of the tests in //compiler:proved, a name on each line.

PART counts from 1. The parts have every test once. Each is about as much work as the others, judged by the size of
a crate's sources, specs and proofs. It runs in the folder rattle/.
"""

import os
import re
import sys


def suite():
    with open("compiler/BUILD.bazel") as file:
        text = file.read()
    start = text.index('    name = "proved",')
    listed = text[text.index("tests = [", start) : text.index("]", start + text[start:].index("tests = ["))]
    return re.findall(r'"(//[^"]+)"', listed)


def size(test):
    folder, total = test[2:].split(":")[0], 0
    for part in ("src", "specs", "lemmas", "proofs"):
        for at, _, files in os.walk(os.path.join(folder, part)):
            total += sum(os.path.getsize(path) for path in (os.path.join(at, it) for it in files) if os.path.isfile(path))
    # Even a small crate reads the contracts of those below it.
    return total + 100_000


def split(tests, count):
    parts = [[] for _ in range(count)]
    weights = [0] * count
    for weight, test in sorted(((size(it), it) for it in tests), reverse=True):
        lightest = weights.index(min(weights))
        parts[lightest].append(test)
        weights[lightest] += weight
    return parts


def main():
    part, count = int(sys.argv[1]), int(sys.argv[2])
    tests = suite()
    parts = split(tests, count)
    if len(tests) < 300 or sorted(sum(parts, [])) != sorted(set(tests)) or not all(parts):
        sys.exit("error: the parts don't have each test of the suite once")
    print("\n".join(parts[part - 1]))


if __name__ == "__main__":
    main()
