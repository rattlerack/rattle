#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# run.sh PROGRAM ABOVE: the cases that README.md lists, on Linux on arm64.
set -euo pipefail
program=$(realpath "$1") above=$(realpath "$2")
# What a shell gives for SIGTRAP, by which an overflow ends a process.
overflow=133
failed=0

# check CASE STATUS LINE...: what the program has to say, before the line of above.c's.
check() {
  local name=$1 expected=$2 status=0 said
  shift 2
  said=$("$above" "$name" "$program") || status=$?
  echo "$said"
  if [ $status != "$expected" ] || [ "$(grep -v "^$name: " <<< "$said" || true)" != "$(printf '%s\n' "$@")" ]; then
    echo "error: $name should have ended with $expected and said: $*" >&2
    failed=1
  fi
}

check none 0 starts 'memory: true' 'thread: true' 'grown: true'
check start $overflow ''
check stack $overflow ''
check running 0 starts 'memory: false' 'thread: false'
check remap 0 starts 'memory: true' 'thread: true' 'grown: true'
exit $failed
