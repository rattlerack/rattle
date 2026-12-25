# Programs for macOS

The step `verdict` makes a program for macOS on arm64 with this crate, out of the MIR that the program's proofs are about and nothing else.

| Part | What covers it |
|---|---|
| The program's contracts | Their proofs, as on Linux |
| The code of each function | The proof of [the baseline generator](../../codegen/baseline), which holds for arm64 too |
| How the pieces are put together, [the start and the calls](../runtime), [the link](../link) | Tests |
| The program's memory and threads, and macOS's library | Trusted |
