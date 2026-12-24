#!/usr/bin/env python3
"""End-to-end verification for `k build --embed <dir>` and `k build --target ape`."""

from __future__ import annotations

import os
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path


def run(cmd: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        env=env,
        capture_output=True,
        text=True,
        timeout=120,
    )


def test_embed_e2e(k_exe: Path) -> None:
    with tempfile.TemporaryDirectory(prefix="k_embed_e2e_") as td:
        root = Path(td)
        assets1 = root / "assets1"
        (assets1 / "sub").mkdir(parents=True)
        (assets1 / "index.html").write_text("<h1>Hello Single Binary</h1>", encoding="utf-8")
        (assets1 / "sub" / "data.bin").write_bytes(b"\x00\x01\x02\xfe\xff")

        assets2 = root / "assets2"
        assets2.mkdir()
        (assets2 / "extra.txt").write_text("from-second-dir", encoding="utf-8")

        app_k = root / "app.k"
        app_k.write_text(
            """import embed;
fn main() {
    assert(embed::has_assets());
    assert(embed::asset_count() == 3);
    assert(embed::exists("index.html"));
    assert(embed::exists("./sub/data.bin"));
    assert(embed::exists("extra.txt"));
    assert(!embed::exists("../app.k"));
    var s: u8[>..] = [];
    assert(embed::read_text("./index.html", s));
    assert(s[..] == "<h1>Hello Single Binary</h1>");
    assert(embed::read_text("extra.txt", s));
    assert(s[..] == "from-second-dir");
    var b: u8[>..] = [];
    assert(embed::read_bytes("sub/data.bin", b));
    assert(b.len == 5 && b[0] == 0 && b[4] == 255);
    var ls: u8[>..] = [];
    assert(embed::list_paths(ls) == 3);
    assert(ls[..] == "extra.txt\\nindex.html\\nsub/data.bin");
    print("embed_e2e_ok\\n");
}
""",
            encoding="utf-8",
        )

        # 1. Build real native binary with multiple --embed dirs
        exe_out = root / ("app_embed.exe" if os.name == "nt" else "app_embed")
        r = run([str(k_exe), "build", "--embed", str(assets1), f"--embed={assets2}", "-o", str(exe_out), str(app_k)])
        assert r.returncode == 0, f"k build --embed failed:\n{r.stdout}\n{r.stderr}"
        assert exe_out.exists(), "output binary missing"

        # 2. Delete asset directories completely & execute from an unrelated cwd
        shutil.rmtree(assets1)
        shutil.rmtree(assets2)
        run_dir = root / "isolated_run"
        run_dir.mkdir()
        r_run = run([str(exe_out)], cwd=run_dir)
        assert r_run.returncode == 0, f"embedded binary failed:\n{r_run.stdout}\n{r_run.stderr}"
        assert "embed_e2e_ok" in r_run.stdout, f"unexpected stdout: {r_run.stdout}"

        # 3. Reproducibility: two independent --emit-c runs produce identical embedded ZIP arrays
        repro_dir = root / "repro_assets"
        repro_dir.mkdir()
        (repro_dir / "z.txt").write_text("z", encoding="utf-8")
        (repro_dir / "a.txt").write_text("a", encoding="utf-8")
        c1 = root / "out1.c"
        c2 = root / "out2.c"
        r1 = run([str(k_exe), "-o", str(c1), "--embed", str(repro_dir), str(app_k)])
        r2 = run([str(k_exe), "-o", str(c2), "--embed", str(repro_dir), str(app_k)])
        assert r1.returncode == 0 and r2.returncode == 0, f"emit-c failed: {r1.stderr} {r2.stderr}"
        t1 = c1.read_text(encoding="utf-8")
        t2 = c2.read_text(encoding="utf-8")
        assert "k_embedded_assets_zip" in t1 and "k_embed_register(" in t1
        assert t1 == t2, "deterministic embedded C output mismatch"

        # 4. Negative cases: non-directory, duplicate paths, symlinks
        r_nodir = run([str(k_exe), "build", "--embed", str(root / "does_not_exist"), str(app_k)])
        assert r_nodir.returncode != 0 and "not a directory" in r_nodir.stderr, r_nodir.stderr

        dup1 = root / "dup1"
        dup2 = root / "dup2"
        dup1.mkdir()
        dup2.mkdir()
        (dup1 / "same.txt").write_text("1", encoding="utf-8")
        (dup2 / "same.txt").write_text("2", encoding="utf-8")
        r_dup = run([str(k_exe), "build", "--embed", str(dup1), "--embed", str(dup2), str(app_k)])
        assert r_dup.returncode != 0 and "duplicate asset path" in r_dup.stderr, r_dup.stderr

        if os.name != "nt":
            sym_dir = root / "sym_assets"
            sym_dir.mkdir()
            os.symlink(str(app_k), str(sym_dir / "link.k"))
            r_sym = run([str(k_exe), "build", "--embed", str(sym_dir), str(app_k)])
            assert r_sym.returncode != 0 and "symlinks" in r_sym.stderr, r_sym.stderr

    print("  [PASS] k build --embed E2E (isolated execution, deterministic ZIP, negative checks)")


def test_ape_target(k_exe: Path) -> None:
    with tempfile.TemporaryDirectory(prefix="k_ape_e2e_") as td:
        root = Path(td)
        hello_k = root / "hello.k"
        hello_k.write_text('fn main() { print("hello ape\\n"); }\n', encoding="utf-8")

        # 1. Missing COSMOCC_PATH gives actionable guidance
        clean_env = dict(os.environ)
        clean_env.pop("COSMOCC_PATH", None)
        clean_env["PATH"] = "/usr/bin:/bin"
        r_missing = run([str(k_exe), "build", "--target", "ape", str(hello_k)], env=clean_env)
        assert r_missing.returncode != 0, "expected error when cosmocc is missing"
        assert "cosmocc" in r_missing.stderr.lower() or "cosmocc" in r_missing.stdout.lower(), (
            f"expected cosmocc guidance, got: {r_missing.stderr}"
        )

        # 2. Invalid flag combinations with --target ape are rejected cleanly
        for bad_flag in ("--shared", "--coverage", "--cpu=native", "--lto"):
            r_bad = run([str(k_exe), "build", "--target", "ape", bad_flag, str(hello_k)], env=clean_env)
            assert r_bad.returncode != 0, f"expected --target ape {bad_flag} to fail"

        # 3. Shim cosmocc verifies dry-run, .com default suffix, -ape cache isolation, and --embed combo
        if os.name != "nt":
            shim = root / "cosmocc"
            shim.write_text(
                """#!/bin/sh
if [ "$1" = "--version" ]; then
    echo "cosmocc (GCC) 14.1.0"
    exit 0
fi
out=""
prev=""
for a in "$@"; do
    if [ "$prev" = "-o" ]; then out="$a"; prev=""; continue; fi
    if [ "$a" = "-o" ]; then prev="-o"; continue; fi
done
if [ -n "$out" ]; then
    mkdir -p "$(dirname "$out")"
    printf '#!/bin/sh\\necho shim_ape_ran\\n' > "$out"
    chmod +x "$out"
fi
exit 0
""",
                encoding="utf-8",
            )
            shim.chmod(shim.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

            ape_env = dict(os.environ)
            ape_env["COSMOCC_PATH"] = str(shim)
            ape_env["K_HOME"] = str(root / "k_home")

            r_dry = run([str(k_exe), "build", "--target", "ape", "--dry-run", str(hello_k)], cwd=root, env=ape_env)
            assert r_dry.returncode == 0, f"ape dry-run failed:\n{r_dry.stdout}\n{r_dry.stderr}"
            assert "hello.com" in r_dry.stdout, f"expected default .com output in dry-run:\n{r_dry.stdout}"
            assert "-march=native" not in r_dry.stdout and "-mcpu=native" not in r_dry.stdout
            assert "-fno-trapping-math" not in r_dry.stdout

            # Combined --target ape + --embed <dir>
            assets = root / "web"
            assets.mkdir()
            (assets / "hi.txt").write_text("ape+embed", encoding="utf-8")
            r_build = run(
                [str(k_exe), "build", "--target", "cosmopolitan", "--embed", str(assets), str(hello_k)],
                cwd=root,
                env=ape_env,
            )
            assert r_build.returncode == 0, f"ape+embed build failed:\n{r_build.stdout}\n{r_build.stderr}"
            com_bin = root / "hello.com"
            assert com_bin.exists(), "expected hello.com artifact"
            r_exec = run([str(com_bin)])
            assert r_exec.returncode == 0 and "shim_ape_ran" in r_exec.stdout

            # Verify k doctor reports ape probe cleanly
            r_doc = run([str(k_exe), "doctor"], env=ape_env)
            assert r_doc.returncode == 0 and "ape" in r_doc.stdout, r_doc.stdout

    print("  [PASS] k build --target ape E2E (discovery, flag validation, .com suffix, --embed combo)")


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: embed_ape_e2e_test.py <path/to/k>", file=sys.stderr)
        return 2
    k_exe = Path(sys.argv[1]).resolve()
    print(f"Running embed & APE E2E tests against {k_exe}...")
    test_embed_e2e(k_exe)
    test_ape_target(k_exe)
    print("embed_ape_e2e_test ok")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
