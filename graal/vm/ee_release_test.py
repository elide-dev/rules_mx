"""Check the published checksum and exercise enterprise features from the packaged JDK."""

import hashlib
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import zipfile


def check_windows(home, work, cert_probe):
    java, javac = home / "bin/java.exe", home / "bin/javac.exe"
    image = home / "lib/svm/bin/native-image.exe"
    if 'ELIDE_GRAALVM="' not in (home / "release").read_text():
        raise ValueError("Missing enterprise release provenance")
    subprocess.run([java, cert_probe], cwd=work, check=True)
    subprocess.run([javac, "-d", work, cert_probe], cwd=work, check=True)
    for name, option in (("instrumented", "--pgo-instrument"), ("optimized", "--pgo=default.iprof")):
        result = subprocess.run([image, "-cp", ".", option, "-o", name, "CheckBlockedCerts"],
                                cwd=work, check=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        print(result.stdout)
        if name == "optimized" and "PGO: user-provided" not in result.stdout:
            raise ValueError("The optimized build did not consume its profile")
        subprocess.run([work / (name + ".exe")], cwd=work, check=True)
    if not (work / "default.iprof").stat().st_size:
        raise ValueError("Empty enterprise PGO profile")


def main(smoke, archive, checksum):
    archive, checksum = Path(archive).absolute(), Path(checksum).absolute()
    with archive.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    if checksum.read_text().split() != [digest, archive.name]:
        raise ValueError(f"Invalid checksum for {archive.name}")
    basename = archive.name.removesuffix(".tar.gz").removesuffix(".zip")
    platform = basename.rsplit("-", 2)[1:]
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp).resolve()
        home = work / basename
        if archive.suffix == ".zip":
            with zipfile.ZipFile(archive) as bundle:
                bundle.extractall(work)
        else:
            with tarfile.open(archive) as bundle:
                bundle.extractall(work, filter="data")
        if platform[0] == "macos":
            home = home / "Contents/Home"
        java = "bin/java.exe" if platform[0] == "windows" else "bin/java"
        for file in (java, "lib/modules", "lib/svm/builder/svm.jar"):
            payload = home / file
            if not payload.resolve(strict=True).is_relative_to(home) or not payload.is_file():
                raise ValueError(f"Archive does not contain a standalone {file}")
        if platform[0] == "windows":
            check_windows(home, work, Path(smoke).absolute().with_name("CheckBlockedCerts.java"))
            return
        subprocess.run(["bash", Path(smoke).absolute(), home, "-".join(platform), work / "smoke"], check=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
