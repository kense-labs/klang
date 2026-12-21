#!/usr/bin/env python3
"""Z3 SMT-LIB2 formal proofs for K stdlib Enterprise GA M8 (Wave 19):
1. CRL freshness interval [this_update, next_update) strictly rejects expired and premature timestamps.
2. HTTP signature anti-replay skew arithmetic is overflow-free across all non-negative signed 64-bit values.
3. Functional chunk_each step/progress bounds and partition_into length conservation.
"""
import os
import shutil
import subprocess
import sys

Z3 = shutil.which("z3") or ("/opt/homebrew/bin/z3" if os.path.exists("/opt/homebrew/bin/z3") else None)
if not Z3:
    print("ERROR: z3 binary not found", file=sys.stderr)
    sys.exit(2)

PROOFS = [
    (
        "crl_freshness_strict_half_open",
        """
(declare-const this_u Int)
(declare-const next_u Int)
(declare-const now_u Int)
(define-fun is_fresh ((t Int) (n Int) (now Int)) Bool (and (>= now t) (< now n)))
(assert (>= next_u this_u))
(assert (or
    (and (is_fresh this_u next_u now_u) (or (< now_u this_u) (>= now_u next_u)))
    (and (is_fresh this_u next_u next_u))
    (and (< now_u this_u) (is_fresh this_u next_u now_u))))
(check-sat)
""",
    ),
    (
        "webhook_skew_overflow_free_i64",
        """
(declare-const ts (_ BitVec 64))
(declare-const now (_ BitVec 64))
(declare-const skew (_ BitVec 64))
(define-fun z () (_ BitVec 64) (_ bv0 64))
(assert (bvsge ts z))
(assert (bvsge now z))
(assert (bvsge skew z))
(define-fun delta () (_ BitVec 64) (ite (bvsge now ts) (bvsub now ts) (bvsub ts now)))
(assert (or
    (bvslt delta z)
    (not (= (ite (bvsge now ts) (bvadd delta ts) (bvadd delta now))
            (ite (bvsge now ts) now ts)))))
(check-sat)
""",
    ),
    (
        "webhook_skew_symmetry_and_zero",
        """
(declare-const ts Int)
(declare-const now Int)
(declare-const skew Int)
(assert (and (>= ts 0) (>= now 0) (>= skew 0)))
(define-fun d1 () Int (ite (>= now ts) (- now ts) (- ts now)))
(define-fun d2 () Int (ite (>= ts now) (- ts now) (- now ts)))
(assert (or (not (= (<= d1 skew) (<= d2 skew)))
            (and (= ts now) (not (<= d1 skew)))))
(check-sat)
""",
    ),
    (
        "functional_chunk_each_progress_and_bounds",
        """
(declare-const xs_len Int)
(declare-const chunk_sz Int)
(declare-const pos Int)
(assert (and (> xs_len 0) (> chunk_sz 0) (>= pos 0) (< pos xs_len)))
(define-fun rem () Int (- xs_len pos))
(define-fun step () Int (ite (< rem chunk_sz) rem chunk_sz))
(assert (not (and (>= step 1) (<= step chunk_sz) (<= (+ pos step) xs_len) (> (+ pos step) pos))))
(check-sat)
""",
    ),
    (
        "functional_partition_conservation",
        """
(declare-const xs_len Int)
(declare-const yes_n Int)
(declare-const no_n Int)
(assert (and (>= yes_n 0) (>= no_n 0) (= (+ yes_n no_n) xs_len)))
(assert (not (and (<= yes_n xs_len) (<= no_n xs_len) (>= xs_len 0))))
(check-sat)
""",
    ),
]

for name, smt in PROOFS:
    p = subprocess.run([Z3, "-in"], input=smt, text=True, capture_output=True, check=True)
    out = p.stdout.strip()
    if out != "unsat":
        print(f"FAIL {name}: z3 returned {out}", file=sys.stderr)
        sys.exit(1)
    print(f"PROVED (Z3 unsat): {name}")

print(f"ALL {len(PROOFS)} Z3 GA M8 PROOFS PASSED")
