#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Tests publish.sh with a stand-in for `gh`, whose releases are folders. It touches no real release.

set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/.github/{bootstrap,release/{from-earlier-runs,on-our-mac}}
cp "$here/../bootstrap/xcode" "$work/.github/bootstrap"
cp "$here/publish.sh" "$work/.github/release"
script=$work/.github/release/publish.sh
mkdir -p "$work/bin" "$work/releases"
export RELEASES=$work/releases PATH=$work/bin:$PATH GITHUB_REPOSITORY=example/example RUNS="12 34"

cat > "$work/bin/gh" << 'END'
#!/bin/bash
# RELEASES/TAG has a release's files, and RELEASES/TAG.draft marks a draft.
set -euo pipefail
case "$1 $2" in
  "api --paginate")
    tag=${5#*\"} tag=${tag%%\"*}
    if [ -d "$RELEASES/$tag" ]; then [ -e "$RELEASES/$tag.draft" ] && echo draft || echo public; fi ;;
  "api repos"*) echo "${2##*/}" ;;
  "release download") mkdir -p "$7"; cp "$RELEASES/$3"/* "$7" ;;
  "release edit") rm "$RELEASES/$3.draft" ;;
  "release create")
    tag=$3; mkdir "$RELEASES/$tag"; touch "$RELEASES/$tag.draft"
    [[ " $* " = *" --draft "* ]] || rm "$RELEASES/$tag.draft"
    while [ "$1" != --notes-file ]; do shift; done
    cp "$2" "$RELEASES/$tag.notes"
    cp "${@:3}" "$RELEASES/$tag"
    [ -z "${SPOIL:-}" ] || echo spoiled >> "$RELEASES/$tag/$SPOIL" ;;
  *) echo "gh: unexpected: $*" >&2; exit 1 ;;
esac
END
chmod +x "$work/bin/gh"

commit=0123456789abcdef0123456789abcdef01234567 tag=rattle-0123456789ab-linux-x86_64
fill() {
  rm -rf "$work/files"
  mkdir "$work/files"
  for name in LICENSE NOTICE THIRD-PARTY-NOTICES.txt {antt,rattle,rattle-format}-linux-x86_64 checked-linux-x86_64.tar.gz; do echo "$name" > "$work/files/$name"; done
}
run() { "$script" "$@" < /dev/null > "$work/out" 2>&1; }
passes() { run "${@:2}" && grep -qF -- "$1" "$work/out" || { echo "this should pass and say: $1"; cat "$work/out"; exit 1; }; }
refuses() { ! run "${@:2}" && grep -qF -- "error: $1" "$work/out" || { echo "this should be refused with: $1"; cat "$work/out"; exit 1; }; }
make=("$commit" linux-x86_64 "$work/files")

fill
refuses "COMMIT has to be a whole commit id" 0123456 linux-x86_64 "$work/files"
RUNS= refuses "RUNS has to name the runs" "${make[@]}"
refuses "unknown platform plan9" "$commit" plan9 "$work/files"
rm "$work/files/NOTICE"
refuses "$work/files has to hold just the files" "${make[@]}"
fill && touch "$work/files/extra"
refuses "$work/files has to hold just the files" "${make[@]}"
fill && : > "$work/files/LICENSE"
refuses "LICENSE is empty" "${make[@]}"
[ -z "$(ls "$RELEASES")" ] || { echo "a refused release left something"; exit 1; }

fill
SPOIL=NOTICE refuses "the draft $tag came back with other bytes" "${make[@]}"
refuses "the draft $tag isn't complete" --make-public "$tag"
[ -e "$RELEASES/$tag.draft" ]
rm -r "$RELEASES"/*

refuses "there is no draft for $tag" --make-public "$tag"
passes "The draft $tag is complete" "${make[@]}"
[ -e "$RELEASES/$tag.draft" ] || { echo "it was made public without being asked"; exit 1; }
[ "$(ls "$RELEASES/$tag" | wc -l | tr -d ' ')" = 8 ]
(cd "$RELEASES/$tag" && shasum -a 256 -c SHA256SUMS > /dev/null)
refuses "$tag has a draft already" "${make[@]}"

# GitHub's Linux makes the draft, and a machine whose language sorts names in another order can make it public.
cut -c 67- "$RELEASES/$tag/SHA256SUMS" | LC_ALL=C sort -c
LC_ALL=en_US.UTF-8 passes "$tag is public" --make-public "$tag"
[ ! -e "$RELEASES/$tag.draft" ]
passes "nothing is changed" --make-public "$tag"
passes "nothing is changed" "${make[@]}"
before=$(shasum -a 256 "$RELEASES/$tag"/*)
echo other > "$work/files/rattle-linux-x86_64"
refuses "$tag is public with other files, and nothing published is ever replaced" "${make[@]}"
[ "$(shasum -a 256 "$RELEASES/$tag"/*)" = "$before" ] || { echo "a published file changed"; exit 1; }

# A release for macOS has the compiler's library too.
mac=rattle-0123456789ab-macos-arm64
rm -r "$work/files"
mkdir "$work/files"
for name in LICENSE NOTICE THIRD-PARTY-NOTICES.txt {antt,rattle,rattle-format}-macos-arm64 checked-macos-arm64.tar.gz; do echo "$name" > "$work/files/$name"; done
refuses "$work/files has to hold just the files" "$commit" macos-arm64 "$work/files"
echo library > "$work/files/libantt-macos-arm64.dylib"
passes "The draft $mac is complete" "$commit" macos-arm64 "$work/files"
grep -q '  libantt-macos-arm64.dylib$' "$RELEASES/$mac/SHA256SUMS"
grep -qF "[12](https://github.com/example/example/actions/runs/12) and [34](https://github.com/example/example/actions/runs/34)" "$RELEASES/$mac.notes"
read -r xcode build < "$(dirname "$script")/../bootstrap/xcode"
grep -qF "built with Xcode $xcode ($build)" "$RELEASES/$mac.notes"
if grep -q Xcode "$RELEASES/$tag.notes"; then echo "the notes for Linux name an Xcode"; exit 1; fi
passes "$mac is public" --make-public "$mac"

# Its notes name the earlier runs that its files are from, and why they do. Those for Linux don't.
rm -r "$RELEASES"/*
one=1111111111111111111111111111111111111111 two=2222222222222222222222222222222222222222
cat > "$work/.github/release/from-earlier-runs/12" << END
# A comment.
run 34 $one antt-on-macos library-on-macos
differs rattle/a A reason.
run 56 $two compiler-on-macos order-on-macos
says Why this is right.
END
make=("$commit" macos-arm64 "$work/files")
for runs in 12 "12 34" "12 56 34"; do RUNS=$runs refuses "RUNS names other runs than" "${make[@]}"; done
RUNS="12 34 56" passes "The draft $mac is complete" "${make[@]}"
url=https://github.com/example/example/actions/runs
for words in "for the sources of this repository's commit $commit. The bootstrap workflow's [12]($url/12) built those" \
  "[34]($url/34), of commit $one (AnTT and its library, the recorded proof results); [56]($url/56), of commit $two (the compiler, the test of the order of memory between threads)." \
  " Why this is right. This release is not affiliated"; do
  grep -qF -- "$words" "$RELEASES/$mac.notes" || { echo "the notes lack: $words"; cat "$RELEASES/$mac.notes"; exit 1; }
done

# They name what a Mac of our own made, and the run that built AnTT.
rm -r "$RELEASES"/* "$work/.github/release/from-earlier-runs/12"
printf '# A comment.\nantt 34 %s\n' $one > "$work/.github/release/on-our-mac/12"
for runs in 12 "12 56" "12 34 56"; do RUNS=$runs refuses "RUNS names other runs than" "${make[@]}"; done
RUNS="12 34" passes "The draft $mac is complete" "${make[@]}"
for words in "The bootstrap workflow's [12]($url/12) made the compiler and the formatter from those, on Linux." \
  "AnTT and its library are from the workflow's [34]($url/34), of commit $one:" \
  "on a Mac of RattleRack's own, and not on a machine of GitHub's:" "This release is not affiliated"; do
  grep -qF -- "$words" "$RELEASES/$mac.notes" || { echo "the notes lack: $words"; cat "$RELEASES/$mac.notes"; exit 1; }
done
fill
RUNS=12 passes "The draft $tag is complete" "$commit" linux-x86_64 "$work/files"
grep -qF "built from the sources of this repository's commit $commit, by the bootstrap workflow's [12]($url/12), and is not affiliated" "$RELEASES/$tag.notes"
echo "publish.sh: all tests pass"
