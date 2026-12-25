#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# Tests notices.sh on a small repository of its own, with a stand-in for `curl`. It downloads nothing.
# Each source of notices has a text that no other has, so leaving one out fails.

set -euo pipefail
script=$(cd "$(dirname "$0")" && pwd)/notices.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
repo=$work/repo
mkdir -p "$work/bin" "$work/web" "$repo/.github/release"

# It gives the file of an address's last part.
cat > "$work/bin/curl" << 'END'
#!/bin/bash
while [ $# -gt 1 ]; do [ "$1" != -o ] || out=$2; shift; done
cp "$WEB/${1##*/}" "$out"
END
chmod +x "$work/bin/curl"
export WEB=$work/web PATH=$work/bin:$PATH

# put FILE TEXT
put() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" > "$1"; }
sum() { shasum -a 256 < "$1" | cut -d ' ' -f 1; }

# Makes what the script downloads and the commit that names it, from the folders below $work/made.
crate=$work/made/outer-1.2.3 src=$work/made/rust-src-nightly rustc=$work/made/rustc-nightly-x86_64-unknown-linux-gnu
library=$src/rust-src/lib/rustlib/src/rust/library doc=$rustc/rustc/share/doc/rust
commit() {
  tar -czf "$WEB/outer-1.2.3.crate" -C "$work/made" outer-1.2.3
  tar -cJf "$WEB/rust-src-nightly.tar.xz" -C "$work/made" rust-src-nightly
  tar -cJf "$WEB/rustc-nightly-x86_64-unknown-linux-gnu.tar.xz" -C "$work/made" rustc-nightly-x86_64-unknown-linux-gnu
  cat > "$WEB/manifest.toml" << END
[pkg.rust-src.target."*"]
xz_url = "https://example.org/rust-src-nightly.tar.xz"
xz_hash = "$(sum "$WEB/rust-src-nightly.tar.xz")"
[pkg.rustc.target.aarch64-apple-darwin]
xz_url = "https://example.org/another.tar.xz"
xz_hash = "0"
[pkg.rustc.target.x86_64-unknown-linux-gnu]
xz_url = "https://example.org/rustc-nightly-x86_64-unknown-linux-gnu.tar.xz"
xz_hash = "$(sum "$WEB/rustc-nightly-x86_64-unknown-linux-gnu.tar.xz")"
END
  put "$repo/.github/actions/prepare/action.yml" "        RUST_MANIFEST_URL: https://example.org/manifest.toml
        RUST_MANIFEST_SHA256: $(sum "$WEB/manifest.toml")"
  put "$repo/antt/Cargo.lock" "version = 4

[[package]]
name = \"antt\"
version = \"0.1.0\"
dependencies = [
 \"outer\",
]

[[package]]
name = \"outer\"
version = \"1.2.3\"
source = \"${SOURCE:-registry+https://github.com/rust-lang/crates.io-index}\"
checksum = \"$(sum "$WEB/outer-1.2.3.crate")\""
  git -C "$repo" add -A
  git -C "$repo" -c user.name=test -c user.email=test@example.org commit -q --allow-empty -m test
}

fill() {
  rm -rf "$work/made" "$repo"/{antt,rattle,x86-model}
  put "$repo/rattle/NOTICE" "text of rattle's notice"
  put "$repo/rattle/LICENSE" "a shared text"
  put "$repo/rattle/library/third_party/one/LICENSE-MIT" "text of the library's port"
  put "$repo/rattle/library/core/src/third_party/two/UNLICENSE" "text of a crate's own port"
  put "$repo/rattle/third_party/three/COPYRIGHT" "text of the compiler's port"
  put "$repo/rattle/compiler/walk/src/third_party/four/AUTHORS" "text of a compiler crate's own port"
  put "$repo/rattle/compiler/Copying.antt" "text of no notice"
  put "$repo/antt/NOTICE.md" "text of antt's notice"
  put "$repo/antt/third_party/five/LICENSE" "text of antt's port"
  put "$repo/antt/mathlib/third_party/six/LICENSE" "text of what no release holds"
  put "$repo/x86-model/x86/NOTICE" "text of the model's notice"
  put "$repo/x86-model/third_party/cephes/readme" "text of Cephes"
  put "$crate/Cargo.toml" 'license = "MIT OR Apache-2.0"'
  put "$crate/LICENSE" "text of the crate"
  put "$crate/c_src/inner/LICENSE" "text of what the crate holds"
  put "$src/version" "1.99.0-nightly"
  put "$src/COPYRIGHT" "text of Rust's copyright"
  put "$src/LICENSE-APACHE" "text of Rust's Apache licence"
  put "$src/LICENSE-MIT" "text of Rust's MIT licence"
  put "$library/compiler-builtins/LICENSE.txt" "text of a part of Rust's library"
  put "$library/vendor/below-0.1.0/Cargo.toml" 'license = "MIT/Apache-2.0"'
  put "$library/vendor/below-0.1.0/LICENSE" "text of a crate below Rust's library"
  put "$library/vendor/below-0.1.0/COPYING" "a shared text"
  put "$library/vendor/r-efi-5.3.0/Cargo.toml" 'license = "MIT"'
  put "$doc/COPYRIGHT-library.html" '<h2 id="in-tree-files">In-tree files</h2>
<p> License: <b>Unicode-3.0</b> </p>
    Copyright: text of one &amp; another in the library
<h2 id="out-of-tree-dependencies">Others</h2> text of what is told elsewhere'
  for name in Apache-2.0 BSD-2-Clause LLVM-exception MIT NCSA Unicode-3.0; do put "$doc/licenses/$name.txt" "text of Rust's $name"; done
  put "$doc/licenses/GPL-2.0-only.txt" "text of a licence of the compiler alone"
}

git init -q "$repo"
cp "$script" "$repo/.github/release"
run() { rm -f "$work/file"; "$repo/.github/release/notices.sh" HEAD "$work/file" > "$work/out" 2>&1; }
refuses() { commit; ! run && [ ! -e "$work/file" ] && grep -qF -- "error: $1" "$work/out" || { echo "this should be refused with: $1"; cat "$work/out"; exit 1; }; }
count() { grep -cxF -- "$1" "$work/file" || true; }

fill
commit
run || { echo "this should pass"; cat "$work/out"; exit 1; }
wanted="a shared text
text of rattle's notice
text of the library's port
text of a crate's own port
text of the compiler's port
text of a compiler crate's own port
text of antt's notice
text of antt's port
text of the model's notice
text of Cephes
text of the crate
text of what the crate holds
text of Rust's copyright
text of Rust's Apache licence
text of Rust's MIT licence
text of a part of Rust's library
text of a crate below Rust's library
Copyright: text of one & another in the library
text of Rust's Apache-2.0
text of Rust's BSD-2-Clause
text of Rust's LLVM-exception
text of Rust's MIT
text of Rust's NCSA
text of Rust's Unicode-3.0"
while read -r text; do
  [ "$(count "$text")" = 1 ] || { echo "the notices should have this once: $text"; exit 1; }
done <<< "$wanted"
! grep -E 'text of (no notice|what no release|what is told|a licence of the compiler)' "$work/file" || { echo "the notices shouldn't have that"; exit 1; }
for path in rattle/LICENSE rust/library/vendor/below-0.1.0/COPYING "- crates/outer-1.2.3: MIT OR Apache-2.0" "- rust/library/vendor/below-0.1.0: MIT/Apache-2.0"; do
  [ "$(count "$path")" = 1 ] || { echo "the notices should name this once: $path"; exit 1; }
done
cp "$work/file" "$work/first"
run && cmp "$work/first" "$work/file" || { echo "a second run should give the same file"; exit 1; }
! "$repo/.github/release/notices.sh" HEAD "$work/file" 2> "$work/out" && grep -q "exists" "$work/out" || { echo "it should overwrite no file"; exit 1; }

fill && rm "$repo/rattle/NOTICE"
refuses "commit " && grep -q "has no rattle/NOTICE" "$work/out"
fill && rm "$repo/rattle/library/third_party/one/LICENSE-MIT" && put "$repo/rattle/library/third_party/one/code.rt" code
refuses "no licence in: rattle/library/third_party/one/"
fill && put "$repo/rattle/compiler/walk/src/third_party/seven/code.rt" code
refuses "no licence in: rattle/compiler/walk/src/third_party/seven/"
fill && : > "$repo/antt/third_party/five/LICENSE"
refuses "antt/third_party/five/LICENSE is empty"
fill && rm -r "$crate/LICENSE" "$crate/c_src"
refuses "crates/outer-1.2.3 has no licence file"
fill && put "$crate/Cargo.toml" 'license = "MIT AND GPL-3.0-only"'
refuses "someone has to read the licence of crates/outer-1.2.3: MIT AND GPL-3.0-only"
fill && put "$crate/Cargo.toml" 'license-file = "LICENSE"'
refuses "someone has to read the licence of crates/outer-1.2.3: it names none"
fill
SOURCE=git+https://example.org/outer refuses "outer 1.2.3 isn't from crates.io"
fill && rm "$library"/vendor/below-0.1.0/{LICENSE,COPYING}
refuses "rust/library/vendor/below-0.1.0 has no licence file"
fill && put "$doc/COPYRIGHT-library.html" "<h2>Another form</h2>"
refuses "Rust's COPYRIGHT-library.html has another form"

fill
commit
for file in outer-1.2.3.crate manifest.toml rust-src-nightly.tar.xz rustc-nightly-x86_64-unknown-linux-gnu.tar.xz; do
  cp "$WEB/$file" "$work/kept"
  echo spoiled >> "$WEB/$file"
  ! run && grep -q "$file doesn't have the sum" "$work/out" || { echo "a spoiled $file should be refused"; cat "$work/out"; exit 1; }
  cp "$work/kept" "$WEB/$file"
done
run || { echo "this should pass again"; cat "$work/out"; exit 1; }
echo "notices.sh passes its test."
