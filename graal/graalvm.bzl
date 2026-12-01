"""Assemble a GraalVM distribution from the layout of mx's final GraalVM distribution."""

load("//mx:jar.bzl", "MxJarInfo")
load("@rules_java//java/common:java_common.bzl", "java_common")
load("@rules_java//java/common:java_info.bzl", "JavaInfo")

_PLATFORMS = {
    # mx's jmod --target-platform, release OS_NAME and OS_ARCH for each Bazel target.
    "windows_amd64": ("windows-amd64", "Windows", "amd64"),
    "linux_amd64": ("linux-amd64", "Linux", "x86_64"),
    "linux_aarch64": ("linux-aarch64", "Linux", "aarch64"),
    "darwin_aarch64": ("macos-aarch64", "Darwin", "aarch64"),
}

def _jar(target):
    if JavaInfo in target and target[JavaInfo].runtime_output_jars:
        jars = target[JavaInfo].runtime_output_jars
    else:
        jars = target.files.to_list()
    if len(jars) != 1:
        fail("Expected one module JAR from " + str(target.label))
    return jars[0]

def _jimage_impl(ctx):
    runtime = ctx.attr._jdk[java_common.JavaRuntimeInfo]
    output = ctx.actions.declare_file(ctx.label.name + ".tar.gz")
    home = ctx.actions.declare_directory(ctx.label.name + ".home")
    if len(ctx.attr.modules) != len(ctx.attr.module_names):
        fail("Each module JAR needs a module name")
    jmod_platform, os_name, os_arch = _PLATFORMS[ctx.attr.platform]
    args = ctx.actions.args()
    args.add("--java-home", runtime.java_home)
    args.add("--output", output)
    args.add("--home", home.path)
    args.add("--blocked-certs-installer", ctx.file._cert_installer)
    args.add("--prefix", ctx.label.name)
    jars = []
    for name, target in zip(ctx.attr.module_names, ctx.attr.modules):
        jar = _jar(target)
        jars.append(jar)
        args.add_all("--module", [name, jar])
        if MxJarInfo in target and target[MxJarInfo].module_source:
            descriptor = target[MxJarInfo].module_source
            args.add_all("--module-descriptor", [name, descriptor])
            jars.append(descriptor)
        if JavaInfo in target:
            for source in target[JavaInfo].source_jars:
                args.add_all("--module-source", [name, source])
                jars.append(source)
    args.add_all(ctx.attr.ignore_module_names, before_each = "--ignore-module")
    args.add("--missing-export-target-action", ctx.attr.missing_export_target_action)
    args.add_all(ctx.attr.vm_options, format_each = "--vm-option=%s")
    args.add("--vendor-version", ctx.attr.vendor_version)
    if ctx.attr.disable_jvmci:
        args.add("--disable-jvmci")
    args.add("--target-platform", jmod_platform)
    args.add("--os-name", os_name)
    args.add("--os-arch", os_arch)
    args.add("--graalvm-version", ctx.attr.graalvm_version)
    args.add("--provenance", ctx.file.provenance)
    provenance = [ctx.file.provenance]
    for target, suite in ctx.attr.suite_provenance.items():
        [manifest] = target.files.to_list()
        args.add_all("--suite-provenance", [suite, manifest])
        provenance.append(manifest)
    args.add_all(ctx.attr.suites, before_each = "--suite")
    ctx.actions.run(
        executable = ctx.executable._link,
        arguments = [args],
        inputs = depset(jars + provenance + [ctx.file._cert_installer, ctx.file._cert_list] + ctx.files._jmods, transitive = [runtime.files]),
        outputs = [output, home],
        mnemonic = "GraalVmJImage",
        progress_message = "Linking the GraalVM JDK image %{label}",
    )
    return [DefaultInfo(files = depset([output])), OutputGroupInfo(home = depset([home]))]

graalvm_jimage = rule(
    implementation = _jimage_impl,
    doc = "Links Labs JDK and the module JARs that mx selects for the GraalVM jimage.",
    attrs = {
        "modules": attr.label_list(mandatory = True),
        "module_names": attr.string_list(mandatory = True),
        "ignore_module_names": attr.string_list(),
        "missing_export_target_action": attr.string(default = "create", values = ["create", "error", "warn", "none"]),
        "vm_options": attr.string_list(),
        "vendor_version": attr.string(mandatory = True),
        "disable_jvmci": attr.bool(),
        "graalvm_version": attr.string(mandatory = True),
        # Pinned source metadata, from which the release file records each suite's commit.
        "provenance": attr.label(allow_single_file = True, mandatory = True),
        "suites": attr.string_list(),
        "suite_provenance": attr.label_keyed_string_dict(allow_files = [".json"]),
        "platform": attr.string(mandatory = True, values = _PLATFORMS.keys()),
        "_jdk": attr.label(default = Label("//tools:labs_runtime")),
        "_jmods": attr.label(default = Label("//tools:labs_jmods")),
        "_cert_installer": attr.label(default = "@graal_release_tools//:ci/elide/install-blocked-certs.py", allow_single_file = True),
        "_cert_list": attr.label(default = "@graal_release_tools//:ci/elide/blocked.certs", allow_single_file = True),
        "_link": attr.label(default = Label("//graal:graalvm_jimage"), executable = True, cfg = "exec"),
    },
)

def _jmod_impl(ctx):
    output = ctx.actions.declare_file(ctx.label.name + "/" + ctx.attr.jmod)
    libraries = [_jar(target) for target in ctx.attr.libraries]
    ctx.actions.run(
        executable = ctx.executable._modify,
        arguments = [ctx.file.jimage.path, "jmods/" + ctx.attr.jmod, output.path] + [f.path for f in libraries],
        inputs = [ctx.file.jimage] + libraries,
        outputs = [output],
        mnemonic = "GraalVmJmod",
    )
    return [DefaultInfo(files = depset([output]))]

graalvm_jmod = rule(
    implementation = _jmod_impl,
    doc = "Copies a jmod from the linked image and adds the native libraries of its library images.",
    attrs = {
        "jimage": attr.label(allow_single_file = [".tar.gz"], mandatory = True),
        "jmod": attr.string(mandatory = True),
        "libraries": attr.label_list(),
        "_modify": attr.label(default = Label("//graal:graalvm_jmod"), executable = True, cfg = "exec"),
    },
)
