#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# On Linux on x86-64, with a compiler that compiles these sources and the antt that they give:
# for-linux-arm64.sh prover RATTLE ANTT OUTPUT: makes a compiler that runs here and proves programs for Linux on arm64.
# for-linux-arm64.sh compiler RATTLE ANTT OUTPUT: makes what rattle/bootstrap/linux-arm64-compiler.sh starts from, on arm64: the
# compiler's objects and what its image needs, a compiler with no prover, and the program that optimizes the next one.
#
# Neither is checked by proofs. It works in a copy of the sources, beside them. The prover needs the Rust toolchain that
# .github/actions/prepare installs.
set -euo pipefail

[ "$#${1:-}" = 4prover ] || [ "$#${1:-}" = 4compiler ] || { echo "usage: $0 prover | compiler RATTLE ANTT OUTPUT" >&2; exit 2; }
part=$1 rattle=$(realpath "$2") antt=$(realpath "$3")
mkdir -p "$4"
output=$(realpath "$4")
sources=$(cd "$(dirname "$0")/../../rattle" && pwd)
place=$sources/../for-linux-arm64-$part
rm -rf "$place" "$place-optimizer"
mkdir "$place"
place=$(realpath "$place")
tar -C "$sources" --exclude=./build -cf - . | tar -C "$place" -xf -
cd "$place"
source bootstrap/steps.sh
optimizer=tools/macos-optimizer:macos_optimizer

case $part in
  prover)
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
    ;;
  compiler)
    install -D "$antt" build/cargo/release/antt
    # What optimizes the compiler for arm64 is a program for x86-64 here, so it is built before arm64's files lie over those.
    generate_sources
    cp -R . "$place-optimizer"
    (
      cd "$place-optimizer"
      write_arm64
      export TARGET=x86_64-linux
      mkdir -p build/here
      optimize_program "$rattle" build/here $optimizer -O3
      link "$rattle" build/here macos_optimizer
    )
    rm -rf build/compiler
    lay_out_for_arm64
    export TARGET=aarch64-linux OPTIMIZER=$place-optimizer/build/here/macos_optimizer
    mkdir -p build/start build/without build/optimizer
    optimize_program "$rattle" build/start compiler/cli/rattle
    source_step "$rattle" build/start compiler/antt shims
    step "$rattle" build/start rattle imports build/start/*.object
    optimize_program "$rattle" build/without compiler/cli/bootstrap
    link "$rattle" build/without bootstrap
    write_arm64
    optimize_program "$rattle" build/optimizer $optimizer
    link "$rattle" build/optimizer macos_optimizer
    mkdir "$output/objects"
    install -m 644 build/start/*.object "$output/objects"
    install -m 644 build/start/{antt.shims,rattle.imports} "$output"
    install build/without/bootstrap build/optimizer/macos_optimizer "$output"
    ;;
esac
cd "$output"
find . -maxdepth 1 -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
