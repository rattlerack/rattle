#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# verdicts.sh RUN FOLDER: gets the seven verdicts of //compiler:proved, one after the other, those that take the
# most memory last.
#
# RUN is a run of the bootstrap workflow with `proofs`. Its jobs that built the compiler and proved the theorems all
# passed, on the folder rattle/ that this checkout has. The compiler and all that they proved come from there, so
# what is left to prove is the library and the smaller programs. All that it writes lies in FOLDER, which it makes,
# but for rattle/build and rattle/user.bazelrc. It needs 130 GB of disk, 30 GB of memory, gh, zstd and the Bazel of
# rattle/.bazelversion.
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
proved=$(git -C "$root" rev-parse --verify --quiet "$commit:rattle") || fail "this checkout lacks commit $commit, which run $run is of"
[ "$(git -C "$root" rev-parse HEAD:rattle)" = "$proved" ] || fail "rattle/ isn't the same here as in commit $commit, which run $run is of"
[ -z "$(git -C "$root" status --porcelain)" ] || fail "this checkout has changes that aren't committed"

jobs=$(gh api --paginate "repos/$repository/actions/runs/$run/jobs?per_page=100" --jq '.jobs[] | .name + "=" + (.conclusion // "none")')
passed() {
  grep -qxF "$1=success" <<< "$jobs"
}
if passed from; then
  built=built-from
elif passed rest; then
  built=built-usual
else
  fail "neither from nor rest passed in run $run, so it has no compiler"
fi
parts=({1..16} programs)
passed contracts || fail "the job contracts of run $run didn't pass"
for part in "${parts[@]}"; do
  passed "theorems ($part)" || fail "the job theorems ($part) of run $run didn't pass"
done

version=$(cd "$root/rattle" && bazel --version)
[ "$version" = "bazel $(cat "$root/rattle/.bazelversion")" ] || fail "this is $version, and rattle/.bazelversion names another"

mkdir "$folder"
folder=$(cd "$folder" && pwd)
mkdir "$folder/tmp"
export TMPDIR=$folder/tmp

echo "== taking the compiler and the proofs of commit $commit from run $run, $(date -u +%FT%TZ)"
gh run download "$run" -R "$repository" -D "$folder/run/$built" -n "$built"
for name in contracts "${parts[@]/#/theorems-}"; do
  gh run download "$run" -R "$repository" -D "$folder/run/$name" -n "$name"
  zstd -dc "$folder/run/$name"/*.tar.zst | tar -C "$folder" -xf -
  rm "$folder/run/$name"/*.tar.zst
done
du -sh "$folder/cache"

mkdir -p "$root/rattle/build"
install -m 755 "$folder/run/$built/rattle" "$folder/run/$built/antt" "$root/rattle/build"
echo 'build --@rattle//bazel:antt=@rattle//:prebuilt_antt' > "$root/rattle/user.bazelrc"
sha256sum "$root/rattle/build/rattle" "$root/rattle/build/antt"

# Bazel hands out the memory of a machine with 24 GB, whatever this one has. An action that reserves more runs alone.
startup=(--output_base="$folder/output" --host_jvm_args=-Xmx4g)
options=(--define checked=off --define large_theorem_threads=1 --run_validations=false --disk_cache="$folder/cache"
  --local_resources=memory=14000 --local_resources=cpu=8 --curses=no --show_progress_rate_limit=60)
cd "$root/rattle"
trap 'bazel "${startup[@]}" shutdown' EXIT

# These were all proved in the run. If anything is left to do here, Bazel doesn't take the run's results.
python3 ../.github/bootstrap/split_proofs.py largest > "$folder/largest"
bazel "${startup[@]}" build "${options[@]}" --output_groups=theorem --target_pattern_file="$folder/largest" 2>&1 | tee "$folder/taken.log"
summary=$(grep -E '^INFO: [0-9]+ processes?: ' "$folder/taken.log" || echo "Bazel gave no summary")
[[ $summary =~ ^INFO:\ [0-9]+\ processes?:\ [0-9]+\ disk\ cache\ hit,\ [0-9]+\ internal\.$ ]] || fail "the run's proofs weren't taken over: $summary"

python3 ../.github/bootstrap/split_proofs.py verdicts > "$folder/verdicts"
while read -r test; do
  name=${test##*:}
  name=${name%_verdict_test}
  echo "== $name, from $(date -u +%FT%TZ)"
  # The profile has the machine's use of memory over time.
  bazel "${startup[@]}" test "${options[@]}" --profile="$folder/$name.profile.gz" "$test" < /dev/null 2>&1 | tee "$folder/$name.log"
  echo "== $name passed, $(date -u +%FT%TZ)"
done < "$folder/verdicts"
echo "== all $(wc -l < "$folder/verdicts") verdicts passed"
