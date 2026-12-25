# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""The logic's libraries that only one target has. These are Linux's, and macos/target.bzl has macOS's."""

# What `//logic/system` imports, beyond the libraries that every target has.
TARGETS_CALLS = {}

# What a crate's proofs can import.
TARGETS_DESCRIPTORS = {}

# The proofs about its platform.
TARGETS_HOST = {}
