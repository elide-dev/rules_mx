"""GraalVM native library and standalone archive layouts."""

load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("//mx:layout.bzl", _mx_archive_layout = "mx_archive_layout", _mx_os_layout = "mx_os_layout")
load("//mx:layout_info.bzl", _MxArchiveLayoutInfo = "MxArchiveLayoutInfo")

MxArchiveLayoutInfo = _MxArchiveLayoutInfo
mx_archive_layout = _mx_archive_layout
mx_os_layout = _mx_os_layout

def _static_archive_impl(ctx):
    libraries = [
        library
        for linker in ctx.attr.library[CcInfo].linking_context.linker_inputs.to_list()
        if linker.owner == ctx.attr.library.label
        for library in linker.libraries
    ]
    if len(libraries) != 1:
        fail("Expected one static library from " + str(ctx.attr.library.label))
    archive = libraries[0].pic_static_library or libraries[0].static_library
    if not archive:
        fail("No static archive from " + str(ctx.attr.library.label))
    return [DefaultInfo(files = depset([archive]))]

static_archive = rule(
    implementation = _static_archive_impl,
    attrs = {"library": attr.label(mandatory = True, providers = [CcInfo])},
)

def _musl_platform_impl(_settings, _attr):
    return {"//command_line_option:platforms": str(Label("//tools/cc:linux_amd64_musl"))}

_musl_platform = transition(
    implementation = _musl_platform_impl,
    inputs = [],
    outputs = ["//command_line_option:platforms"],
)

def _musl_file_impl(ctx):
    return [DefaultInfo(files = ctx.attr.source[0].files)]

_musl_file = rule(
    implementation = _musl_file_impl,
    attrs = {
        "source": attr.label(mandatory = True, cfg = _musl_platform),
        "_allowlist_function_transition": attr.label(default = "@bazel_tools//tools/allowlists/function_transition_allowlist"),
    },
)

def musl_members(name, members):
    """Build a second copy of each member with the Linux amd64 musl toolchain."""
    result = {}
    for label, path in members.items():
        target = name + ".musl." + label.split(":")[-1]
        _musl_file(name = target, source = label, tags = ["manual"])
        result[":" + target] = path
    return result

def libffi_layout(name, members, **kwargs):
    musl = musl_members(name, {label: path.replace("{target}", "linux-amd64/musl") for label, path in members.items()})
    windows = dict(members)
    windows[":libffi_archive"] = "{target}/ffi.lib"
    mx_archive_layout(name = name, members = select({
        ":layout.linux-amd64": members | musl,
        "@rules_mx//tools/cc:profile_windows_amd64": windows,
        "//conditions:default": members,
    }), **kwargs)

def mx_release_archive(name, install, prefix, **kwargs):
    """Package the resolved standalone for the target OS and architecture."""
    mx_archive_layout(
        name = name,
        members = {},
        archive_imports = {install: "="},
        format = "tar",
        release_prefix = select({
            Label("//graal:standalone_" + key): prefix.replace("<graalvm_os>", os).replace("<arch>", arch)
            for key, os, arch in [
                ("darwin_aarch64", "macos", "aarch64"),
                ("linux_amd64", "linux", "amd64"),
                ("linux_aarch64", "linux", "aarch64"),
            ]
        }),
        **kwargs
    )
