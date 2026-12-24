#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# compare.sh FILE FILE... Fails unless the files are the same bytes, and hold no path of the machine that
# built them. A runner has its home, its work and its temporary folders below /home.

set -euo pipefail
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
[ $# -ge 2 ] || { echo "usage: $0 FILE FILE..." >&2; exit 2; }

sha256sum "$@" | tee -a "$summary"
status=0
for file in "${@:2}"; do
  cmp "$1" "$file" || status=1
done
if grep -aoE '/home/[A-Za-z0-9_./+@-]+' "$1" | sort | uniq -c | tee -a "$summary" | grep .; then
  echo "error: $1 holds these paths of the machine that built it" >&2
  status=1
fi
exit $status
