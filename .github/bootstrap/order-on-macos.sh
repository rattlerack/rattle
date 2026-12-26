#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# order-on-macos.sh START WORK: on a Mac with Apple silicon, builds the programs of rattle/tests/macos/order with START's
# compiler, in a copy of the sources in WORK, and runs them. Their README says what they show, and what they don't.
#
# START has `rattle`, `antt` and `libantt.dylib`.

set -euo pipefail
[ $# = 2 ] || { echo "usage: $0 START WORK" >&2; exit 2; }
start=$(realpath "$1")
sources=$(cd "$(dirname "$0")/../../rattle" && pwd)
mkdir "$2"
work=$(realpath "$2")
tar -C "$sources" --exclude=./build -cf - . | tar -C "$work" -xf -
cd "$work"
source bootstrap/steps.sh
lay_over macos library
mkdir -p build/{start,std}
install "$start"/{rattle,antt,libantt.dylib} build/start
compile build/start/rattle build/std library/std
for name in passing tables; do
  cp -R build/std "build/$name"
  source_step build/start/rattle "build/$name" "tests/macos/order/$name" object
  link build/start/rattle "build/$name" $name
done

for _ in 1 2 3; do build/passing/passing 200000; done
for run in $(seq 300); do
  build/tables/tables > said 2>&1 || { cat said; echo "error: tables failed in run $run" >&2; exit 1; }
done
echo "tables: 300 runs, and none failed"
