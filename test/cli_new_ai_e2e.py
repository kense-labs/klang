#!/usr/bin/env python3
"""E2E test suite for `k new --ai` / `k init --ai` Vibe-Native project scaffolding (v1.6)."""

from __future__ import annotations

import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
STDLIB = REPO / "stdlib"


def run_k(k_bin: Path, cwd: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(k_bin), *args],
        cwd=cwd,
        capture_output=True,
        text=True,
        encoding="utf-8",
    )


def main() -> int:
    k_bin = Path(sys.argv[1] if len(sys.argv) > 1 else REPO / "build" / "k").resolve()

    with tempfile.TemporaryDirectory(prefix="k_new_ai_e2e_") as td:
        root = Path(td)
        # 1. Binary project with --ai
        r = run_k(k_bin, root, "new", "vibe_app", "--ai")
        assert r.returncode == 0, r.stderr + r.stdout
        app_dir = root / "vibe_app"
        assert (app_dir / "AGENTS.md").is_file()
        assert (app_dir / "k.kcl").is_file()
        assert (app_dir / "main.k").is_file()
        assert (app_dir / "main_test.k").is_file()

        r_run = run_k(k_bin, app_dir, "run", "--stdlib", str(STDLIB), "main.k")
        assert r_run.returncode == 0 and "vibe_app: next=1" in r_run.stdout, r_run.stderr + r_run.stdout

        r_ver = run_k(k_bin, app_dir, "verify", "--solver", "builtin", "--stats", "--stdlib", str(STDLIB), "main.k")
        assert r_ver.returncode == 0, r_ver.stderr + r_ver.stdout

        r_api = run_k(k_bin, app_dir, "api", "--stdlib", str(STDLIB), "main.k")
        assert r_api.returncode == 0 and "readonly struct Counter" in r_api.stdout and "nowrap pure fn bump" in r_api.stdout, r_api.stderr + r_api.stdout

        r_tst = run_k(k_bin, app_dir, "test", "-j", "2", "--stdlib", str(STDLIB), ".")
        assert r_tst.returncode == 0, r_tst.stderr + r_tst.stdout

        r_doc = run_k(k_bin, app_dir, "test", "-j", "2", "--doc", "--stdlib", str(STDLIB), ".")
        assert r_doc.returncode == 0, r_doc.stderr + r_doc.stdout

        # 2. Library project with --lib --ai
        r2 = run_k(k_bin, root, "new", "vibe_lib", "--lib", "--ai")
        assert r2.returncode == 0, r2.stderr + r2.stdout
        lib_dir = root / "vibe_lib"
        r2_tst = run_k(k_bin, lib_dir, "test", "--stdlib", str(STDLIB), ".")
        assert r2_tst.returncode == 0, r2_tst.stderr + r2_tst.stdout
        r2_doc = run_k(k_bin, lib_dir, "test", "--doc", "--stdlib", str(STDLIB), ".")
        assert r2_doc.returncode == 0, r2_doc.stderr + r2_doc.stdout

    print("cli_new_ai_e2e: ALL PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
