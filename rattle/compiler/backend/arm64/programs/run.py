# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""run.py PROGRAMS FOLDER: runs what `arm64_programs` wrote, one after the other, and prints those that differ."""

import os
import subprocess
import sys

data = open(sys.argv[1], "rb").read()
at = same = differ = 0
while at < len(data):
    end = data.index(b"\n", at)
    seed, status, printed, size = map(int, data[at:end].split())
    expected = data[end + 1 : end + 1 + printed]
    at = end + 1 + printed + size
    path = os.path.join(sys.argv[2], f"program-{seed}")
    with open(path, "wb") as file:
        file.write(data[at - size : at])
    os.chmod(path, 0o700)
    try:
        run = subprocess.run([path], capture_output=True, timeout=60, stdin=subprocess.DEVNULL)
        # A process that a signal ends has a negative status here.
        got = 128 - run.returncode if run.returncode < 0 else run.returncode
        what = f"status {got}, not {status}" if got != status else "other output" if run.stdout != expected else ""
    except subprocess.TimeoutExpired:
        what = "no end within a minute"
    if what:
        differ += 1
        print(f"{seed}: {what}")
    else:
        same += 1
        os.remove(path)
print(f"{same} the same, {differ} differ")
sys.exit(differ > 0)
