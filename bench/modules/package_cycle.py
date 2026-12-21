"""Compile and run a local dependency fixture in a fresh build cache."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile


mode, parent, driver, tool, *args = sys.argv[1:]
with tempfile.TemporaryDirectory(prefix="cold-", dir=parent) as scratch:
    root = Path(scratch)
    env = dict(os.environ)
    if mode in ("k", "k-runtime-warm"):
        if mode == "k":
            env["K_HOME"] = str(root / "home")
        binary = root / "app"
        flags = args[1:] or ["-O3", "--lto", "--cpu=native"]
        command = [driver, "build", "--offline", *flags, "--cc", tool, "-o", binary, args[0]]
    elif mode == "rustc":
        binary = root / "app"
        command = [driver, "--edition=2024", *args, "-o", binary, tool]
    else:
        binary = root / "release/perf-app"
        command = [driver, "build", "--offline", "--locked", "--release",
                   "--manifest-path", tool, "--target-dir", root]
    subprocess.run(command, env=env, stdout=sys.stderr, check=True, timeout=60)
    subprocess.run([binary], env=env, check=True, timeout=15)
