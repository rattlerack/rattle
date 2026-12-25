#!/usr/bin/env python3
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""Splits the tests in //compiler:proved over jobs. It prints a name on each line, and runs in the folder rattle/.

split_proofs.py theorems PART PARTS: one part of the theorem tests, counted from 1. The parts have each test once,
and each is about as much work as the others, judged by the size of a crate's sources, specs and proofs.
split_proofs.py verdicts: the verdict tests, those that take the most memory last. A verdict reads the theorems of all
the crates below its program, so it comes after them.
split_proofs.py largest: the programs whose verdicts take the most memory.
"""

import os
import re
import sys


# The peak in GB of each verdict that takes over 16 GB: a program's `proof_megabytes` is four fifths of it.
LARGEST = {
    "//compiler/cli/verified:verified_verdict_test": 21,
    "//compiler/cli/rattle:rattle_verdict_test": 27,
}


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
    tests = suite()
    verdicts = [it for it in tests if it.endswith("_verdict_test")]
    theorems = [it for it in tests if it not in verdicts]
    if len(set(tests)) != len(tests) or len(theorems) < 290 or not set(LARGEST) < set(verdicts):
        sys.exit("error: //compiler:proved doesn't have the tests that this script expects")

    match sys.argv[1:]:
        case ["theorems", part, count]:
            parts = split(theorems, int(count))
            if sorted(sum(parts, [])) != sorted(theorems) or not all(parts) or int(part) < 1:
                sys.exit("error: the parts don't have each theorem test once")
            print("\n".join(parts[int(part) - 1]))
        case ["verdicts"]:
            print("\n".join(sorted(verdicts, key=lambda it: LARGEST.get(it, 0))))
        case ["largest"]:
            print("\n".join(it.removesuffix("_verdict_test") for it in LARGEST))
        case _:
            sys.exit(__doc__)


if __name__ == "__main__":
    main()
