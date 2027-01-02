# Linux's system calls

| Folder | What it is |
|---|---|
| `table` | The rows of the x86 model that `calls` reads |
| `calls` | The table: what each call takes, may touch and may answer |
| `signatures` | What a crate assumes of each call. `host/tests` proves that the table gives as much |
| `host` | Linux as a host for programs, and the proof that it offers each call of the table |
| `inputs` | The arguments and the environment that a program starts with |
| `descriptors` | A layer over descriptors, in which each number is unique at any time |

## Linux on arm64

A build for it lays the files in each folder's `linux-arm64` over those that they stand beside. **On arm64 the table is trusted**,
since no model of that processor and its kernel stands behind it. Its rows are the x86 model's with these changes, all in
`calls/linux-arm64/src`:

- Each call has arm64's number (`Numbers.antt`). 29 of x86-64's names have no call there, such as `open`, `stat` and `poll`
  (`Calls.antt`).
- `struct stat` has 128 bytes, `struct epoll_event` 16 and `struct semid64_ds` 88 (`with_size` in `SystemCalls.antt`).
- `O_DIRECT`, `O_DIRECTORY` and `O_NOFOLLOW` are other bits (`may_open` and `may_start`).

`calls/linux-arm64/tests/headers.py ANTT [COMPILER...]` compares all of them with Linux's own headers for arm64, and shows
nothing about what a call does. `bootstrap/linux-arm64.sh ANTT --check` shows that the files which repeat the table are
current, and that the runtime for arm64 makes the same calls by the same numbers.
