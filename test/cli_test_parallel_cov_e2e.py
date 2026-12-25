#!/usr/bin/env python3
"""E2E tests for v1.3 Track 4: parallel `k test -j / --jobs auto`, `--fail-fast`, and `k test --coverage`."""
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def main() -> int:
    k_exe = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory(prefix="klang_test_par_") as td:
        tdir = Path(td)
        src = (
            "import std;\n"
            "fn helper(x: i64) -> i64 { return x * 2 + 1; }\n"
            "fn test_alpha() { assert(helper(1) == 3); }\n"
            "fn test_beta()  { assert(helper(2) == 5); }\n"
            "fn test_gamma() { assert(helper(3) == 7); }\n"
            "fn test_delta() { assert(helper(4) == 9); }\n"
        )
        tf = tdir / "par_test.k"
        tf.write_text(src, encoding="utf-8")

        # 1. Parallel execution with `-j 4 --json` preserves deterministic discovery order
        r = subprocess.run([str(k_exe), "test", "-j", "4", "--json", str(tf)],
                           capture_output=True, text=True)
        assert r.returncode == 0, f"k test -j 4 failed:\n{r.stdout}\n{r.stderr}"
        data = json.loads(r.stdout)
        assert data["ok"] is True and data["passed"] == 4 and data["failed"] == 0, data
        names = [t["name"].replace("\\", "/") for t in data["tests"]]
        tf_norm = tf.as_posix()
        assert names == [
            f"{tf_norm}::test_alpha",
            f"{tf_norm}::test_beta",
            f"{tf_norm}::test_gamma",
            f"{tf_norm}::test_delta",
        ], f"non-deterministic test order: {names}"

        # 2. `--jobs auto` works cleanly
        r_auto = subprocess.run([str(k_exe), "test", "--jobs", "auto", str(tf)],
                                capture_output=True, text=True)
        assert r_auto.returncode == 0 and "4 passed; 0 failed" in r_auto.stdout, r_auto.stdout

        # 3. `--fail-fast` with `-j 2` reports failure cleanly
        fail_tf = tdir / "ff_test.k"
        fail_tf.write_text(
            "fn test_1_bad() { assert(false); }\n"
            "fn test_2_ok()  { assert(true); }\n"
            "fn test_3_ok()  { assert(true); }\n"
            "fn test_4_ok()  { assert(true); }\n",
            encoding="utf-8",
        )
        r_ff = subprocess.run([str(k_exe), "test", "-j", "2", "--fail-fast", "--json", str(fail_tf)],
                              capture_output=True, text=True)
        assert r_ff.returncode != 0
        ff_data = json.loads(r_ff.stdout)
        assert ff_data["ok"] is False and ff_data["failed"] >= 1, ff_data

        # 4. `k test --coverage --json` (run on POSIX when llvm-profdata/llvm-cov or xcrun exist)
        has_llvm = sys.platform != "win32" and (
            (shutil.which("llvm-profdata") and shutil.which("llvm-cov"))
            or (sys.platform == "darwin" and shutil.which("xcrun"))
        )
        if has_llvm:
            r_cov = subprocess.run([str(k_exe), "test", "-j", "2", "--coverage", "--json", str(tf)],
                                   capture_output=True, text=True)
            assert r_cov.returncode == 0, f"k test --coverage failed:\n{r_cov.stdout}\n{r_cov.stderr}"
            cdata = json.loads(r_cov.stdout)
            assert cdata["ok"] is True and cdata["passed"] == 4, cdata
            assert "coverage" in cdata, f"missing coverage object: {cdata}"
            cov = cdata["coverage"]
            assert cov["total"] > 0 and cov["covered"] > 0 and cov["percent"] > 0, cov

    print("cli_test_parallel_cov_e2e ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
