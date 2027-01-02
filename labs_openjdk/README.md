# Building the SubstrateVM GC libraries

`@labs_openjdk` is the `substratevm-gcs` mx suite from the `elide-25.7.x` line of [elide-dev/labs-openjdk](https://github.com/elide-dev/labs-openjdk). It compiles HotSpot's Shenandoah and G1 collectors into the static libraries that Native Image links for `--gc=shenandoah` and G1. Bazel caches every object file, so a rebuild recompiles only the sources whose inputs changed. [Pinned source tree](https://github.com/elide-dev/labs-openjdk/tree/2309a00d69c59d95601ea236aca43c5a1c9449ca)

```sh
bazel build @labs_openjdk//:hotspot/libshenandoahgc-cr.a @labs_openjdk//:hotspot/libshenandoahgc-fastdebug-cr.a
bazel build @labs_openjdk//:SVM_SHENANDOAHGC @labs_openjdk//:SVM_G1GC
bazel build @labs_openjdk//:SVM_SHENANDOAHGC_GRAALVM_SUPPORT
```

`hotspot/ARCHIVE` builds one archive for the target platform. `hotspot/PROFILE/ARCHIVE` names a platform explicitly, for example `hotspot/linux_amd64/libg1gc-ur.a`. Each of the two collectors has product, notproduct, fastdebug and debug archives, with compressed (`-cr`) or uncompressed (`-ur`) references. `hotspot` itself exposes the product archives at mx's output paths, such as `linux-amd64/glibc/libshenandoahgc-cr.a`. The distribution TARs have the same members as mx's, apart from the musl and Cosmopolitan archives.

The Linux CE release includes both GC support distributions under `lib/svm`.

Point Native Image at an archive directory with `-H:CLibraryPath`. Select the debug level of the archive with `-H:ShenandoahDebugLevel` or `-H:G1DebugLevel`.

## Build a checkout

Set `RULES_MX_SUITE_LABS_OPENJDK` to a labs-openjdk checkout to build its sources with the checked-in overlay instead of the pinned archive:

```sh
bazel build --repo_env=RULES_MX_SUITE_LABS_OPENJDK=$HOME/workspace/labs-openjdk @labs_openjdk//:hotspot/libshenandoahgc-cr.a
```

Edits to existing sources take effect on the next build. When the checkout adds, removes or renames sources, or changes the suite's mx code, regenerate the overlay:

```sh
tools/generate-suite labs_openjdk $HOME/workspace/labs-openjdk
```

## How the build is derived

mx's `HotspotNativeProject` is a `NinjaProject` whose suite code computes, for each target, the sources of each collector, the include directories and the compiler flags of every debug level and reference mode. It writes them to a Ninja manifest. The exporter runs that manifest generator for each target platform of the registered C/C++ toolchains, with mx's GCC template standing in for the toolchain. It records the compile and archive edges instead of writing a file. Each archive becomes an `mx_ninja_archive` target. The target replays the recorded compile edges with Bazel's toolchain, so nothing about the HotSpot build is written down by hand. `--declared-only` leaves out `MUSL_NINJA_TOOLCHAIN`, which the suite registers only when it runs without the SDK suite.

The Bazel toolchain compiles with clang and a glibc 2.34 sysroot, where mx uses the host GCC. The archives are therefore not byte-identical to mx's. They have the same members and the same `extern "C"` interface. Their unresolved symbols differ only in the C library entry points: GCC 15 on a recent glibc host references `__isoc23_strtoll` and the fortified `__*_chk` variants. The Bazel archives reference the plain functions and so link against older glibc versions as well.

## Update the pin

Record the new commit, archive URL, SHA-256 and strip prefix in `source.json`. Then regenerate and check the overlay:

```sh
tools/generate-suite labs_openjdk
tools/generate-suite labs_openjdk --check
```

## Other mx suites

The lane is generic. A lane directory holds `source.json` and a `suite.json` naming the suite, its directory within the source tree, and extra `mx bazel-buildfile` options. `tools/generate-suite LANE` writes `LANE/SUITE.patch`. Declare the repository with the `mx_suite` extension:

```starlark
mx_suite = use_extension("@rules_mx//mx:suites.bzl", "mx_suite")
mx_suite.archive(
    name = "labs_openjdk",
    patches = ["@rules_mx//labs_openjdk:substratevm-gcs.patch"],
    pin = "@rules_mx//labs_openjdk:source.json",
)
use_repo(mx_suite, "labs_openjdk")
```

## Not covered yet

- Linux arm64 and macOS arm64. The overlay declares their archives, but they have been built on Linux x86-64 only so far.
- musl and musl-swcfi archives. The registered toolchain profiles are glibc and macOS.
- Shared libraries (`.so`), which the suite builds for debugging and reachability analysis.
- Windows.
