"""Exercise the standalone Maven checks and GraalPy native resource merge."""

from pathlib import Path
import runpy
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "mx"))
from maven_natives import collect, merge

check_language = runpy.run_path(str(ROOT / "tools/build-graal-maven"))["check_language"]
BASE = "25.7.0-elide.7"
VERSION = BASE + ".2"


class LanguageReleaseTest(unittest.TestCase):
    def test_dependency_versions(self):
        with TemporaryDirectory() as tmp:
            repo = Path(tmp)
            def coordinate(group, name, version):
                return f"<groupId>org.graalvm.{group}</groupId><artifactId>{name}</artifactId><version>{version}</version>"

            for language in ("js", "python"):
                entry = coordinate(language, language, VERSION)
                impl = coordinate(language, language + "-language", VERSION)
                api = coordinate("truffle", "truffle-api", BASE)
                pom = (f"<project>{entry}<dependencies><dependency>{impl}</dependency>"
                       f"<dependency>{api}</dependency></dependencies></project>")
                (repo / "entry.pom").write_text(pom)
                (repo / "impl.pom").write_text(f"<project>{impl}</project>")
                check_language(repo, VERSION, BASE)
                for old, new in [(api, api.replace(BASE, VERSION)), (impl, impl.replace(VERSION, BASE))]:
                    (repo / "entry.pom").write_text(pom.replace(old, new))
                    with self.assertRaises(ValueError):
                        check_language(repo, VERSION, BASE)

    def test_python_merge_leaves_truffle_external(self):
        recipe = {"ARTIFACTS": {"python-resources": ("python", "py/"), "truffle-api": ("truffle", "api/")},
                  "PLATFORMS": ["linux", "mac"], "subtree": lambda base, platform: base + platform + "/"}
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            relative = Path("python/python-resources") / VERSION / f"python-resources-{VERSION}.jar"
            jar = root / "repo" / relative
            jar.parent.mkdir(parents=True)
            with ZipFile(jar, "w") as archive:
                archive.writestr("common", "shared")
            bundles = {}
            for platform in recipe["PLATFORMS"]:
                native = root / (platform + ".jar")
                with ZipFile(native, "w") as archive:
                    for _, base in recipe["ARTIFACTS"].values():
                        archive.writestr(base + platform + "/lib", platform)
                bundles[platform] = root / (platform + ".zip")
                collect(recipe, platform, {a: [native] for a in recipe["ARTIFACTS"]}, bundles[platform], VERSION)
            merge(recipe, VERSION, root / "repo", bundles, root / "out", python_only=True)
            with ZipFile(root / "out" / relative) as merged:
                self.assertEqual(sorted(merged.namelist()), ["common", "py/linux/lib", "py/mac/lib"])
            self.assertFalse((root / "out/truffle").exists())
            with self.assertRaises(ValueError):
                merge(recipe, BASE, root / "repo", bundles, root / "wrong", python_only=True)


if __name__ == "__main__":
    unittest.main()
