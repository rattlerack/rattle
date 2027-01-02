#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# same-programs.sh OLD NEW BASE WORK: fails unless two compilers write the same programs, byte for byte.
#
# OLD is a compiler, and BASE a checkout of the sources that it was bootstrapped from. NEW is the compiler to
# compare with it. It runs in a checkout of NEW's sources, and WORK is an empty folder.
#
# First each compiles the compiler in BASE, at three levels. At O3, as the bootstrap's last stage does, that
# has to give OLD itself. Then each compiles the test programs that need only the standard library, at five, and for
# macOS at the one that it has there. Only executables are compared, since every other file holds its compiler's hash.

set -euo pipefail
shopt -s inherit_errexit
[ $# = 4 ] || { echo "usage: $0 OLD NEW BASE WORK" >&2; exit 2; }
old=$(realpath "$1") new=$(realpath "$2") base=$(realpath "$3") work=$(realpath "$4")
tree=$(cd "$(dirname "$0")/../.." && pwd)
[ -z "$(ls -A "$work")" ] || { echo "error: $work is not empty" >&2; exit 2; }
declare -A compiler=([old]=$old [new]=$new)

echo "The compiler, from the sources of the old one"
(
  cd "$base/rattle"
  source bootstrap/steps.sh
  rm -rf build/stage{1..5} build/{old,new}-*
  mkdir -p build/stage{1,2}
  export ANTT_CACHE_DIR=$PWD/build/stage1/antt-cache
  build_antt --config profile.release.lto=false --config profile.release.codegen-units=16
  generate_sources
  compile_with_prover "$old" build/stage2
  build_image
  for name in old new; do
    mkdir -p build/$name-{o3,dev,baseline}
    optimize "${compiler[$name]}" build/$name-o3 -O3 --profile compiler/cli/rattle/profile.txt
    optimize "${compiler[$name]}" build/$name-dev
    compile "${compiler[$name]}" build/$name-baseline compiler/cli/rattle
    for level in o3 dev baseline; do
      link "${compiler[$name]}" build/$name-$level rattle --image $image
      rm build/$name-$level/*.*
    done
  done
  sha256sum "$old" build/{old,new}-*/rattle
  cmp "$old" build/old-o3/rattle
  for level in o3 dev baseline; do cmp build/{old,new}-$level/rattle || touch "$work/differs"; done
)

echo "The test programs"
cd "$tree/rattle"
source bootstrap/steps.sh
library=core,os,access,heap,global,alloc,std

# build_library COMPILER FOLDER: the files of each crate of the library that `rattle build` looks for beside its interface.
# For a $TARGET, only those of its one level.
build_library() {
  local crate name dependency options below
  for crate in $(crates library/std); do
    name=$(name "$crate") options=(${TARGET:+--target "$TARGET"} --library-crates $library --crate-name "$(name "$crate")") below=()
    for dependency in $(dependencies "$crate"); do
      dependency=$2/$(name "$dependency")
      options+=(--interface "$dependency.rti" --codegen-interface "$dependency.rtc")
    done
    "$1" interface "${options[@]}" --codegen-output "$2/$name.rtc" --output "$2/$name.rti" "$(root "$crate")"
    "$1" bodies "${options[@]}" --export-output "$2/$name.rtg" --output "$2/$name.rtb" "$(root "$crate")"
    "$1" object --baseline "${options[@]}" --output "$2/$name.rto" "$(root "$crate")"
    [ -z "${TARGET:-}" ] || continue
    for dependency in $(crates "$crate"); do
      [ "$dependency" = "$crate" ] || below+=("$2/$(name "$dependency").rtb")
    done
    "$1" object -O3 --library-crates $library --crate-name "$name" --output "$2/$name.rts" "$2/$name.rtb" "${below[@]}"
  done
}

# build_program NAME LEVEL ROOT
build_program() {
  local crate crates=() program
  # A name that ends in .rt or .rs would be refused as an output.
  program=$(tr /. __ <<< "${3#tests/}")$(tr -d ' ' <<< "${2:---dev}")
  for crate in ${library//,/ }; do crates+=("$crate=$work/$1/$crate.rti"); done
  "$work/$1.rattle" build --unproved $2 ${TARGET:+--target "$TARGET"} --threads 1 --library-crates $library --crate-name program \
    --output "$work/$1/programs/$program" "${crates[@]}" "program=$3,core,std" \
    > "$work/$1/programs/$program.log" 2>&1 || rm -f "$work/$1/programs/$program"
}
export -f build_program
export work library

# build_programs LEVEL...: with both compilers, in $work/old and $work/new.
build_programs() {
  local name root level
  for name in old new; do
    mkdir -p "$work/$name/programs"
    install "${compiler[$name]}" "$work/$name.rattle"
    build_library "${compiler[$name]}" "$work/$name"
    for root in $(find tests/{library,first_programs,language,dialect,panic} -name 'main.r[ts]' | sort); do
      for level; do printf '%s\0' $name "$level" "$root"; done
    done | xargs -0 -P "$(nproc)" -n 3 bash -c 'build_program "$@"' -
  done
}

# compare_programs LEAST LEVEL... A program that needs more than the library is refused by both. The least counts keep a
# mistake in this script from passing as programs that are all refused.
compare_programs() {
  local least=$1 level suffix same all file
  shift
  for level; do
    suffix=$(tr -d ' ' <<< "${level:---dev}") same=0 all=0
    while read -r file; do
      all=$((all + 1))
      if cmp "$work"/{old,new}/programs/"$file"; then same=$((same + 1)); else status=1; fi
    done < <(cd "$work" && find {old,new}/programs -type f -name "*main_r[ts]$suffix" -printf '%f\n' | sort -u)
    echo "${TARGET:-x86_64-linux} $suffix: $same of $all test programs are the same"
    [ $same -ge "$least" ] || { echo "error: at least $least were expected" >&2; status=1; }
  done
}

status=0
[ ! -e "$work/differs" ] || status=1
levels=(--baseline "" "--fuel 0" -O3 "-O3 --whole-program")
build_programs "${levels[@]}"
compare_programs 270 "${levels[@]}"

echo "The test programs for macOS"
# In a copy of the sources, with macOS's library in the place of Linux's.
rm -rf "$tree/for-macos-programs"
mkdir "$tree/for-macos-programs"
tar -C "$tree/rattle" --exclude=./build -cf - . | tar -C "$tree/for-macos-programs" -xf -
cd "$tree/for-macos-programs"
lay_over macos library
export TARGET=aarch64-macos work=$work/macos
mkdir "$work"
build_programs --baseline
compare_programs 200 --baseline
exit $status
