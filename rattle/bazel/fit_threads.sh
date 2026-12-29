#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0
#
# Takes COMMAND ARGUMENT.., and runs it with N in `--threads N` lowered to the processors that it may use. More threads
# than those take longer, and each holds memory of its own.
#
# The rules give every machine the same N, since it is in the key of a step's results (checked.sh), which this isn't.
set -euo pipefail

# macOS has no nproc.
processors=$(nproc 2> /dev/null || getconf _NPROCESSORS_ONLN)

words=() last=
for word; do
  if [[ $last = --threads && $word =~ ^[0-9]+$ ]] && [ "$word" -gt "$processors" ]; then
    word=$processors
  fi
  words+=("$word")
  last=$word
done
exec "${words[@]}"
