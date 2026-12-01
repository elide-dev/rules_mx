"""Validate the native distributions with the fork's release checker and archive them."""

import hashlib
from pathlib import Path
import runpy
import sys
import tarfile
import tempfile


def main(validator, version, mode, manifest, archive_path, checksum_path, ar, nm, readelf, svm, *jars):
    archive_path = Path(archive_path)
    root_name = archive_path.name.removesuffix(".tar.xz")
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        tools = work / "toolchain"
        (tools / "bin").mkdir(parents=True)
        for tool in map(Path, (ar, nm, readelf)):
            (tools / "bin" / tool.name).symlink_to(tool.resolve(strict=True))
        metadata = tools / "share/elide-toolchain/sanitizers"
        metadata.mkdir(parents=True)
        (metadata / (mode + ".addon.json")).symlink_to(Path(manifest).resolve(strict=True))
        assemble = runpy.run_path(validator)["assemble"]
        assemble(version, mode, tools, work, Path(svm), list(map(Path, jars)))
        root = work / root_name
        with tarfile.open(archive_path, "w:xz") as archive:
            for path in sorted(root.rglob("*")):
                if path.is_file():
                    entry = tarfile.TarInfo(path.relative_to(work).as_posix())
                    entry.size = path.stat().st_size
                    with path.open("rb") as stream:
                        archive.addfile(entry, stream)
    with archive_path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    Path(checksum_path).write_text(f"{digest}  {archive_path.name}\n")


if __name__ == "__main__":
    main(*sys.argv[1:])
