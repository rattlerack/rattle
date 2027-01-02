#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.

# check-stamp.sh [COMPILER]: fails if two compilers that differ only in AnTT, or in the facade over it, would put one hash in
# their files. Given a compiler, it also fails if that takes a proof file that one with another AnTT made.
#
# It changes a copy of those sources, and builds nothing.

set -euo pipefail
[ $# -le 1 ] || { echo "usage: $0 [COMPILER]" >&2; exit 2; }
compiler=${1:+$(realpath "$1")}
cd "$(dirname "$0")/.."
source bootstrap/steps.sh

fail() { echo "error: $1" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The same tree, where only these have files of their own.
mkdir -p "$work"/{antt,rattle/compiler}
for file in * compiler/*; do
  case $file in compiler | compiler/antt-facade) ;; *) ln -s "$PWD/$file" "$work/rattle/$file" ;; esac
done
cp -RL compiler/antt-facade "$work/rattle/compiler"
cp -RL ../antt/{Cargo.toml,Cargo.lock,crates,kernels} "$work/antt"

# Sets `stamp` to the tree's hash.
take_stamp() {
  stamp=$(set -e; cd "$work/rattle"; hash_compiler)
  [[ $stamp =~ ^[0-9a-f]{16}$ ]] || fail "the tree has no hash"
}

# Sets `stamp` to the hash that the tree would have if this file had one line more.
take_stamp_with() {
  cp "$work/$1" "$work/kept"
  echo >> "$work/$1"
  take_stamp
  cp "$work/kept" "$work/$1"
}

take_stamp
ours=$stamp
for file in antt/{crates/antt-elab/src/session.rs,crates/antt-elab/prelude/Axiom.antt,kernels/judge/src/lib.rs,Cargo.lock} \
  rattle/compiler/antt-facade/src/check.rs; do
  take_stamp_with "$file"
  [ "$stamp" != "$ours" ] || fail "a compiler with another $file has the same hash"
done
take_stamp_with antt/crates/antt-elab/src/tests/plugin.rs
[ "$stamp" = "$ours" ] || fail "the hash covers AnTT's tests"
[ -n "$compiler" ] || exit 0

# The hash of the given compiler, as it writes it.
echo 'pub fn nothing() {}' > "$work/own.rt"
"$compiler" interface --crate-name own --library-crates own --output "$work/own.rti" "$work/own.rt"
read -r _ own _ < <(head -n 1 "$work/own.rti")
[[ $own =~ ^[0-9a-f]{16}$ ]] || fail "$compiler writes no hash"

hash_logic > "$work/hashes"
logic=()
while read -r folder library; do logic+=(--logic "$library=$folder/src"); done < <(logic_folders | grep .)

# said_of STAMP: what the compiler says of a proof file with this hash, and with nothing else that counts.
said_of() {
  { printf 'rattle %s proof\n' "$1"; head -c 8 /dev/zero; } > "$work/own.theorem"
  ! "$compiler" typing --crate-name own --logic-hashes "$work/hashes" "${logic[@]}" --output "$work/out" "$work/own.theorem" 2>&1 ||
    fail "$compiler takes an empty theorem"
}

other="own.theorem was written by another version of the compiler"
said=$(said_of "$own")
[[ $said != *"$other"* ]] || fail "$compiler refuses its own hash"
take_stamp_with antt/crates/antt-elab/src/session.rs
said=$(said_of "$stamp")
[[ $said = *"$other"* ]] ||
  fail "$compiler takes a proof file that one with another AnTT made"
