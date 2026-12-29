// Copyright 2026 RattleRack contributors
// SPDX-License-Identifier: Apache-2.0

#[cfg(answers)]
pub fn answer() -> u8 {
    37
}

#[cfg(not(answers))]
pub fn answer() -> u8 {
    0
}
