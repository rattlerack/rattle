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

# The commits: `earlier_commit` has the released sources, `script_commit` another macos.sh, and `other` another source.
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
earlier_commit=$(commit earlier)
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
  about 1 "bootstrap $earlier_commit"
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

# With a file for run 5, the files from a Mac are those of runs 3 and 4, of other sources.
cd "$work/repository"
earlier=$PWD/.github/release/from-earlier-runs/5
mkdir "${earlier%/*}"
from_earlier() {
  local run file name
  rm -rf "$RUNS"/[345]
  for run in 3 4 5; do
    put $run start-macos-arm64 rattle antt.shims
    put $run checked checked.tar.gz
    put $run antt-macos-arm64 antt libantt.dylib
    put $run rattle-macos-arm64 rattle
    put $run checked-macos-arm64 checked.tar.gz
    put $run formatter-macos-arm64 rattle-format
    put $run macos-from
    echo $run > "$RUNS/$run/macos-from/run"
    for file in start-macos-arm64/{rattle,antt.shims} checked/checked.tar.gz antt-macos-arm64/{antt,libantt.dylib} rattle-macos-arm64/rattle; do
      echo same > "$RUNS/$run/$file"
    done
    printf '%s=success\n' library compiler-for-macos formatter-for-macos antt-on-macos compiler-on-macos library-on-macos order-on-macos > "$RUNS/$run/jobs"
  done
  about 3 "bootstrap $script_commit"
  about 4 "bootstrap $other"
  about 5 "bootstrap $earlier_commit"
  # Run 5 has nothing from a Mac.
  rm -r "$RUNS"/5/{antt,rattle,checked}-macos-arm64 "$RUNS/5/macos-from"
  for name in antt compiler library order; do job 5 $name-on-macos; done
  cat > "$earlier" << END
# A comment.
run 3 $script_commit antt-on-macos library-on-macos
differs rattle/bootstrap/macos.sh A script.

run 4 $other compiler-on-macos order-on-macos
differs rattle/bootstrap/macos.sh A script.
differs rattle/b Another reason.
says Why this is right.
END
}
# change OLD NEW: in the file for run 5
change() { OLD=$1 NEW=$2 perl -0pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/ or die' "$earlier"; }
from_earlier
gives 5 macos-arm64 "5 3 4"
[ "$(ls "$work/files" | wc -l | tr -d ' ')" = 5 ]
holds checked-macos-arm64.tar.gz "checked.tar.gz of checked-macos-arm64, run 3"
holds rattle-format-macos-arm64 "rattle-format of formatter-macos-arm64, run 5"

# Without that file, or for another run, nothing is less strict.
mv "$earlier" "${earlier%5}6"
refuses 5 macos-arm64 "the job antt-on-macos of run 5 is missing"
rm "${earlier%5}6"
from_earlier
refuses 3 macos-arm64 "run 3 built other sources"

# (a) Just the listed files differ, each with its reason, and the run itself is of these very sources.
change "differs rattle/b Another reason." ""
refuses 5 macos-arm64 "run 4 built other sources"
from_earlier
change "says" "differs antt/a No difference.
says"
refuses 5 macos-arm64 "run 4 built other sources"
from_earlier
change " Another reason." ""
refuses 5 macos-arm64 "$earlier doesn't say why rattle/b makes no difference"
from_earlier
about 5 "bootstrap $script_commit"
refuses 5 macos-arm64 "run 5 built other sources"
from_earlier
change "run 4 $other" "run 4 $script_commit"
refuses 5 macos-arm64 "run 4 isn't one of the bootstrap workflow at commit $script_commit"

# (b) The compiler is the one that the run made for macOS, and so is what the earlier runs started from.
from_earlier
echo other > "$RUNS/4/rattle-macos-arm64/rattle"
refuses 5 macos-arm64 "the compiler of run 4 isn't the one that run 5 made for macOS"
for run in 3 4; do
  for file in rattle antt.shims; do
    from_earlier
    echo other > "$RUNS/$run/start-macos-arm64/$file"
    refuses 5 macos-arm64 "start-macos-arm64 of run $run isn't that of run 5"
  done
  from_earlier
  echo 1 > "$RUNS/$run/macos-from/run"
  refuses 5 macos-arm64 "run $run went on from another run"
done

# (c) The earlier runs have the same AnTT.
for file in antt libantt.dylib; do
  from_earlier
  echo other > "$RUNS/4/antt-macos-arm64/$file"
  refuses 5 macos-arm64 "antt-macos-arm64 of run 4 isn't that of run 3"
done

# (d) The proof results for Linux are the same.
from_earlier
echo other > "$RUNS/5/checked/checked.tar.gz"
refuses 5 macos-arm64 "checked of run 3 isn't that of run 5"

# Every job that counts has passed, and each of the four on a Mac counts from one run.
for job in "5 library" "5 compiler-for-macos" "5 formatter-for-macos" "3 library" "3 antt-on-macos" "3 library-on-macos" \
  "4 antt-on-macos" "4 compiler-on-macos" "4 order-on-macos" "4 compiler-for-macos"; do
  for result in failure ""; do
    from_earlier
    job $job "$result"
    refuses 5 macos-arm64 "the job ${job#* } of run ${job% *} is missing or hasn't passed"
  done
done
from_earlier
job 4 library-on-macos failure
gives 5 macos-arm64 "5 3 4"
for part in " order-on-macos" " compiler-on-macos"; do
  from_earlier
  change "$part" ""
  refuses 5 macos-arm64 "$earlier has to name each of these once"
done
from_earlier
change " order-on-macos" " order-on-macos library-on-macos"
refuses 5 macos-arm64 "$earlier has to name each of these once"
from_earlier
change "says Why this is right." ""
refuses 5 macos-arm64 "$earlier has nothing for the release's notes"
echo "gather.sh: all tests pass"
