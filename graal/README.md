# Building GraalVM

Bazel uses the Graal source pin by default. With `--config=dev`, it generates the BUILD graph from your sibling checkouts with mx and Gazelle. The shared suites have the same public labels in both modes. [Pinned source tree](https://github.com/elide-dev/graal/tree/75c9036ab4922abc3d35c014dc7bd2082de44f7b)

## Daily build and test

```sh
bazel build //graal/...
bazel test //graal/...
bazel test //graal/truffle:test
bazel query 'tests(//graal:test)'
```

`//graal:build` groups the SDK, Truffle, compiler, Wasm and Sulong build products. `//graal:test` groups their daily tests, including the SDK, Truffle and Native Bridge integration tests. Both groups pick up GraalJS and GraalPy when their live checkouts are present. Each component has `:build` and `:test`, and components with a launcher expose `:run`. Use `bazel query //graal/truffle:all` to list a component's entry points. The generated `@graal` labels let you select individual projects, distributions and test cases.

Request packaging or Native Image jobs explicitly. The `:release` target builds the JVM archive where one is available, and `:release_test` checks the unpacked release. Wasm and Sulong expose `:native_release` for their native archives. Use `--config=source-native-image` when building those archives or testing the combined Sulong release suite. Espresso's JVM installation is `//graal/espresso:install`.

## Work on sibling checkouts

Keep `rules_mx`, `graal`, and any `graaljs` and `graalpython` checkouts beside each other. Run Bazel from `rules_mx` with `--config=dev`. Bazel locates the sibling checkouts and selects the Elide processor toolchain and Labs JDK 25. Add `common --config=dev` to your local `user.bazelrc` to use the checkouts with plain `bazel` commands.

```sh
bazel run --config=dev //graal/graaljs:run -- -e 'print(6 * 7)'
bazel test --config=dev //graal/graalpy:test
bazel build --config=dev //graal/graalpy:release
bazel test --config=dev //graal/graalpy:release_test
```

Use a reverse-dependency query to find which daily tests depend on the Truffle API, including tests in GraalJS and GraalPy.

```sh
bazel query --config=dev 'kind(".*_test rule", rdeps(tests(//graal:test), @graal//truffle:com.oracle.truffle.api))'
```

Bazel generates BUILD files from mx and Gazelle on first use. Edits to existing source files flow directly into compilation and tests. File additions, removals, renames, and changes to mx suite metadata refresh the graph. After editing Java imports that change Gazelle’s dependency analysis, refresh it with `bazel fetch --config=dev --force --repo=@graal`. The checkouts need to match the Bazel input pins in `rules_mx`. CI qualifies Graal at `005aac7`, GraalJS at `d7f17a5`, and GraalPy at `11344f3`, the `elide-25.6.x` heads of the elide-dev forks.

The live GraalPy launcher uses Labs JDK 25 and bundles the standard library, GraalPy core library, headers, platform versions, and source-built zlib. The first two upstream zlib checks are individually selectable.

The GraalPy JVM standalone tarball bundles the pinned JDK, package-relative launchers, frozen bytecode from the upstream freezer, native POSIX and zlib support, and the C API extensions built with the upstream CMake project. `//graal/graalpy:release_test` extracts the archive into a path containing spaces and tests frozen imports, native modules, and upstream zlib checks.

The JVM archive uses a classpath launcher and compiles from the checked-in PEG parser. Native Image and GraalOS standalones, native bzip2 and LZMA, and the virtualenv seeder remain separate work.

For BuildBuddy, use `tools/buildbuddy test --config=dev --config=buildbuddy-rbe` with the same target labels. If your source checkouts live under a different parent, set `common:dev --repo_env=RULES_MX_CHECKOUTS=/path/to/parent` in `user.bazelrc`.

## Current coverage

| Suite | Native Bazel build | Test coverage |
| --- | --- | --- |
| SDK | All 29 declared projects. All 19 Java distributions produce JARs, including Polyglot, Native Bridge, JLine and Launcher Common. Three targets expose version and launcher resource layouts. The other five package the LLVM redistributions and the LLVM and musl Ninja and CMake toolchain layouts. | All 17 discovered upstream JUnit classes and the C and C++ toolchain probes. Runtime tests verify packaged version resources, JPMS module loading and JLine provider selection on JDK 21 and Labs JDK 25. |
| Truffle | All 69 declared projects and all 47 distribution labels, including JNI attach, both NFI backends, the shaded libraries, PolyBench and the JMH benchmarks. Bazel packages the multi-release Truffle API, SL language, SL launcher, Truffle compiler interface and HotSpot runtime as named modules. | 57 guest fixtures run independently. All 30 concrete SL JUnit classes run on the default runtime, including the four interpreter configurations of the upstream fixture runner. Nine TCK classes run on both runtimes. All 570 discovered JUnit classes in `TRUFFLE_TEST` have individual Bazel targets and are included in `harness_tests`. All 31 discovered NFI JUnit classes run on both libffi and Panama. The host-access tests run inside their JPMS test module. |
| Compiler | All 17 projects and all 20 distributions, including VM access, management, libgraal and its loader, and both JMH suites. | 21 compiler-tool JUnit classes, 19 shared-harness classes, four previously qualified compiler regressions and the last-tier compiled guest probe run by default. |
| Regex | All three projects and all five distributions, including Native Image metadata archives. | All 20 discovered upstream JUnit classes. |
| Tools | All 18 projects and all 29 distributions, including the Maven POMs, Native Image support TARs and platform-specific VisualVM support archive. The upstream warmup test project declares dependencies and has an empty source tree. | All 60 discovered JUnit classes. |
| Sandbox Toolchains | 8 of 31 projects and 11 of 31 distributions. The native and JVM musl launchers, their tool aliases, the Rust tool aliases and the Java distributions build from source. | The native and JVM compiler aliases each invoke the pinned SDK clang and compile a C object for stock x86-64 musl. |
| Sulong | 51 of 77 projects and 36 of 49 active distributions on Linux x86-64, including the Sulong core, native-mode and NFI JARs and the core header archive with its mx resource file list. The bootstrapping toolchain for building the LLVM language home includes the upstream Java compiler drivers, their aliases, the pinned LLVM SDK and JDK, and the Ninja and CMake descriptors. The native runtime and the versioned GraalVM LLVM intrinsics library build with their upstream CMake projects and the Sulong bootstrap compiler. The native-lib resource distribution packages the runtime library with its mx file list and digest. The Sulong native home combines the CMake descriptor, the native runtime and the LLVM C++ runtime installation. Its TAR preserves platform library aliases and includes an adjacent mx file list. Both Sulong standalone layouts and their release archives carry the generated bitcode runtime and the SDK LLVM toolchain. The header archive supports Linux and macOS. Its Windows variant requires the pthread project. | CI builds ten LLVM IR fixtures and 4,731 bitcode or native reference outputs from 1,086 additional cases. A separate test runs three reference programs and their bitcode against an upstream CMake build. The Polyglot discovery test reads the installed LLVM language options. The NWCC distribution includes the bitcode and reference executables for the 355 cases mx selects from its pinned source archive on Linux x86-64. The GCC parser torture distribution packages 1,545 bitcode cases selected by mx. Each case and variant has its own Bazel target. The bootstrap test extracts the distribution into a path containing a space, compiles bitcode and inspects the archived symbols. The JNI pipe test uses the upstream Java capture class and its C++ library to redirect both file descriptors. The native test distribution packages the pipe and callback libraries. CI loads both and invokes a callback through the installed library. The upstream `CaptureOutputTest` runs against the generated `SULONG_TEST` JAR and the selected JNI pipe library. Bazel also builds the shared harness, debug, internal, interop and LLIR generator projects. Their remaining JUnit configurations require additional upstream fixtures and runtime data. Running the upstream compiler API test also needs the Sulong runtime and bootstrap toolchain. |
| Wasm | All 15 projects and all 16 distributions, including the native and JVM standalone installations and release archives. | Gazelle emits 55 JUnit targets. The 53 individual classes in `@graal//wasm:qualified_tests` include OSR, tail calls, typed references, and C and WAT fixtures. The aggregate suite has its own label. `WasiOptionsSuite` also has a label. At the source pin, ten relative-mount cases return WASI `NOENT` for an absolute guest path where the suite expects success. Bazel builds each fixture with Emscripten or WABT and packages the upstream sidecars and test index. |
| Espresso | All 25 projects and all 24 distributions, including the GraalVM language and JVM support TARs. Bazel builds the language, JVMCI, the versioned Java I/O module patches, and all four Espresso C shared-library projects. The support directory carries the original source archives, including the multi-release Java I/O sources. The dynamically registered runtime resource JAR contains the filtered guest JDK and its generated Truffle service provider. The platform resource JAR carries the native libraries, their permissions and a SHA-256 hash over their contents and paths in sorted order. The GNU/Linux installation includes Eden. Darwin’s JVM shim links the static libraries selected by mx from the pinned guest JDK. | The packaging test checks release-specific class entries, installed JVM launch scripts, exported native JVM symbols, and all four dynamically registered interpreter benchmark JARs and their main classes. A second test boots a Java guest from the configured Labs JDK and constructs and calls a guest `ArrayList` through the Polyglot API. The JVM and native standalone tests each compile a source file with the packaged `bin/javac` and run it with the packaged `bin/java`. The `JAVA_POM` classpath includes Sulong’s native runtime through `LLVM_NATIVE_POM`. |
| Espresso Compiler Stub | Both projects and all three distributions. | The packaging test opens the compiler support TAR and checks corresponding classes and sources. |
| Web Image | All eight projects and all 12 distributions, including both Native Image macros. | `@graal//web-image:unit_tests` selects the four unit classes. The integration suites need an installed Web Image toolchain. |
| Espresso Shared | Both named modules, including the source-relocated `ESPRESSO_SVM` used by SubstrateVM. | The SubstrateVM compile exercises the relocated source API. |
| Visualizer | Both projects and both distributions. Gazelle generates 51 independently buildable Maven reactor modules for C1 Visualizer and Ideal Graph Visualizer. | The install test extracts both TARs, launches each application with the declared JDK and checks the help supplied by its NetBeans modules. |
| VM | The VM support TAR packages the upstream README and license texts. The GraalVM CE home of the Elide release configuration, without the Shenandoah libraries, and its release archive on Linux x86-64. See [Assemble GraalVM](#assemble-graalvm). | The release test unpacks the archive and checks `java -version`, libgraal as the default JVMCI compiler, the tracing agent and a Native Image executable. |
| SubstrateVM | All 72 projects and all 45 distributions, including the `SVM` builder JAR, its processors, staged modules, ObjectFile, Pointsto, Configure, JVMTI, JDWP, the foreign-function support, the Truffle runtime and native TCK permissions feature, GraalOS support, the libzstd decoder, the native builder helpers, the LLVM backend, the JUnit image support, the GraalVM support layout, the tutorial and benchmark projects, every test distribution, and the Native Image driver. The Windows `libjvm` replacement builds only for Windows targets. | 11 configuration and two driver test classes, seven hosted and 20 standalone Pointsto JVM test classes and one Graal test class on Labs JDK 25. `native_unittest` builds the default `mx native-unittest` group of `SVM_TESTS`, 129 classes, into a source-built JUnit image and runs it. Native Image smoke tests build and run executables, including the upstream resource test for JAR names containing spaces. |

Run `tools/graal-coverage --missing` for the full project and distribution inventory, or run `tools/graal-coverage --missing substratevm` to narrow it. Add `--active-only` to exclude roots explicitly deprecated or ignored by mx. At this pin those are the old `LLVM_POM` and the removed `SULONG_TEST_SUITES`. The audit compares upstream declarations with Bazel labels. CI builds and tests the migrated targets.

Build an individual Visualizer module with `bazelisk build @graal//visualizer:IdealGraphVisualizer/Data` or test both installations with `bazelisk test //graal:visualizer_install_test`. Each module packages offline with the pinned Maven distribution, JDK and SHA-256-locked Maven Central inputs. The package actions compile test sources and skip test execution, following the mx recipe. To refresh the lock after an upstream POM change, run both reactors’ Maven `-DskipTests package` commands against the same empty local repository, then run `tools/lock-netbeans-maven <repository>`.

The Espresso release file takes its Java and OS fields from the target JDK. The default source pin supplies the source revision, committer and timestamp for the imported suites. An archive override can supply its own JSON manifest through `graal.source(provenance = ...)`. Archives without commit metadata use mx’s archive convention of an empty `COMMIT_INFO`.

The SDK and Truffle slice generally targets Java 21. Shaded libraries compile at their declared releases, including the JDK 22 JLine overlay. Some SDK projects declare an older minimum while using newer APIs, including `java.io.Serial`. The libgraal API compiles as one unit because its packages depend on each other. Gazelle keeps project resources, processors and tests with their owning compilations and splits eligible source-only projects by package.

`--classpath-dists` follows same-suite distribution dependencies during Gazelle export. `mx_classpath_dist` exposes their constituent jars and combined JavaInfo. Platform-independent file layouts support literal contents and exact file references to another layout. The SDK version layouts exercise both operations. Select individual distributions for JAR assembly and JPMS descriptors with `--archive-dist DIST`. The Native Bridge closure uses this path. JAR assembly supports release-specific class overlays and compiles their JPMS descriptors against the classes visible at each release. Signing and publication remain separate migration work.

Truffle's eight declared processors run on the execution platform. Its DSL processor inspects javac internals that Turbine does not implement. The generator selects `--javac-only-processor truffle:TRUFFLE_DSL_PROCESSOR` for that distribution. Bazel runs javac once on affected projects, then extracts an interface jar containing the generated types for downstream compilation. Eligible Elide compilations keep their worker and ABI settings. For selected pinned Truffle projects the generator sets individual Error Prone checks to warning severity. Stock JavaBuilder reports the upstream diagnostics, including an unconditional recursive call in instrumentation’s `NearestNodesCollector`.

Each discovered SubstrateVM native JUnit class also has a `native_unittest.<fully qualified class>` target. Selecting one builds a test image for that class and uses the upstream Native Image build arguments. Run the allocation sampler with the command below.

```sh
tools/buildbuddy test --config=buildbuddy-rbe --config=labsjdk --config=elide-processors @graal//substratevm:native_unittest.com.oracle.svm.test.jfr.TestNativeGCAllocationSampleEvent
```

## Build the native toolchain launchers

Gazelle gets the Native Image main class, ordered classpath, module path and image options from the mx build task. Each image has its own Bazel target. The Bazel compilation mode controls debug information, so Linux and macOS generate the same overlay. Tool distributions expose individual files and preserve the aliases specified by mx when embedded in another archive. For discovery, Bazel fetches the LLVM and musl suite definitions at the revisions imported by Sandbox Toolchains. The JVM launcher distributions bundle the target Labs JDK and their ordered JARs alongside the executable. They can run after extraction without Bazel runfiles or a system JDK. The patched LLVM, musl and Rust bootstraps still need build rules.

The Espresso, Sulong and Wasm thin launchers use the SDK’s C++ JNI launcher. Gazelle gets the main module, Java class and installation paths from mx. Bazel compiles each executable with the registered C++ toolchain on Linux or macOS. The Wasm JVM standalone installs the JARs from mx’s resolved runtime classpath and a digest-pinned Labs JDK filtered by the upstream layout. The native standalone installs the source-built language library. Both use the release metadata of that JDK, matching an explicit mx `STANDALONE_JAVA_HOME`. CI unpacks each release archive and runs a guest with its installed launcher. The archive targets are addressable by both their suite declaration and their JDK-specific mx distribution name.

```sh
bazelisk query 'deps(@graal//sandbox-toolchains:SANDBOXED_MUSL_TOOLS_SWCFI, 2)'
tools/buildbuddy build --config=buildbuddy-rbe --config=source-native-image @graal//sulong:SULONG_NATIVE_TOOLS
tools/buildbuddy test --config=buildbuddy-rbe --config=source-native-image //graal:sandbox_launcher_test //graal:wasm_native_release_test //graal:wasm_jvm_release_test
tools/buildbuddy test --config=buildbuddy-rbe --config=labsjdk --config=elide-processors //graal:wasm_thin_launcher_test
```

The Wasm core JUnit launcher runs the source-built Graal compiler and Truffle runtime on the pinned Labs JDK. Bazel builds WABT 1.0.42 from the upstream source archive using the BCR’s native C++ targets. The tool accepts mx’s explicit feature flags, including features enabled by default in that release.

Sulong’s macOS bootstrap compiler uses the SDK declared by the Elide C/C++ toolchain. With Xcode 27 installed, select a compatible SDK such as macOS 26.4 through `SDKROOT` or a checksum-pinned `llvm.darwin_sdk` archive. The pinned Sulong linker cannot read the arm64e.x1 stubs in the macOS 27 SDK.

## Build a Sulong fixture

```sh
bazelisk build @graal//sulong:com.oracle.truffle.llvm.tests.irdebug.native/irdebug/controlFlow.ll
tools/buildbuddy build --config=buildbuddy-rbe @graal//sulong:com.oracle.truffle.llvm.tests.sulong.native/c/factorial.c.bitcode-O2
bazelisk query 'deps(@graal//sulong:com.oracle.truffle.llvm.tests.sulong.native/c/factorial.c, 1)'
tools/buildbuddy test --config=buildbuddy-rbe @graal//sulong:fixture_test/Os/vectorreduce.c
tools/buildbuddy test --config=buildbuddy-rbe @graal//sulong:fixture_test
```

The Linux x86-64 CMake fixtures have labels for a single variant, every variant of one source, and the whole mx project. The planner configures the upstream CMake project with the case list and settings from mx. Packed sources use batches of up to 64 cases per variant. GCC parser cases expose their included C sources as individual action inputs. It asks Ninja for each case’s compiler, linker and post-processing commands. Bazel caches those recipes and builds each installed output independently. The compiler comes from the pinned Graal LLVM SDK. The target headers, libraries and linker come from the Elide native toolchain.

The qualification test builds the three `sulong.Os.native` reference executables with the standard `rules_foreign_cc` CMake rule. It compares their output with the generated reference programs and with execution of the generated bitcode under the SDK’s `lli`. Running the upstream Sulong guest harness still requires its native runtime and distribution layouts. [BCR CMake and Ninja toolchains](https://registry.bazel.build/modules/rules_foreign_cc/0.17.0)

## Run SimpleLanguage

```sh
printf 'function main() { println(6 * 7); }\n' | bazelisk run @graal//truffle:sl -- --disable-launcher-output
bazelisk run --config=labsjdk @graal//truffle:sl -- path/to/program.sl
bazelisk query 'filter("sl[.]test[.]", tests(@graal//truffle/...))'
bazelisk test --config=elide-processors @graal//truffle:sl.test.Fibonacci @graal//truffle:sl.test.error.InvalidBreak
```

The launcher resolves its module path from the Bazel-built distributions and runs on the selected JDK. Each guest test checks upstream output or diagnostics with both values of `sl.UseBytecode`. Tests extract the JNI attach library into Bazel's test temporary directory and fail if loading it fails. The `sl` launcher uses the interpreter. Use `sl_jit` to select the Labs JDK and run with the source-built Graal compiler on its upgrade module path.

```sh
bazelisk build --config=elide-processors @graal//compiler:GRAAL
bazelisk run --config=elide-processors @graal//compiler:sl_jit -- path/to/program.sl
bazelisk test --config=elide-processors @graal//compiler:sl_compilation_test
```

The compiler requires Labs JDK 25.0.5.1+0 with JVMCI 25.6-b27, as specified in the pinned Graal tree. JavaBuilder uses that JDK for projects importing concealed JVMCI APIs, with strict dependencies, annotation processing and ABI extraction. Four upstream compiler diagnostics are reported as warnings. The distribution merges generated service providers and option descriptors into its JPMS descriptor. The compiled guest test also verifies the file origin of the loaded compiler module.

The archive action consumes Truffle registration markers, filters documentation snippets using the suite pattern, and assembles the Java 9 and 21 overlays. The pinned mx includes a fix for repeated module descriptor rendering so both releases retain singleton qualified exports and service providers.

## Run upstream JUnit tests

```sh
bazelisk query 'filter("sl_jit[.]tck[.]", tests(@graal//truffle/...))'
bazelisk test --config=elide-processors @graal//truffle:sl_jit.tck.IdentityFunctionTest
bazelisk test --config=elide-processors @graal//truffle:com.oracle.truffle.sl.test.com.oracle.truffle.sl.test.SLTestSuiteBytecodeCached
bazelisk test --config=elide-processors @graal//compiler:GR35581Test @graal//compiler:GR36613Test @graal//compiler:GR42688Test @graal//compiler:TruffleDirectCallNodeTest
```

Each JUnit label supports Bazel test filtering and writes JUnit XML. The TCK loads the SL provider from its distribution JAR and requires it through `-Dtck.language=sl`. At this source pin the TCK reports 16,564 cases per runtime. SL supplies no inline snippets, so `InlineExecutionTest` has zero cases. The SL JUnit suite reports 685 cases, including the 57 upstream programs in each of its four runner configurations.

## Truffle and compiler test distributions

```sh
bazelisk build --config=elide-processors @graal//truffle:TRUFFLE_TEST @graal//compiler:GRAAL_TEST
bazelisk test --config=elide-processors @graal//truffle:harness_tests @graal//compiler:harness_tests
bazelisk test --config=elide-processors @graal//compiler:jdk.graal.compiler.test.jdk.graal.compiler.annotation.test.TestAnnotationsOnTypes
bazelisk query 'kind(".*_test rule", filter("jdk[.]graal[.]compiler[.]test[.]jdk", @graal//compiler:*))'
```

Gazelle emits 570 Truffle and 1,678 compiler JUnit class targets. The Truffle suite runs the upstream JUnit classes with the mx subprocess command-file protocol so tests that fork a JVM can reuse the Bazel-selected classpath and JDK. The compiler selection exercises code generation, annotation evolution, vector-module loading, subprocesses and four SL compilation configurations. Choose any other generated class explicitly by label. The class targets carry the Bazel `manual` tag so the two explicit suites determine the default workload. Qualification of the remaining compiler classes is ongoing.

The shared compiler launcher puts the source-built `GRAAL` on the Labs JDK upgrade module path. It replaces `GRAAL_TEST_COMPILETIME` with `GRAAL_TEST_RUNTIME` on the test classpath and uses mx's JUnit module support for package access and test annotations. A small Java launcher reads the Bazel test environment and passes the exact Java command and target-platform HSDIS library to the upstream subprocess harness. This also works with the released Elide Python overlay, which preserves the native process environment when launching Java. The ten Truffle test projects share the packaged `TRUFFLE_TEST` classpath, including the shaded JCodings implementation and encoding tables.

Production and test Java compilations preserve method parameter names as mx does. The compiler regression corpus uses Labs javac with its Graal and Truffle processors and the upstream Java 24 source level. Error Prone checks are disabled on this test project because it intentionally contains pathological programs.

## SDK launchers and toolchain tests

```sh
bazelisk build --config=elide-processors @graal//sdk:JLINE3 @graal//sdk:LAUNCHER_COMMON
bazelisk build @graal//sdk:LLVM_TOOLCHAIN_FULL @graal//sdk:LLVM_TOOLCHAIN @graal//sdk:LLVM_NINJA_TOOLCHAIN
tools/buildbuddy test --config=buildbuddy-rbe //graal:sdk_toolchain_descriptors_test
bazelisk test --config=elide-processors @graal//sdk:org.graalvm.launcher.test.org.graalvm.launcher.test.LauncherTest @graal//sdk:org.graalvm.toolchain.test
bazelisk test //graal:launcher_modules_test
bazelisk test --config=labsjdk //graal:launcher_modules_test
```

The LLVM redistribution targets select the upstream checksum-pinned archive for the target platform. The filtered distribution applies the suite exclusions and adds the compiler-rt, license and patch inputs. The compatibility targets package each descriptor beside its pinned compiler payload. Run Ninja from the bundle directory or use that directory with `ninja -C`. Pass the packaged `toolchain.cmake` to CMake through `CMAKE_TOOLCHAIN_FILE`. Native Bazel compilation uses the registered Elide LLVM toolchain.

The SDK graph binds the published JLine 4.3.1 binary and source archives by the SHA-512 digests in the pinned suite. Separate actions relocate the sources and resources, apply Graal's patches, compile the base and JDK 22 projects, and assemble the multi-release JAR. JLine's explicit comparator type arguments and a `char` comparison in its `KeyParser` are reported as Error Prone warnings, because Bazel runs Error Prone on the shaded sources and mx does not. The launcher module test loads the exec provider on JDK 21 and additionally loads the foreign-function provider on Labs JDK 25. It also checks that Graal's patches removed the JNI provider from the default probe order. The C and C++ probes compile the upstream sources with the registered Elide LLVM toolchain and run both binaries, checking their output.

## Native Bridge

```sh
bazelisk build --config=elide-processors @graal//sdk:NATIVEBRIDGE @graal//sdk:NATIVEBRIDGE_LAUNCHER_RESOURCES
bazelisk test --config=elide-processors //graal/nativebridge/... //graal/nativebridge:native_isolate_test
tools/buildbuddy test --config=buildbuddy-rbe --config=native-image-linux //graal/nativebridge:native_isolate_test
bazelisk run --config=elide-processors //graal/nativebridge:benchmark -- external-isolation
```

The archive action uses mx's resolved membership, consumes the processor's JNI markers and merges their providers with ordinary service files. The execution JDK compiles the JPMS descriptors against the packaged dependencies. A module-layer test loads both providers through Java's ServiceLoader. The upstream test project checks expected processor diagnostics during compilation and runs the 18 methods in `BinaryOutputTest`.

The launcher uses the target JDK's JNI headers, the registered C++ toolchain and mx's OS-specific flags. Its resource target exposes the executable at `<os>/<arch>/launcher`. The round-trip tests use the upstream benchmark's generated factory and service implementation. They exercise a child JVM and a Native Image shared library, including in-process and cross-process calls, reference passing and marshalling. The shared library uses the registered Elide Native Image toolchain. Linux AMD64 CI runs this test in the existing Native Image step. macOS ARM64 uses the same targets. Other target platforms require compatible toolchains and separate qualification.

The benchmark accepts `no-isolation`, `internal-isolation` and `external-isolation`. Omitting the mode runs all three. The pinned benchmark includes a timing patch so a batch shorter than one millisecond still reports throughput.

## All Truffle projects

`@graal//truffle:all_projects` takes its dependencies directly from the pinned suite’s project inventory. CI builds this target so adding an upstream project without a Bazel label fails the build. Use an individual label to build, test or query a smaller part of the graph.

```sh
bazelisk build --config=elide-processors @graal//truffle:all_projects
bazelisk query 'labels(srcs, @graal//truffle:all_projects)'
bazelisk test --config=elide-processors //graal:truffle_distributions_test @graal//truffle:panama.GlobalNFITest
```

The distribution smoke test reads relocated ICU locale data and uses the assembled JMH JAR to list a generated benchmark. Each Panama test runs on the pinned Labs JDK with the JDK 22 multi-release implementation. The upstream SimpleTool test exercises SimpleLanguage and skips its JavaScript case when the JS language is absent.

## Truffle NFI

Bazel compiles the mx-pinned libffi 3.4.8 sources with the Elide C/C++ toolchain and links them into Truffle’s JNI library. The backend JAR contains the shared library, platform file list and hash that Truffle uses to extract it. The upstream tests receive their two fixture libraries through the declared `TRUFFLE_TEST_NATIVE` directory. Each JUnit class has its own target, including the callback round trip.

```sh
bazelisk build --config=elide-processors @graal//truffle:TRUFFLE_NFI_LIBFFI @graal//truffle:TRUFFLE_TEST_NATIVE
bazelisk test --config=elide-processors @graal//truffle:com.oracle.truffle.nfi.test.com.oracle.truffle.nfi.test.GlobalNFITest
```

## Truffle packaging

```sh
bazelisk build --config=elide-processors @graal//truffle:all_distributions
bazelisk test --config=elide-processors //graal:truffle_layout_test @graal//truffle:harness_tests
bazelisk build --config=elide-processors @graal//compiler:all_projects
```

Bazel lowers the native TARs and benchmark JARs from the pinned suite layout. The archive smoke test checks the packaged paths and runs the Fibonacci program extracted from `SL_BENCHMARKS`. Native archives contain the configured target's payload. The Linux configuration uses glibc.

## SubstrateVM builder

```sh
bazelisk build --config=elide-processors --config=labsjdk @graal//substratevm:SVM @graal//substratevm:support_distributions @graal//substratevm:test_distributions @graal//vm:VM_GRAALVM_SUPPORT
bazelisk test --config=elide-processors --config=labsjdk @graal//substratevm/... //graal:source_native_image_test
bazelisk build --config=elide-processors --config=labsjdk --output_groups=distribution @graal//substratevm:native-image.root
bazelisk test --config=source-native-image //graal:source_native_image_action_test @graal//substratevm:com.oracle.svm.with.space.test.com.oracle.svm.with.space.test.NativeImageResourceTest
bazelisk build --config=elide-processors --config=labsjdk @graal//substratevm:SVM_LLVM @graal//substratevm:SVM_GRAALVM_SUPPORT @graal//substratevm:JUNIT_SUPPORT
```

The builder uses the source-built Graal compiler and the relocated Espresso module. Bazel supplies option help files to javac's annotation processors through a declared source tree. The Native Image launcher uses the source-built driver, its generated JVM flags, the pinned Labs JDK and the Bazel C/C++ toolchain. The `source-native-image` profile registers this SDK as the `rules_graalvm` toolchain and selects Labs JDK 25 for both target and execution configurations. The action test exercises compilation as a Bazel build action. The SubstrateVM NFI and Truffle runtime support archives select individual inputs from Truffle’s LibFFI and header layouts. Native Image reads a symbol manifest next to each static library it can link. A Bazel action derives the manifests from `llvm-nm` and `llvm-objdump` output, as mx's static library symbol builders do: one for the SubstrateVM `libjvm.a` in `SVM_HOSTED_NATIVE`, and one per Labs JDK static archive in the launcher root. That root also contains the decoder-only `libzstd.a`, which images use to inflate compressed image-heap blobs, and the `zstd-jni` JAR that the builder uses to compress them.

The `com.oracle.svm.test` and `com.oracle.svm.truffle.test` classes run inside a Native Image under mx, so their per-class JVM labels are manual. On the pinned fork, `BundlePathMapTest` is also manual. Its class initializer loads every option descriptor, and `ShenandoahOptions` looks up `UnlockDiagnosticVMOptions` by its option name before that option's descriptor has been named, so the lookup fails when the Shenandoah descriptors load first (elide-dev/graal#257).

### Native unit tests

```sh
bazelisk test --config=elide-processors --config=labsjdk @graal//substratevm:native_unittest
```

`svm_native_unittest` follows `mx native-unittest`. The JUNIT_SUPPORT helper groups the selected classes by their `@NativeImageBuildArgs`. Each group becomes an `svmjunit` image, built with `--macro:junit` and the SubstrateVM test features, security providers, extra classpath directories and graph verification flags that the mx gate uses. The image then runs its classes with `--run-explicit`. The Native Image root contains the `junit` macro: its properties, JUNIT_SUPPORT, the mx JUnit harness, and JUnit and Hamcrest under the module names that mx gives them. The image classpath is `SVM_TESTS` without the distributions that the builder already provides.

`native_unittest` selects tests as the argument-less mx command does: the `SVM_TESTS` classes whose names contain `com.oracle.svm.test` or `com.oracle.svm.configure.test`, built into one image without the classes that need custom build arguments. At the pinned fork that is 129 classes and 332 test methods. mx ignores `URLProtocolTraceProcessorTest` there. `JCmdTest` is also left out: its `testVM` expects `jcmd VM.version` to name GraalVM, and the Native Image root is the Labs JDK rather than a GraalVM distribution. `GitHub1398` needs a multicast-capable network interface, which BuildBuddy's remote executors lack, so the test is tagged `no-remote-exec` and the `rbe` profile lets such actions run on the host. Use `svm_native_unittest` with explicit classes to build the custom groups.

### JVM unit tests

The hosted tests (`SVM_HOSTED_TESTS`, mx's `svm-invariants-tests` configuration), the standalone Pointsto tests (`STANDALONE_POINTSTO_TESTS`, `standalone-pointsto-unittest`) and the Graal tests use `svm_test_runner` launchers. They run on Labs JDK 25 with the source-built compiler on the upgrade module path. The launchers open JVMCI, compiler and GraalVM packages as mx's Graal unit test configuration does, and export the concealed packages that SubstrateVM projects require. Their classpath lists dependencies before the JARs that use them, as mx does, so ServiceLoader finds option descriptors in mx's order. `CheckSVMInvariants` receives every non-test SubstrateVM JAR and runs in the gate's `check_exclude_list` mode, with the named VM access modules on its module path. It is manual on the pinned fork: five reflection calls that the fork added, in `ZstdJni`, `ShenandoahFeature`, `MethodHandleInterpreterUtils` and `HostedPLTGOTConfiguration`, are missing from `VerifyReflectionUsage`'s exclude list. The Pointsto tests use the host VM access. The Espresso variant still needs qualification with the Espresso VM access implementation. `IsolatedSpeculationLogEncodingTest` is manual: no mx gate runs it, and on Labs JDK 25.0.5.1 JVMCI's speculation reason encoding differs from `IsolatedSpeculationLog`'s from the first byte.

### Platform-specific parts

- The LLVM backend (`SVM_LLVM`) compiles against the shadowed LLVM and JavaCPP JARs that mx downloads by URL. `graal/svm_inputs.json` pins them for Linux AMD64, Linux AArch64 and macOS AArch64, and a module extension fetches each one only when a build needs it. mx names the modules of the platform-specific JARs for the host it runs on, so `SVM_LLVM` requires them through a `select()`. On Linux x86-64 and AArch64 the source-built launcher installs the tool declared by mx and sets `llvm.bin.dir` to the checksum-pinned Elide toolchain. `//graal:source_native_image_llvm_test` builds and runs an LLVM-backend executable on Linux RBE. Sulong IR fixture actions also use Elide’s `llvm-link`. The Graal LLVM redistribution, guest runtime sources, and shadowed LLVM Java binding are still separate inputs. [LLVM consolidation](https://github.com/elide-dev/toolchain/issues/55)
- `SVM_GRAALVM_SUPPORT` packages the debug helpers, `SVM_HOSTED_NATIVE`, the reporter library, zstd-jni, the reachability metadata schema and the skills. On macOS AArch64 it also contains the pinned standalone `ld64.lld`.
- `com.oracle.svm.native.jvm.windows` is compatible only with Windows targets. The JVM function fallbacks use the pinned Windows x64 Labs JDK through `//tools:labs_runtime`.

## Assemble GraalVM

```sh
bazelisk build --config=source-native-image //graal/vm:graalvm_ce //graal/vm:release
bazelisk test --config=source-native-image //graal/vm:release_test
```

`//graal/vm:graalvm_ce` builds the GraalVM home. `//graal/vm:release` produces the mx-named archive. For a versioned distribution, supply the release version and build the archive and its SHA-256 sidecar together.

```sh
bazelisk build -c opt --config=source-native-image \
  --//graal/vm:release_version=25.6.0-elide.1 //graal/vm:release_files
```

`GRAALVM_CONFIG` in `tools/generate-graal` defines the mx components, imports and native images. It includes the WebImage backend and the `substratevm-gcs` suite from the pinned Labs OpenJDK sources.

The generator asks mx for the final GraalVM layout distribution of that selection with `mx bazel-graalvm`. Each layout entry becomes an input of the home: component JARs, extracted support layouts, links, `lib/jvm.cfg`, and the Native Image macros and bash launchers, whose contents come from mx's build tasks. `graalvm_jimage` links the jlinked JDK base from Labs JDK and the modules that mx selects, with mx's VM options, vendor version, synthesized targets of qualified exports, CDS archive and release metadata. The release file records the pinned source revision. `graalvm_jmod` adds libgraal to `jmods/java.base.jmod`. The Native Image launcher, libgraal and both agents are built with the source-built Native Image toolchain from the classpath, module path and arguments of mx's stage 1 macros, as mx builds them. That toolchain runs on Labs JDK rather than on mx's stage 1 GraalVM, so the images also receive the linked image's vendor version, and libgraal reads the compiler modules from the linked image. Add `-c opt` for the `-O2` images of an mx release build. As in a GraalVM home, the Native Image root installs the driver at `lib/graalvm/svm-driver.jar`, outside the builder module path, so images can put it on their own module path.

The archive includes distribution source ZIPs, linked module sources in `lib/src.zip`, and the G1 and Shenandoah libraries. Linux opt builds carry ThinLTO bitcode in the SVM static libraries. Linux x86-64 also packages separate musl archives for SVM and libffi. The VM assembly tracker covers the other release platforms and publication. [Release parity](https://github.com/elide-dev/rules_mx/issues/78)

## Select the Graal source

`graal/source.json` pins the default archive: its URL, SHA-256 and strip prefix. The `graal` module extension in `graal/extensions.bzl` fetches that archive as `@graal` and applies the overlays generated for it. The Labs JDK pin in `mx/labsjdk.json` follows `labsjdk-ce-latest` in the same tree's `common.json`.

A consuming root module can select another archive. Generate overlays for it first, because the BUILD files list each suite's sources, projects and distributions:

```sh
tools/generate-graal --archive "$URL" --sha256 "$SHA256" --strip-prefix "$PREFIX" --output path/to/overlays
```

```starlark
graal = use_extension("@rules_mx//graal:extensions.bzl", "graal")
graal.source(
    urls = [URL],
    sha256 = SHA256,
    strip_prefix = PREFIX,
    patches = ["//path/to/overlays:sdk.patch", ...],  # source fixes and generated suite overlays
)
use_repo(graal, "graal")
```

Only the root module may declare `graal.source()`. Without it, the extension uses `graal/source.json` and the checked-in overlays. The external inputs (`shaded_inputs.json`, `libffi.json`, the LLVM, musl, HSDIS and VisualVM pins) are generated into the same output directory. The repository rules in this module still read the rules_mx copies, so a different source must match them or supply its own repositories.

To move this repository to a new revision, record the archive and regenerate everything in place:

```sh
tools/generate-graal --archive "$URL" --sha256 "$SHA256" --strip-prefix "$PREFIX" --pin
tools/generate-graal --check
```

## Extending the graph

The generator exports the selected suites from mx and runs Gazelle once across the suite graphs. SDK, Truffle, compiler, Regex, Tools and Espresso Shared select their roots from the resolved suite inventory. Suites with dynamically registered product configurations can select just their declared roots and still retain the resolved dependencies. Suite-specific settings bind custom native actions, artifacts and test launchers.

Run `tools/generate-graal --check` to reproduce the checked-in patches and pins from the archive in `graal/source.json`. The generator downloads and verifies the archive itself and runs mx discovery in a temporary tree that contains only the copied suites. Add suite or external dependency bindings to `tools/generate-graal` as needed, regenerate, and inspect the BUILD diff. To try a revision before changing the pin, pass a checkout path or `--archive` to the generator, with `--output` pointing outside `graal/`. Make the archive pin, patches and regression tests part of the same change.

| Next checkpoint | Acceptance under Bazel |
| --- | --- |
| Truffle upstream gates | Qualify the remaining gate configurations, including broader optimized-runtime and platform coverage. |
| Tools upstream gates | Run the signature checks and qualify the test harness on the named module path. |
| Compiler test gates | Qualify more classes from the compiler distribution, including architecture-specific backends and VM-specific test configurations. |
| SubstrateVM gates | Run the remaining native unit test groups, the debug info tests, and qualify Windows. |
| Languages and tools | Complete the remaining Sulong, Wasm, Espresso, Visualizer and Sandbox Toolchains roots. Qualify each language installation with its upstream tests. |
| VM assembly | Add the Shenandoah libraries, source ZIPs and the macOS, Linux AArch64 and Windows homes. Run the component tests and corresponding mx gate equivalents from a clean Linux RBE build. |

The migration is complete when all GraalVM distributions can be built from source, their upstream test gates run, and their packaging and runtime behavior match the reference mx builds.

## API references

```sh
bazelisk test --config=apidocs //graal/apidocs:apidocs_test
bazelisk build --config=apidocs //graal/apidocs:sdk //graal/apidocs:truffle
bazelisk build --config=apidocs --//graal/apidocs:version=25.6.0-elide.1 --//graal/apidocs:source_ref="$SHA" //graal/apidocs:sdk
```

`//graal/apidocs:sdk` and `//graal/apidocs:truffle` render the GraalVM SDK and Truffle Java API references with [elide-dev/doclet](https://github.com/elide-dev/doclet), through rules_elide's `elide_apidocs`. Each produces a site directory (`<name>_site`) and a reproducible `<name>.tar.gz`. The SDK reference documents the packages of `org.graalvm.{collections,home,nativeimage,options,polyglot,word}`. The Truffle reference documents the projects of `mx truffle javadoc`: the SDK set, `com.oracle.svm.core.annotate` and the `com.oracle.truffle.api*` projects. As in mx, only packages with a `package-info.java` are documented, so the implementation packages are left out. `apidocs_test` checks both package sets.

Javadoc runs once per reference, in unnamed-module `-sourcepath` mode, over the source jars of the Bazel-built projects. The compile classpath of those projects supplies the classes that Truffle's annotation processors generate. `--config=apidocs` selects Labs JDK 25: the doclet needs JDK 25, and a GraalVM JDK fails with "package exists in another module". The targets are tagged `manual`, so `//...` skips them. JDK types link to the JDK 25 reference through the checked-in `graal/apidocs/jdk/element-list`. The sites and Maven JavaDoc classifiers use the same SHA-256-pinned release of `dev.elide:elide-doclet` from the Elide Maven repository (`@elide_doclet` in `MODULE.bazel`).

The `version` and `source_ref` build settings name the release. The version becomes the library version and the canonical base URL, `https://static.elideusercontent.com/graalvm/javadoc/<sdk|truffle>/<version>/`. elide-dev/graal's API reference workflow builds both references for each release tag and publishes them there.

The doclet cannot yet represent some Truffle comments, so the Truffle reference reports these as warnings and leaves the affected parts out: 86 external `{@snippet file=...}` examples, one `{@link}` to a type parameter and one malformed `@see`. Source links are off: the doclet's `{path}` is relative to the package root, not to the project directory in the Graal tree.


### Enterprise release archive

Build the EE archive and SHA-256 sidecar with the same release version as CE.

```sh
bazel build -c opt --config=source-native-image \
  --//graal/vm:release_version=25.6.0-elide.0 //graal/vm:ee_release_files
```

The target uses the pinned Oracle 25i6 EA.03 base for the target platform. It checks the GraalVM and JVMCI versions, relinks the fork's open modules with the enterprise modules, merges the native libraries and matching headers, checks enterprise linkage, and rebuilds the Native Image launcher.

## Stage a standalone language release

Each language checkout owns a positive integer in `ci/elide/maven-revision`. Increment it for each new language build on the same GraalVM release. Revision `1` on `25.7.0-elide.7` produces `25.7.0-elide.7.1`. GraalJS and GraalPy can use different revisions. Their Maven dependencies on GraalVM stay at the base version.

Use a dedicated rules_mx worktree. Place the matching GraalVM release sources in `$src/graal` and the language checkouts in `$src/graaljs` and `$src/graalpython`. From the rules_mx root, refresh the generated inputs for these sources and stage each repository separately.

```sh
out=$(mktemp -d)
tools/generate-graal "$src/graal" --peer "graal-js=$src/graaljs/graal-js" --peer "graalpython=$src/graalpython"
tools/build-graal-maven --checkouts "$src" --language graal-js --version 25.7.0-elide.7 --output "$out/js-repository"
tools/build-graal-maven --checkouts "$src" --language graalpython --version 25.7.0-elide.7 --output "$out/python-repository"
```

You can omit the unused peer and its checkout. Use a new output directory for each run. Configure Maven consumers with both the staged repository and the existing base repository.

For a portable GraalPy release, run the GraalPy command with `--collect-natives` and a ZIP output path on each supported platform. Run the staging command again with four `--native-bundle PLATFORM=ZIP` arguments for `linux-amd64`, `linux-aarch64`, `macos-aarch64`, and `windows-amd64`. Without those bundles, the staged resources cover the local platform only. The staging command does not upload artifacts.

Publish each verified tree under `gvm-elide/graaljs/<version>/` or `gvm-elide/graalpython/<version>/` in the Elide Maven repository. Check the file inventory against the base release before publishing. In particular, native bundles only add platform resources. Verify the GraalPy standard library separately. For a metadata-only revision with identical language sources, you can reuse the base release's verified JARs and stage the new POMs and checksums. Keep the original SHA-256 digests of the JARs in the release manifest and record the base release.
