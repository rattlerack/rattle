#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# A step runs on no more threads than there are processors for it, and no other word of its command changes. Its results have
# one key on every machine.
set -euo pipefail

scripts=$(cd bazel && pwd)
cd "$TEST_TMPDIR"
mkdir tools without
for folder in /usr/local/bin /usr/bin /bin; do
  [ ! -d "$folder" ] || ln -sf "$folder"/* without
done
rm -f without/nproc without/getconf

# has PROCESSORS: from now on there are so many, by nproc or, on macOS, by getconf.
has() {
  rm -f tools/*
  if [ "$by" = nproc ]; then
    printf '#!/bin/sh\necho %s\n' "$1" > tools/nproc
  else
    printf '#!/bin/sh\n[ "$*" = _NPROCESSORS_ONLN ] && echo %s\n' "$1" > tools/getconf
  fi
  chmod +x tools/*
}

# gives WANTED WORD..: the command gets these words, one to a line.
gives() {
  bash "$scripts/fit_threads.sh" printf '%s\n' "${@:2}" > said
  diff - said <<< "$1"
}

export PATH=$PWD/tools:$PWD/without
for by in nproc getconf; do
  has 4
  gives $'--threads\n4' --threads 12
  gives $'--threads\n4' --threads 4
  gives $'--threads\n1' --threads 1
  gives $'theorem\n--output\na b\n\n--threads\n4\n--fuel\n12\n*' theorem --output 'a b' '' --threads 12 --fuel 12 '*'
  gives $'--threads\nmany' --threads many
  gives $'12\n--threads' 12 --threads
  has 1
  gives $'--threads\n1' --threads 12
done

# The step fails as its command does.
if bash "$scripts/fit_threads.sh" sh -c 'exit 3' --threads 12; then exit 1; else [ $? = 3 ]; fi

# On each machine the step packs its results under the same key, and says here how many threads it had.
mkdir bin
echo compiler > rattle
echo rattle > compiler
echo source > lib.rt
echo lib.rt > inputs
echo bin/out > outputs
: > sums
step='exec bash "$FIT" sh -c '\''echo "$2" >> had; echo result > bin/out'\'' sh "$@"'
for processors in 1 12; do
  has $processors
  FIT=$scripts/fit_threads.sh bash "$scripts/checked.sh" record bin "" compiler inputs sums outputs "" "$step" "packed-$processors" --threads 12
done
diff - had <<< $'1\n12'
[ "$(ls packed-1)" = "$(ls packed-12)" ]
cmp packed-1/*.tar packed-12/*.tar
