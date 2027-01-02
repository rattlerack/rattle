#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# run.sh PROGRAM: on Linux on arm64, runs src/main.rt's program in a folder of its own, and compares what it says of some
# files with what the system's own `stat` does. It needs Python for a server that accepts and one that never answers.
set -euo pipefail
program=$(realpath "$1") work=$(mktemp -d)
cd "$work"
python3 -I - > ports << 'END' &
import socket, sys, time
there = socket.create_server(("127.0.0.1", 0))
# Once one connection fills its queue, Linux leaves those after it without an answer.
silent = socket.create_server(("127.0.0.1", 0), backlog=0)
first = socket.create_connection(silent.getsockname())
print(f"127.0.0.1:{there.getsockname()[1]} 127.0.0.1:{silent.getsockname()[1]}", flush=True)
time.sleep(60)
END
server=$!
trap 'kill $server; rm -rf "$work"' EXIT
for _ in $(seq 100); do [ -s ports ] && break; sleep 0.1; done
read -r there silent < ports

mkdir own
(cd own && "$program" "$there" "$silent") | tee said
for path in kept/file /dev/null kept; do
  echo "$path $(cd own && stat -L -c '%d %i %f %h %u %g %r %s %o %b %Y' "$path")"
done > expected
# The time isn't compared: the program makes one more link in the folder after it says what that has.
diff <(grep -v '^events' said | cut -d ' ' -f 1-11) <(cut -d ' ' -f 1-11 expected)
grep -Eq '^events \[(44, 44, 33, 33, 22, 22, 11, 11|88, 88, 77, 77, 66, 66, 55, 55)\] \[(44, 44, 33, 33, 22, 22, 11, 11|88, 88, 77, 77, 66, 66, 55, 55)\]$' said
echo "files: all as the system says"
