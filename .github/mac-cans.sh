#!/bin/bash
# mac-cans.sh OUTPUT: in a tree of the sources that is laid out for macOS, with the prover in build/, proves the demo of
# rack and the three packages below it for macOS, and leaves the program in OUTPUT. A library with a false contract has
# to be refused.
set -euo pipefail
parts=${PARTS:-liar}
rattle=$PWD
output=$1
mkdir -p "$output" ../../cans
cd ../../cans

# take NAME REPOSITORY COMMIT
take() {
  git init -q "$1"
  git -C "$1" fetch -q --depth 1 "https://github.com/$2" "$3"
  git -C "$1" checkout -q FETCH_HEAD
}
take tincan jowharshamshiri/tincan 2c55ac59b9a3f65f012876913b3226a46b741d77
take hexbite jowharshamshiri/hexbite b7936185ed8e884d5439c409833ca522278637c4
take buzztail jowharshamshiri/buzztail 3cbf5f5955563f1eaaf4046c7f3cd008a30e416f
take rack rattlerack/rack HEAD
cp -r rack/examples/demo demo

# Each names Linux alone, and needs a version of its own that names both.
for file in tincan/src/lib.rt hexbite/src/lib.rt buzztail/src/lib.rt demo/src/main.rt; do
  grep -qx '#!\[targets("x86_64-linux")\]' "$file"
  perl -pi -e 's/^#!\[targets\("x86_64-linux"\)\]$/#![targets("x86_64-linux", "aarch64-macos")]/' "$file"
done

cd demo
{
  echo 'module(name = "can.demo")'
  echo 'bazel_dep(name = "rattle")'
  echo "local_path_override(module_name = \"rattle\", path = \"$rattle\")"
  for name in tincan hexbite buzztail; do
    echo "bazel_dep(name = \"can.$name\", repo_name = \"$name\")"
    echo "local_path_override(module_name = \"can.$name\", path = \"../$name\")"
  done
} > MODULE.bazel
grep -vE '^(try-)?import|@rules_rust' "$rattle/.bazelrc" > .bazelrc
{
  echo 'build --@rattle//bazel:antt=@rattle//:prebuilt_antt'
  echo 'common --curses=no --show_progress_rate_limit=60'
  echo "build --define checked=${CHECKED:-off}"
} >> .bazelrc

if [[ $parts == *demo* ]]; then
  bazel build //:demo
  file bazel-bin/demo
  install bazel-bin/demo "$output/demo"
  echo "The demo and its three packages are proved for macOS."
fi

mkdir -p liar/{src,proofs}
echo 'pub from Rattle.core.specs.Lemmas.Auto use auto as default_tactic' > liar/proofs/Lib.antt
{
  echo 'load("@rattle//bazel:rules.bzl", "rattle_library")'
  echo 'rattle_library(name = "liar")'
} > liar/BUILD.bazel
truth='#[total]
pub fn answer() -> u8
    ensures { result ≡ 42 }
{
    42
}'
echo "$truth" > liar/src/lib.rt
bazel build //liar
echo "The library is accepted with a true contract."
echo "${truth/≡ 42/≡ 41}" > liar/src/lib.rt
if bazel build //liar > liar.log 2>&1; then
  echo "error: a false contract was accepted" >&2
  exit 1
fi
grep -A8 '^error' liar.log | head -n 20
grep -qE '^error: `answer` has goals' liar.log
echo "The same library is refused with a false one."
