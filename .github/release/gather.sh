#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# gather.sh RUN PLATFORM FOLDER: puts what a run of the bootstrap workflow built for a platform into FOLDER, under the names of a
# release, and prints which runs it is from. Each job that made or tested one of the files has to have passed, on the sources
# that are checked out here. What Linux made may be of sources that differ in the files that only the jobs on a Mac read.
#
# A run that was started with `macos_from` has only what a Mac builds. The formatter is then from the run that it went on
# from, for which the same holds.

set -euo pipefail
[ $# = 3 ] || { echo "usage: $0 RUN PLATFORM FOLDER" >&2; exit 2; }
run=$1 platform=$2 folder=$3
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

check() { "$here/../bootstrap/same-sources.sh" "$@" >&2; }
# take RUN ARTIFACT
take() { gh run download "$1" -R "$GITHUB_REPOSITORY" -n "$2" -D "$work/$2"; }

first=$run
mkdir -p "$folder"
case $platform in
  linux-x86_64)
    compiler=built antt=built checked=checked
    # Of the last two, a bootstrap from nothing has the first, and one from a published compiler the second.
    check "$run" but-for-macos built library formatter "compare|same-programs"
    ;;
  macos-arm64)
    compiler=rattle-macos-arm64 antt=antt-macos-arm64 checked=checked-macos-arm64
    check "$run" exactly antt-on-macos compiler-on-macos library-on-macos order-on-macos
    take "$run" macos-from
    first=$(cat "$work/macos-from/run")
    check "$first" but-for-macos compiler-for-macos formatter-for-macos
    ;;
  *) echo "error: unknown platform $platform" >&2; exit 1 ;;
esac
take "$run" $compiler
[ $antt = $compiler ] || take "$run" $antt
take "$run" $checked
take "$first" "formatter-$platform"

install -m 755 "$work/$compiler/rattle" "$folder/rattle-$platform"
install -m 755 "$work/$antt/antt" "$folder/antt-$platform"
[ $platform != macos-arm64 ] || install -m 755 "$work/$antt/libantt.dylib" "$folder/libantt-$platform.dylib"
install -m 755 "$work/formatter-$platform/rattle-format" "$folder/rattle-format-$platform"
install -m 644 "$work/$checked/checked.tar.gz" "$folder/checked-$platform.tar.gz"
if [ "$first" = "$run" ]; then echo "$run"; else echo "$first $run"; fi
