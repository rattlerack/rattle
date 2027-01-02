# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""run.py FOLDER: runs each NAME.exe there, and compares what it prints with NAME.txt. The probe also has to panic if it is asked to."""
import subprocess
import sys
from pathlib import Path

folder = Path(sys.argv[1]).resolve()
wrong = []


def run(name, arguments, code, expected):
    done = subprocess.run([folder / f"{name}.exe", *arguments], capture_output=True, cwd=folder, timeout=300)
    said = done.stdout.replace(b"\r\n", b"\n")
    fits = done.returncode == code and said == expected
    print("ok   " if fits else "WRONG", name, *arguments, hex(done.returncode), flush=True)
    if not fits:
        wrong.append(name)
        print("  printed:", said[-600:], "\n  expected:", expected[-600:])
    if done.stderr:
        print("  errors:", done.stderr[-600:])


programs = sorted(path.stem for path in folder.glob("*.exe"))
for name in programs:
    run(name, [], 0, (folder / f"{name}.txt").read_bytes().replace(b"\r\n", b"\n"))
run("probe", ["panic"], 0xC000001D, b"")
print(len(programs), "programs, wrong:", wrong or "none")
sys.exit(bool(wrong) or not programs)
