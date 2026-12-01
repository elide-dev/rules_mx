"""Relink Oracle's enterprise JDK with the open modules and runtime from the CE release."""

import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import sys
import zipfile
from tempfile import TemporaryDirectory

from mx.pack_layout import _write_tree_archive


def unpack(archive, directory):
    directory.mkdir()
    if archive.suffix == ".zip":
        with zipfile.ZipFile(archive) as bundle:
            bundle.extractall(directory)
    else:
        subprocess.run(["tar", "-xzf", archive, "-C", directory], check=True)
    [root] = directory.iterdir()
    home = root / "Contents/Home" if (root / "Contents/Home").is_dir() else root
    return root, home


def assemble(ce_archive, base_archive, helper_file, output, work):
    spec = importlib.util.spec_from_file_location("graal_release", helper_file)
    release = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(release)
    ce_root, ce = unpack(ce_archive, work / "ce")
    root, ee = unpack(base_archive, work / "oracle")
    ce_release, base_release = release.read_release(ce), release.read_release(ee)
    if (ce_release["GRAALVM_VERSION"] != base_release["GRAALVM_VERSION"]
            or release.jvmci_tag(ce_release) != release.jvmci_tag(base_release)):
        raise ValueError("The CE and Oracle release versions or JVMCI revisions differ")

    # Oracle's enterprise modules reference both the compiler and the fork's SDK.
    # Link those modules into one image before checking the closed-source consumers.
    modules = subprocess.check_output([ee / "bin/java", "--list-modules"], text=True)
    selected = work / "jmods"
    selected.mkdir()
    for module in release.LINKED_SOURCES.values():
        shutil.copy2(ce / "jmods" / (module + ".jmod"), selected)
    linked = work / "linked"
    subprocess.run([
        ee / "bin/jlink", "--module-path", os.pathsep.join(map(str, [selected, ee / "jmods"])),
        "--add-modules", ",".join(line.split("@")[0] for line in modules.splitlines()),
        "--output", linked,
    ], check=True)
    shutil.copy2(linked / "lib/modules", ee / "lib/modules")
    shutil.copytree(selected, ee / "jmods", dirs_exist_ok=True)
    subprocess.run([ee / "bin/java", "-Xshare:dump", "-Xmx128M"], check=True)

    tools_dir = work / "graal/ci/elide"
    tools_dir.parent.mkdir(parents=True)
    if os.name == "nt":
        shutil.copytree(helper_file.parent, tools_dir)
    else:
        tools_dir.symlink_to(helper_file.parent)
    release.install_blocked_certs(str(work / "graal"), str(ee))
    flags = release.read_driver_flags(ee)
    replaced, enterprise = release.overlay_jars(ce, ee)
    release.add_fork_files(ce, ee)
    for directory in ("lib/svm/clibraries", "lib/svm/builder/clibraries"):
        for header in (ce / directory).rglob("*.h"):
            destination = ee / header.relative_to(ce)
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(header, destination)
    release.merge_driver_flags(ee, flags)
    release.link_check(str(work / "graal"), str(ee), replaced, enterprise)
    release.rebuild_launcher(str(ee))

    revision = next(item.split(":", 1)[1] for item in ce_release["SOURCE"].split() if item.startswith("compiler:"))
    version = ce_root.name.removeprefix("graalvm-ce-").rsplit("-", 2)[0]
    with (ee / "release").open("a") as stream:
        stream.write(f'\nELIDE_GRAALVM="{version} graal:{revision} base:jdk-25i6-25.0.5.1-ea.03"\n')
    # Archive the assembled tree in this action. A later sandbox presents tree
    # artifact inputs as links into the execroot on local executors.
    prefix = Path(output.name.removesuffix(".tar.gz").removesuffix(".zip"))
    _write_tree_archive(root, output, prefix)


if __name__ == "__main__":
    with TemporaryDirectory() as temporary:
        assemble(*(Path(arg).absolute() for arg in sys.argv[1:]), Path(temporary))
