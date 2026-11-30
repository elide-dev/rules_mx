"""Run upstream mx with the JDK selected during Bazel analysis."""

import os
from pathlib import Path
import runpy


if __name__ == "__main__":
    # The generated entry point lives at the root of the mx runfiles repository.
    java = Path(__file__).parent.parent / "{JAVA_KEY}"
    os.environ["JAVA_HOME"] = str(java.parent.parent)
    # The rules_python bootstrap sets PYTHONSAFEPATH for this interpreter. Do not pass it on to the
    # tools mx runs: a Python wrapper script, such as depot_tools' ninja, then cannot import the
    # modules next to it and fails, and mx only falls back to its own ninja when none is found.
    os.environ.pop("PYTHONSAFEPATH", None)
    runpy.run_path(str(Path(__file__).with_name("mx.py")), run_name="__main__")
