load("//graal:layout_info.bzl", "MxArchiveLayoutInfo")

def _staged_archive_impl(ctx):
    return [MxArchiveLayoutInfo(archive = ctx.file.archive)]

staged_archive = rule(
    implementation = _staged_archive_impl,
    attrs = {"archive": attr.label(mandatory = True, allow_single_file = [".zip"])},
)
