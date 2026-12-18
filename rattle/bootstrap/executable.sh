# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# Cargo chooses where it builds, so a build that needs its executable asks for Cargo's messages as JSON.
# `executable NAME` reads them and prints the path of the executable NAME. It fails if Cargo built none.
executable() {
  sed -En 's/^\{"reason":"compiler-artifact",.*"target":\{"kind":\["bin"\],[^}]*"name":"'"$1"'",.*"executable":"([^"]+)".*/\1/p' |
    tail -n 1 | grep . || { echo "error: Cargo built no executable named $1" >&2; return 1; }
}
