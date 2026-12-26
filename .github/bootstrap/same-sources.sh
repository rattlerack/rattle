#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# same-sources.sh RUN: fails unless that run of the bootstrap workflow built the sources of $GITHUB_SHA. Its commit may be
# another one, as long as everything that goes into the compiler and AnTT is the same.

set -euo pipefail
[ $# = 1 ] && [[ $1 =~ ^[0-9]+$ ]] || { echo "usage: $0 RUN" >&2; exit 2; }

sources() {
  gh api "repos/$GITHUB_REPOSITORY/git/trees/$1" --jq '.tree[] | select(.path == "antt" or .path == "rattle" or .path == "x86-model") | .path + " " + .sha'
}
commit=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$1" --jq 'select(.name == "bootstrap") | .head_sha')
[ -n "$commit" ] || { echo "error: $1 is no run of the bootstrap workflow" >&2; exit 1; }
theirs=$(sources "$commit") ours=$(sources "$GITHUB_SHA")
[ "$(grep -c . <<< "$ours")" = 3 ] || { echo "error: $GITHUB_SHA lacks some of the sources" >&2; exit 1; }
diff <(echo "$theirs") <(echo "$ours") || { echo "error: run $1 built other sources, those of $commit" >&2; exit 1; }
echo "Run $1 built these sources, at commit $commit."
