"""Produce a versioned enterprise archive from the Bazel-built CE release."""

load("//graal:layout_info.bzl", "MxArchiveLayoutInfo")

def _ee_release_impl(ctx):
    ce = ctx.attr.ce[MxArchiveLayoutInfo].archive
    archive = ctx.actions.declare_file(ce.basename.replace("graalvm-ce-", "graalvm-ee-", 1))
    home = ctx.actions.declare_directory(ctx.label.name + ".home")
    checksum = ctx.actions.declare_file(archive.basename + ".sha256")
    ctx.actions.run(
        executable = ctx.executable._assemble,
        inputs = [ce, ctx.file.base] + ctx.files._release_tools,
        outputs = [home],
        arguments = [ce.path, ctx.file.base.path, ctx.file._helper.path, home.path],
        use_default_shell_env = True,
        mnemonic = "MxEnterpriseHome",
    )
    ctx.actions.run(
        executable = ctx.executable._packer,
        inputs = [home],
        outputs = [archive],
        arguments = ["--archive-install-tree", archive.path, archive.basename.removesuffix(".tar.gz").removesuffix(".zip"), home.path],
        mnemonic = "MxEnterpriseArchive",
    )
    ctx.actions.run(
        executable = ctx.executable._packer,
        inputs = [archive],
        outputs = [checksum],
        arguments = ["--sha256", archive.path, checksum.path],
        mnemonic = "MxEnterpriseChecksum",
    )
    return [
        DefaultInfo(files = depset([archive, checksum])),
        OutputGroupInfo(archive = depset([archive]), checksum = depset([checksum])),
    ]

ee_release = rule(
    implementation = _ee_release_impl,
    attrs = {
        "ce": attr.label(mandatory = True, providers = [MxArchiveLayoutInfo]),
        "base": attr.label(mandatory = True, allow_single_file = True),
        "_assemble": attr.label(default = ":assemble_ee", executable = True, cfg = "exec"),
        "_packer": attr.label(default = "//mx:pack_layout", executable = True, cfg = "exec"),
        "_helper": attr.label(default = "@graal_release_tools//:ci/elide/build-ee.py", allow_single_file = True),
        "_release_tools": attr.label_list(default = [
            "@graal_release_tools//:ci/elide/build-ee.py",
            "@graal_release_tools//:ci/elide/LinkCheck.java",
            "@graal_release_tools//:ci/elide/install-blocked-certs.py",
            "@graal_release_tools//:ci/elide/blocked.certs",
        ], allow_files = True),
    },
)
