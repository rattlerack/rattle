#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Tests from-our-mac.sh, in a small repository with a copy of it, and with a stand-in for `gh`, whose runs are folders. It asks
# nothing of GitHub.

set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/runs"
export RUNS=$work/runs PATH=$work/bin:$PATH GITHUB_REPOSITORY=example/example
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test

cat > "$work/bin/gh" << 'END'
#!/bin/bash
# RUNS/ID/about has a run's name and commit, RUNS/ID/jobs its jobs with their results, and RUNS/ID/ARTIFACT its files.
set -euo pipefail
case "$1 $2" in
  "api --paginate") it=${3#repos/example/example/actions/runs/}; cat "$RUNS/${it%%/*}/jobs" ;;
  "api repos/example/example/actions/runs/"*) if [ "$4" = .head_sha ]; then cut -d ' ' -f 2 "$RUNS/${2##*/}/about"; else cat "$RUNS/${2##*/}/about"; fi ;;
  "run download") mkdir -p "$(dirname "$9")"; cp -R "$RUNS/$3/$7" "$9" ;;
  *) echo "gh: unexpected: $*" >&2; exit 1 ;;
esac
END
chmod +x "$work/bin/gh"

# The sources, with this repository's own scripts of the bootstrap. At `old` AnTT was built. Up to `built` only the compiler changed.
git init -q "$work/repository"
cd "$work/repository"
mkdir -p .github/{bootstrap,release/on-our-mac,actions} antt x86-model rattle/{compiler/antt-facade,bootstrap/image,bazel}
cp "$here"/../bootstrap/{same-sources.sh,same-trees.sh,only-on-macos,xcode,pin-xcode.sh} .github/bootstrap
cp -R "$here/../actions/prepare" .github/actions
cp "$here/from-our-mac.sh" .github/release
cp "$here"/../../rattle/bootstrap/{steps.sh,macos.sh} rattle/bootstrap
for file in antt/a x86-model/b rattle/compiler/{c,antt-facade/d} rattle/bootstrap/image/e rattle/bazel/rust.bzl; do echo 1 > $file; done
script=$PWD/.github/release/from-our-mac.sh
commit() { git add -A && git commit -q -m "$1" && git rev-parse HEAD; }
old=$(commit old)
echo 2 > rattle/compiler/c
echo '# A new function.' >> rattle/bootstrap/steps.sh
built=$(commit built)
echo "antt 1 $old" > .github/release/on-our-mac/2
commit released > /dev/null

# results FILE KEY STEP..: an archive of proof results, each with that key.
results() {
  local file=$1 key=$2 step
  rm -rf "$work/pack"
  for step in "${@:3}"; do
    mkdir -p "$work/pack/checked/$key$(basename "$step")/$(dirname "$step")"
    echo "$key" | tee "$work/pack/checked/$key$(basename "$step")/$step" > "$work/pack/checked/$key$(basename "$step")/key"
  done
  tar -C "$work/pack" -czf "$file" checked
}
steps=(bazel/checked_logic/A.oantt library/core/core.contracts library/core/core.contracts.below library/core/core.theorem)
record() { { echo "commit $built, and more"; printf '%s: passed today\n' scripts library order compiler; (cd "$work/made" && shasum -a 256 rattle-macos-arm64 checked-macos-arm64.tar.gz); } > "$work/made/result.txt"; }
usual() {
  rm -rf "$RUNS"/* "$work/made"
  mkdir -p "$RUNS"/1/{start,antt}-macos-arm64 "$RUNS"/2/{start-macos-arm64,formatter-macos-arm64,checked} "$work/made"
  echo "bootstrap $old" > "$RUNS/1/about"
  echo "bootstrap $built" > "$RUNS/2/about"
  echo 'antt-on-macos=success' > "$RUNS/1/jobs"
  printf '%s=success\n' compiler-for-macos formatter-for-macos library > "$RUNS/2/jobs"
  echo shims | tee "$RUNS/1/start-macos-arm64/antt.shims" > "$RUNS/2/start-macos-arm64/antt.shims"
  echo 'the old compiler' > "$RUNS/1/start-macos-arm64/rattle"
  echo 'the compiler' | tee "$RUNS/2/start-macos-arm64/rattle" > "$work/made/rattle-macos-arm64"
  echo antt > "$RUNS/1/antt-macos-arm64/antt"
  echo library > "$RUNS/1/antt-macos-arm64/libantt.dylib"
  echo formatter > "$RUNS/2/formatter-macos-arm64/rattle-format"
  results "$RUNS/2/checked/checked.tar.gz" linux "${steps[@]}"
  results "$work/made/checked-macos-arm64.tar.gz" mac "${steps[@]}"
  record
}
run() { rm -rf "$work/files"; "$script" 2 "$work/made" "$work/files" > "$work/said" 2> "$work/error"; }
gives() { run && [ "$(cat "$work/said")" = "2 1" ] || { echo "this should do: $1"; cat "$work/said" "$work/error"; exit 1; }; }
refuses() {
  ! run && grep -qF -- "error: $1" "$work/error" || { echo "this should be refused with: $1"; cat "$work/error"; exit 1; }
  [ ! -e "$work/files" ] || { echo "a refused release left files"; exit 1; }
}

usual
gives "the usual files"
[ "$(ls "$work/files" | LC_ALL=C sort | xargs)" = "antt-macos-arm64 checked-macos-arm64.tar.gz libantt-macos-arm64.dylib rattle-format-macos-arm64 rattle-macos-arm64" ]
[ "$(cat "$work"/files/{antt,rattle,rattle-format}-macos-arm64 "$work/files/libantt-macos-arm64.dylib" | xargs)" = "antt the compiler formatter library" ]
cmp "$work/files/checked-macos-arm64.tar.gz" "$work/made/checked-macos-arm64.tar.gz"

# Each job counts, on GitHub's machines and on ours.
for job in compiler-for-macos formatter-for-macos library; do
  usual
  sed -i.bak "s/^$job=success/$job=failure/" "$RUNS/2/jobs"
  refuses "the job $job of run 2 is missing or hasn't passed"
done
usual
echo 'antt-on-macos=cancelled' > "$RUNS/1/jobs"
refuses "the job antt-on-macos of run 1 is missing or hasn't passed"
for job in library order compiler; do
  usual
  sed -i.bak "s/^$job: passed.*/$job: not passed/" "$work/made/result.txt"
  refuses "our Mac's job $job hasn't passed"
done

# Its files are those that it says, of this commit, and the compiler is the one from Linux.
usual
sed -i.bak "s/^commit $built/commit $old/" "$work/made/result.txt"
refuses "our Mac's files aren't of commit $built"
usual
echo more >> "$work/made/checked-macos-arm64.tar.gz"
refuses "$work/made/checked-macos-arm64.tar.gz isn't the file that result.txt names"
usual
echo another > "$work/made/rattle-macos-arm64"
record
refuses "our Mac built another compiler than run 2"
usual
results "$work/made/checked-macos-arm64.tar.gz" mac "${steps[@]:0:3}"
record
refuses "our Mac recorded other steps than run 2"

# AnTT is this commit's only if nothing that it is built from differs.
usual
echo others > "$RUNS/1/start-macos-arm64/antt.shims"
refuses "the compiler of run 2 writes other shims"
usual
echo "bootstrap $built" > "$RUNS/1/about"
refuses "run 1 isn't one of the bootstrap workflow at commit $old"
change() {
  "${@:2}"
  usual
  echo "bootstrap $(commit "$1")" > "$RUNS/2/about"
  sed -i.bak "s/^commit [0-9a-f]*/commit $(git rev-parse HEAD)/" "$work/made/result.txt"
  refuses "what AnTT is built from differs since $old"
  git reset -q --hard HEAD~1
}
append() { echo 2 >> "$1"; }
for file in antt/a rattle/compiler/antt-facade/d rattle/bootstrap/image/e rattle/bazel/rust.bzl .github/actions/prepare/action.yml .github/bootstrap/xcode; do
  change "$file" append "$file"
done
change "a function that builds it" sed -i.bak 's/^  cargo_for_antt build --release/  cargo_for_antt build --locked --release/' rattle/bootstrap/steps.sh
change "the step that builds it twice" sed -i.bak 's/^  build_library "\$start\/antt.shims"/  build_library other/' rattle/bootstrap/macos.sh
change "the target" sed -i.bak 's/MACOSX_DEPLOYMENT_TARGET=14.4/MACOSX_DEPLOYMENT_TARGET=15.0/' rattle/bootstrap/steps.sh
usual
gives "the usual files, after all that"

git rm -q .github/release/on-our-mac/2
refuses "there is no "
echo "from-our-mac.sh: all tests pass"
