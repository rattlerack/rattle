#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
# Takes MODE BIN REPOSITORY COMPILER INPUTS SUMS OUTPUTS CACHE COMMAND FOLDER ARGUMENT.., where COMPILER,
# INPUTS, SUMS and OUTPUTS list files. REPOSITORY is Bazel's name for this workspace, which is empty unless another module is the root.
#
# FOLDER holds a step's outputs under a hash of the compiler, the arguments and every input. It leaves
# out the command and the environment, which the rules fix.
#
# CACHE is empty, or the folder of antt's cache beside the outputs. No other step reads that, so it is emptied when the step has run.
#
# Each file of SUMS is what sha256sum printed for files that many steps read, so that a build hashes those once. A file
# that is in none of them is hashed here. So SUMS changes no key.
#
# MODE is take, record or reuse=KEPT:.. With record, the step runs, and its outputs are packed as FOLDER/KEY.tar. With take,
# they are links to the files of FOLDER/KEY, where they lie as `lay` unpacked them, so a build has no copy of them. Each KEPT
# is a folder of packed outputs. The last mode takes a step's from the first of those that has them, and leaves its name in
# FOLDER/KEY.taken, or else records them in FOLDER. If FOLDER is empty, it leaves neither.
#
# With lay FOLDER KEY.tar.. in place of all that, it unpacks each as FOLDER/KEY.
#
# With sums LIST OUTPUT in place of all that, it makes such a file of the listed files' sums.
#
# It runs on Linux and on macOS, whose bash is 3.2. There a command substitution doesn't inherit `set -e`.
set -euo pipefail
# macOS's sha256sum is in /sbin.
export LC_ALL=C PATH=$PATH:/sbin

# Whether there is an openssl that works, by the sum of no bytes. A sandbox may lack the configuration that it reads.
has_openssl() {
  [[ $(openssl dgst -sha256 -r < /dev/null 2> /dev/null) = e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855\ \** ]]
}

# Prints what sha256sum does for the files that the standard input lists.
sums_of() {
  local list
  list=$(cat)
  # The sha256sum of many Linux systems doesn't use the processor's instructions for it, and takes five times as long.
  # It also writes a name with a backslash in its own way.
  if [[ $OSTYPE = linux* && $list != *\\* ]] && has_openssl; then
    tr '\n' '\0' <<< "$list" | xargs -0 openssl dgst -sha256 -r | sed -E 's/^([0-9a-f]{64}) \*/\1  /'
  else
    tr '\n' '\0' <<< "$list" | xargs -0 sha256sum --
  fi
}

if [ "$1" = sums ]; then
  sums_of < "$2" > "$3"
  exit
fi

# Whether ENTRY has only files and folders, with names that stay below the folder that they are unpacked in.
has_only_files() {
  local members names
  members=$(tar -tvf "$1") && names=$(tar -Ptf "$1") &&
    ! grep -q '^[^-d]' <<< "$members" && ! grep -qE '^/|(^|/)\.\.(/|$)' <<< "$names"
}

# unpack ENTRY KEY FOLDER [MEMBER]..: unpacks these members, or all, of an entry that is whole.
unpack() {
  has_only_files "$1" || { echo "error: $1 has a link, a special file or a name that leaves its folder" >&2; exit 1; }
  [ "$(tar -xOf "$1" key)" = "$2" ] || { echo "error: $1 is damaged" >&2; exit 1; }
  tar --no-same-owner --no-same-permissions -mxf "$1" -C "$3" "${@:4}"
  # What was unpacked is checked again, before it gets its place.
  [ -z "$(find "$3" ! -type d ! \( -type f -links 1 \))" ] || { echo "error: $1 hides a link or a special file" >&2; exit 1; }
}

if [ "$1" = lay ]; then
  mkdir -p "$2"
  taken=$(mktemp -d -p "$2")
  trap 'rm -rf "$taken"' EXIT
  for entry in "${@:3}"; do
    key=$(basename "$entry" .tar)
    mkdir "$taken/$key"
    unpack "$entry" "$key" "$taken/$key"
    rm -rf "${2:?}/$key"
    mv "$taken/$key" "$2/$key"
  done
  exit
fi

mode=$1 bin=$2 repository=$3 compiler=$4 inputs=$5 sums=$6 outputs=$7 cache=$8 command=$9 folder=${10}
shift 10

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

# with_sum IS_GIVEN < LIST: prints the given sum of each listed file that has one, or else the others' paths.
with_sum() {
  SUMS=$sums IS_GIVEN=$1 awk '
    function lines_of(file, got) {
      while ((got = (getline line < file)) > 0) given[substr(line, 67)] = line
      if (got < 0) { print "error: cannot read " file > "/dev/stderr"; exit failed = 1 }
      close(file)
    }
    BEGIN {
      while ((more = (getline file < ENVIRON["SUMS"])) > 0) lines_of(file)
      if (more < 0) { print "error: cannot read " ENVIRON["SUMS"] > "/dev/stderr"; exit failed = 1 }
    }
    ($0 in given) == ENVIRON["IS_GIVEN"] { print (ENVIRON["IS_GIVEN"] == 1 ? given[$0] : $0) }
    END { exit failed }'
}

listed=$(set -e; with_sum 1 < "$inputs")
others=$(set -e; with_sum 0 < "$inputs")
if [ -n "$others" ]; then
  others=$(set -e; sums_of <<< "$others")
  [ -z "$listed" ] || listed+=$'\n'
  listed+=$others
fi
compilers=$(
  set -e
  while IFS= read -r file; do
    sum=$(set -e; with_sum 1 <<< "$file")
    [ -n "$sum" ] || sum=$(set -e; sums_of <<< "$file")
    # As sha256sum prints it for its standard input.
    echo "${sum:0:64}  -"
  done < "$compiler"
)
lines=()
while IFS= read -r line; do lines+=("$line"); done <<< "$listed"
key=$(set -e; { echo "$compilers"; portable $# "$@"; portable "${lines[@]}" | sort -z; } | sha256sum)
key=${key%% *}

bin+=${repository:+/external/$repository}
results=()
while IFS= read -r result; do results+=("${result#"$bin/"}"); done < "$outputs"

# pack ENTRY LAST: makes the entry of the results, and of the key in the folder LAST.
pack() {
  local result
  if [[ $(tar --version) == *GNU* ]]; then
    tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --mode=u=rwX,go=rX,a-st --hard-dereference \
      -cf "$1" -C "$bin" "${results[@]}" -C "$2" key
    return
  fi
  # macOS's tar takes a file's mode and time as they are, so it packs a copy. A link stays one, and is refused below.
  for result in "${results[@]}"; do
    mkdir -p "$(dirname "$2/copy/$result")"
    cp -RP "$bin/$result" "$2/copy/$result"
  done
  mv "$2/key" "$2/copy"
  chmod -R u=rwX,go=rX "$2/copy"
  find "$2/copy" -exec env TZ=UTC0 touch -h -t 197001010000 {} +
  (cd "$2/copy" && for result in "${results[@]}"; do find "$result" | sort; done; echo key) |
    tar --no-mac-metadata --no-xattrs --no-acls --no-fflags --uid 0 --gid 0 --uname '' --gname '' \
      --no-recursion -cf "$1" -C "$2/copy" -T -
}

# link FROM TO: links to a file, or a folder of links to a folder's files, since a step's output has to be a folder of its own.
link() {
  local folder
  if [ ! -d "$1" ]; then
    ln -s "$1" "$2"
    return
  fi
  while IFS= read -r folder; do
    mkdir "$2$folder"
    find "$1$folder" -mindepth 1 -maxdepth 1 -type f -exec bash -c 'ln -s "$@" "$0"' "$2$folder" {} +
  done < <(cd "$1" && find . -type d | sed 's/^\.//')
}

taken_from=
if [[ $mode = reuse=* ]]; then
  IFS=: read -ra kept <<< "${mode#reuse=}"
  mode=record
  for from in "${kept[@]}"; do
    if [ -f "$from/$key.tar" ]; then
      mode=reuse taken_from=$from
      break
    fi
  done
fi

if [ "$mode" = record ]; then
  bash -c "$command" - "$@"
  [ -z "$cache" ] || find "$cache" -mindepth 1 -delete
  [ -n "$folder" ] || exit 0
  # The step can write here too.
  rm -rf "$folder"
  mkdir "$folder"
  # An entry ends with its own hash, so one that is cut or renamed shows.
  # macOS's mktemp heeds TMPDIR only in a template.
  last=$(mktemp -d "${TMPDIR:-/tmp}/rattle.XXXXXX")
  trap 'rm -rf "$last"' EXIT
  echo "$key" > "$last/key"
  pack "$folder/$key.tar" "$last"
  has_only_files "$folder/$key.tar" || { echo "error: ${results[0]} has a link or a special file" >&2; exit 1; }
elif [ "$mode" = reuse ]; then
  taken=$(mktemp -d -p "$bin")
  trap 'rm -rf "$taken"' EXIT
  unpack "$taken_from/$key.tar" "$key" "$taken" "${results[@]}"
  for result in "${results[@]}"; do
    rm -rf "${bin:?}/$result"
    mv "$taken/$result" "$bin/$result"
  done
  [ -z "$folder" ] || printf '%s\n' "$taken_from" > "$folder/$key.taken"
elif [ -d "$folder/$key" ]; then
  # Bazel gives a step links to its inputs, and those go when the step ends.
  entry=$(cd -P "$folder/$key" && pwd)
  [ -z "$(find "$entry" ! -type d ! -type f)" ] || { echo "error: $entry has a link or a special file" >&2; exit 1; }
  for result in "${results[@]}"; do
    [ -e "$entry/$result" ] || { echo "error: $entry is damaged: it has no $result" >&2; exit 1; }
  done
  [ "$(cat "$entry/key")" = "$key" ] || { echo "error: $entry is damaged" >&2; exit 1; }
  for result in "${results[@]}"; do
    rm -rf "${bin:?}/$result"
    link "$entry/$result" "$bin/$result"
  done
else
  echo "error: build/checked has no ${results[0]} for this compiler, source and options" >&2
  echo "Unpack the release's there, or build with --define checked=off to check it yourself." >&2
  exit 1
fi
