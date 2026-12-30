# Releases

What this repository's releases hold, and under which names. A downloader relies on this.

A release is one commit's build for one platform. Its tag is `rattle-COMMIT12-PLATFORM`, where `COMMIT12` is the
commit's first 12 hexadecimal digits, and an asset's URL is

    https://github.com/rattlerack/rattle/releases/download/rattle-COMMIT12-PLATFORM/ASSET

| Platform | The executables run on |
|---|---|
| `linux-x86_64` | Linux on x86-64 with AVX2. On Windows, run them under WSL2 |
| `macos-arm64` | macOS on Apple silicon, from macOS 14.4 on |

| Asset | What |
|---|---|
| `rattle-PLATFORM` | The compiler. On Linux, a static executable |
| `libantt-macos-arm64.dylib` | On macOS alone: AnTT as the library that the compiler loads. It has to lie beside the compiler, as `libantt.dylib` |
| `antt-PLATFORM` | AnTT, the proof checker. On Linux, a static executable |
| `rattle-format-PLATFORM` | The formatter for Rattle's sources, which is proved to keep a file's tokens and comments in order, apart from commas |
| `checked-PLATFORM.tar.gz` | The recorded proof results of the logic and the library, for that compiler alone, with that library on macOS |
| `SHA256SUMS` | The SHA-256 of every other asset, in `sha256sum` format |
| `LICENSE`, `NOTICE` | Rattle's licence, Apache-2.0, and its notices |
| `THIRD-PARTY-NOTICES.txt` | The credits and licences of the work by others in these files: what Rattle and AnTT ported, the crates that they are built with, and Rust's standard library |

A release holds all of these from the moment that it is public, and is never changed after that.

## How one is made

The `bootstrap` workflow builds a branch's or a tag's commit from source, on GitHub's runners, from nothing or from a
published compiler. The `release` workflow
puts one platform's assets of such a run into a draft. Each job that made or tested one of the assets has to have passed. The run
may be of another commit, if its sources are the same. What Linux made may also be of sources that differ in the files
that [`only-on-macos`](bootstrap/only-on-macos) lists, which only the jobs on a Mac read. For macOS the run is one with
`macos`, or one with `macos_from`, which went on from an earlier run. A release's notes name the runs.

For macOS a file in [`from-earlier-runs`](release/from-earlier-runs), named after the run, can take what was built on a Mac from
earlier runs of other sources. It lists every file that differs, with why that changes nothing, and
[`gather.sh`](release/gather.sh) says what else has to hold. The release's notes then name each of those runs with its commit.

If GitHub has no Mac free, one of our own can do the jobs that the workflow has on a Mac, but for building AnTT. That is then from
the earlier run that a file in [`on-our-mac`](release/on-our-mac) names, and nothing that AnTT is built from may differ.
[`from-our-mac.sh`](release/from-our-mac.sh) puts such a release's files together, and says what else has to hold: the compiler has to be the
same bytes as on Linux. The release's notes say what was made on that Mac.

`.github/release/publish.sh --make-public TAG` makes a draft public, after checking that
it is complete.

The compiler and AnTT are the same bytes whatever folder they are built in, which the `bootstrap` workflow checks.

For macOS it builds AnTT on GitHub's Macs. Apple's linker and SDK go into AnTT and its library, so those two depend on the
version of Xcode, which a release's notes name. The compiler links itself, and is the same file from Linux and from a Mac.

## Earlier releases

Two releases have other names, and stay as they are.

| Tag | What it holds |
|---|---|
| `ci-3237c14-run-50479588012` | The compiler, AnTT and proof results of upstream's commit `3237c1496bb7566637d2bacf51c67d8c984d4e56`, under the names above for `linux-x86_64`, and once more as `rattle`, `antt` and `checked.tar.gz` |
| `rattle-4c4fc398e1ef` | The compiler alone, of this repository's commit `4c4fc398e1ef` |

| Asset of the first | SHA-256 |
|---|---|
| `rattle-linux-x86_64` | `f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0` |
| `checked-linux-x86_64.tar.gz` | `5e7eba556b6e8ea40790132df99c77328b25a58ea0beb02f2bbf1f9613d0f785` |
| `antt-linux-x86_64` | `b12655e486378fda14d5805cf123813d46eb5ba2125af5039b4946b3406064f8` |
