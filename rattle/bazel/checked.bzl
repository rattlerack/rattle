# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.
"""Takes the logic's and the library's proof results from a release, in place of checking them, and the library's interfaces.

With `--define checked=take`, the outputs of each of their steps are links to the files in build/checked, which is
trusted. With `--define checked=record`, each runs as usual and also packs them. Otherwise this does nothing.

`--define compiled=take` or `=record` does the same for the interfaces of the library's crates, which lie in the same folder.
A verdict then rests on them as they were compiled there, and with `compiled=off`, the default, on those compiled here.

`--define reuse=FOLDER:..` does the same for every other crate's contracts, theorems and typing, step by step. A step
whose results are in one of those folders, which are trusted and given by their absolute paths, takes them. Any
other runs as usual and packs its results. OUTPUT.record then holds the packed results, or KEY.taken with the
folder that they came from. A verdict always runs. With `--define record=off` too, for a build of which nobody collects these,
there is no OUTPUT.record, and nothing is packed.
With `checked=take` too, such a step empties antt's cache beside its output, which only another check of all that it proved reads.
`--define caches=keep` leaves the cache there for that; the default is `drop`. A step's results and their key are the same in both.
"""

CHECKED_ATTRIBUTES = {
    "_checked": attr.label(default = "//:checked"),
    "_checked_by": attr.label(default = "//:bootstrapped"),
    "_checked_by_sums": attr.label(default = "//bazel:bootstrapped_sums", allow_single_file = True),
    "_checked_script": attr.label(default = "//bazel:checked.sh", allow_single_file = True),
    "_rattle_sums": attr.label(default = "//bazel:rattle_sums", allow_single_file = True),
}

# The steps that `reuse` covers, by mnemonic.
_REUSED = ["RattleContracts", "RattleTheorem", "RattleTyping"]

def _is_released(label):
    # Building a program also proves NAME.tests of each crate below it.
    is_library = label == Label("//library/%s:%s" % (label.name.removesuffix(".tests"), label.name))
    return is_library or label in [Label("//bazel:checked_logic"), Label("//bazel:checked_linux_logic")]

def _as_file(ctx, files, **kwargs):
    return ctx.actions.args().add_all(files, **kwargs).use_param_file("%s", use_always = True).set_param_file_format("multiline")

def sums_of(ctx, name, files):
    """Hashes a depset of files once, for the steps that go through checked.sh and read them.

    Each of those steps has to read all of the files, or a change in one that it doesn't read would run it again.

    Args:
      ctx: the rule's.
      name: what the sums' file is named after.
      files: the depset.

    Returns:
      The File of the sums.
    """
    output = ctx.actions.declare_file(name + ".sums")
    ctx.actions.run_shell(
        command = 'exec bash %s sums "$@"' % ctx.file._checked_script.path,
        arguments = [_as_file(ctx, files), output.path],
        inputs = depset([ctx.file._checked_script], transitive = [files]),
        outputs = [output],
        mnemonic = "RattleSums",
        progress_message = "Hashing what %{label} gives to other steps",
    )
    return output

def _sums_impl(ctx):
    return [DefaultInfo(files = depset([sums_of(ctx, ctx.label.name, depset(ctx.files.of))]))]

sums = rule(
    doc = "The sums of a target's files, for checked.sh.",
    implementation = _sums_impl,
    attrs = {
        "of": attr.label(allow_files = True),
        "_checked_script": CHECKED_ATTRIBUTES["_checked_script"],
    },
)

def actions_for(ctx, given_sums, define = "checked"):
    """Gives `ctx.actions`, or a stand-in whose `run_shell` goes through checked.sh.

    Args:
      ctx: the rule's.
      given_sums: what sums_of returned for files that the steps read.
      define: which `--define` says what a step of a release's does: `checked`, or `compiled` for one that proves nothing.
    """
    # Whoever packs a toolchain looks for these names, to give each option there.
    mode = ctx.var.get("compiled", "off") if define == "compiled" else ctx.var.get("checked", "off")
    if mode not in ["off", "record", "take"]:
        fail("--define %s has to be off, record or take" % define)
    kept = ctx.var.get("reuse", "off")
    if kept != "off" and [folder for folder in kept.split(":") if not folder.startswith("/")]:
        fail("--define reuse has to be off, or absolute paths with a colon between them")

    record = ctx.var.get("record", "on")
    if record not in ["on", "off"]:
        fail("--define record has to be on or off")

    if ctx.var.get("caches", "drop") not in ["drop", "keep"]:
        fail("--define caches has to be drop or keep")

    is_released = _is_released(ctx.label)
    if not is_released and kept != "off":
        mode = "reuse=" + kept
    elif not is_released or mode == "off":
        return ctx.actions

    def run_shell(command, tools, arguments, inputs, outputs, progress_message, **kwargs):
        if is_released:
            # A release has only the theorem of NAME.tests, and not the steps that running its tests adds.
            is_left_out = ctx.label.name.endswith(".tests") and outputs[0].extension != "theorem"
        else:
            is_left_out = kwargs["mnemonic"] not in _REUSED
        if is_left_out:
            ctx.actions.run_shell(command = command, tools = tools, arguments = arguments, inputs = inputs, outputs = outputs, progress_message = progress_message, **kwargs)
            return

        # No other step reads antt's cache beside an output.
        results = _as_file(ctx, [file for file in outputs if file.extension != "cache"], expand_directories = False)
        drops = ctx.var.get("checked") == "take" and ctx.var.get("caches", "drop") == "drop"
        caches = [file.path for file in outputs if file.extension == "cache"] if drops else []
        compiler = ctx.files._checked_by if is_released else ctx.files._rattle
        sums = given_sums + [ctx.file._checked_by_sums if is_released else ctx.file._rattle_sums]
        words = [mode, ctx.bin_dir.path, ctx.label.repo_name, _as_file(ctx, compiler), _as_file(ctx, inputs), _as_file(ctx, sums), results, "".join(caches), command]
        if mode == "take":
            folder, others = (ctx.label.workspace_root or ".") + "/build/checked", ctx.files._checked

            # Bazel's own cache would copy what the links lead to.
            kwargs = {
                "execution_requirements": {"no-cache": ""},
                "mnemonic": "RattleTake",
                "progress_message": progress_message.replace("Checking", "Taking").replace("Running", "Taking"),
            }
        else:
            folder, others = "", []
            if is_released or record == "on":
                entry = ctx.actions.declare_directory(outputs[0].basename + ".record")
                folder, outputs = entry.path, outputs + [entry]
            kwargs["progress_message"] = progress_message
            kwargs["execution_requirements"] = kwargs["execution_requirements"] | {"no-cache": ""}

        ctx.actions.run_shell(
            command = 'exec bash %s "$@"' % ctx.file._checked_script.path,
            arguments = words + [folder] + arguments,
            inputs = depset(compiler + sums + [ctx.file._checked_script] + others, transitive = [inputs]),
            tools = tools,
            outputs = outputs,
            **kwargs
        )

    return struct(run_shell = run_shell)
