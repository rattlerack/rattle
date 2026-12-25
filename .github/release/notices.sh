#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# notices.sh COMMIT FILE: writes a release's THIRD-PARTY-NOTICES.txt, the credits and licences of all the work by
# others that a build of COMMIT may hold. It is the same file for every platform, and on every machine.
#
# It takes them from three places, and fails if any part of these has no licence:
# - the commit: the notices of rattle/, antt/ and x86-model/, and the licences in their third_party folders. Those of
#   antt/mathlib are left out, since no release holds anything of it;
# - each crate of antt/Cargo.lock, from crates.io, checked against its sum there;
# - Rust's standard library and the crates below it, from the Rust release that the build uses. Its manifest's
#   address and sum are in .github/actions/prepare/action.yml.
#
# So it lists more than one executable holds: also what only a build, a test or another system uses. It downloads
# about 80 MB. It runs with what a Mac and a GitHub runner have: bash 3.2, git, curl, shasum, and a tar that reads xz.

set -euo pipefail
export LC_ALL=C

fail() { echo "error: $*" >&2; exit 1; }
[ $# = 2 ] || { echo "usage: $0 COMMIT FILE" >&2; exit 2; }
[ ! -e "$2" ] || fail "$2 exists"
root=$(cd "$(dirname "$0")/../.." && pwd)
commit=$(git -C "$root" rev-parse --verify --quiet "$1^{commit}") || fail "this repository has no commit $1"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/texts" "$work/names" "$work/crates"

# The files that hold a licence or a notice, by their names.
is_notice='(^|/)((UN)?LICEN[CS]E|NOTICE|COPYING|COPYRIGHT|AUTHORS)[^/]*$'

# The licences that someone has read, as a crate's manifest may combine them.
known='^(MIT|Apache-2\.0|LLVM-exception|Unlicense|0BSD|Zlib|Unicode-3\.0|LGPL-2\.1-or-later|OR|AND|WITH|[ ()/])+$'

# Crates of the standard library for systems that we have no build for. They come without a licence file.
elsewhere=' fortanix-sgx-abi r-efi r-efi-alloc vex-sdk wasip1 '

# add FILE NAME: takes a file's text in under that name. A text that several files share is written once.
add() {
  local id
  [ -s "$1" ] || fail "$2 is empty"
  id=$(git hash-object --no-filters "$1")
  if [ ! -e "$work/texts/$id" ]; then
    cp "$1" "$work/texts/$id"
    echo "$id" >> "$work/order"
  fi
  echo "$2" >> "$work/names/$id"
}

# add_from_commit PATH
add_from_commit() {
  git -C "$root" cat-file blob "$commit:$1" > "$work/blob" 2> /dev/null || fail "commit $commit has no $1"
  add "$work/blob" "$1"
}

# get URL SHA256 FILE
get() {
  curl -fsSL --retry 3 -o "$3" "$1" || fail "can't download $1"
  [ "$(shasum -a 256 < "$3" | cut -d ' ' -f 1)" = "$2" ] || fail "$1 doesn't have the sum $2"
}

# add_crate FOLDER NAME: takes in the licences of an unpacked crate, and adds its row.
add_crate() {
  local license files file
  license=$(awk -F '"' '/^license = "/ { print $2; exit }' "$1/Cargo.toml")
  [[ $license =~ $known ]] || fail "someone has to read the licence of $2: ${license:-it names none}"
  files=$(cd "$1" && find . -type f | grep -E "$is_notice" | sort) || fail "$2 has no licence file"
  while read -r file; do add "$1/$file" "$2/${file#./}"; done <<< "$files"
  echo "- $2: $license" >> "$work/rows"
}

# --- The commit ---------------------------------------------------------------------------------------------------
# These two name all the others, so they come first.
add_from_commit rattle/NOTICE
add_from_commit antt/NOTICE.md

git -C "$root" ls-tree -r -z "$commit" -- rattle antt/LICENSE antt/third_party x86-model | tr '\0' '\n' |
  awk -F '\t' '!/^120000 / { print $2 }' > "$work/tracked"
grep -E "$is_notice" "$work/tracked" | grep -vx rattle/NOTICE > "$work/wanted"
# This one's terms are in a file of another name.
grep -x x86-model/third_party/cephes/readme "$work/tracked" >> "$work/wanted" || true

# Every project in a third_party folder has a licence.
projects() { grep -oE '^(.*/)?third_party/[^/]+/' "$1" | sort -u; }
projects "$work/tracked" > "$work/projects"
projects "$work/wanted" | comm -23 "$work/projects" - > "$work/bare"
[ ! -s "$work/bare" ] || fail "no licence in: $(tr '\n' ' ' < "$work/bare")"
while read -r path; do add_from_commit "$path"; done < "$work/wanted"

# --- The crates of antt/Cargo.lock --------------------------------------------------------------------------------
git -C "$root" show "$commit:antt/Cargo.lock" | awk -F '"' '
  function crate() { if (source != "") print name, version, (sum == "" ? "none" : sum), source; name = version = sum = source = "" }
  /^\[\[package\]\]/ { crate() } /^name = / { name = $2 } /^version = / { version = $2 }
  /^checksum = / { sum = $2 } /^source = / { source = $2 } END { crate() }' > "$work/locked"
[ -s "$work/locked" ] || fail "antt/Cargo.lock names no crate"
echo "Crates that AnTT and the compiler are built with, by antt/Cargo.lock:" > "$work/rows"
while read -r name version sum source; do
  [ "$source" = "registry+https://github.com/rust-lang/crates.io-index" ] || fail "$name $version isn't from crates.io: $source"
  get "https://static.crates.io/crates/$name/$name-$version.crate" "$sum" "$work/crate.tar.gz"
  tar -xzf "$work/crate.tar.gz" -C "$work/crates"
  add_crate "$work/crates/$name-$version" "crates/$name-$version"
done < "$work/locked"

# --- Rust's standard library --------------------------------------------------------------------------------------
pinned() { git -C "$root" show "$commit:.github/actions/prepare/action.yml" | awk -v key="$1:" '$1 == key { print $2; exit }'; }
get "$(pinned RUST_MANIFEST_URL)" "$(pinned RUST_MANIFEST_SHA256)" "$work/manifest"

# unpack PACKAGE TARGET FILE...: unpacks those files of a package, or all of it, and sets `package` to its folder.
unpack() {
  local url sum file files=()
  read -r url sum < <(awk -F '"' -v section="[pkg.$1.target.$2]" '
    /^\[/ { inside = $0 == section } inside && /^xz_url = / { url = $2 } inside && /^xz_hash = / { print url, $2 }' "$work/manifest") ||
    fail "Rust's manifest has no $1 for $2"
  package=${url##*/} package=${package%.tar.xz}
  for file in "${@:3}"; do files+=("$package/$1/$file"); done
  get "$url" "$sum" "$work/package.tar.xz"
  tar -xf "$work/package.tar.xz" -C "$work" ${files[@]+"${files[@]}"} || fail "$url lacks a file"
  package=$work/$package
}

unpack rust-src '"*"'
for file in COPYRIGHT LICENSE-APACHE LICENSE-MIT; do add "$package/$file" "rust/$file"; done
source=$package/rust-src/lib/rustlib/src/rust
(cd "$source" && find . -type f | grep -E "$is_notice" | grep -v '^\./library/vendor/' | sort) > "$work/wanted"
while read -r path; do add "$source/$path" "rust/${path#./}"; done < "$work/wanted"

printf '\nCrates below the standard library of Rust %s:\n' "$(cat "$package/version")" >> "$work/rows"
for folder in "$source"/library/vendor/*/; do
  folder=${folder%/} name=${folder##*/}
  [[ $elsewhere != *" ${name%%-[0-9]*} "* ]] || continue
  add_crate "$folder" "rust/library/vendor/$name"
done

# What the library itself takes from others is told by a page of the compiler's package. The rest of that page is
# about the crates above.
unpack rustc x86_64-unknown-linux-gnu share/doc/rust/COPYRIGHT-library.html \
  share/doc/rust/licenses/{Apache-2.0,BSD-2-Clause,LLVM-exception,MIT,NCSA,Unicode-3.0}.txt
awk '/id="out-of-tree-dependencies"/ { exit } /id="in-tree-files"/ { inside = 1 }
  inside { gsub(/<[^>]*>/, ""); gsub(/&lt;/, "<"); gsub(/&gt;/, ">"); gsub(/&quot;/, "\""); gsub(/&amp;/, "\\&")
    gsub(/^[ \t]+|[ \t]+$/, ""); if ($0 != "") print }' "$package/rustc/share/doc/rust/COPYRIGHT-library.html" > "$work/in-tree"
grep -q '^Copyright: ' "$work/in-tree" || fail "Rust's COPYRIGHT-library.html has another form than this script reads"
add "$work/in-tree" "rust/COPYRIGHT-library.html, its part on the library's own files"
for file in "$package"/rustc/share/doc/rust/licenses/*; do add "$file" "rust/licenses/${file##*/}"; done

# --- The file -----------------------------------------------------------------------------------------------------
line() { printf '=%.0s' {1..100}; echo; }
{
  echo "Third-party notices for RattleRack's builds of Rattle and AnTT"
  echo
  echo "These are the credits and licences of the work by others in rattle, antt and the recorded proof results, as built"
  echo "from commit $commit of https://github.com/rattlerack/rattle. They also cover what only a build, a"
  echo "test or another system uses. Rattle and AnTT themselves are under the Apache License 2.0; LICENSE has its text."
  echo
  echo "rattle/NOTICE and antt/NOTICE.md come first, and say what was taken from whom. A path is that of a file in the"
  echo "repository, but for crates/, which stands for crates.io, and rust/, for the Rust release. A text that several"
  echo "files share stands here once, below all their paths."
  echo
  cat "$work/rows"
  while read -r id; do
    echo
    line
    cat "$work/names/$id"
    line
    cat "$work/texts/$id"
    [ -z "$(tail -c 1 "$work/texts/$id")" ] || echo
  done < "$work/order"
} > "$work/notices"
cp "$work/notices" "$2"
echo "$2: $(cat "$work"/names/* | wc -l | tr -d ' ') files, $(wc -l < "$work/order" | tr -d ' ') different texts, $(grep -c '^- ' "$work/rows") crates"
