"""Build JUnit classes into a Native Image and run them, as `mx native-unittest` does.

Arguments: the Native Image launcher script, the classpath manifest written by
svm_native_unittest, optionally `--default-group`, then `--tests` followed by test
classes and optionally `--build-args` followed by additional image builder arguments.

The selected classes are grouped by their effective @NativeImageBuildArgs with the
JUNIT_SUPPORT helper. Each group becomes one `svmjunit` image, which then runs its
classes with `--run-explicit`.
"""

import base64
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys

def experimental(options):
    return ["-H:+UnlockExperimentalVMOptions", *options, "-H:-UnlockExperimentalVMOptions"]


def split_arguments(args):
    groups = {"--tests": [], "--build-args": []}
    current = None
    for arg in args:
        if arg == "--default-group" and current is None:
            continue
        if arg in groups:
            current = arg
        elif current is None:
            raise SystemExit(f"Unexpected argument: {arg}")
        else:
            groups[current].append(arg)
    return groups["--tests"], groups["--build-args"]


def run(command, **kwargs):
    print("+ " + " ".join(map(shlex.quote, map(str, command))), flush=True)
    return subprocess.run(command, **kwargs)


def main(launcher, manifest_path, *args):
    launcher = Path(launcher).absolute()
    runfiles = Path(os.environ.get("TEST_SRCDIR") or os.environ["RUNFILES_DIR"])
    manifest = json.loads(Path(manifest_path).read_text())
    tests, extra_build_args = split_arguments(args)
    if not tests:
        raise SystemExit("Select at least one test class with --tests")
    work = Path(os.environ.get("TEST_TMPDIR") or os.getcwd()).absolute()

    def resolve(paths):
        return os.pathsep.join(str(runfiles / path) for path in paths)

    selected = work / "svmjunit.tests"
    selected.write_text("\n".join(tests) + "\n")
    groups_file = work / "svmjunit.tests.build-args-groups.json"
    run(
        [
            runfiles / manifest["java"],
            "--enable-preview",
            "-cp",
            resolve(manifest["helper_classpath"]),
            "com.oracle.svm.junit.NativeImageBuildArgsSupport",
            selected,
            groups_file,
        ],
        check=True,
    )
    groups = json.loads(groups_file.read_text())
    if "--default-group" in args[: args.index("--tests")]:
        skipped = [test for group in groups if group["buildArgs"] for test in group["tests"]]
        if skipped:
            print("Skipping classes with custom @NativeImageBuildArgs: " + " ".join(skipped), flush=True)
        groups = [group for group in groups if not group["buildArgs"]]
    config = manifest.get("suite_config")
    if config is None:
        # Frozen snapshot for overlays produced before the suite exported its harness.
        config = json.loads(Path(__file__).with_name("svm_native_unittest_legacy.json").read_text())
    entries = []
    for index, files in enumerate(config["resources"]):
        root = work / f"resource-classpath-{index}"
        root.mkdir()
        for name, content in files.items():
            relative = Path(name)
            if relative.is_absolute() or ".." in relative.parts:
                raise ValueError(f"Invalid fixture path {name}")
            path = root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(base64.b64decode(content, validate=True))
        entries.append(root)
    classpath = os.pathsep.join(map(str, entries))
    suite_args = [classpath if option == "{resource_classpath}" else option for option in config["arguments"]]
    build_args = [
        "-ea",
        "-esa",
        "--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED",
        "--add-exports=java.base/jdk.internal.vm=ALL-UNNAMED",
        *suite_args,
        *extra_build_args,
    ]
    failures = []
    for index, group in enumerate(groups):
        directory = work / f"group-{index + 1}"
        directory.mkdir()
        tests_file = directory / "svmjunit.tests"
        tests_file.write_text("\n".join(group["tests"]) + "\n")
        print(f"Building a JUnit image with {group['buildArgs'] or 'no extra build arguments'} for: {' '.join(group['tests'])}", flush=True)
        run(
            [
                sys.executable,
                launcher,
                *build_args,
                *group["buildArgs"],
                "-cp",
                resolve(manifest["classpath"]),
                "--macro:junit=" + str(tests_file),
                *experimental(["-H:Path=" + str(directory)]),
            ],
            check=True,
            cwd=directory,
        )
        command = [directory / "svmjunit", "--verbose"]
        for test in group["tests"]:
            command += ["--run-explicit", test]
        # mx runs the image with JAVA_HOME set to the JDK it built with, and JDK tools on the
        # PATH of the CI hosts: JCmdTest runs $JAVA_HOME/bin/jcmd and JmxTest runs keytool.
        java_home = (runfiles / manifest["java"]).parents[1]
        environment = {
            **os.environ,
            "JAVA_HOME": str(java_home),
            "PATH": os.pathsep.join([str(java_home / "bin"), os.environ.get("PATH", "")]),
        }
        if run(command, cwd=directory, env=environment).returncode:
            failures.append(group["tests"])
    if failures:
        raise SystemExit("Failed image test runs: " + "; ".join(" ".join(tests) for tests in failures))


if __name__ == "__main__":
    main(*sys.argv[1:])
