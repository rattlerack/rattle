#!/usr/bin/env bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# programs.sh RATTLE ANTT OUT: on Linux, with a published compiler, makes the first stage of these sources' compiler, and with
# it the library and some programs for Windows, at the plain level.
set -euo pipefail
given=$(realpath "$1") antt=$(realpath "$2")
mkdir -p "$3"
out=$(realpath "$3")
here=$(realpath "$(dirname "$0")")
cd "$here/../../../rattle"
source bootstrap/steps.sh
install -D "$antt" build/cargo/release/antt
generate_sources
mkdir -p build/first build/linker
compile "$given" build/first compiler/cli/bootstrap
link "$given" build/first bootstrap
compile "$given" build/linker compiler/cli/link_windows
link "$given" build/linker link_windows
first=$PWD/build/first/bootstrap linker=$PWD/build/linker/link_windows

mkdir ../laid
tar --exclude=./build -cf - . | tar -C ../laid -xf -
cd ../laid
lay_out_windows
export TARGET=x86_64-windows
mkdir -p build/std build/programs
compile "$first" build/std library/std

interfaces=()
for crate in core os access heap global alloc std; do
  interfaces+=(--interface build/std/$crate.interface --codegen-interface build/std/$crate.codegen-interface)
done
# program NAME ROOT OPTION...
program() {
  step "$first" build/programs "$1" object --baseline "${interfaces[@]}" "${@:3}" "$2"
  "$linker" link --unproved --target $TARGET --library-crates core,os,access,heap,global,alloc,std \
    --crate-name "$1" --output "$out/$1.exe" build/programs/"$1".object ${objects[@]+"${objects[@]}"} build/std/*.object
}
objects=()
program probe "$here/probe.rt"
for name in grades game_of_life bank rpn word_frequency fraction_arithmetic sequences life; do
  program $name "tests/first_programs/$name/src/main.rt"
  cp "tests/first_programs/$name/expected.txt" "$out/$name.txt"
done

# Our demo and the three packages below it, without the line that names their targets.
take() {
  git clone --quiet "https://github.com/jowharshamshiri/$1" "$RUNNER_TEMP/$1"
  git -C "$RUNNER_TEMP/$1" checkout --quiet "$2"
  sed -i '/^#!\[targets(.*)\]$/d' "$RUNNER_TEMP/$1"/src/*.rt
  local step
  for step in interface codegen-interface object; do
    options=()
    [ $step != object ] || options=(--baseline)
    step "$first" build/programs "$1" $step ${options[@]+"${options[@]}"} "${interfaces[@]}" "${more[@]}" "$RUNNER_TEMP/$1/src/lib.rt"
  done
}
more=()
take buzztail 2bf421ed604b41ba6a5e3eb71c379bc7807a3032
take hexbite 160c39c19699b8703ca81cee82420f1388f5cf5e
for crate in buzztail hexbite; do
  more+=(--interface build/programs/$crate.interface --codegen-interface build/programs/$crate.codegen-interface)
done
take tincan d7550be7d4c47f071a9a14c064af102702ac819f
git clone --quiet https://github.com/rattlerack/rack "$RUNNER_TEMP/rack"
git -C "$RUNNER_TEMP/rack" checkout --quiet 814e8660dc69bf3fca7a19a429944c97ccba58d3
sed '/^#!\[targets(.*)\]$/d' "$RUNNER_TEMP/rack/examples/demo/src/main.rt" > build/programs/main.rt
objects=(build/programs/{buzztail,hexbite,tincan}.object)
program demo build/programs/main.rt --interface build/programs/tincan.interface \
  --codegen-interface build/programs/tincan.codegen-interface
echo Rattle > "$out/demo.txt"
printf 'threads 999000\nfile kept\nnames ["ö ü.txt"]\nmissing true\n' > "$out/probe.txt"
ls -l "$out"
