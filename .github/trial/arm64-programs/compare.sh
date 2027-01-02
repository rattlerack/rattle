#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# compare.sh PROGRAMS EXPECTED OUT: runs the programs here, and compares what they say with EXPECTED.
set -euo pipefail
chmod +x "$1"/*
"$(dirname "$0")/say.sh" "$1" "$(dirname "$2")/limits" "$3"
cat "$3/maps.out" "$3/maps.err"
# 2^47 in hexadecimal, and the kernel's own places aside.
high=$(grep -vE '\[(stack|vvar.*|vdso)\]$' "$3/maps.out" | awk '{ split($1, ends, "-"); end = sprintf("%16s", ends[2]); gsub(" ", "0", end); if (end > "0000800000000000") print }')
[ -z "$high" ] || { echo "error: these lie above 2^47:"; echo "$high"; exit 1; }
same=0 all=0
for status in "$2"/*.status; do
  name=$(basename "$status" .status)
  [ "$name" != maps ] || continue
  all=$((all + 1))
  if cmp -s "$status" "$3/$name.status" && cmp -s "$2/$name.out" "$3/$name.out" && cmp -s "$2/$name.err" "$3/$name.err"; then
    same=$((same + 1))
  else
    echo "== $name: ended with $(cat "$3/$name.status"), and on x86-64 with $(cat "$status")"
    for kind in out err; do diff -a "$2/$name.$kind" "$3/$name.$kind" | head -n 6 | cut -c 1-200 || true; done
  fi
done
echo "$same of $all programs say the same as on x86-64"
[ $all -ge 250 ] && [ $same = $all ]
