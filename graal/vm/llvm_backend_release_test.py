"""Run the production add-on check on the Bazel-built versioned archives."""
from pathlib import Path
import subprocess
import sys
import tempfile


def main(script, ce, addon, config):
    with tempfile.TemporaryDirectory() as work:
        result = subprocess.run(["bash", script, ce, addon, Path(config).absolute().parent, Path(work) / "smoke"])
        if result.returncode:
            for report in Path(work).rglob("svm_err*.md"):
                print(report.read_text(), file=sys.stderr)
            result.check_returncode()


if __name__ == "__main__":
    main(*sys.argv[1:])
