#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# linux-arm64-compiler.sh START FOLDER: on Linux on arm64, makes the compiler for it. START is what
# .github/bootstrap/for-linux-arm64.sh made of these same sources on x86-64, with an `antt` that runs here.
#
# The image of AnTT is built here, and START's objects are joined to it. That compiler then builds itself in one folder below
# FOLDER, and the one that comes of it builds itself in another, each with the optimizer that was built beside it. All three
# have to be the same bytes, and so do all the files that the two builds make. It leaves `rattle` and `macos_optimizer` in
# FOLDER/built. No theorem covers the compiler.
set -euo pipefail
[ $# = 2 ] || { echo "usage: $0 START FOLDER" >&2; exit 2; }
[ "$(uname -sm)" = "Linux aarch64" ] || { echo "error: this is for Linux on arm64" >&2; exit 1; }
start=$(realpath "$1") sources=$(realpath "$(dirname "$0")/../..")
mkdir -p "$2"
folder=$(realpath "$2")
mkdir "$folder"/{built,digests}

# lay_out PLACE: copies the sources there as arm64's.
lay_out() {
  mkdir -p "$1/rattle"
  cp -R "$sources"/{antt,x86-model} "$1"
  tar -C "$sources/rattle" --exclude=./build -cf - . | tar -C "$1/rattle" -xf -
  cd "$1/rattle"
  source bootstrap/steps.sh
  mkdir -p build/stage2
  take_antt "$start/antt"
  lay_out_for_arm64
}

# image_of STAGE: the image takes what its shims and its imports say, which are the same each time.
image_of() {
  cmp "$1/antt.shims" "$start/antt.shims"
  cmp "$1/rattle.imports" "$start/rattle.imports"
  [ "$1" = build/stage2 ] || cp "$1"/{antt.shims,rattle.imports} build/stage2
  build_image
}

digests() {
  (cd "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum)
}

# build_in PLACE COMPILER OPTIMIZER NAME
build_in() (
  lay_out "$1"
  export OPTIMIZER=$3
  mkdir -p build/optimizer
  optimize_program "$2" build/stage2 compiler/cli/rattle
  source_step "$2" build/stage2 compiler/antt shims
  step "$2" build/stage2 rattle imports build/stage2/*.object
  image_of build/stage2
  link "$2" build/stage2 rattle --image $image
  write_arm64
  optimize_program "$2" build/optimizer tools/macos-optimizer:macos_optimizer
  link "$2" build/optimizer macos_optimizer
  { digests build/stage2; digests build/optimizer; } > "$folder/digests/$4"
  install build/stage2/rattle "$folder/built/rattle.$4"
  install build/optimizer/macos_optimizer "$folder/built/macos_optimizer.$4"
  cd "$folder"
  rm -rf "$1"
)

echo "The first compiler, from START's objects: $(date)"
(
  lay_out "$folder/image"
  cp "$start"/{antt.shims,rattle.imports} "$start"/objects/*.object build/stage2
  image_of build/stage2
  link "$start/bootstrap" build/stage2 rattle --image $image
  install build/stage2/rattle "$folder/built/rattle.0"
  cd "$folder"
  rm -rf image
)
echo "It builds itself: $(date)"
build_in "$folder/first" "$folder/built/rattle.0" "$start/macos_optimizer" 1
echo "And that one, elsewhere: $(date)"
build_in "$folder/another place/second" "$folder/built/rattle.1" "$folder/built/macos_optimizer.1" 2

cd "$folder"
diff digests/1 digests/2
cmp built/rattle.0 built/rattle.1
cmp "$start/macos_optimizer" built/macos_optimizer.1
for file in built/rattle.1 built/macos_optimizer.1; do
  for path in "$folder" "$HOME"; do
    ! grep -qF -- "$path" "$file" || { echo "error: $file holds the path $path" >&2; exit 1; }
  done
done
mv built/rattle.1 built/rattle
mv built/macos_optimizer.1 built/macos_optimizer
rm built/*.[02]
echo "All three compilers are the same bytes: $(date)"
(cd built && sha256sum -- *)
