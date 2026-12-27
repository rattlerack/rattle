#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# gather.sh RUN PLATFORM FOLDER: puts what a run of the bootstrap workflow built for a platform into FOLDER, under the names of a
# release, and prints which runs it is from. Each job that made or tested one of the files has to have passed, on the sources
# that are checked out here. What Linux made may be of sources that differ in the files that only the jobs on a Mac read.
#
# A run that was started with `macos_from` has only what a Mac builds. The formatter is then from the run that it went on
# from, for which the same holds.
#
# For macOS, `from-earlier-runs/RUN` can name earlier runs that built on a Mac, whose sources differ from RUN's in files that
# don't change what they built. RUN itself then has to be of exactly the sources that are checked out, so the file does for
# no others. Its lines are:
#   run ID COMMIT JOB...   an earlier run, its commit, and which of the four jobs on a Mac count from it
#   differs PATH WHY...    a file that differs since that run. All that differ have to be there, and no others
#   says WORDS...          for the release's notes: why those runs' files are right for this commit
# Each of the runs has to have started from the compiler that RUN made for macOS, and to have built the same AnTT. The Mac's
# proof results count only if RUN and their own run also recorded the same bytes for Linux.

set -euo pipefail
[ $# = 3 ] || { echo "usage: $0 RUN PLATFORM FOLDER" >&2; exit 2; }
run=$1 platform=$2 folder=$3
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "error: $*" >&2; exit 1; }

check() { "$here/../bootstrap/same-sources.sh" "$@" >&2; }
# take RUN ARTIFACT
take() {
  [ ! -e "$work/$1/$2" ] || return 0
  mkdir -p "$work/$1"
  gh run download "$1" -R "$GITHUB_REPOSITORY" -n "$2" -D "$work/$1/$2"
}
# same ARTIFACT RUN OTHER: both runs have the same files, with the same bytes.
same() {
  take "$2" "$1"
  take "$3" "$1"
  diff -r "$work/$2/$1" "$work/$3/$1" >&2 || fail "$1 of run $3 isn't that of run $2"
}

# Each file that a Mac built is from RUN, unless this says otherwise.
take_earlier() {
  local word rest id= commit jobs path why said= all="antt-on-macos compiler-on-macos library-on-macos order-on-macos"
  while read -r word rest; do
    case $word in
      "" | "#"*) ;;
      run)
        read -r id commit jobs <<< "$rest"
        [[ $id =~ ^[0-9]+$ && $commit =~ ^[0-9a-f]{40}$ && -n $jobs ]] || fail "$earlier: a run needs its id, its commit and its jobs: $rest"
        [ ! -e "$work/$id" ] || fail "$earlier names run $id twice"
        mkdir "$work/$id"
        : > "$work/$id/paths"
        echo "$commit" > "$work/$id/commit"
        echo "$jobs" > "$work/$id/jobs"
        runs+=" $id"
        ;;
      differs)
        [ -n "$id" ] || fail "$earlier names a file before any run"
        read -r path why <<< "$rest"
        [ -n "$why" ] || fail "$earlier doesn't say why $path makes no difference"
        echo "$path" >> "$work/$id/paths"
        ;;
      says) said=$rest ;;
      *) fail "$earlier: unknown word $word" ;;
    esac
  done < "$earlier"
  [ -n "$said" ] || fail "$earlier has nothing for the release's notes"
  [ "$(for id in $runs; do cat "$work/$id/jobs"; done | xargs -n 1 | LC_ALL=C sort | xargs)" = "$all" ] ||
    fail "$earlier has to name each of these once: $all"

  check "$run" exactly compiler-for-macos formatter-for-macos library
  for id in $runs; do
    jobs=$(cat "$work/$id/jobs") commit=$(cat "$work/$id/commit")
    [ "$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$id" --jq '[.name, .head_sha] | join(" ")')" = "bootstrap $commit" ] ||
      fail "run $id isn't one of the bootstrap workflow at commit $commit"
    # Every one needs an AnTT of its own, so that there is one to compare.
    check "$id" "$work/$id/paths" compiler-for-macos antt-on-macos $jobs
    take "$id" macos-from
    [ "$(cat "$work/$id/macos-from/run")" = "$id" ] || fail "run $id went on from another run"
    same start-macos-arm64 "$run" "$id"
    for word in $jobs; do
      case $word in
        antt-on-macos) antt_run=$id ;;
        compiler-on-macos) compiler_run=$id ;;
        library-on-macos)
          checked_run=$id
          check "$id" "$work/$id/paths" library
          same checked "$run" "$id"
          ;;
      esac
    done
  done
  for id in $runs; do same antt-macos-arm64 "$antt_run" "$id"; done
  take "$compiler_run" rattle-macos-arm64
  cmp "$work/$compiler_run/rattle-macos-arm64/rattle" "$work/$run/start-macos-arm64/rattle" >&2 ||
    fail "the compiler of run $compiler_run isn't the one that run $run made for macOS"
}

first=$run antt_run=$run compiler_run=$run checked_run=$run runs=
earlier=$here/from-earlier-runs/$run
mkdir -p "$folder"
case $platform in
  linux-x86_64)
    compiler=built antt=built checked=checked
    # Of the last two, a bootstrap from nothing has the first, and one from a published compiler the second.
    check "$run" but-for-macos built library formatter "compare|same-programs"
    ;;
  macos-arm64)
    compiler=rattle-macos-arm64 antt=antt-macos-arm64 checked=checked-macos-arm64
    if [ -e "$earlier" ]; then
      take_earlier
    else
      check "$run" exactly antt-on-macos compiler-on-macos library-on-macos order-on-macos
      take "$run" macos-from
      first=$(cat "$work/$run/macos-from/run")
      check "$first" but-for-macos compiler-for-macos formatter-for-macos
    fi
    ;;
  *) echo "error: unknown platform $platform" >&2; exit 1 ;;
esac
take "$compiler_run" $compiler
take "$antt_run" $antt
take "$checked_run" $checked
take "$first" "formatter-$platform"

install -m 755 "$work/$compiler_run/$compiler/rattle" "$folder/rattle-$platform"
install -m 755 "$work/$antt_run/$antt/antt" "$folder/antt-$platform"
[ $platform != macos-arm64 ] || install -m 755 "$work/$antt_run/$antt/libantt.dylib" "$folder/libantt-$platform.dylib"
install -m 755 "$work/$first/formatter-$platform/rattle-format" "$folder/rattle-format-$platform"
install -m 644 "$work/$checked_run/$checked/checked.tar.gz" "$folder/checked-$platform.tar.gz"
if [ "$first" = "$run" ]; then echo "$run$runs"; else echo "$first $run"; fi
