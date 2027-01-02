# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
# The steps of ../bootstrap.sh. A crate is named by its Bazel label, without the leading slashes.
#
# They run on Linux and, for the compiler's own steps, on macOS, with the shell and the tools that each comes with.
#
# Each compiler runs under $RUN_UNDER, if that is set. That has to let it write only to its stage's folder,
# and end all of its processes before it returns.

export LC_ALL=C PATH=$PWD/build/cargo/release:$PATH
RUSTFLAGS=$(grep -o -- '-C[^"]*' bazel/rust.bzl | xargs)
export RUSTFLAGS
unset CARGO_ENCODED_RUSTFLAGS
if [ "$(uname)" = Darwin ]; then
  rust_target=aarch64-apple-darwin
  export MACOSX_DEPLOYMENT_TARGET=14.4 ZERO_AR_DATE=1
  unset RUSTC_WRAPPER CARGO_TARGET_DIR
else
  rust_target=x86_64-unknown-linux-musl
  export RUSTC_WRAPPER=$PWD/bootstrap/for-musl.sh CARGO_TARGET_DIR=$PWD/build/cargo
fi
# These would choose another antt or optimizer, or other limits than the compiler's.
unset ANTT OPTIMIZER TIME MAX_TYPE_DEPTH SEARCH_DEPTH MAX_MACRO_DEPTH
workspace=build/cargo/image
image=build/cargo/$rust_target/release/image

# How many jobs this machine can run at once.
processors() {
  nproc 2> /dev/null || getconf _NPROCESSORS_ONLN
}

name() {
  echo "${1##*[/:]}"
}

# The file of a crate's root module. A generated one is under build/.
root() {
  ls "${1%:*}"/src/{lib,main}.rt "build/${1%:*}/src/lib.rt" 2> /dev/null || true
}

# A copy of the sources for another system may have a file `deps`, with what the crate needs there alone (lay_over).
dependencies() {
  [ "$1" = library/core ] || echo library/core
  [ ! -e "${1%:*}/deps" ] || cat "${1%:*}/deps"
  awk 'match($0, /^ *(deps = \[)?"\/\//) { it = substr($0, RLENGTH + 1); sub(/".*/, "", it); print it }' "${1%:*}/BUILD.bazel"
}

# lay_over SYSTEM FOLDER...: below these, puts each folder's own files for that system, which it has in one of that name,
# in the place of its usual ones. The file `absent` there names those that the system has none of. This changes the
# sources, so it is for a copy of them.
lay_over() {
  local folder file
  find "${@:2}" -type d -name "$1" | while read -r folder; do
    [ -e "$folder/../BUILD.bazel" ] || continue
    (cd "$folder" && find . \( -type f -o -type l \) ! -name absent) | while read -r file; do
      mkdir -p "$(dirname "$folder/../$file")"
      rm -f "$folder/../$file"
      cp "$folder/$file" "$folder/../$file"
    done
    [ ! -e "$folder/absent" ] || while read -r file; do rm "$folder/../$file"; done < "$folder/absent"
  done
}

# name_target TARGET FOLDER...: adds that target to those of each crate below these that names Linux alone. The sources don't
# name it, since the compiler that a bootstrap starts from may be older than the target. This too is for a copy of them.
name_target() {
  # A link's file is another's too, so the link gets a file of its own, which is what Perl leaves.
  find "${@:2}" \( -type f -o -type l \) -name '*.rt' -print0 |
    TARGET=$1 xargs -0 perl -pi -e 's/^#!\[targets\("x86_64-linux"\)\]$/#![targets("x86_64-linux", "$ENV{TARGET}")]/'
}

# Has a copy of the sources compile for Windows. What std calls of Linux gets its bodies for Windows.
lay_out_windows() {
  lay_over windows library compiler
  perl library/std/windows/calls.pl library/std
  name_target x86_64-windows compiler
}

# write_arm64: has the backend's steps that compile a crate apart write arm64, where they write x86-64, and inline nothing. The baseline
# generator's code for a call is short and for a body is long, so inlining makes the compiler nearly twice as large and hardly faster.
# Only tools/macos-optimizer needs that, so it is for a copy of the sources, after `generate_sources`: the hash there has to stay the
# compiler's.
write_arm64() {
  local codegen=compiler/backend/codegen/src budget=compiler/backend/passes/optimize/src/heuristics/budget.rt file field
  for file in code copies define output; do
    replace_once $codegen/$file.rt 'Processor::X86_64' 'Processor::Aarch64'
  done
  # What stands for a thunk that can't be called: x86-64's `ud2`, and arm64's `brk #0`.
  replace_once $codegen/output.rt 'vec![0x0F, 0x0B]' 'vec![0x00, 0x00, 0x20, 0xD4]'
  for field in 'inlining_fuel: 1500' 'tiny_size: 8' 'hot_size: 80'; do
    replace_once $budget "$field," "${field% *} 0,"
  done
}

# replace_once FILE OLD NEW: fails unless the file has OLD in just one line.
replace_once() {
  [ "$(grep -cF -- "$2" "$1")" = 1 ] || { echo "error: $1 should have one line with $2" >&2; exit 1; }
  OLD=$2 NEW=$3 perl -pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/' "$1"
}

# Lists a crate and all those below it, each after its dependencies.
crates() (
  seen=" "
  visit() {
    local dependency
    seen+="$1 "
    for dependency in $(dependencies "$1"); do
      [[ $seen == *" $dependency "* ]] || visit "$dependency"
    done
    echo "$1"
  }
  visit "$1"
)

# Fails if Cargo has put into this lock file a crate from outside that antt's lacks.
require_same_crates() {
  awk 'NR == FNR { known[$0]; next } /^(source|checksum) / && !($0 in known) { print; found = 1 } END { exit found }' \
    ../antt/Cargo.lock "$1" >&2 || { echo "error: $1 has crates that antt's lock file lacks" >&2; exit 1; }
}

# Cargo hashes a crate's path into its symbols, and that path is relative only inside the workspace. So this
# folder is antt's workspace, by links, with the allocator inside it. Otherwise antt would differ with the
# folder that it is built in.
lay_out_antt() {
  local file
  rm -rf build/cargo/{antt,antt-lock}
  mkdir -p build/cargo/{antt,antt-lock}
  for file in ../antt/*; do ln -s "../../../../antt/${file##*/}" build/cargo/antt; done
  ln -s ../../../bootstrap/image/for-antt build/cargo/antt/allocator
  # antt's stamp has the lock file beside its manifest. This copy changes in the allocator, so it lies apart.
  install -m 644 ../antt/Cargo.lock build/cargo/antt-lock/Cargo.lock
}

# cargo_for_antt COMMAND OPTION... Cargo runs in that folder, whose toolchain file is antt's.
cargo_for_antt() {
  env -C build/cargo/antt cargo "$1" --target $rust_target "${@:2}" \
    --config "resolver.lockfile-path='$PWD/build/cargo/antt-lock/Cargo.lock'" \
    --config "patch.crates-io.mimalloc.path='allocator'"
}

# build_antt OPTION... The executable names its sources by paths that don't depend on the machine.
build_antt() {
  lay_out_antt
  cargo_for_antt build --release --package antt -Zunstable-options --artifact-dir "$PWD/build/cargo/release" \
    -Ztrim-paths --config 'profile.release.trim-paths="all"' "$@"
  require_same_crates build/cargo/antt-lock/Cargo.lock
}

# take_antt FILE: has that antt in place of a new one, with the crates that the image needs.
take_antt() {
  mkdir -p build/cargo/release
  install "$1" build/cargo/release/antt
  lay_out_antt
  cargo_for_antt fetch
  require_same_crates build/cargo/antt-lock/Cargo.lock
}

# Writes the three crates that are computed from other sources. Their build files do the same.
generate_sources() {
  mkdir -p build/compiler/{backend/abi/tables/listings,proving/logic-hashes,cli/source-hash}/src
  {
    cat compiler/backend/abi/tables/listings/line.rt
    antt nf --whole --no-cache compiler/backend/abi/tables/assembly/src/Print.antt text | tr -d '"'
  } > build/compiler/backend/abi/tables/listings/src/lib.rt
  hash_logic | compiler/proving/logic-hashes/quote.sh > build/compiler/proving/logic-hashes/src/lib.rt
  hash_compiler | compiler/cli/source-hash/quote.sh > build/compiler/cli/source-hash/src/lib.rt
}

# Every stage puts this hash in the files that it writes, and takes a file with its own hash at its word. So the hash covers
# the sources of AnTT and of the facade over it too, without their tests.
# compiler/cli/BUILD.bazel hashes the same files.
hash_compiler() {
  local crate folders=()
  for crate in $(crates compiler/cli/rattle | grep -v cli/source-hash); do
    folders+=("$(dirname "$(root "$crate")")")
  done
  {
    find "${folders[@]}" -name '*.rt'
    find compiler/antt-facade/src -name '*.rs'
    find ../antt/Cargo.* ../antt/{crates,kernels} \( -name examples -o -name tests \) -prune -o \
      \( -name '*.antt' -o -name '*.rs' -o -name 'Cargo.*' \) -print
  } | bazel/hash_sources.sh
}

# The license header of a file of the model of x86, if it has one. The locks' sums leave it out, so it has only comments.
model_header() {
  awk '(NR == 1 && !/^-- Copyright /) || !/^--( [^\r]*)?$/ { exit }
    { header = header $0 "\n" }
    /^-- (SPDX-License-Identifier: |Modified by )/ { printf "%s", header; exit }' "${X86_MODEL:-../x86-model}/$1"
}

model_body() {
  tail -n +$(($(model_header "$1" | wc -l) + 1)) "${X86_MODEL:-../x86-model}/$1"
}

# write_call_table FOLDER. It has to write the same modules as logic/linux/table/call_table.bzl,
# so it keeps their license headers beside that folder, in HEADERS.
write_call_table() {
  local sum file module parent part
  while read -r sum file; do
    module=${file#*/*/*/}
    mkdir -p "$(dirname "$1/$module")"
    { echo "$module:"; model_header "$file"; echo; } >> "$1/../HEADERS"
    model_body "$file" > "$1/$module"
    [ "$(sha256sum < "$1/$module" | cut -d ' ' -f 1)" = "$sum" ] ||
      { echo "$file in the model of x86 differs from logic/linux/table/model.lock" >&2; exit 1; }
    perl -pi -e 's/\bX86(User)?\.([A-Z])/RattleCallTable.$2/g' "$1/$module"
  done < logic/linux/table/model.lock

  for module in $(cut -d / -f 4- logic/linux/table/model.lock); do
    parent=$1
    for part in $(tr / ' ' <<< "${module%.antt}"); do
      [ -e "$parent.antt" ] || grep -qsx "pub mod $part" "$parent/Lib.antt" || echo "pub mod $part" >> "$parent/Lib.antt"
      parent+=/$part
    done
  done
}

# Prints the folder and the name of each library of //bazel:stated_logic, with dependencies first.
logic_folders() {
  awk 'NR == FNR { if (/^TARGETS_CALLS = /) wanted = 1; if (wanted) calls = calls $0 "\n"; if (/}$/) wanted = 0; next }
      /[|] TARGETS_CALLS [|]/ { printf "%s", calls }
      { print }' bazel/target.bzl bazel/BUILD.bazel |
    awk '/name = "(compiler|stated)_logic"/, /^\)/ {
      if (split($0, words, "\"") != 5 || words[2] !~ /^\/\//) next
      folder = substr(words[2], 3)
      sub(/^antt:std/, "antt/lib", folder); sub(/^antt:native/, "antt/lib/native", folder)
      sub(/^antt:reals/, "antt/lib/reals", folder); sub(/^antt:/, "antt/port/", folder)
      sub(/^logic\/linux\/table/, "build/call-table", folder)
      print folder, words[4] }'
}

# Lists those libraries with their hashes. It fails if it finds none.
hash_logic() {
  local folder library files
  rm -rf build/call-table
  write_call_table build/call-table/src

  logic_folders | grep . |
    while read -r folder library; do
      files=$(cd "$folder/src" && find -L . -name '*.antt' | cut -c 3- | sort)
      bash bazel/hash_library.sh "$library" "$folder/src" $files
    done
}

# compile_with_antt OUTPUT. Each job takes up to 4 GiB.
compile_with_antt() {
  local crate dependency fit
  for crate in $(crates compiler/cli/bootstrap); do
    echo "$(name "$crate") $PWD/$(root "$crate")" $(for dependency in $(dependencies "$crate"); do name "$dependency"; done)
  done > "$1.crates"

  fit=$(awk '/^MemAvailable/ { print ($2 < 4.3e6 ? 1 : int($2 / 4.3e6)) }' /proc/meminfo)
  JOBS=${JOBS:-$((fit < $(processors) ? fit : $(processors)))} WORK=$PWD/$1.work SKIPPED=$PWD/bootstrap/skipped UNCOMPILED=$PWD/bootstrap/uncompiled \
    reference/stage0/stage0.sh --unproved "$1.crates" "$1"
}

# A compiler may be hostile, so a link or a folder that it left is never moved, copied or followed.
require_plain_files() {
  local file
  for file; do
    [ -f "$file" ] && [ ! -L "$file" ] || { echo "error: $file is not a plain file" >&2; exit 1; }
  done
}

# step COMPILER FOLDER CRATE STEP ARGUMENT.. It is for this machine, unless $TARGET names another target. With JOBS=1
# it has one thread.
step() {
  local alone=
  [ "${JOBS:-}" != 1 ] || alone="--threads 1"
  ${RUN_UNDER:-} "$1" "$4" $alone ${TARGET:+--target "$TARGET"} --library-crates core,os,access,heap,global,alloc,std \
    --crate-name "$(name "$3")" --output "$2/$(name "$3").$4" "${@:5}"
}

# source_step COMPILER FOLDER CRATE STEP
source_step() {
  local dependency options=()
  for dependency in $(dependencies "$3"); do
    dependency=$2/$(name "$dependency")
    options+=(--interface "$dependency.interface" --codegen-interface "$dependency.codegen-interface")
  done
  [ "$4" != object ] || options+=(--baseline)
  step "$@" ${options[@]+"${options[@]}"} "$(root "$3")"
}

# compile COMPILER FOLDER CRATE [STEP]. Each crate waits only for the interfaces of those before it. With JOBS=1 no two
# steps run at once.
compile() {
  local crate job jobs=()
  for crate in $(crates "$3"); do
    echo "  $(name "$crate")"
    if [ "${JOBS:-}" = 1 ]; then
      source_step "$1" "$2" "$crate" interface
      source_step "$1" "$2" "$crate" codegen-interface
      source_step "$1" "$2" "$crate" "${4:-object}"
      continue
    fi
    [ ${#jobs[@]} -lt "${JOBS:-$(processors)}" ] || { wait "${jobs[0]}"; jobs=("${jobs[@]:1}"); }
    source_step "$1" "$2" "$crate" "${4:-object}" &
    jobs+=($!)
    source_step "$1" "$2" "$crate" interface &
    source_step "$1" "$2" "$crate" codegen-interface
    wait $!
  done
  for job in ${jobs[@]+"${jobs[@]}"}; do wait "$job"; done
}

# compile_with_prover COMPILER FOLDER. It also writes the two files that the image needs.
compile_with_prover() {
  compile "$@" compiler/cli/rattle
  source_step "$@" compiler/antt shims
  step "$@" rattle imports "$2"/*.object
}

# optimize COMPILER FOLDER [-O3]. It compiles the whole compiler, by default as a dev build.
optimize() {
  optimize_program "$1" "$2" compiler/cli/rattle "${@:3}"
}

# optimize_program COMPILER FOLDER CRATE [-O3]. It compiles a program with all the crates below it. If $OPTIMIZER is set, that
# program writes the objects in place of the compiler, as tools/macos-optimizer does for macOS.
optimize_program() {
  local crate job jobs=()
  compile "$1" "$2" "$3" bodies

  for crate in $(crates "$3"); do
    [ ${#jobs[@]} -lt "${JOBS:-$(processors)}" ] || { wait "${jobs[0]}"; jobs=("${jobs[@]:1}"); }
    optimize_crate "${OPTIMIZER:-$1}" "$2" "$crate" "${@:4}" &
    jobs+=($!)
  done
  for job in "${jobs[@]}"; do wait "$job"; done
}

# optimize_crate COMPILER FOLDER CRATE [-O3]. A crate may inline any function below it.
optimize_crate() {
  local below inputs=() own=$2/$(name "$3")
  for below in $(crates "$3" | grep -vx -- "$3"); do
    inputs+=("$2/$(name "$below").bodies")
  done
  step "$1" "$2" "$3" object "${@:4}" "$own.bodies" ${inputs[@]+"${inputs[@]}"} 2>&1 | awk '!/no theorem covers it/' >&2
}

# Cargo hashes a crate's path into its symbols, and that path is relative only inside the workspace.
# So this links antt into one. The lock file gives it the same versions of crates as antt has.
lay_out_image() {
  mkdir -p $workspace/allocator
  install -m 644 bootstrap/image/{Cargo.toml,*.rs} ../antt/Cargo.lock $workspace
  install -m 644 bootstrap/image/allocator/locks.rs $workspace/allocator
  ln -sfn ../../../../antt $workspace/antt
  ln -sfn ../../../compiler/antt-facade $workspace/facade
}

# From stage 2 on they share one image. So that everyone's is the same, it gets none of the caller's
# variables. Cargo still reads its configuration files.
build_image() {
  lay_out_image
  require_plain_files build/stage2/{antt.shims,rattle.imports}
  cp build/stage2/{antt.shims,rattle.imports} $workspace
  env -i -C ../antt PATH="$PATH" HOME="$HOME" ${CARGO_HOME:+"CARGO_HOME=$CARGO_HOME"} ${RUSTUP_HOME:+"RUSTUP_HOME=$RUSTUP_HOME"} \
    RUSTFLAGS="$RUSTFLAGS" RUSTC_WRAPPER="$RUSTC_WRAPPER" \
    cargo rustc --release --offline --target $rust_target --target-dir "$CARGO_TARGET_DIR" \
    --manifest-path "$PWD/$workspace/Cargo.toml" --bin image -- -Lnative=. -Clink-arg=--build-id=sha1
  require_same_crates $workspace/Cargo.lock
}

# build_library SHIMS: on macOS, builds antt and the facade over it as build/cargo/release/libantt.dylib, which the compiler
# loads from its own folder. SHIMS is what the step `shims` wrote.
build_library() {
  rm -rf $workspace
  mkdir -p $workspace/{allocator,facade}
  install -m 644 bootstrap/image/{for-macos/Cargo.toml,for-macos/lib.rs,allocator.rs} $workspace
  install -m 644 ../antt/{Cargo.lock,rust-toolchain.toml} $workspace
  install -m 644 bootstrap/image/allocator/locks.rs $workspace/allocator
  install -m 644 bootstrap/image/for-macos/facade.toml $workspace/facade/Cargo.toml
  install -m 644 "$1" $workspace/antt.shims
  ln -s ../../../../antt $workspace/antt
  ln -s ../../../../compiler/antt-facade/src $workspace/facade/src
  RUSTFLAGS="$RUSTFLAGS -Clink-arg=-Wl,-install_name,@executable_path/libantt.dylib" \
    env -C $workspace cargo build --release --target $rust_target \
    -Zunstable-options --artifact-dir "$PWD/build/cargo/release"
  require_same_crates $workspace/Cargo.lock
}

# link COMPILER FOLDER NAME OPTION..
link() {
  step "$1" "$2" "$3" link --unproved "${@:4}" "$2"/*.object
  require_plain_files "$2/$3.link"
  # Into a folder of that name, or one that a link of that name leads to, it would leave the stage's.
  [ ! -d "$2/$3" ] || { echo "error: $2/$3 is a folder" >&2; exit 1; }
  mv -f "$2/$3.link" "$2/$3"
  chmod +x "$2/$3"
}
