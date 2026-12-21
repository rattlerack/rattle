#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# publish.sh TAG FOLDER. Publishes each file of FOLDER into this repository's release TAG, unless the
# release holds it already, and adds its line to the release's SHA256SUMS.
#
# A published asset is never replaced: one of the same name with another digest is an error. SHA256SUMS
# is the one file that is rewritten, and only to add the lines of new assets; a line once in it never
# changes. Last, every asset of the release has to match SHA256SUMS, and SHA256SUMS has to list every one.

set -euo pipefail
tag=$1
folder=$2
repo=${GITHUB_REPOSITORY:?}
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

say() {
  echo "$*" | tee -a "$summary"
}

published=$(gh release view "$tag" -R "$repo" --json assets --jq '.assets[] | "\(.name) \(.digest)"')
for file in "$folder"/*; do
  name=${file##*/}
  [ "$name" != SHA256SUMS ] || { echo "::error::$folder holds a SHA256SUMS, which this script writes"; exit 1; }
  digest=sha256:$(sha256sum "$file" | cut -d ' ' -f 1)
  existing=$(awk -v name="$name" '$1 == name { print $2 }' <<< "$published")
  if [ -z "$existing" ]; then
    gh release upload "$tag" -R "$repo" "$file"
    say "Published $name ($digest)."
  elif [ "$existing" = "$digest" ]; then
    say "$name is already published with the same digest; it is unchanged."
  else
    echo "::error::$name is already published as $existing, and this run has $digest. A published asset is never replaced."
    exit 1
  fi
done

mkdir "$work/old" "$work/new"
if awk '$1 == "SHA256SUMS" { found = 1 } END { exit !found }' <<< "$published"; then
  gh release download "$tag" -R "$repo" -D "$work/old" -p SHA256SUMS
  had_sums=yes
else
  : > "$work/old/SHA256SUMS"
  had_sums=
fi
cp "$work/old/SHA256SUMS" "$work/new/SHA256SUMS"
for file in "$folder"/*; do
  name=${file##*/}
  digest=$(sha256sum "$file" | cut -d ' ' -f 1)
  listed=$(awk -v name="$name" '$2 == name { print $1 }' "$work/old/SHA256SUMS")
  if [ -z "$listed" ]; then
    echo "$digest  $name" >> "$work/new/SHA256SUMS"
  elif [ "$listed" != "$digest" ]; then
    echo "::error::SHA256SUMS lists $name as $listed, and this run has $digest"
    exit 1
  fi
done
if cmp -s "$work/old/SHA256SUMS" "$work/new/SHA256SUMS"; then
  say "SHA256SUMS already lists every asset of this run; it is unchanged."
else
  gh release upload "$tag" -R "$repo" ${had_sums:+--clobber} "$work/new/SHA256SUMS"
  say "SHA256SUMS now also lists:"
  diff "$work/old/SHA256SUMS" "$work/new/SHA256SUMS" | sed -n 's/^> /    /p' | tee -a "$summary" || true
fi

mkdir "$work/check"
gh release download "$tag" -R "$repo" -D "$work/check" -p SHA256SUMS
sort -k 2 "$work/check/SHA256SUMS" > "$work/listed"
gh release view "$tag" -R "$repo" --json assets \
  --jq '.assets[] | select(.name != "SHA256SUMS") | "\(.digest | ltrimstr("sha256:"))  \(.name)"' |
  sort -k 2 > "$work/held"
diff "$work/listed" "$work/held" ||
  { echo "::error::the release's assets and its SHA256SUMS differ (< SHA256SUMS, > the release)"; exit 1; }
say "Every asset of $tag matches SHA256SUMS ($(wc -l < "$work/listed" | tr -d ' ') files)."
