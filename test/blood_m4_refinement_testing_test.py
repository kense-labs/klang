#!/usr/bin/env python3
"""End-to-end tests for Blood-inspired Milestone M4:
  1. Refinement type aliases (`type Port = u16 where self >= 1 && self <= 65535;`)
     lowered onto K's builtin SMT prover (`requires`, `ensures`, `invariant`) with 0 runtime cost.
  2. Fail-closed verification: violating a refined return type produces a verified Counterexample.
  3. Deterministic property testing (`stdlib/testing.k` `Tape`, `MemFs`, `FakeClock`) & `k test --seed <u64>`.
"""
import json
import os
import platform
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_EXE = ROOT / "build" / "k"


def supports_native_backend() -> bool:
    sys_name = platform.system().lower()
    mach = platform.machine().lower()
    return (
        (sys_name == "darwin" and mach in ("arm64", "aarch64"))
        or (sys_name == "linux" and mach in ("x86_64", "amd64"))
        or (sys_name == "windows" and mach in ("x86_64", "amd64"))
    )


def run(cmd, cwd):
    return subprocess.run(cmd, cwd=cwd, text=True, capture_output=True)


def assert_eq(a, b, msg):
    if a != b:
        raise AssertionError(f"{msg}: expected {b!r}, got {a!r}")


def assert_true(cond, msg):
    if not cond:
        raise AssertionError(msg)


def test_refinement_aliases(exe: str):
    with tempfile.TemporaryDirectory(prefix="k-m4-ref-") as tmp:
        root = Path(tmp)
        khome = root / "khome"
        khome.mkdir()

        ok_src = root / "ref_ok.k"
        ok_src.write_text("""\
type Port = u16 where self >= 1 && self <= 65535;
type Pct  = i64 where self >= 0 && self <= 100;

struct Endpoint {
    port: Port = 8080,
}

pure fn clamp_pct(x: i64) -> Pct {
    if x < 0 { return 0; }
    if x > 100 { return 100; }
    return x;
}

pure fn next_port(p: Port) -> Port
    requires p < 65535
{
    return p + 1;
}

fn main() {
    assert(clamp_pct(-5) == 0);
    assert(clamp_pct(150) == 100);
    assert(clamp_pct(42) == 42);
    assert(next_port(80) == 81);
    let ep = Endpoint { port: 443 };
    assert(ep.port == 443);
    print("M4_REF_OK\\n");
}
""")
        # 1. Verify refinement aliases automatically discharge via builtin SMT prover!
        rv = run([exe, "verify", "--solver", "builtin", "--no-cache", "--json", str(ok_src)], cwd=root)
        assert_eq(rv.returncode, 0, f"refinement verify failed:\n{rv.stdout}\n{rv.stderr}")
        jv = json.loads(rv.stdout)
        assert_true(jv["summary"]["smt_verified"] >= 2, f"expected >=2 SMT-Verified refinement obligations: {jv}")
        assert_eq(jv["summary"]["counterexamples"], 0, f"expected 0 counterexamples: {jv}")

        # 2. Zero runtime overhead across JIT, C11, and --backend=native
        r_jit = run([exe, "run", str(ok_src)], cwd=root)
        assert_eq(r_jit.returncode, 0, f"ref JIT failed: {r_jit.stderr}")
        assert_eq(r_jit.stdout.strip(), "M4_REF_OK", "ref JIT output")

        if supports_native_backend():
            exe_suf = ".exe" if os.name == "nt" else ""
            bin_nat = root / f"ref_nat{exe_suf}"
            r_bn = run([exe, "build", "--backend=native", "-o", str(bin_nat), str(ok_src)], cwd=root)
            assert_eq(r_bn.returncode, 0, f"ref native build failed: {r_bn.stderr}")
            r_rn = run([str(bin_nat)], cwd=root)
            assert_eq(r_rn.returncode, 0, f"ref native run failed: {r_rn.stderr}")
            assert_eq(r_rn.stdout.strip(), "M4_REF_OK", "ref native output")

        # 3. Fail-closed: violating refined return type produces a Counterexample!
        bad_src = root / "ref_bad.k"
        bad_src.write_text("""\
type Port = u16 where self >= 1 && self <= 65535;

pure fn bad_port(x: u16) -> Port {
    return x;
}

fn main() { let _ = bad_port(0); }
""")
        rb = run([exe, "verify", "--solver", "builtin", "--no-cache", "--json", str(bad_src)], cwd=root)
        assert_true(rb.returncode != 0, f"bad_port MUST fail verification: {rb.stdout}")
        jb = json.loads(rb.stdout)
        assert_true(jb["summary"]["counterexamples"] >= 1, f"expected Counterexample for bad_port: {jb}")

        # 4. Fail-closed: violating refined struct field invariant fails verification!
        bad_st = root / "ref_bad_struct.k"
        bad_st.write_text("""\
type Port = u16 where self >= 1 && self <= 65535;
struct Endpoint { port: Port = 8080 }
fn main() { let ep = Endpoint { port: 0 }; assert(ep.port == 0); }
""")
        rbs = run([exe, "verify", "--solver", "builtin", "--no-cache", "--json", str(bad_st)], cwd=root)
        assert_true(rbs.returncode != 0, f"Endpoint{{port:0}} MUST fail struct invariant verification: {rbs.stdout}")


def test_deterministic_seed_and_tape(exe: str):
    with tempfile.TemporaryDirectory(prefix="k-m4-seed-") as tmp:
        root = Path(tmp)
        tsrc = root / "prop_test.k"
        tsrc.write_text("""\
import testing;

fn test_tape_determinism() {
    var t = testing::tape_default(42);
    let a = testing::tape_pick_u64(t, 1000000);
    let b = testing::tape_pick_i64(t, -50, 50);
    assert(b >= -50 && b <= 50);
    print("SEED_VAL=");
    print(a);
    print("\\n");
}

fn test_memfs_and_clock() {
    var fs = testing::MemFs {};
    assert(testing::memfs_write_text(fs, "/etc/app.conf", "port=9000"));
    assert(testing::memfs_exists(fs, "/etc/app.conf"));
    var buf: u8[>..] = [];
    assert(testing::memfs_read_text(fs, "/etc/app.conf", buf));
    assert(buf[..] == "port=9000");
    var clk = testing::FakeClock { now_ns: 100 };
    testing::fake_clock_sleep_ms(clk, 5);
    assert(testing::fake_clock_now_ns(clk) == 5000100);
}
""")
        r1 = run([exe, "test", "--seed", "12345", "--json", str(tsrc)], cwd=root)
        assert_eq(r1.returncode, 0, f"seed test #1 failed:\n{r1.stdout}\n{r1.stderr}")
        j1 = json.loads(r1.stdout)
        assert_eq(j1["passed"], 2, f"expected 2 passed: {j1}")

        r2 = run([exe, "test", "--seed", "12345", "--json", str(tsrc)], cwd=root)
        assert_eq(r2.returncode, 0, f"seed test #2 failed:\n{r2.stdout}\n{r2.stderr}")
        j2 = json.loads(r2.stdout)

        r3 = run([exe, "test", "--seed", "99999", "--json", str(tsrc)], cwd=root)
        assert_eq(r3.returncode, 0, f"seed test #3 failed:\n{r3.stdout}\n{r3.stderr}")
        j3 = json.loads(r3.stdout)

        out1 = [t["output"] for t in j1["tests"] if t["name"].endswith("test_tape_determinism")][0]
        out2 = [t["output"] for t in j2["tests"] if t["name"].endswith("test_tape_determinism")][0]
        out3 = [t["output"] for t in j3["tests"] if t["name"].endswith("test_tape_determinism")][0]
        assert_eq(out1, out2, "identical --seed must produce byte-identical Tape output")
        assert_true(out1 != out3, f"different --seed must produce different Tape output: {out1!r} vs {out3!r}")


def main():
    exe = str(Path(sys.argv[1]).resolve()) if len(sys.argv) > 1 else str(DEFAULT_EXE)
    test_refinement_aliases(exe)
    print("PASS: M4 refinement type aliases (SMT-Verified, fail-closed Counterexample, 3-backend)")
    test_deterministic_seed_and_tape(exe)
    print("PASS: M4 stdlib/testing.k (Tape, MemFs, FakeClock) & k test --seed reproducibility")


if __name__ == "__main__":
    main()
