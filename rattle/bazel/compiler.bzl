# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""A compiler that was built elsewhere, with what it loads from its own folder."""

def _prebuilt_compiler_impl(ctx):
    copies = []
    for file in [ctx.file.program] + ctx.files.libraries:
        copy = ctx.actions.declare_file(file.basename)
        ctx.actions.run_shell(
            command = 'cp "$1" "$2" && chmod +x "$2"',
            arguments = [file.path, copy.path],
            inputs = [file],
            outputs = [copy],
        )
        copies.append(copy)
    return [DefaultInfo(executable = copies[0], files = depset(copies), runfiles = ctx.runfiles(copies))]

prebuilt_compiler = rule(
    doc = "Whatever runs the compiler needs all of this target's files, and not its executable alone.",
    implementation = _prebuilt_compiler_impl,
    attrs = {
        "libraries": attr.label_list(doc = "The libraries that the program loads.", allow_files = True),
        "program": attr.label(allow_single_file = True, mandatory = True),
    },
    executable = True,
)
