# Bootstrapping

The Rattle compiler is written in Rattle, so something else has to compile it first. We use AnTT for this, which means that you can build the whole toolchain from source without a prebuilt Rattle binary. See [building from source](../README.md#building-from-source) for the commands.

## Stages

`bootstrap.sh` runs a fixed schedule, similar to rustc's.

| Stage | Built by | Result |
|---|---|---|
| 0 | Cargo | AnTT |
| 1 | AnTT | A slow compiler without the prover |
| 2 | Stage 1 | The full compiler |
| 3 | Stage 2 | A dev build, which is fast enough to run O3 |
| 4 | Stage 3 | An O3 build |
| 5 | Stage 4 | Another O3 build, which must match stage 4 byte for byte |

The stages can be shared between two machines. `./bootstrap.sh --first FOLDER` runs stages 0 and 1, about four fifths of the time, and leaves their two executables in `FOLDER`. `./bootstrap.sh --rest FOLDER` goes on from those, in a checkout of the same commit. AnTT and the compiler are the same bytes in any folder and on any machine.

For stage 1, AnTT runs a small Rattle compiler that is itself written in AnTT. [The reference front end](../reference/README.md) lowers source to MIR, and a simple backend in `backend/` turns that MIR into an executable. This backend is verified against [the same theorem](../compiler/backend/refinement/README.md) as the main compiler, and AnTT checks its proof directly. That theorem assumes that the reference's MIR never faults, which we don't prove.

## On macOS

`bootstrap/macos.sh` builds the compiler, and AnTT, on a Mac with Apple silicon. It can't start from AnTT alone, since the first two stages write code for x86-64 only. Instead it starts from a compiler that one on Linux made for macOS out of the same sources. Only the baseline generator writes arm64, so [a small program](../tools/macos-optimizer/README.md) runs the optimizer's passes over the compiler first. The Mac's compiler then builds itself and that program in two folders, whose files must match byte for byte, and so do those of AnTT. With that compiler, Bazel then checks the logic and the library, and the script packs the results. They are for exactly that compiler and its `libantt.dylib`. The script's head says what it needs and how to run it.

A folder `macos` beside a crate's or a library's `src` has the files that differ there. The script lays them over a copy of the sources.

## Rechecking proofs

The `rattle` executable normally checks proofs itself, so a buggy compiler could accept a bad proof. For a program without `async`, assembly, or foreign code, you can instead [recheck its proofs](recheck/README.md) with AnTT alone and then compile it with the bootstrap backend.

## What is trusted

- AnTT and the Rust toolchain that builds it.
- The reference front end, which is not verified.
- The semantics of MIR and the model of x86 and Linux.
- The shell scripts that drive the build.

The final `rattle` executable is not verified, since it statically links AnTT (written in Rust) and `bootstrap.sh` builds it without checking proofs. [BACKEND.md](BACKEND.md) has the precise theorem, the full trusted base and the backend's design.

<!-- Modified by RattleRack contributors, 2026. -->
