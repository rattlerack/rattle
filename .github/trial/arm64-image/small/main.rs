// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

#![no_main]

use std::cell::Cell;

#[link(name = "rattle.imports", kind = "static", modifiers = "+verbatim")]
unsafe extern "C" {}

thread_local!(static CALLS: Cell<u64> = const { Cell::new(0) });

/// Counts the calls of each thread, and allocates.
#[unsafe(no_mangle)]
extern "C" fn count_calls(text: *const u8, len: usize) -> u64 {
    let text = unsafe { std::slice::from_raw_parts(text, len) }.to_vec();
    println!("{}", String::from_utf8_lossy(&text));
    CALLS.with(|it| {
        it.set(it.get() + 1);
        it.get()
    })
}
