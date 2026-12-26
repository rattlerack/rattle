# The order of memory between threads

x86-64 keeps each thread's loads in order, and its stores. Arm's processors don't, unless an instruction asks for it. So on macOS an atomic load is an `LDAR` and an atomic store an `STLR`, or an instruction that does both, and so is each read of a table of generic code that another thread may be building.

No proof covers what that order gives two threads on Arm. These two programs test it on a Mac with Apple silicon:

| Program | What it does |
|---|---|
| `passing ROUNDS` | One thread writes data and then marks it as ready. The other reads the mark and then the data, and counts how often the data was older |
| `tables` | Two threads use the same generic code for the first time at the same moment, for 4,096 types |

With ordinary loads and stores in place of the ordered ones, `passing 200000` fails: it saw thousands of old values within a second on an M1 Pro, and a few on a virtual M1. `tables` didn't fail then, so it shows only that the tables work. Apple's processors change the order less often than Arm allows, so a pass is no proof.

The library's own tests of threads, in [`tests/library/threads`](../../library/threads), didn't fail then either. They test what the library does, and not this order.
