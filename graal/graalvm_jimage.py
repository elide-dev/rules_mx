"""Link a GraalVM JDK image from Labs JDK and module JARs, as mx's jlink_new_jdk does."""

import argparse
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile


def _run(*command, **kwargs):
    return subprocess.run([str(arg) for arg in command], check=True, **kwargs)


def _jmod_contents(jar, directory, feature):
    """Explode a module JAR as mx's jmod input: the selected release, no services or versions."""
    with zipfile.ZipFile(jar) as archive:
        archive.extractall(directory)
    versions = directory / "META-INF" / "versions"
    if versions.is_dir():
        for release in sorted((int(p.name) for p in versions.iterdir() if p.name.isdigit())):
            if release <= feature:
                shutil.copytree(versions / str(release), directory, dirs_exist_ok=True)
        shutil.rmtree(versions)
    shutil.rmtree(directory / "META-INF" / "services", ignore_errors=True)
    if not (directory / "module-info.class").is_file():
        raise SystemExit(f"{jar} has no module descriptor for release {feature}")


def _create_jmod(java_home, name, classes, output, platform):
    """Create a jmod that also carries the commands and legal notices of the JDK module it replaces."""
    command = [java_home / "bin/jmod", "create", "--class-path", classes, "--target-platform", platform]
    original = java_home / "jmods" / (name + ".jmod")
    if original.is_file():
        with zipfile.ZipFile(original) as archive:
            for folder, option in (("bin", "--cmds"), ("legal", "--legal-notices")):
                members = [m for m in archive.namelist() if m.startswith(folder + "/")]
                if members:
                    extracted = classes.parent / (classes.name + "." + folder)
                    archive.extractall(extracted, members)
                    command += [option, extracted / folder]
    _run(*command, output)


def _qualified_exports(java_home, jar):
    described = _run(java_home / "bin/jar", "--describe-module", "--file", jar, capture_output=True, text=True).stdout
    for line in described.splitlines():
        parts = line.split()
        if parts[:2] == ["qualified", "exports"] and "to" in parts:
            yield from parts[parts.index("to") + 1:]


def _java_base_hashes(java_home):
    described = _run(java_home / "bin/jmod", "describe", java_home / "jmods/java.base.jmod", capture_output=True, text=True).stdout
    return {line.split()[1] for line in described.splitlines() if line.startswith("hashes ")}


def _module_sources(base, sources, descriptors, output):
    """Install JDK sources and replace linked modules with their Bazel-built sources."""
    descriptor_files = dict(descriptors)
    modules = {name for name, _ in sources} | descriptor_files.keys()
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED) as result:
        def copy(source, entry, path):
            info = zipfile.ZipInfo(path)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            with source.open(entry) as src, result.open(info, "w") as dst:
                shutil.copyfileobj(src, dst)

        if base.is_file():
            with zipfile.ZipFile(base) as jdk:
                for entry in jdk.infolist():
                    if not entry.is_dir() and entry.filename.partition("/")[0] not in modules:
                        copy(jdk, entry, entry.filename)
        for module, archive in sorted(sources):
            with zipfile.ZipFile(archive) as bundle:
                for entry in bundle.infolist():
                    if not entry.is_dir() and not entry.filename.startswith("META-INF/") and entry.filename != "module-info.java":
                        copy(bundle, entry, module + "/" + entry.filename)

        for module, descriptor in sorted(descriptor_files.items()):
            entry = zipfile.ZipInfo(module + "/module-info.java")
            result.writestr(entry, Path(descriptor).read_bytes(), compress_type=zipfile.ZIP_DEFLATED)


def _release(path, args):
    """Add the GraalVM metadata that mx writes over the linked image's release file."""
    entries = {}
    for line in path.read_text().splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            entries[key] = value[1:-1] if len(value) >= 2 and value[0] == value[-1] == '"' else value
    entries.setdefault("OS_NAME", args.os_name)
    entries.setdefault("OS_ARCH", args.os_arch)
    commit = json.loads(args.provenance.read_text()).get("commit")
    commits = dict.fromkeys(args.suite, commit) if commit else {}
    for suite, manifest in args.suite_provenance:
        commits[suite] = json.loads(Path(manifest).read_text())["commit"]
    entries["GRAALVM_VERSION"] = args.graalvm_version
    entries["SOURCE"] = " ".join(filter(None, [entries.get("SOURCE"), *(f"{s}:{c['commit.rev']}" for s, c in sorted(commits.items()))]))
    entries["COMMIT_INFO"] = json.dumps(commits, sort_keys=True)
    path.write_text("\n".join(f"{k}={v}" if k == "COMMIT_INFO" else f'{k}="{v}"' for k, v in entries.items()))


def _archive(tree, output, prefix):
    with tarfile.open(output, "w:gz", compresslevel=1) as archive:
        archive.add(tree, arcname=prefix, recursive=False, filter=_normalize)
        for path in sorted(tree.rglob("*")):
            archive.add(path, arcname=f"{prefix}/{path.relative_to(tree).as_posix()}", recursive=False, filter=_normalize)


def _normalize(member):
    member.uid = member.gid = member.mtime = 0
    member.uname = member.gname = ""
    return member


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--java-home", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--home", type=Path, required=True)
    parser.add_argument("--prefix", required=True)
    parser.add_argument("--module", nargs=2, action="append", default=[], metavar=("NAME", "JAR"))
    parser.add_argument("--blocked-certs-installer", type=Path, required=True)
    parser.add_argument("--module-descriptor", nargs=2, action="append", default=[])
    parser.add_argument("--module-source", nargs=2, action="append", default=[], metavar=("NAME", "SOURCE_JAR"))
    parser.add_argument("--ignore-module", action="append", default=[])
    parser.add_argument("--missing-export-target-action", choices=["create", "error", "warn", "none"], required=True)
    parser.add_argument("--vm-option", action="append", default=[])
    parser.add_argument("--vendor-version", required=True)
    parser.add_argument("--disable-jvmci", action="store_true")
    parser.add_argument("--target-platform", required=True)
    parser.add_argument("--os-name", required=True)
    parser.add_argument("--os-arch", required=True)
    parser.add_argument("--graalvm-version", required=True)
    parser.add_argument("--provenance", type=Path, required=True)
    parser.add_argument("--suite-provenance", nargs=2, action="append", default=[])
    parser.add_argument("--suite", action="append", default=[])
    args = parser.parse_args()
    java_home = args.java_home.resolve()
    feature = int(re.match(r"(\d+)", _run(java_home / "bin/java", "-XshowSettings:properties", "-version", capture_output=True, text=True).stderr.split("java.specification.version = ")[1]).group(1))

    with tempfile.TemporaryDirectory() as temp:
        temp = Path(temp)
        jmods = temp / "jmods"
        jmods.mkdir()
        jdk_modules = {p.name[: -len(".jmod")] for p in (java_home / "jmods").glob("*.jmod")}
        # mx links the Graal compiler from the module JARs even when the base JDK carries one.
        jdk_modules = {m for m in jdk_modules if not m.startswith("jdk.graal.compiler")}
        modules = dict(args.module)
        for name, jar in modules.items():
            classes = temp / "classes" / name
            _jmod_contents(Path(jar), classes, feature)
            _create_jmod(java_home, name, classes, jmods / (name + ".jmod"), args.target_platform)

        all_modules = jdk_modules | set(modules)
        synthetic = {}
        if args.missing_export_target_action != "none":
            hashes = _java_base_hashes(java_home)
            ignored = set(args.ignore_module)
            for name, jar in modules.items():
                for target in _qualified_exports(java_home, jar):
                    if target not in all_modules and target not in ignored and target not in hashes:
                        synthetic.setdefault(target, set()).add(name)
            if synthetic and args.missing_export_target_action in ("error", "warn"):
                message = "Target(s) of qualified exports cannot be resolved:\n* " + "\n* ".join(
                    f"{k} required by {sorted(v)}" for k, v in sorted(synthetic.items())
                )
                if args.missing_export_target_action == "error":
                    raise SystemExit(message)
                print("WARNING: " + message, file=sys.stderr)
            for name, requires in sorted(synthetic.items()):
                source = temp / "synthetic" / name
                source.mkdir(parents=True)
                info = source / "module-info.java"
                info.write_text(f"module {name} {{\n" + "".join(f"    requires {r};\n" for r in sorted(requires)) + "}\n")
                _run(
                    java_home / "bin/javac", "-d", source,
                    "--limit-modules=java.base," + ",".join(sorted(requires)),
                    "--module-path=" + os.pathsep.join(modules.values()),
                    info,
                )
                info.unlink()
                _run(java_home / "bin/jmod", "create", "--class-path", source, jmods / (name + ".jmod"))
            all_modules |= set(synthetic)

        image = temp / "image"
        persist = temp / "jlink.persist.options"
        persisted = ["--add-modules=jdk.internal.vm.ci"]
        command = [java_home / "bin/jlink"]
        if args.disable_jvmci:
            command += ["-J-XX:-EnableJVMCI", "-J-XX:-UseJVMCICompiler"]
        command += [
            "--add-modules=" + ",".join(sorted(all_modules)),
            "--module-path=" + os.pathsep.join([str(jmods), str(java_home / "jmods")]),
            "--output=" + str(image),
            "--dedup-legal-notices=error-if-not-same-content",
            "--keep-packaged-modules=" + str(image / "jmods"),
        ]
        if args.vm_option:
            command.append("--add-options=" + " ".join(args.vm_option))
            persisted.append('--add-options="' + " ".join(args.vm_option) + '"')
        command.append("--vendor-version=" + args.vendor_version)
        persisted.append(f'--vendor-version="{args.vendor_version}"')
        if (java_home / "release").is_file():
            command.append("--release-info=" + str(java_home / "release"))
        persist.write_text("\n".join(persisted))
        command.append("--save-jlink-argfiles=" + str(persist))
        _run(*command)
        _run(sys.executable, args.blocked_certs_installer, image)
        _module_sources(java_home / "lib/src.zip", args.module_source, args.module_descriptor, image / "lib/src.zip")
        # mx creates the default CDS archive (JEP 341) for the new image.
        _run(image / "bin/java", "-Xshare:dump", "-Xmx128M", "-Xms128M", stdout=subprocess.DEVNULL)
        _release(image / "release", args)
        # jlink links duplicate legal notices to java.base; the mx layout copies their contents.
        for link in sorted(image.rglob("*")):
            if link.is_symlink():
                target = link.resolve(strict=True)
                link.unlink()
                shutil.copy2(target, link)
        _archive(image, args.output, args.prefix)
        shutil.copytree(image, args.home, symlinks=True, dirs_exist_ok=True)


if __name__ == "__main__":
    main()
