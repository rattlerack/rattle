<!-- Copyright 2026 RattleRack contributors -->
<!-- SPDX-License-Identifier: Apache-2.0 -->
# Where a program's memory lies on arm64 Linux

The proofs about a function's code take all of its memory to lie below 2^47. Linux on arm64 would put it near 2^48, so the
runtime names the place of each mapping, gives back one that came elsewhere, and after a few tries takes it as refused. No
theorem covers that, and these cases test it:

    run.sh PROGRAM ABOVE

`PROGRAM` is `src/main.rt`, and `ABOVE` is `above.c`, built by the machine's C compiler. `above.c` traces the program and has
Linux put its mappings above 2^47.

| Case | What has to happen |
|---|---|
| `start`: the copy of the arguments' strings | The process ends as an overflow does |
| `stack`: the main thread's stack | The same |
| `running`: memory that the program asks for, and a new thread's stack | The program gets neither, and goes on |
| `remap`: Linux moves no pages | The program copies them instead |

In each, every mapping above 2^47 is given back at once. The program itself is linked at a fixed address, so Linux puts it
there or doesn't start it.
