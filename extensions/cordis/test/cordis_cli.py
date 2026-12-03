#!/usr/bin/env python3
"""Verify the standalone k-cordis CLI resolves manifests and overrides without core `k`."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def main() -> int:
    if len(sys.argv) not in (4, 5):
        sys.stderr.write("usage: cordis_cli.py <k-cordis> <provider-a> <provider-b> [k-compiler]\n")
        return 2
    cli, lib_a, lib_b = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    k_exe = Path(sys.argv[4]) if len(sys.argv) == 5 else None
    with tempfile.TemporaryDirectory(prefix="k-cordis-cli-") as tmp:
        root = Path(tmp)
        dst_a = root / lib_a.name
        dst_b = root / lib_b.name
        shutil.copyfile(lib_a, dst_a)
        shutil.copyfile(lib_b, dst_b)
        manifest = root / "cordis.json"
        manifest.write_text(
            json.dumps(
                {
                    "version": 1,
                    "diagnostics": "a",
                    "providers": {
                        "a": dst_a.name,
                        "b": dst_b.name,
                    },
                },
                indent=2,
            ),
            encoding="utf-8",
        )

        # 0. Standalone CLI help & argument validation
        for bad_args in ([], ["--help"], ["resolve"], ["resolve", "diagnostics"],
                         ["resolve", "diagnostics", "--manifest", str(manifest), "--bogus"],
                         ["resolve", "diagnostics", "--manifest", str(manifest), "--provider", ""]):
            rb = subprocess.run([str(cli), *bad_args], capture_output=True, text=True)
            if bad_args == ["--help"]:
                assert rb.returncode == 0 and "usage:" in rb.stdout, rb
            else:
                assert rb.returncode == 1 and not rb.stderr, (bad_args, rb)
                assert json.loads(rb.stdout)["error"]["code"] == "invalid_arguments", rb

        # 1. Default provider resolution
        r1 = subprocess.run(
            [str(cli), "resolve", "diagnostics", "--manifest", str(manifest)],
            capture_output=True,
            text=True,
        )
        assert r1.returncode == 0, f"default resolve failed: {r1.stdout}\n{r1.stderr}"
        g1 = json.loads(r1.stdout)
        assert g1["graph"]["nodes"][0]["provider"] == "a", g1
        assert g1["identity"].startswith("sha256:"), g1

        # 2. Explicit --provider override
        r2 = subprocess.run(
            [str(cli), "resolve", "diagnostics", "--manifest", str(manifest), "--provider", "b"],
            capture_output=True,
            text=True,
        )
        assert r2.returncode == 0, f"override resolve failed: {r2.stdout}\n{r2.stderr}"
        g2 = json.loads(r2.stdout)
        assert g2["graph"]["nodes"][0]["provider"] == "b", g2
        assert g2["identity"] != g1["identity"], (g1, g2)

        # 3. Unknown service produces structured JSON error
        r3 = subprocess.run(
            [str(cli), "resolve", "nonexistent", "--manifest", str(manifest)],
            capture_output=True,
            text=True,
        )
        assert r3.returncode != 0, "expected unknown service to fail"
        err = json.loads(r3.stdout)
        assert "error" in err and err["error"].get("code"), err

        # 4. Integrated `k cordis` CLI verb & compiler extension help/error paths
        if k_exe and k_exe.is_file():
            rh = subprocess.run([str(k_exe), "help", "cordis"], capture_output=True, text=True)
            assert rh.returncode == 0 and "k cordis resolve" in rh.stdout, rh
            rk1 = subprocess.run([str(k_exe), "cordis", "resolve", "diagnostics", "--manifest", str(manifest)],
                                 capture_output=True, text=True)
            assert rk1.returncode == 0 and json.loads(rk1.stdout)["identity"] == g1["identity"], rk1
            rk2 = subprocess.run([str(k_exe), "cordis", "resolve", "diagnostics", "--manifest", str(manifest), "--provider", "b"],
                                 capture_output=True, text=True)
            assert rk2.returncode == 0 and json.loads(rk2.stdout)["identity"] == g2["identity"], rk2
            for bad in (["cordis"], ["cordis", "resolve"], ["cordis", "resolve", "diagnostics"],
                        ["cordis", "resolve", "diagnostics", "--manifest", str(manifest), "--bogus"],
                        ["cordis", "resolve", "nonexistent", "--manifest", str(manifest)]):
                rb = subprocess.run([str(k_exe), *bad], capture_output=True, text=True)
                assert rb.returncode != 0, (bad, rb)
            prog = root / "p.k"
            prog.write_text("fn main() {}\n", encoding="utf-8")
            ru = subprocess.run([str(k_exe), "check", "--cordis-manifest", str(manifest), str(prog)],
                                capture_output=True, text=True)
            assert ru.returncode != 0 and "--cordis-lock together" in (ru.stdout + ru.stderr), ru
            # `k lsp --cordis-graph` without --cordis-manifest exercises empty catalog error path
            rlg = subprocess.run([str(k_exe), "lsp", "--cordis-graph"], capture_output=True, text=True)
            assert rlg.returncode != 0 and "error" in rlg.stdout, rlg
            # Build with non-ASCII path so EscapeCString exercises octal escaping
            u_dir = root / "测试_dir"
            u_dir.mkdir()
            u_a = u_dir / lib_a.name
            shutil.copyfile(lib_a, u_a)
            u_man = u_dir / "cordis.json"
            u_man.write_text(json.dumps({"version": 1, "diagnostics": "a", "providers": {"a": u_a.name}}),
                             encoding="utf-8")
            u_lock = u_dir / "cordis.lock"
            r_ul = subprocess.run([str(k_exe), "cordis", "resolve", "diagnostics", "--manifest", str(u_man)],
                                  capture_output=True, text=True)
            assert r_ul.returncode == 0, r_ul
            u_lock.write_text(r_ul.stdout, encoding="utf-8")
            r_ub = subprocess.run([str(k_exe), "build", "--cordis-manifest", str(u_man),
                                   "--cordis-lock", str(u_lock), "-o", str(u_dir / "uprog"), str(prog)],
                                  capture_output=True, text=True)
            assert r_ub.returncode == 0, r_ub
            assert (u_dir / ("uprog.exe" if os.name == "nt" else "uprog")).is_file(), r_ub
            # Standalone k-cordis --builtin-artifact flag
            r_ba = subprocess.run([str(cli), "resolve", "diagnostics", "--manifest", str(manifest),
                                   "--provider", "builtin", "--builtin-artifact", str(k_exe)],
                                  capture_output=True, text=True)
            assert r_ba.returncode == 0 and "builtin" in r_ba.stdout, r_ba
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
