#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Each verdict's file says whether its program can start a thread, and has the note about that only then.
set -euo pipefail
cd "$(dirname "$0")"

says() {
  local file=$1.verdict.reach.json
  grep -q "\"starts_threads\": $2," "$file" || { echo "$file should have starts_threads $2:"; cat "$file"; exit 1; }
  [ "$(grep -c '"thread_notes": \["this program can start threads' "$file" || true)" = "$3" ] || { echo "$file has the wrong notes:"; cat "$file"; exit 1; }
}
says with_std true 1
says with_library true 1
says alone false 0
says without_using false 0
