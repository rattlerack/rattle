#!/usr/bin/env python3
# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""Prints the proof steps that a Bazel command ran itself, one on each line, and none of those it took from a cache.

proved_here.py PROFILE LOG: the command's --profile, made with --noslim_profile, and what it printed.

It counts every action that ran, and compares that with the summary in LOG. If the profile lacks some, or LOG has no
summary, a line says so, so no output means that nothing was proved.
"""

import gzip
import json
import re
import sys

STEPS = {"AnttCheck", "RattleContracts", "RattleLogic", "RattleTheorem", "RattleTyping", "RattleVerdict"}


def ran(events):
    """The mnemonic and the description of each action that started a process."""
    actions = {}
    for event in events:
        if event.get("cat") == "action processing":
            actions.setdefault(event["tid"], []).append(event)
    for event in events:
        if event["name"] == "subprocess.run":
            for action in actions.get(event["tid"], []):
                if action["ts"] <= event["ts"] < action["ts"] + action["dur"]:
                    yield action["args"]["mnemonic"], action["name"]


def counted(log):
    """How many actions ran by the summary, as in `9 processes: 4 disk cache hit, 3 internal, 2 linux-sandbox.`"""
    summaries = re.findall(r"^INFO: \d+ process(?:es)?: (.*)\.$", log, re.MULTILINE)
    if len(summaries) != 1:
        return None
    kinds = [it.split(" ", 1) for it in summaries[0].split(", ")]
    return sum(int(count) for count, kind in kinds if kind != "internal" and not kind.endswith("cache hit"))


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    with gzip.open(sys.argv[1], "rt") as file:
        found = list(ran(json.load(file)["traceEvents"]))
    with open(sys.argv[2], errors="replace") as file:
        count = counted(file.read())
    for mnemonic, name in found:
        if mnemonic in STEPS:
            print(f"{mnemonic}: {name}")
    if count is None:
        print("unknown: the log doesn't have one summary of the processes")
    elif count != len(found):
        print(f"unknown: {count} actions ran by the log, and {len(found)} by the profile")


if __name__ == "__main__":
    main()
