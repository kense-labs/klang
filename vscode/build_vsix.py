#!/usr/bin/env python3
"""Install build dependencies, test, and package the K VS Code extension.

Run from any directory: python path/to/vscode/build_vsix.py
Requires Node.js and npm on PATH; Python needs no extra packages.
"""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zipfile


HERE = Path(__file__).resolve().parent


def check_vsix():
    """Exercise the actual installable extension without rebuilding it first."""
    with zipfile.ZipFile(HERE / "klang-language.vsix") as package, tempfile.TemporaryDirectory() as tmp:
        manifest = json.loads(package.read("extension/package.json"))
        source = json.loads((HERE / "package.json").read_text(encoding="utf-8"))
        for field in ("version", "main", "contributes", "activationEvents"):
            if manifest[field] != source[field]:
                raise SystemExit(f"stale VSIX {field}: run python vscode/build_vsix.py")
        if {"language": "klang"} not in manifest["contributes"]["breakpoints"]:
            raise SystemExit("VSIX does not enable breakpoints for K")
        for asset in ("syntaxes/klang.tmLanguage.json", "fileicons/klang-dark-icon.svg",
                      "fileicons/klang-light-icon.svg"):
            if package.read("extension/" + asset) != (HERE / asset).read_bytes():
                raise SystemExit(f"stale VSIX asset: {asset}")
        bundle = Path(tmp) / "extension.js"
        bundle.write_bytes(package.read("extension/" + Path(manifest["main"]).as_posix()))
        subprocess.run(["node", "--test", "--test-name-pattern=debug registrations",
                        "test/extension.test.js"], cwd=HERE, check=True,
                       env=dict(os.environ, K_VSIX_BUNDLE=str(bundle)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="test the checked-in VSIX without rebuilding")
    parser.add_argument(
        "--skip-install", action="store_true",
        help="reuse installed node_modules instead of running npm ci",
    )
    args = parser.parse_args()
    if args.check:
        check_vsix()
        return 0
    # Windows supplies npm as a .cmd launcher, not an executable named npm.
    npm = shutil.which("npm.cmd" if os.name == "nt" else "npm")
    if not npm or not shutil.which("node"):
        parser.error("Node.js and npm are required on PATH (Node.js 22+ recommended).")

    def run(*arguments):
        print("+ npm " + " ".join(arguments), flush=True)
        subprocess.run([npm, *arguments], cwd=HERE, check=True)

    # vsce bundles the license it finds in the extension root. The extension
    # is distributed under Apache 2.0 as declared in its package manifest.
    shutil.copyfile(HERE.parent / "LICENSE-APACHE", HERE / "LICENSE")

    try:
        if not args.skip_install:
            run("ci", "--include=dev", "--no-audit", "--no-fund")
        # The package script's prepublish hook runs the extension tests.
        run("run", "package")
    except subprocess.CalledProcessError as error:
        print(f"VSIX build failed (exit code {error.returncode}).", file=sys.stderr)
        return 1
    except OSError as error:
        print(f"Could not run npm: {error}", file=sys.stderr)
        return 1

    check_vsix()
    # Keep the upstream contribution in sync with the packaged grammar.
    grammar = Path("syntaxes/klang.tmLanguage.json")
    linguist = HERE.parent / "contrib/github/linguist/grammar-repo" / grammar
    if linguist.parent.is_dir():
        shutil.copyfile(HERE / grammar, linguist)
    print(f"Built {HERE / 'klang-language.vsix'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
