# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.

"""Tests of which steps a build would run, which read the action graph and build nothing, and one of the sums that kept results go by."""

load("//bazel:build_script.bzl", "BuildScriptInfo")
load("//bazel:checked.bzl", "actions_for")
load("//bazel:logic.bzl", "LogicInfo")
load("//bazel:proofs.bzl", "ProofInfo")
load("//bazel:target.bzl", "LOADS_FOREIGN_CODE")

_GraphInfo = provider(fields = {"actions": "A depset of a target's actions, and those of all the targets below it."})

def _graph_impl(target, ctx):
    below = []
    for name in dir(ctx.rule.attr):
        value = getattr(ctx.rule.attr, name)
        for it in value if type(value) == "list" else [value]:
            if type(it) == "Target" and _GraphInfo in it:
                below.append(it[_GraphInfo].actions)
    return [_GraphInfo(actions = depset(target.actions, transitive = below))]

_graph = aspect(implementation = _graph_impl, attr_aspects = ["*"])

def _needed_files(target):
    """Every file that Bazel needs to build the target."""
    makers = {file: action for action in target[_GraphInfo].actions.to_list() for file in action.outputs.to_list()}
    validations = getattr(target[OutputGroupInfo], "_validation", depset())
    pending = [target[DefaultInfo].files, target[DefaultInfo].default_runfiles.files, validations]

    needed = set()
    for _ in range(len(makers) + 1):
        found = set(depset(transitive = pending).to_list()) - needed
        needed |= found
        pending = [makers[file].inputs for file in found if file in makers]
    return needed

def _proves_test_impl(ctx):
    needed = _needed_files(ctx.attr.target)
    errors = ["doesn't prove %s" % crate.label for crate in ctx.attr.proves if crate[ProofInfo].theorem not in needed]

    # Every step of proving reads the checked logic.
    if not ctx.attr.proves and ctx.file._logic in needed:
        errors.append("runs a proof")

    # Every step names its files after its target.
    tests = ctx.attr.target.label.name + ".tests."
    if ctx.attr.leaves_out_tests and [file for file in needed if file.basename.startswith(tests)]:
        errors.append("builds its tests")

    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    lines = ['echo "Building %s %s."\n' % (ctx.attr.target.label, error) for error in errors]
    ctx.actions.write(script, "#!/bin/sh\n%sexit %d\n" % ("".join(lines), 1 if errors else 0), is_executable = True)
    return [DefaultInfo(executable = script)]

_proves_test = rule(
    implementation = _proves_test_impl,
    # Bazel doesn't run a tool's validations.
    attrs = {
        "leaves_out_tests": attr.bool(),
        "proves": attr.label_list(providers = [ProofInfo], cfg = "exec"),
        "target": attr.label(aspects = [_graph], cfg = "exec"),
        "_logic": attr.label(default = "//bazel:checked_logic", allow_single_file = True, cfg = "exec"),
    },
    test = True,
)

def proves_test(**kwargs):
    """Checks that building `target` proves the crates in `proves`, or with none, that it runs no proof.

    With `leaves_out_tests`, it also checks that no step of the target's NAME.tests runs.
    """
    _proves_test(**dict(kwargs, size = "small"))

def _reads_script_test_impl(ctx):
    crate, made = ctx.attr.crate, ctx.attr.script[BuildScriptInfo]
    name, texts = crate.label.name, [made.texts, made.options]
    contracts = [dep[ProofInfo].contracts for dep in ctx.attr.deps]
    readers, errors = [], []
    for action in crate[_GraphInfo].actions.to_list():
        if action.mnemonic not in ctx.attr.steps or not action.outputs.to_list()[0].basename.startswith(name + "."):
            continue
        inputs = action.inputs.to_list()
        if ctx.file.root in inputs:
            readers.append(action.mnemonic)
            wanted = texts + contracts
        else:
            # The one step of a crate that reads no source of it. What a script writes reaches it by the theorem whose types it checks: with the same
            # theorem, no other text can change what it finds.
            wanted = [file for file in inputs if file.basename == name + ".theorem"] + contracts
            if action.mnemonic != "RattleTyping" or len(wanted) == len(contracts):
                errors.append("%s reads neither the source nor the theorem" % action.mnemonic)
        errors += ["%s doesn't read %s" % (action.mnemonic, file.basename) for file in wanted if file not in inputs]
    errors += ["no %s reads the source" % step for step in ctx.attr.steps if step != "RattleTyping" and step not in readers]

    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    lines = ['echo "Of %s, %s."\n' % (crate.label, error) for error in errors]
    ctx.actions.write(script, "#!/bin/sh\n%sexit %d\n" % ("".join(lines), 1 if errors else 0), is_executable = True)
    return [DefaultInfo(executable = script)]

_reads_script_test = rule(
    implementation = _reads_script_test_impl,
    attrs = {
        "crate": attr.label(aspects = [_graph], providers = [ProofInfo]),
        "deps": attr.label_list(providers = [ProofInfo]),
        "root": attr.label(allow_single_file = True),
        "script": attr.label(providers = [BuildScriptInfo]),
        "steps": attr.string_list(default = ["RattleContracts", "RattleTheorem", "RattleTyping"]),
    },
    test = True,
)

def reads_script_test(**kwargs):
    """Checks that each proof step of `crate` that reads its source, `root`, reads what its build `script` made too.

    So a kept result of one never stands for another text. `deps` has the crates below it, whose contracts each step reads, so that one
    never stands for another contract there either.
    """
    _reads_script_test(**dict(kwargs, size = "small"))

def _words_of(ctx, step, defines):
    """The words that `step`, an action of a crate, would give checked.sh with these defines, but for lists of files."""
    ran = []
    stand_in = struct(
        actions = struct(
            args = ctx.actions.args,
            declare_directory = lambda name: struct(path = name),
            run_shell = lambda **action: ran.append(action["arguments"]),
        ),
        bin_dir = ctx.bin_dir,
        file = struct(_checked_script = ctx.file._script, _rattle_sums = ctx.file._script),
        files = struct(_rattle = [ctx.file._script]),
        label = ctx.attr.crate.label,
        var = defines | {"reuse": "/kept"},
    )
    actions_for(stand_in, []).run_shell(
        arguments = ["argument"],
        command = "command",
        execution_requirements = {},
        inputs = step.inputs,
        mnemonic = step.mnemonic,
        outputs = step.outputs.to_list(),
        progress_message = "",
        tools = [],
    )
    return [word for word in ran[0] if type(word) == "string"]

def _caches_test_impl(ctx):
    errors = []
    steps = [action for action in ctx.attr.crate[_GraphInfo].actions.to_list() if action.mnemonic in ctx.attr.steps and action.outputs.to_list()[0].owner == ctx.attr.crate.label]
    for step in steps:
        cache = [file.path for file in step.outputs.to_list() if file.extension == "cache"][0]
        dropped = _words_of(ctx, step, {"checked": "take"})
        kept = _words_of(ctx, step, {"caches": "keep", "checked": "take"})
        if cache not in dropped or dropped != _words_of(ctx, step, {"caches": "drop", "checked": "take"}):
            errors.append("%s doesn't empty its cache by itself" % step.mnemonic)

        # checked.sh leaves this word out of the step's key.
        if kept != ["" if word == cache else word for word in dropped]:
            errors.append("%s with its cache kept differs in more than that" % step.mnemonic)
        if kept != _words_of(ctx, step, {"checked": "off"}):
            errors.append("%s with its cache kept isn't as in a build that checks the library" % step.mnemonic)
    if len(steps) != len(ctx.attr.steps):
        errors.append("it has %d steps" % len(steps))

    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    lines = ['echo "Of %s, %s."\n' % (ctx.attr.crate.label, error) for error in errors]
    ctx.actions.write(script, "#!/bin/sh\n%sexit %d\n" % ("".join(lines), 1 if errors else 0), is_executable = True)
    return [DefaultInfo(executable = script)]

_caches_test = rule(
    implementation = _caches_test_impl,
    attrs = {
        "crate": attr.label(aspects = [_graph], providers = [ProofInfo]),
        "steps": attr.string_list(default = ["RattleContracts", "RattleTheorem", "RattleTyping"]),
        "_script": attr.label(default = "//bazel:checked.sh", allow_single_file = True),
    },
    test = True,
)

def caches_test(**kwargs):
    """Checks that a build that takes the library's results empties antt's cache beside each proof step of `crate`, unless `caches=keep`.

    Nothing else about the step may differ then, or a kept result would not stand for both.
    """
    _caches_test(**dict(kwargs, size = "small"))

def _linker_test_impl(ctx):
    image = ctx.attr.program[OutputGroupInfo].image.to_list()[0]
    makers = [action.mnemonic for action in ctx.attr.program[_GraphInfo].actions.to_list() if image in action.outputs.to_list()]

    # An ELF file, or a library for macOS on arm64.
    start = "cffaedfe0c0000010000000006000000" if LOADS_FOREIGN_CODE else "7f454c46"
    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(script, """#!/bin/sh
[ "{makers}" = CppLink ] || {{ echo "{name} is linked by {makers}."; exit 1; }}
start=$(head -c {count} {path} | od -An -v -tx1 | tr -d ' \\n')
[ "$start" = {start} ] || {{ echo "{name} is no image for this system: it starts with $start."; exit 1; }}
""".format(count = len(start) // 2, makers = ", ".join(makers), name = image.basename, path = image.short_path, start = start), is_executable = True)
    return [DefaultInfo(executable = script, runfiles = ctx.runfiles([image]))]

_linker_test = rule(
    implementation = _linker_test_impl,
    attrs = {"program": attr.label(aspects = [_graph], executable = True, cfg = "target")},
    test = True,
)

def linker_test(**kwargs):
    """Checks that the C toolchain links the image of `program`, which calls foreign code and gets no verdict, and not rustc.

    It links it, and looks at what that made.
    """
    _linker_test(**dict(kwargs, size = "small"))

def _sums_test_impl(ctx):
    logic, crate = ctx.attr.logic[LogicInfo], ctx.attr.crate[ProofInfo]
    pairs = [
        (logic.sums, depset([logic.checked, logic.hashes], transitive = [logic.sources])),
        (crate.contracts_sums, depset([crate.contracts])),
        (ctx.file._compiler_sums, depset(ctx.files._compiler)),
    ]
    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    arguments, lines = [script.path], []
    for number, (sums, files) in enumerate(pairs):
        arguments += [sums.path, ctx.actions.args().add_all(files).use_param_file("%s", use_always = True).set_param_file_format("multiline")]
        lines.append('check "$%d" "$%d"' % (2 * number + 2, 2 * number + 3))
    ctx.actions.run_shell(
        # macOS's sha256sum is in /sbin.
        command = """
set -euo pipefail
export LC_ALL=C PATH=$PATH:/sbin
check() {
  [ -s "$2" ]
  while IFS= read -r file; do printf '%s  %s\\n' "$(sha256sum < "$file" | cut -c 1-64)" "$file"; done < "$2" | sort > files
  sort "$1" | diff - files > differ || { echo "$1 isn't the sums of its files:"; head -n 5 differ; exit 1; } >&2
}
""" + "\n".join(lines) + """
printf '#!/bin/sh\\n' > "$1"
""",
        arguments = arguments,
        inputs = depset([sums for sums, _ in pairs], transitive = [files for _, files in pairs]),
        outputs = [script],
    )
    return [DefaultInfo(executable = script)]

_sums_test = rule(
    implementation = _sums_test_impl,
    attrs = {
        "crate": attr.label(providers = [ProofInfo]),
        "logic": attr.label(providers = [LogicInfo]),
        "_compiler": attr.label(default = "//bazel:rattle"),
        "_compiler_sums": attr.label(default = "//bazel:rattle_sums", allow_single_file = True),
    },
    test = True,
)

def sums_test(**kwargs):
    """Checks that the sums which a kept result's key takes are those of the compiler's files, of `crate`'s contracts and of all that a step reads of `logic`."""
    _sums_test(**dict(kwargs, size = "small"))

def _interfaces_test_impl(ctx):
    expected = "RattleTake" if ctx.var.get("compiled") == "take" else "RattleInterface"
    errors, found = [], False
    for action in ctx.attr.target[_GraphInfo].actions.to_list():
        for file in action.outputs.to_list():
            if file.extension != "rti":
                continue
            of_library = file.owner.package.startswith("library/") and not file.owner.name.endswith(".tests")
            found = found or of_library
            if action.mnemonic != (expected if of_library else "RattleInterface"):
                errors.append("%s is by %s" % (file.owner, action.mnemonic))
    if not found:
        errors.append("the target has no crate of the library's below it")

    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(script, "#!/bin/sh\n%sexit %d\n" % ("".join(['echo "%s"\n' % it for it in errors]), 1 if errors else 0), is_executable = True)
    return [DefaultInfo(executable = script)]

_interfaces_test = rule(
    implementation = _interfaces_test_impl,
    attrs = {"target": attr.label(aspects = [_graph])},
    test = True,
)

def interfaces_test(**kwargs):
    """Checks that with `--define compiled=take` a build takes the interfaces of the library's crates and compiles all others, and that without it compiles all."""
    _interfaces_test(**dict(kwargs, size = "small"))
