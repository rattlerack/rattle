#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Tests verdicts.sh, in a small repository with a copy of it, and with stand-ins for `gh`, `zstd` and `bazel`. That Bazel
# has a cache as the real one does: it takes a step's result if the step's input is the same, and runs the step otherwise.

set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/run"
export RUN_FILES=$work/run BAZEL_CALLS=$work/calls PATH=$work/bin:$PATH
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test

cat > "$work/bin/gh" << 'END'
#!/bin/bash
# RUN_FILES has the run's `commit` and `jobs`, and a folder for each artifact.
set -euo pipefail
case "$1 $2" in
  "api --paginate") cat "$RUN_FILES/jobs" ;;
  "api repos/"*) cat "$RUN_FILES/commit" ;;
  "run download") cp -R "$RUN_FILES/$9" "$7" ;;
  *) echo "gh: unexpected: $*" >&2; exit 1 ;;
esac
END
printf '#!/bin/bash\ncat "$2"\n' > "$work/bin/zstd"
cat > "$work/bin/bazel" << 'END'
#!/usr/bin/env python3
# A step reads one file: the theorems read rattle/proof, and a verdict rattle/program. Its key in the cache is of that alone.
import gzip, hashlib, json, os, pathlib, sys

words = [it for it in sys.argv[1:] if not it.startswith(("--output_base", "--host_jvm_args"))]
with open(os.environ["BAZEL_CALLS"], "a") as calls:
    print(*words, file=calls)
if words == ["--version"]:
    print("bazel 1.2.3")
    sys.exit()
if words[0] in ("clean", "shutdown"):
    sys.exit()
options = dict(it[2:].split("=", 1) for it in words if it.startswith("--") and "=" in it)
cache = pathlib.Path(options["disk_cache"], "ac")
tests = [it for it in words if it.startswith("//")]
steps = [("RattleVerdict", it, "program") for it in tests] or [("RattleTheorem", "all", "proof")]
events, ran = [], 0
for mnemonic, name, source in steps:
    key = hashlib.sha256((mnemonic + name + pathlib.Path(source).read_text()).encode()).hexdigest()
    if (cache / key).exists():
        continue
    (cache / key).touch()
    ran += 1
    events += [
        {"cat": "action processing", "name": f"Checking {name}", "tid": ran, "ts": 0, "dur": 9, "args": {"mnemonic": mnemonic}},
        {"cat": "", "name": "subprocess.run", "tid": ran, "ts": 1},
    ]
with gzip.open(options["profile"], "wt") as file:
    json.dump({"traceEvents": events}, file)
kinds = [f"{len(steps) - ran} disk cache hit"] * (ran < len(steps)) + ["3 internal"] + [f"{ran} linux-sandbox"] * (ran > 0)
print(f"INFO: {len(steps) + 3} processes: {', '.join(kinds)}.")
for test in tests:
    print(test, "  PASSED in 0.1s")
END
chmod +x "$work"/bin/*

git init -q "$work/repository"
cd "$work/repository"
mkdir -p .github/bootstrap antt rattle/compiler x86-model
cp "$here"/{verdicts.sh,same-trees.sh,only-on-macos,split_proofs.py,proved_here.py} .github/bootstrap
printf '%s\n' build user.bazelrc > rattle/.gitignore
{
  printf '    name = "proved",\n    tests = [\n'
  for number in {1..290}; do echo "        \"//a:t${number}_test\","; done
  printf '        "//%s_verdict_test",\n' compiler/cli/rattle:rattle compiler/cli/verified:verified tools:small
  echo "    ],"
} > rattle/compiler/BUILD.bazel
echo 1.2.3 > rattle/.bazelversion
for file in antt/a x86-model/b rattle/{proof,program,script,other}; do echo 1 > $file; done
mkdir rattle/bootstrap
echo 1 > rattle/bootstrap/macos.sh
commit() { git add -A && git commit -q -m "$1" && git rev-parse HEAD; }
first=$(commit first)

# The run's proofs: its theorems are in the cache, under the key that Bazel gives them for these sources.
echo "$first" > "$work/run/commit"
printf '%s=success\n' built contracts "theorems ("{1..16}")" > "$work/run/jobs"
mkdir -p "$work/run/built" "$work/given/cache/ac"
touch "$work"/run/built/{rattle,antt}
(cd rattle && : > "$work/calls" && bazel build --disk_cache="$work/given/cache" --profile="$work/given/profile" > /dev/null)
rm "$work/given/profile"
for name in contracts theorems-{1..16}; do
  mkdir "$work/run/$name"
  tar -cf "$work/run/$name/$name.tar.zst" -C "$work/given" cache
done

# macOS's `wc` puts spaces before a number.
run() { : > "$work/calls"; .github/bootstrap/verdicts.sh 7 "$work/folder" "$@" 2>&1 | tr -s ' ' > "$work/said"; }
passes() {
  run "${@:2}" || { echo "$name: this should pass:"; tail -n 20 "$work/said"; exit 1; }
  grep -qxF -- "$1" "$work/said" || { echo "$name: this should say: $1"; tail -n 20 "$work/said"; exit 1; }
}
refuses() { ! run "${@:2}" && grep -qF -- "error: $1" "$work/said" || { echo "$name: this should be refused with: $1"; tail -n 20 "$work/said"; exit 1; }; }
proves_nothing() { ! grep -qE '^(build|test) ' "$work/calls" || { echo "$name: it ran:"; cat "$work/calls"; exit 1; }; }
# from_first NAME: what follows changes the first commit's files. The folder is as the first commit's verdicts left it.
from_first() {
  name=$1
  git checkout -q -f "$first"
  git clean -q -f -d
  [ ! -e "$work/passed" ] || { rm -rf "$work/folder" && cp -R "$work/passed" "$work/folder"; }
}
carried=.github/bootstrap/carried-over/7
list() { mkdir -p "${carried%/*}"; printf '%s\n' "$@" > $carried; }
again="== all 290 theorem tests and 3 verdicts of $first hold for"

from_first "the verdicts"
refuses "there is no $work/folder to go over again" again
passes "== all 3 verdicts passed"
grep -qx "== the proofs of all 290 theorem tests come from the run" "$work/said"
cp -R "$work/folder" "$work/passed"
passes "== all 3 verdicts passed"

from_first "the same checkout"
passes "$again $first, and no proof step ran" again

from_first "a file that no step reads"
echo 2 > rattle/script
list "# A comment." "" "differs rattle/script No step reads it."
second=$(commit second)
passes "$again $second, and no proof step ran" again
[ "$(grep -c '^test ' "$work/calls")" = 3 ] && grep -q '^build ' "$work/calls" && grep -qx 'clean --expunge' "$work/calls" ||
  { echo "$name: Bazel should forget all, and go over the theorems and each verdict:"; cat "$work/calls"; exit 1; }
# It can be done once more, and leaves the first checkout's logs.
passes "$again $second, and no proof step ran" again
cmp "$work/folder/small.log" "$work/passed/small.log"

from_first "a file that isn't listed"
echo 2 > rattle/script
echo 2 > rattle/other
list "differs rattle/script No step reads it."
commit unlisted > /dev/null
refuses "commit $first differs in other files than those listed" again
proves_nothing

from_first "a listed file that is the same"
echo 2 > rattle/script
list "differs rattle/script No step reads it." "differs rattle/other It doesn't differ."
commit same > /dev/null
refuses "commit $first differs in other files than those listed" again
proves_nothing

from_first "no list"
echo 2 > rattle/script
commit unlisted > /dev/null
refuses "commit $first has other sources" again
proves_nothing

for line in "differs rattle/script" "rattle/script No step reads it." "takes rattle/script No step reads it."; do
  from_first "the line: $line"
  echo 2 > rattle/script
  list "$line"
  commit line > /dev/null
  refuses "$PWD/$carried needs" again
  proves_nothing
done

# Whatever the list says, Bazel judges.
from_first "a file that the theorems read"
echo 2 > rattle/proof
list "differs rattle/proof This is wrong."
commit proof > /dev/null
refuses "theorems: not all of it was taken from $work/folder" again
grep -qx "RattleTheorem: Checking all" "$work/said"

from_first "a file that the verdicts read"
echo 2 > rattle/program
list "differs rattle/program This is wrong."
commit program > /dev/null
refuses "small: not all of it was taken from $work/folder" again
grep -qx "RattleVerdict: Checking //tools:small_verdict_test" "$work/said"

from_first "a verdict that was never made"
rm "$work/folder/rattle.log"
refuses "$work/folder has no passed //compiler/cli/rattle:rattle_verdict_test" again
proves_nothing
from_first "a verdict that failed"
echo "//compiler/cli/rattle:rattle_verdict_test   FAILED in 0.1s" > "$work/folder/rattle.log"
refuses "$work/folder has no passed //compiler/cli/rattle:rattle_verdict_test" again
proves_nothing
echo "verdicts.sh: all tests pass"
