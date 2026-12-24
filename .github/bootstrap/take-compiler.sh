#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# take-compiler.sh TAG FOLDER: downloads the compiler of this repository's release TAG into FOLDER, and checks
# it against the release's SHA256SUMS.

set -euo pipefail
gh release download "$1" -R "${GITHUB_REPOSITORY:?}" -D "$2" -p rattle-linux-x86_64 -p SHA256SUMS
cd "$2"
grep -E '  rattle-linux-x86_64$' SHA256SUMS | sha256sum --strict --check
chmod +x rattle-linux-x86_64
