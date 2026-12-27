#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# same-trees.sh COMMIT [but-for-macos]: fails unless COMMIT has the sources that are checked out here: every file below antt,
# rattle and x86-model, with its mode and its bytes.
#
# With `but-for-macos`, the files that `only-on-macos` lists may differ. Only the jobs on a Mac read those, so what the others
# made of COMMIT is what they would make here. Each has to be there in both commits, so that a wrong name can't hide anything.

set -euo pipefail
[ $# = 1 ] || [ "$#${2:-}" = 2but-for-macos ] || { echo "usage: $0 COMMIT [but-for-macos]" >&2; exit 2; }
cd "$(dirname "$0")/../.."
fail() { echo "error: $*" >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git ls-tree -r --full-tree "$1" -- antt rattle x86-model > "$work/theirs" || fail "this checkout lacks commit $1"
git ls-tree -r --full-tree HEAD -- antt rattle x86-model > "$work/ours"
for folder in antt rattle x86-model; do
  grep -qF "$(printf '\t')$folder/" "$work/ours" || fail "the commit that is checked out has no $folder"
done

if [ $# = 2 ]; then
  while read -r name; do
    for side in theirs ours; do
      # A line is `MODE TYPE HASH<tab>PATH`.
      NAME=$name awk -F '\t' '$2 == ENVIRON["NAME"] { found = 1; next } { print } END { exit !found }' "$work/$side" > "$work/left" ||
        fail "only-on-macos names $name, which isn't a file of both commits"
      mv "$work/left" "$work/$side"
    done
  done < .github/bootstrap/only-on-macos
fi
diff "$work/theirs" "$work/ours" >&2 || fail "commit $1 has other sources"
