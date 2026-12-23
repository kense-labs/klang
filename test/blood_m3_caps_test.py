#!/usr/bin/env python3
"""End-to-end tests for Blood-inspired Milestone M3:
  1. Static typed capabilities `needs { Fs, Net, Clock, Rand, Env, Proc, Console, Threads, Ffi, Async }`.
  2. Composing `needs { ... }` with `fails { ... }` in either order.
  3. Module-level `default needs {};` directive.
  4. Lexical `provide { Fs = mem, Clock = clk } { ... }` static capability discharge & binding.
  5. Transitive capability inference on unannotated callees + `k claims --json` + `k query caps --json`.
  6. Fail-closed negative rejections (`cap_missing` diagnostic code).
"""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_EXE = ROOT / "build" / "k"


def run(cmd, cwd):
    return subprocess.run(cmd, cwd=cwd, text=True, capture_output=True)


def assert_eq(a, b, msg):
    if a != b:
        raise AssertionError(f"{msg}: expected {b!r}, got {a!r}")


def assert_true(cond, msg):
    if not cond:
        raise AssertionError(msg)


def test_positive_and_audit(exe: str):
    with tempfile.TemporaryDirectory(prefix="k-m3-pos-") as tmp:
        root = Path(tmp)
        src = root / "m3_caps.k"
        src.write_text("""\
import os;
import time;
import testing;

enum AppErr { Missing }

fn pure_math(x: i64) -> i64 needs {} {
    return x * 2 + 1;
}

fn check_file_and_time(path: const u8[:]) -> i64 needs { Fs, Clock } {
    let _ = file_exists(path);
    return time::now_unix();
}

// Combining `needs` and `fails` in both orders!
fn combined_a(x: i64) -> i64 needs { Console } fails { AppErr } {
    if x < 0 { fail AppErr.Missing; }
    print("");
    return x + 1;
}

fn combined_b(x: i64) -> i64 fails { AppErr } needs { Console } {
    let v = combined_a(x)?;
    return v * 2;
}

// Unannotated helper calling Fs (transitive inference should detect Fs!)
fn unannotated_fs_helper(path: const u8[:]) -> bool {
    return file_exists(path);
}

// Pure-signature test using lexical `provide { Fs = mem, Clock = clk }` to discharge Fs & Clock!
fn sandboxed_test() -> i64 needs {} {
    var mem = testing::MemFs {};
    let _ = testing::memfs_write_text(mem, "cfg.txt", "42");
    var clk = testing::FakeClock { now_ns: 1000 };
    let res = provide { Fs = &mem, Clock = clk } {
        var out: u8[>..] = [];
        let ok = testing::memfs_read_text(Fs, "cfg.txt", out);
        assert(ok && out[..] == "42");
        assert(testing::fake_clock_now_ns(Clock) == 1000);
        // Static capability discharge: calling `needs { Fs, Clock }` inside `provide { Fs, Clock }`!
        let _ = check_file_and_time("/nonexistent_k_m3_probe");
        pure_math(20)
    };
    return res;
}

fn main() {
    assert(pure_math(10) == 21);
    assert((combined_b(4) ?? -1) == 10);
    assert(sandboxed_test() == 41);
    let _ = unannotated_fs_helper("/nonexistent_k_m3_probe");
    print("M3_OK\\n");
}
""")
        # 1. JIT run
        r_jit = run([exe, "run", str(src)], cwd=root)
        assert_eq(r_jit.returncode, 0, f"M3 JIT failed:\n{r_jit.stdout}\n{r_jit.stderr}")
        assert_eq(r_jit.stdout.strip(), "M3_OK", f"M3 JIT output: {r_jit.stdout!r}")

        # 2. Native C11 build + run
        bin_c = root / "m3_c"
        r_bc = run([exe, "build", "-o", str(bin_c), str(src)], cwd=root)
        assert_eq(r_bc.returncode, 0, f"M3 C11 build failed:\n{r_bc.stderr}")
        r_rc = run([str(bin_c)], cwd=root)
        assert_eq(r_rc.returncode, 0, f"M3 C11 run failed: {r_rc.stderr}")
        assert_eq(r_rc.stdout.strip(), "M3_OK", "M3 C11 output")

        # 3. k query caps --json
        rq1 = run([exe, "query", "caps", "check_file_and_time", "--json", str(src)], cwd=root)
        assert_eq(rq1.returncode, 0, f"query caps failed: {rq1.stdout}\n{rq1.stderr}")
        jq1 = json.loads(rq1.stdout)
        assert_true(jq1["explicit_needs"], f"expected explicit_needs=true: {jq1}")
        assert_eq(set(jq1["declared_caps"]), {"Fs", "Clock"}, f"declared_caps: {jq1}")

        rq2 = run([exe, "query", "caps", "unannotated_fs_helper", "--json", str(src)], cwd=root)
        assert_eq(rq2.returncode, 0, f"query caps unannotated failed: {rq2.stdout}\n{rq2.stderr}")
        jq2 = json.loads(rq2.stdout)
        assert_true(not jq2["explicit_needs"], f"expected explicit_needs=false: {jq2}")
        assert_eq(set(jq2["inferred_caps"]), {"Fs"}, f"inferred_caps should detect Fs: {jq2}")

        # 4. k claims --json emits capabilities array
        rc = run([exe, "claims", "--json", str(src)], cwd=root)
        assert_eq(rc.returncode, 0, f"k claims failed: {rc.stdout}\n{rc.stderr}")
        jc = json.loads(rc.stdout)
        by_fn = {f["name"]: f for f in jc["functions"]}
        assert_eq(set(by_fn["check_file_and_time"]["capabilities"]), {"Fs", "Clock"}, f"claims caps: {by_fn['check_file_and_time']}")
        assert_eq(set(by_fn["unannotated_fs_helper"]["capabilities"]), {"Fs"}, f"claims transitive caps: {by_fn['unannotated_fs_helper']}")


def test_default_needs_and_negatives(exe: str):
    cases = [
        (
            "empty_needs_print",
            'fn bad() needs {} { print("no\\n"); }\nfn main() { bad(); }\n',
            "Console",
        ),
        (
            "missing_fs_cap",
            'import os;\nfn bad() needs { Clock } { let _ = file_exists("x"); }\nfn main() { bad(); }\n',
            "Fs",
        ),
        (
            "transitive_unannotated_fs",
            'import os;\nfn hidden() -> bool { return file_exists("x"); }\nfn bad() needs { Console } { let _ = hidden(); }\nfn main() { bad(); }\n',
            "Fs",
        ),
        (
            "default_needs_empty_rejects_print",
            'default needs {};\nfn bad() { print("nope\\n"); }\nfn main() needs { Console } { bad(); }\n',
            "Console",
        ),
    ]
    with tempfile.TemporaryDirectory(prefix="k-m3-neg-") as tmp:
        root = Path(tmp)
        for name, code, missing_cap in cases:
            p = root / f"{name}.k"
            p.write_text(code)
            r = run([exe, "check", "--diagnostics", "json", str(p)], cwd=root)
            assert_true(r.returncode != 0, f"{name} should have been rejected!")
            diags = json.loads(r.stdout)
            assert_eq(diags[0]["code"], "cap_missing", f"{name}: wrong diag code: {diags}")
            assert_true(missing_cap in diags[0]["message"], f"{name}: expected {missing_cap} in message: {diags[0]['message']}")

        # Positive default needs {}: unannotated pure fn + explicit needs { Console } main passes!
        ok_p = root / "default_needs_ok.k"
        ok_p.write_text("""\
default needs {};
fn add(a: i64, b: i64) -> i64 { return a + b; }
fn main() needs { Console } {
    assert(add(2, 3) == 5);
    print("DEF_NEEDS_OK\\n");
}
""")
        ro = run([exe, "run", str(ok_p)], cwd=root)
        assert_eq(ro.returncode, 0, f"default needs ok failed:\n{ro.stdout}\n{ro.stderr}")
        assert_eq(ro.stdout.strip(), "DEF_NEEDS_OK", "default needs ok output")


def main():
    exe = str(Path(sys.argv[1]).resolve()) if len(sys.argv) > 1 else str(DEFAULT_EXE)
    test_positive_and_audit(exe)
    print("PASS: M3 static capabilities (needs, provide, claims JSON, query caps, 2-backend)")
    test_default_needs_and_negatives(exe)
    print("PASS: M3 default needs {} & fail-closed negative rejections (cap_missing)")


if __name__ == "__main__":
    main()
