"""Write immutable versioned Maven artifacts into a Bazel output directory."""

import hashlib
import json
from pathlib import Path
import re
import shutil
import sys
from xml.etree import ElementTree


def component(value):
    if not re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9._-]*", value):
        raise ValueError(f"Invalid Maven coordinate component {value!r}")
    return value


def stage(manifest, inputs, root):
    version = component(manifest["version"])
    remaining = dict(inputs)
    for artifact in manifest["artifacts"]:
        group = [component(part) for part in artifact["group"].split(".")]
        name = component(artifact["artifact"])
        directory = root.joinpath(*group, name, version)
        directory.mkdir(parents=True, exist_ok=False)
        stem = name + "-" + version
        pom = ElementTree.fromstring(artifact["pom"])
        for tag, expected in (("groupId", artifact["group"]), ("artifactId", name), ("version", version)):
            if pom.findtext("{http://maven.apache.org/POM/4.0.0}" + tag) != expected:
                raise ValueError(f"POM {tag} disagrees with Maven path {directory}")
        (directory / (stem + ".pom")).write_text(artifact["pom"], encoding="utf-8")
        if artifact["packaging"] == "jar":
            key = artifact["suite"] + ":" + artifact["distribution"]
            paths = remaining.pop(key)
            for classifier, path in paths.items():
                suffix = {"jar": "", "sources": "-sources", "javadoc": "-javadoc"}[classifier]
                shutil.copyfile(path, directory / (stem + suffix + ".jar"))
        elif artifact["packaging"] != "pom":
            raise ValueError("Unsupported packaging " + artifact["packaging"])
        for path in sorted(directory.iterdir()):
            # Maven Resolver reads SHA-1 sidecars by default. Keep SHA-256 for release verification.
            hashes = [hashlib.sha1(usedforsecurity=False), hashlib.sha256()]
            with path.open("rb") as stream:
                for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                    for digest in hashes:
                        digest.update(chunk)
            for digest in hashes:
                path.with_name(path.name + "." + digest.name).write_text(digest.hexdigest() + "\n")
    if remaining:
        raise ValueError(f"Distributions missing from the Maven manifest: {sorted(remaining)}")


if __name__ == "__main__":
    manifest_path, inputs_path, output_path = map(Path, sys.argv[1:])
    stage(json.loads(manifest_path.read_text()), json.loads(inputs_path.read_text()), output_path)
