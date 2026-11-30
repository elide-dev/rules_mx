"""Unpack the GraalVM release archive and check it as the Elide release smoke tests do."""

import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile


def run(*command, cwd=None):
    result = subprocess.run([str(arg) for arg in command], cwd=cwd, capture_output=True, text=True)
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


def main(archive):
    with tempfile.TemporaryDirectory(prefix="graalvm release ") as temp:
        temp = Path(temp)
        with tarfile.open(archive) as bundle:
            bundle.extractall(temp, filter="tar")
        [home] = [path for path in temp.iterdir() if path.is_dir()]
        java = home / "bin/java"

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
        # Exercise layer creation, extension and runtime linking with the shipped tools.
        for package, text in [("base", '"base"'), ("middle", 'base.Value.text() + "-middle"')]:
            source = work / package / "Value.java"
            source.parent.mkdir()
            source.write_text(f"package {package}; public class Value {{ public static String text() {{ return {text}; }} }}")
            run(home / "bin/javac", "-cp", ".", str(source), cwd=work)
            run(home / "bin/jar", "cf", package + ".jar", package + "/Value.class", cwd=work)
        native_image = home / "bin/native-image"
        run(native_image, "-cp", "base.jar", "-H:+UnlockExperimentalVMOptions",
            "-H:LayerCreate=libbase.nil,package=base", "-H:Name=libbase", "-H:-UnlockExperimentalVMOptions", cwd=work)
        jars = os.pathsep.join(["base.jar", "middle.jar"])
        run(native_image, "-cp", jars, "-H:+UnlockExperimentalVMOptions", "-H:LayerUse=libbase.nil",
            "-H:LayerCreate=libmiddle.nil,package=middle", "-H:Name=libmiddle", "-H:-UnlockExperimentalVMOptions", cwd=work)
        (work / "Layered.java").write_text(
            "public class Layered { public static void main(String[] args) { System.out.println(middle.Value.text()); } }"
        )
        run(home / "bin/javac", "-cp", jars, "-d", "app", "Layered.java", cwd=work)
        run(native_image, "-H:+UnlockExperimentalVMOptions", "-H:LayerUse=libmiddle.nil",
            "-H:-UnlockExperimentalVMOptions", "-cp", jars + os.pathsep + "app",
            "Layered", "layered", cwd=work)
        check(run(work / "layered", cwd=work).strip() == "base-middle", "Unexpected layered executable output")
        print(version.strip())
        print(native.strip())


if __name__ == "__main__":
    os.environ.pop("JAVA_TOOL_OPTIONS", None)
    main(sys.argv[1])
