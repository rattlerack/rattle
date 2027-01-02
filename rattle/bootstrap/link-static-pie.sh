#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Rust's linker for a static program on arm64, which Linux then loads at a random address. Rust has x86-64's musl link such
# programs by itself, but not arm64's: there it gives them a fixed address. This changes the same arguments: the files with
# which a program starts and ends, and the kind of the program. It fails if Rust comes to pass others.
set -euo pipefail

arguments=() changed=0
for argument; do
  case $argument in
    */self-contained/crt1.o) argument=${argument%crt1.o}rcrt1.o changed=$((changed + 1)) ;;
    */self-contained/crtbegin.o) argument=${argument%.o}S.o changed=$((changed + 1)) ;;
    */self-contained/crtend.o) argument=${argument%.o}S.o changed=$((changed + 1)) ;;
    -static)
      changed=$((changed + 1))
      arguments+=(-static -pie --no-dynamic-linker -z)
      argument=text
      ;;
  esac
  arguments+=("$argument")
done
# A library, such as a procedural macro, has none of these.
[ $changed = 4 ] || [ $changed = 0 ] || { echo "error: Rust's arguments for the linker have changed: $*" >&2; exit 1; }
exec rust-lld "${arguments[@]}"
