# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""The logic's libraries that only one target has. These are macOS's."""

# What `//logic/system` imports, beyond the libraries that every target has.
TARGETS_CALLS = {
    "//logic/macos/calls": "RattleMacos",
    "//logic/macos/signatures": "RattleMacosSignatures",
}

# What a crate's proofs can import.
TARGETS_DESCRIPTORS = {
    "//logic/macos/descriptors": "RattleMacosDescriptors",
}

# The proofs about its platform.
TARGETS_HOST = {
    "//logic/macos/host": "RattleMacosHost",
}
