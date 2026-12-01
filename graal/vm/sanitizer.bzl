"""Build the versioned Linux AMD64 native sanitizer add-on from its four distributions."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")

def _release_impl(ctx):
    version = ctx.attr._version[BuildSettingInfo].value
    if not version:
        fail("Set --//graal/vm:release_version for the sanitizer archive")
    stem = "graalvm-natives-{}-linux-amd64-sanitizer-{}".format(version, ctx.attr.mode)
    archive = ctx.actions.declare_file(stem + ".tar.xz")
    checksum = ctx.actions.declare_file(archive.basename + ".sha256")
    args = ctx.actions.args()
    args.add_all([ctx.file._validator, version, ctx.attr.mode, ctx.file.tool_manifest, archive, checksum])
    args.add_all(ctx.files.inspection_tools)
    args.add_all([ctx.file.svm, ctx.file.truffle, ctx.file.nfi, ctx.file.python_resources])
    ctx.actions.run(
        executable = ctx.executable._pack,
        arguments = [args],
        inputs = ctx.files.inspection_tools + [ctx.file._validator, ctx.file.tool_manifest, ctx.file.svm, ctx.file.truffle, ctx.file.nfi, ctx.file.python_resources],
        outputs = [archive, checksum],
        mnemonic = "MxSanitizerArchive",
    )
    return [DefaultInfo(files = depset([archive, checksum])), OutputGroupInfo(archive = depset([archive]))]

_release = rule(
    implementation = _release_impl,
    attrs = {
        "mode": attr.string(mandatory = True),
        "tool_manifest": attr.label(allow_single_file = True, mandatory = True),
        "inspection_tools": attr.label_list(allow_files = True),
        "svm": attr.label(allow_single_file = True, mandatory = True),
        "truffle": attr.label(allow_single_file = True, mandatory = True),
        "nfi": attr.label(allow_single_file = True, mandatory = True),
        "python_resources": attr.label(allow_single_file = True, mandatory = True),
        "_version": attr.label(default = "//graal/vm:release_version", providers = [BuildSettingInfo]),
        "_pack": attr.label(default = "//graal/vm:pack_sanitizer", executable = True, cfg = "exec"),
        "_validator": attr.label(default = "@graal_release_tools//:ci/elide/sanitizer-natives.py", allow_single_file = True),
    },
)

def graalpy_sanitizer_releases():
    for mode in ["asan", "msan", "tsan"]:
        repo = "@elide_toolchain_linux_amd64_" + mode + "//:"
        _release(
            name = "sanitizer_" + mode,
            mode = mode,
            tool_manifest = repo + "addon/share/elide-toolchain/sanitizers/" + mode + ".addon.json",
            inspection_tools = [repo + "bin/" + tool for tool in ["llvm-ar", "llvm-nm", "llvm-readelf"]],
            svm = "//substratevm:SVM_HOSTED_NATIVE",
            truffle = "//truffle:TRUFFLE_API",
            nfi = "//truffle:TRUFFLE_NFI_LIBFFI",
            python_resources = ":GRAALPYTHON_RESOURCES",
            target_compatible_with = ["@platforms//os:linux", "@platforms//cpu:x86_64", "@rules_mx//tools/cc:" + mode],
            exec_compatible_with = ["@platforms//os:linux", "@platforms//cpu:x86_64"],
            tags = ["manual"],
            visibility = ["//visibility:public"],
        )
