"""Report TruffleCheck findings without changing production compiler options."""

load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")

def _check(target, ctx):
    runtime = ctx.attr._jdk[java_common.JavaRuntimeInfo]
    sources = [f for f in ctx.rule.files.srcs if f.is_source and f.extension == "java"]

    # Resolve DSL-generated types from the production build. Don't run processors twice.
    jars = target[JavaInfo].transitive_runtime_jars
    manifest = ctx.actions.declare_file(ctx.label.name + ".trufflecheck.inputs")
    args = ctx.actions.args()
    args.set_param_file_format("multiline")
    args.add_all(jars)
    args.add_all(sources)
    ctx.actions.write(manifest, args)
    report = ctx.actions.declare_file(ctx.label.name + ".trufflecheck.txt")
    tools = [ctx.file._ep, ctx.file._plugin, ctx.file._checks, manifest]
    ctx.actions.run(
        executable = ctx.executable._runner,
        arguments = [runtime.java_home + "/bin/javac", ctx.file._ep.path, ctx.file._plugin.path, ctx.file._checks.path, report.path, manifest.path],
        inputs = depset(sources + tools, transitive = [runtime.files, jars]),
        outputs = [report],
        mnemonic = "TruffleCheck",
        progress_message = "Checking %{label} with TruffleCheck",
    )
    return [OutputGroupInfo(trufflecheck = depset([report]))]

trufflecheck = aspect(
    implementation = _check,
    attrs = {
        "_jdk": attr.label(default = Label("//tools:labs_runtime"), cfg = "exec"),
        "_runner": attr.label(default = Label("//graal/trufflecheck:check"), cfg = "exec", executable = True),
        "_ep": attr.label(default = Label("@trufflecheck_compiler//jar:file"), allow_single_file = True),
        "_plugin": attr.label(default = Label("@trufflecheck_errorprone//jar:file"), allow_single_file = True),
        "_checks": attr.label(default = Label("//graal/trufflecheck:checks.txt"), allow_single_file = True),
    },
)
