<!-- Copyright 2026 RattleRack contributors -->
<!-- SPDX-License-Identifier: Apache-2.0 -->
# The optimizer for the compiler on arm64

The compiler for macOS, or for Linux on arm64, is a program like any other, and only the baseline generator writes arm64. That generator shares one copy of each generic function, so a compiler that it alone builds is many times slower than Linux's.

This program runs O3's passes over MIR first, and leaves the machine code to the baseline generator. `bootstrap/steps.sh` has it write the compiler's objects, and its own, in place of `rattle object`:

```sh
macos_optimizer object --target TARGET --crate-name NAME --output NAME.object NAME.bodies BELOW.bodies..
```

It refuses to write an object with a function whose code can't be arm64's.

## What it changes in the compiler

It is built from a copy of the compiler's sources in which `write_arm64`, in `bootstrap/steps.sh`, changes these lines. It stops with the file and the line that it looked for if one of them is no longer there once, as after a merge from upstream. Then find what took its place, and put that into `write_arm64`.

- **`Processor::X86_64`** in `code.rt`, `copies.rt`, `define.rt` and `output.rt` of `compiler/backend/codegen/src` becomes `Processor::Aarch64`. The steps that compile a crate apart name their processor there, since the compiler itself has them write x86-64 alone.
- **`vec![0x0F, 0x0B]`** in `output.rt` becomes the bytes of `brk #0`. It is the code that stands for a thunk which can't be called, and on x86-64 it is `ud2`.
- **`inlining_fuel`, `tiny_size` and `hot_size`** in `compiler/backend/passes/optimize/src/heuristics/budget.rt` become 0. The baseline generator's code is long, so with O3's own limits the compiler is twice as large, and hardly faster.

If another place comes to name the processor, the optimizer would write x86-64 again, and then refuses its own object.

**No theorem covers what it writes,** and none covers a `rattle` executable on Linux either. It builds the compiler alone. No program of a user's goes through it: a verdict for arm64 still takes the MIR that was proved, and the baseline generator's code for that.

It isn't part of the compiler's sources, so a change here changes no hash that the compiler puts into its files.
