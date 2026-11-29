"""Copy a jmod out of a linked GraalVM image and add native libraries to it, as mx's JmodModifier does."""

import shutil
import sys
import tarfile
import zipfile


def main():
    image, member, output, *libraries = sys.argv[1:]
    with tarfile.open(image) as archive:
        [entry] = [m for m in archive.getmembers() if m.name.partition("/")[2] == member]
        with archive.extractfile(entry) as source, open(output, "wb") as target:
            shutil.copyfileobj(source, target)
    with zipfile.ZipFile(output, "a", compression=zipfile.ZIP_DEFLATED) as jmod:
        for library in libraries:
            jmod.write(library, "lib/" + library.rpartition("/")[2])


if __name__ == "__main__":
    main()
