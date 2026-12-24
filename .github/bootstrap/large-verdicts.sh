#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# large-verdicts.sh RUN FOLDER: gets the verdicts that the hosted runners can't hold, one after the other.
#
# RUN is a run of the bootstrap workflow with `proofs`, all of whose jobs passed, and this checkout is at its commit.
# The compiler and all that the run proved come from there, so little but the verdicts is left to do. All that it
# writes lies in FOLDER, which it makes, but for the build folder of this checkout. The larger verdict takes about
# 27 GB. It needs gh, zstd and the Bazel of rattle/.bazelversion.
set -euo pipefail

[ $# = 2 ] || { awk 'NR > 4 && /^#/ { print substr($0, 3) } /^set/ { exit }' "$0" >&2; exit 2; }
run=$1 folder=$2
root=$(cd "$(dirname "$0")/../.." && pwd)
repository=rattlerack/rattle

read -r commit conclusion < <(gh api "repos/$repository/actions/runs/$run" --jq '.head_sha + " " + (.conclusion // "none")')
if [ "$(git -C "$root" rev-parse HEAD)" != "$commit" ]; then
  echo "error: run $run built commit $commit, and this checkout is at another" >&2
  exit 1
fi
if [ -n "$(git -C "$root" status --porcelain)" ]; then
  echo "error: this checkout has changes that the run didn't have" >&2
  exit 1
fi
if [ "$conclusion" != success ]; then
  echo "error: run $run ended with $conclusion, not success" >&2
  exit 1
fi
version=$(cd "$root/rattle" && bazel --version)
if [ "$version" != "bazel $(cat "$root/rattle/.bazelversion")" ]; then
  echo "error: this is $version, and rattle/.bazelversion names another" >&2
  exit 1
fi

mkdir "$folder"
folder=$(cd "$folder" && pwd)
mkdir "$folder/tmp"
export TMPDIR=$folder/tmp

gh run download "$run" -R "$repository" -D "$folder/run" -p 'built-*' -p contracts -p 'theorems-*' -p verdicts
count=0
for cache in "$folder"/run/*/*.tar.zst; do
  zstd -dc "$cache" | tar -C "$folder" -xf -
  rm "$cache"
  count=$((count + 1))
done
if [ "$count" != 19 ]; then
  echo "error: run $run handed on $count caches, not 19: contracts, 17 parts and the verdicts" >&2
  exit 1
fi

built=$folder/run/built-from
[ -d "$built" ] || built=$folder/run/built-usual
mkdir -p "$root/rattle/build"
install -m 755 "$built/rattle" "$built/antt" "$root/rattle/build"
echo 'build --@rattle//bazel:antt=@rattle//:prebuilt_antt' > "$root/rattle/user.bazelrc"
sha256sum "$root/rattle/build/rattle" "$root/rattle/build/antt"

cd "$root/rattle"
trap 'bazel --output_base="$folder/output" shutdown' EXIT
python3 ../.github/bootstrap/split_proofs.py too-large | while read -r program; do
  name=${program##*:}
  echo "== $name, from $(date -u +%FT%TZ)"
  # The profile has the machine's use of memory over time.
  bazel --output_base="$folder/output" test --define checked=off --define large_theorem_threads=1 \
    --run_validations=false --disk_cache="$folder/cache" --curses=no --show_progress_rate_limit=60 \
    --profile="$folder/$name.profile.gz" "${program}_verdict_test" < /dev/null 2>&1 | tee "$folder/$name.log"
  echo "== $name passed, $(date -u +%FT%TZ)"
done
