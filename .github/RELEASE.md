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
| `SHA256SUMS` | The SHA-256 of every other asset, in `sha256sum` format | |
| `LICENSE`, `NOTICE` | Rattle's licence, Apache-2.0, and its notices | |
| `THIRD-PARTY-NOTICES.txt` | The licences of the Rust standard library and of the crates built into the executables | |

Linux on x86-64 is the one platform published. Rattle supports only x86-64 Linux: its compiler emits
x86-64 Linux executables and is bootstrapped by compiling itself. There is no macOS or Windows asset.
On Windows, run `rattle-linux-x86_64` and `antt-linux-x86_64` under WSL2.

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

A published asset is never replaced. `SHA256SUMS` changes only by gaining the lines of assets added later, so a
line once in it never changes.

## What they were built from

The compiler and AnTT are what upstream's own, unmodified `rattle/bootstrap.sh` builds from upstream's commit.
`checked-linux-x86_64.tar.gz` holds the proof results that `bootstrap/pack-checked.sh` recorded with them.

## Compilers of other commits

The compiler of another commit of this fork, bootstrapped from that commit's tree, is in the release
`rattle-COMMIT12`, where `COMMIT12` is the commit's first 12 hexadecimal digits:

    https://github.com/rattlerack/rattle/releases/download/rattle-COMMIT12/ASSET

| Asset | What |
|---|---|
| `rattle-linux-x86_64` | The compiler, a static executable for Linux on x86-64 with AVX2 |
| `SHA256SUMS` | The SHA-256 of every other asset |
| `LICENSE`, `NOTICE` | The commit's licence and notices |
| `THIRD-PARTY-NOTICES.txt` | As above |

Such a release holds no AnTT and no proof results, and its digests are not compared with any earlier
build. The same rules hold: nothing published is replaced.
