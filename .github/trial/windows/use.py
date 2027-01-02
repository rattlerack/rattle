# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""use.py PACKAGE SOURCES WORK: builds our demo and a probe with the port's compiler on Windows, and runs them.

It says what a build with proofs answers there, and ends with 1 if anything is not as on Linux.
"""
import subprocess
import sys
import time
from pathlib import Path

package, sources, work = (Path(word).resolve() for word in sys.argv[1:])
LIBRARIES = "core,os,access,heap,global,alloc,std"
TINCAN = {
    "buzztail": ("buzztail/lib.rt", []),
    "hexbite": ("hexbite/lib.rt", []),
    "tincan": ("tincan/lib.rt", ["buzztail", "hexbite"]),
}
wrong = []


def build(name, crates, level, proofs=False):
    output = work / f"{name}{level}.exe"
    command = [package / "rattle.exe", "build", *([] if proofs else ["--unproved"]), level, "--target", "x86_64-windows",
               "--library-crates", LIBRARIES, "--crate-name", name, "--output", output,
               *(f"{crate}={package / 'std' / crate}.rti" for crate in LIBRARIES.split(","))]
    for crate, (root, below) in crates.items():
        command.append(f"{crate}=" + ",".join([str(sources / root), *below, *LIBRARIES.split(",")]))
    start = time.monotonic()
    done = subprocess.run(command, capture_output=True, text=True, encoding="utf-8", errors="replace", cwd=work)
    print(f"build {name} {level}{' with proofs' if proofs else ''}: exit {done.returncode}, {time.monotonic() - start:.1f} s")
    print((done.stdout + done.stderr)[-2500:])
    return output, done.returncode


def run(program, arguments, code, expected):
    start = time.monotonic()
    done = subprocess.run([program, *arguments], capture_output=True, cwd=work, timeout=300)
    said = done.stdout.decode("utf-8", "replace").replace("\r\n", "\n")
    print(f"run {program.name} {arguments}: exit {done.returncode:#x}, {time.monotonic() - start:.2f} s\n{said}"
          f"{done.stderr.decode('utf-8', 'replace')[-1000:]}")
    if done.returncode != code or said != expected:
        wrong.append(f"{program.name} {arguments}")


work.mkdir(parents=True)
demo = {**TINCAN, "demo": ("demo/main.rt", ["tincan"])}
probe = {"probe": ("probe.rt", [])}
SAID = 'threads 999000\nfile kept\nnames ["ö ü.txt"]\nmissing true\n'
for level in ("--baseline", "-O3"):
    for name, crates, expected in (("demo", demo, "Rattle\n"), ("probe", probe, SAID)):
        program, code = build(name, crates, level)
        if code:
            wrong.append(f"build {name} {level}")
            continue
        run(program, [], 0, expected)
        if name == "probe":
            run(program, ["panic"], 0xC000001D, "")
# What it answers is for us to read. That it makes no proved program for Windows is what its documents say.
build("demo", demo, "--baseline", proofs=True)
print("wrong:", wrong or "nothing")
sys.exit(bool(wrong))
