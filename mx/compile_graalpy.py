"""Compile the staged Python libraries with the release GraalPy interpreter."""

import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from mx.pack_layout import _resource_metadata


def compile_resources(python, source, output):
    with TemporaryDirectory() as temp, ZipFile(source) as jar, ZipFile(output, "w") as result:
        root = Path(temp)
        env = dict(os.environ, XDG_CACHE_HOME=temp, PYTHONHASHSEED="0")
        env.pop("GRAALPY_BYTECODE_DSL_PYTHONPYCACHEPREFIX", None)
        updated = {}
        for category in ("libpython", "libgraalpy"):
            prefix = "META-INF/resources/" + category
            for name in jar.namelist():
                if name.startswith(prefix + "/") and not name.endswith("/"):
                    jar.extract(name, root)
            directory = root / prefix
            subprocess.run([
                python, "--experimental-options", "--python.DisableFrozenModules=true",
                "--python.PosixModuleBackend=java", "--python.CompressionModulesBackend=java",
                "--python.Sha3ModuleBackend=java", "--python.PyExpatModuleBackend=java",
                "--python.UnicodeCharacterDatabaseNativeFallback=false",
                "-E", "-B", "-S", "-m", "compileall", "-f", "-q", "--invalidation-mode",
                "checked-hash", "-s", directory, directory,
            ], check=True, env=env)
            caches = set()
            for module in directory.rglob("*.py"):
                folder = module.parent / "__pycache__"
                [compiled] = [p for p in folder.glob("*.pyc") if p.name.startswith(module.stem + ".graalpy")]
                caches.add(compiled)
            if not caches or caches != set(directory.rglob("*.pyc")):
                raise ValueError("Unexpected bytecode files in " + prefix)
            members = []
            for file in sorted(directory.rglob("*")):
                if not file.is_file():
                    continue
                name = file.relative_to(root).as_posix()
                if file in caches:
                    updated[name] = file.read_bytes()
                members.extend([name, file, "0644" if file in caches else "0755"])
            manifest, digest = prefix + ".files", prefix + ".sha256"
            _resource_metadata(root / manifest, root / digest, members)
            for name in (manifest, digest):
                updated[name] = (root / name).read_bytes()

        for entry in jar.infolist():
            if entry.filename not in updated:
                result.writestr(entry, jar.read(entry))
        for name, data in sorted(updated.items()):
            entry = ZipInfo(name)
            entry.external_attr = 0o100644 << 16
            result.writestr(entry, data, compress_type=ZIP_DEFLATED)


if __name__ == "__main__":
    compile_resources(*sys.argv[1:])
