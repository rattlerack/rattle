#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Tests same-trees.sh, in a small repository of its own.

set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test
git init -q "$work"
cd "$work"
mkdir -p .github/bootstrap antt rattle/bootstrap x86-model
cp "$here/same-trees.sh" .github/bootstrap
only=.github/bootstrap/only-on-macos
echo rattle/bootstrap/macos.sh > $only
for file in antt/a rattle/b rattle/bootstrap/macos.sh rattle/bootstrap/macos.sh.txt x86-model/c other; do echo 1 > $file; done
commit() { git add -A && git commit -q --allow-empty -m "$1" && git rev-parse HEAD; }
base=$(commit base)

same() { .github/bootstrap/same-trees.sh "$@" 2> said || { echo "$name: this should do: $*"; cat said; exit 1; }; }
refuses() {
  local wanted=$1
  shift
  if .github/bootstrap/same-trees.sh "$@" 2> said || ! grep -qF -- "error: $wanted" said; then
    echo "$name: this should be refused with: $wanted"
    cat said
    exit 1
  fi
}
# from_base NAME: what follows changes the first commit's files.
from_base() { name=$1; git checkout -q -f "$base"; }

from_base "a file that isn't a source"
echo 2 > other; commit other > /dev/null
same "$base"
same "$base" but-for-macos

from_base "the listed file"
echo 2 > rattle/bootstrap/macos.sh; commit listed > /dev/null
refuses "commit $base has other sources" "$base"
same "$base" but-for-macos

from_base "a second file too"
echo 2 > rattle/bootstrap/macos.sh; echo 2 > rattle/b; commit second > /dev/null
refuses "commit $base has other sources" "$base" but-for-macos

from_base "a file whose name starts with the listed one's"
echo 2 > rattle/bootstrap/macos.sh.txt; commit longer > /dev/null
refuses "commit $base has other sources" "$base" but-for-macos

from_base "a file's mode"
chmod +x antt/a; commit mode > /dev/null
refuses "commit $base has other sources" "$base" but-for-macos

from_base "a new file"
echo 1 > x86-model/new; commit new > /dev/null
refuses "commit $base has other sources" "$base" but-for-macos

for listed in rattle/bootstrap/no.sh rattle/bootstrap other; do
  from_base "$listed in the list"
  echo $listed >> $only; commit wrong > /dev/null
  refuses "only-on-macos names $listed, which isn't a file of both commits" "$base" but-for-macos
done

from_base "the listed file is gone"
git rm -q rattle/bootstrap/macos.sh; commit gone > /dev/null
refuses "only-on-macos names rattle/bootstrap/macos.sh, which isn't a file of both commits" "$base" but-for-macos

# With a list, just the listed files differ: no other, and none that is the same.
from_base "a list"
echo 2 > rattle/b; echo 1 > x86-model/new; git rm -q antt/a; mkdir -p antt; echo 1 > antt/z; chmod +x rattle/bootstrap/macos.sh; commit several > /dev/null
list() { printf '%s\n' "$@" > "$work/.git/list"; }
all=(x86-model/new antt/a antt/z rattle/b rattle/bootstrap/macos.sh)
list "${all[@]}"
same "$base" but-for "$work/.git/list"
refuses "commit $base has other sources" "$base" but-for-macos
for left_out in 0 1 2 3 4; do
  some=("${all[@]}")
  unset "some[$left_out]"
  list "${some[@]}"
  refuses "commit $base differs in other files than those listed" "$base" but-for "$work/.git/list"
done
for listed in x86-model/c rattle/bootstrap other rattle/no; do
  list "${all[@]}" $listed
  refuses "commit $base differs in other files than those listed" "$base" but-for "$work/.git/list"
done

from_base "a commit that isn't there"
refuses "this checkout lacks commit" 1234567890123456789012345678901234567890 but-for-macos
echo "same-trees.sh: all tests pass"
