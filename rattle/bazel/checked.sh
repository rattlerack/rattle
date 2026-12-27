#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
# Takes MODE BIN REPOSITORY COMPILER INPUTS OUTPUTS COMMAND FOLDER ARGUMENT.., where COMPILER,
# INPUTS and OUTPUTS list files. REPOSITORY is Bazel's name for this workspace, which is empty unless another module is the root.
#
# FOLDER holds a step's outputs under a hash of the compiler, the arguments and every input. It leaves
# out the command and the environment, which the rules fix.
#
# MODE is take, record or reuse=KEPT:.., where each KEPT is another such folder. The last takes the outputs from the
# first of those that has them, and leaves its name in FOLDER/KEY.taken, or else records them in FOLDER.
#
# It runs on Linux and on macOS, whose bash is 3.2. There a command substitution doesn't inherit `set -e`.
set -euo pipefail
# macOS's sha256sum is in /sbin.
export LC_ALL=C PATH=$PATH:/sbin

mode=$1 bin=$2 repository=$3 compiler=$4 inputs=$5 outputs=$6 command=$7 folder=$8
shift 8

# Prints each word with its paths as they are when this workspace is the root, and with BIN for Bazel's
# output folder, whose name depends on options that no proof reads.
portable() {
  # macOS's bash would end a pattern at a slash that is written in it.
  local word own="external/$repository/" below="external/$repository+" folder="$bin/" short=BIN/ others=external/+
  for word; do
    word=${word//"$own"/}
    word=${word//"$below"/$others}
    word=${word//"$folder"/$short}
    printf '%s\0' "$word"
  done
}

while IFS= read -r input; do
  input=${input#"$bin/"}
  case ${input#?} in
    *"external/$repository/"* | *"external/$repository+"*)
      echo "$input" >&2
      echo "error: that input's path would get another's hash" >&2
      exit 1 ;;
  esac
done < "$inputs"

if printf '%s\n' "$@" | grep -F BIN/ >&2; then
  echo "error: that argument would get another's hash" >&2
  exit 1
fi

listed=$(set -e; tr '\n' '\0' < "$inputs" | xargs -0 sha256sum --)
compilers=$(set -e; while IFS= read -r file; do sha256sum < "$file"; done < "$compiler")
sums=()
while IFS= read -r sum; do sums+=("$sum"); done <<< "$listed"
key=$(set -e; { echo "$compilers"; portable $# "$@"; portable "${sums[@]}" | sort -z; } | sha256sum)
key=${key%% *}
entry=$folder/$key.tar

bin+=${repository:+/external/$repository}
results=()
while IFS= read -r result; do results+=("${result#"$bin/"}"); done < "$outputs"

# Only files and folders, with names that stay below the folder that they are unpacked in.
has_only_files() {
  local members names
  members=$(tar -tvf "$entry") && names=$(tar -Ptf "$entry") &&
    ! grep -q '^[^-d]' <<< "$members" && ! grep -qE '^/|(^|/)\.\.(/|$)' <<< "$names"
}

# pack LAST: makes the entry of the results, and of the key in the folder LAST.
pack() {
  local result
  if [[ $(tar --version) == *GNU* ]]; then
    tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --mode=u=rwX,go=rX,a-st --hard-dereference \
      -cf "$entry" -C "$bin" "${results[@]}" -C "$1" key
    return
  fi
  # macOS's tar takes a file's mode and time as they are, so it packs a copy. A link stays one, and is refused below.
  for result in "${results[@]}"; do
    mkdir -p "$(dirname "$1/copy/$result")"
    cp -RP "$bin/$result" "$1/copy/$result"
  done
  mv "$1/key" "$1/copy"
  chmod -R u=rwX,go=rX "$1/copy"
  find "$1/copy" -exec env TZ=UTC0 touch -h -t 197001010000 {} +
  (cd "$1/copy" && for result in "${results[@]}"; do find "$result" | sort; done; echo key) |
    tar --no-mac-metadata --no-xattrs --no-acls --no-fflags --uid 0 --gid 0 --uname '' --gname '' \
      --no-recursion -cf "$entry" -C "$1/copy" -T -
}

taken_from=
if [[ $mode = reuse=* ]]; then
  IFS=: read -ra kept <<< "${mode#reuse=}"
  mode=record
  for from in "${kept[@]}"; do
    if [ -f "$from/$key.tar" ]; then
      mode=take entry=$from/$key.tar taken_from=$from
      break
    fi
  done
fi

if [ "$mode" = record ]; then
  bash -c "$command" - "$@"
  # The step can write here too.
  rm -rf "$folder"
  mkdir "$folder"
  # An entry ends with its own hash, so one that is cut or renamed shows.
  # macOS's mktemp heeds TMPDIR only in a template.
  last=$(mktemp -d "${TMPDIR:-/tmp}/rattle.XXXXXX")
  trap 'rm -rf "$last"' EXIT
  echo "$key" > "$last/key"
  pack "$last"
  has_only_files || { echo "error: ${results[0]} has a link or a special file" >&2; exit 1; }
elif [ -f "$entry" ]; then
  has_only_files || { echo "error: $entry has a link, a special file or a name that leaves its folder" >&2; exit 1; }
  [ "$(tar -xOf "$entry" key)" = "$key" ] || { echo "error: $entry is damaged" >&2; exit 1; }
  # What was unpacked is checked again, before it gets its place.
  taken=$(mktemp -d -p "$bin")
  trap 'rm -rf "$taken"' EXIT
  tar --no-same-owner --no-same-permissions -mxf "$entry" -C "$taken" "${results[@]}"
  [ -z "$(find "$taken" ! -type d ! \( -type f -links 1 \))" ] || { echo "error: $entry hides a link or a special file" >&2; exit 1; }
  for result in "${results[@]}"; do
    rm -rf "${bin:?}/$result"
    mv "$taken/$result" "$bin/$result"
  done
  [ -z "$taken_from" ] || printf '%s\n' "$taken_from" > "$folder/$key.taken"
else
  echo "error: build/checked has no ${results[0]} for this compiler, source and options" >&2
  echo "Unpack the release's there, or build with --define checked=off to check it yourself." >&2
  exit 1
fi
