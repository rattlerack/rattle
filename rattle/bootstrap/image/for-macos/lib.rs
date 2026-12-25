// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

//! Gathers what the compiler calls. The step `shims` writes the file that this names.

mod allocator;

#[path = "antt.shims"]
mod shims;

#[global_allocator]
static ALLOCATOR: allocator::Allocator = allocator::Allocator;
