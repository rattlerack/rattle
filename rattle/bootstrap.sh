#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
# Builds the compiler, as build/rattle.
#
#   Stage 0 is antt, which Cargo builds.
#   Stage 1 is a slow compiler with no prover, which antt builds with the reference and a proved backend.
#   Stage 2 is the whole compiler, which stage 1 builds.
#   Stage 3 is a dev build of the same, which stage 2 builds. It is fast enough to run O3.
#   Stage 4 is the same at O3, which stage 3 builds. A checked-in profile guides it; nothing is measured.
#   Stage 5 is that again, which stage 4 builds. The two have to be equal, byte for byte.
#
# Given a compiler, as in `./bootstrap.sh build/rattle`, it has that build stage 1, which is much faster.
# That compiler is then trusted, and no stage has a theorem.
#
# A bootstrap can also run in two parts, on two machines. `./bootstrap.sh --first FOLDER` runs stages 0 and 1,
# and leaves their antt and compiler in FOLDER. `./bootstrap.sh --rest FOLDER` runs the other stages with those,
# from the same sources. The result is the same as in one.

set -euo pipefail

usage() { echo "usage: $0 [COMPILER | --first FOLDER | --rest FOLDER]" >&2; exit 2; }
part=all given=
case ${1:-} in
  --first | --rest)
    [ $# = 2 ] || usage
    part=${1#--}
    [ "$part" = rest ] || mkdir -p "$2"
    between=$(realpath "$2")
    ;;
  -*) usage ;;
  *)
    [ $# -le 1 ] || usage
    given=${1:+$(realpath "$1")}
    ;;
esac
cd "$(dirname "$0")"
source bootstrap/steps.sh
[ "$part" != rest ] || require_plain_files "$between"/{antt,bootstrap}

rm -rf build/stage{1..5}
[ "$given" ] || rm -f build/rattle
mkdir -p build/stage{1..5}

# antt trusts its cache, and two builds that share one overwrite each other's modules.
export ANTT_CACHE_DIR=$PWD/build/stage1/antt-cache

echo "Stage 0"
if [ "$part" = rest ]; then
  take_antt "$between/antt"
else
  # With a compiler given, antt has little to do, so it isn't worth optimizing fully.
  build_antt ${given:+--config profile.release.lto=false --config profile.release.codegen-units=16}
fi
generate_sources
bootstrap/mounts/generate.sh

echo "Stage 1"
if [ "$part" = rest ]; then
  install "$between/bootstrap" build/stage1/bootstrap
elif [ "$given" ]; then
  compile "$given" build/stage1 compiler/cli/bootstrap
  link "$given" build/stage1 bootstrap
else
  compile_with_antt build/stage1/bootstrap
fi

if [ "$part" = first ]; then
  install build/cargo/release/antt "$between/antt"
  install build/stage1/bootstrap "$between/bootstrap"
  echo "The first part is done. \`./bootstrap.sh --rest\` goes on from these."
  sha256sum "$between"/{antt,bootstrap}
  exit
fi

echo "Stage 2"
compile_with_prover build/stage1/bootstrap build/stage2
build_image
link build/stage1/bootstrap build/stage2 rattle --image $image

echo "Stage 3"
optimize build/stage2/rattle build/stage3
link build/stage2/rattle build/stage3 rattle --image $image

for stage in 4 5; do
  echo "Stage $stage"
  optimize build/stage$((stage - 1))/rattle build/stage$stage -O3 --profile compiler/cli/rattle/profile.txt
  link build/stage$((stage - 1))/rattle build/stage$stage rattle --image $image
done

diff --recursive --brief build/stage4 build/stage5
install build/stage5/rattle build/rattle
echo "Stages 4 and 5 are equal. The compiler is build/rattle, and no theorem covers it."
sha256sum build/rattle
