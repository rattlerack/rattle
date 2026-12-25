#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# build.sh SHIMS FOLDER: on a Mac with arm64, builds antt's library in FOLDER, as FOLDER/libantt.dylib. SHIMS is what the
# step `shims` wrote for the compiler that calls it. Cargo is the one that antt's toolchain file names. The library
# doesn't depend on the folder: Cargo hashes a crate's path into its symbols, and all of them lie inside this workspace.
set -euo pipefail
shims=$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")
mkdir -p "$2"; folder=$(cd "$2" && pwd -P)
here=$(cd "$(dirname "$0")" && pwd -P); rattle=$(cd "$here/../../.." && pwd -P)

rm -rf "$folder/workspace"; mkdir -p "$folder/workspace/facade" "$folder/workspace/allocator"
cd "$folder/workspace"
cp -R "$rattle/../antt" antt
cp -R "$rattle/compiler/antt-facade/src" facade/src
cp "$here/facade.toml" facade/Cargo.toml
cp "$here/Cargo.toml" "$here/lib.rs" "$rattle/bootstrap/image/allocator.rs" .
cp "$rattle/bootstrap/image/allocator/locks.rs" allocator
cp "$shims" antt.shims
cp antt/Cargo.lock antt/rust-toolchain.toml .

unset CARGO_ENCODED_RUSTFLAGS CARGO_TARGET_DIR RUSTC_WRAPPER
export RUSTFLAGS="-Clink-arg=-Wl,-install_name,@executable_path/libantt.dylib" MACOSX_DEPLOYMENT_TARGET=14.4 ZERO_AR_DATE=1
cargo build --release --target aarch64-apple-darwin --target-dir "$folder/target"
# The lock file may lose crates that only other parts of antt need, but gains none.
new=$(awk 'NR == FNR { known[$0]; next } /^(source|checksum) / && !($0 in known)' antt/Cargo.lock Cargo.lock)
[ -z "$new" ] || { echo "error: the library has crates that antt's lock file lacks: $new" >&2; exit 1; }
cp "$folder/target/aarch64-apple-darwin/release/libantt.dylib" "$folder/libantt.dylib"
shasum -a 256 "$folder/libantt.dylib"
