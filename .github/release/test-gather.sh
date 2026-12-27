#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Tests gather.sh, in a small repository with a copy of it, and with a stand-in for `gh`, whose runs are folders. It asks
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
  "api repos/example/example/actions/runs/"*) cat "$RUNS/${2##*/}/about" ;;
  "run download") cp -R "$RUNS/$3/$7" "$9" ;;
  *) echo "gh: unexpected: $*" >&2; exit 1 ;;
esac
END
chmod +x "$work/bin/gh"

# The commits: `earlier` has the released sources, `script` another macos.sh, and `other` another source.
git init -q "$work/repository"
cd "$work/repository"
mkdir -p .github/{bootstrap,release} antt rattle/bootstrap x86-model
cp "$here"/../bootstrap/{same-sources.sh,same-trees.sh,only-on-macos} .github/bootstrap
cp "$here/gather.sh" .github/release
script=$PWD/.github/release/gather.sh
commit() { git add -A && git commit -q -m "$1" && git rev-parse HEAD; }
for file in antt/a rattle/b rattle/bootstrap/macos.sh x86-model/c; do echo 1 > $file; done
other=$(commit other)
echo 2 > rattle/b
script_commit=$(commit script)
echo 2 > rattle/bootstrap/macos.sh
earlier=$(commit earlier)
echo released > README
released=$(commit released)

# put RUN ARTIFACT FILE...: each file says where it is from.
put() {
  mkdir -p "$RUNS/$1/$2"
  for file in "${@:3}"; do echo "$file of $2, run $1" > "$RUNS/$1/$2/$file"; done
}
put 1 built rattle antt
put 1 checked checked.tar.gz
put 1 formatter-linux-x86_64 rattle-format
put 1 formatter-macos-arm64 rattle-format
for run in 1 2; do
  put $run rattle-macos-arm64 rattle
  put $run antt-macos-arm64 antt libantt.dylib
  put $run checked-macos-arm64 checked.tar.gz
  put $run macos-from
  echo 1 > "$RUNS/$run/macos-from/run"
done
about() { echo "$2" > "$RUNS/$1/about"; }
# job RUN NAME RESULT, or without a result for a job that the run doesn't have
job() {
  grep -v "^$2=" "$RUNS/$1/jobs" > "$work/jobs" || true
  [ -z "${3:-}" ] || echo "$2=$3" >> "$work/jobs"
  mv "$work/jobs" "$RUNS/$1/jobs"
}
usual() {
  about 1 "bootstrap $earlier"
  about 2 "bootstrap $released"
  printf '%s=success\n' first built compare library formatter compiler-for-macos \
    formatter-for-macos antt-on-macos compiler-on-macos library-on-macos order-on-macos > "$RUNS/1/jobs"
  printf '%s=success\n' antt-on-macos compiler-on-macos library-on-macos order-on-macos > "$RUNS/2/jobs"
}

run() { rm -rf "$work/files"; "$script" "$1" "$2" "$work/files" > "$work/said" 2> "$work/error"; }
gives() {
  run "$1" "$2" || { echo "run $1 should do for $2:"; cat "$work/error"; exit 1; }
  [ "$(cat "$work/said")" = "$3" ] || { echo "it should say $3, and says: $(cat "$work/said")"; exit 1; }
}
refuses() { ! run "$1" "$2" && grep -qF -- "error: $3" "$work/error" || { echo "this should be refused with: $3"; cat "$work/error"; exit 1; }; }
holds() { [ "$(cat "$work/files/$1")" = "$2" ] || { echo "$1 is: $(cat "$work/files/$1")"; exit 1; }; }

# A run of an earlier commit does, if the sources are the same.
usual
gives 1 linux-x86_64 1
[ "$(ls "$work/files" | xargs)" = "antt-linux-x86_64 checked-linux-x86_64.tar.gz rattle-format-linux-x86_64 rattle-linux-x86_64" ]
holds rattle-linux-x86_64 "rattle of built, run 1"
gives 1 macos-arm64 1
holds libantt-macos-arm64.dylib "libantt.dylib of antt-macos-arm64, run 1"

# What was built on a Mac alone takes the formatter from the run before it.
gives 2 macos-arm64 "1 2"
[ "$(ls "$work/files" | wc -l | tr -d ' ')" = 5 ]
holds rattle-macos-arm64 "rattle of rattle-macos-arm64, run 2"
holds rattle-format-macos-arm64 "rattle-format of formatter-macos-arm64, run 1"

# Each job that it takes a file from, or that tested one, has to be there and to have passed. The others don't matter.
for name in built library formatter; do
  for result in failure none ""; do
    usual
    job 1 "$name" "$result"
    refuses 1 linux-x86_64 "the job $name of run 1 is missing or hasn't passed"
  done
done

# A run from nothing compares its folders, and one from a published compiler the programs.
for name in compare same-programs; do
  for result in failure skipped none ""; do
    usual
    job 1 compare skipped
    job 1 "$name" success
    gives 1 linux-x86_64 1
    job 1 "$name" "$result"
    refuses 1 linux-x86_64 "the job compare|same-programs of run 1 is missing or hasn't passed"
  done
done
for name in antt-on-macos compiler-on-macos library-on-macos order-on-macos; do
  for result in failure ""; do
    usual
    job 2 "$name" "$result"
    refuses 2 macos-arm64 "the job $name of run 2 is missing or hasn't passed"
    gives 1 macos-arm64 1
  done
done
for name in compiler-for-macos formatter-for-macos; do
  usual
  job 1 "$name" failure
  refuses 2 macos-arm64 "the job $name of run 1 is missing or hasn't passed"
done
usual
job 1 library-on-macos failure
job 1 "theorems (3)" failure
gives 1 linux-x86_64 1
gives 2 macos-arm64 "1 2"

# What Linux made may be of another macos.sh, and what a Mac made may not.
usual
about 1 "bootstrap $script_commit"
gives 1 linux-x86_64 1
gives 2 macos-arm64 "1 2"
refuses 1 macos-arm64 "run 1 built other sources"
about 1 "bootstrap $other"
refuses 1 linux-x86_64 "run 1 built other sources"
refuses 2 macos-arm64 "run 1 built other sources"
usual
about 2 "bootstrap $other"
refuses 2 macos-arm64 "run 2 built other sources"
about 2 "release $released"
refuses 2 macos-arm64 "run 2 is no run of the bootstrap workflow"
refuses 1x linux-x86_64 "1x is no run's id"
echo "gather.sh: all tests pass"
