#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
# Runs checked.sh on a made-up step, whose output is a folder of two files.
set -euo pipefail

script=$(realpath bazel/checked.sh)
cd "$(mktemp -d)"
mkdir bin checked
echo compiler > rattle
echo antt > library
printf '%s\n' rattle library > compiler
echo source > lib.rt
echo lib.rt > inputs
echo bin/out > outputs
: > sums

# run MODE COMMAND ARGUMENT..
run() {
  rm -rf bin/out
  bash "$script" "$1" bin "" compiler inputs sums outputs "$2" checked "${@:3}" 2> errors
}

# refuses MESSAGE MODE COMMAND ARGUMENT..
refuses() {
  ! run "${@:2}" && grep -qF "$1" errors || { echo "should say: $1"; cat errors; exit 1; }
}

two_files='mkdir bin/out; echo a > bin/out/a; echo b > bin/out/b'
run record "$two_files; touch checked/extra.tar" step
entry=$(echo checked/*)
[ -f "$entry" ]
run take false step
[ "$(cat bin/out/*)" = $'a\nb' ]
refuses 'has no' take false another

# A compiler's library has the prover, so with another one the entry doesn't count.
for part in rattle library; do
  cp $part kept
  echo other > $part
  refuses 'has no' take false step
  mv kept $part
done
run take false step
refuses "another's hash" take false BIN/x

# A build hashes most files once, for all its steps. The entry is the same whichever files have a given sum, and whatever
# else has one.
for given in lib.rt 'rattle library' 'unread lib.rt library rattle'; do
  echo unread > unread
  sha256sum -- $given > given.sums
  echo given.sums > sums
  run take false step
done

# A changed file has another sum, and so another entry. Here only the sum says so.
for part in rattle library lib.rt; do
  cp $part kept
  echo other > $part
  sha256sum -- lib.rt library rattle > given.sums
  mv kept $part
  refuses 'has no' take false step
done

sha256sum -- lib.rt > given.sums
sha256sum -- rattle library > more.sums
printf '%s\n' given.sums more.sums > sums
run take false step
echo missing.sums > sums
refuses 'cannot read missing.sums' take false step
: > sums

# It takes the sums from openssl if that is there and works. If not, the entry and the given sums are the same.
mkdir without broken
ln -sf /bin/* /usr/bin/* without
rm -f without/openssl
printf '#!/bin/sh\necho "no configuration" >&2\nexit 1\n' > broken/openssl
chmod +x broken/openssl
sha256sum -- lib.rt library rattle > expected.sums
for path in "$PATH" "$PWD/without" "$PWD/broken:$PATH"; do
  PATH=$path run take false step
  printf '%s\n' lib.rt library rattle > listed
  PATH=$path bash "$script" sums listed given.sums
  cmp expected.sums given.sums
  echo missing > listed
  if PATH=$path bash "$script" sums listed given.sums 2> errors; then
    echo "should refuse a missing file"
    exit 1
  fi
done

# planted TAR_OPTION..: the entry has these members too.
planted() {
  cp whole "$entry"
  tar --absolute-names -rf "$entry" "$@"
  refuses 'a link' take false step
  [ ! -e escaped ] && [ ! -e bin/out ]
}

cp "$entry" whole
echo planted > new
ln -s "$PWD" link
ln new hard
planted --transform 's|^|out/../../escaped/|' new
planted --transform "s|^|$PWD/escaped/|" new
planted --transform 's|^link|out/link|S' --transform 's|^new|out/link/escaped|' link new
planted --transform 's|^|out/|' new hard
planted --transform 's|^/dev|out|' /dev/null

# What was unpacked is checked too. This stand-in leaves a link there.
tar() {
  command tar "$@" && { [[ $* != *-mxf* ]] || ln -s .. "$6/out/c"; }
}
export -f tar
cp whole "$entry"
refuses 'hides a link' take false step
[ ! -e bin/out ]
unset -f tar

# A member that is no result stays in the archive.
cp whole "$entry"
tar -rf "$entry" new
run take false step
[ ! -e bin/new ]

head -c 1536 whole > "$entry"
refuses damaged take false step
run record "$two_files" another
cp whole checked/*
refuses damaged take false another

mkdir outside
run record "$two_files; rm -r checked; ln -s outside checked" step
[ -z "$(ls outside)" ]

refuses 'a link' record "$two_files; ln -s .. bin/out/c" step

# With `reuse`, a step takes its outputs from the first of the named folders that has them, and says which. Otherwise it
# runs, and leaves its own entry.
rm -rf checked
mkdir checked own given
reuse=reuse=$PWD/own:$PWD/given
run "$reuse" "$two_files" step
entry=$(echo checked/*)
cmp "$entry" whole
mv "$entry" given
key=$(basename "$entry" .tar)

run "$reuse" false step
[ "$(cat bin/out/*)" = $'a\nb' ]
[ "$(ls checked)" = "$key.taken" ]
[ "$(cat "checked/$key.taken")" = "$PWD/given" ]

run "$reuse" "$two_files" another
[ ! -e "checked/$key.tar" ]
[ "$(ls checked/*.tar | wc -l)" = 1 ]

cp "given/$key.tar" own
run "$reuse" false step
[ "$(cat "checked/$key.taken")" = "$PWD/own" ]

# An entry that is there but isn't whole fails the step, though a later folder has a good one.
echo planted > "own/$key.tar"
refuses 'has a link' "$reuse" "$two_files" step
[ ! -e bin/out ]
