#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# run.sh small | antt SHIMS FOLDER: on Linux on arm64, builds a static image, joins the program to it, and runs that.
# With `antt`, the image is the one of ../../../rattle/bootstrap/steps.sh, and SHIMS its antt.shims.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
part=$1
mkdir -p "${!#}"
out=$(realpath "${!#}")

(cd "$here/../../../antt" && rustc -O --edition 2024 -o "$out/join" "$here/join.rs")
functions='exit puts atexit pthread_create pthread_join pthread_key_create pthread_setspecific pthread_getspecific
  mprotect pthread_detach pthread_self'

cd "$here/../../../rattle"
source bootstrap/steps.sh
case $part in
  small)
    printf '%s\n' $functions count_calls > "$out/names"
    "$out/join" imports "$out/names" "$here/small/rattle.imports"
    # antt's folder chooses the toolchain.
    env -C ../antt cargo rustc --release --target $rust_target --target-dir "$out/target" \
      --manifest-path "$here/small/Cargo.toml" --bin image -- -Lnative=. -Clink-arg=--build-id=sha1
    image=$out/target/$rust_target/release/image
    defines=
    ;;
  antt)
    { printf '%s\n' $functions; sed -n 's/^unsafe extern "C" fn \([a-z_A-Z0-9]*\)(.*/\1/p' "$2"; } > "$out/names"
    lay_out_antt
    cargo_for_antt fetch
    require_same_crates build/cargo/antt-lock/Cargo.lock
    mkdir -p build/stage2
    install -m 644 "$2" build/stage2/antt.shims
    "$out/join" imports "$out/names" build/stage2/rattle.imports
    build_image
    defines=-DANTT
    ;;
  *) echo "usage: $0 small FOLDER | antt SHIMS FOLDER" >&2; exit 2 ;;
esac

wc -l "$out/names"
readelf -hlSW "$image" > "$out/image.txt"
readelf -d "$image" >> "$out/image.txt"
gcc $defines -O2 -Wall -Werror -ffreestanding -fno-stack-protector -fPIC -nostdlib -pie -Wl,--no-dynamic-linker,-e,start \
  -Wl,-z,max-page-size=65536,-z,norelro -o "$out/program" "$here/program.c"
readelf -rW "$out/program" | tee "$out/relocations.txt"
grep -q 'There are no relocations' "$out/relocations.txt"
"$out/join" join "$image" "$out/program" "$out/joined"
chmod +x "$out/joined"
readelf -hlW "$out/joined" > "$out/joined.txt"

for count in 1 2 3; do
  rm -rf "$out/cache"
  timeout 300 "$out/joined" "$out/cache" | tee "$out/said.txt"
  grep '^address ' "$out/said.txt" >> "$out/addresses.txt"
  [ "$(tail -n 1 "$out/said.txt")" = PASSED ]
done
[ "$(sort -u "$out/addresses.txt" | wc -l)" = 3 ] || { echo "error: the starts had the same address" >&2; exit 1; }
ls -l "$image" "$out/joined"
