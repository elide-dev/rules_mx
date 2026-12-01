"""Check the published checksum and exercise enterprise features from the packaged JDK."""

import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile
import tarfile


def main(smoke, archive, checksum):
    archive, checksum = Path(archive).absolute(), Path(checksum).absolute()
    with archive.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if checksum.read_text().split() != [digest, archive.name]:
        raise ValueError(f"Invalid checksum for {archive.name}")
    platform = archive.name.removesuffix(".tar.gz").rsplit("-", 2)[1:]
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp).resolve()
        with tarfile.open(archive) as bundle:
            bundle.extractall(work, filter="data")
        home = work / archive.name.removesuffix(".tar.gz")
        if platform[0] == "macos":
            home = home / "Contents/Home"
        for file in ("bin/java", "lib/modules", "lib/svm/builder/svm.jar"):
            payload = home / file
            if not payload.resolve(strict=True).is_relative_to(home) or not payload.is_file():
                raise ValueError(f"Archive does not contain a standalone {file}")
        subprocess.run(["bash", Path(smoke).absolute(), home, "-".join(platform), work / "smoke"], check=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
