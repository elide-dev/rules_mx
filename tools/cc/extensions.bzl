"""Pinned LLVM archives shared with Komodo (elide-dev/toolchain)."""

load("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive", "http_file")

ELIDE_TOOLCHAIN = "2026.11.8"

ELIDE_TOOLCHAIN_BUNDLES = {
    "darwin_arm64": ("darwin-arm64", "arm64-apple-darwin", "c17a16c5d93e5ff146cf2550b53cb937334aa06f10c598b372e0d8ed69d67a9f"),
    "linux_amd64": ("linux-amd64", "x86_64-unknown-linux-gnu", "6e4f7ac552af064d92d04b103d7b4904c5d7ab0d054d1ccd4f374c1d4c63dc72"),
    "linux_arm64": ("linux-arm64", "aarch64-unknown-linux-gnu", "7d5f7c2bf61fbdc9fd1d9a1e89ab732857c4a2ca1693ce9bd5e53c45cfef0045"),
}

_SANITIZERS = {
    "asan": "98e22ba6fcf1f727cc556b0cdc06f0b05e3da8949d1b86c04b893ee96f63d247",
    "msan": "4f22c253b18901a9f2cf75eb5a5bf51fce4629ec686a2b9743e62e23c4701819",
    "tsan": "084b570662bfdbe71520ad3f5b58b4eafa691d6c9370ca6f1d15115a6a724ce3",
}

def _installed_apple_sdk(ctx):
    # Komodo's LLVM 23 linker understands SDK stubs through macOS 26.
    explicit = ctx.getenv("SDKROOT")
    if explicit:
        return ctx.path(explicit)
    ctx.getenv("DEVELOPER_DIR")
    ctx.watch("/var/db/xcode_select_link")
    selected = ctx.execute(["/usr/bin/xcrun", "--sdk", "macosx", "--show-sdk-path"])
    candidates = [ctx.path(selected.stdout.strip())] if selected.return_code == 0 else []
    clt = ctx.path("/Library/Developer/CommandLineTools/SDKs")
    if clt.exists:
        candidates.append(clt.get_child("MacOSX.sdk"))
        candidates.extend(clt.readdir())
    for sdk in candidates:
        settings = sdk.get_child("SDKSettings.json")
        if settings.exists and int(json.decode(ctx.read(settings))["Version"].split(".")[0]) <= 26:
            return sdk
    fail("Select a compatible SDK with SDKROOT or configure llvm.darwin_sdk in the root module")

def _sdk_files(root):
    # Apple frameworks use directory aliases. Some (e.g. Ruby's Headers/ruby/ruby)
    # point back to an ancestor. Preserve each usable alias and stop at cycles.
    files = []
    dirs = [(root, "apple-sdk", [root.realpath])]
    for _ in range(256):
        children = []
        for directory, prefix, ancestors in dirs:
            for entry in directory.readdir():
                name = prefix + "/" + entry.basename
                if name == "apple-sdk/usr/share":
                    continue  # Manual pages are not compiler inputs.
                if entry.is_dir:
                    real = entry.realpath
                    if real not in ancestors:
                        children.append((entry, name, ancestors + [real]))
                elif entry.exists:
                    files.append(name)
        if not children:
            return sorted(files)
        dirs = children
    fail("Apple SDK directory nesting exceeds 256 levels")

def _cc_bundle_impl(ctx):
    darwin = ctx.attr.triple == "arm64-apple-darwin"
    if not darwin:
        ctx.file("casecheck", "")
        if ctx.path("CASECHECK").exists:
            fail("Linux sysroots require a case-sensitive Bazel output base")
        ctx.delete("casecheck")
    archive = ctx.path(ctx.attr.archive).dirname
    for directory in ["bin", "include", "lib", "sysroot"]:
        ctx.symlink(archive.get_child(directory), directory)
    if ctx.attr.sdk_urls:
        ctx.download_and_extract(
            ctx.attr.sdk_urls,
            output = "apple-sdk",
            sha256 = ctx.attr.sdk_sha256,
            strip_prefix = ctx.attr.sdk_strip_prefix,
        )
    elif darwin and ctx.os.name == "mac os x":
        ctx.symlink(_installed_apple_sdk(ctx), "apple-sdk")
    elif darwin:
        # `bazel query` loads every select() branch, so Linux hosts fetch this
        # repository without targeting Darwin. Fail when it compiles, not here.
        ctx.file("sdk_files.bzl", "SDK_FILES = []\n")
        ctx.file("cc", "#!/bin/sh\necho 'Configure llvm.darwin_sdk in the root module to build for Darwin from this host' >&2\nexit 1\n")
        ctx.file("target.bzl", "TRIPLE = " + repr(ctx.attr.triple) + "\n")
        ctx.symlink(ctx.attr._build, "BUILD.bazel")
        return ctx.repo_metadata(reproducible = False)
    sdk = ctx.path("apple-sdk")
    files = []
    if sdk.exists:
        if not sdk.get_child("SDKSettings.json").exists or not sdk.get_child("usr/lib/libSystem.tbd").exists:
            fail("The Apple SDK must contain SDKSettings.json and usr/lib/libSystem.tbd. Check the SDK path or strip_prefix.")
        files = _sdk_files(sdk.realpath)
    ctx.file("sdk_files.bzl", "SDK_FILES = " + repr(files) + "\n")

    # Use the bundle's driver options without clang expanding <CFGDIR> into a
    # machine-specific absolute path. These pinned configs contain plain tokens.
    cfg = ctx.read("bin/" + ctx.attr.triple + ".cfg")
    args = [arg.replace("<CFGDIR>", "${here}/bin") for line in cfg.split("\n") for arg in line.split(" ") if arg]
    if ctx.attr.sanitizer:
        # Keep the separately pinned sysroot, C++ headers and instrumented
        # runtimes at the relative paths used in the upstream add-on config.
        ctx.extract(ctx.path(ctx.attr.addon), output = "addon", stripPrefix = "elide-toolchain")
        ctx.symlink(archive.get_child("sysroot/" + ctx.attr.triple), "addon/sysroot/" + ctx.attr.triple)
        addon = ctx.path("addon")
        cfgdir = "share/elide-toolchain/sanitizers/"
        profile = ctx.attr.triple + "-" + ctx.attr.sanitizer
        args.extend([token for line in ctx.read(archive.get_child(cfgdir + profile + ".cfg")).split("\n") for token in line.split(" ") if token])
        addon_cfg = ctx.read(addon.get_child(cfgdir + profile + ".addon.cfg"))
        args.extend([flag.replace("<CFGDIR>/../../..", "${here}/addon") for line in addon_cfg.split("\n") for flag in line.split(" ") if flag])
        ctx.template("probe_cc", ctx.attr._wrapper, {"@DRIVER_FLAGS@": " ".join(['"' + arg + '"' for arg in args])})
        args.extend(["-shared-libsan", "-flto=thin", "-ffat-lto-objects", "-Wno-unused-command-line-argument", "-Wno-backend-plugin"])
    if darwin:
        args.extend(["-isysroot", "${here}/apple-sdk"])
    ctx.template("cc", ctx.attr._wrapper, {"@DRIVER_FLAGS@": " ".join(['"' + arg + '"' for arg in args])})
    ctx.file("target.bzl", "TRIPLE = " + repr(ctx.attr.triple) + "\n")
    ctx.symlink(ctx.attr._build, "BUILD.bazel")
    return ctx.repo_metadata(reproducible = not darwin or bool(ctx.attr.sdk_urls))

_cc_bundle = repository_rule(
    implementation = _cc_bundle_impl,
    attrs = {
        "archive": attr.label(mandatory = True),
        "addon": attr.label(),
        "sanitizer": attr.string(),
        "triple": attr.string(mandatory = True),
        "sdk_urls": attr.string_list(),
        "sdk_sha256": attr.string(),
        "sdk_strip_prefix": attr.string(),
        "_build": attr.label(default = "//tools/cc:toolchain.BUILD"),
        "_wrapper": attr.label(default = "//tools/cc:cc.sh.tpl"),
    },
)

def _llvm(ctx):
    sdk = None
    for mod in ctx.modules:
        for tag in mod.tags.darwin_sdk:
            if not mod.is_root or sdk != None:
                fail("The root module can specify one darwin_sdk")
            if not tag.urls or len(tag.sha256) != 64:
                fail("darwin_sdk requires archive URLs and a SHA-256 digest")
            sdk = tag
    for key, (platform, triple, sha) in ELIDE_TOOLCHAIN_BUNDLES.items():
        asset = "elide-toolchain-{}-{}.tar.xz".format(ELIDE_TOOLCHAIN, platform)
        urls = [
            "https://static.elideusercontent.com/toolchain/{}/{}".format(ELIDE_TOOLCHAIN, asset),
            "https://github.com/elide-dev/toolchain/releases/download/v{}/{}".format(ELIDE_TOOLCHAIN, asset),
        ]
        archive = "elide_toolchain_" + key + "_archive"
        http_archive(
            name = archive,
            urls = urls,
            sha256 = sha,
            strip_prefix = "elide-toolchain",
            build_file_content = 'exports_files(["BUILD.bazel"])',
        )
        apple_sdk = sdk if key == "darwin_arm64" else None
        _cc_bundle(
            name = "elide_toolchain_" + key,
            archive = "@" + archive + "//:BUILD.bazel",
            triple = triple,
            sdk_urls = apple_sdk.urls if apple_sdk else [],
            sdk_sha256 = apple_sdk.sha256 if apple_sdk else "",
            sdk_strip_prefix = apple_sdk.strip_prefix if apple_sdk else "",
        )
        if key == "linux_amd64":
            for sanitizer, digest in _SANITIZERS.items():
                addon = "elide_toolchain_linux_amd64_" + sanitizer + "_archive"
                http_file(
                    name = addon,
                    urls = [url.replace(".tar.xz", "-sanitizer-" + sanitizer + ".tar.xz") for url in urls],
                    sha256 = digest,
                    downloaded_file_path = sanitizer + ".tar.xz",
                )
                _cc_bundle(
                    name = "elide_toolchain_linux_amd64_" + sanitizer,
                    archive = "@" + archive + "//:BUILD.bazel",
                    addon = "@" + addon + "//file:" + sanitizer + ".tar.xz",
                    triple = triple,
                    sanitizer = sanitizer,
                )
            _cc_bundle(
                name = "elide_toolchain_linux_amd64_musl",
                archive = "@" + archive + "//:BUILD.bazel",
                triple = triple.replace("-gnu", "-musl"),
            )
    return ctx.extension_metadata(reproducible = True)

llvm = module_extension(
    implementation = _llvm,
    tag_classes = {
        "darwin_sdk": tag_class(attrs = {
            "urls": attr.string_list(mandatory = True),
            "sha256": attr.string(mandatory = True),
            "strip_prefix": attr.string(),
        }),
    },
)
