#!/usr/bin/env python3
"""Fail-closed formal verification gate for K's verified core standard library.

Runs `k verify --solver builtin --no-cache --json --only <prefix> --check-freeze <lock>`
against a harness exercising every formally verified core stdlib contract across:
  std, binary, collections.ringbuf, collections.fenwick, collections.union_find,
  collections.interval, heap, math.rational, time, resilience (+ Wave 12/13 modules).

Pass `--update-lock` when intentionally strengthening or adding stdlib contracts.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOCK = ROOT / "test" / "stdlib_verify.lock"

HARNESS = """import std;
import binary;
import collections.ringbuf;
import collections.fenwick;
import collections.union_find;
import collections.interval;
import heap;
import math.rational;
import time;
import resilience;
import math.checked;
import math.linalg;
import collections.sparse_set;
import collections.piece_table;
import collections.consistent_hash;
import text.glob;
import text.scanner;
import compress.columnar;
import encoding.json_schema;
import fsm;

fn main() {
    // 1. std
    let _ = midpoint_i64(0, 10);
    // 2. binary
    var buf: u8[4] = [1, 2, 3, 4];
    let _ = binary::range_ok(buf[..], 0, 2);
    let _, _ = binary::read_u8(buf[..], 0);
    let _, _ = binary::read_i8(buf[..], 0);
    // 3. collections.ringbuf
    let _ = ringbuf::ring_wrap_add(0, 3, 8);
    let _, _ = ringbuf::ring_split_chunks(5, 4, 8);
    // 4. collections.fenwick
    let _ = fenwick::fenwick_valid_idx(1, 8);
    let _ = fenwick::fenwick_clamp_count(4, 8);
    // 5. collections.union_find
    let _ = union_find::uf_valid_elem(1, 8);
    let _ = union_find::uf_merged_comps(4);
    // 6. collections.interval
    let iv_a = interval::Interval { start: 0, end: 5 };
    let iv_b = interval::Interval { start: 5, end: 10 };
    let _ = interval::interval_valid(0, 5);
    let _ = interval::interval_contains(iv_a, 3);
    let _ = interval::interval_disjoint(iv_a, iv_b);
    // 7. heap
    let _ = heap::heap_parent(3);
    let _ = heap::heap_left(1);
    let _ = heap::entry_before_keys(1, 0, 2, 0);
    // 8. math.rational
    let _, _ = rational::add_checked(1, 2);
    let r1 = rational::from_i64(3);
    let r2 = rational::from_i64(3);
    let _ = rational::eq(r1, r2);
    // 9. time
    let _ = time::is_leap_year(2024);
    let _ = time::days_in_month(2024, 2);
    // 10. resilience
    var cb = resilience::CircuitBreaker {};
    resilience::cb_reset(cb);
    let _ = resilience::cb_state_at(cb, 0);
    var b = resilience::RetryBudget {};
    resilience::budget_init(b, 100, 1, 5);
    resilience::budget_deposit(b);
    let _ = resilience::budget_try_retry(b);
    let _ = resilience::budget_tokens(b);
    // 11. math.checked (Wave 12)
    let _, _ = checked::add_i64(1, 2);
    let _, _ = checked::sub_i64(5, 2);
    let _, _ = checked::div_i64(10, 2);
    let _, _ = checked::add_u64(1, 2);
    let _, _ = checked::sub_u64(5, 2);
    let _, _ = checked::shl_u64(1, 3);
    let _ = checked::sat_add_i64(1, 2);
    let _ = checked::sat_sub_i64(5, 2);
    let _ = checked::sat_add_u64(1, 2);
    let _ = checked::sat_sub_u64(5, 2);
    // 12. math.linalg (Wave 12)
    let _ = linalg::mat_index(1, 2, 4, 4);
    // 13. collections.sparse_set (Wave 12)
    let _ = sparse_set::ss_valid_id(1, 16);
    // 14. collections.piece_table (Wave 12)
    let _ = piece_table::pt_valid_pos(2, 10);
    // 15. collections.consistent_hash (Wave 12)
    let _ = consistent_hash::ch_valid_buckets(8);
    let _ = consistent_hash::ring_pick_index(3, 8);
    // 16. text.glob (Wave 13)
    let _ = glob::in_char_range('k', 'a', 'z');
    // 17. text.scanner (Wave 13)
    let _ = scanner::scan_remaining(2, 10);
    // 18. compress.columnar (Wave 13)
    let _ = columnar::zigzag_encode(5);
    let _ = columnar::zigzag_decode(10);
    let _ = columnar::zigzag_encode_i32(-3);
    let _ = columnar::zigzag_decode_i32(5);
    let _ = columnar::zigzag_roundtrip_i32(-3);
    // 19. encoding.json_schema (Wave 13)
    let _ = json_schema::len_in_bounds(5, 1, 10);
    // 20. fsm (Wave 13)
    let _ = fsm::fsm_valid_state(1, 4);
}
"""

# (prefix passed to --only, list of required SMT-Verified function names)
TARGETS: list[tuple[str, list[str]]] = [
    ("midpoint_i64", ["midpoint_i64"]),
    ("binary::range_ok", ["binary::range_ok"]),
    ("binary::read_u8", ["binary::read_u8"]),
    ("binary::read_i8", ["binary::read_i8"]),
    ("ringbuf::ring_", ["ringbuf::ring_wrap_add", "ringbuf::ring_split_chunks"]),
    ("fenwick::fenwick_", ["fenwick::fenwick_valid_idx", "fenwick::fenwick_clamp_count"]),
    ("union_find::uf_", ["union_find::uf_valid_elem", "union_find::uf_merged_comps"]),
    ("interval::interval_", ["interval::interval_valid", "interval::interval_contains", "interval::interval_disjoint"]),
    ("heap::heap_", ["heap::heap_parent", "heap::heap_left"]),
    ("heap::entry_before_keys", ["heap::entry_before_keys"]),
    ("rational::add_checked", ["rational::add_checked"]),
    ("rational::from_i64", ["rational::from_i64"]),
    ("rational::eq", ["rational::eq"]),
    ("time::is_leap_year", ["time::is_leap_year"]),
    ("time::days_in_month", ["time::days_in_month"]),
    ("resilience::cb_reset", ["resilience::cb_reset"]),
    ("resilience::cb_state_at", ["resilience::cb_state_at"]),
    ("resilience::budget_", ["resilience::budget_init", "resilience::budget_deposit", "resilience::budget_try_retry", "resilience::budget_tokens"]),
    ("checked::add_i64", ["checked::add_i64"]),
    ("checked::sub_i64", ["checked::sub_i64"]),
    ("checked::div_i64", ["checked::div_i64"]),
    ("checked::add_u64", ["checked::add_u64"]),
    ("checked::sub_u64", ["checked::sub_u64"]),
    ("checked::shl_u64", ["checked::shl_u64"]),
    ("checked::sat_", ["checked::sat_add_i64", "checked::sat_sub_i64", "checked::sat_add_u64", "checked::sat_sub_u64"]),
    ("linalg::mat_index", ["linalg::mat_index"]),
    ("sparse_set::ss_valid_id", ["sparse_set::ss_valid_id"]),
    ("piece_table::pt_valid_pos", ["piece_table::pt_valid_pos"]),
    ("consistent_hash::ch_valid_buckets", ["consistent_hash::ch_valid_buckets"]),
    ("consistent_hash::ring_pick_index", ["consistent_hash::ring_pick_index"]),
    ("glob::in_char_range", ["glob::in_char_range"]),
    ("scanner::scan_remaining", ["scanner::scan_remaining"]),
    ("columnar::zigzag", ["columnar::zigzag_encode", "columnar::zigzag_decode", "columnar::zigzag_encode_i32", "columnar::zigzag_decode_i32", "columnar::zigzag_roundtrip_i32"]),
    ("json_schema::len_in_bounds", ["json_schema::len_in_bounds"]),
    ("fsm::fsm_valid_state", ["fsm::fsm_valid_state"]),
]


def main() -> None:
    args = sys.argv[1:]
    update_lock = False
    if "--update-lock" in args:
        update_lock = True
        args.remove("--update-lock")
    if len(args) != 1:
        raise SystemExit(f"usage: {sys.argv[0]} [--update-lock] <path/to/k>")
    exe = Path(args[0]).resolve()

    existing_locks: dict[str, str] = {}
    if not update_lock:
        if not LOCK.exists():
            raise SystemExit(f"Missing freeze lockfile {LOCK}; run with --update-lock first")
        existing_locks = json.loads(LOCK.read_text(encoding="utf-8"))

    new_locks: dict[str, str] = {}
    total_verified = 0

    with tempfile.TemporaryDirectory(prefix="k_stdlib_verify_") as td:
        tdp = Path(td)
        harness_path = tdp / "stdlib_verify_harness.k"
        harness_path.write_text(HARNESS, encoding="utf-8")
        env = dict(os.environ)
        env["K_HOME"] = str(tdp / "khome")

        for idx, (prefix, expected_fns) in enumerate(TARGETS):
            mod_lock = tdp / f"mod_{idx}.lock"
            if not update_lock:
                if prefix not in existing_locks:
                    raise SystemExit(f"Missing lock entry for prefix {prefix!r} in {LOCK}")
                mod_lock.write_bytes(existing_locks[prefix].replace("\r\n", "\n").encode("utf-8"))

            cmd = [
                str(exe),
                "verify",
                "--stdlib",
                str(ROOT / "stdlib"),
                "--solver",
                "builtin",
                "--no-cache",
                "--json",
                "--only",
                prefix,
                "--freeze" if update_lock else "--check-freeze",
                str(mod_lock),
                str(harness_path),
            ]
            r = subprocess.run(cmd, capture_output=True, text=True, env=env)
            if not r.stdout.strip():
                raise SystemExit(f"stdlib_verify_gate FAILED on {prefix} (rc={r.returncode}):\nstderr:\n{r.stderr}")
            doc = json.loads(r.stdout)
            summary = doc.get("summary", {})
            if r.returncode != 0 or not doc.get("ok"):
                raise SystemExit(
                    f"stdlib_verify_gate FAILED on {prefix} (rc={r.returncode}):\n"
                    f"summary={summary}\nescape_hatches={doc.get('escape_hatches')}\n"
                    f"functions={doc.get('functions')}\nstderr={r.stderr}"
                )
            verified_fns = {
                fn["name"]
                for fn in doc.get("functions", [])
                if any(ob.get("tier") in ("SMT-Verified", "Compiler-Proved") for ob in fn.get("obligations", []))
            }
            missing = [f for f in expected_fns if f not in verified_fns]
            if missing:
                raise SystemExit(f"stdlib_verify_gate MISSING verified proof for {prefix}: {missing} (got {verified_fns})")
            assert summary["counterexamples"] == 0 and summary["vacuous"] == 0 and summary["weak_spec"] == 0 and summary["unknown"] == 0, (prefix, summary)
            assert summary["freeze_ok"] is True, (prefix, summary)
            total_verified += summary["smt_verified"] + summary["compiler_proved"]
            if update_lock:
                new_locks[prefix] = mod_lock.read_bytes().decode("utf-8").replace("\r\n", "\n")

    if update_lock:
        LOCK.write_bytes((json.dumps(new_locks, indent=2, sort_keys=True) + "\n").encode("utf-8"))

    mode = "LOCK UPDATED & VERIFIED" if update_lock else "FREEZE VERIFIED"
    print(
        f"stdlib_verify_gate.py: {mode} — {total_verified} core stdlib obligations across {len(TARGETS)} target groups "
        f"SMT-Verified on pure-K builtin solver (0 counterexamples, 0 vacuous, 0 weak-spec, 0 unknown)"
    )


if __name__ == "__main__":
    main()
