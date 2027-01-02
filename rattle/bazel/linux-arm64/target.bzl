# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""What differs from target to target. This is Linux's on arm64."""

# Whether the compiler has an optimizer that writes code for it. The baseline generator writes code for every target.
HAS_OPTIMIZER = False

# Whether a program loads its foreign code from a library beside it. Otherwise it is joined to that.
LOADS_FOREIGN_CODE = False

# Whether a verdict writes NAME.verdict.reach.json, which says what it doesn't cover that Linux's does.
LISTS_REACH = True

# What `//logic/system` imports, beyond the libraries that every target has.
TARGETS_CALLS = {}

# What a crate's proofs can import.
TARGETS_DESCRIPTORS = {}

# The proofs about its platform.
TARGETS_HOST = {}

# The compiler's own proofs say nothing about threads here: their model of memory is x86's, with its pages.
TARGETS_THREADS = {}
