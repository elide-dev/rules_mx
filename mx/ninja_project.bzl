"""Build the static archives of an mx project that writes its own Ninja manifest.

The exporter runs the project's manifest generator for each target platform and records the
compile edges of every archive: the source files, the include directories and the compiler flags
the project class computes. This rule replays those edges as Bazel compile actions with the
registered C/C++ toolchain, so each object file is cached on its own.
"""

load("@rules_cc//cc:find_cc_toolchain.bzl", "find_cc_toolchain", "use_cc_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("//mx:project_files.bzl", "mx_project_files")

def _archive_impl(ctx):
    cc_toolchain = find_cc_toolchain(ctx)

    # mx's Ninja toolchains pass only the project's flags. Leave out the toolchain's warning and
    # compilation-mode flags so the objects do not depend on --compilation_mode.
    features = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc_toolchain,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features + ["default_compile_flags"],
    )
    base = "/".join([part for part in [ctx.label.workspace_root, ctx.label.package, ctx.attr.root] if part])
    includes = [base + ("/" + directory if directory else "") for directory in ctx.attr.includes]
    groups = {}
    for target, group in ctx.attr.srcs.items():
        if group not in ctx.attr.groups:
            fail("Unknown compile group " + group)
        groups.setdefault(group, []).extend(target.files.to_list())
    outputs = []
    prefix = ctx.label.name.replace("/", "_")
    for group in sorted(groups):
        _, compiled = cc_common.compile(
            actions = ctx.actions,
            feature_configuration = features,
            cc_toolchain = cc_toolchain,
            name = prefix + "_" + group,
            srcs = groups[group],
            private_hdrs = ctx.files.hdrs,
            includes = includes,
            user_compile_flags = ctx.attr.groups[group],
        )
        outputs.append(compiled)
    linking, linked = cc_common.create_linking_context_from_compilation_outputs(
        actions = ctx.actions,
        name = prefix,
        feature_configuration = features,
        cc_toolchain = cc_toolchain,
        compilation_outputs = cc_common.merge_compilation_outputs(compilation_outputs = outputs),
        disallow_dynamic_library = True,
    )
    library = linked.library_to_link
    archive = library.pic_static_library or library.static_library
    output = ctx.actions.declare_file(ctx.label.name)
    ctx.actions.symlink(output = output, target_file = archive)
    return [
        DefaultInfo(files = depset([output])),
        CcInfo(linking_context = linking),
        coverage_common.instrumented_files_info(ctx, source_attributes = ["srcs", "hdrs"]),
    ]

mx_ninja_archive = rule(
    implementation = _archive_impl,
    doc = "A static archive whose members are compiled in groups that share compiler flags.",
    attrs = {
        "srcs": attr.label_keyed_string_dict(allow_files = [".c", ".cc", ".cpp", ".cxx", ".S", ".s"], doc = "Sources mapped to their compile group."),
        "groups": attr.string_list_dict(doc = "Compiler flags of each compile group."),
        "hdrs": attr.label_list(allow_files = True, doc = "Headers the sources may include."),
        "root": attr.string(doc = "Project directory, relative to the package, that the include directories are relative to."),
        "includes": attr.string_list(doc = "Include directories in search order. An empty string is the project directory."),
    },
    fragments = ["cpp"],
    toolchains = use_cc_toolchain(),
)

def mx_ninja_project(name, root, header_patterns, sources, profiles, testonly = False, visibility = None):
    """Declare the archives of each target platform and the project's mx results.

    NAME/PROFILE/ARCHIVE builds one archive for a target platform and NAME/ARCHIVE selects it for
    the target platform. NAME exposes the archives mx lists as project results at the paths mx
    uses in its output directory, such as linux-amd64/glibc/libexample.a."""
    native.filegroup(
        name = name + ".headers",
        srcs = native.glob(header_patterns, allow_empty = True),
        testonly = testonly,
    )
    conditions = {profile: Label("//tools/cc:profile_" + profile) for profile in profiles}
    archives = {}
    members = {}
    for profile, recipe in profiles.items():
        for archive, units in recipe["archives"].items():
            srcs, groups = {}, {}
            for index, unit in enumerate(units):
                group = str(index)
                groups[group] = recipe["copts"] + unit["copts"]
                for source in sources[unit["sources"]]:
                    path = root + "/" + source
                    if path in srcs:
                        fail("%s: %s compiles %s twice" % (name, archive, path))
                    srcs[path] = group
            target = "%s/%s/%s" % (name, profile, archive)
            mx_ninja_archive(
                name = target,
                srcs = srcs,
                groups = groups,
                hdrs = [":" + name + ".headers"],
                root = root,
                includes = recipe["includes"],
                target_compatible_with = select({conditions[profile]: [], "//conditions:default": ["@platforms//:incompatible"]}),
                testonly = testonly,
                visibility = visibility,
            )
            archives.setdefault(archive, {})[conditions[profile]] = [":" + target]
        members[conditions[profile]] = {
            ":%s/%s/%s" % (name, profile, result): recipe["subdir"] + "/" + result
            for result in recipe["results"]
        }
    for archive, branches in archives.items():
        native.filegroup(
            name = name + "/" + archive,
            srcs = select(branches | {"//conditions:default": []}),
            target_compatible_with = select({condition: [] for condition in branches} | {"//conditions:default": ["@platforms//:incompatible"]}),
            testonly = testonly,
            visibility = visibility,
        )
    mx_project_files(
        name = name,
        members = select(members | {"//conditions:default": {}}),
        target_compatible_with = select({condition: [] for condition in members} | {"//conditions:default": ["@platforms//:incompatible"]}),
        testonly = testonly,
        visibility = visibility,
    )
