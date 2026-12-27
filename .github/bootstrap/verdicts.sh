#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# verdicts.sh RUN FOLDER: gets the seven verdicts of //compiler:proved, one after the other, those that take the
# most memory last.
#
# RUN is a run of the bootstrap workflow with `proofs`. Its jobs that built the compiler and proved the theorems all
# passed, on the sources that this checkout has, but for the files that `only-on-macos` lists. The compiler and all that
# they proved come from there, so what is left to prove is the library and the programs' own crates. If a proof step read one
# of those files after all, the run's result wouldn't be taken for it, and this fails. All that it writes lies in FOLDER, but for
# rattle/build and rattle/user.bazelrc. If FOLDER is there from an earlier start with the same RUN, it goes on from
# what that finished.
#
# It needs 30 GB of memory, gh, zstd, the Bazel of rattle/.bazelversion, and about 200 GB of disk: the run's proofs
# unpack to 72 GB, and Bazel copies those that it reads.
set -euo pipefail

[ $# = 2 ] || { awk 'NR > 4 && /^#/ { print substr($0, 3) } /^set/ { exit }' "$0" >&2; exit 2; }
run=$1 folder=$2
root=$(cd "$(dirname "$0")/../.." && pwd)
repository=rattlerack/rattle

fail() {
  echo "error: $1" >&2
  exit 1
}

commit=$(gh api "repos/$repository/actions/runs/$run" --jq .head_sha)
"$root/.github/bootstrap/same-trees.sh" "$commit" but-for-macos || fail "run $run is of commit $commit, which doesn't do here"
[ -z "$(git -C "$root" status --porcelain)" ] || fail "this checkout has changes that aren't committed"

jobs=$(gh api --paginate "repos/$repository/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | .name + "=" + (.conclusion // "none")')
passed() {
  grep -qxF "$1=success" <<< "$jobs"
}
if passed from; then
  built=built-from
elif passed "rest (usual, src)"; then
  built=built-usual
else
  fail "neither from nor rest passed in run $run, so it has no compiler"
fi
parts=({1..16})
passed contracts || fail "the job contracts of run $run didn't pass"
for part in "${parts[@]}"; do
  passed "theorems ($part)" || fail "the job theorems ($part) of run $run didn't pass"
done

version=$(cd "$root/rattle" && bazel --version)
[ "$version" = "bazel $(cat "$root/rattle/.bazelversion")" ] || fail "this is $version, and rattle/.bazelversion names another"

if [ -e "$folder" ]; then
  [ "$(cat "$folder/of" 2> /dev/null)" = "$run $commit" ] || fail "$folder isn't from an earlier start with run $run"
else
  mkdir "$folder"
  echo "$run $commit" > "$folder/of"
fi
folder=$(cd "$folder" && pwd)
mkdir -p "$folder/tmp" "$folder/run"
export TMPDIR=$folder/tmp

# take NAME: downloads one of the run's artifacts, if an earlier start didn't finish that.
take() {
  local into=$folder/run/$1
  [ ! -e "$into.done" ] || return 0
  rm -rf "$into"
  gh run download "$run" -R "$repository" -D "$into" -n "$1"
  if [ "$1" != "$built" ]; then
    zstd -dc "$into"/*.tar.zst | tar -C "$folder" -xf -
    rm "$into"/*.tar.zst
  fi
  touch "$into.done"
}

echo "== taking the compiler and the proofs of commit $commit from run $run, $(date -u +%FT%TZ)"
for name in "$built" contracts "${parts[@]/#/theorems-}"; do
  take "$name"
done
# What the cache answers with now is all the run's.
[ -e "$folder/given" ] || { (cd "$folder" && find cache/ac -type f | sort) > "$folder/given.new"; mv "$folder/given.new" "$folder/given"; }
du -sh "$folder/cache"

mkdir -p "$root/rattle/build"
install -m 755 "$folder/run/$built/rattle" "$folder/run/$built/antt" "$root/rattle/build"
echo 'build --@rattle//bazel:antt=@rattle//:prebuilt_antt' > "$root/rattle/user.bazelrc"
sha256sum "$root/rattle/build/rattle" "$root/rattle/build/antt"

# Bazel hands out the memory of a machine with 24 GB, whatever this one has. An action that reserves more runs alone.
startup=(--output_base="$folder/output" --host_jvm_args=-Xmx4g)
options=(--define checked=off --define large_theorem_threads=1 --run_validations=false --disk_cache="$folder/cache"
  --local_resources=memory=14000 --local_resources=cpu=8 --curses=no --show_progress_rate_limit=60 --noslim_profile)
cd "$root/rattle"
trap 'bazel "${startup[@]}" shutdown' EXIT

# The run proved all of these. If one is proved here, Bazel doesn't take the run's results, and the verdicts would take
# many hours more. AnTT's crates are compiled here all the same, since the machine's C compiler counts among what they are made of.
if [ ! -e "$folder/taken" ]; then
  # An earlier start may have left proofs of its own, which would now look like the run's.
  [ ! -e "$folder/output" ] || bazel "${startup[@]}" clean --expunge
  (cd "$folder" && find cache/ac -type f | sort | comm -13 given - | xargs rm -f)
  python3 ../.github/bootstrap/split_proofs.py theorems 1 1 > "$folder/theorems"
  bazel "${startup[@]}" build "${options[@]}" --profile="$folder/taken.profile.gz" --target_pattern_file="$folder/theorems" 2>&1 | tee "$folder/taken.log"
  python3 ../.github/bootstrap/proved_here.py "$folder/taken.profile.gz" "$folder/taken.log" > "$folder/proved-again"
  [ ! -s "$folder/proved-again" ] || { cat "$folder/proved-again" >&2; fail "the run's proofs weren't all taken over"; }
  touch "$folder/taken"
fi
echo "== the proofs of all $(wc -l < "$folder/theorems") theorem tests come from the run"

python3 ../.github/bootstrap/split_proofs.py verdicts > "$folder/verdicts"
while read -r test; do
  name=${test##*:}
  name=${name%_verdict_test}
  echo "== $name, from $(date -u +%FT%TZ)"
  # The profile has the machine's use of memory over time.
  bazel "${startup[@]}" test "${options[@]}" --profile="$folder/$name.profile.gz" "$test" < /dev/null 2>&1 | tee "$folder/$name.log"
  echo "== $name passed, $(date -u +%FT%TZ). Proved here for it:"
  python3 ../.github/bootstrap/proved_here.py "$folder/$name.profile.gz" "$folder/$name.log"
done < "$folder/verdicts"
echo "== all $(wc -l < "$folder/verdicts") verdicts passed"
du -sh "$folder"
