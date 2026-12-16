"""Run TruffleCheck on the original Java sources against the built language classes."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile


def main():
    javac, ep, plugin, checks, report, inputs = sys.argv[1:]
    files = Path(inputs).read_text().splitlines()
    sources = sorted(f for f in files if f.endswith(".java") and not f.endswith("/module-info.java"))
    if not sources:
        raise SystemExit("TruffleCheck requires Java sources")
    jars = [f for f in files if f.endswith(".jar")]
    flags = ["-XepDisableAllChecks", *Path(checks).read_text().splitlines()]
    exports = ["-J--add-exports=jdk.compiler/com.sun.tools.javac." + name + "=ALL-UNNAMED"
               for name in ("api", "file", "main", "model", "parser", "processing", "tree", "util", "code", "comp", "jvm")]
    with tempfile.TemporaryDirectory() as tmp:
        args = Path(tmp, "args")
        args.write_text("\n".join('"' + f.replace('\\', '\\\\').replace('"', '\\"') + '"'
                                   for f in ["-cp", os.pathsep.join(jars), *sources]))
        cmd = [javac, "-J-Xmx8g", *exports, "-J--add-opens=jdk.compiler/com.sun.tools.javac.comp=ALL-UNNAMED",
               "-J--add-opens=jdk.compiler/com.sun.tools.javac.code=ALL-UNNAMED", "-encoding", "UTF-8",
               "-proc:none", "-d", tmp, "-processorpath", os.pathsep.join((ep, plugin)), "-XDcompilePolicy=simple",
               "--should-stop=ifError=FLOW", "-Xmaxwarns", "100000", "-Xplugin:ErrorProne " + " ".join(flags), "@" + str(args)]
        with open(report, "w") as out:
            result = subprocess.run(cmd, stdout=out, stderr=subprocess.STDOUT)
        if result.returncode:
            print(Path(report).read_text()[:4000], file=sys.stderr)
            raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()
