#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# say.sh PROGRAMS LIMITS OUT: runs each program under the limits that its own test has, and writes what it says and how it ends.
set -euo pipefail
programs=$(realpath "$1")
mkdir -p "$3"
export out=$(realpath "$3") limits=$(realpath "$2")
# A signal's text would name the script's line.
one() {
  local name=${1##*/} status=0 work
  work=$(mktemp -d)
  (
    cd "$work"
    ulimit -s 8192
    while read -r limit; do ulimit $limit || exit 99; done < "$limits/$name"
    exec timeout 50 "$1" < /dev/null
  ) > "$out/$name.out" 2> "$out/$name.err" || status=$?
  echo "$status" > "$out/$name.status"
  rm -rf "$work"
}
export -f one
find "$programs" -type f -print0 | sort -z | xargs -0 -P "$(nproc)" -n 1 bash -c 'one "$1" 2> /dev/null' -
