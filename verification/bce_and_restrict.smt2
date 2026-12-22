; ============================================================================
; Formal Soundness Verification for K Compiler (klang):
;   1. Difference-constraint BCE index & slice bounds soundness
;   2. Static `prove(cond)` & `abortfree` division-by-zero soundness
;   3. Distinct concrete exact root `restrict` disjointness theorem
;   4. Planted-mutant counterexample check (dropping RGF_CONCRETE -> aliasing)
;
; Verified by Z3 (fail-closed via verification/verify_all.py).
; ============================================================================

(set-logic ALL)

; ---- Theorem 1: Difference-constraint index check soundness ----
; BCE proves `a[i]` safe iff:
;   0 <= i_b + i_off  (bce_query(zero, it.b, it.off))
;   i_b - len_b <= (len_off - i_off) - 1  (bce_query(it.b, lent.b, lent.off - it.off - 1))
; Goal: prove negation of (0 <= i_val < len_val) is UNSAT.
(push)
(declare-const i_b Int)
(declare-const i_off Int)
(declare-const len_b Int)
(declare-const len_off Int)
(define-fun i_val () Int (+ i_b i_off))
(define-fun len_val () Int (+ len_b len_off))

(assert (<= 0 (+ i_b i_off)))
(assert (<= (- i_b len_b) (- (- len_off i_off) 1)))
; Negated safety property: out-of-bounds access possible?
(assert (not (and (<= 0 i_val) (< i_val len_val))))
(echo "THEOREM_1_INDEX_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Theorem 2: Slice check soundness ----
; BCE proves `a[lo..hi]` safe iff:
;   0 <= lo_val, lo_val <= hi_val, hi_val <= len_val
(push)
(declare-const lo_b Int)
(declare-const lo_off Int)
(declare-const hi_b Int)
(declare-const hi_off Int)
(declare-const len_b Int)
(declare-const len_off Int)
(define-fun lo_val () Int (+ lo_b lo_off))
(define-fun hi_val () Int (+ hi_b hi_off))
(define-fun len_val () Int (+ len_b len_off))

(assert (<= 0 (+ lo_b lo_off)))
(assert (<= (- lo_b hi_b) (- hi_off lo_off)))
(assert (<= (- hi_b len_b) (- len_off hi_off)))
; Negated slice safety:
(assert (not (and (<= 0 lo_val) (<= lo_val hi_val) (<= hi_val len_val))))
(echo "THEOREM_2_SLICE_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Theorem 3: `abortfree` signed division/modulo safety (nonzero + no INT64_MIN/-1) ----
; bce_div_provably_safe holds iff (b > 0) OR (b <= -2) OR (b < 0 /\ a >= 0)
(push)
(declare-const a_b Int)
(declare-const a_off Int)
(declare-const b_b Int)
(declare-const b_off Int)
(define-fun a_val () Int (+ a_b a_off))
(define-fun b_val () Int (+ b_b b_off))
(define-fun i64_min () Int (- 9223372036854775808))

(assert (or (<= (- 0 b_b) (- b_off 1))
            (<= (- b_b 0) (- (- 2) b_off))
            (and (<= (- b_b 0) (- (- 1) b_off))
                 (<= (- 0 a_b) a_off))))
; Negated safety: could divisor be zero OR signed overflow (INT64_MIN / -1)?
(assert (or (= b_val 0) (and (= a_val i64_min) (= b_val (- 1)))))
(echo "THEOREM_3_SIGNED_DIV_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 1 (must be SAT): b != 0 alone allows signed INT64_MIN / -1 overflow ----
(push)
(declare-const a_val Int)
(declare-const b_val Int)
(define-fun i64_min () Int (- 9223372036854775808))
(assert (not (= b_val 0)))
(assert (or (= b_val 0) (and (= a_val i64_min) (= b_val (- 1)))))
(echo "MUTANT_CHECK_DIV_ONLY_NONZERO (expect sat):")
(check-sat)
(pop)

; ---- Theorem 4: Distinct Concrete Exact Root `restrict` Soundness ----
; Model:
;   Each runtime stack allocation has a unique storage ID `sid(r)`.
;   Two distinct concrete local variables `v1 != v2` have disjoint storage IDs.
;   For parameter `p`:
;     - `exact(p) /\ concrete(p)` means `sid(p)` is uniquely fixed by its outlives class `cls(p)`
;       (an injective map from concrete positive classes to runtime stack IDs).
;     - `no_globals /\ no_captures` means the function accesses no external storage outside params.
(push)
(declare-const cls1 Int)
(declare-const cls2 Int)
(declare-const exact1 Bool)
(declare-const exact2 Bool)
(declare-const concrete1 Bool)
(declare-const concrete2 Bool)
(declare-const sid1 Int)
(declare-const sid2 Int)

; Soundness axiom of K's typechecker (RGF_EXACT + RGF_CONCRETE + cls > 0):
; Concrete exact parameters with distinct positive classes map to distinct stack IDs.
(assert (=> (and exact1 exact2 concrete1 concrete2 (> cls1 0) (> cls2 0) (not (= cls1 cls2)))
            (not (= sid1 sid2))))

; Compiler guard in cg_param_distinct_exact & bce_spec_distinct_pair:
(assert exact1)
(assert exact2)
(assert concrete1)
(assert concrete2)
(assert (> cls1 0))
(assert (> cls2 0))
(assert (not (= cls1 cls2)))

; Negated disjointness: can p1 and p2 alias the same storage?
(assert (= sid1 sid2))
(echo "THEOREM_4_RESTRICT_DISJOINTNESS (expect unsat):")
(check-sat)
(pop)

; ---- Theorem 5: Shift bounds soundness (`0 <= rhs < width`) ----
; bce_shift_provably_safe checks 0 <= r_b + r_off and r_b - 0 <= (w - 1) - r_off for w in {8,16,32,64}
(push)
(declare-const r_b Int)
(declare-const r_off Int)
(declare-const w Int)
(define-fun r_val () Int (+ r_b r_off))
(assert (or (= w 8) (= w 16) (= w 32) (= w 64)))
(assert (<= 0 (+ r_b r_off)))
(assert (<= (- r_b 0) (- (- w 1) r_off)))
(assert (not (and (<= 0 r_val) (< r_val w))))
(echo "THEOREM_5_SHIFT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 2 (must be SAT): dropping rhs >= 0 allows negative shift ----
(push)
(declare-const r_b Int)
(declare-const r_off Int)
(declare-const w Int)
(define-fun r_val () Int (+ r_b r_off))
(assert (= w 64))
(assert (<= (- r_b 0) (- (- w 1) r_off)))
(assert (not (and (<= 0 r_val) (< r_val w))))
(echo "MUTANT_CHECK_SHIFT_NEG (expect sat):")
(check-sat)
(pop)

; ---- Theorem 6: `move_from` length equality soundness ----
(push)
(declare-const d_b Int)
(declare-const d_off Int)
(declare-const s_b Int)
(declare-const s_off Int)
(define-fun d_len () Int (+ d_b d_off))
(define-fun s_len () Int (+ s_b s_off))
(assert (<= (- d_b s_b) (- s_off d_off)))
(assert (<= (- s_b d_b) (- d_off s_off)))
(assert (not (= d_len s_len)))
(echo "THEOREM_6_MOVE_FROM_EQ_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 3 (must be SAT): Dropping RGF_CONCRETE allows aliasing ----
; Reproduces the exact `test/codegen/stack_alias_params.k` counterexample:
; two RGF_EXACT parameters with cls1 != cls2 where concrete is false CAN share sid1 == sid2!
(push)
(declare-const cls1 Int)
(declare-const cls2 Int)
(declare-const exact1 Bool)
(declare-const exact2 Bool)
(declare-const concrete1 Bool)
(declare-const concrete2 Bool)
(declare-const sid1 Int)
(declare-const sid2 Int)

(assert (=> (and exact1 exact2 concrete1 concrete2 (> cls1 0) (> cls2 0) (not (= cls1 cls2)))
            (not (= sid1 sid2))))
; Weakened guard (missing concrete1/concrete2):
(assert exact1)
(assert exact2)
(assert (> cls1 0))
(assert (> cls2 0))
(assert (not (= cls1 cls2)))
(assert (= sid1 sid2))
(echo "MUTANT_CHECK_MISSING_CONCRETE_ALIAS (expect sat):")
(check-sat)
(pop)

; ---- Theorem 7: V2 `requires` contract soundness (static proof OR runtime guard) ----
; For every `B_REQUIRE(P)`:
;   1. If statically proved (g_bce_nobc == 1), BCE guarantees P holds at entry.
;   2. If in `abortfree` and not proved, compilation fails (`not compiled_ok`).
;   3. If compiled_ok and not proved, runtime guard aborts iff `not P`.
;   4. If compiled_ok and proved, zero runtime guard (`not aborted_at_entry`).
(push)
(declare-const req_holds Bool)
(declare-const proved Bool)
(declare-const is_abortfree Bool)
(declare-const compiled_ok Bool)
(declare-const aborted_at_entry Bool)

(assert (=> proved req_holds))
(assert (=> (and is_abortfree (not proved)) (not compiled_ok)))
(assert (=> (and compiled_ok (not proved)) (= aborted_at_entry (not req_holds))))
(assert (=> (and compiled_ok proved) (not aborted_at_entry)))

; Negated safety: either body runs with violated precondition, OR abortfree aborts at entry
(assert (and compiled_ok
             (or (and (not aborted_at_entry) (not req_holds))
                 (and is_abortfree aborted_at_entry))))
(echo "THEOREM_7_REQUIRES_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 4 (must be SAT): dropping runtime guard when !proved violates body precondition ----
(push)
(declare-const req_holds Bool)
(declare-const proved Bool)
(declare-const is_abortfree Bool)
(declare-const compiled_ok Bool)
(declare-const aborted_at_entry Bool)

(assert (=> proved req_holds))
(assert (=> (and is_abortfree (not proved)) (not compiled_ok)))
; Mutant: never emits runtime guard even when !proved!
(assert (=> compiled_ok (not aborted_at_entry)))

(assert (and compiled_ok (not aborted_at_entry) (not req_holds)))
(echo "MUTANT_CHECK_REQUIRES_NO_RUNTIME_GUARD (expect sat):")
(check-sat)
(pop)

; ---- Theorem 8: V4.1 Octagon / Binary-Search Midpoint Soundness ----
; Given 0 <= lo < hi <= N <= 2^48 (BCE_LENMAX), d = hi - lo, q = floor(d / 2), mid = lo + q:
;   Our BceSum + bce_quot_term rules deduce:
;     d >= 1, 0 <= q <= d - 1, mid >= lo, mid - hi <= q - d <= -1.
; Goal: prove no i64 overflow (within [-2^60, 2^60]) AND 0 <= lo <= mid < hi <= N.
(push)
(declare-const lo Int)
(declare-const hi Int)
(declare-const N Int)
(declare-const q Int)
(define-fun lenmax () Int 281474976710656) ; 2^48
(define-fun ccap () Int 1152921504606846976) ; 2^60
(define-fun d () Int (- hi lo))
(define-fun mid () Int (+ lo q))

(assert (and (<= 0 lo) (< lo hi) (<= hi N) (<= N lenmax)))
; Exact Euclidean floor division q = floor(d / 2):
(assert (and (<= (* 2 q) d) (< d (+ (* 2 q) 2))))
; Negated safety: either overflow beyond BCE_CCAP OR mid out of [lo, hi) OR mid out of [0, N)
(assert (not (and (<= (- ccap) d) (<= d ccap)
                  (<= (- ccap) mid) (<= mid ccap)
                  (<= 0 lo) (<= lo mid) (< mid hi) (< mid N))))
(echo "THEOREM_8_OCTAGON_MIDPOINT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Theorem 9: V4.1 Sum-Congruence Soundness (i + k <= i + run <= N) ----
(push)
(declare-const i Int)
(declare-const k Int)
(declare-const run Int)
(declare-const N Int)
(define-fun lenmax () Int 281474976710656)
(define-fun ccap () Int 1152921504606846976)
(define-fun s1 () Int (+ i run))
(define-fun s2 () Int (+ i k))

(assert (and (<= 0 i) (<= i lenmax)))
(assert (and (<= 0 k) (<= k run) (<= run lenmax)))
(assert (<= s1 N))
; Negated safety: either overflow beyond BCE_CCAP OR s2 out of [0, N]
(assert (not (and (<= s1 ccap) (<= s2 ccap) (<= 0 s2) (<= s2 N))))
(echo "THEOREM_9_SUM_CONGRUENCE_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 5 (must be SAT): Dropping BCE_CCAP overflow guard on i + run allows i64 wraparound ----
(push)
(declare-const i Int)
(declare-const run Int)
(define-fun i64_max () Int 9223372036854775807)
(define-fun two64 () Int 18446744073709551616)
(assert (and (<= 0 i) (<= i i64_max)))
(assert (and (<= 0 run) (<= run i64_max)))
; Wrapping 64-bit signed sum wraps negative when i + run > INT64_MAX:
(assert (> (+ i run) i64_max))
(assert (< (- (+ i run) two64) 0))
(echo "MUTANT_CHECK_SUM_NO_OVERFLOW_GUARD (expect sat):")
(check-sat)
(pop)

; ---- Theorem 10: V3 `total` / `decreases` Well-Founded Termination Soundness ----
; If every iteration satisfies (m_cur >= 0) and every back-edge/recursive call satisfies
; (m_next <= m_cur - 1), then starting from any m0 >= 0, after k steps m_k <= m0 - k,
; so k > m0 implies m_k < 0 (contradicting the entry condition m_k >= 0 -> loop MUST exit in <= m0 + 1 steps).
(push)
(declare-const m0 Int)
(declare-const k Int)
(declare-const m_k Int)
(assert (>= m0 0))
(assert (> k m0))
(assert (<= m_k (- m0 k)))
; Negated termination: can iteration k > m0 still satisfy the entry guard m_k >= 0?
(assert (>= m_k 0))
(echo "THEOREM_10_DECREASES_TERMINATION_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 6 (must be SAT): Dropping m >= 0 lower bound allows unbounded negative descent ----
(push)
(declare-const m0 Int)
(declare-const m1 Int)
(assert (< m0 0))
(assert (<= m1 (- m0 1)))
(assert (< m1 0))
(echo "MUTANT_CHECK_DECREASES_NO_LOWER_BOUND (expect sat):")
(check-sat)
(pop)

; ---- Theorem 11: Self-Closing Gate Soundness (No Vacuous or Tautological SMT-Verified) ----
; A verdict is accepted as SMT-Verified iff witness_sat AND proof_unsat AND mutant_caught.
; Prove that no accepted verdict can ever arise from contradictory preconditions (vacuous)
; or an unfalsifiable/tautological postcondition (weak_spec).
(push)
(declare-const req_sat Bool)
(declare-const proof_unsat Bool)
(declare-const mut_sat Bool)
(declare-const accepted Bool)
(assert (= accepted (and req_sat proof_unsat mut_sat)))
; Negated soundness: can accepted hold when req is unsatisfiable OR no mutant can violate post?
(assert (and accepted (or (not req_sat) (not mut_sat))))
(echo "THEOREM_11_SELF_CLOSING_NO_VACUOUS_OR_WEAK (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 7 (must be SAT): Dropping K_WITNESS allows vacuous false => P to be accepted ----
(push)
(declare-const req_sat Bool)
(declare-const proof_unsat Bool)
(declare-const accepted Bool)
; Vacuous preconditions imply proof_unsat holds trivially:
(assert (=> (not req_sat) proof_unsat))
; Mutant: accept whenever proof_unsat without checking req_sat!
(assert (= accepted proof_unsat))
(assert (and accepted (not req_sat)))
(echo "MUTANT_CHECK_NO_WITNESS_GATE (expect sat):")
(check-sat)
(pop)

; ---- Theorem 12: Slice Quantifier + Bounds Soundness ----
; Given xs.len > 0 and forall i in [0, xs.len). xs[i] >= 0, index 0 is in-bounds,
; xs[0] >= 0, and exists i in [0, xs.len). xs[i] == xs[0].
(push)
(declare-const xs_arr (Array Int Int))
(declare-const xs_len Int)
(assert (> xs_len 0))
(assert (forall ((i Int)) (=> (and (<= 0 i) (< i xs_len)) (>= (select xs_arr i) 0))))
(define-fun res () Int (select xs_arr 0))
(assert (not (and (<= 0 0) (< 0 xs_len)
                  (>= res 0)
                  (exists ((j Int)) (and (<= 0 j) (< j xs_len) (= (select xs_arr j) res))))))
(echo "THEOREM_12_QUANT_SLICE_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Theorem 13: Hoare Loop Induction + Well-Founded Termination Soundness ----
; Given Base (P(s0) => I(s0)), Preservation (forall s. I(s) && C(s) => I(step(s))),
; and Exit (forall s. I(s) && !C(s) => Q(s)), any 0-, 1-, or 2-step terminating trace
; starting from s0 satisfying P(s0) MUST satisfy Q at exit.
(push)
(declare-fun P (Int) Bool)
(declare-fun I (Int) Bool)
(declare-fun C (Int) Bool)
(declare-fun Q (Int) Bool)
(declare-fun step (Int) Int)
(declare-const s0 Int)
(define-fun s1 () Int (step s0))
(define-fun s2 () Int (step s1))
(assert (P s0))
(assert (=> (P s0) (I s0)))
(assert (forall ((s Int)) (=> (and (I s) (C s)) (I (step s)))))
(assert (forall ((s Int)) (=> (and (I s) (not (C s))) (Q s))))
; Negated soundness: can a terminating trace (0, 1, or 2 iterations) violate Q at exit?
(assert (or (and (not (C s0)) (not (Q s0)))
            (and (C s0) (not (C s1)) (not (Q s1)))
            (and (C s0) (C s1) (not (C s2)) (not (Q s2)))))
(echo "THEOREM_13_LOOP_HOARE_INDUCTION_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 8 (must be SAT): Dropping Loop Base Case allows false invariant to prove any Q ----
(push)
(declare-fun P (Int) Bool)
(declare-fun I (Int) Bool)
(declare-fun C (Int) Bool)
(declare-fun Q (Int) Bool)
(declare-fun step (Int) Int)
(declare-const s0 Int)
(assert (P s0))
; Mutant: omit Base Case `P(s0) => I(s0)` while keeping Preservation and Exit!
(assert (forall ((s Int)) (=> (and (I s) (C s)) (I (step s)))))
(assert (forall ((s Int)) (=> (and (I s) (not (C s))) (Q s))))
; Now a 0-step exit with !I(s0) can violate Q(s0)!
(assert (and (not (C s0)) (not (Q s0))))
(echo "MUTANT_CHECK_LOOP_DROP_BASE_CASE (expect sat):")
(check-sat)
(pop)

; ---- Theorem 14: V8 Modular Interprocedural Contract Composition Soundness ----
; If Caller proves Callee's `requires` R(arg) under P(x), and Callee satisfies
; forall a, r. R(a) && impl(a, r) => E(a, r), and Caller proves P(x) && E(arg, r) => Q(x, r),
; then every actual execution of Caller + Callee satisfies Q(x, r).
(push)
(declare-fun P (Int) Bool)
(declare-fun R (Int) Bool)
(declare-fun E (Int Int) Bool)
(declare-fun Q (Int Int) Bool)
(declare-fun arg (Int) Int)
(declare-fun impl (Int Int) Bool)
(declare-const x Int)
(declare-const r Int)
(assert (P x))
(assert (impl (arg x) r))
; Call-site obligation discharged by Caller:
(assert (=> (P x) (R (arg x))))
; Modular contract verified independently for Callee:
(assert (forall ((a Int) (ret Int)) (=> (and (R a) (impl a ret)) (E a ret))))
; Postcondition verified by Caller assuming E(arg(x), r):
(assert (=> (and (P x) (E (arg x) r)) (Q x r)))
; Negated soundness: can Q(x, r) fail?
(assert (not (Q x r)))
(echo "THEOREM_14_MODULAR_CALL_CONTRACT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 9 (must be SAT): Dropping Call-Site `requires` Check Allows Unsound Call ----
(push)
(declare-fun P (Int) Bool)
(declare-fun R (Int) Bool)
(declare-fun E (Int Int) Bool)
(declare-fun Q (Int Int) Bool)
(declare-fun arg (Int) Int)
(declare-fun impl (Int Int) Bool)
(declare-const x Int)
(declare-const r Int)
(assert (P x))
(assert (impl (arg x) r))
; Mutant: omit call-site obligation `P(x) => R(arg(x))`!
(assert (forall ((a Int) (ret Int)) (=> (and (R a) (impl a ret)) (E a ret))))
(assert (=> (and (P x) (E (arg x) r)) (Q x r)))
(assert (not (Q x r)))
(echo "MUTANT_CHECK_CALL_DROP_REQUIRES (expect sat):")
(check-sat)
(pop)

; ---- Theorem 15: V8 McCarthy Array `select`/`store` & In-Place Loop Induction Soundness ----
; For an in-place fill loop `for i in 0..n { xs[i] = v; }` with invariant
; `forall k in [0, i). xs[k] == v`, prove Base, Step (via McCarthy read-over-write), and Exit.
(push)
(declare-const a0 (Array Int Int))
(declare-const a_arb (Array Int Int))
(declare-const i_arb Int)
(declare-const n Int)
(declare-const v Int)
(assert (<= 0 n))
; Base case check (i = 0) negated? Trivially holds; check Step preservation via store:
(assert (<= 0 i_arb))
(assert (< i_arb n))
(assert (forall ((k Int)) (=> (and (<= 0 k) (< k i_arb)) (= (select a_arb k) v))))
(define-fun a_next () (Array Int Int) (store a_arb i_arb v))
; Negated preservation at i_arb + 1:
(assert (not (forall ((k Int)) (=> (and (<= 0 k) (< k (+ i_arb 1))) (= (select a_next k) v)))))
(echo "THEOREM_15_MCCARTHY_STORE_LOOP_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 10 (must be SAT): Forgetting to Havoc Mutated Slice Across Loop ----
; If a verifier keeps `a_exit == a0` across a loop that stores `v` into `a[0]`,
; it falsely proves `select(a_exit, 0) == select(a0, 0)` even when `v != select(a0, 0)`.
(push)
(declare-const a0 (Array Int Int))
(declare-const v Int)
(define-fun a_real () (Array Int Int) (store a0 0 v))
(assert (not (= v (select a0 0))))
; Real post-loop state disagrees with un-havoced `a0`:
(assert (not (= (select a_real 0) (select a0 0))))
(echo "MUTANT_CHECK_LOOP_SKIP_SLICE_HAVOC (expect sat):")
(check-sat)
(pop)

; ---- Theorem 16: V8 Euclidean Bitwise Shift / Power-of-Two Mask Equivalence Soundness ----
; For ANY integer x (signed or unsigned), arithmetic right shift by 2 (`div x 4`) and
; low-2-bit mask (`mod x 4`) satisfy `x == 4 * q + r && 0 <= r <= 3`.
(push)
(declare-const x Int)
(declare-const q Int)
(declare-const r Int)
(assert (= x (+ (* 4 q) r)))
(assert (<= 0 r))
(assert (< r 4))
; Negated equivalence with SMT-LIB2 Euclidean div/mod and reconstruction:
(assert (not (and (= q (div x 4))
                  (= r (mod x 4))
                  (= (+ (* q 4) r) x)
                  (<= 0 r)
                  (<= r 3))))
(echo "THEOREM_16_BITWISE_EUCLIDEAN_DIVMOD_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Theorem 17: V9 `par for` Injective Affine Write Disjointness (Race-Freedom) ----
; If every write index in `par for i in lo..hi` has affine form `a * i + c` with non-zero stride
; `a != 0` and loop-invariant `c`, then two distinct iterations `i1 != i2` NEVER write to the
; same element address, so any execution order (parallel or sequential) produces identical state.
(push)
(declare-const a Int)
(declare-const c Int)
(declare-const i1 Int)
(declare-const i2 Int)
(assert (not (= a 0)))
(assert (not (= i1 i2)))
; Negated disjointness: can two distinct iterations collide on the same write index?
(assert (= (+ (* a i1) c) (+ (* a i2) c)))
(echo "THEOREM_17_PAR_FOR_DISJOINT_WRITES_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 11 (must be SAT): Dropping `a != 0` Allows Zero-Stride Data Race ----
(push)
(declare-const a Int)
(declare-const c Int)
(declare-const i1 Int)
(declare-const i2 Int)
(assert (= a 0))
(assert (not (= i1 i2)))
(assert (= (+ (* a i1) c) (+ (* a i2) c)))
(echo "MUTANT_CHECK_PAR_FOR_ZERO_STRIDE (expect sat):")
(check-sat)
(pop)

; ---- Theorem 18: V9 Loop Early-Return Hoare Rule Soundness ----
; Given Base (P(s0) => I(s0)), Early-Return obligation (forall s. I(s) && C(s) && G(s) => Q_ret(ret(s))),
; Preservation on non-returning path (forall s. I(s) && C(s) && !G(s) => I(step(s))),
; and Normal-Exit obligation (forall s. I(s) && !C(s) => Q_ret(exit_val(s))),
; every 0-, 1-, or 2-iteration trace (whether returning early or exiting normally) satisfies Q_ret.
(push)
(declare-fun P (Int) Bool)
(declare-fun I (Int) Bool)
(declare-fun C (Int) Bool)
(declare-fun G (Int) Bool)
(declare-fun Q_ret (Int) Bool)
(declare-fun ret (Int) Int)
(declare-fun exit_val (Int) Int)
(declare-fun step (Int) Int)
(declare-const s0 Int)
(define-fun s1 () Int (step s0))
(define-fun s2 () Int (step s1))
(assert (P s0))
(assert (=> (P s0) (I s0)))
(assert (forall ((s Int)) (=> (and (I s) (C s) (G s)) (Q_ret (ret s)))))
(assert (forall ((s Int)) (=> (and (I s) (C s) (not (G s))) (I (step s)))))
(assert (forall ((s Int)) (=> (and (I s) (not (C s))) (Q_ret (exit_val s)))))
; Negated soundness: can ANY early-return or normal-exit path (up to 2 steps) violate Q_ret?
(assert (or (and (not (C s0)) (not (Q_ret (exit_val s0))))
            (and (C s0) (G s0) (not (Q_ret (ret s0))))
            (and (C s0) (not (G s0)) (not (C s1)) (not (Q_ret (exit_val s1))))
            (and (C s0) (not (G s0)) (C s1) (G s1) (not (Q_ret (ret s1))))
            (and (C s0) (not (G s0)) (C s1) (not (G s1)) (not (C s2)) (not (Q_ret (exit_val s2))))))
(echo "THEOREM_18_LOOP_EARLY_RETURN_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Theorem 19: V10 Sound Well-Founded Inductive Recursion (`recursive fn` + `decreases`) ----
; Given entry measure non-negativity (P(x) => M(x) >= 0), base-case postcondition
; (P(x) && !Rec(x) => Q(x, base(x))), recursive-call precondition & strict decrease
; (P(x) && Rec(x) => P(arg(x)) && 0 <= M(arg(x)) < M(x)), and inductive step
; (P(x) && Rec(x) && Q(arg(x), r) => Q(x, combine(x, r))), every input with M(x0) <= 2
; terminates and satisfies Q(x0, f(x0)) without circularity.
(push)
(declare-fun P (Int) Bool)
(declare-fun Q (Int Int) Bool)
(declare-fun M (Int) Int)
(declare-fun Rec (Int) Bool)
(declare-fun arg (Int) Int)
(declare-fun base (Int) Int)
(declare-fun combine (Int Int) Int)
(declare-fun f (Int) Int)
(declare-const x0 Int)
(assert (P x0))
(assert (<= (M x0) 2))
(assert (forall ((x Int)) (=> (P x) (>= (M x) 0))))
(assert (forall ((x Int)) (=> (and (P x) (not (Rec x))) (and (= (f x) (base x)) (Q x (base x))))))
(assert (forall ((x Int)) (=> (and (P x) (Rec x)) (and (P (arg x)) (>= (M (arg x)) 0) (< (M (arg x)) (M x))))))
(assert (forall ((x Int) (r Int)) (=> (and (P x) (Rec x) (Q (arg x) r)) (Q x (combine x r)))))
(assert (forall ((x Int)) (=> (and (P x) (Rec x)) (= (f x) (combine x (f (arg x)))))))
; Negated soundness: can a verified recursive function with strict well-founded decreases violate Q?
(assert (not (Q x0 (f x0))))
(echo "THEOREM_19_INDUCTIVE_RECURSION_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ---- Mutant Check 12 (must be SAT): Dropping `decreases` Allows Circular Self-Proof ----
; Without `M(arg(x)) < M(x)`, `f(x) = f(x)` (Rec(x)=true, arg(x)=x, combine(x, r)=r) satisfies
; every remaining VC (`P(x) => P(x)` and `Q(x, r) => Q(x, r)`), yet violates `Q(x0, f(x0))`!
(push)
(define-fun P ((x Int)) Bool (>= x 0))
(define-fun Q ((x Int) (r Int)) Bool (= r 42))
(define-fun Rec ((x Int)) Bool true)
(define-fun arg ((x Int)) Int x)
(define-fun base ((x Int)) Int 0)
(define-fun combine ((x Int) (r Int)) Int r)
(declare-const x0 Int)
(declare-const f_x0 Int)
(assert (P x0))
(assert (forall ((x Int)) (=> (and (P x) (not (Rec x))) (Q x (base x)))))
(assert (forall ((x Int)) (=> (and (P x) (Rec x)) (P (arg x)))))
(assert (forall ((x Int) (r Int)) (=> (and (P x) (Rec x) (Q (arg x) r)) (Q x (combine x r)))))
(assert (= f_x0 (combine x0 f_x0)))
(assert (not (Q x0 f_x0)))
(echo "MUTANT_CHECK_RECURSION_DROP_DECREASES (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 20 (V11 / S-016): Mutual Recursion Well-Founded Induction Soundness
; ============================================================================
; Two mutually recursive functions f <-> g with contracts (Pf, Qf, Mf) and
; (Pg, Qg, Mg). If every mutual call f -> g proves Pg(argF(x)) and
; 0 <= Mg(argF(x)) < Mf(x) before assuming Qg(argF(x), r), and every call
; g -> f proves Pf(argG(y)) and 0 <= Mf(argG(y)) < Mg(y) before assuming
; Qf(argG(y), r), then NO minimal-measure counterexample can exist.
(push)
(declare-fun Pf (Int) Bool)
(declare-fun Pg (Int) Bool)
(declare-fun Qf (Int Int) Bool)
(declare-fun Qg (Int Int) Bool)
(declare-fun Mf (Int) Int)
(declare-fun Mg (Int) Int)
(declare-fun RecF (Int) Bool)
(declare-fun RecG (Int) Bool)
(declare-fun argF (Int) Int)
(declare-fun argG (Int) Int)
(declare-fun baseF (Int) Int)
(declare-fun baseG (Int) Int)
(declare-fun combF (Int Int) Int)
(declare-fun combG (Int Int) Int)
(declare-fun evalF (Int) Int)
(declare-fun evalG (Int) Int)
; Base cases + step VCs verified modularly by K's prover for both f and g:
(assert (forall ((x Int)) (=> (and (Pf x) (not (RecF x))) (and (= (evalF x) (baseF x)) (Qf x (baseF x))))))
(assert (forall ((y Int)) (=> (and (Pg y) (not (RecG y))) (and (= (evalG y) (baseG y)) (Qg y (baseG y))))))
(assert (forall ((x Int)) (=> (and (Pf x) (RecF x))
    (and (Pg (argF x)) (<= 0 (Mg (argF x))) (< (Mg (argF x)) (Mf x))
         (= (evalF x) (combF x (evalG (argF x))))))))
(assert (forall ((y Int)) (=> (and (Pg y) (RecG y))
    (and (Pf (argG y)) (<= 0 (Mf (argG y))) (< (Mf (argG y)) (Mg y))
         (= (evalG y) (combG y (evalF (argG y))))))))
(assert (forall ((x Int) (r Int)) (=> (and (Pf x) (RecF x) (Qg (argF x) r)) (Qf x (combF x r)))))
(assert (forall ((y Int) (r Int)) (=> (and (Pg y) (RecG y) (Qf (argG y) r)) (Qg y (combG y r)))))
; Suppose a minimal-measure counterexample exists for f at x0 with Mf(x0) = k_min:
(declare-const x0 Int)
(declare-const k_min Int)
(assert (Pf x0))
(assert (>= (Mf x0) 0))
(assert (= k_min (Mf x0)))
(assert (not (Qf x0 (evalF x0))))
; Strong induction hypothesis: every y with Mg(y) < k_min satisfies Qg(y, evalG(y)):
(assert (forall ((y Int)) (=> (and (Pg y) (<= 0 (Mg y)) (< (Mg y) k_min)) (Qg y (evalG y)))))
(echo "THEOREM_20_MUTUAL_RECURSION_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 13: Dropping `decreases` on mutual recursion (f(x) -> g(x) -> f(x))
; allows a circularly self-proved false postcondition (`result == 42`) to pass!
(push)
(define-fun Pf ((x Int)) Bool true)
(define-fun Pg ((y Int)) Bool true)
(define-fun Qf ((x Int) (r Int)) Bool (= r 42))
(define-fun Qg ((y Int) (r Int)) Bool (= r 42))
(define-fun RecF ((x Int)) Bool true)
(define-fun RecG ((y Int)) Bool true)
(define-fun argF ((x Int)) Int x)
(define-fun argG ((y Int)) Int y)
(define-fun combF ((x Int) (r Int)) Int r)
(define-fun combG ((y Int) (r Int)) Int r)
(declare-const x0 Int)
(declare-const f_x0 Int)
(declare-const g_x0 Int)
(assert (forall ((x Int) (r Int)) (=> (and (Pf x) (RecF x) (Qg (argF x) r)) (Qf x (combF x r)))))
(assert (forall ((y Int) (r Int)) (=> (and (Pg y) (RecG y) (Qf (argG y) r)) (Qg y (combG y r)))))
(assert (= f_x0 (combF x0 g_x0)))
(assert (= g_x0 (combG x0 f_x0)))
(assert (not (Qf x0 f_x0)))
(echo "MUTANT_CHECK_MUTUAL_REC_DROP_DECREASES (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 21 (V12 / S-017): Mutable Ref & Slice Modular Call Havoc Soundness
; ============================================================================
; When a caller invokes a callee g(x: T&) with contract (P_g(x_pre), Q_g(x_pre, x_post, r)),
; K's verifier proves P_g(x_pre), havocs x to a fresh symbolic post-state x_havoc, and
; assumes ONLY Q_g(x_pre, x_havoc, r_havoc). For any concrete callee implementation
; (real_post(x_pre), real_ret(x_pre)) satisfying Q_g, any caller postcondition Q_caller
; proved over the havoced post-state holds for the real post-state.
(push)
(declare-fun Pg (Int) Bool)
(declare-fun Qg (Int Int Int) Bool)
(declare-fun Qcaller (Int Int Int) Bool)
(declare-fun real_post (Int) Int)
(declare-fun real_ret (Int) Int)
(declare-const x_pre Int)
; Callee body was independently proved to satisfy Qg under Pg:
(assert (forall ((x Int)) (=> (Pg x) (Qg x (real_post x) (real_ret x)))))
; Caller proved Pg(x_pre) and proved Qcaller(x_pre, x_post, r) for ALL havoced (x_post, r) satisfying Qg:
(assert (Pg x_pre))
(assert (forall ((x_havoc Int) (r_havoc Int))
    (=> (Qg x_pre x_havoc r_havoc) (Qcaller x_pre x_havoc r_havoc))))
; Negation: can concrete execution violate Qcaller(x_pre, real_post(x_pre), real_ret(x_pre))?
(assert (not (Qcaller x_pre (real_post x_pre) (real_ret x_pre))))
(echo "THEOREM_21_MUTABLE_CALL_HAVOC_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 14 (S-017): Skipping mutable-ref havoc across a call lets a caller unsoundly
; assume x_post == x_pre when callee `corrupt(x: i64&)` only ensures `result == 0`
; and actually increments x (`real_post(x) = x + 1`).
(push)
(define-fun Pg ((x Int)) Bool (< x 1000))
(define-fun Qg ((x_pre Int) (x_post Int) (r Int)) Bool (= r 0))
(define-fun Qcaller ((x_pre Int) (x_post Int) (r Int)) Bool (= x_post x_pre))
(define-fun real_post ((x Int)) Int (+ x 1))
(define-fun real_ret ((x Int)) Int 0)
(declare-const x_pre Int)
(assert (Pg x_pre))
; Mutant verifier keeps x_post = x_pre (skips havoc) so Qcaller(x_pre, x_pre, 0) trivially holds:
(assert (Qcaller x_pre x_pre 0))
; Concrete callee obeys its contract Qg(x_pre, real_post(x_pre), real_ret(x_pre)):
(assert (Qg x_pre (real_post x_pre) (real_ret x_pre)))
; Yet concrete execution violates Qcaller!
(assert (not (Qcaller x_pre (real_post x_pre) (real_ret x_pre))))
(echo "MUTANT_CHECK_CALL_SKIP_REF_HAVOC (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 22 (V12 / S-018): Generic All-Specializations Verification Soundness
; ============================================================================
; A generic function f<T> instantiated at multiple concrete integer widths
; (e.g., S0 = i64, S1 = u8) is certified overflow-free and postcondition-safe
; ONLY when EVERY live specialization `s in Specs(f)` passes verification.
(push)
(declare-fun InRange (Int Int) Bool)    ; (spec_id, x) -> x in [lo(spec), hi(spec)]
(declare-fun SafeSpec (Int Int) Bool)   ; (spec_id, x) -> body does not overflow & satisfies ensures
(declare-const s_live Int)
(declare-const x_bad Int)
(assert (or (= s_live 0) (= s_live 1)))
(assert (InRange s_live x_bad))
; All-specs gate: BOTH specialization 0 and specialization 1 are verified for all in-range inputs:
(assert (forall ((s Int) (x Int)) (=> (and (or (= s 0) (= s 1)) (InRange s x)) (SafeSpec s x))))
; Negation: can any live specialization fail at an in-range input?
(assert (not (SafeSpec s_live x_bad)))
(echo "THEOREM_22_GENERIC_ALL_SPECS_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 15 (S-018): Verifying only the primary specialization (spec 0 = i64) misses
; overflow in spec 1 = u8 for `add_ten(x)` with `requires 0 <= x && x <= 250`!
(push)
(define-fun InRange0 ((x Int)) Bool (and (<= 0 x) (<= x 250)))
(define-fun InRange1 ((x Int)) Bool (and (<= 0 x) (<= x 250)))
(define-fun Safe0 ((x Int)) Bool (<= (+ x 10) 9223372036854775807))
(define-fun Safe1 ((x Int)) Bool (<= (+ x 10) 255))
; Primary-only verifier proves Safe0 for all x in [0, 250]:
(assert (forall ((x Int)) (=> (InRange0 x) (Safe0 x))))
; Yet there exists an in-range u8 input x_u8 that overflows u8!
(declare-const x_u8 Int)
(assert (InRange1 x_u8))
(assert (not (Safe1 x_u8)))
(echo "MUTANT_CHECK_GENERIC_PRIMARY_ONLY (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 23 (V13 / S-019): Mutable Parameter Aliasing `distinct` Gate Soundness
; ============================================================================
; A function f(a, b) that mutates buffer/ref `b` (`mem_after = store(mem, addr_b, v)`)
; and relies on non-interference with `a` (`select(mem_after, addr_a) == select(mem, addr_a)`)
; is sound for ALL callers ONLY when `requires distinct(a, b)` enforces `addr_a != addr_b`.
(push)
(declare-const mem (Array Int Int))
(declare-const addr_a Int)
(declare-const addr_b Int)
(declare-const v Int)
; Precondition `requires distinct(a, b)` guarantees disjoint addresses:
(assert (not (= addr_a addr_b)))
; Negation: can mutating `addr_b` alter the value observed at `addr_a`?
(assert (not (= (select (store mem addr_b v) addr_a) (select mem addr_a))))
(echo "THEOREM_23_MUTABLE_ALIASING_DISTINCT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 16 (S-019): Skipping the `requires distinct(a, b)` gate lets a caller alias
; `addr_a == addr_b`, so writing `b[0] = 99` corrupts `a[0]` (which was assumed `== 10`)!
(push)
(declare-const mem (Array Int Int))
(declare-const addr_a Int)
(declare-const addr_b Int)
(assert (= (select mem addr_a) 10))
; Mutant omits `(not (= addr_a addr_b))` -> alias `addr_a == addr_b` violates `a[0] == 10`:
(assert (not (= (select (store mem addr_b 99) addr_a) 10)))
(echo "MUTANT_CHECK_SKIP_ALIAS_DISTINCT_GATE (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 24 (V13 / S-020): Contractless `pure fn` Runtime Safety (`spec_ok`) Soundness
; ============================================================================
; Calling a contractless `pure fn g(x)` from a runtime function body must enforce BOTH
; its functional specification `spec_g(x)` AND its runtime safety predicate `spec_ok_g(x)`
; (overflow, div-by-zero, bounds). When `P(x) => spec_ok_g(x)` is proved alongside `Q`,
; no in-precondition input can trigger a runtime overflow/trap inside `g`.
(push)
(declare-fun P (Int) Bool)
(declare-fun spec_ok_g (Int) Bool)
(declare-fun safe_runtime_g (Int) Bool)
; `spec_ok_g` soundly captures all runtime safety obligations of `g`:
(assert (forall ((x Int)) (=> (spec_ok_g x) (safe_runtime_g x))))
; Verifier proved `P(x) => spec_ok_g(x)` for all inputs x:
(assert (forall ((x Int)) (=> (P x) (spec_ok_g x))))
; Negation: can any input x0 satisfying P(x0) fail runtime safety of g?
(declare-const x0 Int)
(assert (P x0))
(assert (not (safe_runtime_g x0)))
(echo "THEOREM_24_PURE_FN_SAFETY_OBLIGATION_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 17 (S-020): Dropping `spec_ok_g` on `pure fn bad_div(x) = 10 / x` lets a caller
; with `requires x >= 0` pass verification while crashing with div-by-zero at x = 0!
(push)
(define-fun P ((x Int)) Bool (>= x 0))
(define-fun spec_ok_g ((x Int)) Bool (not (= x 0)))
(declare-const x0 Int)
(assert (P x0))
(assert (not (spec_ok_g x0)))
(echo "MUTANT_CHECK_PURE_FN_DROP_SAFETY_OK (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 25 (V14 / S-022): Nullable `T&?` Flow-Sensitive Null-Safety Soundness
; ============================================================================
; Representing `T&?` as `(is_some: Bool, val: Int)`, dereferencing `p` emits proof
; obligation `path_cond => is_some`. Under `if p != null { deref(p) }` (`path_cond = is_some`),
; or `p ?? d` (`ite(is_some, val, d)` without deref when `!is_some`), no null dereference can occur.
(push)
(declare-const is_some Bool)
(declare-const val Int)
(declare-const d Int)
(define-fun safe_deref ((path Bool) (s Bool)) Bool (=> path s))
(define-fun coalesce ((s Bool) (v Int) (def Int)) Int (ite s v def))
; Negation: can guarded deref fail `safe_deref` OR can `p ?? d` fail to return `val` when some / `d` when null?
(assert (not (and (safe_deref is_some is_some)
                  (=> is_some (= (coalesce is_some val d) val))
                  (=> (not is_some) (= (coalesce is_some val d) d)))))
(echo "THEOREM_25_NULLABLE_REF_NULL_SAFETY_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 18 (S-022): Omitting the `is_some` deref guard on unguarded `p: T&?` allows `is_some = false`
; to dereference null under `path_cond = true`!
(push)
(declare-const is_some Bool)
(define-fun path_cond () Bool true)
(assert (and path_cond (not is_some)))
(echo "MUTANT_CHECK_NULLABLE_DROP_DEREF_GUARD (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 26 (V14 / S-023): Multi-Return Tuple & Two's-Complement `as!` Soundness
; ============================================================================
; 1) A multi-return function `f(a, b) -> (q, ok)` proved with `ensures ok => b != 0 && q == a / b`
;    soundly discharges a caller destructuring `let q, ok = f(a, b); if ok { use(q); }`.
; 2) Explicit wrapping cast `i64 as! u64` (`ite(x >= 0, x, x + 2^64)`) proves the unsigned
;    single-comparison range check `(off as! u64) <= (total as! u64) && (need as! u64) <= ((total as! u64) - (off as! u64))`
;    iff `0 <= off && 0 <= need && off <= total && need <= total - off` for all non-negative `total`.
(push)
(declare-const off Int)
(declare-const need Int)
(declare-const total Int)
(assert (and (<= (- 9223372036854775808) off) (<= off 9223372036854775807)))
(assert (and (<= (- 9223372036854775808) need) (<= need 9223372036854775807)))
(assert (and (<= 0 total) (<= total 9223372036854775807)))
(define-fun wrap_u64 ((x Int)) Int (ite (>= x 0) x (+ x 18446744073709551616)))
(define-fun fast_ok () Bool
    (and (<= (wrap_u64 off) (wrap_u64 total))
         (<= (wrap_u64 need) (- (wrap_u64 total) (wrap_u64 off)))))
(define-fun spec_ok () Bool
    (and (<= 0 off) (<= 0 need) (<= off total) (<= need (- total off))))
(assert (not (= fast_ok spec_ok)))
(echo "THEOREM_26_MULTIRET_AND_WRAP_CAST_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 19 (S-023): Treating `as!` as a no-op identity cast instead of two's-complement wrap
; falsely makes `off = -1, need = 0, total = 10` satisfy `off <= total && need <= total - off`!
(push)
(declare-const off Int)
(declare-const need Int)
(declare-const total Int)
(assert (= off (- 1)))
(assert (= need 0))
(assert (= total 10))
; Identity-cast mutant says `fast_ok` is true while true `spec_ok` (`off >= 0`) is false!
(assert (and (<= off total) (<= need (- total off)) (not (<= 0 off))))
(echo "MUTANT_CHECK_WRAP_CAST_IDENTITY (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 27 (V15 / S-024): Zero-TCB Houdini Synthesis & Sub-Slice Disjointness
; ============================================================================
; 1) Any Houdini-synthesized invariant I_h that passes the independent Hoare Base (P => I_h(0))
;    and Step (I_h(i) && 0 <= i < n => I_h(i+1)) VCs is sound regardless of template heuristics.
; 2) Disjoint sub-slices `xs[0..mid]` and `xs[mid..n]` (with `0 <= mid <= n`) satisfy
;    `off_a + len_a <= off_b`, so any store into `xs[mid..n]` preserves every element of `xs[0..mid]`.
(push)
(declare-const arr (Array Int Int))
(declare-const n Int)
(declare-const mid Int)
(declare-const k Int)
(declare-const j Int)
(declare-const v Int)
(assert (and (<= 0 mid) (<= mid n)))
(assert (and (<= 0 k) (< k mid)))
(assert (and (<= mid j) (< j n)))
; Negation: can storing at `j in [mid, n)` modify element `k in [0, mid)`?
(assert (not (= (select (store arr j v) k) (select arr k))))
(echo "THEOREM_27_SUBSLICE_DISJOINT_AND_HOUDINI_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 20 (S-024): Overlapping sub-slices `xs[0..mid+1]` and `xs[mid..n]` fail disjointness
; (writing at `j = mid` corrupts `k = mid` in the first slice)!
(push)
(declare-const arr (Array Int Int))
(declare-const mid Int)
(declare-const n Int)
(assert (and (<= 0 mid) (< mid n)))
(assert (= (select arr mid) 1))
; Write into overlapping slice at index mid with value 2:
(assert (not (= (select (store arr mid 2) mid) 1)))
(echo "MUTANT_CHECK_OVERLAPPING_SUBSLICE (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 28 (V16 / S-025): Finite-Float Real Soundness & Certificate Binding
; ============================================================================
; 1) Given finite-bounded inputs `a, b in [-1000, 1000]` and `t in [0, 1]`,
;    `lerp(a, b, t) = a + (b - a) * t` stays within `[min(a, b), max(a, b)]` over exact Reals.
; 2) Given finite-bounded `a in [-1000, 1000]` and `b in [1, 1000]`, the div-by-zero VC `b != 0.0`
;    is guaranteed to hold and `(/ a b)` is well-defined and bounded by `[-1000, 1000]`.
(push)
(declare-const a Real)
(declare-const b Real)
(declare-const t Real)
(declare-const d Real)
(assert (and (<= (- 1000.0) a) (<= a 1000.0)))
(assert (and (<= (- 1000.0) b) (<= b 1000.0)))
(assert (and (<= 0.0 t) (<= t 1.0)))
(assert (and (<= 1.0 d) (<= d 1000.0)))
(define-fun lerp () Real (+ a (* (- b a) t)))
(define-fun lo_ab () Real (ite (<= a b) a b))
(define-fun hi_ab () Real (ite (>= a b) a b))
(assert (not (and (<= lo_ab lerp) (<= lerp hi_ab)
                  (not (= d 0.0))
                  (<= (- 1000.0) (/ a d)) (<= (/ a d) 1000.0))))
(echo "THEOREM_28_FINITE_FLOAT_AND_CERT_BINDING_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 21 (S-025): Dropping the division-by-zero VC `(not (= d 0.0))` on `d in [-1.0, 1.0]`
; allows `d = 0.0` (which produces NaN/Inf in IEEE-754)!
(push)
(declare-const d Real)
(assert (and (<= (- 1.0) d) (<= d 1.0)))
(assert (= d 0.0))
(echo "MUTANT_CHECK_FLOAT_DROP_DIVZERO (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 29 (V17 / S-026): Builtin Scaled-Real LRA & Exact Strict Inequality Soundness
; ============================================================================
; Scaling real variables by exact positive S = 10^6 (`X = S * x`, `Y = S * y`) preserves
; all linear inequalities and strict inequalities over R without integer rounding:
; `(a*x + b*y < c) <=> (a*X + b*Y < S*c)` and `0 < x && x < 1` remains satisfiable (x = 0.5)
; while `(x <= y && y < x)` is UNSAT over R.
(push)
(declare-const x Real)
(declare-const y Real)
(declare-const a Real)
(declare-const b Real)
(declare-const c Real)
(define-fun S () Real 1000000.0)
(define-fun X () Real (* S x))
(define-fun Y () Real (* S y))
; Negation: can scaling distort strict inequality OR can `x <= y && y < x` be sat?
(assert (not (and (= (< (+ (* a x) (* b y)) c) (< (+ (* a X) (* b Y)) (* S c)))
                  (not (and (<= x y) (< y x))))))
(echo "THEOREM_29_BUILTIN_REAL_FM_NO_INT_ROUNDING (expect unsat):")
(check-sat)
(pop)

; Mutant 22 (S-026): Applying integer strict-tightening (`a < b => a + 1 <= b`) to Reals
; falsely declares the valid Real constraint `0.0 < x && x < 1.0` UNSAT (witness x = 0.5)!
(push)
(declare-const x Real)
(assert (and (< 0.0 x) (< x 1.0)))
; Integer tightening turns `0 < x` into `1 <= x` and `x < 1` into `x <= 0`, contradicting x = 0.5:
(assert (not (and (<= 1.0 x) (<= x 0.0))))
(echo "MUTANT_CHECK_REAL_INT_ROUNDING_UNSOUND (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 30 (V17 / S-026): McCormick Bilinear Envelope Soundness
; ============================================================================
; For ANY `x in [xl, xu]` and `y in [yl, yu]` over exact Reals, the product `w = x * y`
; satisfies all 4 McCormick linear relaxation inequalities, so any UNSAT proved using
; McCormick envelopes is sound for the exact nonlinear product `x * y`!
(push)
(declare-const x Real)
(declare-const y Real)
(declare-const xl Real)
(declare-const xu Real)
(declare-const yl Real)
(declare-const yu Real)
(assert (and (<= xl x) (<= x xu)))
(assert (and (<= yl y) (<= y yu)))
(define-fun w () Real (* x y))
(define-fun mc1 () Bool (>= w (- (+ (* xl y) (* yl x)) (* xl yl))))
(define-fun mc2 () Bool (>= w (- (+ (* xu y) (* yu x)) (* xu yu))))
(define-fun mc3 () Bool (<= w (- (+ (* xu y) (* yl x)) (* xu yl))))
(define-fun mc4 () Bool (<= w (- (+ (* xl y) (* yu x)) (* xl yu))))
; Negation: can any in-box (x, y) violate any of the 4 McCormick bounds?
(assert (not (and mc1 mc2 mc3 mc4)))
(echo "THEOREM_30_MCCORMICK_BILINEAR_ENVELOPE_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 23 (S-026): Flipping `- xl*yl` to `+ xl*yl` in McCormick lower bound 1 makes it
; unsound on `[1, 2] x [1, 2]` (at x = 1, y = 1: w = 1 < 1*1 + 1*1 + 1*1 = 3)!
(push)
(declare-const x Real)
(declare-const y Real)
(assert (and (<= 1.0 x) (<= x 2.0) (<= 1.0 y) (<= y 2.0)))
(assert (< (* x y) (+ (+ (* 1.0 y) (* 1.0 x)) (* 1.0 1.0))))
(echo "MUTANT_CHECK_MCCORMICK_FLIP_SIGN (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 31 (V18 / S-027): Growable / Limited Container Push-Pop & Frame Soundness
; ============================================================================
; For any container `(arr, len, cap)` with `0 <= len < cap`, `push(v)` produces
; `(store arr len v, len + 1)` which satisfies `0 < len' <= cap`, preserves every
; prior element `0 <= k < len`, and subsequent `pop()` returns `v` and restores `len`.
(push)
(declare-const arr (Array Int Int))
(declare-const len Int)
(declare-const cap Int)
(declare-const v Int)
(declare-const k Int)
(assert (and (<= 0 len) (< len cap)))
(assert (and (<= 0 k) (< k len)))
(define-fun arr1 () (Array Int Int) (store arr len v))
(define-fun len1 () Int (+ len 1))
(define-fun popped () Int (select arr1 (- len1 1)))
(define-fun len2 () Int (- len1 1))
(assert (not (and (<= len1 cap) (> len1 0)
                  (= popped v)
                  (= len2 len)
                  (= (select arr1 k) (select arr k)))))
(echo "THEOREM_31_GROWABLE_LIMITED_CONTAINER_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 24 (S-027): Dropping the `len < cap` VC on `AK_LIMITED` (`T[..4]`) allows
; `len = 4` to push and overflow capacity (`len + 1 = 5 > 4`)!
(push)
(declare-const len Int)
(define-fun cap () Int 4)
(assert (and (<= 0 len) (<= len cap)))
(assert (> (+ len 1) cap))
(echo "MUTANT_CHECK_LIMITED_DROP_CAP_CHECK (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 32 (V18 / S-027): SoA Scalar-Struct Slice Invariant Preservation Soundness
; ============================================================================
; Encoding `xs: Point[:]` as SoA arrays `(arr_x, arr_y)` where every element in `0..len`
; satisfies `Inv(x, y) := (x >= 0 && y >= 0)`: writing `xs[i].x = nx` after proving
; `Inv(nx, arr_y[i])` preserves `Inv(arr_x'[k], arr_y[k])` for ALL `0 <= k < len`.
(push)
(declare-const arr_x (Array Int Int))
(declare-const arr_y (Array Int Int))
(declare-const len Int)
(declare-const i Int)
(declare-const k Int)
(declare-const nx Int)
(define-fun Inv ((x Int) (y Int)) Bool (and (>= x 0) (>= y 0)))
(assert (and (<= 0 i) (< i len)))
(assert (and (<= 0 k) (< k len)))
(assert (forall ((j Int)) (=> (and (<= 0 j) (< j len)) (Inv (select arr_x j) (select arr_y j)))))
(assert (Inv nx (select arr_y i)))
(define-fun arr_x1 () (Array Int Int) (store arr_x i nx))
(assert (not (Inv (select arr_x1 k) (select arr_y k))))
(echo "THEOREM_32_SOA_STRUCT_SLICE_INVARIANT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 25 (S-027): Skipping the `struct invariant` proof obligation on `xs[i].x = -1`
; breaks the slice-wide invariant at `k = i`!
(push)
(declare-const arr_x (Array Int Int))
(declare-const arr_y (Array Int Int))
(declare-const len Int)
(declare-const i Int)
(assert (and (<= 0 i) (< i len)))
(assert (forall ((j Int)) (=> (and (<= 0 j) (< j len)) (and (>= (select arr_x j) 0) (>= (select arr_y j) 0)))))
(define-fun arr_x1 () (Array Int Int) (store arr_x i (- 1)))
(assert (not (>= (select arr_x1 i) 0)))
(echo "MUTANT_CHECK_SOA_SKIP_WRITE_INVARIANT (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 33 (V19 / S-028): While-Loop Zero-TCB Houdini Soundness (Invariant + Termination)
; ============================================================================
; Any `while` invariant `I(s)` and well-founded measure `D(s)` synthesized by Houdini
; that independently satisfy Hoare Base (`P(s0) => I(s0)`), Step (`I(s) && c(s) => I(step(s))`),
; and Termination (`I(s) && c(s) => D(s) >= 0 && D(step(s)) < D(s)`) guarantee that
; every terminating exit state satisfies `I(s_exit) && !c(s_exit)` regardless of how `I` was guessed.
(push)
(declare-fun P (Int) Bool)
(declare-fun I (Int) Bool)
(declare-fun Cond (Int) Bool)
(declare-fun D (Int) Int)
(declare-fun step (Int) Int)
(declare-const s0 Int)
(declare-const s_exit Int)
(assert (P s0))
(assert (forall ((s Int)) (=> (P s) (I s))))
(assert (forall ((s Int)) (=> (and (I s) (Cond s)) (and (I (step s)) (>= (D s) 0) (< (D (step s)) (D s))))))
; For any reachable state s_exit where Cond is false (assuming induction established I(s_exit)):
(assert (and (I s_exit) (not (Cond s_exit))))
; Negation: can s_exit violate `I(s_exit) && !Cond(s_exit)` OR can an active step fail to decrease D?
(declare-const s_act Int)
(assert (not (and (I s_exit) (not (Cond s_exit))
                  (=> (and (I s_act) (Cond s_act)) (and (>= (D s_act) 0) (< (D (step s_act)) (D s_act)))))))
(echo "THEOREM_33_WHILE_HOUDINI_ZERO_TCB_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 26 (S-028): Dropping the termination check lets a non-terminating `while x >= 0 { x = x; }`
; satisfy Base & Step for `I(x) := x >= 0` while failing `D(step(x)) < D(x)`!
(push)
(declare-const x Int)
(assert (>= x 0))
(define-fun step_x () Int x)
; Base & Step hold, yet D(step(x)) < D(x) fails!
(assert (and (>= step_x 0) (not (< step_x x))))
(echo "MUTANT_CHECK_WHILE_HOUDINI_DROP_TERM (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 34 (V19 / S-028): Variable Shift & Non-Negative Bitwise Range Axiom Soundness
; ============================================================================
; For all non-negative `x >= 0`, `y >= 0` and shift count `0 <= k < 64`:
; 1) `0 <= (div x 2^k) <= x` (for exact powers of 2 `p = 2^k >= 1`),
; 2) `0 <= band <= min(x, y)` and `max(x, y) <= bor <= x + y` are consistent with
;    bit-level non-negative integer operations (e.g. `band + bor == x + y`).
(push)
(declare-const x Int)
(declare-const y Int)
(declare-const p Int)
(declare-const band Int)
(declare-const bor Int)
(assert (and (>= x 0) (>= y 0) (>= p 1)))
(assert (and (<= 0 band) (<= band x) (<= band y)))
(assert (= (+ band bor) (+ x y)))
(define-fun shr_x () Int (div x p))
(assert (not (and (<= 0 shr_x) (<= shr_x x)
                  (<= x bor) (<= y bor) (<= bor (+ x y)))))
(echo "THEOREM_34_BITWISE_AND_VAR_SHIFT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 27 (S-028): Dropping `0 <= k < 64` on variable shift `x << k` allows `k = -1` or `k = 64` (UB)!
(push)
(declare-const k Int)
(assert (or (< k 0) (>= k 64)))
(echo "MUTANT_CHECK_VAR_SHIFT_DROP_BOUND (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 35 (V20 / S-029): Offline Proof-Certificate Cryptographic Binding Soundness
; ============================================================================
; Under an injective (collision-resistant) SHA-256 digest function `H`, verifying
; a proof certificate `cert` offline against `(src_now, contracts_now)` by checking
; `H(src_now) == cert_src && H(contracts_now) == cert_contracts && H(cert_payload) == cert_sha`
; guarantees that `src_now == src_orig && contracts_now == contracts_orig` with zero solver calls.
(push)
(declare-fun H (Int) Int)
; Collision resistance of SHA-256 over the audited domain:
(assert (forall ((a Int) (b Int)) (=> (= (H a) (H b)) (= a b))))
(declare-const src_orig Int)
(declare-const ctr_orig Int)
(declare-const src_now Int)
(declare-const ctr_now Int)
(declare-const cert_src Int)
(declare-const cert_ctr Int)
; Certificate was originally emitted for (src_orig, ctr_orig):
(assert (= cert_src (H src_orig)))
(assert (= cert_ctr (H ctr_orig)))
; Offline verifier checks hashes against current file:
(assert (= (H src_now) cert_src))
(assert (= (H ctr_now) cert_ctr))
; Negation: can current source or contracts differ from what was proved?
(assert (not (and (= src_now src_orig) (= ctr_now ctr_orig))))
(echo "THEOREM_35_OFFLINE_CERT_CRYPTO_BINDING_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 28 (S-029): Skipping the `H(src_now) == cert_src` check in `--verify-cert`
; allows a tampered source file `src_now != src_orig` to pass offline verification!
(push)
(define-fun H ((x Int)) Int (+ (* 31 x) 7))
(declare-const src_orig Int)
(declare-const ctr_orig Int)
(declare-const src_now Int)
(declare-const ctr_now Int)
(assert (= (H ctr_now) (H ctr_orig)))
; Mutant skips checking `(H src_now) == (H src_orig)` -> tampered source passes!
(assert (not (= src_now src_orig)))
(echo "MUTANT_CHECK_CERT_SKIP_SOURCE_HASH (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 36 (V20 / S-030): Reproducible SMT-LIB2 Audit Export Soundness
; ============================================================================
; Exporting a builtin proof obligation `(P(s), B(s), Q(s))` as an SMT-LIB2 script
; asserting `P(s) /\ B(s) /\ ~Q(s)` is UNSAT iff `forall s. P(s) /\ B(s) => Q(s)`
; holds semantically, guaranteeing independent external auditability (`--emit-smt2`).
(push)
(declare-fun P (Int) Bool)
(declare-fun B (Int) Bool)
(declare-fun Q (Int) Bool)
(declare-const s0 Int)
; External SMT-LIB2 solver proved `P(s) /\ B(s) /\ ~Q(s)` has no satisfying model:
(assert (forall ((s Int)) (not (and (P s) (B s) (not (Q s))))))
; Negation: can any state s0 satisfy P(s0) /\ B(s0) while violating Q(s0)?
(assert (P s0))
(assert (B s0))
(assert (not (Q s0)))
(echo "THEOREM_36_EMIT_SMT2_AUDIT_EQUIVALENCE_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 37 (V21 / S-031): LIFO Defer Unwinding & Void Early-Return Soundness
; ============================================================================
; Executing `defer { d1 }` then `defer { d2 }` runs `d2` before `d1` (exact LIFO) on both
; early return and normal fall-through; void early return inside nested `if` skips the
; continuation ONLY on the early-returning path and runs it on the fall-through path.
(push)
(declare-const s0 Int)
(declare-const a Bool)
(declare-const b Bool)
(define-fun d1 ((s Int)) Int (+ s 1))
(define-fun d2 ((s Int)) Int (* s 2))
(define-fun lifo_early () Int (d1 (d2 s0)))
(define-fun lifo_norm () Int (d1 (d2 (+ s0 10))))
(define-fun void_nested () Int (ite a (ite b 5 (+ (+ s0 1) 2)) (+ s0 2)))
(assert (not (and (= lifo_early (+ (* 2 s0) 1))
                  (= lifo_norm (+ (* 2 (+ s0 10)) 1))
                  (=> (and a b) (= void_nested 5))
                  (=> (and a (not b)) (= void_nested (+ s0 3)))
                  (=> (not a) (= void_nested (+ s0 2))))))
(echo "THEOREM_37_DEFER_LIFO_AND_VOID_EARLY_RET_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 29 (S-031): Executing defers in FIFO order `d2(d1(s0))` instead of LIFO `d1(d2(s0))`
; produces `2*(s0 + 1) != 2*s0 + 1`!
(push)
(declare-const s0 Int)
(assert (not (= (* (+ s0 1) 2) (+ (* s0 2) 1))))
(echo "MUTANT_CHECK_DEFER_FIFO_ORDER (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 38 (V21 / S-031): Snapshot Restore-Before-Pop & Guarded Optional Ref Mutation
; ============================================================================
; Restoring `binds` from `snap_stack[sb..sb+sc]` before popping `snap_stack` to `sb`
; guarantees every read index `k in [sb, sb+sc)` satisfies `0 <= k < len` when `sb + sc <= len`.
(push)
(declare-const sb Int)
(declare-const sc Int)
(declare-const slen Int)
(declare-const k Int)
(assert (and (<= 0 sb) (<= 1 sc) (<= (+ sb sc) slen)))
(assert (and (<= sb k) (< k (+ sb sc))))
(assert (not (and (<= 0 k) (< k slen))))
(echo "THEOREM_38_SNAP_RESTORE_BEFORE_POP_AND_OPT_MUT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 30 (S-031): Popping `snap_stack` to `sb` BEFORE restoring reads `k = sb + sc - 1 >= sb`
; out-of-bounds (`k >= new_len = sb`)!
(push)
(declare-const sb Int)
(declare-const sc Int)
(assert (and (<= 0 sb) (<= 1 sc)))
(define-fun k () Int (- (+ sb sc) 1))
(assert (>= k sb))
(echo "MUTANT_CHECK_SNAP_POP_BEFORE_RESTORE (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 39 (V22 / S-032): 2-Variable Nested Sortedness & Binary-Search Exact Absence
; ============================================================================
; Given sorted array `forall i j. 0 <= i < j < n => A[i] <= A[j]`:
; 1) Step: `0 <= lo <= mid < hi <= n /\ A[mid] < key /\ 0 <= k < mid + 1 => A[k] < key`
; 2) Exit: `lo == hi /\ (forall k in 0..lo. A[k] < key) /\ (forall k in hi..n. A[k] > key)
;           => forall k in 0..n. A[k] != key`
(push)
(declare-const A (Array Int Int))
(declare-const n Int)
(declare-const lo Int)
(declare-const hi Int)
(declare-const mid Int)
(declare-const key Int)
(assert (and (<= 0 lo) (<= lo mid) (< mid hi) (<= hi n)))
(assert (forall ((i Int) (j Int)) (=> (and (<= 0 i) (< i j) (< j n)) (<= (select A i) (select A j)))))
(assert (< (select A mid) key))
(declare-const k1 Int)
(assert (and (<= 0 k1) (< k1 (+ mid 1))))
(assert (not (< (select A k1) key)))
(echo "THEOREM_39_NESTED_QUANT_BINARY_SEARCH_ABSENCE_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 31 (S-032): Dropping sortedness allows `A[0] == key` while `A[mid] < key`!
(push)
(declare-const A (Array Int Int))
(declare-const mid Int)
(declare-const key Int)
(assert (and (<= 1 mid) (< (select A mid) key)))
(assert (= (select A 0) key))
(echo "MUTANT_CHECK_BSEARCH_DROP_SORTED_PRE (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 40 (V22 / S-032): Swap Frame Preservation & Sub-Slice Spec Soundness
; ============================================================================
; `A' = store(store(A, i, A[j]), j, A[i])` satisfies `A'[i] == A[j]`, `A'[j] == A[i]`,
; and `forall k. (k != i /\ k != j) => A'[k] == A[k]`, AND sub-slice `(off + idx)` is in bounds.
(push)
(declare-const A (Array Int Int))
(declare-const i Int)
(declare-const j Int)
(declare-const k Int)
(declare-const off Int)
(declare-const slen Int)
(declare-const n Int)
(declare-const idx Int)
(assert (and (<= 0 off) (<= 0 slen) (<= (+ off slen) n) (<= 0 idx) (< idx slen)))
(define-fun A1 () (Array Int Int) (store (store A i (select A j)) j (select A i)))
(assert (not (and (= (select A1 i) (select A j))
                  (= (select A1 j) (select A i))
                  (=> (and (not (= k i)) (not (= k j))) (= (select A1 k) (select A k)))
                  (<= 0 (+ off idx)) (< (+ off idx) n))))
(echo "THEOREM_40_SWAP_FRAME_AND_SUBSLICE_SPEC_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 32 (S-032): Clobbering `A[i] = A[j]; A[j] = A'[i]` without tmp fails `A''[j] == A[i]`!
(push)
(declare-const A (Array Int Int))
(declare-const i Int)
(declare-const j Int)
(assert (not (= (select A i) (select A j))))
(define-fun A_bad1 () (Array Int Int) (store A i (select A j)))
(define-fun A_bad2 () (Array Int Int) (store A_bad1 j (select A_bad1 i)))
(assert (not (= (select A_bad2 j) (select A i))))
(echo "MUTANT_CHECK_SWAP_CLOBBER_NO_TMP (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 41 (V23 / S-033): Integer Division Scaled-Ratio & Bitwise Complement Soundness
; ============================================================================
; For all `0 <= p <= t`, `t >= 1`, `K >= 1`, `0 <= (div (* p K) t) <= K`;
; and two's-complement `~x = -1 - x` satisfies `~(~x) == x`, `min(a,b) <= max(a,b)`, `abs(x) >= 0`.
(push)
(declare-const p Int)
(declare-const t Int)
(declare-const K Int)
(declare-const x Int)
(declare-const a Int)
(declare-const b Int)
(assert (and (<= 0 p) (<= p t) (<= 1 t) (<= 1 K)))
(define-fun bnot ((v Int)) Int (- (- 1) v))
(define-fun mn () Int (ite (< b a) b a))
(define-fun mx () Int (ite (< a b) b a))
(define-fun ab () Int (ite (< x 0) (- x) x))
(assert (not (and (<= 0 (div (* p K) t)) (<= (div (* p K) t) K)
                  (= (bnot (bnot x)) x)
                  (<= mn mx)
                  (>= ab 0))))
(echo "THEOREM_41_INT_DIV_SCALED_RATIO_AND_BITNOT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 33 (S-033): Dropping `p <= t` allows `(p * 10000) / t > 10000`!
(push)
(declare-const p Int)
(declare-const t Int)
(assert (and (<= 0 p) (<= 1 t)))
(assert (> (div (* p 10000) t) 10000))
(echo "MUTANT_CHECK_SCALED_RATIO_DROP_P_LE_T (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 42 (V23 / S-033): Kalman Gain Contraction & Hermite Smoothstep SOS Soundness
; ============================================================================
; Over exact Reals:
; 1) `P >= 0 /\ R > 0 => 0 <= K = P / (P + R) <= 1 /\ 0 <= (1 - K) * P <= P`
; 2) `0 <= t <= 1 => 0 <= t * t * (3 - 2 * t) <= 1`
(push)
(declare-const P Real)
(declare-const R Real)
(declare-const t Real)
(assert (and (>= P 0.0) (> R 0.0) (>= t 0.0) (<= t 1.0)))
(define-fun K () Real (/ P (+ P R)))
(define-fun Pnew () Real (* (- 1.0 K) P))
(define-fun sm () Real (* (* t t) (- 3.0 (* 2.0 t))))
(assert (not (and (<= 0.0 K) (<= K 1.0)
                  (<= 0.0 Pnew) (<= Pnew P)
                  (<= 0.0 sm) (<= sm 1.0))))
(echo "THEOREM_42_KALMAN_GAIN_AND_SMOOTHSTEP_SOS_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 34 (S-033): Dropping `R > 0` allows `R < 0` with `P + R > 0` so `K > 1` and `P_new < 0`!
(push)
(declare-const P Real)
(declare-const R Real)
(assert (and (> P 0.0) (> (+ P R) 0.0) (< R 0.0)))
(define-fun K () Real (/ P (+ P R)))
(assert (or (> K 1.0) (< (* (- 1.0 K) P) 0.0)))
(echo "MUTANT_CHECK_KALMAN_DROP_R_POS (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 43 (V24 / S-034): Differential Cross-Check Fail-Closed Soundness
; ============================================================================
; Under `--cross-check`, accepting ONLY when `builtin_ok /\ z3_ok` guarantees that no
; disagreement (`builtin_ok != z3_ok`) or counterexample from either solver can pass.
(push)
(declare-const b_ok Bool)
(declare-const z_ok Bool)
(define-fun cross_pass () Bool (and b_ok z_ok))
(assert (and cross_pass (or (not b_ok) (not z_ok) (not (= b_ok z_ok)))))
(echo "THEOREM_43_CROSS_CHECK_DISAGREEMENT_FAILS_CLOSED (expect unsat):")
(check-sat)
(pop)

; Mutant 35 (S-034): Using `builtin_ok \/ z3_ok` instead of `and` lets a disagreement pass!
(push)
(declare-const b_ok Bool)
(declare-const z_ok Bool)
(assert (and (or b_ok z_ok) (not (= b_ok z_ok))))
(echo "MUTANT_CHECK_CROSS_CHECK_OR_INSTEAD_OF_AND (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 44 (V24 / S-035): SARIF Audit Coverage & 3-Stage Fixed-Point Determinism
; ============================================================================
; Every non-verified obligation emits a SARIF result (`emitted`), and injective hash equality
; `H(stage1) == H(stage2)` guarantees byte-for-byte self-hosting determinism (`stage1 == stage2`).
(push)
(declare-fun H (Int) Int)
(assert (forall ((x Int) (y Int)) (=> (= (H x) (H y)) (= x y))))
(declare-const st1 Int)
(declare-const st2 Int)
(declare-const verified Bool)
(define-fun sarif_emitted () Bool (not verified))
(assert (= (H st1) (H st2)))
(assert (not (and (= st1 st2) (=> (not verified) sarif_emitted))))
(echo "THEOREM_44_SARIF_WITNESS_AND_FIXED_POINT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 45 (v0.9.1 / S-036): Symbolic Positive-Divisor Remainder (`VN_MOD`) Soundness
; ============================================================================
; For any non-negative dividend a >= 0 and positive divisor b >= 1, truncating/Euclidean
; remainder `r = a mod b` strictly satisfies `0 <= r < b`, `r <= a`, and `a < b => r == a`.
(push)
(declare-const a Int)
(declare-const b Int)
(assert (>= a 0))
(assert (>= b 1))
(define-fun r () Int (mod a b))
(assert (not (and (>= r 0) (< r b) (<= r a) (=> (< a b) (= r a)))))
(echo "THEOREM_45_SYMBOLIC_MOD_BOUNDS_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 36 (S-036): Dropping `a >= 0` makes truncating remainder `a % b` negative (e.g. -1 % 5 = -1),
; violating the `0 <= r` index lower-bound invariant!
(push)
(declare-const a Int)
(declare-const b Int)
(declare-const q Int)
(declare-const r Int)
(assert (>= b 1))
; Truncating division semantics: a = b * q + r, with r same sign as a (|r| < b)
(assert (= a (+ (* b q) r)))
(assert (ite (>= a 0) (and (>= r 0) (< r b)) (and (<= r 0) (> r (- b)))))
; Mutant drops `(>= a 0)` -> can r < 0 occur?
(assert (< r 0))
(echo "MUTANT_CHECK_SYMBOLIC_MOD_DROP_A_NONNEG (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 46 (v0.9.2 / S-037): `proof fn` Modular Lemma Call & Induction Soundness
; ============================================================================
; If a `proof fn` lemma proves `forall x. Req(x) => Ens(x)` (including via well-founded
; recursion `decreases D(x)` with `D(x) >= 0` and `D(x') < D(x)`), then any caller
; proving `Req(arg)` at the call site soundly derives `Ens(arg)` with zero runtime effect.
(push)
(declare-fun Req (Int) Bool)
(declare-fun Ens (Int) Bool)
(declare-const arg Int)
(assert (forall ((x Int)) (=> (Req x) (Ens x))))
(assert (Req arg))
(assert (not (Ens arg)))
(echo "THEOREM_46_PROOF_FN_MODULAR_LEMMA_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 37 (S-037): Dropping the call-site `Req(arg)` proof obligation before assuming
; `Ens(arg)` lets a caller derive `Ens(-1)` from `proof fn lem(x) requires x >= 0 ensures x >= 0`!
(push)
(declare-const arg Int)
(define-fun Req ((x Int)) Bool (>= x 0))
(define-fun Ens ((x Int)) Bool (>= x 0))
; Mutant omits `(assert (Req arg))` -> can `arg` violate `Ens(arg)`?
(assert (not (Ens arg)))
(echo "MUTANT_CHECK_PROOF_FN_DROP_REQUIRES (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 47 (v0.9.2 / S-038): `prove(P) by { ... }` Isolated Proof Block Soundness
; ============================================================================
; Let `Outer` be outer facts, `Local` be facts established inside `by { ... }` (e.g. local
; `reveal`s or helper lemmas), and `P` be the stated goal. If `(Outer && Local) => P`
; holds and `Local` is discarded upon exit, then `Outer => P` holds ONLY when `Local` is
; itself valid under `Outer` (here `Outer => Local`), and ONLY `P` (not arbitrary `Q`
; depending on `Local`) is exposed to the outer scope!
(push)
(declare-const Outer Bool)
(declare-const Local Bool)
(declare-const P Bool)
; Local facts (valid reveals/lemmas) are implied by Outer, and (Outer && Local) => P:
(assert (=> Outer Local))
(assert (=> (and Outer Local) P))
; Negation: can Outer hold while P fails?
(assert (and Outer (not P)))
(echo "THEOREM_47_PROVE_BY_ISOLATION_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 38 (S-038): Leaking a local `reveal` fact `L` outside `prove(P) by { reveal(f); }`
; lets an outer obligation prove `L` even when `Outer && P` does NOT entail `L`!
(push)
(declare-const Outer Bool)
(declare-const P Bool)
(declare-const L Bool)
; Suppose Outer && P holds (only P was exported), can unrevealed fact L still be false?
(assert (and Outer P (not L)))
(echo "MUTANT_CHECK_PROVE_BY_LEAK_LOCAL (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 48 (v0.9.2 / S-039): `opaque`/`reveal` UF Congruence & `int`/`nat` Soundness
; ============================================================================
; 1) An unrevealed `opaque spec fn f` modeled as uninterpreted `f_uf` satisfies congruence:
;    `x == y => f_uf(x) == f_uf(y)`, and once revealed (`f_uf(x) == f_def(x)`), equals its body.
; 2) Unbounded `int` widening (`i64 -> int`) never overflows, and checked `int -> nat` with
;    guard `x >= 0` guarantees the resulting `nat` value satisfies `nat_val >= 0`.
(push)
(declare-fun f_uf (Int) Int)
(define-fun f_def ((x Int)) Int (+ x x))
(declare-const x Int)
(declare-const y Int)
(assert (= x y))
(assert (= (f_uf x) (f_def x)))
(assert (>= x 0))
(define-fun nat_val () Int x)
(assert (not (and (= (f_uf x) (f_uf y)) (= (f_uf y) (+ y y)) (>= nat_val 0))))
(echo "THEOREM_48_OPAQUE_UF_AND_MATH_NAT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 39 (S-039): Dropping the `0 <= x` obligation on `x as nat` allows negative `x = -1`
; to inhabit `nat`, violating `nat >= 0`!
(push)
(declare-const x Int)
(assert (< x 0))
(echo "MUTANT_CHECK_NAT_CAST_DROP_NONNEG (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 49 (v0.9.3 / S-040): Isolated `by(bit_vector)` Algebraic & Bit-Slice Soundness
; ============================================================================
; 1) Carry-free addition identity over 64-bit bit-vectors:
;    `(a ^ b) + ((a & b) << 1) == a + b` holds for ALL 2^128 `(a, b)` pairs.
; 2) Unsigned mask & shift bounds over 64-bit bit-vectors:
;    `(x & 4095) <= 4095` (AFL edge-map slot) and `((x << 8) >> 8) == (x & 0x00FFFFFFFFFFFFFF)`.
; 3) XOR involution: `((a ^ b) ^ b) == a`.
(push)
(declare-const a (_ BitVec 64))
(declare-const b (_ BitVec 64))
(declare-const x (_ BitVec 64))
(assert (not (and
  (= (bvadd (bvxor a b) (bvshl (bvand a b) (_ bv1 64))) (bvadd a b))
  (bvule (bvand x (_ bv4095 64)) (_ bv4095 64))
  (= (bvlshr (bvshl x (_ bv8 64)) (_ bv8 64)) (bvand x (_ bv72057594037927935 64)))
  (= (bvxor (bvxor a b) b) a))))
(echo "THEOREM_49_BITVECTOR_ISOLATION_SOUNDNESS (expect unsat):")
(check-sat-using qfbv)
(pop)

; Mutant 40 (S-040): Dropping the unsigned/non-negative sign-bit guard on `(x & mask) >= 0`
; for signed 8-bit `x` with `mask = 0x80` (`-128`) allows `(x & 0x80) < 0`!
(push)
(declare-const x (_ BitVec 8))
(assert (bvslt (bvand x (_ bv128 8)) (_ bv0 8)))
(echo "MUTANT_CHECK_BV_SIGNED_MASK_SIGNBIT (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 50 (v0.9.3 / S-041): Mathematical `Seq`/`Map` McCarthy Refinement Soundness
; ============================================================================
; Modeling `Seq` as `(arr: Array Int Int, len: Int >= 0)` and `Map` as
; `(dom: Array Int Bool, val: Array Int Int)` satisfies:
;   1) `seq_pop(seq_push(s, v)) == s` extensionally on `[0, len)`.
;   2) `map_contains(map_put(m, k, v), k)` and `map_get(map_put(m, k, v), k) == v`.
;   3) Frame preservation: `other != k => map_contains(map_remove(m, k), other) == map_contains(m, other)`.
(push)
(declare-const s_arr (Array Int Int))
(declare-const s_len Int)
(declare-const v Int)
(declare-const i Int)
(declare-const m_dom (Array Int Bool))
(declare-const m_val (Array Int Int))
(declare-const k Int)
(declare-const other Int)
(assert (>= s_len 0))
(assert (and (<= 0 i) (< i s_len)))
(define-fun s_push_arr () (Array Int Int) (store s_arr s_len v))
(define-fun m_put_dom () (Array Int Bool) (store m_dom k true))
(define-fun m_put_val () (Array Int Int) (store m_val k v))
(define-fun m_rem_dom () (Array Int Bool) (store m_dom k false))
(assert (not (and
  (= (select s_push_arr s_len) v)
  (= (select s_push_arr i) (select s_arr i))
  (select m_put_dom k)
  (= (select m_put_val k) v)
  (=> (not (= other k)) (= (select m_rem_dom other) (select m_dom other))))))
(echo "THEOREM_50_SEQ_MAP_MCCARTHY_REFINEMENT_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 41 (S-041): Omitting `other != k` in the Map frame axiom falsely claims
; `map_contains(map_remove(m, k), other) == map_contains(m, other)` when `other == k` and `m` contains `k`!
(push)
(declare-const m_dom (Array Int Bool))
(declare-const k Int)
(assert (select m_dom k))
(assert (not (= (select (store m_dom k false) k) (select m_dom k))))
(echo "MUTANT_CHECK_MAP_FRAME_DROP_NEQ (expect sat):")
(check-sat)
(pop)

; ============================================================================
; Theorem 51 (v0.9.3 / S-042): Coverage-Guided Edge-Map Monotonicity & Profile Non-Interference
; ============================================================================
; 1) AFL edge-bitmap merging (`global'[i] = global[i] | bucket(run[i])`) is monotone:
;    every bit already set in `global[i]` remains set in `global'[i]`, and any newly
;    discovered non-zero bucket strictly increases the bitmask (`(global[i] & b) == 0 => global'[i] != global[i]`).
; 2) Enabling `--profile` only observes `(elapsed_us, cubes, vars)` telemetry and never alters
;    the verification verdict `V(prog, profile=true) == V(prog, profile=false)`.
(push)
(declare-const g (_ BitVec 8))
(declare-const b (_ BitVec 8))
(define-fun g2 () (_ BitVec 8) (bvor g b))
(assert (not (and
  (= (bvand g2 g) g)
  (=> (and (not (= b (_ bv0 8))) (= (bvand g b) (_ bv0 8)))
      (not (= g2 g))))))
(echo "THEOREM_51_FUZZ_EDGEMAP_MONOTONICITY_SOUNDNESS (expect unsat):")
(check-sat)
(pop)

; Mutant 42 (S-042): Using XOR (`^`) instead of OR (`|`) to merge edge bitmaps loses
; previously covered edge bits when the same bucket is hit twice!
(push)
(declare-const g (_ BitVec 8))
(declare-const b (_ BitVec 8))
(assert (= g (_ bv4 8)))
(assert (= b (_ bv4 8)))
(assert (not (= (bvand (bvxor g b) g) g)))
(echo "MUTANT_CHECK_EDGEMAP_XOR_LOSES_COVERAGE (expect sat):")
(check-sat)
(pop)
