#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Tests publish.sh with a stand-in for `gh`, whose releases are folders. It touches no real release.

set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd)/publish.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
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

passes "$tag is public" --make-public "$tag"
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
echo "publish.sh: all tests pass"
