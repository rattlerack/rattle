# Release

What the release of upstream's commit `3237c1496bb7566637d2bacf51c67d8c984d4e56` holds, under which
names, and for which platforms. A downloader relies on this.

## URL scheme

An asset's URL is

    https://github.com/rattlerack/rattle/releases/download/ci-3237c14-run-50479588012/ASSET

where `ASSET` is a name in the table below.

## Assets

| Asset | What | Platform |
|---|---|---|
| `rattle-linux-x86_64` | The compiler, a static executable | Linux on x86-64 with AVX2 |
| `checked-linux-x86_64.tar.gz` | The recorded proof results of the logic and the library | Linux on x86-64 with AVX2 |
| `antt-linux-x86_64` | AnTT, the proof checker, a static executable | Linux on x86-64 |
| `antt-macos-arm64` | AnTT | macOS on arm64 (Apple silicon) |
| `SHA256SUMS` | The SHA-256 of every other asset, in `sha256sum` format | |
| `LICENSE`, `NOTICE` | Rattle's licence, Apache-2.0, and its notices | |
| `THIRD-PARTY-NOTICES.txt` | The licences of the Rust standard library and of the crates built into the executables | |

Rattle supports only x86-64 Linux: its compiler emits x86-64 Linux executables and is bootstrapped
by compiling itself, so `rattle` and `checked.tar.gz` exist for that platform alone. AnTT is a Rust
program and is built for each platform listed.

There is no Windows asset: AnTT's memory reservations, signal handling and proof cache use Unix
interfaces. On Windows, run `antt-linux-x86_64` (and `rattle-linux-x86_64`) under WSL2.

The release also holds `rattle`, `antt` and `checked.tar.gz`, the names under which the bootstrap's
outputs were first published. They are the same files as `rattle-linux-x86_64`, `antt-linux-x86_64`
and `checked-linux-x86_64.tar.gz`.

## Digests

| Asset | SHA-256 |
|---|---|
| `rattle-linux-x86_64` | `f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0` |
| `checked-linux-x86_64.tar.gz` | `5e7eba556b6e8ea40790132df99c77328b25a58ea0beb02f2bbf1f9613d0f785` |
| `antt-linux-x86_64` | `b12655e486378fda14d5805cf123813d46eb5ba2125af5039b4946b3406064f8` |

`SHA256SUMS` lists these and every other asset.

A published asset is never replaced. A new platform's assets are added beside the others, and
`SHA256SUMS` is the one file that is then uploaded again: its new copy holds every line of the old one
and the lines of the new assets, so a line once in it never changes.

## How each is made

| Assets | Made by |
|---|---|
| Linux x86-64 | The `bootstrap` workflow: upstream's unmodified `rattle/bootstrap.sh` on GitHub's `ubuntu-latest` runner, and `bootstrap/pack-checked.sh` on this branch's adapter commit for `checked.tar.gz`. The `release` workflow copies them to their platform names after checking their digests; it does not build them again. |
| `antt-macos-arm64` | The `release` workflow on GitHub's macOS arm64 runner: Cargo builds the `antt` package of upstream's commit from its `Cargo.lock`, with the toolchain `antt/rust-toolchain.toml` names and the Rust flags of `rattle/bazel/rust.bzl`, as the bootstrap builds it. |

The `release` workflow runs when dispatched with a platform, one run per platform. A run for a
platform whose assets the release already holds builds nothing and changes nothing, and says so.

## Compilers of other commits

The `bootstrap` workflow, dispatched with another commit of this fork as `commit`, bootstraps that
commit's tree and publishes its compiler into the release `rattle-COMMIT12`, where `COMMIT12` is the
commit's first 12 hexadecimal digits:

    https://github.com/rattlerack/rattle/releases/download/rattle-COMMIT12/ASSET

| Asset | What |
|---|---|
| `rattle-linux-x86_64` | The compiler, a static executable for Linux on x86-64 with AVX2 |
| `SHA256SUMS` | The SHA-256 of every other asset |
| `LICENSE`, `NOTICE` | The commit's licence and notices |
| `THIRD-PARTY-NOTICES.txt` | As above; the workflow refuses a commit whose `antt/Cargo.lock` or `antt/rust-toolchain.toml` differs from upstream's |

Such a release holds no AnTT and no proof results, and its digests are not compared with any earlier
build. The same rules hold: nothing published is replaced.
