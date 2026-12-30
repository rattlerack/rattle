#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# What bazel/build_script.sh takes from a script, and what it refuses.
set -euo pipefail
steps=$PWD/bazel/build_script.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
mkdir package
export CARGO_PKG_NAME=sums

failed() { echo "FAILED: $1"; [ ! -s errors ] || cat errors; exit 1; }

# program TEXT: the script is this shell code.
program() {
  printf '#!/bin/bash\nset -eu\n%s\n' "$1" > script
  chmod +x script
  rm -rf out said
}
run() { bash "$steps" run out said package script 2> errors; }
succeeds() { run || failed "$1"; }
refuses() {
  ! run || failed "$1 is taken"
  grep -qF -- "$2" errors || failed "$1 gives another error than: $2"
}
# has FILE LINE..
has() {
  local file=$1
  shift
  diff <(printf '%s\n' "$@") "$file" > errors || failed "$file has other lines"
}

program 'cat > "$OUT_DIR/sum.c" <<< "int sum(int a, int b) { return a + b; }"
cd "$OUT_DIR"
cc -c sum.c -o sum.o
ar rc libsum.a sum.o
rm sum.o
mkdir words
echo "pub const N: u32 = 3;" > words/n.rt
ln -s words/n.rt again.rt
ln -s "$OUT_DIR/words" same
echo "cargo::rustc-link-search=native=$OUT_DIR"
echo "cargo:rustc-link-lib=static=sum"
echo "cargo::rustc-link-lib=m"
echo "cargo::rustc-link-arg=-Wl,-rpath,$OUT_DIR/a b"
echo "cargo::warning=slow"
echo "cargo:root=$OUT_DIR"
echo "nothing to do"'
succeeds 'a script that compiles C'
[ "$(cat errors)" = 'warning: slow' ] || failed 'its warning is not shown'
[ -z "$(find out -type l)" ] || failed 'a link is left'
cmp out/again.rt out/words/n.rt && cmp out/same/n.rt out/words/n.rt || failed 'what a link leads to is lost'
! grep -F "$work" said || failed 'its words have the place of this build'

bash "$steps" links out said libraries own
has libraries -Lout out/libsum.a -lm
has own '-Wl,-rpath,out/a\ b'
echo 'int sum(int, int); int main(void) { return sum(40, 2); }' > main.c
cc main.c @libraries -o main
status=0; ./main || status=$?
[ $status = 42 ] || failed 'the options do not link the library'

# A dynamic library by the whole name of its file, such as one of a certain version. GNU's linker has a form for that.
printf 'cargo::%s\n' "rustc-link-search=native=$work/shared" 'rustc-link-lib=dylib:+verbatim=libtwice.so.3' > asked
OSTYPE=linux-gnu bash "$steps" links empty asked libraries own
has libraries "-L$work/shared" -l:libtwice.so.3
if [[ $OSTYPE = linux* ]]; then
  mkdir shared
  echo 'int twice(int a) { return 2 * a; }' > twice.c
  cc -shared -fPIC twice.c -o shared/libtwice.so.3
  echo 'int twice(int); int main(void) { return twice(21); }' > main.c
  cc main.c @libraries -Wl,-rpath,"$work/shared" -o main
  status=0; ./main || status=$?
  [ $status = 42 ] || failed 'the options do not link a library by its file name'
fi

# macOS's linker looks for frameworks in folders of their own, and for no library there. Linux has none.
printf 'cargo::%s\n' rustc-link-search=framework=/opt/frameworks rustc-link-search=native=/opt/lib rustc-link-lib=framework=Metal > asked
OSTYPE=darwin25 bash "$steps" links empty asked libraries own
has libraries -L/opt/lib -F/opt/frameworks -framework Metal

# A proof reads only these, so another C compiler's archive doesn't change its key.
bash "$steps" texts out texts 2> errors
[ "$(cut -d" " -f 1,2 errors)" = "note: libsum.a" ] || failed "what no crate can include is not named"
has <(cd texts && find . -type f | sort) ./again.rt ./same/n.rt ./sum.c ./words/n.rt

# Bazel gives a step links to its inputs, and not the files.
(cd out && find . -type f) | while IFS= read -r file; do mkdir -p "linked/$(dirname "$file")"; ln -s "$PWD/out/$file" "linked/$file"; done
bash "$steps" texts linked texts_of_links 2> /dev/null
diff -r texts texts_of_links || failed 'the texts are missed where Bazel gives links to them'

# The compiler takes these for the crate. Another crate, or what counts as proved, can't be named there.
printf 'cargo::%s\n' 'rustc-env=GREETING=a "b" = c' 'rustc-cfg=has_sum' 'rustc-cfg=feature="fast"' 'rustc-cfg=level="2"' > asked
bash "$steps" options asked options
has options --env 'GREETING=a "b" = c' --cfg has_sum --feature fast --cfg level=2
for words in OUT_DIR=x 'AT=@OUT_DIR@/a'; do
  echo "cargo::rustc-env=$words" > asked
  ! bash "$steps" options asked options 2> errors || failed "$words reaches the crate"
  grep -qF 'the path of OUT_DIR' errors || failed "$words gives another error"
done

! bash "$steps" unlinked said :script stamp 2> errors || failed 'a library that nobody links is let through'
grep -qF 'cc_deps = [":script"]' errors || failed 'the error does not say what to do'
# However much it says, the error comes.
for ((i = 0; i < 2000; i++)); do echo "cargo::rustc-link-arg=-Wl,--defsym=name$i=0"; done > long
! bash "$steps" unlinked long :script stamp 2> errors || failed 'a long list is let through'
grep -qF 'rustc-link-arg=-Wl,--defsym=name0=0' errors || failed 'the error of a long list is lost'
echo 'cargo::rerun-if-changed=build.rt' > quiet
bash "$steps" unlinked quiet :script stamp
[ -e stamp ] && [ ! -s stamp ] || failed 'the stamp is not an empty file'

# The same OUT_DIR gives the same words wherever it lies.
cp said first
mkdir -p elsewhere/package
cp script elsewhere
(cd elsewhere && TMPDIR=$work/elsewhere bash "$steps" run out said package script 2> /dev/null)
cmp first elsewhere/said || failed 'the words depend on the place'

touch secret
mkdir secrets
for link in "$work/secret" "$work/secrets" ../../../../../../../../etc/passwd; do
  program "ln -s '$link' \"\$OUT_DIR/link\""
  refuses "a link to $link" 'leads out of it: link'
done
program 'mkdir "$OUT_DIR-beside"; touch "$OUT_DIR-beside/file"; ln -s "$OUT_DIR-beside/file" "$OUT_DIR/link"'
refuses 'a link to a folder whose name starts alike' 'leads out of it: link'
program 'ln -s nowhere "$OUT_DIR/link"'
refuses 'a dangling link' 'leads nowhere: link'
program 'mkfifo "$OUT_DIR/pipe"'
refuses 'a pipe' 'no file: pipe'

program 'echo printed; echo complained >&2; exit 3'
refuses 'a script that fails' 'the build script of sums failed, with status 3'
grep -qx printed errors && grep -qx complained errors || failed 'what it printed is not shown'
program 'echo "cargo::error=no libsum here"'
refuses 'a script that says so' 'error: no libsum here'
program 'echo "cargo::rustc-link-libs=sum"'
refuses 'an unknown word' "isn't known: cargo::rustc-link-libs=sum"

for words in 'static=none|no libnone.a is in' 'raw-dylib=sum|kind of library' 'static:+shiny=sum|in a way'; do
  mkdir -p empty
  echo "cargo::rustc-link-lib=${words%|*}" > asked
  ! bash "$steps" links empty asked libraries own 2> errors || failed "${words%|*} is linked"
  grep -qF "${words#*|}" errors || failed "${words%|*} gives another error"
done

# The results of an earlier run, whose files Bazel may give as links.
mkdir given
echo text > given/a
ln -s "$PWD/given/a" given/link
printf 'words/a\tgiven/link\n' > list
rm -rf out
bash "$steps" take out taken quiet list
[ ! -L out/words/a ] && cmp out/words/a given/a && cmp taken quiet || failed 'an earlier run is not taken'
printf '../a\tgiven/a\n' > list
! bash "$steps" take out taken quiet list 2> errors || failed 'a name that leaves the folder is taken'
grep -qF 'leaves it: ../a' errors || failed 'such a name gives another error'
