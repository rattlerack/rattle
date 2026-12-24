#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# report.sh LOG_DIR: writes what measure.sh recorded there, and the end of the output, to the job's summary.

set -euo pipefail
summary=${GITHUB_STEP_SUMMARY:-/dev/stdout}
{
  echo "### $(basename "$1")"
  echo '```'
  cat "$1/result.txt" || echo "not run"
  echo '```'
  echo "Last lines of its output:"
  echo '```'
  tail -n 30 "$1/output.log" || true
  echo '```'
} >> "$summary" 2> /dev/null
gzip -9 "$1/output.log" 2> /dev/null || true
