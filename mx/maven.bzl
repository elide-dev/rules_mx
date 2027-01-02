"""Stage versioned Maven repositories from mx metadata and Bazel distributions."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")

def _repository_impl(ctx):
    repository = ctx.actions.declare_directory(ctx.label.name)
    files = [ctx.file.manifest]
    entries = {}
    for target, distribution in ctx.attr.distributions.items():
        if distribution in entries:
            fail("Duplicate Maven distribution " + distribution)
        [jar] = target.files.to_list()
        if distribution == "graalpython:GRAALPYTHON_RESOURCES" and ctx.attr.graalpy:
            compiled = ctx.actions.declare_file(ctx.label.name + ".graalpy.jar")
            launcher = ctx.attr.graalpy[DefaultInfo].files_to_run
            ctx.actions.run(
                executable = ctx.executable._compile_graalpy,
                tools = [launcher],
                inputs = [jar],
                outputs = [compiled],
                arguments = [launcher.executable.path, jar.path, compiled.path],
                mnemonic = "GraalPyCompileResources",
            )
            jar = compiled
        [sources] = target[JavaInfo].source_jars
        entries[distribution] = {"jar": jar.path, "sources": sources.path}
        files.extend([jar, sources])
    for target, distribution in ctx.attr.javadocs.items():
        [jar] = target.files.to_list()
        entries[distribution]["javadoc"] = jar.path
        files.append(jar)
    mapping = ctx.actions.declare_file(ctx.label.name + ".inputs.json")
    ctx.actions.write(mapping, json.encode(entries))
    ctx.actions.run(
        executable = ctx.executable._stage,
        inputs = files + [mapping],
        outputs = [repository],
        arguments = [ctx.file.manifest.path, mapping.path, repository.path],
        mnemonic = "MxMavenRepository",
    )
    return [DefaultInfo(files = depset([repository]))]

mx_maven_repository = rule(
    implementation = _repository_impl,
    doc = "Build a Maven repository tree including POMs, binaries, source jars and supplied Javadoc jars.",
    attrs = {
        "manifest": attr.label(mandatory = True, allow_single_file = [".json"], doc = "Output of mx bazel-maven for the release version."),
        "distributions": attr.label_keyed_string_dict(providers = [JavaInfo], doc = "Bazel distribution targets mapped to suite:name."),
        "javadocs": attr.label_keyed_string_dict(allow_files = [".jar"], doc = "Rendered Javadoc jars mapped to suite:name."),
        "graalpy": attr.label(executable = True, cfg = "exec", doc = "Compile checked-hash caches with this GraalPy launcher."),
        "_compile_graalpy": attr.label(default = "//mx:compile_graalpy", executable = True, cfg = "exec"),
        "_stage": attr.label(default = "//mx:stage_maven", executable = True, cfg = "exec"),
    },
)

def _natives_impl(ctx):
    merge = hasattr(ctx.attr, "repository")
    paths = {}
    inputs = [ctx.file._recipe]
    for target, name in ctx.attr.inputs.items():
        if merge:
            if name in paths:
                fail("Duplicate native bundle for " + name)
            [artifact] = target.files.to_list()
            paths[name] = artifact.path
        else:
            [artifact] = target[JavaInfo].runtime_output_jars if JavaInfo in target else target.files.to_list()
            paths.setdefault(name, []).append(artifact.path)
        inputs.append(artifact)
    mapping = ctx.actions.declare_file(ctx.label.name + ".inputs.json")
    ctx.actions.write(mapping, json.encode(paths))
    inputs.append(mapping)
    if merge:
        output = ctx.actions.declare_directory(ctx.label.name)
        args = ["merge", ctx.file._recipe.path, ctx.attr.version, mapping.path, ctx.file.repository.path]
        inputs.append(ctx.file.repository)
    else:
        output = ctx.actions.declare_file(ctx.label.name + ".zip")
        version = ctx.attr._release_version[BuildSettingInfo].value
        if not version:
            fail("Specify --//graal/vm:release_version for the native bundle")
        args = ["collect", ctx.file._recipe.path, ctx.attr.platform, mapping.path, version]
    ctx.actions.run(
        executable = ctx.executable._tool,
        inputs = inputs,
        outputs = [output],
        arguments = args + [output.path],
        mnemonic = "MxMavenNativeMerge" if merge else "MxMavenNativeCollect",
    )
    return [DefaultInfo(files = depset([output]))]

_NATIVE_TOOLS = {
    "_recipe": attr.label(default = "@graal_release_tools//:ci/elide/natives.py", allow_single_file = True),
    "_tool": attr.label(default = "//mx:maven_natives", executable = True, cfg = "exec"),
}

mx_maven_native_bundle = rule(
    implementation = _natives_impl,
    doc = "Collect a platform's native resource subtrees from distribution or resource JARs.",
    attrs = _NATIVE_TOOLS | {
        "platform": attr.string(mandatory = True),
        "_release_version": attr.label(default = "//graal/vm:release_version", providers = [BuildSettingInfo]),
        "inputs": attr.label_keyed_string_dict(allow_files = [".jar"], mandatory = True, doc = "Distribution JARs or Java resource targets mapped to Maven artifact IDs."),
    },
)

mx_maven_merge_natives = rule(
    implementation = _natives_impl,
    doc = "Merge all release platform bundles into a staged Maven repository and update checksums.",
    attrs = _NATIVE_TOOLS | {
        "version": attr.string(mandatory = True),
        "repository": attr.label(mandatory = True, allow_single_file = True),
        "inputs": attr.label_keyed_string_dict(allow_files = [".zip"], mandatory = True, doc = "Native resource bundles mapped to release platform names."),
    },
)
