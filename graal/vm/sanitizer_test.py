"""Exercise packaged static archives in machine-code and ThinLTO modes on Linux."""

import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tarfile
import tempfile


def main(mode, source, compiler, checker, *jvm):
    source = Path(source).absolute()
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        with tarfile.open(source) as archive:
            archive.extractall(work, filter="data")
        bindir = work / "tools/bin"
        bindir.mkdir(parents=True)
        cc = bindir / f"x86_64-unknown-linux-gnu-{mode}-clang"
        # The release probe selects machine code or ThinLTO when invoking this driver.
        # The underlying driver resolves its own declared toolchain next to its path.
        cc.write_text("#!/bin/sh\nexec " + shlex.quote(os.path.abspath(compiler)) + ' "$@"\n')
        cc.chmod(0o755)
        subprocess.run(["bash", Path(checker).absolute(), mode, bindir.parent,
                        work / source.name.removesuffix(".tar.xz"), work / "probe"], check=True)

        if jvm:
            manifest, checker = map(Path, jvm)
            runtime = json.loads(manifest.read_text())
            # Present the upstream check with the matching distribution classpath in mx layout.
            dists = work / "mx/sdk/dists"
            dists.mkdir(parents=True)
            for i, jar in enumerate(map(Path, runtime["jars"])):
                (dists / f"{i:04d}-{jar.name}").symlink_to(jar.absolute())
            env = dict(os.environ, JAVA_HOME=str(Path(runtime["java"]).absolute().parent.parent))
            subprocess.run([sys.executable, checker.absolute(), bindir.parent,
                            work / source.name.removesuffix(".tar.xz"), work / "mx"], env=env, check=True)


if __name__ == "__main__":
    main(*sys.argv[1:])
