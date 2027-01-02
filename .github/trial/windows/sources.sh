#!/usr/bin/env bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# sources.sh PORT OUT: on Linux, writes what the trial's jobs on Windows read: the port's sources as its own test of
# a rebuild wants them, its reference for the library, the programs and the proofs, and the sources of our demo.
# PORT is a checkout of the port. ANTT and RATTLE are its released AnTT and compiler for Linux.
set -euo pipefail
port=$(realpath "$1")
mkdir -p "$2"
out=$(realpath "$2")
here=$(realpath "$(dirname "$0")")

cd "$port/rattle"
install -D "$ANTT" build/cargo/release/antt
(
  source bootstrap/steps.sh
  generate_sources
)
bash tests/windows/self-build/prepare.sh "$out/compiler"
bash tests/windows/compiler/reference.sh "$out/reference"
mkdir "$out/tests"
cp -r tests/windows/self-build tests/windows/compiler "$out/tests"

# Our demo and the three packages below it. They name Linux as their one target, and that line alone goes.
mkdir "$out/demo"
take() {
  git clone --quiet "https://github.com/jowharshamshiri/$1" "$RUNNER_TEMP/$1"
  git -C "$RUNNER_TEMP/$1" checkout --quiet "$2"
  cp -r "$RUNNER_TEMP/$1/src" "$out/demo/$1"
}
take buzztail 2bf421ed604b41ba6a5e3eb71c379bc7807a3032
take hexbite 160c39c19699b8703ca81cee82420f1388f5cf5e
take tincan d7550be7d4c47f071a9a14c064af102702ac819f
git clone --quiet https://github.com/rattlerack/rack "$RUNNER_TEMP/rack"
git -C "$RUNNER_TEMP/rack" checkout --quiet "$RACK"
cp -r "$RUNNER_TEMP/rack/examples/demo/src" "$out/demo/demo"
find "$out/demo" -name '*.rt' -print0 | xargs -0 sed -i '/^#!\[targets("x86_64-linux")\]$/d'
if grep -r 'targets(' "$out/demo"; then echo 'error: a package still names its targets' >&2; exit 1; fi
cp "$here/probe.rt" "$out/demo/probe.rt"
