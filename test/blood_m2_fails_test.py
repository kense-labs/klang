#!/usr/bin/env python3
"""End-to-end tests for Blood-inspired Milestone M2:
  1. `fails { E1, E2 }`, `fail expr;`, postfix `?` with subset-to-superset widening.
  2. `catch |e| ...`, `catch { ... }`, and `expr ?? default`.
  3. Void `fails` functions, `defer` LIFO unwind on error, `async fn` + `await f()?`.
  4. Optional `T?` postfix `?` propagation.
  5. Dual-backend parity (TinyCC JIT, native C11, `--backend=native`).
  6. Negative fail-closed tests (`unhandled_failure`) & v1.0 backwards compat (`fail` ident).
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


POSITIVE_SRC = """\
enum IoErr { NotFound, Denied { code: i64 } }
enum ParseErr { Empty, BadPort { raw: i64 } }

var g_defer_log: i64 = 0;

fn load_raw(id: i64) -> i64 fails { IoErr } {
    if id == 0 { fail IoErr.NotFound; }
    if id < 0 { fail IoErr.Denied { code: -id }; }
    return id * 10;
}

fn parse_port(v: i64) -> i64 fails { ParseErr } {
    if v == 10 { fail ParseErr.Empty; }
    if v > 65535 { fail ParseErr.BadPort { raw: v }; }
    return v;
}

fn read_port(id: i64) -> i64 fails { IoErr, ParseErr } {
    defer { g_defer_log = g_defer_log * 10 + 1; }
    let raw = load_raw(id)?;
    defer { g_defer_log = g_defer_log * 10 + 2; }
    let port = parse_port(raw)?;
    return port + 1;
}

fn validate_positive(x: i64) fails { ParseErr } {
    if x <= 0 { fail ParseErr.Empty; }
}

fn run_void_chain(x: i64) -> i64 fails { IoErr, ParseErr } {
    validate_positive(x)?;
    return x * 3;
}

async fn async_step(id: i64) -> i64 fails { IoErr, ParseErr } {
    let p = read_port(id)?;
    return p + 100;
}

async fn async_caller(id: i64) -> i64 fails { IoErr, ParseErr } {
    let v = (await async_step(id))?;
    return v;
}

fn opt_first(arr: const i64[:]) -> const i64&? {
    if arr.len == 0 { return null; }
    return &arr[0];
}

fn opt_plus_one(arr: const i64[:]) -> const i64&? {
    let p: const i64& = opt_first(arr)?;
    return p;
}

// Backwards-compatibility: `fail` remains a valid identifier in v1.0 code!
fn fail(x: i64) -> i64 { return x + 7; }

fn main() {
    // 1. Happy path + `??`
    assert((read_port(8) ?? 999) == 81);
    assert(g_defer_log == 21); // LIFO defers ran (2 then 1)

    // 2. Single-error catch
    let e0 = load_raw(-42) catch |e| match e {
        .NotFound => -1,
        .Denied d => -d.code,
    };
    assert(e0 == -42);

    // 3. Multi-error union widening + defer on early `?` return
    g_defer_log = 0;
    let r1 = read_port(0) catch |e| match e {
        .IoErr io => match io.val {
            .NotFound => 101,
            .Denied _ => 102,
        },
        .ParseErr _ => 200,
    };
    assert(r1 == 101);
    assert(g_defer_log == 1); // Only 1st defer ran before early `?` exit!

    g_defer_log = 0;
    let r2 = read_port(1) catch |e| match e {
        .IoErr _ => 100,
        .ParseErr pe => match pe.val {
            .Empty => 201,
            .BadPort _ => 202,
        },
    };
    assert(r2 == 201);
    assert(g_defer_log == 21); // Both defers ran before 2nd `?` exit!

    // 4. Fallback `??` on error
    assert((read_port(0) ?? 8080) == 8080);

    // 5. Void fails function + subset widening
    assert((run_void_chain(5) ?? -1) == 15);
    assert((run_void_chain(0) ?? -1) == -1);

    // 6. Async fn + fails + await ?
    let a_ok = async_caller(8).join() ?? -1;
    assert(a_ok == 181);
    let a_err = async_caller(0).join() ?? -9;
    assert(a_err == -9);

    // 7. Optional `T?` postfix `?`
    let empty: i64[0] = [];
    let nums: i64[2] = [77, 88];
    assert(opt_plus_one(empty) == null);
    let hit = opt_plus_one(nums);
    assert(hit != null && hit == 77);

    // 8. v1.0 backwards compat with `fail` identifier
    var c = fail(5);
    assert(c == 12);
    print("M2_OK\\n");
}
"""


def test_positive_backends(exe: str):
    with tempfile.TemporaryDirectory(prefix="k-m2-pos-") as tmp:
        root = Path(tmp)
        src = root / "m2_pos.k"
        src.write_text(POSITIVE_SRC)

        # 1. TinyCC JIT (`k run`)
        r_jit = run([exe, "run", str(src)], cwd=root)
        assert_eq(r_jit.returncode, 0, f"JIT run failed:\n{r_jit.stdout}\n{r_jit.stderr}")
        assert_eq(r_jit.stdout.strip(), "M2_OK", f"JIT output mismatch: {r_jit.stdout!r}")

        # 2. Native C11 (`k build`)
        exe_suf = ".exe" if os.name == "nt" else ""
        bin_c = root / f"m2_c{exe_suf}"
        r_bc = run([exe, "build", "-o", str(bin_c), str(src)], cwd=root)
        assert_eq(r_bc.returncode, 0, f"C11 build failed:\n{r_bc.stdout}\n{r_bc.stderr}")
        r_rc = run([str(bin_c)], cwd=root)
        assert_eq(r_rc.returncode, 0, f"C11 run failed: {r_rc.stderr}")
        assert_eq(r_rc.stdout.strip(), "M2_OK", "C11 output mismatch")

        # 3. Pure-K native backend (`--backend=native`, synchronous subset without async)
        if supports_native_backend():
            sync_src = root / "m2_sync.k"
            sync_src.write_text("""\
enum E1 { A }
enum E2 { B { v: i64 } }
fn f1(x: i64) -> i64 fails { E1 } { if x == 0 { fail E1.A; } return x + 1; }
fn f2(x: i64) -> i64 fails { E1, E2 } {
    let a = f1(x)?;
    if a > 10 { fail E2.B { v: a }; }
    return a * 2;
}
fn main() {
    assert((f2(3) ?? -1) == 8);
    let r = f2(20) catch |e| match e { .E1 _ => -1, .E2 b => match b.val { .B x => x.v } };
    assert(r == 21);
    print("M2_NATIVE_OK\\n");
}
""")
            bin_nat = root / f"m2_nat{exe_suf}"
            r_bn = run([exe, "build", "--backend=native", "-o", str(bin_nat), str(sync_src)], cwd=root)
            assert_eq(r_bn.returncode, 0, f"native backend build failed:\n{r_bn.stdout}\n{r_bn.stderr}")
            r_rn = run([str(bin_nat)], cwd=root)
            assert_eq(r_rn.returncode, 0, f"native backend run failed: {r_rn.stderr}")
            assert_eq(r_rn.stdout.strip(), "M2_NATIVE_OK", "native backend output mismatch")


def test_negative_rejections(exe: str):
    cases = [
        (
            "discarded_fallible",
            "enum E { A }\nfn f() -> i64 fails { E } { return 1; }\nfn main() { f(); }\n",
            "unhandled_failure",
        ),
        (
            "subset_violation",
            "enum E1 { A }\nenum E2 { B }\nfn g() -> i64 fails { E2 } { fail E2.B; }\nfn f() -> i64 fails { E1 } { let x = g()?; return x; }\nfn main() { let _ = f() ?? 0; }\n",
            "unhandled_failure",
        ),
        (
            "try_in_non_fails",
            "enum E { A }\nfn g() -> i64 fails { E } { fail E.A; }\nfn main() { let _ = g()?; }\n",
            "unhandled_failure",
        ),
        (
            "undeclared_fail_type",
            "enum E1 { A }\nenum E2 { B }\nfn f() -> i64 fails { E1, i64 } { fail E2.B; }\nfn main() { let _ = f() ?? 0; }\n",
            "unhandled_failure",
        ),
    ]
    with tempfile.TemporaryDirectory(prefix="k-m2-neg-") as tmp:
        root = Path(tmp)
        for name, code, expected_code in cases:
            p = root / f"{name}.k"
            p.write_text(code)
            r = run([exe, "check", "--diagnostics", "json", str(p)], cwd=root)
            assert_true(r.returncode != 0, f"{name} should have been rejected!")
            diags = json.loads(r.stdout)
            assert_true(len(diags) >= 1, f"{name}: expected >=1 diagnostic")
            assert_eq(diags[0]["code"], expected_code, f"{name}: wrong diag code: {diags}")


def main():
    exe = str(Path(sys.argv[1]).resolve()) if len(sys.argv) > 1 else str(DEFAULT_EXE)
    test_positive_backends(exe)
    print("PASS: M2 fails/?/catch/?? positive + defer + async + T? + 3-backend parity")
    test_negative_rejections(exe)
    print("PASS: M2 fail-closed negative rejections & unhandled_failure diag codes")


if __name__ == "__main__":
    main()
