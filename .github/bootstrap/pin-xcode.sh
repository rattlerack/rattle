#!/bin/bash
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

# pin-xcode.sh: on a GitHub Mac, has this job's later steps use the Xcode that the file `xcode` beside this names, and fails if
# the machine hasn't got it.

set -euo pipefail
read -r xcode build < "$(dirname "$0")/xcode"
export DEVELOPER_DIR=/Applications/Xcode_$xcode.app/Contents/Developer
found=$(xcodebuild -version | xargs)
[ "$found" = "Xcode $xcode Build version $build" ] || { echo "error: this needs Xcode $xcode ($build), and $DEVELOPER_DIR has: $found" >&2; exit 1; }
echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
echo "$found, SDK $(xcrun --show-sdk-version)"
