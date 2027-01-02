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
    "$rattle" build --unproved --library-crates core --crate-name app --output "$1" "${@:3}" "core=$core" ${below:+"below=$below,core"} \
        "app=$2,core${below:+,below}"
}

below=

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

for name in x86_64 linux X86_64-linux arm64-linux ''; do
    refused "error: unknown target \`$name\`" app.rt --target "$name"
done

# For Linux on arm64 it writes objects, by the one generator for that processor, and no programs yet.
"$rattle" object --baseline --target aarch64-linux --library-crates core --crate-name core --output core.object "$core"
refused "error: this compiler can't link a program for \`aarch64-linux\`" app.rt --baseline --target aarch64-linux
refused "error: only the baseline generator writes code for \`aarch64-linux\`" app.rt -O3 --target aarch64-linux

{ echo '#![targets()]'; cat app.rt; } > none.rt
refused "this crate doesn't support \`x86_64-linux\`" none.rt
refused "this crate doesn't support \`x86_64-linux\`" none.rt --target x86_64-linux

# A crate that names no target supports those that all of its dependencies do, and one that names some needs them all to.
{ echo '#![targets("x86_64-linux")]'; echo 'pub fn answer() -> u8 { 42 }'; } > linux.rt
echo 'fn main() -> u8 { below::answer() }' > above.rt
{ echo '#![targets("x86_64-linux", "aarch64-macos")]'; cat above.rt; } > both.rt
below=linux.rt
build unnamed above.rt
refused "this crate's dependency \`below\` doesn't support \`aarch64-macos\`: it supports only \`x86_64-linux\`" both.rt
