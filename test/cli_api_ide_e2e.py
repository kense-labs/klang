#!/usr/bin/env python3
from __future__ import annotations
"""E2E tests for v1.5 MoonBit-inspired AI-native toolchain & language tracks:
  Track 1: `k api` (.ki contract interface summary, --json, --include-docs, --only, --write, --check drift)
  Track 2: `k ide` (stateless outline, def, refs, hover, symbols in text & --json)
  Track 3: `k test --update` (inline snapshot mismatch -> rewrite -> re-run pass)
  Track 4: `k test --doc` (/// ```k run / check / compile_fail / ignore)
  Track 5: `readonly` struct & field encapsulation cross-namespace rejection (`readonly_violation`)
  Track 6: byte-slice `match` patterns (`"GET"`, `"PUT ", ..rest`, `[0x16, 0x03, ver, ..body]`, `checkfree`)
"""

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STDLIB = ROOT / "stdlib"


def run_k(exe: Path, args: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(
        [str(exe)] + args,
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        timeout=60,
    )


def test_k_api(exe: Path, td: Path) -> None:
    mod = td / "api_demo.k"
    mod.write_text(
        "namespace demo;\n"
        "import std;\n"
        "/// Account balance container.\n"
        "readonly struct Account {\n"
        "    id: i64 = 0,\n"
        "    balance: i64 = 0,\n"
        "    invariant non_neg: self.balance >= 0,\n"
        "}\n"
        "struct Wallet {\n"
        "    readonly amount: i64 = 0,\n"
        "    tag: i64 = 0,\n"
        "}\n"
        "enum ApiErr { Denied, Empty }\n"
        "/// Compute a checked sum.\n"
        "pure checkfree fn add_pos(a: i64, b: i64) -> i64\n"
        "    requires pos: a >= 0 && b >= 0 && a <= 1000 && b <= 1000\n"
        "    ensures ok: result == a + b\n"
        "{\n"
        "    return a + b;\n"
        "}\n"
        "fn open_acct(id: i64) -> Account fails { ApiErr } {\n"
        "    if id <= 0 { fail ApiErr.Denied; }\n"
        "    return Account { id: id, balance: 0 };\n"
        "}\n",
        encoding="utf-8",
    )

    # 1. Text output contains readonly, invariant, pure/checkfree, requires/ensures, fails
    r = run_k(exe, ["api", "--stdlib", str(STDLIB), str(mod)])
    assert r.returncode == 0, f"k api failed: {r.stderr}\n{r.stdout}"
    out = r.stdout
    assert "readonly struct demo::Account" in out, out
    assert "invariant non_neg:" in out and "self.balance >= 0" in out, out
    assert "readonly amount: i64" in out, out
    assert "checkfree pure fn demo::add_pos" in out, out
    assert "requires pos:" in out and "ensures ok:" in out, out
    assert "fails { demo::ApiErr }" in out, out
    assert "__k_res_" not in out, out
    # Stdlib noise must not leak into target file API
    assert "fmt::Args" not in out and "ByteSet" not in out, out

    # 2. --json and --include-docs
    rj = run_k(exe, ["api", "--json", "--include-docs", "--stdlib", str(STDLIB), str(mod)])
    assert rj.returncode == 0, rj.stderr
    data = json.loads(rj.stdout)
    names = [e["name"] for e in data["entries"]]
    assert "demo::Account" in names and "demo::add_pos" in names and "demo::open_acct" in names, names
    acct_ent = [e for e in data["entries"] if e["name"] == "demo::Account"][0]
    assert "Account balance container." in acct_ent.get("doc", ""), acct_ent

    # 3. --only prefix filter
    ro = run_k(exe, ["api", "--only", "demo::add", "--stdlib", str(STDLIB), str(mod)])
    assert ro.returncode == 0, ro.stderr
    assert "demo::add_pos" in ro.stdout and "demo::open_acct" not in ro.stdout, ro.stdout

    # 4. --write and --check (pass then drift fail)
    ki = td / "api_demo.ki"
    rw = run_k(exe, ["api", "--write", str(ki), "--stdlib", str(STDLIB), str(mod)])
    assert rw.returncode == 0 and ki.exists(), rw.stderr
    rc_ok = run_k(exe, ["api", "--check", str(ki), "--stdlib", str(STDLIB), str(mod)])
    assert rc_ok.returncode == 0, f"k api --check should pass: {rc_ok.stderr}\n{rc_ok.stdout}"

    # Mutate signature -> --check must fail with diff
    mod.write_text(mod.read_text(encoding="utf-8").replace("b: i64", "b: i32"), encoding="utf-8")
    rc_bad = run_k(exe, ["api", "--check", str(ki), "--stdlib", str(STDLIB), str(mod)])
    assert rc_bad.returncode == 1, f"k api --check should fail on drift: {rc_bad.returncode}"
    assert "API contract drift detected" in rc_bad.stderr, rc_bad.stderr
    assert "-" in rc_bad.stderr and "+" in rc_bad.stderr, rc_bad.stderr
    # 5. Ill-typed file fails closed in `k api`
    bad_api = td / "bad_api.k"
    bad_api.write_text("fn broken(x: i64) -> i64 { return \"bad\"; }\n", encoding="utf-8")
    r_bad_api = run_k(exe, ["api", "--stdlib", str(STDLIB), str(bad_api)])
    assert r_bad_api.returncode != 0, "k api must fail closed on type errors"
    print("  [PASS] Track 1: k api (.ki, --json, --include-docs, --only, --write, --check drift, fail-closed typecheck)")


def test_k_ide(exe: Path, td: Path) -> None:
    f = td / "ide_demo.k"
    f.write_text(
        "import std;\n"
        "/// Add two numbers.\n"
        "fn helper_sum(a: i64, b: i64) -> i64 {\n"
        "    return a + b;\n"
        "}\n"
        "fn main() {\n"
        "    let v = helper_sum(20, 22);\n"
        "    print(v);\n"
        "}\n",
        encoding="utf-8",
    )

    # outline (text & json)
    r_out = run_k(exe, ["ide", "outline", "--stdlib", str(STDLIB), str(f)])
    assert r_out.returncode == 0, r_out.stderr
    assert "fn helper_sum" in r_out.stdout and "fn main" in r_out.stdout, r_out.stdout
    assert "Content-Length:" not in r_out.stdout, "headless LSP leaked JSON-RPC header!"

    r_out_j = run_k(exe, ["ide", "outline", "--json", "--stdlib", str(STDLIB), str(f)])
    assert r_out_j.returncode == 0, r_out_j.stderr
    syms = json.loads(r_out_j.stdout)
    assert any(s.get("name") == "helper_sum" for s in syms), syms

    # def at call site `helper_sum` on line 7 col 15 (1-based)
    r_def = run_k(exe, ["ide", "def", "--stdlib", str(STDLIB), f"{f}:7:15"])
    assert r_def.returncode == 0, r_def.stderr
    assert ":3:" in r_def.stdout and "fn helper_sum" in r_def.stdout, r_def.stdout

    # refs at def site line 3 col 6
    r_refs = run_k(exe, ["ide", "refs", "--json", "--stdlib", str(STDLIB), f"{f}:3:6"])
    assert r_refs.returncode == 0, r_refs.stderr
    refs = json.loads(r_refs.stdout)
    assert len(refs) >= 2, f"expected >=2 refs (def + call), got {refs}"

    # hover at call site line 7 col 15
    r_hov = run_k(exe, ["ide", "hover", "--stdlib", str(STDLIB), f"{f}:7:15"])
    assert r_hov.returncode == 0, r_hov.stderr
    assert "helper_sum" in r_hov.stdout and "i64" in r_hov.stdout, r_hov.stdout

    # symbols workspace query (explicit file + optional default `.` dir)
    r_sym = run_k(exe, ["ide", "symbols", "helper", str(f), "--stdlib", str(STDLIB)])
    assert r_sym.returncode == 0, r_sym.stderr
    assert "helper_sum" in r_sym.stdout, r_sym.stdout

    # Cross-file def/refs + local shadowing disambiguation + optional root dir for `symbols`
    ide_dir = td / "ide_proj"
    ide_dir.mkdir()
    (ide_dir / "helper_mod.k").write_text(
        "namespace hm;\n"
        "fn target_val() -> i64 { return 7; }\n",
        encoding="utf-8",
    )
    main_ide = ide_dir / "main.k"
    main_ide.write_text(
        "import std;\n"
        "import .helper_mod;\n"
        "fn main() {\n"
        "    let x = hm::target_val();\n"
        "    let target_val = x + 1;\n"
        "    print(target_val);\n"
        "}\n",
        encoding="utf-8",
    )
    # Line 4 col 18 is `hm::target_val` -> must jump to helper_mod.k:2
    r_xdef = run_k(exe, ["ide", "def", "--stdlib", str(STDLIB), f"{main_ide}:4:18"])
    assert r_xdef.returncode == 0, r_xdef.stderr
    assert "helper_mod.k:2:" in r_xdef.stdout, r_xdef.stdout
    # Line 6 col 12 is local `target_val` -> must jump to main.k:5 (NOT helper_mod.k!)
    r_sdef = run_k(exe, ["ide", "def", "--stdlib", str(STDLIB), f"{main_ide}:6:12"])
    assert r_sdef.returncode == 0, r_sdef.stderr
    assert "main.k:5:" in r_sdef.stdout and "helper_mod.k" not in r_sdef.stdout, r_sdef.stdout
    # Optional 2nd arg for `k ide symbols` (defaults to `.` -> resolves main.k)
    r_sym_dir = run_k(exe, ["ide", "symbols", "target_val", "--stdlib", str(STDLIB)], cwd=ide_dir)
    assert r_sym_dir.returncode == 0, r_sym_dir.stderr
    assert "target_val" in r_sym_dir.stdout, r_sym_dir.stdout
    print("  [PASS] Track 2: k ide (outline, def, refs, hover, symbols, cross-file & shadowing disambiguation)")


def test_inline_snapshots(exe: Path, td: Path) -> None:
    tf = td / "snap_demo_test.k"
    tf.write_text(
        "import std;\n"
        "import testing;\n"
        "fn test_snap_greeting() {\n"
        "    let got = \"hello, \\\"moon\\\"\\nline2\";\n"
        "    testing::expect_snapshot(\"greet\", got, \"STALE\");\n"
        "}\n",
        encoding="utf-8",
    )

    # 1. Fails before update with clear hint
    r1 = run_k(exe, ["test", "--stdlib", str(STDLIB), str(tf)])
    assert r1.returncode == 1, f"expected snapshot mismatch failure: {r1.stdout}\n{r1.stderr}"
    assert "k test --update" in r1.stdout, r1.stdout

    # 2. `k test --update --json` rewrites inline literal and succeeds
    r2 = run_k(exe, ["test", "--update", "--json", "--stdlib", str(STDLIB), str(tf)])
    assert r2.returncode == 0, f"k test --update failed: {r2.stdout}\n{r2.stderr}"
    j2 = json.loads(r2.stdout)
    assert j2["ok"] is True and j2.get("snapshots_updated") == 1, j2
    updated_src = tf.read_text(encoding="utf-8")
    assert '"STALE"' not in updated_src and 'hello, \\"moon\\"\\nline2' in updated_src, updated_src

    # 3. Subsequent normal `k test` now passes without --update
    r3 = run_k(exe, ["test", "--stdlib", str(STDLIB), str(tf)])
    assert r3.returncode == 0, f"k test after --update failed: {r3.stdout}\n{r3.stderr}"

    # 4. Two distinct test functions sharing the same snapshot id `"out"` must NOT clobber each other
    tf2 = td / "snap_scoped_test.k"
    tf2.write_text(
        "import std;\n"
        "import testing;\n"
        "fn test_alpha() {\n"
        "    testing::expect_snapshot(\"out\", \"alpha-new\", \"alpha-old\");\n"
        "}\n"
        "fn test_beta() {\n"
        "    testing::expect_snapshot(\"out\", \"beta-new\", \"beta-old\");\n"
        "}\n",
        encoding="utf-8",
    )
    r4 = run_k(exe, ["test", "-u", "--json", "--stdlib", str(STDLIB), str(tf2)])
    assert r4.returncode == 0, f"scoped snapshot update failed: {r4.stdout}\n{r4.stderr}"
    j4 = json.loads(r4.stdout)
    assert j4["ok"] is True and j4.get("snapshots_updated") == 2, j4
    r5 = run_k(exe, ["test", "--stdlib", str(STDLIB), str(tf2)])
    assert r5.returncode == 0, f"scoped snapshot re-run failed: {r5.stdout}\n{r5.stderr}"
    print("  [PASS] Track 3: k test --update (inline snapshot mismatch -> fn-scoped atomic rewrite -> pass)")


def test_doc_tests(exe: Path, td: Path) -> None:
    df = td / "doc_lib.k"
    df.write_text(
        "namespace mydoc;\n"
        "/// Executable run example calling documented module function directly:\n"
        "/// ```k\n"
        "/// let x = mydoc::double_it(21);\n"
        "/// assert(x == 42);\n"
        "/// ```\n"
        "/// Typecheck-only example:\n"
        "/// ```k check\n"
        "/// fn main() {\n"
        "///     let y: i64 = 7;\n"
        "///     assert(y == 7);\n"
        "/// }\n"
        "/// ```\n"
        "/// Must fail typechecking:\n"
        "/// ```k compile_fail\n"
        "/// let bad: i64 = \"not an int\";\n"
        "/// ```\n"
        "/// Ignored example (never executed, counted in skipped):\n"
        "/// ```k ignore\n"
        "/// this is not valid K syntax @@@\n"
        "/// ```\n"
        "fn double_it(n: i64) -> i64 { return n * 2; }\n",
        encoding="utf-8",
    )

    r = run_k(exe, ["test", "--doc", "--json", "--stdlib", str(STDLIB), str(df)])
    assert r.returncode == 0, f"k test --doc failed: {r.stdout}\n{r.stderr}"
    j = json.loads(r.stdout)
    assert j["ok"] is True and j["passed"] == 3 and j["failed"] == 0 and j["skipped"] == 1, j
    print("  [PASS] Track 4: k test --doc (auto-import library fn, run, check, compile_fail, ignore->skipped)")


def test_readonly_cross_ns(exe: Path, td: Path) -> None:
    lib = td / "vault_lib.k"
    lib.write_text(
        "namespace vault;\n"
        "readonly struct Secret {\n"
        "    code: i64 = 0,\n"
        "}\n"
        "struct Meter {\n"
        "    readonly ticks: i64 = 0,\n"
        "    label: i64 = 0,\n"
        "}\n"
        "fn make_secret(c: i64) -> Secret { return Secret { code: c }; }\n"
        "fn bump(m: Meter&) { m.ticks += 1; }\n",
        encoding="utf-8",
    )

    # 1. Valid external reader + mutable sibling field
    ok_use = td / "use_ok.k"
    ok_use.write_text(
        "import std;\n"
        "import .vault_lib;\n"
        "fn main() {\n"
        "    let s = vault::make_secret(99);\n"
        "    var m = vault::Meter { ticks: 5, label: 1 };\n"
        "    vault::bump(m);\n"
        "    m.label = 2;\n"
        "    assert(s.code == 99 && m.ticks == 6 && m.label == 2);\n"
        "}\n",
        encoding="utf-8",
    )
    r_ok = run_k(exe, ["run", "--stdlib", str(STDLIB), str(ok_use)])
    assert r_ok.returncode == 0, f"valid readonly read failed: {r_ok.stderr}\n{r_ok.stdout}"

    # 2. Invalid external construction of `readonly struct`
    bad_ctor = td / "bad_ctor.k"
    bad_ctor.write_text(
        "import .vault_lib;\n"
        "fn main() {\n"
        "    let _ = vault::Secret { code: 1 };\n"
        "}\n",
        encoding="utf-8",
    )
    r_bc = run_k(exe, ["check", "--diagnostics", "json", "--stdlib", str(STDLIB), str(bad_ctor)])
    assert r_bc.returncode != 0, "external construction of readonly struct must fail"
    raw_bc = r_bc.stderr.strip() or r_bc.stdout.strip()
    j_bc = json.loads(raw_bc)
    diags_bc = j_bc if isinstance(j_bc, list) else j_bc.get("diagnostics", [])
    assert any(d.get("code") == "readonly_violation" for d in diags_bc), diags_bc

    # 3. Invalid external mutation of `readonly` field
    bad_mut = td / "bad_mut.k"
    bad_mut.write_text(
        "import .vault_lib;\n"
        "fn main() {\n"
        "    var m = vault::Meter { ticks: 5, label: 1 };\n"
        "    m.ticks = 9;\n"
        "}\n",
        encoding="utf-8",
    )
    r_bm = run_k(exe, ["check", "--diagnostics", "json", "--stdlib", str(STDLIB), str(bad_mut)])
    assert r_bm.returncode != 0, "external mutation of readonly field must fail"
    raw_bm = r_bm.stderr.strip() or r_bm.stdout.strip()
    j_bm = json.loads(raw_bm)
    diags_bm = j_bm if isinstance(j_bm, list) else j_bm.get("diagnostics", [])
    assert any(d.get("code") == "readonly_violation" for d in diags_bm), diags_bm
    print("  [PASS] Track 5: readonly struct & field encapsulation (valid reads + readonly_violation rejection)")


def test_slice_match_errors(exe: Path, td: Path) -> None:
    bad_m = td / "bad_slice_match.k"
    bad_m.write_text(
        "fn f(s: const u8[:]) -> i64 {\n"
        "    return match s {\n"
        "        \"GET\" => 1,\n"
        "    };\n"
        "}\n"
        "fn main() { let _ = f(\"GET\"); }\n",
        encoding="utf-8",
    )
    r = run_k(exe, ["check", "--stdlib", str(STDLIB), str(bad_m)])
    assert r.returncode != 0 and "wildcard '_'" in r.stderr, (r.returncode, r.stderr)
    print("  [PASS] Track 6: byte-slice match exhaustiveness diagnostic verified")


def main() -> int:
    exe = (Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "build" / "k").resolve()
    if not exe.exists():
        print(f"error: compiler not found at {exe}", file=sys.stderr)
        return 2
    print(f"cli_api_ide_e2e.py: testing {exe}")
    with tempfile.TemporaryDirectory(prefix="klang_v15_e2e_") as tmp:
        td = Path(tmp)
        test_k_api(exe, td)
        test_k_ide(exe, td)
        test_inline_snapshots(exe, td)
        test_doc_tests(exe, td)
        test_readonly_cross_ns(exe, td)
        test_slice_match_errors(exe, td)
    print("cli_api_ide_e2e.py: ALL E2E TESTS PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
