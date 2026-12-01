"""Stage versioned Maven repositories from mx metadata and Bazel distributions."""

load("@rules_java//java/common:java_info.bzl", "JavaInfo")

def _repository_impl(ctx):
    repository = ctx.actions.declare_directory(ctx.label.name)
    files = [ctx.file.manifest]
    entries = {}
    for target, distribution in ctx.attr.distributions.items():
        if distribution in entries:
            fail("Duplicate Maven distribution " + distribution)
        [jar] = target.files.to_list()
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
        "_stage": attr.label(default = "//mx:stage_maven", executable = True, cfg = "exec"),
    },
)
