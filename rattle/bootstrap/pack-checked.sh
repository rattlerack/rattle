#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
# Checks the logic and the library with build/rattle, and packs the results, and the library's interfaces, as build/checked.tar.gz.
# BAZEL_TEST replaces the command "bazel test". With GO_ON, it goes on with what an earlier run in this folder finished.

set -euo pipefail
shopt -s nullglob
cd "$(dirname "$0")/.."

# Every step runs again, and nothing from an earlier build gets in.
rm -f build/checked.tar.gz
[ -n "${GO_ON:-}" ] || bazel clean

crates=(library/*/BUILD.bazel)
crates=("${crates[@]%/*}")
${BAZEL_TEST:-bazel test --//bazel:rattle=//:bootstrapped} --disk_cache= --remote_cache= --define checked=record --define compiled=record \
  "${crates[@]/#///}" //tests/programs/cat:cat_test

# An option of the user's could have left a step out.
for crate in "${crates[@]}"; do
  for step in contracts theorem typing rti; do
    [ -d "bazel-bin/$crate/${crate#*/}.$step.record" ] || { echo "error: $crate had no $step step" >&2; exit 1; }
  done
done
for record in bazel-bin/{bazel,library/*}/*.record; do
  entries=("$record"/*)
  ((${#entries[@]} == 1)) || { echo "error: $record has to hold one entry" >&2; exit 1; }
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
bash bazel/checked.sh lay "$work/checked" bazel-bin/{bazel,library/*}/*.record/*.tar
if [[ $(tar --version) == *GNU* ]]; then
  tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --mode=u=rwX,go=rX,a-st -cf - -C "$work" checked
else
  # macOS's tar takes a file's mode and time as they are.
  chmod -R u=rwX,go=rX "$work/checked"
  find "$work/checked" -exec env TZ=UTC0 touch -t 197001010000 {} +
  (cd "$work" && find checked | LC_ALL=C sort) |
    tar --no-mac-metadata --no-xattrs --no-acls --no-fflags --uid 0 --gid 0 --uname '' --gname '' --no-recursion -cf - -C "$work" -T -
fi | gzip -n > build/checked.tar.gz
sha256sum build/checked.tar.gz
