"""Collect and merge the platform-dependent resources of Elide GraalVM Maven releases."""

from contextlib import ExitStack
import json
from pathlib import Path
import runpy
import shutil
import sys
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

from stage_maven import component, write_checksums


def copy_entry(source, destination, info, name):
    member = ZipInfo(name)  # Fixed 1980 timestamp, independent of the runner clock.
    member.create_system = 3
    member.external_attr = info.external_attr
    member.compress_type = ZIP_DEFLATED
    with source.open(info) as src, destination.open(member, "w") as dst:
        shutil.copyfileobj(src, dst)


def collect(recipe, platform, jars, output, version):
    artifacts = recipe["ARTIFACTS"]
    if set(jars) != set(artifacts):
        raise ValueError("Expected native inputs for " + ", ".join(sorted(artifacts)))
    with ZipFile(output, "w") as bundle:
        bundle.writestr(ZipInfo("release.json"), json.dumps({"platform": platform, "version": component(version)}, sort_keys=True))
        for artifact in sorted(artifacts):
            prefix = recipe["subtree"](artifacts[artifact][1], platform)
            with ExitStack() as stack:
                entries = {}
                for path in jars[artifact]:
                    jar = stack.enter_context(ZipFile(path))
                    for info in jar.infolist():
                        if info.filename.startswith(prefix) and not info.is_dir():
                            if info.filename in entries:
                                raise ValueError(f"Duplicate {platform} resource {info.filename} in {artifact}")
                            entries[info.filename] = (jar, info)
                if not entries:
                    raise ValueError(f"Missing {platform} resources in {artifact}")
                for name, (jar, info) in sorted(entries.items()):
                    copy_entry(jar, bundle, info, artifact + "/" + name)


def merge(recipe, version, repository, bundles, output, python_only=False):
    platforms = recipe["PLATFORMS"]
    if set(bundles) != set(platforms):
        raise ValueError("Expected exactly these native platforms: " + ", ".join(sorted(platforms)))
    shutil.copytree(repository, output, copy_function=shutil.copyfile, dirs_exist_ok=True)
    with ExitStack() as stack:
        archives = {p: stack.enter_context(ZipFile(bundles[p])) for p in sorted(platforms)}
        remaining = {p: set(z.namelist()) for p, z in archives.items()}
        for platform, bundle in archives.items():
            if json.loads(bundle.read("release.json")) != {"platform": platform, "version": version}:
                raise ValueError(f"Native bundle does not match {platform} {version}")
            remaining[platform].remove("release.json")
        for artifact, (group, base) in recipe["ARTIFACTS"].items():
            if python_only and artifact != "python-resources":
                for names in remaining.values():
                    names.difference_update([name for name in names if name.startswith(artifact + "/")])
                continue
            path = output / group / artifact / version / f"{artifact}-{version}.jar"
            path.parent.chmod(path.parent.stat().st_mode | 0o200)
            tmp = path.with_suffix(".tmp")
            prefixes = tuple(recipe["subtree"](base, p) for p in platforms)
            with ZipFile(path) as original, ZipFile(tmp, "w") as merged:
                for info in original.infolist():
                    if not info.filename.startswith(prefixes):
                        merged.writestr(info, original.read(info))
                for platform, bundle in archives.items():
                    prefix = artifact + "/" + recipe["subtree"](base, platform)
                    members = sorted(n for n in bundle.namelist() if n.startswith(prefix) and not n.endswith("/"))
                    if not members or len(set(members)) != len(members):
                        raise ValueError(f"Missing or duplicate {platform} resources for {artifact}")
                    for name in members:
                        copy_entry(bundle, merged, bundle.getinfo(name), name[len(artifact) + 1:])
                    remaining[platform].difference_update(members)
            tmp.replace(path)
            write_checksums(path)
        if any(remaining.values()):
            raise ValueError("Unexpected native resource entries: " + repr(remaining))


if __name__ == "__main__":
    operation, recipe_file, value, mapping, *paths = sys.argv[1:]
    recipe = runpy.run_path(recipe_file)
    inputs = json.loads(Path(mapping).read_text())
    if operation == "collect":
        collect(recipe, value, inputs, Path(paths[1]), paths[0])
    elif operation in ("merge", "merge-python"):
        merge(recipe, component(value), Path(paths[0]), inputs, Path(paths[1]), python_only=operation == "merge-python")
    else:
        raise ValueError(operation)
