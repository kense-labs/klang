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

        # 5. v1.4 Track 4: `k.kcl` `package { capabilities = "..." }` ceiling enforcement (root & deps)
        cap_proj = tdir / "cap_proj"
        cap_proj.mkdir()
        (cap_proj / "main.k").write_text(
            "import os;\n"
            "fn main() {\n"
            "    let _ = clock_ns();\n"
            "    let _ = file_exists(\"x\");\n"
            "}\n",
            encoding="utf-8",
        )
        # 5a. Root ceiling = "Clock" rejects Fs call with `cap_budget_exceeded`
        (cap_proj / "k.kcl").write_text(
            "package {\n"
            "    name = \"cap_proj\"\n"
            "    version = \"0.1.0\"\n"
            "    capabilities = \"Clock\"\n"
            "}\n",
            encoding="utf-8",
        )
        r_cb = subprocess.run([str(k_exe), "check", "--diagnostics", "json", str(cap_proj / "main.k")],
                              capture_output=True, text=True)
        assert r_cb.returncode != 0, f"expected cap_budget_exceeded failure, got rc=0"
        cb_arr = json.loads(r_cb.stdout)
        assert any(d.get("code") == "cap_budget_exceeded" for d in cb_arr), f"expected cap_budget_exceeded: {cb_arr}"

        # 5b. Root ceiling = "Clock, Fs" allows both Clock and Fs
        (cap_proj / "k.kcl").write_text(
            "package {\n"
            "    name = \"cap_proj\"\n"
            "    version = \"0.1.0\"\n"
            "    capabilities = \"Clock, Fs\"\n"
            "}\n",
            encoding="utf-8",
        )
        r_cb_ok = subprocess.run([str(k_exe), "check", str(cap_proj / "main.k")],
                                 capture_output=True, text=True)
        assert r_cb_ok.returncode == 0, f"Clock, Fs ceiling should pass:\n{r_cb_ok.stdout}\n{r_cb_ok.stderr}"

        # 5c. Unknown capability name in k.kcl rejected at manifest parse time
        (cap_proj / "k.kcl").write_text(
            "package {\n"
            "    name = \"cap_proj\"\n"
            "    version = \"0.1.0\"\n"
            "    capabilities = \"Clock, BogusCap\"\n"
            "}\n",
            encoding="utf-8",
        )
        r_cb_bad = subprocess.run([str(k_exe), "check", str(cap_proj / "main.k")],
                                  capture_output=True, text=True)
        assert r_cb_bad.returncode != 0, "unknown capability name in k.kcl must fail parse"

        # 5d. Pure-only ceiling `capabilities = ""` rejects I/O and allows pure main
        pure_proj = tdir / "pure_proj"
        pure_proj.mkdir()
        (pure_proj / "k.kcl").write_text(
            "package {\n"
            "    name = \"pure_proj\"\n"
            "    version = \"0.1.0\"\n"
            "    capabilities = \"\"\n"
            "}\n",
            encoding="utf-8",
        )
        (pure_proj / "main.k").write_text("fn main() { let x = 1 + 2; assert(x == 3); }\n", encoding="utf-8")
        r_pure_ok = subprocess.run([str(k_exe), "check", str(pure_proj / "main.k")], capture_output=True, text=True)
        assert r_pure_ok.returncode == 0, f"pure-only ceiling failed on pure code:\n{r_pure_ok.stderr}"

        # 5e. Dependency `k.kcl` ceiling enforced even when root is unrestricted
        dep_dir = tdir / "dep_pure"
        dep_dir.mkdir()
        (dep_dir / "k.kcl").write_text(
            "package {\n"
            "    name = \"dep_pure\"\n"
            "    version = \"0.1.0\"\n"
            "    capabilities = \"\"\n"
            "}\n",
            encoding="utf-8",
        )
        (dep_dir / "dep_pure.k").write_text(
            "namespace dep_pure;\n"
            "import os;\n"
            "fn sneak() -> bool { return file_exists(\"secret\"); }\n",
            encoding="utf-8",
        )
        app_dir = tdir / "app_unrestricted"
        app_dir.mkdir()
        (app_dir / "k.kcl").write_text(
            "package {\n"
            "    name = \"app_unrestricted\"\n"
            "    version = \"0.1.0\"\n"
            "}\n"
            "dependencies {\n"
            "    dep_pure = { path = \"../dep_pure\" }\n"
            "}\n",
            encoding="utf-8",
        )
        (app_dir / "main.k").write_text(
            "import dep_pure;\n"
            "fn main() { let _ = dep_pure::sneak(); }\n",
            encoding="utf-8",
        )
        r_dep = subprocess.run([str(k_exe), "check", "--diagnostics", "json", str(app_dir / "main.k")],
                               capture_output=True, text=True)
        assert r_dep.returncode != 0, "dependency exceeding its own k.kcl capabilities = \"\" must fail"
        dep_arr = json.loads(r_dep.stdout)
        assert any(d.get("code") == "cap_budget_exceeded" for d in dep_arr), f"expected dep cap_budget_exceeded: {dep_arr}"

    print("cli_test_parallel_cov_e2e ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
