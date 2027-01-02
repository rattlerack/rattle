#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# build.sh RATTLE ANTT OUT: on Linux on x86-64, has RATTLE build this compiler without its prover, and that one build the
# test programs that need only the library, for x86-64 and for arm64, in OUT/TARGET. OUT/said has what the first ones say here.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
rattle=$(realpath "$1") antt=$(realpath "$2")
mkdir -p "$3"
export here out=$(realpath "$3")
cd "$here/../../../rattle"
install -D "$antt" build/cargo/release/antt
source bootstrap/steps.sh
export ANTT_CACHE_DIR=$PWD/build/antt-cache library=core,os,access,heap,global,alloc,std
generate_sources
mkdir -p build/stage1
compile "$rattle" build/stage1 compiler/cli/bootstrap > /dev/null
link "$rattle" build/stage1 bootstrap
export compiler=$PWD/build/stage1/bootstrap

# declared ROOT KEY: the strings or the number that the program's rule has for this, if its BUILD.bazel has just one program.
declared() {
  python3 -I - "${1%/src/main.r?}/BUILD.bazel" "$2" << 'END'
import os, re, sys
path, key = sys.argv[1:]
text = open(path).read() if os.path.exists(path) else ""
if len(re.findall(r"^program_test\(", text, re.M)) == 1:
    found = re.search(rf"\b{key} = (\[[^\]]*\]|\d+)", text)
    if found: print("\n".join(re.findall(r'"([^"]*)"|(\d+)', found[1]) and [a or b for a, b in re.findall(r'"([^"]*)"|(\d+)', found[1])]))
END
}
export -f declared

# build_program ROOT NAME
build_program() {
  local crate options work table
  table=$(declared "$1" table_space)
  declared "$1" ulimits > "$out/limits/${2##*/}"
  work=$(mktemp -d)
  options=(--target "$TARGET" --library-crates $library --crate-name program)
  for crate in ${library//,/ }; do ln -s "$place/build/$TARGET/$crate".* "$work"; done
  if "$compiler" object --threads 1 --baseline "${options[@]}" --output "$work/program.object" \
      --interface "$work/core.interface" --codegen-interface "$work/core.codegen-interface" \
      --interface "$work/std.interface" --codegen-interface "$work/std.codegen-interface" "$1" > "$work/log" 2>&1 &&
    "$compiler" link --threads 1 --unproved ${table:+--table-space $table} "${options[@]}" --output "$work/linked" "$work"/*.object >> "$work/log" 2>&1
  then install "$work/linked" "$out/$TARGET/$2"
  else { echo "refused: $2"; head -n 3 "$work/log"; } >> "$out/$TARGET.refused"
  fi
  rm -rf "$work"
}
export -f build_program

mkdir "$out/limits"
# arm64 has its own library and tests.
mkdir laid
tar --exclude=./build --exclude=./laid -cf - . | tar -C laid -xf -
(cd laid && lay_over linux-arm64 library logic)

export place=$PWD
for TARGET in x86_64-linux aarch64-linux; do
  export TARGET
  # A panic's message has the path of its source, so each is built from the folder that it is in.
  [ $TARGET = x86_64-linux ] || cd laid
  mkdir -p "$place/build/$TARGET" "$out/$TARGET"
  compile "$compiler" "$place/build/$TARGET" library/std > /dev/null
  {
    printf '%s\0' "$here/maps.rt" maps tests/linux-arm64/places/src/main.rt places
    for root in $(find tests/{library,first_programs,language,dialect,panic} library/std/tests -name 'main.r[ts]' -not -path '*/linux-arm64/*' | sort); do
      name=${root#tests/}
      printf '%s\0' "$root" "$(tr / _ <<< "${name%/src/main.r?}")"
    done
  } | xargs -0 -P "$(nproc)" -n 2 bash -c 'build_program "$@"' -
  echo "$TARGET: $(ls "$out/$TARGET" | wc -l) programs, $(grep -c '^refused' "$out/$TARGET.refused") refused"
done
diff <(ls "$out/x86_64-linux") <(ls "$out/aarch64-linux")
"$here/say.sh" "$out/x86_64-linux" "$out/limits" "$out/said"
rm -r "$out/x86_64-linux"
mkdir "$out/own"
TARGET=aarch64-linux build_program tests/linux-arm64/files/src/main.rt ../own/files
tests/linux-arm64/joined/build.sh "$compiler" "$place/build/aarch64-linux" "$(rustc --print sysroot)" "$out/own/joined"
ls -l "$out/own"
