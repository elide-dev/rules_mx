"""Check the published checksum and exercise enterprise features from the packaged JDK."""

import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile


def main(smoke, archive, checksum):
    archive, checksum = Path(archive).absolute(), Path(checksum).absolute()
    with archive.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if checksum.read_text().split() != [digest, archive.name]:
        raise ValueError(f"Invalid checksum for {archive.name}")
    platform = archive.name.removesuffix(".tar.gz").rsplit("-", 2)[1:]
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        subprocess.run(["tar", "-xzf", archive, "-C", work], check=True)
        home = work / archive.name.removesuffix(".tar.gz")
        if platform[0] == "macos":
            home = home / "Contents/Home"
        subprocess.run(["bash", Path(smoke).absolute(), home, "-".join(platform), work / "smoke"], check=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
