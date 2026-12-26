#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Tests gather.sh with a stand-in for `gh`, whose runs are folders. It asks nothing of GitHub.

set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd)/gather.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/runs" "$work/trees"
export RUNS=$work/runs TREES=$work/trees PATH=$work/bin:$PATH GITHUB_REPOSITORY=example/example GITHUB_SHA=released

cat > "$work/bin/gh" << 'END'
#!/bin/bash
# RUNS/ID/about has a run's name, commit and result, and RUNS/ID/ARTIFACT its files. TREES/COMMIT has a commit's trees.
set -euo pipefail
case "$1 $2" in
  "api repos/example/example/actions/runs/"*) cat "$RUNS/${2##*/}/about" ;;
  "api repos/example/example/git/trees/"*) cat "$TREES/${2##*/}" ;;
  "run download") cp -R "$RUNS/$3/$7" "$9" ;;
  *) echo "gh: unexpected: $*" >&2; exit 1 ;;
esac
END
chmod +x "$work/bin/gh"

printf '%s\n' 'antt 1' 'rattle 2' 'x86-model 3' | tee "$TREES/released" > "$TREES/earlier"
printf '%s\n' 'antt 1' 'rattle 4' 'x86-model 3' > "$TREES/other"

# put RUN ARTIFACT FILE...: each file says where it is from.
put() {
  mkdir -p "$RUNS/$1/$2"
  for file in "${@:3}"; do echo "$file of $2, run $1" > "$RUNS/$1/$2/$file"; done
}
put 1 built-usual rattle antt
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
usual() { about 1 "bootstrap earlier success"; about 2 "bootstrap released success"; }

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
holds rattle-linux-x86_64 "rattle of built-usual, run 1"
gives 1 macos-arm64 1
holds libantt-macos-arm64.dylib "libantt.dylib of antt-macos-arm64, run 1"

# What was built on a Mac alone takes the formatter from the run before it.
gives 2 macos-arm64 "1 2"
[ "$(ls "$work/files" | wc -l | tr -d ' ')" = 5 ]
holds rattle-macos-arm64 "rattle of rattle-macos-arm64, run 2"
holds rattle-format-macos-arm64 "rattle-format of formatter-macos-arm64, run 1"

about 2 "bootstrap other success"
refuses 2 macos-arm64 "run 2 built other sources"
about 2 "bootstrap released failure"
refuses 2 macos-arm64 "run 2 hasn't passed: failure"
about 2 "release released success"
refuses 2 macos-arm64 "run 2 is no run of the bootstrap workflow"
usual
about 1 "bootstrap other success"
refuses 1 linux-x86_64 "run 1 built other sources"
refuses 2 macos-arm64 "run 1 built other sources"
about 1 "bootstrap earlier in_progress"
refuses 2 macos-arm64 "run 1 hasn't passed: in_progress"
refuses 1x linux-x86_64 "1x is no run's id"
echo "gather.sh: all tests pass"
