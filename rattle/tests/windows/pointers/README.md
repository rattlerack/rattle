# Pointers to functions that follow Microsoft's convention

`extern "win64" fn(..)` is a type of Windows' `core` alone (`library/core/windows`), so these sources compile for
`x86_64-windows` only.

| File | What |
|---|---|
| `pointers.rt`, `pointers.c` | Calls through such pointers, in both directions. The C file needs a compiler that knows `ms_abi` |
| `win64.rt`, `win64.stderr` | What the type checker refuses, and its messages |
