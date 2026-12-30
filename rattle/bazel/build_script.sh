#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# The steps of a build script. build_script.bzl says what each gives.
#
#   run OUT SAID FOLDER PROGRAM     runs PROGRAM in FOLDER, with an empty OUT as its OUT_DIR
#   take OUT SAID WORDS LIST        the same results, from a run that came before: LIST has a line for each file, its
#                                   path in OUT_DIR, a tab and where it lies, and WORDS is what the program printed
#   texts OUT TEXTS                 copies the files that a crate can include, and names the others
#   links OUT SAID LIBRARIES OWN    writes the linker's options, for whoever links the crate and for its own program
#   options SAID FILE               writes the compiler's options, a line for each word
#   unlinked SAID NAME STAMP        fails if there are any
#
# In SAID, @OUT_DIR@ stands for the folder, so it is the same wherever that lies.
# It runs on Linux and on macOS, whose bash is 3.2.
set -euo pipefail
export LC_ALL=C

fail() { echo "error: $*" >&2; exit 1; }

# The path with no link in it.
resolved() {
  if command -v realpath > /dev/null; then realpath "$1"; else perl -MCwd=abs_path -e 'my $it = abs_path(shift); defined $it or exit 1; print "$it\n"' "$1"; fi
}

# place FROM TO: moves a folder's files to TO, each a plain one. A link that leads out of the folder would have a
# step read what Bazel doesn't know of, so no kept result would show that it has changed.
place() {
  local top link target odd
  top=$(resolved "$1")
  while IFS= read -r -d '' link; do
    [ -e "$link" ] && target=$(resolved "$link") || fail "the build script left a link in OUT_DIR that leads nowhere: ${link#"$1/"}"
    case $target in
      "$top" | "$top"/*) ;;
      *) fail "the build script left a link in OUT_DIR that leads out of it: ${link#"$1/"} leads to $target. Copy the file instead." ;;
    esac
  done < <(find "$1" -type l -print0)
  # Not by `head`: what writes to it would end with an error once it has its line.
  odd=$(find "$1" ! -type f ! -type d ! -type l)
  odd=${odd%%$'\n'*}
  [ -z "$odd" ] || fail "the build script left something in OUT_DIR that is no file: ${odd#"$1/"}"
  mkdir -p "$2"
  cp -RL "$1/." "$2"
}

# Prints the values of these keys, a line for each, as KEY, a tab and the value. cargo::KEY=VALUE has an older form
# with one colon, in which a key that isn't known is the script's own.
said() {
  local file=$1 line word key value
  shift
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in
      cargo::*=*) word=${line#cargo::} ;;
      cargo:*=*) word=${line#cargo:} ;;
      *) continue ;;
    esac
    key=${word%%=*} value=${word#*=}
    case " $* " in *" $key "*) printf '%s\t%s\n' "$key" "$value" ;; esac
  done < "$file"
}

check() {
  local line
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in
      cargo::rustc-link-lib=* | cargo::rustc-link-search=* | cargo::rustc-link-arg=* | cargo::rustc-link-arg-bins=*) ;;
      cargo::rustc-env=*=* | cargo::rustc-cfg=* | cargo::metadata=*=*) ;;
      cargo::rerun-if-changed=* | cargo::rerun-if-env-changed=* | cargo::warning=* | cargo::error=*) ;;
      cargo::rustc-check-cfg=* | cargo::rustc-link-arg-tests=* | cargo::rustc-link-arg-examples=* | cargo::rustc-link-arg-benches=*) ;;
      cargo::*) fail "the build script printed a line that isn't known: $line" ;;
    esac
  done < "$1"
  said "$1" warning | sed 's/^warning./warning: /' >&2
  if [ -n "$(said "$1" error)" ]; then
    said "$1" error | sed 's/^error./error: /' >&2
    exit 1
  fi
}

# option WORD..: a line of a file of options, as gcc and clang read those.
option() { printf '%s' "$*" | sed 's/[^A-Za-z0-9_@%+=:,.\/-]/\\&/g'; echo; }

# library OUT SAID WORD: the options for one, whose archive lies in OUT if it is a static one there.
library() {
  local out=$1 file=$2 word=$3 kind= modifiers= name found= folder whole= verbatim=
  case $word in *=*) kind=${word%%=*} name=${word#*=} ;; *) name=$word ;; esac
  case $kind in *:*) modifiers=${kind#*:} kind=${kind%%:*} ;; esac
  # With this form a crate can give the library another name, for which there is no use here.
  name=${name%%:*}
  local plain=lib$name.a
  while [ -n "$modifiers" ]; do
    case ${modifiers%%,*} in
      +whole-archive) whole=yes ;;
      +verbatim) plain=$name verbatim=yes ;;
      -whole-archive | -verbatim | +bundle | -bundle) ;;
      *) fail "the build script asks for a library in a way that isn't supported: $word" ;;
    esac
    case $modifiers in *,*) modifiers=${modifiers#*,} ;; *) modifiers= ;; esac
  done

  case $kind in
    # GNU's linker alone takes a file's whole name, after a colon. rustc gives no other linker one either.
    '' | dylib) if [ -n "$verbatim" ] && [[ $OSTYPE != darwin* ]]; then option "-l:$name"; else option "-l$name"; fi ;;
    framework) option -framework; option "$name" ;;
    static)
      while IFS= read -r folder; do
        if [ -f "$folder/$plain" ]; then found=$folder/$plain; break; fi
      done < <(searched "$out" "$file"; echo "$out")
      [ -n "$found" ] || fail "the build script asks for the static library $name, but no $plain is in the folders that it names or in OUT_DIR"
      if [ -z "$whole" ]; then
        option "$found"
      elif [[ $OSTYPE = darwin* ]]; then
        option "-Wl,-force_load,$found"
      else
        option -Wl,--whole-archive; option "$found"; option -Wl,--no-whole-archive
      fi ;;
    *) fail "the build script asks for a kind of library that isn't supported: $word" ;;
  esac
}

# The folders to search for libraries. One with no kind, or of native libraries, is for the linker. With a third word, those for
# macOS's frameworks.
searched() {
  local key value
  said "$2" rustc-link-search | while IFS=$'\t' read -r key value; do
    case ${3:-library}:$value in
      library:framework=* | *:crate=* | *:dependency=*) continue ;;
      library:native=* | library:all=* | framework:framework=*) value=${value#*=} ;;
      framework:*) continue ;;
    esac
    printf '%s\n' "${value/#@OUT_DIR@/$1}"
  done
}

step=$1
shift
case $step in
  run)
    out=$1 words=$2 folder=$3 program=$PWD/$4
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    # Its real path, since a script may print that.
    work=$(resolved "$work")
    mkdir "$work/out"
    here=$PWD
    export OUT_DIR=$work/out CARGO_MANIFEST_DIR=$PWD/$folder
    status=0
    (cd "$folder" && exec "$program") > "$work/said" 2> "$work/errors" < /dev/null || status=$?
    if [ $status != 0 ]; then
      { echo "error: the build script of $CARGO_PKG_NAME failed, with status $status. It printed:"; cat "$work/said" "$work/errors"; } >&2
      exit 1
    fi
    cat "$work/errors" >&2
    cd "$here"
    WORK=$work/out awk 'BEGIN { it = ENVIRON["WORK"] } {
      line = ""
      while (at = index($0, it)) { line = line substr($0, 1, at - 1) "@OUT_DIR@"; $0 = substr($0, at + length(it)) }
      print line $0 }' "$work/said" > "$words"
    check "$words"
    place "$work/out" "$out" ;;
  take)
    out=$1 words=$2 given=$3 list=$4
    cat "$given" > "$words"
    check "$words"
    mkdir -p "$out"
    while IFS=$'\t' read -r name from; do
      case /$name/ in *//* | */../* | */./*) fail "a file of OUT_DIR has a name that leaves it: $name" ;; esac
      mkdir -p "$(dirname "$out/$name")"
      cp -L "$from" "$out/$name"
    done < "$list" ;;
  texts)
    out=$1 texts=$2
    mkdir -p "$texts"
    while IFS= read -r -d '' file; do
      if iconv -f UTF-8 -t UTF-8 "$file" > /dev/null 2>&1; then
        mkdir -p "$(dirname "$texts/${file#"$out/"}")"
        cp "$file" "$texts/${file#"$out/"}"
      else
        echo "note: ${file#"$out/"} in OUT_DIR isn't UTF-8, so the crate can't include it, and only the linker reads it" >&2
      fi
    done < <(find -L "$out" -type f -print0) ;;
  links)
    out=$1 words=$2 libraries=$3 own=$4
    searched "$out" "$words" | while IFS= read -r folder; do option "-L$folder"; done > "$libraries"
    # No other system has frameworks, and to GNU's linker the option means something else.
    if [[ $OSTYPE = darwin* ]]; then searched "$out" "$words" framework | while IFS= read -r folder; do option "-F$folder"; done >> "$libraries"; fi
    said "$words" rustc-link-lib | while IFS=$'\t' read -r key value; do library "$out" "$words" "$value"; done >> "$libraries"
    said "$words" rustc-link-arg rustc-link-arg-bins | while IFS=$'\t' read -r key value; do option "${value//@OUT_DIR@/$out}"; done > "$own" ;;
  options)
    words=$1 file=$2
    said "$words" rustc-env rustc-cfg | while IFS=$'\t' read -r key value; do
      case $key=$value in
        rustc-env=OUT_DIR=* | rustc-env=*@OUT_DIR@*)
          fail "the build script gives the crate the path of OUT_DIR ($key=$value), which would make its proofs depend on where it is built" ;;
        rustc-env=*) printf '%s\n' --env "$value" ;;
        rustc-cfg=feature=\"*\") value=${value#feature=\"}; printf '%s\n' --feature "${value%\"}" ;;
        rustc-cfg=*=\"*\") value=${value%\"}; printf '%s\n' --cfg "${value%%=*}=${value#*=\"}" ;;
        *) printf '%s\n' --cfg "$value" ;;
      esac
    done > "$file" ;;
  unlinked)
    words=$1 name=$2 stamp=$3
    found=$(said "$words" rustc-link-lib rustc-link-arg rustc-link-arg-bins)
    found=${found%%$'\n'*}
    [ -z "$found" ] || fail "the build script links foreign code (${found/$'\t'/=}), so its crate needs \`cc_deps = [\"$name\"]\`"
    : > "$stamp" ;;
  *) fail "there is no step $step" ;;
esac
