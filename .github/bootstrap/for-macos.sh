#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# On Linux, with the compiler and the antt that these sources gave:
# for-macos.sh compiler RATTLE ANTT OUTPUT: makes the compiler for macOS, and the shims of its library. They are what
# rattle/bootstrap/macos.sh starts from, on a Mac.
# for-macos.sh prover RATTLE ANTT OUTPUT: makes a compiler that runs here and proves programs for macOS.
#
# Neither is checked by proofs. It works in a copy of the sources, beside them. The prover needs the Rust toolchain that
# .github/actions/prepare installs.
set -euo pipefail

[ $# = 4 ] || { echo "usage: $0 compiler | prover RATTLE ANTT OUTPUT" >&2; exit 2; }
part=$1 rattle=$(realpath "$2") antt=$(realpath "$3")
mkdir -p "$4"
output=$(realpath "$4")
sources=$(cd "$(dirname "$0")/../../rattle" && pwd)
place=$sources/../for-macos-$part
rm -rf "$place"
mkdir "$place"
tar -C "$sources" --exclude=./build -cf - . | tar -C "$place" -xf -
cd "$place"
source bootstrap/steps.sh

case $part in
  compiler)
    lay_over macos library compiler logic bazel
    name_macos compiler
    install -D "$antt" build/cargo/release/antt
    generate_sources
    # The path in its header is all that the link reads of the library.
    perl -e 'my $name = "\@executable_path/libantt.dylib\0"; $name .= "\0" x (-length($name) % 8); my $size = 24 + length $name;
      print pack("V8", 0xFEEDFACF, 0x100000C, 0, 6, 1, $size, 0, 0), pack("V6", 0xD, $size, 24, 0, 0, 0), $name' > build/libantt.dylib
    export TARGET=aarch64-macos
    mkdir -p build/for-macos
    compile "$rattle" build/for-macos compiler/cli/rattle
    link "$rattle" build/for-macos rattle --image build/libantt.dylib
    source_step "$rattle" build/for-macos compiler/antt shims
    install build/for-macos/{rattle,antt.shims} "$output"
    ;;
  prover)
    # It has macOS's files in the compiler and the logic, and Linux's library, since it is a program for Linux.
    lay_over macos compiler logic bazel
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
  *) echo "error: there is no part $part" >&2; exit 2 ;;
esac
cd "$output"
sha256sum -- *
