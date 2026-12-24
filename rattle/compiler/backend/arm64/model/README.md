# What an arm64 processor does

`src` says what words of code mean and what each instruction does. **It is trusted:** the proofs about arm64 code
assume it, and no proof can show that a real processor follows it. So it is compared with one:

    tests/compare.py ANTT [COUNT [richer]]

This needs a Mac with Apple silicon and Clang. `richer` takes the instructions that only the optimizer writes.

The comparison looks at one instruction at a time, and at X0 to X30, the stack pointer, the flags, the vector
registers, the program counter, memory, and whether the processor faults. It doesn't look at:

- X18, which macOS keeps for itself;
- the order in which other threads see memory;
- atomic accesses at an address that isn't a multiple of their size.

The model gives no meaning to a load, a store or an atomic access by the stack pointer. A processor faults there
unless the pointer is a multiple of 16.
