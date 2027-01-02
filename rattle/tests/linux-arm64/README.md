<!-- Copyright 2026 RattleRack contributors -->
<!-- SPDX-License-Identifier: Apache-2.0 -->
# Tests of what no theorem covers on arm64 Linux

Each needs an arm64 machine. A compiler on any machine can build the programs for it.

| Folder | What it tests |
|---|---|
| [places](places/README.md) | A program's memory lies where the proofs take it to, or the program does without |
| `files` | The calls that the library makes otherwise there, and that Linux writes no more of a struct than the table says |
| `joined` | A program that is joined to C: how values pass, threads, and the exit |

`files/run.sh PROGRAM` runs the first's program. `joined/build.sh` builds the second's, which ends with 7 after `C says 42`.
