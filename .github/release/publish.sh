#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# publish.sh COMMIT PLATFORM FOLDER: makes the release of one commit's build for one platform.
# publish.sh --make-public TAG: makes a finished draft public.
#
# FOLDER holds just the files that a release for that platform has (names_for), and the release's tag is
# rattle-COMMIT12-PLATFORM. The files and a new SHA256SUMS go into a draft, which nobody else sees. They are
# then downloaded again and compared. At a terminal it asks whether to make the draft public. Elsewhere it
# leaves the draft, for --make-public.
#
# Nothing published is ever changed. For a tag that has a public release, it only says whether that holds the
# same files, and fails if it doesn't. A draft that an earlier run left is refused too.
#
# RUNS has the ids of the runs of the bootstrap workflow that built the files, which the release's notes name. If the first
# has a file in `from-earlier-runs`, which gather.sh describes, the others are the runs that this names. With one in `on-our-mac`,
# which from-our-mac.sh describes, the second is the run that built AnTT.
#
# It runs with what a Mac and a GitHub runner have: bash 3.2, shasum and gh, which has to be logged in.

set -euo pipefail
# The same order of names on every machine, or SHA256SUMS would differ.
export LC_ALL=C

repo=${GITHUB_REPOSITORY:-rattlerack/rattle}
platforms="linux-x86_64 macos-arm64"

fail() { echo "error: $*" >&2; exit 1; }
usage() { echo "usage: $0 COMMIT PLATFORM FOLDER | --make-public TAG" >&2; exit 2; }

names_for() {
  {
    printf '%s\n' LICENSE NOTICE THIRD-PARTY-NOTICES.txt "antt-$1" "checked-$1.tar.gz" "rattle-$1" "rattle-format-$1"
    # There the compiler loads AnTT from a library.
    [[ $1 != macos-* ]] || echo "libantt-$1.dylib"
  } | sort
}

# Prints `public` or `draft`, or nothing if there is no such release.
state_of() {
  local found
  found=$(gh api --paginate "repos/$repo/releases?per_page=100" --jq ".[] | select(.tag_name == \"$1\") | if .draft then \"draft\" else \"public\" end")
  [ "$(printf '%s' "$found" | grep -c '')" -le 1 ] || fail "there are several releases or drafts for $1"
  printf '%s' "$found"
}

# digests FOLDER: a line for each file but SHA256SUMS, as `sha256sum` writes them.
digests() {
  (cd "$1" && for file in *; do [ "$file" = SHA256SUMS ] || shasum -a 256 "$file"; done)
}

# check_release TAG SUMS: the release's files are those of SUMS, with their bytes, and SHA256SUMS lists them.
check_release() {
  rm -rf "$work/again"
  gh release download "$1" -R "$repo" -D "$work/again"
  digests "$work/again" | cmp -s - "$2" && cmp -s "$work/again/SHA256SUMS" "$2"
}

make_public() {
  gh release edit "$1" -R "$repo" --draft=false > /dev/null
  [ "$(state_of "$1")" = public ] || fail "$1 is still a draft"
  echo "$1 is public: https://github.com/$repo/releases/tag/$1"
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [ "${1:-}" = --make-public ]; then
  [ $# = 2 ] || usage
  case $(state_of "$2") in
    public) echo "$2 is public already; nothing is changed."; exit ;;
    "") fail "there is no draft for $2" ;;
  esac
  gh release download "$2" -R "$repo" -D "$work/draft"
  [ -f "$work/draft/SHA256SUMS" ] && digests "$work/draft" | cmp -s - "$work/draft/SHA256SUMS" ||
    fail "the draft $2 isn't complete: its files and its SHA256SUMS differ"
  platform=${2#rattle-????????????-}
  names_for "$platform" | cmp -s - <(cd "$work/draft" && ls | grep -vx SHA256SUMS | sort) ||
    fail "the draft $2 doesn't hold the files that a release has"
  make_public "$2"
  exit
fi

[ $# = 3 ] || usage
[[ ${RUNS:-} =~ ^[0-9]+(\ [0-9]+)*$ ]] || fail "RUNS has to name the runs that built the files: ${RUNS:-}"
commit=$1 platform=$2 folder=$3
[[ $commit =~ ^[0-9a-f]{40}$ ]] || fail "COMMIT has to be a whole commit id: $commit"
[[ " $platforms " = *" $platform "* ]] || fail "unknown platform $platform; there are: $platforms"
tag=rattle-$(printf %.12s "$commit")-$platform

[ -d "$folder" ] || fail "$folder is no folder"
names_for "$platform" > "$work/wanted"
(cd "$folder" && ls -A) | sort > "$work/given"
diff "$work/wanted" "$work/given" >&2 || fail "$folder has to hold just the files of a release (< missing, > not one of them)"
while read -r name; do
  [ -f "$folder/$name" ] && [ ! -L "$folder/$name" ] && [ -s "$folder/$name" ] || fail "$name is empty or no plain file"
  # GitHub takes no larger file.
  [ "$(wc -c < "$folder/$name")" -lt 2147483648 ] || fail "$name has 2 GiB or more"
done < "$work/wanted"
digests "$folder" > "$work/SHA256SUMS"

state=$(state_of "$tag")
case $state in
  public)
    check_release "$tag" "$work/SHA256SUMS" || fail "$tag is public with other files, and nothing published is ever replaced"
    echo "$tag is public already, with these same files; nothing is changed."
    exit
    ;;
  draft) fail "$tag has a draft already: make it public (--make-public $tag) or delete it on GitHub" ;;
esac
[ "$(gh api "repos/$repo/commits/$commit" --jq .sha)" = "$commit" ] || fail "$commit is not in $repo"

echo "$tag:"
while read -r digest name; do
  printf '  %-32s %12s bytes  %s\n' "$name" "$(wc -c < "$folder/$name" | tr -d ' ')" "$digest"
done < "$work/SHA256SUMS"

built_by=
for run in $RUNS; do built_by+="${built_by:+ and }[$run](https://github.com/$repo/actions/runs/$run)"; done
origin="It is built from the sources of this repository's commit $commit, by the bootstrap workflow's $built_by, and"
earlier=$(dirname "$0")/from-earlier-runs/${RUNS%% *}
if [[ $platform == macos-* && -e $earlier ]]; then
  made= named=${RUNS%% *} says=
  while read -r word id of jobs; do
    case $word in
      run)
        what=
        for job in $jobs; do
          case $job in
            antt-on-macos) part="AnTT and its library" ;;
            compiler-on-macos) part="the compiler" ;;
            library-on-macos) part="the recorded proof results" ;;
            order-on-macos) part="the test of the order of memory between threads" ;;
            *) fail "$earlier: unknown job $job" ;;
          esac
          what+="${what:+, }$part"
        done
        named+=" $id"
        made+="${made:+; }[$id](https://github.com/$repo/actions/runs/$id), of commit $of ($what)"
        ;;
      says) says="$id $of $jobs" ;;
    esac
  done < "$earlier"
  [ "$named" = "$RUNS" ] || fail "RUNS names other runs than $earlier: $RUNS"
  origin="It is for the sources of this repository's commit $commit. The bootstrap workflow's [${RUNS%% *}](https://github.com/$repo/actions/runs/${RUNS%% *}) built those, and the formatter here is from it. What was built and tested on a Mac is from earlier runs: $made. $says This release"
fi
ours=$(dirname "$0")/on-our-mac/${RUNS%% *}
if [[ $platform == macos-* && -e $ours ]]; then
  read -r _ id of <<< "$(grep -v '^#' "$ours")"
  [ "${RUNS%% *} $id" = "$RUNS" ] || fail "RUNS names other runs than $ours: $RUNS"
  origin="It is for the sources of this repository's commit $commit. The bootstrap workflow's [${RUNS%% *}](https://github.com/$repo/actions/runs/${RUNS%% *}) made the compiler and the formatter from those, on Linux. AnTT and its library are from the workflow's [$id](https://github.com/$repo/actions/runs/$id), of commit $of: all that they are built from is the same in both commits. The rest was done on a Mac of RattleRack's own, and not on a machine of GitHub's: the compiler was built there twice, each time to the same bytes as on Linux, the recorded proof results were made, and the order of memory between threads was tested. This release"
fi
library=
if [[ $platform == macos-* ]]; then
  read -r xcode build < "$(dirname "$0")/../bootstrap/xcode"
  library=" The compiler loads \`libantt-$platform.dylib\`, which has to lie beside it as \`libantt.dylib\`. AnTT and that library are built with Xcode $xcode ($build)."
fi
cat > "$work/notes" << END
An experimental, unofficial build of the Rattle compiler for $platform (\`rattle-$platform\`), with its proof checker (\`antt-$platform\`), the recorded proof results of its library (\`checked-$platform.tar.gz\`), and a formatter for Rattle's sources (\`rattle-format-$platform\`).$library $origin is not affiliated with or endorsed by Rattle's authors.

Rattle is under Apache-2.0 (\`LICENSE\`, \`NOTICE\`). \`THIRD-PARTY-NOTICES.txt\` holds the credits and licences of the work by others in it. \`SHA256SUMS\` covers every file.

Experimental research software, provided as is, with no warranty.
END
files=()
while read -r name; do files+=("$folder/$name"); done < "$work/wanted"
gh release create "$tag" -R "$repo" --draft --prerelease --target "$commit" --title "Rattle $(printf %.12s "$commit") for $platform (unofficial)" \
  --notes-file "$work/notes" "${files[@]}" "$work/SHA256SUMS" > /dev/null
check_release "$tag" "$work/SHA256SUMS" || fail "the draft $tag came back with other bytes; delete it on GitHub"
echo "The draft $tag is complete, and nobody else sees it."

if [ -t 0 ] && [ -t 1 ]; then
  read -r -p "Publish these files? They can't be changed afterwards. Type the tag to publish: " answer
  if [ "$answer" = "$tag" ]; then
    make_public "$tag"
    exit
  fi
fi
echo "To make it public: $0 --make-public $tag"
