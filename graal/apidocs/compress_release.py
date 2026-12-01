"""Recompress a Bazel-rendered gzip tar as a zstd release artifact."""

import gzip
from pathlib import Path
import shutil
import subprocess
import sys


def main(zstd, source, output):
    with gzip.open(source, "rb") as tar, Path(output).open("wb") as dest:
        with subprocess.Popen([zstd, "-q", "-c", "-T1"], stdin=subprocess.PIPE, stdout=dest) as process:
            with process.stdin:
                shutil.copyfileobj(tar, process.stdin, 1024 * 1024)
            if process.wait():
                raise SystemExit("Failed to compress " + source)
    subprocess.run([zstd, "-q", "-t", output], check=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
