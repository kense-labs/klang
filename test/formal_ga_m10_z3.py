#!/usr/bin/env python3
"""Enterprise GA M10 (Wave 21) Z3 SMT-LIB2 formal proofs.

Proves 5 load-bearing arithmetic & state-machine properties via native Z3 (`z3 -in`):
1. `sql::ConnPool` capacity & idle conservation (`in_use + idle <= max_open`, `idle <= max_idle`).
2. `sql::TxState` terminal immutability (once COMMITTED or ROLLED_BACK, no op reopens it).
3. `sql::bind_query` `$k` decimal accumulator overflow freedom & `[1..count]` bounds.
4. `http_server::normalize_config` strictly positive header/body/timeout/poll bounds.
5. `pkcs8` DER TLV short/long length encoding exactness (length header + payload conservation).
"""

import shutil
import subprocess
import sys

Z3 = shutil.which("z3") or "/opt/homebrew/bin/z3"

PROOFS = {
    "sql_pool_capacity_and_conservation": """
(set-logic QF_LIA)
(declare-const max_open Int)
(declare-const max_idle Int)
(declare-const in_use Int)
(declare-const idle Int)
(declare-const closed Bool)

; Preconditions: valid pool state
(assert (>= max_open 1))
(assert (>= max_idle 0))
(assert (<= max_idle max_open))
(assert (>= in_use 0))
(assert (>= idle 0))
(assert (<= (+ in_use idle) max_open))
(assert (<= idle max_idle))
(assert (=> closed (= idle 0)))

; Acquire transition (only when not closed and either idle > 0 or in_use + idle < max_open)
(declare-const can_acq Bool)
(assert (= can_acq (and (not closed) (or (> idle 0) (< (+ in_use idle) max_open)))))
(declare-const in_use_a Int)
(declare-const idle_a Int)
(assert (= in_use_a (ite can_acq (+ in_use 1) in_use)))
(assert (= idle_a (ite (and can_acq (> idle 0)) (- idle 1) idle)))

; Release transition (when in_use > 0)
(declare-const in_use_r Int)
(declare-const idle_r Int)
(assert (= in_use_r (ite (> in_use 0) (- in_use 1) in_use)))
(assert (= idle_r (ite (and (> in_use 0) (not closed) (< idle max_idle)) (+ idle 1) idle)))

; Negate safety invariant across both transitions
(assert (or
  (< in_use_a 0) (< idle_a 0) (> (+ in_use_a idle_a) max_open) (> idle_a max_idle)
  (< in_use_r 0) (< idle_r 0) (> (+ in_use_r idle_r) max_open) (> idle_r max_idle)
  (and closed (> idle_r 0))))
(check-sat)
""",
    "sql_tx_terminal_monotonicity": """
(set-logic QF_LIA)
; 0=IDLE, 1=ACTIVE, 2=COMMITTED, 3=ROLLED_BACK
(declare-const st Int)
(declare-const op Int) ; 0=begin, 1=commit, 2=rollback, 3=savepoint
(declare-const st_next Int)
(assert (or (= st 2) (= st 3)))
(assert (and (>= op 0) (<= op 3)))
(assert (= st_next
  (ite (= op 0) (ite (= st 0) 1 st)
  (ite (= op 1) (ite (= st 1) 2 st)
  (ite (= op 2) (ite (= st 1) 3 st)
       st)))))
(assert (not (= st_next st)))
(check-sat)
""",
    "sql_placeholder_bounds_sound": """
(set-logic QF_LIA)
(declare-const I64_MAX Int)
(assert (= I64_MAX 9223372036854775807))
(declare-const n Int)
(declare-const d Int)
(declare-const cnt Int)
(assert (>= n 0))
(assert (<= n I64_MAX))
(assert (and (>= d 0) (<= d 9)))
(assert (>= cnt 0))
(assert (<= cnt I64_MAX))
; Guarded step: if n <= (I64_MAX - d) / 10 then n' = 10*n + d <= I64_MAX
(declare-const ok_step Bool)
(assert (= ok_step (<= n (div (- I64_MAX d) 10))))
(declare-const n_next Int)
(assert (= n_next (ite ok_step (+ (* 10 n) d) n)))
; Bound check: ok_idx iff n_next >= 1 && n_next <= cnt -> 0 <= n_next - 1 < cnt
(declare-const ok_idx Bool)
(assert (= ok_idx (and (>= n_next 1) (<= n_next cnt))))
(assert (or
  (> n_next I64_MAX)
  (< n_next 0)
  (and ok_idx (or (< (- n_next 1) 0) (>= (- n_next 1) cnt)))))
(check-sat)
""",
    "http_server_config_positive_bounds": """
(set-logic QF_LIA)
(declare-const mh Int)
(declare-const mb Int)
(declare-const rt Int)
(declare-const ap Int)
(declare-const mc Int)
(declare-const nmh Int)
(declare-const nmb Int)
(declare-const nrt Int)
(declare-const nap Int)
(declare-const nmc Int)
(assert (= nmh (ite (> mh 0) mh 65536)))
(assert (= nmb (ite (> mb 0) mb 16777216)))
(assert (= nrt (ite (> rt 0) rt 5000)))
(assert (= nap (ite (> ap 0) ap 50)))
(assert (= nmc (ite (> mc 0) mc 0)))
(assert (or (<= nmh 0) (<= nmb 0) (<= nrt 0) (<= nap 0) (< nmc 0)))
(check-sat)
""",
    "pkcs8_der_len_conservation": """
(set-logic QF_LIA)
(declare-const vlen Int)
(assert (and (>= vlen 0) (<= vlen 65535)))
; DER length header size: 1 byte if <128, 2 bytes if <256, 3 bytes if <65536
(declare-const hdr_len Int)
(assert (= hdr_len (ite (< vlen 128) 1 (ite (< vlen 256) 2 3))))
(declare-const total Int)
(assert (= total (+ 1 hdr_len vlen)))
; Total TLV length must strictly exceed payload and never exceed 1 + 3 + 65535
(assert (or (<= total vlen) (> total 65539) (< (- total (+ 1 hdr_len)) 0)))
(check-sat)
""",
}


def main() -> int:
    for name, smt in PROOFS.items():
        proc = subprocess.run([Z3, "-in"], input=smt, text=True, capture_output=True)
        out = proc.stdout.strip().splitlines()
        if proc.returncode != 0 or not out or out[0] != "unsat":
            print(f"FAILED {name}: rc={proc.returncode} out={proc.stdout} err={proc.stderr}", file=sys.stderr)
            return 1
        print(f"PROVED (Z3 unsat): {name}")
    print(f"ALL {len(PROOFS)} Z3 GA M10 PROOFS PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
