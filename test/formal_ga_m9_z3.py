#!/usr/bin/env python3
"""Z3 SMT-LIB2 formal proofs for K stdlib Enterprise GA M9 (Wave 20):
1. Fenced lease sat_add_ms never overflows signed 64-bit integer and preserves exp >= now.
2. RFC 9110 ETag strong_match implies weak_match and never matches weak ETags.
3. RFC 9111 freshness_lifetime returns 0 for no-store, no-cache, or shared private responses.
4. Trace Span duration_ns is always non-negative even if clock regresses.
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
        "lease_sat_add_ms_overflow_free_i64",
        """
(declare-const now_ms (_ BitVec 64))
(declare-const ttl_ms (_ BitVec 64))
(define-fun z () (_ BitVec 64) (_ bv0 64))
(define-fun imax () (_ BitVec 64) #x7fffffffffffffff)
(assert (bvsge now_ms z))
(assert (bvsgt ttl_ms z))
(define-fun sat () (_ BitVec 64)
    (ite (bvsgt ttl_ms (bvsub imax now_ms)) imax (bvadd now_ms ttl_ms)))
(assert (or (bvslt sat now_ms) (bvslt sat z)))
(check-sat)
""",
    ),
    (
        "etag_strong_implies_weak_and_rejects_weak",
        """
(declare-const a_weak Bool)
(declare-const b_weak Bool)
(declare-const eq_tag Bool)
(define-fun strong_m () Bool (and (not a_weak) (not b_weak) eq_tag))
(define-fun weak_m () Bool eq_tag)
(assert (or
    (and strong_m (not weak_m))
    (and a_weak strong_m)
    (and b_weak strong_m)))
(check-sat)
""",
    ),
    (
        "http_cache_shared_safety",
        """
(declare-const no_store Bool)
(declare-const no_cache Bool)
(declare-const is_priv Bool)
(declare-const has_sm Bool)
(declare-const sm Int)
(declare-const has_ma Bool)
(declare-const ma Int)
(assert (and (>= sm 0) (>= ma 0)))
(define-fun fresh_shared () Int
    (ite (or no_store no_cache is_priv) 0
        (ite has_sm sm (ite has_ma ma 0))))
(assert (or
    (< fresh_shared 0)
    (and no_store (not (= fresh_shared 0)))
    (and no_cache (not (= fresh_shared 0)))
    (and is_priv (not (= fresh_shared 0)))))
(check-sat)
""",
    ),
    (
        "trace_span_duration_non_negative",
        """
(declare-const start_ns Int)
(declare-const raw_end Int)
(define-fun clamped_end () Int (ite (>= raw_end start_ns) raw_end start_ns))
(define-fun dur () Int (ite (>= clamped_end start_ns) (- clamped_end start_ns) 0))
(assert (< dur 0))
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

print(f"ALL {len(PROOFS)} Z3 GA M9 PROOFS PASSED")
