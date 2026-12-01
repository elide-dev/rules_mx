"""Build a Java distribution from the archive members resolved by mx."""

load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")
load("//graal:automatic_module.bzl", "RenamedModuleInfo")
load("//graal:layout.bzl", "MxArchiveLayoutInfo")

MxJarInfo = provider(fields = ["uses_jvmci", "required_exports", "renamed_originals", "direct_exports", "module_source"])

_TOOLCHAIN = "@bazel_tools//tools/jdk:toolchain_type"

def _jar_impl(ctx):
    toolchain = ctx.toolchains[_TOOLCHAIN].java
    jar = ctx.actions.declare_file(ctx.label.name + ".jar")
    dependencies = [dep[JavaInfo] for dep in ctx.attr.deps]
    inputs = depset(transitive = [
        depset([dep[MxArchiveLayoutInfo].resource_jar]) if MxArchiveLayoutInfo in dep and getattr(dep[MxArchiveLayoutInfo], "resource_jar", None) else dep.files
        for dep in ctx.attr.contents
    ])
    args = ctx.actions.args()
    args.use_param_file("@%s")
    args.set_param_file_format("multiline")
    args.add("--output", jar)
    args.add_all(inputs, before_each = "--input")
    overlay_inputs = []
    for dep, version in ctx.attr.overlays.items():
        for member in dep.files.to_list():
            args.add("--overlay")
            args.add(version)
            args.add(member)
            overlay_inputs.append(member)
    if ctx.attr.platform_artifact_name:
        args.add("--manifest-entry", "Name=" + ctx.attr.platform_artifact_name)
    for key, value in ctx.attr.manifest.items():
        args.add("--manifest-entry", key + "=" + value)
    if ctx.attr.snippets_pattern:
        args.add("--snippets-pattern", ctx.attr.snippets_pattern)
    for lib in ctx.attr.archived_libraries:
        args.add_all(lib.files, before_each = "--archived-library")
    if ctx.attr.graal_services:
        args.add("--graal-test-services" if ctx.attr.graal_test_services else "--graal-services")
    args.add_all(ctx.attr.exclude_services, before_each = "--exclude-service")
    if ctx.attr.truffle_services:
        args.add("--truffle-services")
    if ctx.attr.jmh_metadata:
        args.add("--jmh-metadata")
    if ctx.attr.jni_services:
        args.add("--jni-services")
    uses_jvmci = ctx.attr.requires_jvmci or any([
        dep[MxJarInfo].uses_jvmci
        for dep in ctx.attr.deps
        if MxJarInfo in dep
    ])
    originals = depset(transitive = [
        dep[RenamedModuleInfo].originals
        for dep in ctx.attr.deps
        if RenamedModuleInfo in dep
    ] + [dep[MxJarInfo].renamed_originals for dep in ctx.attr.deps if MxJarInfo in dep])
    tools = []
    module_source = None
    if ctx.attr.module_name:
        if uses_jvmci:
            toolchain = ctx.attr._labs_jvmci[java_common.JavaToolchainInfo]
            args.add("--system-modules")
        runtime = toolchain.java_runtime
        tools.append(runtime.files)
        args.add("--java", runtime.java_executable_exec_path)
        args.add("--release", ctx.attr.release)
        args.add("--module", ctx.attr.module_name)
        module_source = ctx.actions.declare_file(ctx.label.name + ".sources/module-info.java")
        args.add("--module-source-output", module_source)
        args.add_all(ctx.attr.directives, before_each = "--directive")
        module_path = depset(transitive = [dep.transitive_runtime_jars for dep in dependencies])
        replaced = {file: True for file in originals.to_list()}
        if replaced:
            module_path = depset([file for file in module_path.to_list() if file not in replaced])
        args.add_all(module_path, before_each = "--module-jar")
        tools.append(module_path)
    ctx.actions.run(
        executable = ctx.executable._packer,
        arguments = [args],
        inputs = depset(overlay_inputs, transitive = [inputs] + tools),
        outputs = [jar, module_source] if module_source else [jar],
        mnemonic = "MxJar",
        toolchain = _TOOLCHAIN,
    )
    abi = java_common.run_ijar(ctx.actions, jar, target_label = ctx.label, java_toolchain = toolchain)
    # Source archives follow the projects packed into this distribution. Dependency
    # distributions have their own source archives in the release layout.
    source_jars = depset([
        source
        for target in ctx.attr.contents + ctx.attr.overlays.keys()
        for source in target[JavaInfo].source_jars
    ])
    sources = ctx.actions.declare_file(ctx.label.name + ".src.zip")
    packed = ctx.actions.declare_file(ctx.label.name + ".unmapped.src.zip") if ctx.attr.source_prefixes else sources
    java_common.pack_sources(
        ctx.actions,
        java_toolchain = toolchain,
        output_source_jar = packed,
        source_jars = source_jars.to_list(),
    )
    if ctx.attr.source_prefixes:
        args = ctx.actions.args()
        args.add("--input", packed)
        args.add("--output", sources)
        args.add_all(ctx.attr.source_prefixes, before_each = "--strip-source-prefix")
        ctx.actions.run(executable = ctx.executable._packer, arguments = [args], inputs = [packed], outputs = [sources], mnemonic = "MxNormalizeSources")
    direct_exports = ["--add-exports=" + package + "=" + ctx.attr.module_name for package in sorted({p: True for p in ctx.attr.add_exports + ctx.attr.module_exports})] if ctx.attr.module_name else []
    return [
        DefaultInfo(files = depset([jar])),
        MxJarInfo(
            module_source = module_source,            uses_jvmci = uses_jvmci,
            renamed_originals = originals,
            direct_exports = direct_exports,
            required_exports = depset(
                direct_exports,
                transitive = [dep[MxJarInfo].required_exports for dep in ctx.attr.deps if MxJarInfo in dep],
            ),
        ),
        JavaInfo(output_jar = jar, compile_jar = abi, source_jar = sources, exports = dependencies, add_exports = ctx.attr.add_exports),
        coverage_common.instrumented_files_info(ctx, dependency_attributes = ["contents", "deps"]),
    ]

_jar_dist = rule(
    implementation = _jar_impl,
    attrs = {
        "requires_jvmci": attr.bool(),
        "_labs_jvmci": attr.label(default = Label("//tools:labs_jvmci"), cfg = "exec"),
        "overlays": attr.label_keyed_string_dict(providers = [JavaInfo]),
        "contents": attr.label_list(providers = [JavaInfo], mandatory = True),
        "deps": attr.label_list(providers = [JavaInfo]),
        "manifest": attr.string_dict(),
        "platform_artifact_name": attr.string(),
        "module_name": attr.string(),
        "release": attr.int(),
        "directives": attr.string_list(),
        "exclude_services": attr.string_list(),
        "jni_services": attr.bool(),
        "jmh_metadata": attr.bool(),
        "truffle_services": attr.bool(),
        "graal_services": attr.bool(),
        "graal_test_services": attr.bool(),
        "snippets_pattern": attr.string(),
        "source_prefixes": attr.string_list(),
        "archived_libraries": attr.label_list(providers = [JavaInfo]),
        "add_exports": attr.string_list(),
        "module_exports": attr.string_list(),
        "_packer": attr.label(default = Label("//mx:pack_jar"), executable = True, cfg = "exec"),
    },
    toolchains = [_TOOLCHAIN],
    provides = [JavaInfo],
)

def mx_jar_dist(name, directives = [], platform_directives = [], platform_artifact_names = {}, **kwargs):
    """Use the Labs system image for descriptors that read JVMCI.

    Args:
      name: distribution name.
      directives: module directives.
      platform_directives: a select() of further directives that depend on the target platform,
        such as `requires` of a library whose module name mx resolves for the host.
      platform_artifact_names: mx Maven artifact names keyed by target platform.
      **kwargs: the remaining _jar_dist attributes.
    """
    jvmci = any([d.split(" ")[-1] in ["jdk.internal.vm.ci", "jdk.graal.compiler"] for d in directives if d.startswith("requires ")])
    _jar_dist(
        name = name,
        directives = directives + platform_directives,
        platform_artifact_name = select({Label("//tools:exec_" + key): value for key, value in platform_artifact_names.items()}) if platform_artifact_names else "",
        requires_jvmci = jvmci,
        **kwargs
    )

def _native_image_properties_impl(ctx):
    exports = {}
    for builder in ctx.attr.builders:
        for flag in builder[MxJarInfo].direct_exports:
            package, _, module = flag.rpartition("=")
            exports.setdefault(package, {})[module] = True
    arguments = list(ctx.attr.java_args)
    for package in sorted(exports):
        flag = package + "=" + ",".join(sorted(exports[package]))
        arguments.append(flag.replace("=", "\\="))
    lines = list(ctx.attr.lines)
    if arguments:
        lines.append("JavaArgs = " + "\\")
        lines.extend(["  " + flag + " " + "\\" for flag in arguments])
    output = ctx.actions.declare_file(ctx.label.name + "/native-image.properties")
    ctx.actions.write(output, "\n".join(lines))
    return [DefaultInfo(files = depset([output]))]

mx_native_image_properties = rule(
    implementation = _native_image_properties_impl,
    attrs = {
        "lines": attr.string_list(mandatory = True),
        "java_args": attr.string_list(),
        "builders": attr.label_list(providers = [MxJarInfo]),
    },
)
