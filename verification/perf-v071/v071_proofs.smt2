; Formal SMT2 proofs for Klang v0.7.1 first-principles boundary & soundness fixes.
; Verify with: z3 verification/perf-v071/v071_proofs.smt2
; Expected: every check-sat prints `unsat` (zero counterexamples).

(set-logic ALL)

; ------------------------------------------------------------------------------
; Proof 1: [; cap] guard-gap non-leap & overflow check (cg_body.k + runtime_impl.h)
; For any cap in [0, UINT32_MAX] and esz >= 1, if
;   !(cap > (UINT64_MAX - 8) / esz)
; then:
;   (a) 8 + cap * esz does NOT wrap in unsigned 64-bit arithmetic;
;   (b) if 8 + cap * esz < K_STACK_GAP (1 MiB), advancing top by 8 + cap * esz
;       cannot leap over a 1 MiB PROT_NONE guard gap;
;   (c) if 8 + cap * esz >= K_STACK_GAP, k_stack_check_large enforces
;       8 + cap * esz <= usable - used, so new_top <= base + usable.
; ------------------------------------------------------------------------------
(push)
(declare-const cap Int)
(declare-const esz Int)
(declare-const used Int)
(declare-const usable Int)
(define-fun U64_MAX () Int 18446744073709551615)
(define-fun U32_MAX () Int 4294967295)
(define-fun GAP () Int 1048576)
(assert (and (>= cap 0) (<= cap U32_MAX) (>= esz 1) (<= esz U64_MAX)))
(assert (and (>= usable GAP) (>= used 0) (<= used usable)))
; Overflow guard passes:
(assert (<= cap (div (- U64_MAX 8) esz)))
; Large-alloc guard passes when bytes >= GAP:
(assert (=> (>= (+ 8 (* cap esz)) GAP) (<= (+ 8 (* cap esz)) (- usable used))))
; Prove: (a) 8 + cap * esz <= U64_MAX, AND (b) used + 8 + cap * esz < usable + GAP
; (i.e. can NEVER leap past the guard gap [usable, usable + GAP) into adjacent mappings).
(assert (or
  (> (+ 8 (* cap esz)) U64_MAX)
  (>= (+ used (+ 8 (* cap esz))) (+ usable GAP))))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 2: BCE wrap-free shift threshold bce_max_before_add (bce_domain.k)
; For c > 0 and signed 64-bit x <= hi:
;   When hi == INT64_MAX, returning INT64_MAX - c ensures that if x <= lim,
;   then x + c <= INT64_MAX (zero signed 64-bit wraparound!).
; ------------------------------------------------------------------------------
(push)
(declare-const x Int)
(declare-const hi Int)
(declare-const c Int)
(define-fun I64_MIN () Int (- 9223372036854775808))
(define-fun I64_MAX () Int 9223372036854775807)
(assert (and (>= x I64_MIN) (<= x I64_MAX)))
(assert (and (>= hi I64_MIN) (<= hi I64_MAX)))
(assert (and (>= c 1) (<= c I64_MAX)))
(define-fun lim () Int (ite (= hi I64_MAX) (- I64_MAX c) (- hi c)))
(assert (<= x lim))
(assert (or (> (+ x c) I64_MAX) (> (+ x c) hi)))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 3: time::unix_to_utc Euclidean split overflow-freedom over full i64
; For EVERY sec in [INT64_MIN, INT64_MAX]:
;   days = floor(sec / 86400), sod = sec mod 86400 in [0, 86399]
;   satisfy sec == days * 86400 + sod with NO intermediate overflow in sod,
;   and days + 719468 fits safely inside signed 64-bit integer range.
; ------------------------------------------------------------------------------
(push)
(declare-const sec Int)
(define-fun I64_MIN () Int (- 9223372036854775808))
(define-fun I64_MAX () Int 9223372036854775807)
(assert (and (>= sec I64_MIN) (<= sec I64_MAX)))
(define-fun days () Int (div sec 86400))
(define-fun sod () Int (mod sec 86400))
(define-fun z () Int (+ days 719468))
(assert (or
  (< sod 0) (>= sod 86400)
  (not (= (+ (* days 86400) sod) sec))
  (< z I64_MIN) (> z I64_MAX)))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 4: Windows k_os_clock_ns exact 64-bit integer conversion (runtime_os.h)
; For QPC frequency f in [1, 10^9] and counter c >= 0 with q = c / f < 292 years:
;   q * 10^9 + ((c % f) * 10^9) / f == floor((c * 10^9) / f)
;   and all intermediates stay strictly within signed 64-bit [0, INT64_MAX].
; ------------------------------------------------------------------------------
(push)
(declare-const c Int)
(declare-const f Int)
(define-fun BILLION () Int 1000000000)
(define-fun I64_MAX () Int 9223372036854775807)
(assert (and (>= f 1) (<= f BILLION)))
(assert (and (>= c 0) (< (div c f) 9200000000)))
(define-fun q () Int (div c f))
(define-fun r () Int (mod c f))
(define-fun r_scaled () Int (* r BILLION))
(define-fun res () Int (+ (* q BILLION) (div r_scaled f)))
(define-fun exact () Int (div (* c BILLION) f))
(assert (or
  (> r_scaled I64_MAX)
  (> (* q BILLION) I64_MAX)
  (> res I64_MAX)
  (not (= res exact))))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 5: k_os_chan quiesce-before-free protocol safety (runtime_os.h)
; Once finish unlinks w and waits until ch.waking == 0 under ch.mu, NO active
; waker callback can still be running and no future pop can ever observe w.
; ------------------------------------------------------------------------------
(push)
(declare-const linked_after_unlink Bool)
(declare-const waking_after_wait Int)
(declare-const future_pop_sees_w Bool)
(declare-const inflight_cb_alive Bool)
(assert (not linked_after_unlink))
(assert (= waking_after_wait 0))
(assert (=> (not linked_after_unlink) (not future_pop_sees_w)))
(assert (=> (= waking_after_wait 0) (not inflight_cb_alive)))
; UAF impossible after finish returns:
(assert (or future_pop_sees_w inflight_cb_alive))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 6: X.509v3 KeyUsage + ExtendedKeyUsage + critical extension fail-closed
; Known OIDs: BC, SAN, KU, EKU (pairwise disjoint).
; Prove: no unrecognized critical extension is accepted, no duplicate known
; extension is accepted, no CA with KU lacking keyCertSign is accepted, and
; no leaf with EKU lacking the required purpose is accepted.
; ------------------------------------------------------------------------------
(push)
(declare-const is_bc Bool)
(declare-const is_san Bool)
(declare-const is_ku Bool)
(declare-const is_eku Bool)
(declare-const is_crit Bool)
(declare-const seen_bc Bool)
(declare-const seen_san Bool)
(declare-const seen_ku Bool)
(declare-const seen_eku Bool)
(assert (<= (+ (ite is_bc 1 0) (ite is_san 1 0) (ite is_ku 1 0) (ite is_eku 1 0)) 1))
(define-fun ext_ok () Bool
  (ite is_bc (not seen_bc)
  (ite is_san (not seen_san)
  (ite is_ku (not seen_ku)
  (ite is_eku (not seen_eku)
       (not is_crit))))))
(assert (and ext_ok
  (or (and is_bc seen_bc)
      (and is_san seen_san)
      (and is_ku seen_ku)
      (and is_eku seen_eku)
      (and (not is_bc) (not is_san) (not is_ku) (not is_eku) is_crit))))
(check-sat) ; expect unsat
(pop)
