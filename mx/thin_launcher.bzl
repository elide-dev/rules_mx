"""Compile the upstream GraalVM JNI launcher with its mx-resolved configuration."""

load("@rules_cc//cc:cc_binary.bzl", "cc_binary")

def mx_thin_launcher(name, srcs, platform_copts, **kwargs):
    linux = "@platforms//os:linux"
    macos = "@platforms//os:macos"
    common = [
        "-O3",
        "-pthread",
        "-Werror=undef",
        "-DCP_SEP=:",
        "-DDIR_SEP=/",
    ]
    if all([src.endswith(".c") for src in srcs]):
        # GR-35792 rewrote the launcher in C. It links only libc, so it needs no C++ runtime.
        copts = ["-std=gnu11"] + common + select({
            linux: platform_copts["linux"] + ["-fPIE"],
            macos: platform_copts["macos"],
            "//conditions:default": [],
        })
        linkopts = select({
            linux: ["-pthread", "-fPIE", "-pie", "-ldl"],
            macos: ["-pthread", "-ldl", "-framework", "CoreFoundation"],
            "//conditions:default": [],
        })
    else:
        copts = ["-std=c++17"] + common + select({
            # The launcher uses pthread directly. libc++ need not include pthread.h.
            linux: platform_copts["linux"] + ["-stdlib=libc++", "-include", "pthread.h"],
            macos: platform_copts["macos"] + ["-ObjC++"],
            "//conditions:default": [],
        })
        linkopts = select({
            linux: ["-pthread", "-ldl", "-stdlib=libc++", "-static-libstdc++", "-l:libc++abi.a"],
            macos: ["-pthread", "-ldl", "-framework", "Foundation"],
            "//conditions:default": [],
        })
    cc_binary(
        name = name,
        srcs = srcs,
        copts = copts,
        features = ["no_copts_tokenization"],
        linkopts = linkopts,
        target_compatible_with = select({linux: [], macos: [], "//conditions:default": ["@platforms//:incompatible"]}),
        deps = ["@rules_java//toolchains:jni"],
        **kwargs
    )
