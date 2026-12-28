#!/usr/bin/env python3
"""E2E test suite for `--split-c <N>` sharded C translation unit emission."""

from __future__ import annotations

import hashlib
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
STDLIB = REPO / "stdlib"
sys.path.insert(0, str(REPO / "scripts"))
import toolchain as tc  # noqa: E402


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def compile_c(cc: tc.CC, sources: list[Path], out: Path, inc_dir: Path | None = None) -> None:
    extra = []
    if inc_dir is not None:
        extra.append(f"/I{inc_dir}" if cc.style == "msvc" else f"-I{inc_dir}")
    ok, log = cc.compile(sources, out, opt=2, warn="none", extra=extra)
    assert ok, f"compile/link failed for {out.name}:\n{log}"


def main() -> int:
    k_bin = Path(sys.argv[1] if len(sys.argv) > 1 else REPO / "build" / "k").resolve()
    cc = tc.test_cc()
    assert cc is not None, "no C compiler found"

    with tempfile.TemporaryDirectory(prefix="k_split_c_e2e_") as td:
        root = Path(td)
        src = root / "prog.k"
        src.write_text(
            "var g_acc: i64 = 10;\n\n"
            "struct Pair { a: i64, b: i64 }\n\n"
            "fn helper_a(x: i64) -> i64 { return x * 3 + 1; }\n"
            "fn helper_b(p: Pair) -> i64 { return helper_a(p.a) + p.b; }\n"
            "fn helper_c(s: const u8[:]) -> i64 { return s.len; }\n"
            "recursive fn fact(n: i64) -> i64 {\n"
            "    if n <= 1 { return 1; }\n"
            "    return n * fact(n - 1);\n"
            "}\n\n"
            "fn main() {\n"
            "    g_acc += helper_b(Pair { a: 4, b: 5 });\n"
            "    let f = fact(6);\n"
            "    let n = helper_c(\"hello\");\n"
            "    let msg = f\"acc={g_acc} fact={f} len={n}\";\n"
            "    print(msg);\n"
            "}\n",
            encoding="utf-8",
        )

        # 1. Single-file baseline
        single_c = root / "single.c"
        r1 = subprocess.run(
            [str(k_bin), "-o", str(single_c), "--standalone", "--stdlib", str(STDLIB), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
        assert r1.returncode == 0, r1.stderr + r1.stdout
        single_exe = root / ("single_bin" + tc.EXE_SUFFIX)
        compile_c(cc, [single_c], single_exe)
        out_single = subprocess.run([str(single_exe)], capture_output=True, text=True, encoding="utf-8", errors="replace", check=True).stdout.strip()
        assert out_single == "acc=28 fact=720 len=5", repr(out_single)

        # 2. Sharded standalone (--split-c 4)
        sh_a = root / "sh_a"
        sh_a.mkdir()
        r2 = subprocess.run(
            [str(k_bin), "-o", str(sh_a / "app.c"), "--standalone", "--split-c", "4",
             "--stdlib", str(STDLIB), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
        assert r2.returncode == 0, r2.stderr + r2.stdout
        hdr_a = sh_a / "app_common.h"
        shards_a = [sh_a / f"app_{i:02d}.c" for i in range(4)]
        assert hdr_a.exists(), "missing app_common.h"
        for sp in shards_a:
            assert sp.exists(), f"missing {sp}"

        sh_exe = root / ("sharded_bin" + tc.EXE_SUFFIX)
        compile_c(cc, shards_a, sh_exe, inc_dir=sh_a)
        out_sharded = subprocess.run([str(sh_exe)], capture_output=True, text=True, encoding="utf-8", errors="replace", check=True).stdout.strip()
        assert out_sharded == out_single, f"{out_sharded!r} != {out_single!r}"

        # 3. Deterministic byte-for-byte emission across two separate directories
        sh_b = root / "sh_b"
        sh_b.mkdir()
        r3 = subprocess.run(
            [str(k_bin), "-o", str(sh_b / "app.c"), "--standalone", "--split-c=4",
             "--stdlib", str(STDLIB), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
        assert r3.returncode == 0, r3.stderr + r3.stdout
        assert sha256_file(hdr_a) == sha256_file(sh_b / "app_common.h"), "non-deterministic common header"
        for i in range(4):
            assert sha256_file(shards_a[i]) == sha256_file(sh_b / f"app_{i:02d}.c"), f"non-deterministic shard {i}"

        # 4. Separate-runtime mode (--split-c 3 linked with --emit-runtime)
        sh_sep = root / "sh_sep"
        sh_sep.mkdir()
        rt_c = sh_sep / "k_rt.c"
        rrt = subprocess.run([str(k_bin), "--emit-runtime", str(rt_c)], capture_output=True, text=True, encoding="utf-8", errors="replace")
        assert rrt.returncode == 0, rrt.stderr
        r4 = subprocess.run(
            [str(k_bin), "-o", str(sh_sep / "sep.c"), "--split-c", "3", "--stdlib", str(STDLIB), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace",
        )
        assert r4.returncode == 0, r4.stderr + r4.stdout
        sep_exe = root / ("sep_bin" + tc.EXE_SUFFIX)
        compile_c(cc, [rt_c, *[sh_sep / f"sep_{i:02d}.c" for i in range(3)]], sep_exe, inc_dir=sh_sep)
        out_sep = subprocess.run([str(sep_exe)], capture_output=True, text=True, encoding="utf-8", errors="replace", check=True).stdout.strip()
        assert out_sep == out_single, f"{out_sep!r} != {out_single!r}"

        # 5. Invalid --split-c bounds rejected cleanly
        for bad in ("0", "65", "abc"):
            rb = subprocess.run(
                [str(k_bin), "-o", str(root / "bad.c"), "--split-c", bad, "--stdlib", str(STDLIB), str(src)],
                capture_output=True, text=True, encoding="utf-8", errors="replace",
            )
            assert rb.returncode != 0 and "1..64" in (rb.stderr + rb.stdout), (bad, rb.returncode, rb.stderr)

        # 6. `k build --split-c 4 -j 4` parallel sharded build + warm cache hit + incremental edit + --dry-run
        kb_exe = root / ("kbuild_sharded" + tc.EXE_SUFFIX)
        env_kb = dict(__import__("os").environ)
        env_kb["K_HOME"] = str(root / "k_home")
        r_dry = subprocess.run(
            [str(k_bin), "build", "--split-c", "4", "-j", "2", "--dry-run", "--stdlib", str(STDLIB), "-o", str(kb_exe), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_kb,
        )
        assert r_dry.returncode == 0, r_dry.stderr + r_dry.stdout
        assert "00.c" in r_dry.stdout and "03.c" in r_dry.stdout, r_dry.stdout

        r_kb1 = subprocess.run(
            [str(k_bin), "build", "--split-c", "4", "-j", "4", "-v", "--stdlib", str(STDLIB), "-o", str(kb_exe), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_kb,
        )
        assert r_kb1.returncode == 0, f"k build --split-c 4 failed:\n{r_kb1.stdout}\n{r_kb1.stderr}"
        out_kb1 = subprocess.run([str(kb_exe)], capture_output=True, text=True, encoding="utf-8", errors="replace", check=True).stdout.strip()
        assert out_kb1 == out_single, f"{out_kb1!r} != {out_single!r}"

        # Warm rebuild: all 4 shards hit content-hashed object cache
        r_kb2 = subprocess.run(
            [str(k_bin), "build", "--split-c", "4", "-j", "auto", "-v", "--stdlib", str(STDLIB), "-o", str(kb_exe), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_kb,
        )
        assert r_kb2.returncode == 0, r_kb2.stdout + r_kb2.stderr
        assert "all 4 C shards cached" in (r_kb2.stdout + r_kb2.stderr), r_kb2.stdout + r_kb2.stderr

        # Incremental edit: modify helper_a body and rebuild -> updated output
        src.write_text(src.read_text(encoding="utf-8").replace("x * 3 + 1", "x * 3 + 2"), encoding="utf-8")
        r_kb3 = subprocess.run(
            [str(k_bin), "build", "--split-c", "4", "--stdlib", str(STDLIB), "-o", str(kb_exe), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_kb,
        )
        assert r_kb3.returncode == 0, r_kb3.stdout + r_kb3.stderr
        out_kb3 = subprocess.run([str(kb_exe)], capture_output=True, text=True, encoding="utf-8", errors="replace", check=True).stdout.strip()
        assert out_kb3 == "acc=29 fact=720 len=5", repr(out_kb3)

        # Standalone `k build --split-c 3 --standalone`
        kb_st = root / ("kbuild_standalone" + tc.EXE_SUFFIX)
        r_kbs = subprocess.run(
            [str(k_bin), "build", "--split-c=3", "--standalone", "--stdlib", str(STDLIB), "-o", str(kb_st), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_kb,
        )
        assert r_kbs.returncode == 0, r_kbs.stdout + r_kbs.stderr
        out_kbs = subprocess.run([str(kb_st)], capture_output=True, text=True, encoding="utf-8", errors="replace", check=True).stdout.strip()
        assert out_kbs == "acc=29 fact=720 len=5", repr(out_kbs)

        # Invalid --jobs bounds rejected cleanly
        r_badj = subprocess.run(
            [str(k_bin), "build", "--split-c", "2", "--jobs", "99", "--stdlib", str(STDLIB), "-o", str(kb_st), str(src)],
            capture_output=True, text=True, encoding="utf-8", errors="replace", env=env_kb,
        )
        assert r_badj.returncode != 0 and "1..64" in (r_badj.stderr + r_badj.stdout), (r_badj.returncode, r_badj.stderr)

    print("cli_split_c_e2e: ALL PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
