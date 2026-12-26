#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
# Prints a short hash of the names and contents of the files that the standard input lists, one on each line and in any
# order. A generated file counts by its place in the tree, which Bazel and the bootstrap put under other folders.
set -euo pipefail
# macOS's sha256sum is in /sbin.
PATH=$PATH:/sbin

hash=$(tr '\n' '\0' | xargs -0 sha256sum | awk '{ sub(/  (bazel-out\/[^\/]+\/bin\/|build\/)?(external\/[^\/]+\/)?/, "  "); print }' | LC_ALL=C sort | sha256sum)
printf %s "${hash:0:16}"
