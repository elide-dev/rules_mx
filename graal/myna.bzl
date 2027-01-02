"""Generate the Native Image Java bindings selected by MynaJavaProject."""

def _myna_tool_impl(ctx):
    pin = json.decode(ctx.read(ctx.attr._pins))["myna"]
    ctx.download_and_extract(url = pin["urls"], integrity = pin["integrity"], strip_prefix = pin["strip_prefix"])
    ctx.download(url = pin["jspecify_url"], integrity = pin["jspecify_integrity"], output = "jspecify.jar")
    ctx.file("BUILD.bazel", """
load("@rules_java//java:java_binary.bzl", "java_binary")
load("@rules_java//java:java_import.bzl", "java_import")

exports_files(["LICENSE-APACHE", "LICENSE-MIT"])
java_import(name = "jspecify", jars = ["jspecify.jar"])
java_binary(
    name = "generator",
    srcs = glob(["src/main/java/**/*.java"]),
    main_class = "dev.elide.myna.cli.Main",
    javacopts = ["-source", "21", "-target", "21", "-proc:none"],
    deps = [":jspecify"],
    visibility = ["//visibility:public"],
)
""")

myna_tool = repository_rule(
    implementation = _myna_tool_impl,
    attrs = {"_pins": attr.label(default = "//graal:svm_inputs.json")},
)

def _bindings_impl(ctx):
    sources = []
    for seam in ctx.files.seams:
        stem = seam.basename.removesuffix(".seam")
        outputs = [ctx.actions.declare_file(ctx.label.name + "/" + stem + "/" + stem + suffix + ".java") for suffix in ["", "Directives"]]
        args = ctx.actions.args()
        args.add_all(["generate", seam, "--out", outputs[0].dirname])
        if ctx.attr.triple:
            args.add("--target", ctx.attr.triple)

        # Myna also emits FFM configuration and JavaArgs. Only these two Java
        # outputs belong in the builder and guest modules.
        ctx.actions.run(
            executable = ctx.executable._tool,
            inputs = [seam],
            outputs = outputs,
            arguments = [args],
            mnemonic = "MynaBindings",
        )
        sources.extend(outputs)
    notices = []
    for license_file in ctx.files._licenses:
        notice = ctx.actions.declare_file(ctx.label.name + "/META-INF/licenses/myna/" + license_file.basename)
        ctx.actions.symlink(output = notice, target_file = license_file)
        notices.append(notice)
    return [
        DefaultInfo(files = depset(sources)),
        OutputGroupInfo(notices = depset(notices)),
    ]

_bindings = rule(
    implementation = _bindings_impl,
    attrs = {
        "seams": attr.label_list(allow_files = [".seam"], mandatory = True),
        "triple": attr.string(),
        "_tool": attr.label(default = "@graal_svm_myna//:generator", executable = True, cfg = "exec"),
        "_licenses": attr.label_list(default = ["@graal_svm_myna//:LICENSE-APACHE", "@graal_svm_myna//:LICENSE-MIT"], allow_files = True),
    },
)

def myna_bindings(name, seams):
    """Choose the ABI of the target, independent of the execution platform."""
    native.config_setting(
        name = name + ".darwin-amd64",
        constraint_values = ["@platforms//os:macos", "@platforms//cpu:x86_64"],
    )
    _bindings(
        name = name,
        seams = seams,
        triple = select({
            ":svm.linux-amd64": "x86_64-unknown-linux-gnu",
            ":svm.linux-aarch64": "aarch64-unknown-linux-gnu",
            ":" + name + ".darwin-amd64": "x86_64-apple-darwin",
            ":svm.darwin-aarch64": "aarch64-apple-darwin",
            "//conditions:default": "",
        }),
    )
    native.filegroup(name = name + ".notices", srcs = [":" + name], output_group = "notices")
