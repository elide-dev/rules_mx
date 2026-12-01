"""Run the production add-on check on the Bazel-built versioned archives."""
from pathlib import Path
import subprocess
import sys
import tempfile


def main(script, ce, addon, config):
    with tempfile.TemporaryDirectory() as work:
        subprocess.run(["bash", script, ce, addon, Path(config).absolute().parent, Path(work) / "smoke"], check=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
