"""Expose a standalone mx suite with its generated BUILD overlay.

    mx_suite = use_extension("@rules_mx//mx:suites.bzl", "mx_suite")
    mx_suite.archive(
        name = "labs_openjdk",
        pin = "@rules_mx//labs_openjdk:source.json",
        patches = ["@rules_mx//labs_openjdk:substratevm-gcs.patch"],
    )
    use_repo(mx_suite, "labs_openjdk")

tools/generate-suite writes the overlay patch from the suite's mx metadata. Setting
RULES_MX_SUITE_<NAME> (here RULES_MX_SUITE_LABS_OPENJDK) to a checkout builds that checkout with
the same overlay instead of the pinned archive. Regenerate the overlay for a checkout whose
sources differ from the pin with `tools/generate-suite LANE CHECKOUT`.
"""

load("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive")

_IGNORED = ["BUILD", "BUILD.bazel", "MODULE.bazel", "MODULE.bazel.lock", "WORKSPACE", "WORKSPACE.bazel", "REPO.bazel", ".git", "mxbuild"]

def _checkout_impl(ctx):
    root = ctx.path(ctx.attr.path)
    if not root.exists:
        fail("RULES_MX_SUITE_%s names a missing checkout: %s" % (ctx.attr.name.upper(), root))
    for entry in root.readdir():
        if entry.basename in _IGNORED or entry.basename.startswith("bazel-"):
            continue
        ctx.symlink(entry, entry.basename)
    for patch in ctx.attr.patches:
        ctx.patch(patch, strip = 1)

mx_suite_checkout = repository_rule(
    implementation = _checkout_impl,
    doc = "Links the top-level entries of a local checkout and applies the BUILD overlay.",
    attrs = {
        "path": attr.string(mandatory = True),
        "patches": attr.label_list(),
    },
    local = True,
)

_archive = tag_class(
    doc = "Declares an mx suite source repository.",
    attrs = {
        "name": attr.string(mandatory = True, doc = "Repository name."),
        "pin": attr.label(allow_single_file = [".json"], doc = "Source manifest with urls, sha256 and strip_prefix, as written for tools/generate-suite."),
        "urls": attr.string_list(doc = "Archive URLs, in place of pin."),
        "sha256": attr.string(doc = "SHA-256 of the archive, in place of pin."),
        "strip_prefix": attr.string(doc = "Directory prefix of the archive members, in place of pin."),
        "patches": attr.label_list(doc = "BUILD overlays, applied with -p1."),
    },
)

def _mx_suite_impl(ctx):
    reproducible = True
    for module in ctx.modules:
        for tag in module.tags.archive:
            checkout = ctx.getenv("RULES_MX_SUITE_" + tag.name.upper())
            if checkout:
                # A local checkout has nothing to pin, so keep its path out of the lockfile.
                mx_suite_checkout(name = tag.name, path = checkout, patches = tag.patches)
                continue
            source = json.decode(ctx.read(tag.pin)) if tag.pin else {"urls": tag.urls, "sha256": tag.sha256, "strip_prefix": tag.strip_prefix}
            if not source.get("sha256"):
                reproducible = False
            http_archive(
                name = tag.name,
                urls = source["urls"],
                sha256 = source.get("sha256", ""),
                strip_prefix = source.get("strip_prefix", ""),
                type = "tar.gz",
                patches = tag.patches,
                patch_strip = 1,
            )
    return ctx.extension_metadata(reproducible = reproducible)

mx_suite = module_extension(
    implementation = _mx_suite_impl,
    tag_classes = {"archive": _archive},
    doc = "Provides standalone mx suites with generated BUILD overlays.",
)
