// Copyright 2026 Anthropic PBC
// SPDX-License-Identifier: Apache-2.0
// Modified by RattleRack contributors, 2026.
//! Gathers what the compiler calls. The step `shims` writes the file that this names.

mod allocator;

#[path = "antt.shims"]
mod shims;

#[global_allocator]
static ALLOCATOR: allocator::Allocator = allocator::Allocator;
