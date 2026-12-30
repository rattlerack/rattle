#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# from-our-mac.sh RUN MADE FOLDER: puts a release for macOS into FOLDER, as gather.sh does, where a Mac of our own did the jobs that
# the bootstrap workflow has on a Mac, since GitHub had none free. It prints the runs that the other files are from.
#
# RUN is a run of that workflow on the sources that are checked out here, which made the compiler for macOS and the formatter on
# Linux. MADE is what our Mac made of them:
#   rattle-macos-arm64            the compiler, built there twice, each time to the same bytes
#   checked-macos-arm64.tar.gz    the proof results of the logic and the library
#   result.txt                    `commit COMMIT, ..`, then `JOB: passed ..` for library, order and compiler, and the SHA-256 of both files
#
# AnTT isn't built there, since Apple's linker and SDK go into it, and our Mac has others than the workflow pins. The file
# `on-our-mac/RUN` names an earlier run that built it: `antt ID COMMIT`. Nothing that AnTT is built from may differ since that commit.

set -euo pipefail
export LC_ALL=C
[ $# = 3 ] || { echo "usage: $0 RUN MADE FOLDER" >&2; exit 2; }
run=$1 made=$2 folder=$3
here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "error: $*" >&2; exit 1; }
sum() { shasum -a 256 "$1" | cut -d ' ' -f 1; }
# take RUN ARTIFACT
take() { gh run download "$1" -R "$GITHUB_REPOSITORY" -n "$2" -D "$work/$1/$2"; }

named=$here/on-our-mac/$run
[ -f "$named" ] || fail "there is no $named"
read -r word antt_run antt_commit <<< "$(grep -v '^#' "$named")"
[[ $word = antt && $antt_run =~ ^[0-9]+$ && $antt_commit =~ ^[0-9a-f]{40}$ ]] || fail "$named has to say \`antt ID COMMIT\`"

"$here/../bootstrap/same-sources.sh" "$run" exactly compiler-for-macos formatter-for-macos library >&2
for artifact in start-macos-arm64 formatter-macos-arm64 checked; do take "$run" $artifact; done

# --- AnTT, of the earlier run ---
[ "$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$antt_run" --jq '[.name, .head_sha] | join(" ")')" = "bootstrap $antt_commit" ] ||
  fail "run $antt_run isn't one of the bootstrap workflow at commit $antt_commit"
gh api --paginate "repos/$GITHUB_REPOSITORY/actions/runs/$antt_run/jobs?per_page=100" --jq '.jobs[] | .name + "=" + (.conclusion // "none")' > "$work/jobs"
grep -qx 'antt-on-macos=success' "$work/jobs" || fail "the job antt-on-macos of run $antt_run is missing or hasn't passed"
git -C "$top" cat-file -e "$antt_commit^{commit}" 2> /dev/null || git -C "$top" fetch --quiet origin "$antt_commit"

# what_antt_is_built_from COMMIT: the files, and those parts of the bootstrap's two scripts that build it on a Mac.
what_antt_is_built_from() {
  local path part text
  for path in antt rattle/compiler/antt-facade rattle/bootstrap/image rattle/bazel/rust.bzl .github/actions/prepare .github/bootstrap/xcode .github/bootstrap/pin-xcode.sh; do
    text=$(git -C "$top" ls-tree "$1" -- "$path")
    [ -n "$text" ] || fail "commit $1 has no $path"
    echo "$text"
  done
  for part in lay_out_antt cargo_for_antt build_antt build_library require_same_crates 'RUSTFLAGS=' 'if \[ "\$\(uname\)" = Darwin'; do
    text=$(git -C "$top" show "$1:rattle/bootstrap/steps.sh" | part_of "$part")
    [ -n "$text" ] || fail "rattle/bootstrap/steps.sh of $1 has no $part"
    echo "$text"
  done
  text=$(git -C "$top" show "$1:rattle/bootstrap/macos.sh" | part_of antt_in)
  [ -n "$text" ] || fail "rattle/bootstrap/macos.sh of $1 has no antt_in"
  echo "$text"
}
# part_of NAME: of a script on the standard input, the function of that name, the block that starts with it, or the line.
part_of() {
  PART=$1 awk '
    !on && !done && $0 ~ "^" ENVIRON["PART"] { on = 1; line = ENVIRON["PART"] ~ /=$/ }
    on { print }
    on && (line || /^[})]$/ || /^fi$/) { on = 0; done = 1 }'
}
what_antt_is_built_from "$antt_commit" > "$work/then"
what_antt_is_built_from HEAD > "$work/now"
diff "$work/then" "$work/now" >&2 || fail "what AnTT is built from differs since $antt_commit, so run $antt_run's isn't this commit's"
# The shims of its library are the one part that the compiler writes.
take "$antt_run" start-macos-arm64
cmp "$work/$antt_run/start-macos-arm64/antt.shims" "$work/$run/start-macos-arm64/antt.shims" >&2 ||
  fail "the compiler of run $run writes other shims for AnTT's library than run $antt_run had"
take "$antt_run" antt-macos-arm64

# --- What our Mac made ---
commit=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" --jq .head_sha)
[ -f "$made/result.txt" ] || fail "$made has no result.txt"
grep -q "^commit $commit," "$made/result.txt" || fail "our Mac's files aren't of commit $commit"
for job in library order compiler; do
  grep -q "^$job: passed " "$made/result.txt" || fail "our Mac's job $job hasn't passed"
done
for file in rattle-macos-arm64 checked-macos-arm64.tar.gz; do
  [ -f "$made/$file" ] && grep -qxF "$(sum "$made/$file")  $file" "$made/result.txt" || fail "$made/$file isn't the file that result.txt names"
done
cmp "$made/rattle-macos-arm64" "$work/$run/start-macos-arm64/rattle" >&2 || fail "our Mac built another compiler than run $run"

# The same steps are recorded as on Linux. Each has another key, by which its folder is named.
steps() {
  tar -tzf "$1" > "$work/list"
  awk -F / 'NF > 3 && $NF != "" && $NF != "key" { name = $3 "/" $4; if ($3 == "library") { file = $NF; sub(/\.(below|layouts|records)$/, "", file); sub(/\.rtc$/, ".rti", file); name = name "/" file } print name }' "$work/list" | sort -u
}
steps "$work/$run/checked/checked.tar.gz" > "$work/on-linux"
steps "$made/checked-macos-arm64.tar.gz" > "$work/on-mac"
[ -s "$work/on-linux" ] || fail "run $run recorded no step"
diff "$work/on-linux" "$work/on-mac" >&2 || fail "our Mac recorded other steps than run $run (< on Linux alone, > on the Mac alone)"

mkdir -p "$folder"
install -m 755 "$made/rattle-macos-arm64" "$folder/rattle-macos-arm64"
install -m 755 "$work/$antt_run/antt-macos-arm64/antt" "$folder/antt-macos-arm64"
install -m 755 "$work/$antt_run/antt-macos-arm64/libantt.dylib" "$folder/libantt-macos-arm64.dylib"
install -m 755 "$work/$run/formatter-macos-arm64/rattle-format" "$folder/rattle-format-macos-arm64"
install -m 644 "$made/checked-macos-arm64.tar.gz" "$folder/checked-macos-arm64.tar.gz"
echo "$run $antt_run"
