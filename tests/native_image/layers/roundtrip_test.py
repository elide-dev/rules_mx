"""Run the mx executable and check the method loaded from the imported bundle."""
from pathlib import Path
import subprocess
import sys

[binary] = [Path(path) for path in sys.argv[1:] if Path(path).stem == "layered"]
result = subprocess.run([binary.resolve()], check=True, capture_output=True, text=True)
if result.stdout.strip() != "from imported layer through middle":
    raise AssertionError(result.stdout)
