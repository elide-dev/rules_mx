"""Build the versioned Linux AMD64 native sanitizer add-on from its four distributions."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")
load("@rules_python//python:py_test.bzl", "py_test")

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

def _probe_runtime_impl(ctx):
    runtime = ctx.attr._jdk[java_common.JavaRuntimeInfo]
    [java] = [f for f in runtime.files.to_list() if f.path == runtime.java_executable_exec_path]
    replaced = {f: True for f in ctx.files.replaced}
    deps = depset(transitive = [d[JavaInfo].transitive_runtime_jars for d in ctx.attr.deps])
    jars = [f for f in deps.to_list() if f not in replaced]
    manifest = ctx.actions.declare_file(ctx.label.name + ".json")
    ctx.actions.write(manifest, json.encode({"java": java.short_path, "jars": [f.short_path for f in jars]}))
    return [DefaultInfo(files = depset([manifest]), runfiles = ctx.runfiles(files = jars, transitive_files = runtime.files))]

_probe_runtime = rule(
    implementation = _probe_runtime_impl,
    attrs = {
        "deps": attr.label_list(providers = [JavaInfo]),
        "replaced": attr.label_list(allow_files = [".jar"]),
        "_jdk": attr.label(default = "@rules_mx//tools:labs_runtime", providers = [java_common.JavaRuntimeInfo]),
    },
)

def graalpy_sanitizer_releases():
    _probe_runtime(
        name = "asan_jvm_runtime",
        deps = [":GRAALPYTHON", ":GRAALPYTHON_RESOURCES", "//truffle:TRUFFLE_RUNTIME", "//truffle:TRUFFLE_NFI_LIBFFI"],
        replaced = [":GRAALPYTHON_RESOURCES", "//truffle:TRUFFLE_API", "//truffle:TRUFFLE_NFI_LIBFFI"],
    )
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

        name = "sanitizer_" + mode
        native.filegroup(name = name + "_archive", srcs = [":" + name], output_group = "archive")
        jvm_checker = "@graal_release_tools//:ci/elide/check-sanitizer-resources.py"
        jvm_args = ["$(rootpath :asan_jvm_runtime)", "$(rootpath %s)" % jvm_checker] if mode == "asan" else []
        jvm_data = [":asan_jvm_runtime", jvm_checker, "@graal_release_tools//:ci/elide/SanitizerNativeResourcesProbe.java"] if mode == "asan" else []
        py_test(
            name = name + "_test",
            srcs = ["@rules_mx//graal/vm:sanitizer_test.py"],
            main = "sanitizer_test.py",
            args = [mode, "$(rootpath :" + name + "_archive)", "$(rootpath " + repo + "probe_cc)", "$(rootpath @graal_release_tools//:ci/elide/check-sanitizer-natives.sh)"] + jvm_args,
            data = [":" + name + "_archive", repo + "all_files", repo + "probe_cc", "@graal_release_tools//:ci/elide/check-sanitizer-natives.sh", "@graal_release_tools//:ci/elide/sanitizer-probe.c"] + jvm_data,
            target_compatible_with = ["@platforms//os:linux", "@platforms//cpu:x86_64", "@rules_mx//tools/cc:" + mode],
            tags = ["manual"],
            size = "large",
        )
