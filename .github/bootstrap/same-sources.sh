#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# same-sources.sh RUN exactly|but-for-macos JOB...: fails unless that run of the bootstrap workflow built the sources that are
# checked out here (same-trees.sh says what `but-for-macos` leaves out), and each JOB of it passed. A JOB may be two names
# with `|` between them, for jobs of which a run has only one. The run's commit may be another one, and its other jobs may
# have failed.

set -euo pipefail
[ $# -ge 3 ] && [[ $2 = exactly || $2 = but-for-macos ]] || { echo "usage: $0 RUN exactly|but-for-macos JOB..." >&2; exit 2; }
run=$1 how=$2
shift 2
[[ $run =~ ^[0-9]+$ ]] || { echo "error: $run is no run's id" >&2; exit 1; }
here=$(cd "$(dirname "$0")" && pwd)

found=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" --jq '[.name, .head_sha] | join(" ")')
read -r name commit <<< "$found"
[ "$name" = bootstrap ] || { echo "error: run $run is no run of the bootstrap workflow" >&2; exit 1; }

jobs=$(gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | .name + "=" + (.conclusion // "none")')
for job; do
  grep -qxF -e "${job%%|*}=success" -e "${job#*|}=success" <<< "$jobs" || { echo "error: the job $job of run $run is missing or hasn't passed" >&2; exit 1; }
done

# A checkout of one commit alone lacks the run's.
if ! git -C "$here" cat-file -e "$commit^{commit}" 2> /dev/null; then
  depth=()
  [ "$(git -C "$here" rev-parse --is-shallow-repository)" = false ] || depth=(--depth 1)
  git -C "$here" fetch --quiet ${depth[@]+"${depth[@]}"} origin "$commit"
fi
if [ "$how" = exactly ]; then "$here/same-trees.sh" "$commit"; else "$here/same-trees.sh" "$commit" "$how"; fi ||
  { echo "error: run $run built other sources, those of $commit" >&2; exit 1; }
echo "Run $run built these sources, at commit $commit."
