#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
# Runs checked.sh on a made-up step, whose output is a folder of two files.
set -euo pipefail

script=$(realpath bazel/checked.sh)
cd "$(mktemp -d)"
# On macOS that is below a link, which the entries' paths don't have.
cd "$(pwd -P)"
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
  bash "$script" "$1" bin "" compiler inputs sums outputs "${cache:-}" "$2" "${folder-checked}" "${@:3}" 2> errors
}

# lay TAR..: unpacks packed outputs for `take`.
lay() { bash "$script" lay checked "$@" 2> errors; }

# refuses MESSAGE MODE COMMAND ARGUMENT..
refuses() {
  ! run "${@:2}" && grep -qF "$1" errors || { echo "should say: $1"; cat errors; exit 1; }
}

two_files='mkdir bin/out; echo a > bin/out/a; echo b > bin/out/b'
run record "$two_files; touch checked/extra.tar" step
packed=$(echo checked/*)
[ -f "$packed" ]
mv "$packed" .
packed=$(basename "$packed")
entry=checked/${packed%.tar}
refuses 'has no' take false step
lay "$packed"
[ "$(ls checked)" = "${packed%.tar}" ]

# What it takes stays where it is: the build gets a folder of its own, with links to the files.
run take false step
[ "$(cat bin/out/*)" = $'a\nb' ]
[ -d bin/out ] && [ ! -L bin/out ]
[ "$(readlink bin/out/a)" = "$PWD/$entry/out/a" ]

# In a step, the entry is itself a link, to a link, which both go when the step ends.
mv checked real
mkdir checked
ln -s "$PWD/real/${packed%.tar}" between
ln -s "$PWD/between" "$entry"
run take false step
[ "$(readlink bin/out/b)" = "$PWD/real/${packed%.tar}/out/b" ]
rm -r checked between
mv real checked

# An output that is a file is a link, and a folder's folders are the build's own.
run record 'mkdir -p bin/out/below/empty; echo a > bin/out/below/a' folders
folders=$(echo checked/*.tar)
mv "$folders" folders.tar
bash "$script" lay checked folders.tar 2> errors && { echo "should refuse an entry of another name"; exit 1; }
grep -qF damaged errors
mkdir renamed
mv folders.tar "renamed/$(basename "$folders")"
lay renamed/*.tar "$packed"
run take false folders
[ -L bin/out/below/a ] && [ ! -L bin/out/below ] && [ -d bin/out/below/empty ]
echo bin/one > outputs
run record 'echo one > bin/one' file
mv checked/*.tar renamed
lay renamed/*.tar "$packed"
run take false file
[ -L bin/one ] && [ "$(cat bin/one)" = one ]
echo bin/out > outputs
rm -r bin/one checked renamed
lay "$packed"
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

# planted TAR_OPTION..: the entry has these members too. macOS's tar has another name for GNU's --transform.
planted() {
  local word words=()
  for word; do
    if [[ $(tar --version) != *GNU* ]]; then
      case $word in --transform) word=-s ;; s\|*) word=${word#s} ;; esac
    fi
    words+=("$word")
  done
  cp whole "given/$packed"
  tar -P -rf "given/$packed" "${words[@]}"
  refuses 'a link' "$reuse" false step
  [ ! -e escaped ] && [ ! -e bin/out ]
  ! lay "given/$packed" && grep -qF 'a link' errors
  [ ! -e escaped ] && [ ! -e "$entry" ]
}

rm -r checked
mkdir checked own given
reuse=reuse=$PWD/own:$PWD/given
cp "$packed" whole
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
cp whole "given/$packed"
refuses 'hides a link' "$reuse" false step
[ ! -e bin/out ]
unset -f tar

# A member that is no result stays in the archive.
cp whole "given/$packed"
tar -rf "given/$packed" new
run "$reuse" false step
[ ! -e bin/new ]

head -c 1536 whole > "given/$packed"
refuses damaged "$reuse" false step
rm "given/$packed" checked/*
run record "$two_files" another
another=$(basename checked/*.tar)
rm checked/*
cp whole "given/$another"
refuses damaged "$reuse" false another
rm "given/$another"

# Of a laid out entry, a link, a missing output or another key is refused.
rm -rf checked
cp whole "$packed"
for harm in 'ln -s "$PWD/new" "$entry/out/c"' 'mkfifo "$entry/out/c"' 'rm -r "$entry/out"' 'echo other > "$entry/key"' 'rm "$entry/key"'; do
  lay "$packed"
  eval "$harm"
  ! run take false step || { echo "should refuse: $harm"; exit 1; }
  [ ! -e bin/out ]
done
lay "$packed"
run take false step

# antt's cache goes when a step has run, if its folder is named, and the folder stays. What was taken has none.
cache=bin/out.cache
mkdir -p bin/out.cache/deep
run record "$two_files; echo proof > bin/out.cache/deep/a" step
[ -d bin/out.cache ] && [ -z "$(ls bin/out.cache)" ]
cmp checked/*.tar whole
cache=
run record "$two_files; echo proof > bin/out.cache/a" step
[ "$(cat bin/out.cache/a)" = proof ]
rm -r bin/out.cache

mkdir outside
run record "$two_files; rm -r checked; ln -s outside checked" step
[ -z "$(ls outside)" ]

refuses 'a link' record "$two_files; ln -s .. bin/out/c" step

# With `reuse`, a step takes its outputs from the first of the named folders that has them, and says which. Otherwise it
# runs, and leaves its own entry.
rm -rf checked own given
mkdir checked own given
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
[ "$(ls checked/*.tar | wc -l)" -eq 1 ]

cp "given/$key.tar" own
run "$reuse" false step
[ "$(cat "checked/$key.taken")" = "$PWD/own" ]

# With no folder for that, the outputs are the same, and nothing else is left.
rm checked/*
folder= cache=bin/out.cache
mkdir bin/out.cache
for command in false "$two_files; echo proof > bin/out.cache/a"; do
  run "$reuse" "$command" step
  [ "$(cat bin/out/*)" = $'a\nb' ] && [ -z "$(ls checked)$(ls bin/out.cache)" ]
  [ "$(ls bin)" = $'out\nout.cache' ] && [ ! -e "$key.taken" ]
  # The second time it has to run.
  rm -f own/*.tar given/*.tar
done
unset folder cache
rm -r bin/out.cache
cp whole "own/$key.tar"
cp whole "given/$key.tar"

# An entry that is there but isn't whole fails the step, though a later folder has a good one.
echo planted > "own/$key.tar"
refuses 'has a link' "$reuse" "$two_files" step
[ ! -e bin/out ]

# key_under BIN TEXT: prints the key of a step whose crate includes a file of this text, which its build script wrote
# below that output folder.
key_under() {
  rm -rf keyed
  mkdir -p keyed "$1/app.texts"
  (
    echo "$2" > "$1/app.texts/table.rt"
    echo lib.rt > "$1.inputs"
    find "$1/app.texts" -type f | sort >> "$1.inputs"
    echo "$1/out" > "$1.outputs"
    : > none
    bash "$script" record "$1" "" compiler "$1.inputs" none "$1.outputs" "" 'echo proved > "$5"' keyed \
      theorem --out-dir "app=$1/app.texts" --output "$1/out"
  ) 2> errors > /dev/null || { cat errors >&2; exit 1; }
  basename keyed/*.tar
}

# The place of a build is in no key, and each file of the folder is.
first=$(key_under made-fast 'pub const N: u8 = 3;')
[ "$(key_under made-slow 'pub const N: u8 = 3;')" = "$first" ]
[ "$(key_under made-fast 'pub const N: u8 = 4;')" != "$first" ] || { echo "a changed file has the old key"; exit 1; }
[ "$(key_under made-fast 'pub const N: u8 = 3;')" = "$first" ]
echo more > made-fast/app.texts/more.rt
[ "$(key_under made-fast 'pub const N: u8 = 3;')" != "$first" ] || { echo "an added file has the old key"; exit 1; }
