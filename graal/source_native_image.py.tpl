"""Run the source-built Native Image driver with the Bazel-selected JDK and C compiler."""

import os
from pathlib import Path
import subprocess
import sys


def main():
    runfiles = Path(__file__).absolute().parents[2]
    root = runfiles / {SVM_ROOT}
    if os.name == "nt":
        # HotSpot uses a MAX_PATH buffer to derive the DLL directory from jvm.dll.
        # Resolve the runfiles junction to the assembled JDK's shorter execroot path.
        root = (root / "bin/java.exe").resolve(strict=True).parent.parent
        for dll in ("bin/java.dll", "bin/server/jvm.dll"):
            if not (root / dll).is_file():
                sys.exit(f"Missing {dll} in the assembled Windows JDK at {root}")
        os.environ["_ALT_JAVA_HOME_DIR"] = str(root)
    java = root / ("bin/java.exe" if os.name == "nt" else "bin/java")
    compiler = runfiles / {CC}
    builder = root / "lib/svm/builder"
    upgrade = root / "lib/jvmci"
    modules = os.pathsep.join(str(path) for path in [root / "lib/graalvm/svm-driver.jar", builder, root / "lib/truffle", upgrade / "nativeimage.jar", upgrade / "nativeimage-libgraal.jar", upgrade / "collections.jar", upgrade / "word.jar"])
    if cwd := os.environ.get("BUILD_WORKING_DIRECTORY"):
        os.chdir(cwd)
    elif compiler.is_relative_to(Path.cwd()):
        # In a Bazel action, name the compiler relative to the execution root. The absolute path
        # differs between sandboxes, and a layered image build requires the C compiler path of
        # the previous layer.
        compiler = compiler.relative_to(Path.cwd())
    args = sys.argv[1:]
    if not any(arg in {"--version", "--help", "--help-extra"} for arg in args):
        args = [
            "-H:+UnlockExperimentalVMOptions",
            "-H:CCompilerPath=" + str(compiler),
            # Bazel selects the pinned compiler. The driver probes for GCC or Apple Clang.
            "-H:-CheckToolchain",
            "-H:-UnlockExperimentalVMOptions",
            *args,
        ]
    if llvm_config := {LLVM_CONFIG}:
        args = ["-J-Dllvm.bin.dir=" + str((runfiles / llvm_config).parent), *args]
    flags = (builder / "driver-exports").read_text().splitlines()
    command = [
        str(java),
        *flags,
        "-Dnative-image.root=" + str(root),
        "--upgrade-module-path", os.pathsep.join(str(upgrade / jar) for jar in ["graal.jar", "graal-management.jar"]),
        "--module-path", modules,
        "--enable-native-access=org.graalvm.nativeimage.driver,org.graalvm.nativeimage.builder,org.graalvm.nativeimage",
        "--module", "org.graalvm.nativeimage.driver/com.oracle.svm.driver.NativeImage",
        *args,
    ]
    if os.name == "nt":
        # The Windows C runtime exec shim does not wait for the child.
        sys.exit(subprocess.run(command).returncode)
    os.execv(java, command)


if __name__ == "__main__":
    main()
