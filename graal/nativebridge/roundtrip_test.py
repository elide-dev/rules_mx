"""Run the two bridge processes in a writable directory for their Unix sockets."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile

if __name__ == "__main__":
    # The java_binary launcher runs JAVABIN when it is set. Bazel expands $(JAVA) relative to the
    # execroot, where external repositories sit under external/. In runfiles they are siblings
    # of the main repository, which is the working directory here.
    if javabin := os.environ.get("JAVABIN"):
        if javabin.startswith("external/"):
            javabin = os.path.join("..", javabin.removeprefix("external/"))
        os.environ["JAVABIN"] = str(Path(javabin).absolute())
    with tempfile.TemporaryDirectory(dir=os.environ.get("TEST_TMPDIR")) as workdir:
        subprocess.run(
            [str(Path(arg).absolute()) for arg in sys.argv[1:]],
            cwd=workdir,
            check=True,
            timeout=60,
        )
