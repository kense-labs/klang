#!/usr/bin/env python3
"""Z3 SMT-LIB2 formal soundness theorems for Blood-inspired K optimizations (M1–M4):
  1. M1: Modular `builtin-v6` proof cache substitution soundness.
  2. M2: Error-set subset widening partial order soundness.
  3. M3: Static capability bitmask lattice laws & lexical `provide` isolation.
  4. M4: Refinement type alias desugaring VC preservation soundness.
"""
import shutil
import subprocess
import sys

THEOREMS = [
    (
        "M1_modular_proof_cache_substitution_soundness",
        """
(declare-fun g1 (Int) Int)
(declare-fun g2 (Int) Int)
(declare-fun Req_f (Int) Bool)
(declare-fun Req_g (Int) Bool)
(declare-fun Ens_g (Int Int) Bool)
(declare-fun Ens_f (Int Int) Bool)
(assert (forall ((x Int) (y Int)) (=> (and (Req_f x) (Req_g x) (Ens_g x y)) (Ens_f x y))))
(assert (forall ((x Int)) (=> (Req_f x) (Req_g x))))
(assert (forall ((x Int)) (=> (Req_g x) (Ens_g x (g1 x)))))
(assert (forall ((x Int)) (=> (Req_g x) (Ens_g x (g2 x)))))
(assert (not (forall ((x Int)) (=> (Req_f x) (Ens_f x (g2 x))))))
(check-sat)
""",
    ),
    (
        "M2_error_subset_reflexive",
        """
(declare-const e1 (_ BitVec 64))
(assert (not (= (bvand e1 (bvnot e1)) (_ bv0 64))))
(check-sat)
""",
    ),
    (
        "M2_error_subset_antisymmetric",
        """
(declare-const e1 (_ BitVec 64))
(declare-const e2 (_ BitVec 64))
(assert (= (bvand e1 (bvnot e2)) (_ bv0 64)))
(assert (= (bvand e2 (bvnot e1)) (_ bv0 64)))
(assert (not (= e1 e2)))
(check-sat)
""",
    ),
    (
        "M2_error_subset_transitive",
        """
(declare-const e1 (_ BitVec 64))
(declare-const e2 (_ BitVec 64))
(declare-const e3 (_ BitVec 64))
(assert (= (bvand e1 (bvnot e2)) (_ bv0 64)))
(assert (= (bvand e2 (bvnot e3)) (_ bv0 64)))
(assert (not (= (bvand e1 (bvnot e3)) (_ bv0 64))))
(check-sat)
""",
    ),
    (
        "M3_cap_missing_disjoint_from_avail",
        """
(declare-const req (_ BitVec 32))
(declare-const avail (_ BitVec 32))
(assert (not (= (bvand (bvand req (bvnot avail)) avail) (_ bv0 32))))
(check-sat)
""",
    ),
    (
        "M3_cap_missing_exact_completion",
        """
(declare-const req (_ BitVec 32))
(declare-const avail (_ BitVec 32))
(assert (not (= (bvor avail (bvand req (bvnot avail))) (bvor req avail))))
(check-sat)
""",
    ),
    (
        "M3_cap_union_monotone",
        """
(declare-const a (_ BitVec 32))
(declare-const b (_ BitVec 32))
(assert (not (and (= (bvand a (bvnot (bvor a b))) (_ bv0 32))
                  (= (bvand b (bvnot (bvor a b))) (_ bv0 32)))))
(check-sat)
""",
    ),
    (
        "M3_provide_lexical_isolation",
        """
(declare-const req (_ BitVec 32))
(declare-const avail (_ BitVec 32))
(declare-const grant (_ BitVec 32))
(assert (not (= (= (bvand (bvand req (bvnot grant)) (bvnot avail)) (_ bv0 32))
                (= (bvand req (bvnot (bvor avail grant))) (_ bv0 32)))))
(check-sat)
""",
    ),
    (
        "M4_refinement_port_next_soundness",
        """
(declare-const p Int)
(assert (and (>= p 1) (<= p 65535) (< p 65535)))
(assert (not (and (>= (+ p 1) 1) (<= (+ p 1) 65535))))
(check-sat)
""",
    ),
    (
        "M4_refinement_pct_clamp_soundness",
        """
(declare-const x Int)
(define-fun clamp ((v Int)) Int (ite (< v 0) 0 (ite (> v 100) 100 v)))
(assert (not (and (>= (clamp x) 0) (<= (clamp x) 100))))
(check-sat)
""",
    ),
]


def main():
    z3 = shutil.which("z3")
    if not z3:
        print("FAIL: z3 binary not found on PATH", file=sys.stderr)
        sys.exit(1)
    for name, smt in THEOREMS:
        r = subprocess.run([z3, "-smt2", "-in"], input=smt, text=True, capture_output=True)
        out = r.stdout.strip()
        if r.returncode != 0 or out != "unsat":
            raise AssertionError(f"THEOREM FAILED ({name}): rc={r.returncode}, out={out!r}, err={r.stderr!r}")
        print(f"  [Z3 UNSAT PROVED] {name}")
    print(f"ALL {len(THEOREMS)} BLOOD-INSPIRED K SOUNDNESS THEOREMS PROVED (Z3 UNSAT)")


if __name__ == "__main__":
    main()
