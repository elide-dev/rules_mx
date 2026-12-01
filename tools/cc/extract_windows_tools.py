"""Copy the named symbol tools from the pinned LLVM distribution."""
from pathlib import Path, PurePosixPath
import shutil
import sys
import tarfile


def main(archive, outputs):
    with tarfile.open(archive) as llvm:
        members = {PurePosixPath(member.name): member for member in llvm}
        for output in map(Path, outputs):
            member = members[PurePosixPath("bin", output.name)]
            with llvm.extractfile(member) as source, output.open("wb") as destination:
                shutil.copyfileobj(source, destination)
            output.chmod(0o755)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
