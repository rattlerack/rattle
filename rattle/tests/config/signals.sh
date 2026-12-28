#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# A test that panics or runs out of room ends by a signal, of which the shell that waits for it writes a line of its own, such as
# "Illegal instruction". The runner's errors have only what the test itself wrote, whether a system has `timeout` or not.
set -euo pipefail

runner=$PWD/bazel/run_tests.sh
cd "$TEST_TMPDIR"
cat > harness << 'END'
#!/bin/bash
echo "test $1 writes this" >&2
case $1 in 0) kill -ILL $$ ;; 1) kill -TRAP $$ ;; *) exit 50 ;; esac
END
chmod +x harness
printf '%s\n' '0 panics' '1 overflows' '2 returns' > tests

mkdir without
for folder in /usr/local/bin /usr/bin /bin; do
  [ ! -d "$folder" ] || ln -sf "$folder"/* without
done
rm -f without/timeout

for path in "$PATH" "$PWD/without"; do
  if PATH=$path bash "$runner" harness harness tests > said 2> errors; then exit 1; fi
  diff - said << 'END'
FAILED  panics: panicked
FAILED  overflows: ran out of room
ok      returns
1 passed, 2 failed
END
  printf 'test %s writes this\n' 0 1 2 | diff - errors
done
