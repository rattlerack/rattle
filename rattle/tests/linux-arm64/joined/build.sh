#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# build.sh COMPILER LIBRARY RUST OUTPUT: joins the program to C, as a static file that Linux loads at a random address.
# COMPILER makes programs for arm64, LIBRARY has its library for that, and RUST is a folder of Rust's toolchain with the
# target aarch64-unknown-linux-musl, whose C library and linker this takes. It needs Clang.
#
# Rust's part of that C library names a function for unwinding, which nothing here calls.
#
# The program ends with 7 after C's last words, and any other status is a failure.
set -euo pipefail
[ $# = 4 ] || { echo "usage: $0 COMPILER LIBRARY RUST OUTPUT" >&2; exit 2; }
compiler=$(realpath "$1") library=$(realpath "$2") rust=$(realpath "$3") here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

common=(--target aarch64-linux --library-crates core,os,access,heap,global,alloc,std --crate-name joined)
for crate in core os access heap global alloc std; do ln -s "$library/$crate.object" "$work"; done
read_by() { printf -- "--interface $library/%s.interface --codegen-interface $library/%s.codegen-interface " "$1" "$1"; }
"$compiler" object --baseline "${common[@]}" --output "$work/joined.object" $(read_by core) $(read_by std) "$here/src/main.rt"
"$compiler" imports "${common[@]}" --output "$work/imports.o" "$work"/*.object

clang --target=aarch64-linux-musl -nostdinc -isystem "$(clang -print-resource-dir)/include" -O1 -fPIC -ffreestanding -fno-stack-protector -c -o "$work/values.o" "$here/values.c"
musl=$rust/lib/rustlib/aarch64-unknown-linux-musl/lib/self-contained
linker=$(find "$rust/lib/rustlib" -name rust-lld -type f | head -n 1)
builtins=$(find "$musl/.." -maxdepth 1 -name 'libcompiler_builtins-*.rlib' | head -n 1)
"$linker" -flavor gnu -static -pie --no-dynamic-linker -z text -z max-page-size=65536 --defsym=rust_eh_personality=abort -o "$work/image" "$musl"/{rcrt1.o,crti.o,crtbeginS.o} \
  "$work/imports.o" "$work/values.o" "$musl/libc.a" "$builtins" "$musl"/{crtendS.o,crtn.o}
"$compiler" link --unproved "${common[@]}" --image "$work/image" --output "$4" "$work"/*.object
chmod +x "$4"
