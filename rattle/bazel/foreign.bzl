# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0
# Modified by RattleRack contributors, 2026.

"""The image of a program that calls foreign code, which has all of that code and libc."""

load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@rules_rust//rust:defs.bzl", "rust_binary", "rust_common", "rust_library", "rust_library_group", "rust_static_library")
load(":proofs.bzl", "crate_name")
load(":rust.bzl", "RUSTC_FLAGS")
load(":target.bzl", "LOADS_FOREIGN_CODE")

ForeignInfo = provider(
    doc = "The foreign code of a crate and of all the crates below it.",
    fields = {
        "crates": "A depset with the name of each that has any.",
        "libraries": "A depset with the CcInfo of each C library that they name.",
        "shims": "A depset with a Rust crate for each that calls Rust, as rules_rust's DepVariantInfo.",
    },
)

FOREIGN_ATTRIBUTES = {
    "calls_foreign": attr.bool(doc = "Whether it names foreign code, even if that is only libc."),
    "libraries": attr.label_list(doc = "The C libraries that define its imports.", providers = [CcInfo]),
    "shims": attr.label(doc = "The result of `compile_shims`.", providers = [rust_common.crate_group_info]),
}

_GENERATED = {"edition": "2024", "tags": ["manual", "no-clippy", "no-rustfmt"]}

_LINK_OBJECT = '#[link(name = "%s", kind = "static", modifiers = "+verbatim")] unsafe extern "C" {}'

def foreign_info(ctx):
    own = [ctx.attr.shims[rust_common.crate_group_info].dep_variant_infos] if ctx.attr.shims else []
    below = [dep[ForeignInfo] for dep in ctx.attr.deps]
    return ForeignInfo(
        crates = depset([crate_name(ctx)] if ctx.attr.calls_foreign else [], transitive = [it.crates for it in below]),
        # A library comes before those that it may call, which are its dependencies'.
        libraries = depset([it[CcInfo] for it in ctx.attr.libraries], transitive = [it.libraries for it in below], order = "topological"),
        shims = depset(transitive = own + [it.shims for it in below]),
    )

def compile_shims(name, source, rust_deps):
    """Makes one foreign crate of a Rattle crate's shims."""
    rust_library(
        name = name + "_crate",
        srcs = [source],
        rustc_flags = RUSTC_FLAGS,
        deps = rust_deps,
        **_GENERATED
    )
    rust_library_group(name = name, deps = [name + "_crate"], tags = ["manual"])

def _libraries_impl(ctx):
    foreign = ctx.attr.crate[ForeignInfo]
    if ctx.attr.only_c and foreign.shims:
        fail("a crate below this program calls Rust, so the program needs `rust_deps = []`")
    return [cc_common.merge_cc_infos(cc_infos = foreign.libraries.to_list())]

_libraries = rule(
    doc = "The C libraries of a crate and of all the crates below it.",
    implementation = _libraries_impl,
    attrs = {
        "crate": attr.label(providers = [ForeignInfo]),
        "only_c": attr.bool(),
    },
    provides = [CcInfo],
)

def _image_root_impl(ctx):
    if LOADS_FOREIGN_CODE:
        fail("on macOS these rules link only foreign code that is all in C, for a program that no C calls")
    shims = ctx.attr.crate[ForeignInfo].shims

    # The imports have `main`. Naming them here puts them before the archives that they refer to.
    lines = ["#![no_main]", _LINK_OBJECT % ctx.file.imports.basename] if ctx.file.imports else []

    # Only the crates that are named are linked.
    lines += ["extern crate %s;" % it.crate_info.name for it in shims.to_list()]

    root = ctx.actions.declare_file(ctx.label.name + ".rs")
    ctx.actions.write(root, "\n".join(lines) + "\n")
    return [DefaultInfo(files = depset([root])), rust_common.crate_group_info(dep_variant_infos = shims)]

_image_root = rule(
    implementation = _image_root_impl,
    attrs = {
        "crate": attr.label(providers = [ForeignInfo]),
        "imports": attr.label(allow_single_file = True),
    },
)

def link_c_image(name, crate, imports, options):
    """Runs the system's linker on a program's imports and its foreign code, which is all in C.

    `options` has the targets of files with more options for it. Returns the image's name.
    """
    _libraries(name = name + "_libraries", crate = crate, only_c = True, tags = ["manual"])
    if LOADS_FOREIGN_CODE:
        # A program looks for each foreign function in this one library, so it has to give those of the system's too.
        # macOS's loader takes the folder of the program for `@executable_path`.
        library = "lib%s.dylib" % name
        options = [imports] + options
        cc_binary(
            name = library,
            additional_linker_inputs = options,
            linkopts = ["-Wl,-install_name,@executable_path/" + library, "-Wl,-reexport-lSystem"] + ["@$(execpath %s)" % it for it in options],
            linkshared = True,
            tags = ["manual"],
            deps = [name + "_libraries"],
        )
        return library

    cc_binary(
        name = name,
        srcs = [imports],
        additional_linker_inputs = options,
        # Each of Rattle's threads is one of these, and an older libc has them in a library of their own.
        linkopts = ["-pthread"] + ["@$(execpath %s)" % it for it in options],
        tags = ["manual"],
        deps = [name + "_libraries"],
    )
    return name

def link_image(name, crate, imports, options):
    """The same by rustc, for foreign code of which some is in Rust."""
    _libraries(name = name + "_libraries", crate = crate, tags = ["manual"])
    _image_root(name = name + "_root", crate = crate, imports = imports, tags = ["manual"])
    workspace = native.package_relative_label(imports).workspace_root
    rust_binary(
        name = name,
        srcs = [name + "_root"],
        compile_data = [imports] + options,
        link_deps = [name + "_libraries"],
        rustc_flags = ["-Lnative=$(BINDIR)/%s/%s" % (workspace, native.package_name())] + ["-Clink-arg=@$(execpath %s)" % it for it in options],
        deps = [name + "_root"],
        **_GENERATED
    )
    return name

def image_library(name, crate, imports, **kwargs):
    """Makes a C library of a crate's imports and its foreign code, for an image that other rules link."""
    _libraries(name = name + "_libraries", crate = crate, tags = ["manual"])
    _image_root(name = name + "_root", crate = crate, tags = ["manual"])
    rust_static_library(name = name + "_foreign_code", srcs = [name + "_root"], deps = [name + "_root"], **_GENERATED)

    # The toolchain lists this library after libc, which has some functions only in an archive.
    cc_library(name = name + "_libc", linkopts = ["-lc"], tags = ["manual"])
    cc_library(
        name = name,
        srcs = [imports],
        # A thread runs our code as it ends, so a shared object has to stay loaded.
        linkopts = ["-Wl,-z,nodelete"],
        linkstatic = True,
        deps = [name + "_foreign_code", name + "_libraries", name + "_libc"],
        alwayslink = True,
        **kwargs
    )
