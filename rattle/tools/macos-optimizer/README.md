<!-- Copyright 2026 RattleRack contributors -->
<!-- SPDX-License-Identifier: Apache-2.0 -->
# The optimizer for the Mac's compiler

The compiler for macOS is a program like any other, and only the baseline generator writes arm64. That generator shares one copy of each generic function, so a compiler that it alone builds is many times slower than Linux's.

This program runs O3's passes over MIR first, and leaves the machine code to the baseline generator. `bootstrap/steps.sh` has it write the compiler's objects, and its own, in place of `rattle object`:

```sh
macos_optimizer object --target aarch64-macos --crate-name NAME --output NAME.object NAME.bodies BELOW.bodies..
```

It is built from a copy of the compiler's sources in which `write_arm64` has changed a few lines, such as those that name the processor. It refuses to write an object with a function whose code can't be arm64's.

**No theorem covers what it writes,** and none covers a `rattle` executable on Linux either. It builds the compiler alone. No program of a user's goes through it: a verdict for macOS still takes the MIR that was proved, and the baseline generator's code for that.

It isn't part of the compiler's sources, so a change here changes no hash that the compiler puts into its files.
