#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Checks that `--target` takes the targets that there are and no other, that a crate has to support the one
# that is given, and that naming the default changes nothing. It runs no code that the compiler emits.
set -euo pipefail

rattle=$(realpath -s "$RATTLE")
core=$(realpath -s "$(dirname "$0")/../../library/core/src/lib.rt")
mkdir -p "$1"
cd "$1"

# build OUTPUT ROOT OPTION...
build() {
    "$rattle" build --unproved --library-crates core --crate-name app --output "$1" "${@:3}" "core=$core" "app=$2,core"
}

# refused MESSAGE ROOT OPTION...
refused() {
    ! build refused "${@:2}" 2> errors && grep -qF "$1" errors && [ ! -e refused ] ||
        { echo "this should be the error: $1"; cat errors; exit 1; }
}

echo 'fn main() -> u8 { 42 }' > app.rt
for level in --baseline '' -O3; do
    build default app.rt $level
    build named app.rt $level --target x86_64-linux
    cmp default named
done

for name in x86_64 linux X86_64-linux aarch64-linux ''; do
    refused "error: unknown target \`$name\`" app.rt --target "$name"
done

{ echo '#![targets()]'; cat app.rt; } > none.rt
refused "this crate doesn't support \`x86_64-linux\`" none.rt
refused "this crate doesn't support \`x86_64-linux\`" none.rt --target x86_64-linux
