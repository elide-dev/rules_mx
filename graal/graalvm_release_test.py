"""Unpack the GraalVM release archive and check it as the Elide release smoke tests do."""

import os
import platform
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import zipfile


def run(*command, cwd=None):
    result = subprocess.run([str(arg) for arg in command], cwd=cwd, capture_output=True, text=True)
    output = result.stdout + result.stderr
    if result.returncode:
        raise SystemExit(f"{' '.join(map(str, command))} failed ({result.returncode}):\n{output}")
    return output


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def main(archive):
    with tempfile.TemporaryDirectory(prefix="graalvm release ") as temp:
        temp = Path(temp)
        with tarfile.open(archive) as bundle:
            bundle.extractall(temp, filter="tar")
        [home] = [path for path in temp.iterdir() if path.is_dir()]
        java = home / "bin/java"

        with zipfile.ZipFile(home / "lib/src.zip") as sources:
            for path in ("java.base/java/lang/Object.java", "jdk.graal.compiler/module-info.java"):
                check(path in sources.namelist(), f"Missing JDK module source {path}")
        with zipfile.ZipFile(home / "lib/svm/builder/objectfile.src.zip") as sources:
            check(any(path.endswith("/ObjectFile.java") for path in sources.namelist()), "Missing ObjectFile source")

        system = {"Linux": "linux", "Darwin": "darwin"}[platform.system()]
        arch = {"x86_64": "amd64", "aarch64": "aarch64", "arm64": "aarch64"}[platform.machine()]
        for suffix in ("clibraries", "builder/clibraries"):
            libraries = home / "lib/svm" / suffix / f"{system}-{arch}"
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

        run(home / "bin/native-image", "--version")
        run(home / "bin/native-image", "-cp", ".", "Hello", "hello", cwd=work)
        native = run(work / "hello")
        check("Hello from Substrate VM" in native, f"Unexpected native output:\n{native}")
        print(version.strip())
        print(native.strip())


if __name__ == "__main__":
    os.environ.pop("JAVA_TOOL_OPTIONS", None)
    main(sys.argv[1])
