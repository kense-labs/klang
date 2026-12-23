#!/usr/bin/env python3
"""End-to-end tests for Blood-inspired Milestone M1:
  1. Modular definition-addressed `builtin-v6` proof cache (comment/unrelated/callee-body
     isolation + fail-closed invalidation on contract & const mutations).
  2. `k query <list|def|callers|callees|impact|store-sync|store-diff> --json`.
  3. `k test --affected` reverse-impact test selection & fail-closed snapshot retention.
  4. Stable diagnostic `"code"` in `k check --diagnostics json`.
"""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_EXE = ROOT / "build" / "k"


def run(cmd, cwd, env=None):
    merged_env = os.environ.copy()
    if env:
        merged_env.update(env)
    return subprocess.run(cmd, cwd=cwd, env=merged_env, text=True, capture_output=True)


def assert_eq(actual, expected, msg):
    if actual != expected:
        raise AssertionError(f"{msg}: expected {expected!r}, got {actual!r}")


def assert_true(cond, msg):
    if not cond:
        raise AssertionError(msg)


def test_modular_verify_cache(exe: str):
    with tempfile.TemporaryDirectory(prefix="k-m1-vcache-") as tmp:
        root = Path(tmp)
        khome = root / "khome"
        khome.mkdir()
        env = {"K_HOME": str(khome)}
        src = root / "mod_cache.k"

        base_code = """\
const LIMIT: i64 = 100;

pure fn helper(x: i64) -> i64
    requires x >= 0 && x <= 50
    ensures result >= x && result <= LIMIT
{
    return x + 10;
}

pure fn caller(a: i64) -> i64
    requires a >= 0 && a <= 50
    ensures result >= a && result <= LIMIT
{
    return helper(a);
}

pure fn unrelated(z: i64) -> i64
    requires z >= 0 && z <= 10
    ensures result == z + 1
{
    return z + 1;
}

fn main() {
    let _ = caller(5);
    let _ = unrelated(3);
}
"""
        src.write_text(base_code)

        # 1. Cold run: all verified, 0 cached
        r1 = run([exe, "verify", "--solver", "builtin", "--json", str(src)], cwd=root, env=env)
        assert_eq(r1.returncode, 0, f"cold verify failed: {r1.stdout}\n{r1.stderr}")
        j1 = json.loads(r1.stdout)
        assert_eq(j1["summary"]["cached_hits"], 0, "cold run should have 0 cached hits")
        assert_true(j1["summary"]["smt_verified"] >= 3, f"expected >=3 verified: {j1}")

        # 2. Warm unchanged run: all cached
        r2 = run([exe, "verify", "--solver", "builtin", "--json", str(src)], cwd=root, env=env)
        assert_eq(r2.returncode, 0, f"warm verify failed: {r2.stdout}")
        j2 = json.loads(r2.stdout)
        assert_eq(j2["summary"]["cached_hits"], j2["summary"]["smt_verified"], "warm run should hit 100% cache")

        def fn_clause(j, name):
            for fn in j["functions"]:
                if fn["name"] == name:
                    for ob in fn["obligations"]:
                        if ob.get("kind") == "ensures":
                            return ob
            raise AssertionError(f"function {name} not in {j}")

        # 3. Edit comments + unrelated function body: caller & helper MUST stay cached!
        code_v2 = base_code.replace("return z + 1;", "// changed comment\n    let t = z;\n    return t + 1;")
        src.write_text("// header comment added\n\n" + code_v2)
        r3 = run([exe, "verify", "--solver", "builtin", "--json", str(src)], cwd=root, env=env)
        assert_eq(r3.returncode, 0, f"v2 verify failed: {r3.stdout}")
        j3 = json.loads(r3.stdout)
        assert_true(fn_clause(j3, "helper")["cached"], f"helper should stay cached: {fn_clause(j3, 'helper')}")
        assert_true(fn_clause(j3, "caller")["cached"], f"caller should stay cached: {fn_clause(j3, 'caller')}")
        assert_true(not fn_clause(j3, "unrelated")["cached"], f"unrelated should re-verify: {fn_clause(j3, 'unrelated')}")

        # 4. Edit helper's body while preserving its contract: helper re-verifies, caller STAYS CACHED!
        code_v3 = code_v2.replace("return x + 10;", "return x + 20;")
        src.write_text(code_v3)
        r4 = run([exe, "verify", "--solver", "builtin", "--json", str(src)], cwd=root, env=env)
        assert_eq(r4.returncode, 0, f"v3 verify failed: {r4.stdout}")
        j4 = json.loads(r4.stdout)
        assert_true(not fn_clause(j4, "helper")["cached"], f"helper body changed -> must re-verify: {fn_clause(j4, 'helper')}")
        assert_true(fn_clause(j4, "caller")["cached"], f"caller MUST stay cached when helper contract unchanged: {fn_clause(j4, 'caller')}")

        # 5. Fail-closed: weaken helper's contract so caller's ensures fails -> caller MUST miss cache and FAIL!
        code_v4 = code_v3.replace("ensures result >= x && result <= LIMIT", "ensures result >= 0 && result <= LIMIT")
        src.write_text(code_v4)
        r5 = run([exe, "verify", "--solver", "builtin", "--json", str(src)], cwd=root, env=env)
        assert_true(r5.returncode != 0, f"weakened callee contract MUST fail caller verify: {r5.stdout}")
        j5 = json.loads(r5.stdout)
        assert_true(not fn_clause(j5, "caller")["cached"], "caller MUST miss cache when helper contract changed")
        assert_eq(fn_clause(j5, "caller")["tier"], "Counterexample", f"caller should produce Counterexample: {fn_clause(j5, 'caller')}")

        # 6. Fail-closed: mutate referenced const LIMIT so helper breaks -> MUST miss cache and FAIL!
        code_v5 = base_code.replace("const LIMIT: i64 = 100;", "const LIMIT: i64 = 55;")
        src.write_text(code_v5)
        r6 = run([exe, "verify", "--solver", "builtin", "--json", str(src)], cwd=root, env=env)
        assert_true(r6.returncode != 0, f"mutated const LIMIT MUST invalidate cache and fail: {r6.stdout}")
        j6 = json.loads(r6.stdout)
        assert_true(not fn_clause(j6, "helper")["cached"], "helper MUST miss cache when const LIMIT changed")


def test_query_and_affected(exe: str):
    with tempfile.TemporaryDirectory(prefix="k-m1-query-") as tmp:
        root = Path(tmp)
        store = root / ".kstore"
        src = root / "sample_test.k"

        v1 = """\
fn leaf_a(x: i64) -> i64 { return x + 1; }
fn mid_a(x: i64) -> i64 { return leaf_a(x) * 2; }
fn leaf_b(x: i64) -> i64 { return x + 10; }

fn test_chain_a() {
    assert(mid_a(4) == 10);
}

fn test_chain_b() {
    assert(leaf_b(5) == 15);
}
"""
        src.write_text(v1)

        # k query list --json
        rl = run([exe, "query", "list", "--json", str(src)], cwd=root)
        assert_eq(rl.returncode, 0, f"query list failed: {rl.stdout}\n{rl.stderr}")
        jl = json.loads(rl.stdout)
        qnames = {d["qname"] for d in jl["defs"]}
        assert_true({"leaf_a", "mid_a", "leaf_b", "test_chain_a", "test_chain_b"}.issubset(qnames), f"missing defs: {qnames}")
        for d in jl["defs"]:
            assert_eq(len(d["sig_hash"]), 64, "sig_hash must be 64 hex chars")
            assert_eq(len(d["body_hash"]), 64, "body_hash must be 64 hex chars")

        # k query def / callers / callees / impact
        rd = run([exe, "query", "def", "mid_a", "--json", str(src)], cwd=root)
        assert_eq(rd.returncode, 0, f"query def failed: {rd.stdout}\n{rd.stderr}")
        jd = json.loads(rd.stdout)
        assert_eq([c["qname"] for c in jd["callees"]], ["leaf_a"], "mid_a callees")
        assert_eq([c["qname"] for c in jd["callers"]], ["test_chain_a"], "mid_a callers")

        ri = run([exe, "query", "impact", "leaf_a", "--json", str(src)], cwd=root)
        assert_eq(ri.returncode, 0, f"query impact failed: {ri.stdout}\n{ri.stderr}")
        ji = json.loads(ri.stdout)
        aff_names = {c["qname"] for c in ji["affected"]}
        aff_tests = [c["qname"] for c in ji["affected_tests"]]
        assert_eq(aff_names, {"leaf_a", "mid_a", "test_chain_a"}, "reverse impact closure of leaf_a")
        assert_eq(aff_tests, ["test_chain_a"], "affected tests of leaf_a")

        # k test --affected: 1st run runs all 2 tests and creates snapshot
        rt1 = run([exe, "test", "--affected", "--store", str(store), "--json", str(src)], cwd=root)
        assert_eq(rt1.returncode, 0, f"affected test #1 failed: {rt1.stdout}\n{rt1.stderr}")
        jt1 = json.loads(rt1.stdout)
        assert_eq(jt1["passed"], 2, f"1st run should run both tests: {jt1}")
        assert_eq(jt1["filtered_out"], 0, f"1st run filtered_out: {jt1}")

        # 2nd run with comment-only edit: 0 tests executed!
        src.write_text("// harmless comment\n" + v1)
        rt2 = run([exe, "test", "--affected", "--store", str(store), "--json", str(src)], cwd=root)
        assert_eq(rt2.returncode, 0, f"affected test #2 failed: {rt2.stdout}\n{rt2.stderr}")
        jt2 = json.loads(rt2.stdout)
        assert_eq(jt2["passed"], 0, f"unchanged run should skip all tests: {jt2}")
        assert_eq(jt2["filtered_out"], 2, f"unchanged run filtered_out: {jt2}")

        # 3rd run after editing leaf_a body: ONLY test_chain_a runs!
        v2 = v1.replace("return x + 1;", "let y = x;\n    return y + 1;")
        src.write_text(v2)
        rt3 = run([exe, "test", "--affected", "--store", str(store), "--json", str(src)], cwd=root)
        assert_eq(rt3.returncode, 0, f"affected test #3 failed: {rt3.stdout}\n{rt3.stderr}")
        jt3 = json.loads(rt3.stdout)
        assert_eq(jt3["passed"], 1, f"only test_chain_a should run: {jt3}")
        assert_eq(jt3["filtered_out"], 1, f"test_chain_b should be skipped: {jt3}")
        assert_true(jt3["tests"][0]["name"].endswith("::test_chain_a"), f"wrong test ran: {jt3}")

        # 4th run: break leaf_a -> test_chain_a fails, snapshot MUST NOT advance!
        v3 = v2.replace("return y + 1;", "return y + 2;")
        src.write_text(v3)
        rt4 = run([exe, "test", "--affected", "--store", str(store), "--json", str(src)], cwd=root)
        assert_true(rt4.returncode != 0, f"broken test_chain_a must fail: {rt4.stdout}")
        # Re-running without changes MUST still re-run the failing test!
        rt5 = run([exe, "test", "--affected", "--store", str(store), "--json", str(src)], cwd=root)
        assert_true(rt5.returncode != 0, f"snapshot must not advance after failure: {rt5.stdout}")
        jt5 = json.loads(rt5.stdout)
        assert_eq(jt5["failed"], 1, f"failing test must keep running until fixed: {jt5}")


def test_diag_codes(exe: str):
    with tempfile.TemporaryDirectory(prefix="k-m1-diag-") as tmp:
        root = Path(tmp)
        f1 = root / "pure_err.k"
        f1.write_text('pure fn bad() { print("hi\\n"); }\nfn main() { bad(); }\n')
        r1 = run([exe, "check", "--diagnostics", "json", str(f1)], cwd=root)
        assert_true(r1.returncode != 0, "pure violation should fail")
        d1 = json.loads(r1.stdout)
        assert_eq(d1[0]["code"], "purity_violation", f"unexpected diag code: {d1}")

        f2 = root / "undef_err.k"
        f2.write_text("fn main() { let x = nope_sym; }\n")
        r2 = run([exe, "check", "--diagnostics", "json", str(f2)], cwd=root)
        assert_true(r2.returncode != 0, "undef should fail")
        d2 = json.loads(r2.stdout)
        assert_eq(d2[0]["code"], "undefined_symbol", f"unexpected diag code: {d2}")


def main():
    exe = str(Path(sys.argv[1]).resolve()) if len(sys.argv) > 1 else str(DEFAULT_EXE)
    test_modular_verify_cache(exe)
    print("PASS: modular builtin-v6 proof cache isolation & fail-closed soundness")
    test_query_and_affected(exe)
    print("PASS: k query & k test --affected reverse-impact closure")
    test_diag_codes(exe)
    print("PASS: structured diagnostic codes in --diagnostics json")


if __name__ == "__main__":
    main()
