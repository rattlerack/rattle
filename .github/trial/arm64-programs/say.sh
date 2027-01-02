#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# say.sh PROGRAMS OUT: runs each program, and writes what it says and how it ends.
set -euo pipefail
programs=$(realpath "$1")
mkdir -p "$2"
export out=$(realpath "$2")
# A signal's text would name the script's line.
one() {
  local name=${1##*/} status=0 work
  work=$(mktemp -d)
  (cd "$work" && exec timeout 50 "$1" < /dev/null) > "$out/$name.out" 2> "$out/$name.err" || status=$?
  echo "$status" > "$out/$name.status"
  rm -rf "$work"
}
export -f one
find "$programs" -type f -print0 | sort -z | xargs -0 -P "$(nproc)" -n 1 bash -c 'one "$1" 2> /dev/null' -
