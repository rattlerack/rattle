#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# The scripts of a build put their temporary files into $TMPDIR and nowhere else, and leave none there. Without a template,
# macOS's mktemp takes a folder of the user's in place of $TMPDIR, which a sandbox may refuse. This one always refuses.
set -euo pipefail

scripts=$(cd bazel && pwd)
cd "$TEST_TMPDIR"
mkdir commands temporary step
real=$(command -v mktemp)
cat > commands/mktemp << END
#!/bin/bash
[[ " \$* " = *" -p "* || "\${*: -1}" = "\$TMPDIR"/* ]] || { echo "mktemp: outside of TMPDIR: \$*" >&2; exit 1; }
echo "\$*" >> "$PWD/calls"
exec "$real" "\$@"
END
chmod +x commands/mktemp
export PATH=$PWD/commands:$PATH TMPDIR=$PWD/temporary
cd step

# runs CALLS SCRIPT ARGUMENT..: it passes, after so many calls of mktemp.
runs() {
  : > ../calls
  bash "$scripts/$2" "${@:3}" > said 2>&1 || { echo "$2 failed:"; cat said; exit 1; }
  [ "$(wc -l < ../calls)" -eq "$1" ] || { echo "$2 should call mktemp $1 times:"; cat ../calls; exit 1; }
  [ -z "$(ls "$TMPDIR")" ] || { echo "$2 left files:"; ls "$TMPDIR"; exit 1; }
}

mkdir -p library/src
echo module > library/src/Lib.antt
runs 1 hash_library.sh Name library/src Lib.antt
grep -qE '^Name [0-9a-f]{64} Lib\.antt$' said

printf '#!/bin/sh\nexit 50\n' > harness
chmod +x harness
echo "0 returns" > tests
runs 1 run_tests.sh harness harness tests
grep -qx '1 passed, 0 failed' said

echo '{}' > library/antt-project.json
printf '#!/bin/sh\necho checked > "$ANTT_CACHE_DIR/Lib.oantt"\n' > antt
chmod +x antt
mkdir out
runs 1 check_antt.sh antt 1 library out "" library=library/antt-project.json --
[ "$(cat out/Lib.oantt)" = checked ]

mkdir bin checked
echo compiler > rattle
echo rattle > compiler
echo library/src/Lib.antt > inputs
echo bin/result > outputs
: > sums
runs 1 checked.sh record bin "" compiler inputs sums outputs "" 'echo result > bin/result' checked
rm bin/result
runs 1 checked.sh "reuse=$PWD/checked" bin "" compiler inputs sums outputs "" false checked
[ "$(cat bin/result)" = result ]
rm bin/result
runs 1 checked.sh lay laid checked/*.tar
runs 0 checked.sh take bin "" compiler inputs sums outputs "" false laid
[ "$(cat bin/result)" = result ]
