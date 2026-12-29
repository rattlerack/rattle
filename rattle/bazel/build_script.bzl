# Copyright 2026 RattleRack contributors
# SPDX-License-Identifier: Apache-2.0

"""A crate's build script: a program that runs before the crate is compiled, as Cargo's build.rs does.

It may compile C, look for a library of the computer or write Rattle source. It prints what the build has to know in
Cargo's own words, such as `cargo::rustc-link-lib=static=crc`. It isn't proved. What it writes for the crate is, as the
crate's own source.

It runs as a step of the build, with the network, and again when any of its inputs changes. So `rerun-if-changed` and
`rerun-if-env-changed` have no effect here. Whoever runs it otherwise gives its results by `ran` and `said`, and then no
step runs it.
"""

load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")

# DefaultInfo has the folder with those files of its OUT_DIR that a source can include. Others, like an archive, are only
# for the linker, so they aren't among the inputs of a proof.
BuildScriptInfo = provider(
    doc = "What a build script made for its crate.",
    fields = {
        "options": "The File for `--options`, from what the script said.",
        "texts": "The File of that folder, for `--out-dir`.",
    },
)

# As labels where they are used, since `select` would read a string in the crate's repository, which needn't know `platforms`.
_TARGETS = {
    "@platforms//cpu:aarch64": "aarch64",
    "@platforms//cpu:x86_64": "x86_64",
    "@platforms//os:linux": "unknown-linux-gnu",
    "@platforms//os:macos": "apple-darwin",
}

def _step(ctx, step, arguments, inputs, outputs, **kwargs):
    ctx.actions.run_shell(
        command = 'exec bash %s "$@"' % ctx.file._steps.path,
        arguments = [step] + arguments,
        inputs = depset([ctx.file._steps], transitive = [depset(inputs)]),
        outputs = outputs,
        mnemonic = "RattleBuildScript",
        **kwargs
    )

def _variables(ctx):
    """What Cargo sets, but for the folders, which the step knows."""
    target = "%s-%s" % (ctx.attr.cpu, ctx.attr.system)
    major, minor, patch = (ctx.attr.version.partition("-")[0].partition("+")[0].split(".") + ["", "", ""])[:3]
    variables = {
        "CARGO_CFG_PANIC": "abort",
        "CARGO_CFG_TARGET_ARCH": ctx.attr.cpu,
        "CARGO_CFG_TARGET_ENDIAN": "little",
        "CARGO_CFG_TARGET_ENV": "gnu" if ctx.attr.system.endswith("-gnu") else "",
        "CARGO_CFG_TARGET_FAMILY": "unix",
        "CARGO_CFG_TARGET_OS": "linux" if ctx.attr.system.endswith("-gnu") else "macos",
        "CARGO_CFG_TARGET_POINTER_WIDTH": "64",
        "CARGO_CFG_TARGET_VENDOR": ctx.attr.system.partition("-")[0],
        "CARGO_CFG_UNIX": "",
        "CARGO_PKG_NAME": ctx.attr.crate,
        "CARGO_PKG_VERSION": ctx.attr.version,
        "CARGO_PKG_VERSION_MAJOR": major,
        "CARGO_PKG_VERSION_MINOR": minor,
        "CARGO_PKG_VERSION_PATCH": patch,
        "CARGO_PKG_VERSION_PRE": ctx.attr.version.partition("+")[0].partition("-")[2],
        "DEBUG": "false",
        "HOST": target,
        "NUM_JOBS": "1",
        "OPT_LEVEL": "3",
        "PROFILE": "release",
        "TARGET": target,
    }
    for feature in ctx.attr.features_of_crate:
        variables["CARGO_FEATURE_" + feature.upper().replace("-", "_")] = "1"
    return variables | {name: ctx.expand_location(value, ctx.attr.data) for name, value in ctx.attr.env.items()}

def _build_script_impl(ctx):
    name = ctx.label.name
    out, texts = ctx.actions.declare_directory(name + ".out"), ctx.actions.declare_directory(name + ".texts")
    said, unlinked = ctx.actions.declare_file(name + ".said"), ctx.actions.declare_file(name + ".unlinked")
    options = ctx.actions.declare_file(name + ".options")
    libraries, own = ctx.actions.declare_file(name + ".libraries"), ctx.actions.declare_file(name + ".own")

    if ctx.file.said:
        listed = ctx.actions.args().use_param_file("%s", use_always = True).set_param_file_format("multiline")
        prefix = ctx.attr.ran_in.removesuffix("/") + "/"
        for file in ctx.files.ran:
            path = file.short_path.removeprefix("../%s/" % file.owner.repo_name if file.owner.repo_name else "")
            path = path.removeprefix(ctx.label.package + "/" if ctx.label.package else "")
            if not path.startswith(prefix):
                fail("%s isn't in %s" % (file.short_path, ctx.attr.ran_in))
            listed.add("%s\t%s" % (path.removeprefix(prefix), file.path))
        _step(ctx, "take", [out.path, said.path, ctx.file.said.path, listed], ctx.files.ran + [ctx.file.said], [out, said], progress_message = "Taking what the build script of %{label} made")
    else:
        folder = "/".join([it for it in [ctx.label.workspace_root, ctx.label.package] if it]) or "."
        _step(
            ctx,
            "run",
            [out.path, said.path, folder, ctx.executable.program.path],
            # Its program may load a library beside it.
            ctx.files.data + ctx.files.program,
            [out, said],
            tools = [ctx.attr.program[DefaultInfo].files_to_run],
            # It has the user's own variables, such as CC.
            env = _variables(ctx),
            execution_requirements = {"requires-network": ""},
            progress_message = "Running the build script of %{label}",
            use_default_shell_env = True,
        )

    _step(ctx, "texts", [out.path, texts.path], [out], [texts], progress_message = "Reading what the build script of %{label} wrote")
    _step(ctx, "links", [out.path, said.path, libraries.path, own.path], [out, said], [libraries, own], progress_message = "Reading what the build script of %{label} links")
    _step(ctx, "options", [said.path, options.path], [said], [options], progress_message = "Reading what the build script of %{label} says to the compiler")
    _step(ctx, "unlinked", [said.path, ":" + name, unlinked.path], [said], [unlinked], progress_message = "Reading whether the build script of %{label} links anything")

    linked = cc_common.create_linker_input(
        owner = ctx.label,
        additional_inputs = depset([libraries, out]),
        # The linker's driver reads the options from there, since only the script knows them.
        user_link_flags = depset(["@" + libraries.path]),
    )
    return [
        DefaultInfo(files = depset([texts, options])),
        BuildScriptInfo(options = options, texts = texts),
        CcInfo(linking_context = cc_common.create_linking_context(linker_inputs = depset([linked]))),
        OutputGroupInfo(
            out_dir = depset([out]),
            # The linker's options that only the crate's own program takes.
            own_options = depset([own]),
            said = depset([said]),
            # It can be made only if the script links nothing.
            unlinked = depset([unlinked]),
        ),
    ]

_build_script = rule(
    implementation = _build_script_impl,
    attrs = {
        "cpu": attr.string(mandatory = True),
        "crate": attr.string(),
        "data": attr.label_list(allow_files = True),
        "env": attr.string_dict(),
        "features_of_crate": attr.string_list(),
        "program": attr.label(executable = True, cfg = "target"),
        "ran": attr.label_list(allow_files = True),
        "ran_in": attr.string(),
        "said": attr.label(allow_single_file = True),
        "system": attr.string(mandatory = True),
        "version": attr.string(),
        "_steps": attr.label(default = "//bazel:build_script.sh", allow_single_file = True),
    },
    provides = [BuildScriptInfo, CcInfo],
)

def build_script(name, program, crate, version, crate_features, env, data, ran_in, said, **kwargs):
    """Runs `program`, or takes the results of an earlier run."""
    is_run = said == None
    if is_run != (ran_in == None):
        fail("%s needs both `ran` and `said`, or neither" % name)
    _build_script(
        name = name,
        cpu = select({Label(it): _TARGETS[it] for it in _TARGETS if "//cpu:" in it}),
        crate = crate,
        data = data if is_run else [],
        env = env,
        features_of_crate = crate_features,
        program = program if is_run else None,
        ran = [] if is_run else native.glob([ran_in + "/**"], allow_empty = True),
        ran_in = ran_in or "",
        said = said,
        system = select({Label(it): _TARGETS[it] for it in _TARGETS if "//os:" in it}),
        version = version,
        **kwargs
    )
