"""Unpack the GraalVM release archive and check it as the Elide release smoke tests do."""

import ctypes.util
import os
import platform
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import zipfile


def run(*command, cwd=None, env=None):
    result = subprocess.run([str(arg) for arg in command], cwd=cwd, env=env, capture_output=True, text=True)
    output = result.stdout + result.stderr
    if result.returncode:
        if cwd and Path(command[0]).name == "native-image":
            reports = sorted(Path(cwd).glob("svm_err*.md"), key=lambda path: path.stat().st_mtime)
            if reports:
                output += "\n" + reports[-1].read_text()
        raise SystemExit(f"{' '.join(map(str, command))} failed ({result.returncode}):\n{output}")
    return output


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def main(archive, jdwp_script=None):
    with tempfile.TemporaryDirectory(prefix="graalvm release ") as temp:
        temp = Path(temp)
        if zipfile.is_zipfile(archive):
            with zipfile.ZipFile(archive) as bundle:
                bundle.extractall(temp)
        else:
            with tarfile.open(archive) as bundle:
                bundle.extractall(temp, filter="data")
        [home] = [path for path in temp.iterdir() if path.is_dir()]
        if (home / "Contents/Home").is_dir():
            home = home / "Contents/Home"
        if jdwp_script:
            subprocess.run(["bash", Path(jdwp_script).absolute(), home, temp / "jdwp"], check=True)
            return
        java = home / ("bin/java.exe" if os.name == "nt" else "bin/java")
        native_image = home / ("lib/svm/bin/native-image.exe" if os.name == "nt" else "bin/native-image")
        for filename in ("LICENSE.txt", "THIRD_PARTY_LICENSE.txt", "GRAALVM-README.md"):
            check((home / filename).stat().st_size > 0, f"Empty release file {filename}")

        with zipfile.ZipFile(home / "lib/src.zip") as sources:
            for path in ("java.base/java/lang/Object.java", "jdk.graal.compiler/module-info.java"):
                check(path in sources.namelist(), f"Missing JDK module source {path}")
        with zipfile.ZipFile(home / "lib/svm/builder/objectfile.src.zip") as sources:
            check(any(path.endswith("/ObjectFile.java") for path in sources.namelist()), "Missing ObjectFile source")

        system = {"Linux": "linux", "Darwin": "darwin", "Windows": "windows"}[platform.system()]
        arch = {"x86_64": "amd64", "AMD64": "amd64", "aarch64": "aarch64", "arm64": "aarch64"}[platform.machine()]
        for suffix in ("clibraries", "builder/clibraries"):
            libraries = home / "lib/svm" / suffix / f"{system}-{arch}"
            if system == "windows":
                for filename in ("jvm.lib", "jvm.lib.symbols", "libchelper.lib", "zstd.lib"):
                    check((libraries / filename).is_file(), f"Missing {filename} in {libraries}")
                continue
            check((libraries / "include/shenandoahGCStructs.h").is_file(), f"Missing Shenandoah header in {libraries}")
            for collector in ("shenandoahgc", "g1gc"):
                check((libraries / f"lib{collector}-cr.a").is_file(), f"Missing {collector} archive in {libraries}")

        version = run(java, "-version")
        check("GraalVM CE" in version, f"java -version does not name GraalVM CE:\n{version}")

        # The image defaults to the JVMCI compiler loaded from libjvmcicompiler.
        flags = run(java, "-XX:+PrintFlagsFinal", "-version")
        for flag in ("EnableJVMCI", "UseJVMCICompiler", "UseJVMCINativeLibrary"):
            check(any(line.split()[1:4] == [flag, "=", "true"] for line in flags.splitlines() if flag in line),
                  f"{flag} is not enabled by default")
        configuration = run(java, "-Djdk.graal.ShowConfiguration=info", "-version")
        check("loaded from a Native Image shared library" in configuration,
              f"The JVMCI compiler does not come from libgraal:\n{configuration}")
        compiled = run(java, "-XX:-TieredCompilation", "-Xbatch", "-XX:+UseJVMCICompiler",
                       "-Djdk.graal.ShowConfiguration=info", "-Xcomp", "-XX:CompileOnly=java.lang.String::hashCode", "-version")
        check("Native Image shared library" in compiled, f"libgraal did not compile with -Xcomp:\n{compiled}")

        work = temp / "hello world"
        work.mkdir()
        (work / "Hello.java").write_text(
            'public class Hello { public static void main(String[] args) { System.out.println("Hello from " + System.getProperty("java.vm.name")); } }\n'
        )
        run(home / "bin/javac", "Hello.java", cwd=work)
        jvm = run(java, "-cp", ".", "Hello", cwd=work)
        check("Hello from" in jvm, jvm)

        run(java, "-agentlib:native-image-agent=config-output-dir=agent-config", "-cp", ".", "Hello", cwd=work)
        check((work / "agent-config/reachability-metadata.json").is_file(), "The tracing agent wrote no configuration")

        run(native_image, "--version")
        run(native_image, "-cp", ".", "Hello", "hello", cwd=work)
        native = run(work / "hello")
        check("Hello from Substrate VM" in native, f"Unexpected native output:\n{native}")
        # Exercise layer creation, extension and runtime linking with the shipped tools.
        for package, text in [("base", '"base"'), ("middle", 'base.Value.text() + "-middle"')]:
            source = work / package / "Value.java"
            source.parent.mkdir()
            source.write_text(f"package {package}; public class Value {{ public static String text() {{ return {text}; }} }}")
            run(home / "bin/javac", "-cp", ".", str(source), cwd=work)
            run(home / "bin/jar", "cf", package + ".jar", package + "/Value.class", cwd=work)
        run(native_image, "-cp", "base.jar", "-H:+UnlockExperimentalVMOptions",
            "-H:LayerCreate=libbase.nil,package=base", "-H:Name=libbase", "-H:-UnlockExperimentalVMOptions", cwd=work)
        jars = os.pathsep.join(["base.jar", "middle.jar"])
        run(native_image, "-cp", jars, "-H:+UnlockExperimentalVMOptions", "-H:LayerUse=libbase.nil",
            "-H:LayerCreate=libmiddle.nil,package=middle", "-H:Name=libmiddle", "-H:-UnlockExperimentalVMOptions", cwd=work)
        (work / "Layered.java").write_text(
            "public class Layered { public static void main(String[] args) { System.out.println(middle.Value.text()); } }"
        )
        run(home / "bin/javac", "-cp", jars, "-d", "app", "Layered.java", cwd=work)
        # Match substratevm/src/native-image-tests/sl-layer/run.sh. The Linux
        # base layer resolves SHA256 from the system library at the final link.
        link = []
        if system == "linux":
            # RBE images may only have the versioned runtime library.
            library = ctypes.util.find_library("crypto")
            flag = f"-l:{library}" if library else "-lcrypto"
            link = ["-H:NativeLinkerOption=-Wl,--no-as-needed", f"-H:NativeLinkerOption={flag}"]
        run(native_image, "-H:+UnlockExperimentalVMOptions", "-H:LayerUse=libmiddle.nil", *link,
            "-H:-UnlockExperimentalVMOptions", "-cp", jars + os.pathsep + "app",
            "Layered", "layered", cwd=work)
        library_path = {"darwin": "DYLD_LIBRARY_PATH", "win32": "PATH"}.get(sys.platform, "LD_LIBRARY_PATH")
        runtime_env = {**os.environ, library_path: os.pathsep.join([str(work), os.environ.get(library_path, "")])}
        check(run(work / "layered", cwd=work, env=runtime_env).strip() == "base-middle", "Unexpected layered executable output")
        print(version.strip())
        print(native.strip())


if __name__ == "__main__":
    os.environ.pop("JAVA_TOOL_OPTIONS", None)
    main(*sys.argv[1:])
