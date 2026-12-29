# process

Starting other programs, in the form of Rust's `std::process`.

```rattle
use process::{Command, Stdio};

let output = Command::new("cc").arg("-c").arg("crc.c").output()?;
if !output.status.success() {
    println!("{}", String::from_utf8_lossy(&output.stderr));
}
```

The C library starts the program, by `posix_spawnp`. So a program that uses this crate calls foreign code: its rule needs `cc_deps = []`, and a proved one also `axioms = ["process"]`. On macOS it gets no verdict.

## What is proved

- **No call of this crate panics,** unless code that is passed to it does, such as an `AsRef` of your own.
- **An argument reaches start.c byte for byte, after those before it.** `Command::new` and `arg` promise this of the text that they hold, in which each word ends with a zero. A word with a zero of its own is noticed, and then the program isn't started: the call gives `ErrorKind::InvalidInput`. `args` adds each by the same code, and has no contract.
- **A descriptor that this crate opens for the program has an owner,** a value that closes it when it is dropped. So each is closed on every way out, errors too. That a drop closes it is `std`'s.
- **A program is waited for at most once.** After that its number isn't used again, since it may be another program's by then. `wait` gives the same status again, and `kill` does nothing.

The last two hold by how the code is built, and no contract states them. `tests/starting` tests both.

## What is assumed

`start.c` and the C library, by the three contracts in `src/ffi.rt`. They say only that the functions don't panic, and that `kill` ends. They take any arguments, and `start.c` checks what it needs of them, which `tests/refusing` tests.

Nothing is said of the other program: whether it runs, what it does or writes, or how it ends. `ExitStatus` is proved to read the number that `waitpid` gives as Linux and macOS lay it out, and not that the number is right.

## Differences from Rust's

- The program is found by this program's `PATH`, even if the command sets another.
- `ExitStatus::signal` needs no trait. There is no `exec`, `pre_exec`, `uid`, `gid`, `arg0` or `process_group`.
- A command that sets a stream to a file keeps that open until it is dropped, or the stream is set again.
- On Linux a program inherits a descriptor that foreign code opened without `O_CLOEXEC`, as from Rust. `std`'s are all closed there. On macOS it inherits only its standard streams.
