#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# linux-arm64.sh ANTT [--check]: writes what arm64 Linux's files repeat of its table of calls: the table's rows, the
# signatures, `std::os::linux` and its proofs. With --check it changes nothing, and fails if one of them isn't current.
#
# Either way it fails unless the runtime for arm64 knows the same calls by the same numbers. Proofs check all that it
# writes, so it isn't trusted. Run bootstrap/mounts/generate.sh first. It works in a copy of the sources.
set -euo pipefail
[ $# = 1 ] || [ "$#$2" = 2--check ] || { echo "usage: $0 ANTT [--check]" >&2; exit 2; }
antt=$(realpath "$1") check=${2:-}
cd "$(dirname "$0")/.."
here=$PWD
source bootstrap/steps.sh

# The mounts lead to ../antt, so the copy lies in a folder that has that too.
place=$(mktemp -d "$here/build/linux-arm64.XXXXXX")
trap 'rm -rf "$place"' EXIT
mkdir -p "$place/rattle/build" "$place/bin"
ln -s "$here/../antt" "$place/antt"
ln -s "$antt" "$place/bin/antt"
tar -cf - --exclude=./build . | tar -C "$place/rattle" -xf -
cp -R build/call-table "$place/rattle/build/"
export PATH=$place/bin:$PATH
cd "$place/rattle"
lay_over linux-arm64 logic library

# generate.sh writes the list of x86-64's runtime too, from whatever table is there. So here that is arm64's list.
logic/linux/generate.sh
library/std/generate-linux.sh

calls() {
  grep -E '^ *\("\w+", [0-9]+, [0-9]+\),$' "$1" | sed 's/^ *//'
}
[ "$(calls compiler/backend/runtime/src/calls.rt | wc -l)" -gt 200 ] || { echo "error: can't read the runtime's list" >&2; exit 1; }
cmp <(calls compiler/backend/runtime/src/calls.rt) <(calls "$here/compiler/backend/arm64/linux/src/calls.rt") ||
  { echo "error: compiler/backend/arm64/linux/src/calls.rt isn't what the table for arm64 has" >&2; exit 1; }

stale=0
while read -r folder file; do
  written=$folder/$file kept=$here/$folder/linux-arm64/$file
  # Where arm64's is as x86-64's, it has no file of its own.
  [ -e "$kept" ] && current=$kept || current=$here/$folder/$file
  cmp -s "$written" "$current" && continue
  if [ -n "$check" ]; then
    echo "error: $folder/linux-arm64/$file isn't current" >&2
    stale=1
  else
    mkdir -p "$(dirname "$kept")"
    cp "$written" "$kept"
    echo "wrote $folder/linux-arm64/$file"
  fi
done << 'END'
logic/linux/calls src/Rows.antt
logic/linux/signatures src/Commands.antt
logic/linux/signatures src/Shapes.antt
library/std src/os/linux.rt
library/std proofs/System/Linux/Wrappers.antt
library/std proofs/Lib.antt
END
exit $stale
