#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.

# macos.sh compiler START FOLDER: on a Mac with Apple silicon, START's compiler builds the compiler in one folder below
# FOLDER, and that one builds it again in another, each with the optimizer that was built beside it. It fails unless every
# file has the same bytes in both.
# macos.sh antt START FOLDER: the same for antt and its library, which takes far longer.
# macos.sh checked START FOLDER: Bazel checks the logic and the library with START's compiler, and the results are packed
# as checked.tar.gz. They are for exactly that compiler and libantt.dylib, so START is the `built` of the two parts above.
# Bazel has to be on the PATH, in the version that .bazelversion names.
#
# Each leaves its result in FOLDER/built, and one FOLDER can serve them all. It can be stopped at any time, and started
# again it goes on after the last step that ended, and Bazel after the last of its own. Of the first folder it keeps only the digests and the result, so the two never lie there at once.
#
# For the first two, START has `rattle`, `macos_optimizer` (tools/macos-optimizer) and `antt.shims`, which a compiler for Linux
# made for macOS from these same sources, and any `antt` and `libantt.dylib` for that compiler to run with. Building AnTT
# doesn't read the optimizer. JOBS is how many jobs run at once. With STEPS, the script
# ends after that many steps, so that something else can use the machine before it goes on.
#
# If a cache of compiled crates stands behind this machine's cargo, turn it off. The second folder would take its crates
# from the first one's build, and the comparison would show nothing.

set -euo pipefail
usage() { echo "usage: $0 compiler | antt | checked START FOLDER" >&2; exit 2; }
[ $# = 3 ] || usage
# In MiB, what one folder takes at the most.
case $1 in
  compiler) needs=2000 ;;
  antt) needs=5000 ;;
  checked) needs=16000 ;;
  *) usage ;;
esac
part=$1
[ "$(uname -sm)" = "Darwin arm64" ] || { echo "error: this is for a Mac with Apple silicon" >&2; exit 1; }
start=$(realpath "$2")
for file in rattle antt antt.shims libantt.dylib; do
  [ "$part $file" != "checked antt.shims" ] || continue
  [ -f "$start/$file" ] || { echo "error: $start has no $file" >&2; exit 1; }
done
[ $part != compiler ] || [ -f "$start/macos_optimizer" ] || { echo "error: $start has no macos_optimizer" >&2; exit 1; }
sources=$(realpath "$(dirname "$0")/../..")
mkdir -p "$3"
folder=$(realpath "$3")
mkdir -p "$folder"/{built,done,digests}

room=$(df -m "$folder" | awk 'END { print $4 }')
echo "This needs up to $needs MiB. The disk has $room MiB free, and 10240 of those have to stay free."
# What an earlier start wrote is part of what it needs.
used=$(du -sm "$folder" | cut -f 1)
[ $((room + used)) -ge $((needs + 10240)) ] || { echo "error: too little is free" >&2; exit 1; }

# Whatever FOLDER was started with has to stay the same until the end.
commit=$(cd "$sources" && find antt rattle x86-model -type f -not -path 'rattle/build/*' -print0 | LC_ALL=C sort -z |
  xargs -0 sha256sum | sha256sum)
[ -e "$folder/sources" ] || echo "$commit" > "$folder/sources"
[ "$(cat "$folder/sources")" = "$commit" ] || { echo "error: $folder was started with other sources" >&2; exit 1; }

# once NAME COMMAND...: runs a step, unless it ended in an earlier run.
once() {
  local name=$1
  shift
  if [ -e "$folder/done/$name" ]; then echo "$name: done before"; return; fi
  if [ "${STEPS:-}" = 0 ]; then echo "Next is $name. Start this again to go on."; exit; fi
  [ -z "${STEPS:-}" ] || STEPS=$((STEPS - 1))
  echo "$name: started $(date)"
  "$@"
  touch "$folder/done/$name"
  echo "$name: ended $(date)"
}

# lay_out PLACE: copies the sources there, with macOS's own files in their places.
lay_out() {
  local file
  rm -rf "$1"
  mkdir -p "$1/rattle"
  # As clones, which take no room of their own.
  cp -Rc "$sources"/{antt,x86-model} "$1"
  # The two hidden files are Bazel's settings and its version.
  for file in "$sources"/rattle/{.bazelrc,.bazelversion,*}; do
    [ "${file##*/}" = build ] || cp -Rc "$file" "$1/rattle"
  done
  cd "$1/rattle"
  source bootstrap/steps.sh
  lay_over macos bazel compiler library logic
  name_target aarch64-macos compiler tools/macos-optimizer
}

# digests FOLDER: of each file below it.
digests() {
  (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum)
}

# compiler_in PLACE COMPILER OPTIMIZER NAME
compiler_in() (
  lay_out "$1"
  mkdir -p build/start build/stage build/optimizer build/cargo/release
  install "$start/antt" build/cargo/release/antt
  install "$2" build/start/rattle
  install "$3" build/start/macos_optimizer
  install "$start/libantt.dylib" build/start
  generate_sources
  export OPTIMIZER=$PWD/build/start/macos_optimizer
  optimize_program build/start/rattle build/stage compiler/cli/rattle
  source_step build/start/rattle build/stage compiler/antt shims
  cmp build/stage/antt.shims "$start/antt.shims"
  # Of the library, the link reads only the path in its header.
  link build/start/rattle build/stage rattle --image "$start/libantt.dylib"
  write_arm64
  optimize_program build/start/rattle build/optimizer tools/macos-optimizer:macos_optimizer
  link build/start/rattle build/optimizer macos_optimizer
  { digests build/stage; digests build/optimizer; } > "$folder/digests/$4"
  install build/stage/rattle "$folder/built/rattle.$4"
  install build/optimizer/macos_optimizer "$folder/built/macos_optimizer.$4"
  cd "$folder"
  rm -rf "$1"
)

# antt_in PLACE NAME. Cargo keeps its own files elsewhere, and `cargo clean` takes them away.
antt_in() (
  if [ ! -e "$1/laid" ]; then
    lay_out "$1"
    touch "$1/laid"
  fi
  cd "$1/rattle"
  source bootstrap/steps.sh
  mkdir -p build/cargo/release
  build_antt
  build_library "$start/antt.shims"
  mkdir -p "$folder/built/antt.$2"
  install build/cargo/release/{antt,libantt.dylib} "$folder/built/antt.$2"
  digests "$folder/built/antt.$2" > "$folder/digests/antt.$2"
  (cd build/cargo/antt && cargo clean)
  (cd build/cargo/image && cargo clean)
  cd "$folder"
  rm -rf "$1"
)

# checked_in PLACE: Bazel keeps all of its files below FOLDER too.
checked_in() (
  if [ ! -e "$1/laid" ]; then
    lay_out "$1"
    mkdir -p build
    install "$start"/{rattle,antt,libantt.dylib} build
    {
      echo "startup --output_user_root=\"$folder/bazel\""
      echo 'build --@rattle//bazel:antt=@rattle//:prebuilt_antt'
      [ -z "${JOBS:-}" ] || echo "build --jobs=$JOBS --local_resources=cpu=$JOBS"
    } > user.bazelrc
    touch "$1/laid"
  fi
  cd "$1/rattle"
  [ ! -e "$1/started" ] || export GO_ON=yes
  touch "$1/started"
  bootstrap/pack-checked.sh
  install -m 644 build/checked.tar.gz "$folder/built/checked.tar.gz"
  bazel clean --expunge
  cd "$folder"
  chmod -R u+w bazel
  rm -rf "$1" bazel
)

# has_no_path FILE...: fails if one holds a path of this machine's.
has_no_path() {
  local file path
  for file; do
    for path in "$folder" "$HOME"; do
      if grep -qF -- "$path" "$file"; then echo "error: $file holds the path $path" >&2; exit 1; fi
    done
  done
}

first=$folder/first second="$folder/another place/second"
cd "$folder"
case $part in
  compiler)
    once compiler-1 compiler_in "$first" "$start/rattle" "$start/macos_optimizer" 1
    once compiler-2 compiler_in "$second" "$folder"/built/{rattle,macos_optimizer}.1 2
    diff digests/1 digests/2
    has_no_path built/{rattle,macos_optimizer}.1
    cp built/rattle.1 built/rattle
    cp built/macos_optimizer.1 built/macos_optimizer
    ;;
  antt)
    once antt-1 antt_in "$first" 1
    once antt-2 antt_in "$second" 2
    diff digests/antt.1 digests/antt.2
    has_no_path built/antt.1/*
    cp built/antt.1/* built
    ;;
  checked)
    once checked checked_in "$folder/checking"
    ;;
esac
[ "$part" = checked ] || echo "Both folders gave the same bytes, which are in $folder/built."
(cd built && find . -maxdepth 1 -type f ! -name 'rattle.*' ! -name 'macos_optimizer.*' | LC_ALL=C sort | xargs sha256sum)
