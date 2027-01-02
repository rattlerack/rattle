// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

//! A trial of joining a program to a static image on arm64, as compiler/backend/abi/ffi/hosted does on x86-64.
//!
//! join imports NAMES OUTPUT: writes the object with `main` and a jump for each name, one on a line.
//! join join IMAGE PROGRAM OUTPUT: puts the program after the image that was linked with that object.
//!
//! The program is a position-independent ELF file that is linked at 0 and needs no relocations. Its section `.wanted` has
//! an entry of 128 bytes for each function that it calls: 120 for the name, and a word for the distance from the jump to
//! the program's start, which this fills in.

use std::collections::HashMap;
use std::{env, fs, process};

/// The largest page that Linux has on arm64.
const PAGE: u64 = 1 << 16;
const TABLE: &str = ".rattle.imports";
const IMPORT: u8 = 0xf4;
const PT_LOAD: u32 = 1;
const PT_PHDR: u32 = 6;
const EM_AARCH64: u16 = 183;
const R_ADR_GOT_PAGE: u64 = 311;
const R_LD64_GOT_LO12_NC: u64 = 312;
const WANTED: usize = 128;

/// `adr x16, word; ldr x17, [x16]; add x16, x16, x17; br x16; word:`, which keeps the arguments of `main`.
const ENTER: [u32; 4] = [0x1000_0090, 0xF940_0211, 0x8B11_0210, 0xD61F_0200];
/// `adrp x16, entry; ldr x16, [x16, entry]; br x16`, through the global offset table.
const JUMP: [u32; 3] = [0x9000_0010, 0xF940_0210, 0xD61F_0200];

fn fail(text: &str) -> ! {
    eprintln!("error: {text}");
    process::exit(1)
}

fn words(out: &mut Vec<u8>, words: &[u32]) {
    words.iter().for_each(|it| out.extend_from_slice(&it.to_le_bytes()));
}

fn longs(out: &mut Vec<u8>, longs: &[u64]) {
    longs.iter().for_each(|it| out.extend_from_slice(&it.to_le_bytes()));
}

fn pad(out: &mut Vec<u8>, to: usize) {
    out.resize(out.len().next_multiple_of(to), 0);
}

fn first_code() -> Vec<u8> {
    let mut out = Vec::new();
    words(&mut out, &ENTER);
    longs(&mut out, &[0]);
    out
}

fn imports(names: &[&str]) -> Vec<u8> {
    let (mut table, mut relocations) = (first_code(), Vec::new());
    let (mut symbols, mut strings) = (vec![0u8; 24], vec![0u8]);
    let mut symbol = |name: &str, info: u8, section: u16| {
        symbols.extend_from_slice(&(strings.len() as u32).to_le_bytes());
        symbols.extend_from_slice(&[info, 0]);
        symbols.extend_from_slice(&section.to_le_bytes());
        longs(&mut symbols, &[0, 0]);
        strings.extend_from_slice(name.as_bytes());
        strings.push(0);
    };
    symbol("main", 0x12, 1);
    for (index, name) in names.iter().enumerate() {
        table.push(IMPORT);
        table.extend_from_slice(name.as_bytes());
        table.push(0);
        // arm64's instructions have to be aligned, unlike x86-64's.
        pad(&mut table, 4);
        let at = table.len() as u64;
        words(&mut table, &JUMP);
        symbol(name, 0x10, 0);
        let of = (index as u64 + 2) << 32;
        longs(&mut relocations, &[at, of | R_ADR_GOT_PAGE, 0, at + 4, of | R_LD64_GOT_LO12_NC, 0]);
    }

    let mut file = vec![0u8; 64];
    let mut sections = vec![0u8; 64];
    // name, type, flags, contents, link, info, alignment, size of an entry
    for (name, kind, flags, contents, link, info, align, entry) in [
        (TABLE, 1u32, 6u64, table, 0u32, 0u32, 8u64, 0u64),
        (".rela.rattle.imports", 4, 0, relocations, 3, 1, 8, 24),
        (".symtab", 2, 0, symbols, 5, 1, 8, 24),
        (".note.GNU-stack", 1, 0, Vec::new(), 0, 0, 1, 0),
        (".strtab", 3, 0, Vec::new(), 0, 0, 1, 0),
    ] {
        let at = strings.len() as u32;
        strings.extend_from_slice(name.as_bytes());
        strings.push(0);
        let contents = if kind == 3 { strings.clone() } else { contents };
        pad(&mut file, 16);
        words(&mut sections, &[at, kind]);
        longs(&mut sections, &[flags, 0, file.len() as u64, contents.len() as u64]);
        words(&mut sections, &[link, info]);
        longs(&mut sections, &[align, entry]);
        file.extend_from_slice(&contents);
    }
    pad(&mut file, 16);
    let start = file.len() as u64;
    let count = (sections.len() / 64) as u16;
    file.extend_from_slice(&sections);

    let mut header = b"\x7fELF\x02\x01\x01".to_vec();
    header.resize(16, 0);
    header.extend_from_slice(&1u16.to_le_bytes());
    header.extend_from_slice(&EM_AARCH64.to_le_bytes());
    words(&mut header, &[1]);
    longs(&mut header, &[0, 0, start]);
    words(&mut header, &[0]);
    [64u16, 0, 0, 64, count, 5].iter().for_each(|it| header.extend_from_slice(&it.to_le_bytes()));
    file[..64].copy_from_slice(&header);
    file
}

fn u16_at(file: &[u8], at: usize) -> u16 {
    u16::from_le_bytes(file[at..at + 2].try_into().unwrap())
}

fn u32_at(file: &[u8], at: usize) -> u32 {
    u32::from_le_bytes(file[at..at + 4].try_into().unwrap())
}

fn u64_at(file: &[u8], at: usize) -> u64 {
    u64::from_le_bytes(file[at..at + 8].try_into().unwrap())
}

fn string_at(bytes: &[u8]) -> &str {
    let end = bytes.iter().position(|it| *it == 0).unwrap_or_else(|| fail("a name has no end"));
    std::str::from_utf8(&bytes[..end]).unwrap_or_else(|_| fail("a name isn't text"))
}

#[derive(Clone, Copy, Debug)]
struct Segment {
    kind: u32,
    flags: u32,
    offset: u64,
    address: u64,
    file_size: u64,
    memory_size: u64,
    align: u64,
}

fn segments(file: &[u8]) -> Vec<Segment> {
    if !file.starts_with(b"\x7fELF\x02\x01\x01") || u16_at(file, 18) != EM_AARCH64 {
        fail("this isn't an ELF file for arm64");
    }
    let start = u64_at(file, 32) as usize;
    let read = |index: usize| {
        let at = start + index * 56;
        Segment {
            kind: u32_at(file, at),
            flags: u32_at(file, at + 4),
            offset: u64_at(file, at + 8),
            address: u64_at(file, at + 16),
            file_size: u64_at(file, at + 32),
            memory_size: u64_at(file, at + 40),
            align: u64_at(file, at + 48),
        }
    };
    (0..u16_at(file, 56) as usize).map(read).collect()
}

/// The address, offset and size of a section.
fn section(file: &[u8], name: &str) -> (u64, usize, usize) {
    let (start, count) = (u64_at(file, 40) as usize, u16_at(file, 60) as usize);
    let names = u64_at(file, start + u16_at(file, 62) as usize * 64 + 24) as usize;
    for index in 0..count {
        let at = start + index * 64;
        if string_at(&file[names + u32_at(file, at) as usize..]) == name {
            return (u64_at(file, at + 16), u64_at(file, at + 24) as usize, u64_at(file, at + 32) as usize);
        }
    }
    fail(&format!("there is no section {name}"))
}

/// Where the jump for each name is, from the table's start.
fn entries(table: &[u8]) -> HashMap<&str, u64> {
    let (mut found, mut at) = (HashMap::new(), first_code().len());
    while at < table.len() {
        if table[at] != IMPORT {
            fail("the table is damaged");
        }
        let name = string_at(&table[at + 1..]);
        at = (at + name.len() + 2).next_multiple_of(4);
        found.insert(name, at as u64);
        at += 4 * JUMP.len();
    }
    found
}

fn join(mut image: Vec<u8>, mut program: Vec<u8>) -> Vec<u8> {
    let own = segments(&image);
    let loaded: Vec<&Segment> = own.iter().filter(|it| it.kind == PT_LOAD).collect();
    for it in &own {
        println!("image {it:x?}");
    }
    for it in &loaded {
        if it.align % PAGE != 0 || it.address % PAGE != it.offset % PAGE {
            fail("the image can't be loaded with pages of 64 KiB");
        }
    }
    let base = loaded[0].address - loaded[0].offset;
    let end = loaded.iter().map(|it| it.address + it.memory_size - base).max().unwrap();
    let size = end.max(image.len() as u64).next_multiple_of(PAGE);
    let offset = size + PAGE;
    let address = base + offset;

    let (table, table_offset, table_size) = section(&image, TABLE);
    if !image[table_offset..].starts_with(&first_code()) || table % 8 != 0 {
        fail("the image wasn't linked with the output of `imports`");
    }
    {
        let found = entries(&image[table_offset..table_offset + table_size]);
        let (_, wanted, wanted_size) = section(&program, ".wanted");
        for at in (wanted..wanted + wanted_size).step_by(WANTED) {
            let name = string_at(&program[at..]).to_string();
            let entry = found.get(name.as_str()).unwrap_or_else(|| fail(&format!("the image lacks {name}")));
            let distance = address - (table + entry);
            program[at + WANTED - 8..at + WANTED].copy_from_slice(&distance.to_le_bytes());
        }
    }

    let word = first_code().len() as u64 - 8;
    let distance = address + u64_at(&program, 24) - (table + word);
    let field = table_offset + word as usize;
    image[field..field + 8].copy_from_slice(&distance.to_le_bytes());

    let added: Vec<Segment> = segments(&program)
        .into_iter()
        .filter(|it| it.kind == PT_LOAD)
        .map(|it| Segment { offset: it.offset + offset, address: it.address + address, ..it })
        .collect();
    let bytes = (own.len() + added.len() + 1) as u64 * 56;
    let for_table = Segment {
        kind: PT_LOAD,
        flags: 4,
        offset: size,
        address: base + size,
        file_size: bytes,
        memory_size: bytes,
        align: PAGE,
    };
    let mut all = Vec::new();
    for it in &own {
        all.push(if it.kind == PT_PHDR { Segment { kind: PT_PHDR, align: 8, ..for_table } } else { *it });
    }
    all.push(for_table);
    all.extend(added);

    image[32..40].copy_from_slice(&size.to_le_bytes());
    image[56..58].copy_from_slice(&(all.len() as u16).to_le_bytes());
    image.resize(size as usize, 0);
    for it in &all {
        println!("joined {it:x?}");
        words(&mut image, &[it.kind, it.flags]);
        longs(&mut image, &[it.offset, it.address, it.address, it.file_size, it.memory_size, it.align]);
    }
    image.resize(offset as usize, 0);
    image.extend_from_slice(&program);
    image
}

fn main() {
    let arguments: Vec<String> = env::args().collect();
    let arguments: Vec<&str> = arguments.iter().map(String::as_str).collect();
    let read = |path: &str| fs::read(path).unwrap_or_else(|error| fail(&format!("{path}: {error}")));
    let (output, bytes) = match arguments[1..] {
        ["imports", names, output] => {
            let text = String::from_utf8(read(names)).unwrap_or_else(|_| fail("the names aren't text"));
            (output, imports(&text.lines().collect::<Vec<_>>()))
        }
        ["join", image, program, output] => (output, join(read(image), read(program))),
        _ => fail("usage: join imports NAMES OUTPUT | join IMAGE PROGRAM OUTPUT"),
    };
    fs::write(output, bytes).unwrap_or_else(|error| fail(&format!("{output}: {error}")));
}
