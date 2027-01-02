#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# On Linux on x86-64, with a compiler that compiles these sources and the antt that they give:
# for-linux-arm64.sh prover RATTLE ANTT OUTPUT: makes a compiler that runs here and proves programs for Linux on arm64.
#
# It isn't checked by proofs. It works in a copy of the sources, beside them, and needs the Rust toolchain that
# .github/actions/prepare installs.
set -euo pipefail

[ "$#${1:-}" = 4prover ] || { echo "usage: $0 prover RATTLE ANTT OUTPUT" >&2; exit 2; }
rattle=$(realpath "$2") antt=$(realpath "$3")
mkdir -p "$4"
output=$(realpath "$4")
sources=$(cd "$(dirname "$0")/../../rattle" && pwd)
place=$sources/../for-linux-arm64-prover
rm -rf "$place"
mkdir "$place"
place=$(realpath "$place")
tar -C "$sources" --exclude=./build -cf - . | tar -C "$place" -xf -
cd "$place"
source bootstrap/steps.sh

# It has arm64's files in the compiler and the logic, and x86-64's library, since it is a program for x86-64.
lay_over linux-arm64 compiler logic bazel
take_antt "$antt"
generate_sources
mkdir -p build/stage2
optimize "$rattle" build/stage2
source_step "$rattle" build/stage2 compiler/antt shims
step "$rattle" build/stage2 rattle imports build/stage2/*.object
build_image
link "$rattle" build/stage2 rattle --image $image
install build/stage2/rattle "$antt" "$output"
cd "$output"
sha256sum -- *
