# An elide-dev/toolchain bundle (strip_prefix leaves bin/, lib/, include/ and sysroot/ at the root) as a C/C++ toolchain.
# `cc` (installed by the pinned repository extension) runs bin/clang, which loads the host triple's cfg: target, sysroot,
# compiler-rt, libunwind, libc++ and lld. The toolchain() registrations live in //tools/cc, so a bundle is
# fetched only when its platform is selected.
load("@rules_cc//cc:defs.bzl", "cc_toolchain")
load("@rules_cc//cc/private/toolchain:unix_cc_toolchain_config.bzl", "cc_toolchain_config")
load(":sdk_files.bzl", "SDK_FILES")
load(":target.bzl", "TRIPLE")

package(default_visibility = ["//visibility:public"])

DARWIN = TRIPLE.endswith("-darwin")

# Keep the SDK for building LLVM itself (libLLVM*.a, clang-tidy, Rust, etc.)
# out of compile and link action keys. The driver reads its triple's cfg.
filegroup(
    name = "bin",
    srcs = glob(
        [
            "bin/clang",
            "bin/clang-23",
            "bin/clang-cpp",
            "bin/ld.lld",
            "bin/ld64.lld",
            "bin/lld",
            "bin/llvm-ar",
            "bin/llvm-cov",
            "bin/llvm-dwp",
            "bin/llvm-libtool-darwin",
            "bin/llvm-nm",
            "bin/llvm-objcopy",
            "bin/llvm-objdump",
            "bin/llvm-profdata",
            "bin/llvm-strip",
            "bin/" + TRIPLE + ".cfg",
        ],
        allow_empty = True,
    ),
)

filegroup(
    name = "all_files",
    srcs = [
        "cc",
        ":bin",
    ] + SDK_FILES + glob(
        [
            "addon/include/**",
            "addon/lib/**",
            "addon/sysroot/**",
            "lib/clang/**",
            "lib/" + TRIPLE + "/**",
            "sysroot/" + TRIPLE + "/**",
            "include/*.h",
            "include/c++/**",
            "include/" + TRIPLE + "/c++/**",
        ],
        allow_empty = True,
    ),
)

cc_toolchain_config(
    name = "config",
    abi_libc_version = "darwin" if DARWIN else "musl" if TRIPLE.endswith("-musl") else "glibc_2.34",
    abi_version = "clang",
    compile_flags = [
        "-fstack-protector",
        "-Wall",
        "-fno-omit-frame-pointer",
    ],
    compiler = "clang",
    coverage_compile_flags = [
        "-fprofile-instr-generate",
        "-fcoverage-mapping",
        "-fcoverage-compilation-dir=.",
    ],
    coverage_link_flags = ["-fprofile-instr-generate"],
    cpu = "darwin_arm64" if DARWIN else "k8" if TRIPLE.startswith("x86_64") else "aarch64",
    # All accepted system headers are part of the selected toolchain.
    cxx_builtin_include_directories = [
        "%package(@@" + repository_name().lstrip("@") + "//)%/lib/clang",
        "%package(@@" + repository_name().lstrip("@") + "//)%/include",
        "%package(@@" + repository_name().lstrip("@") + "//)%/addon",
        "%package(@@" + repository_name().lstrip("@") + "//)%/sysroot",
    ] + ([
        "%package(@@" + repository_name().lstrip("@") + "//)%/apple-sdk",
    ] if DARWIN else [
        # BuildBuddy's self-hosted executors report the bundle's headers under their fixed absolute execroot, which
        # Bazel's header inclusion check otherwise rejects ("absolute path inclusion(s) found").
        "/buildbuddy-execroot/external/" + repository_name().lstrip("@") + "/" + directory
        for directory in [
            "addon",
            "lib/clang",
            "include",
            "sysroot",
        ]
    ]),
    dbg_compile_flags = ["-g"],
    host_system_name = TRIPLE,
    link_flags = [],
    # Links run through the C driver: C++ programs need libc++ named (static archives: pulled in only when used).
    link_libs = ["-lc++"] if DARWIN else [
        "-lc++",
        "-lc++abi",
        "-lm",
    ],
    opt_compile_flags = [
        "-g0",
        "-O2",
        "-D_FORTIFY_SOURCE=1",
        "-DNDEBUG",
        "-ffunction-sections",
        "-fdata-sections",
    ],
    opt_link_flags = [] if DARWIN else ["-Wl,--gc-sections"],
    supports_start_end_lib = not DARWIN,
    target_libc = "macosx" if DARWIN else "musl" if TRIPLE.endswith("-musl") else "glibc_2.34",
    target_system_name = TRIPLE,
    tool_paths = {
        "ar": "bin/llvm-libtool-darwin" if DARWIN else "bin/llvm-ar",
        "cpp": "bin/clang-cpp",
        "dwp": "bin/llvm-dwp",
        "gcc": "cc",
        "gcov": "bin/llvm-cov",
        "ld": "bin/ld.lld",
        "libtool": "bin/llvm-libtool-darwin",
        "llvm-cov": "bin/llvm-cov",
        "llvm-profdata": "bin/llvm-profdata",
        "nm": "bin/llvm-nm",
        "objcopy": "bin/llvm-objcopy",
        "objdump": "bin/llvm-objdump",
        "strip": "bin/llvm-strip",
    },
    toolchain_identifier = "elide-toolchain-" + TRIPLE,
    unfiltered_compile_flags = [
        "-no-canonical-prefixes",
        "-Wno-builtin-macro-redefined",
        "-D__DATE__=\"redacted\"",
        "-D__TIMESTAMP__=\"redacted\"",
        "-D__TIME__=\"redacted\"",
    ],
)

cc_toolchain(
    name = "cc_toolchain",
    all_files = ":all_files",
    ar_files = ":bin",
    as_files = ":all_files",
    compiler_files = ":all_files",
    dwp_files = ":bin",
    linker_files = ":all_files",
    objcopy_files = ":bin",
    strip_files = ":bin",
    toolchain_config = ":config",
)

filegroup(
    name = "llvm_nm",
    srcs = ["bin/llvm-nm"],
)

filegroup(
    name = "llvm_objdump",
    srcs = ["bin/llvm-objdump"],
)

filegroup(
    name = "target_config",
    srcs = ["bin/" + TRIPLE + ".cfg"],
)

filegroup(
    name = "llvm_backend_tools",
    srcs = [
        "bin/ld.lld",
        "bin/llc",
        "bin/lld",
        "bin/llvm-config",
        "bin/llvm-link",
        "bin/llvm-objcopy",
        "bin/opt",
    ],
)

exports_files([
    "bin/llvm-link",
    "cc",
])

exports_files(glob(["addon/share/elide-toolchain/sanitizers/*.addon.json", "probe_cc"], allow_empty = True) + ["bin/llvm-ar", "bin/llvm-nm", "bin/llvm-readelf"])
