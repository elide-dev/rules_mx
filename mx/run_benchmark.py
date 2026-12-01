"""Run a Bazel-built JMH jar through mx, retaining the upstream JSON result format."""

import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

from python.runfiles import runfiles


def main(mx_key, jar_key, suite, benchmark, *jmh_args):
    files = runfiles.Create()
    mx, jar = (Path(files.Rlocation(key)).absolute() for key in (mx_key, jar_key))
    caller = Path(os.environ.get("BUILD_WORKING_DIRECTORY", os.getcwd()))
    result = caller / os.environ.get("MX_BENCHMARK_RESULTS", "bench-results.json")
    revision = os.environ.get("GITHUB_SHA")
    if not revision and shutil.which("git"):
        git = subprocess.run(["git", "rev-parse", "HEAD"], cwd=caller, capture_output=True, text=True)
        revision = git.stdout.strip() if git.returncode == 0 else None
    options = ["--extras", "source-revision:" + revision] if revision else []
    with tempfile.TemporaryDirectory() as scratch:
        subprocess.run([
            mx, "-p", mx.parent, "benchmark", "jmh-jar:" + benchmark, "--results-file", result, "--tracker", "none", *options,
            "--", "--jmh-name", suite, "--jmh-jar", jar, "--", *jmh_args,
        ], cwd=scratch, env={**os.environ, "MX_ALT_OUTPUT_ROOT": scratch}, check=True)
    print(result)


if __name__ == "__main__":
    main(*sys.argv[1:])
