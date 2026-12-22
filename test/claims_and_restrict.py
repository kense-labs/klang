#!/usr/bin/env python3
"""Regression tests for P1/P3.1: `k claims`, FFI trust audit, C `restrict`, and `--native-fallback-report`."""

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def run(cmd, cwd=ROOT):
    return subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)


def main():
    exe = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build-fix" / "k"
    assert exe.exists(), f"compiler not found: {exe}"

    # 1. SKILL.md present with valid frontmatter
    skill = ROOT / "skills" / "klang" / "SKILL.md"
    assert skill.exists(), "skills/klang/SKILL.md missing"
    skill_txt = skill.read_text(encoding="utf-8")
    assert skill_txt.startswith("---\nname: klang\n"), "SKILL.md frontmatter invalid"

    # 2. k claims on bench/klang/blur.k (text + JSON + --only)
    r = run([str(exe), "claims", "--only", "blur", "--json", "bench/klang/blur.k"])
    assert r.returncode == 0, f"blur claims failed: {r.stderr}"
    d = json.loads(r.stdout)
    assert d["ok"] is True
    assert d["summary"]["functions"] == 1
    assert d["summary"]["proven_checks"] == 10
    assert d["summary"]["kept_checks"] == 0
    assert d["summary"]["assumed_ffi"] == 0
    assert d["functions"][0]["distinct_roots"] == [["src", "dst"]]

    with tempfile.TemporaryDirectory(prefix="klang_claims_test_") as td:
        tdp = Path(td)

        # 3. Failing checkfree reports kept_checks and exits 1
        bad_cf = tdp / "bad_cf.k"
        bad_cf.write_text(
            "checkfree fn get(xs: const i64[:], i: i64) -> i64 { xs[i] }\n"
            "fn main() {\n"
            "    var a: i64[>..] = [1, 2];\n"
            "    var idx: i64 = 0;\n"
            "    while idx < 5 { idx += 1; }\n"
            "    print(get(a[..], idx));\n"
            "}\n",
            encoding="utf-8",
        )
        r = run([str(exe), "claims", "--json", str(bad_cf)])
        assert r.returncode == 1, f"expected exit 1 for failing checkfree, got {r.returncode}"
        d = json.loads(r.stdout)
        assert d["ok"] is False
        assert d["summary"]["checkfree_failures"] >= 1
        assert d["summary"]["kept_checks"] >= 1

        # 4. Assumed FFI audit + --fail-on-assumed-ffi gate
        ffi_k = tdp / "ffi_audit.k"
        ffi_k.write_text(
            "extern fn abs(x: i32) -> i32;\n"
            "fn wrapper(x: i32) -> i32 { abs(x) }\n"
            "fn main() { print(wrapper(-5)); }\n",
            encoding="utf-8",
        )
        r = run([str(exe), "claims", "--json", str(ffi_k)])
        assert r.returncode == 0, f"expected exit 0 without FFI gate: {r.stderr}"
        d = json.loads(r.stdout)
        assert d["ok"] is True
        assert d["summary"]["assumed_ffi"] == 1
        assert d["assumed_ffi"][0]["name"] == "abs"
        wrap_fn = [f for f in d["functions"] if f["name"] == "wrapper"][0]
        assert "abs" in wrap_fn["assumed_ffi"]

        r2 = run([str(exe), "claims", "--fail-on-assumed-ffi", "--json", str(ffi_k)])
        assert r2.returncode == 1, f"expected exit 1 with --fail-on-assumed-ffi, got {r2.returncode}"
        d2 = json.loads(r2.stdout)
        assert d2["ok"] is False

        # 5. C restrict emission (-O0, -O2, --no-restrict) and runtime equivalence
        c_o0 = tdp / "blur_o0.c"
        c_o2 = tdp / "blur_o2.c"
        c_nr = tdp / "blur_nr.c"
        assert run([str(exe), "-o", str(c_o0), "-O0", "bench/klang/blur.k"]).returncode == 0
        assert "k_rhdr *__restrict " in c_o0.read_text(encoding="utf-8")
        assert run([str(exe), "-o", str(c_o2), "-O2", "bench/klang/blur.k"]).returncode == 0
        assert "uint8_t *__restrict " in c_o2.read_text(encoding="utf-8")
        assert run([str(exe), "-o", str(c_nr), "-O2", "--no-restrict", "bench/klang/blur.k"]).returncode == 0
        assert "__restrict" not in c_nr.read_text(encoding="utf-8")

        # Compile and run both restrict and no-restrict C binaries on a small kernel
        small_k = tdp / "small_blur.k"
        small_k.write_text(
            "checkfree fn add_into(src: u8[>..]&, dst: u8[>..]&) {\n"
            "    assert(src.len == dst.len);\n"
            "    for i in 0..src.len { dst[i] = src[i] + 1; }\n"
            "}\n"
            "fn main() {\n"
            "    var a: u8[>..] = [1, 2, 3, 4];\n"
            "    var b: u8[>..] = [0, 0, 0, 0];\n"
            "    add_into(a, b);\n"
            "    var sum: i64 = 0;\n"
            "    for v in b { sum += v; }\n"
            "    print(sum);\n"
            "}\n",
            encoding="utf-8",
        )
        r_jit = run([str(exe), "run", str(small_k)])
        assert r_jit.returncode == 0 and r_jit.stdout.strip() == "14", f"JIT failed: {r_jit.stdout} {r_jit.stderr}"
        exe_r = tdp / "small_r"
        exe_nr = tdp / "small_nr"
        assert run([str(exe), "build", str(small_k), "-o", str(exe_r)]).returncode == 0
        assert run([str(exe), "build", "--no-restrict", str(small_k), "-o", str(exe_nr)]).returncode == 0
        assert run([str(exe_r)]).stdout.strip() == "14"
        assert run([str(exe_nr)]).stdout.strip() == "14"

        # 6. --native-fallback-report (ready vs fallback JSON)
        r_ok = run([str(exe), "check", "--native-fallback-report=json", str(small_k)])
        assert r_ok.returncode == 0, f"expected native-ready exit 0: {r_ok.stdout} {r_ok.stderr}"
        d_ok = json.loads(r_ok.stdout)
        assert d_ok["fallback_specs"] == 0 and d_ok["native_ready"] >= 1

        # 6b. >8 parameters are now natively supported (0 fallbacks!)
        many_k = tdp / "many_native.k"
        many_k.write_text(
            "fn many(a: i64, b: i64, c: i64, d: i64, e: i64, f: i64, g: i64, h: i64, i: i64) -> i64 {\n"
            "    a + b + c + d + e + f + g + h + i\n"
            "}\n"
            "fn main() { print(many(1, 2, 3, 4, 5, 6, 7, 8, 9)); }\n",
            encoding="utf-8",
        )
        r_many = run([str(exe), "check", "-O0", "--native-fallback-report=json", str(many_k)])
        assert r_many.returncode == 0, f"expected >8 params native-ready exit 0: {r_many.stdout} {r_many.stderr}"
        d_many = json.loads(r_many.stdout)
        assert d_many["fallback_specs"] == 0, d_many

        # 6c. Aggregate extern arg still triggers native-fallback-report
        fb_k = tdp / "fb_test.k"
        fb_k.write_text(
            "struct Pair { a: i64 = 0, b: i64 = 0 }\n"
            'extern fn c_pair(p: Pair) -> i64 = "c_pair";\n'
            "fn main() { print(c_pair(Pair { a: 1, b: 2 })); }\n",
            encoding="utf-8",
        )
        r_fb = run([str(exe), "check", "-O0", "--native-fallback-report=json", str(fb_k)])
        assert r_fb.returncode == 1, f"expected exit 1 on native fallback, got {r_fb.returncode}"
        d_fb = json.loads(r_fb.stdout)
        assert d_fb["fallback_specs"] >= 1 and len(d_fb["fallbacks"]) >= 1
        assert d_fb["fallbacks"][0]["reason"]

        # 7. default abortfree; + explicit may_abort opt-out surfaced in `k claims`
        ma_k = tdp / "may_abort_claims.k"
        ma_k.write_text(
            "default abortfree;\n"
            "fn safe_inc(x: i64) -> i64 requires 0 <= x && x <= 100 ensures ok: result == x + 1 { return x + 1; }\n"
            "may_abort fn boundary_read(xs: const i64[:], i: i64) -> i64 { return xs[i]; }\n"
            "fn main() { let a: i64[2] = [1, 2]; print(safe_inc(1), boundary_read(a[..], 0)); }\n",
            encoding="utf-8",
        )
        r_ma = run([str(exe), "claims", "--json", str(ma_k)])
        assert r_ma.returncode == 0, f"may_abort claims failed: {r_ma.stdout} {r_ma.stderr}"
        d_ma = json.loads(r_ma.stdout)
        assert d_ma["ok"] is True and d_ma["summary"]["may_abort_functions"] == 1, d_ma
        ma_fn = [f for f in d_ma["functions"] if f["name"] == "boundary_read"][0]
        assert ma_fn["may_abort"] is True and ma_fn["abortfree"] is False, ma_fn
        safe_fn = [f for f in d_ma["functions"] if f["name"] == "safe_inc"][0]
        assert safe_fn["may_abort"] is False and safe_fn["abortfree"] is True, safe_fn

    print("claims_and_restrict.py: ALL PASS")


if __name__ == "__main__":
    main()
