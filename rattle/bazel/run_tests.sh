#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
# run_tests.sh HARNESS IO_HARNESS LIST [SECONDS]: runs each test in a process of its own.
set -eu
for file in "$1" "$2"; do
  [ -e "$file" ] || { echo "$file is missing"; exit 1; }
done
harness=$(realpath "$1")
io_harness=$(realpath "$2")
[ -s "$3" ] || { echo "there are no tests"; exit 1; }

# A harness exits with 50 after a test returns, with 51 if its result is a failure, or with 52 if it lacks the test.
# A panic raises SIGILL, and running out of stack or memory raises SIGTRAP.
reason_for() {
  case $1 in
    50) echo "didn't panic" ;;
    51) echo "returned an error" ;;
    124 | 142) echo "timed out" ;;
    132) echo "panicked" ;;
    133) echo "ran out of room" ;;
    *) echo "status $1" ;;
  esac
}

# Each byte as a space and two digits, since a variable can't hold every byte.
hexadecimal() { od -An -v -tx1 | awk '{ for (i = 1; i <= NF; i++) printf " %s", $i }'; }

# within SECONDS COMMAND...: ends it after that time, with its errors in $errors. macOS has no `timeout`, and there SIGALRM ends it.
# The errors are the command's alone: with the function's sent there, the shell's report of a signal would be among them.
within() {
  if command -v timeout > /dev/null; then
    timeout "$@" 2> "$errors"
  else
    perl -e 'alarm shift; exec @ARGV or die "$ARGV[0]: $!\n"' "$@" 2> "$errors"
  fi
}

# Whether the panic's message has this hexadecimal text. It follows the last "panicked: " or
# "panicked at LOCATION:" that starts a line, or else the first one.
has_message() {
  local all start message= wanted= text=$1
  all=" 0a$(hexadecimal < "$errors")"
  start="$(printf panicked | hexadecimal)( 3a 20|$(printf ' at ' | hexadecimal)( 0[^a]| [^0].)* 3a 0a)"
  all=${all% 0a}
  local last=".* 0a$start(.*)\$" first="$start(.*)\$"
  if [[ $all =~ $last || $all =~ $first ]]; then message=${BASH_REMATCH[3]}; fi
  while [ "$text" ]; do
    wanted+=" ${text:0:2}"
    text=${text:2}
  done
  [[ $message == *"$wanted"* ]]
}

# macOS's mktemp heeds TMPDIR only in a template.
errors=$(mktemp "${TMPDIR:-/tmp}/rattle.XXXXXX")
trap 'rm "$errors"' EXIT

passed=0 failed=0
while read -r id name expected text; do
  if [ "$expected" = ignored ]; then
    echo "ignored $name"
    continue
  fi

  for executable in "$harness" "$io_harness"; do
    # The outer redirection hides only the shell's own report of a signal.
    status=0
    { within "${4:-60}" "$executable" "$id" < /dev/null; } 2> /dev/null || status=$?
    cat "$errors" >&2
    [ $status = 52 ] || break
  done

  reason=
  case $expected:$status in
    :50) ;;
    panics:132) has_message "$text" || reason="panicked without the expected message" ;;
    *) reason=$(reason_for $status) ;;
  esac

  if [ -z "$reason" ]; then
    echo "ok      $name"
    passed=$((passed + 1))
  else
    echo "FAILED  $name: $reason"
    failed=$((failed + 1))
  fi
done < "$3"

echo "$passed passed, $failed failed"
[ $failed = 0 ]
