#!/usr/bin/env python3
"""E2E test for `k test` first-class `prop_*` discovery, shrinking, `--json` replay metadata, and `--replay`."""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main() -> None:
    exe = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / "build" / "k").resolve()
    with tempfile.TemporaryDirectory(prefix="k-prop-e2e-") as td:
        work = Path(td)
        src = work / "paging_test.k"
        src.write_text(
            """
import std;
import testing;

fn buggy_pages(rows: u64) -> u64 { return rows / 25; }
fn fixed_pages(rows: u64) -> u64 { return (rows + 24) / 25; }

fn check_buggy(t: testing::ShrinkTape&) -> bool {
    let rows = testing::shrink_tape_pick_u64(t, 1000);
    return buggy_pages(rows) * 25 >= rows;
}

fn check_fixed(t: testing::ShrinkTape&) -> bool {
    let rows = testing::shrink_tape_pick_u64(t, 1000);
    return fixed_pages(rows) * 25 >= rows;
}

fn prop_fixed_pages() {
    testing::prop_assert("prop_fixed_pages", 64) { t => check_fixed(t) };
}

fn prop_buggy_pages() {
    testing::prop_assert("prop_buggy_pages", 64) { t => check_buggy(t) };
}
""",
            encoding="utf-8",
        )

        # 1. `k test --list --json` discovers both `prop_*` functions
        r_list = subprocess.run(
            [str(exe), "test", "--list", "--json", "--stdlib", str(ROOT / "stdlib"), str(src)],
            capture_output=True, text=True, check=True,
        )
        listed = json.loads(r_list.stdout)
        assert listed["count"] == 2, f"expected 2 prop_* tests, got {listed}"
        assert any("prop_fixed_pages" in t for t in listed["tests"])
        assert any("prop_buggy_pages" in t for t in listed["tests"])

        # 2. Run both with `--seed 42 --prop-iters 80 --json`: fixed passes, buggy shrinks to replay "1"!
        r_run = subprocess.run(
            [str(exe), "test", "--json", "--seed", "42", "--prop-iters", "80",
             "--stdlib", str(ROOT / "stdlib"), str(src)],
            capture_output=True, text=True,
        )
        assert r_run.returncode != 0, f"expected buggy prop to fail: {r_run.stdout}\n{r_run.stderr}"
        rep = json.loads(r_run.stdout)
        assert rep["passed"] == 1 and rep["failed"] == 1, f"unexpected summary: {rep}"
        bug_case = next(t for t in rep["tests"] if "prop_buggy_pages" in t["name"])
        assert bug_case["status"] == "failed"
        assert bug_case.get("replay") == "1", f"expected minimal shrunk replay '1', got {bug_case}"
        assert bug_case.get("seed") == "42", f"expected seed '42', got {bug_case}"

        # 3. `--replay 1` deterministically reproduces failure on the minimal counterexample!
        r_rep = subprocess.run(
            [str(exe), "test", "--json", "--filter", "prop_buggy_pages", "--replay", "1",
             "--stdlib", str(ROOT / "stdlib"), str(src)],
            capture_output=True, text=True,
        )
        assert r_rep.returncode != 0
        rep2 = json.loads(r_rep.stdout)
        assert rep2["failed"] == 1 and rep2["tests"][0].get("replay") == "1"

        # 4. `--replay 0` passes immediately (0 rows fits on 0 pages)
        r_ok = subprocess.run(
            [str(exe), "test", "--json", "--filter", "prop_buggy_pages", "--replay", "0",
             "--stdlib", str(ROOT / "stdlib"), str(src)],
            capture_output=True, text=True, check=True,
        )
        rep3 = json.loads(r_ok.stdout)
        assert rep3["ok"] is True and rep3["passed"] == 1

    print("prop_shrink_e2e_test.py: ALL CHECKS PASSED")


if __name__ == "__main__":
    main()
