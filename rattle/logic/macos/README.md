# macOS's functions

A program on macOS calls Apple's library, libSystem, whose functions stay the same from one macOS to the next.

| Folder | What it is |
|---|---|
| `calls` | The table: what each function takes, may touch and may answer. **It is trusted** |
| `host` | macOS as a host for programs, and the proof that it offers each function of the table |
| `signatures` | What a crate assumes of each function. `host/src/Agrees.antt` proves that the table gives as much |
| `descriptors` | A layer over descriptors, as `../linux/descriptors` is |

A build for macOS lays the files in `../platform/macos` and `../system/macos` over those that they stand beside. They give
the target, which has x86-64's layouts and pages of 16 KiB, and the names of its calls.

`calls/tests/headers.py ANTT` compares the table with Apple's headers: how many arguments a function has, their
kinds and widths, the sizes of structs, and the numbers of commands. It needs Clang, and shows nothing about what a
function does. `generate.py ANTT` writes `signatures/src/Shapes.antt` from the table.
