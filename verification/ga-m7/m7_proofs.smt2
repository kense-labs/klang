; Enterprise GA M7 (Wave 18) Formal Verification Proofs (Z3 SMT2)
; Covers sticky-error monotonicity and fluent UFCS builder safety across:
;   T1-T2: stdlib/http/cors.k          (sticky has_err monotonicity & policy_validate rejection)
;   T3-T4: stdlib/encoding/multipart.k (sticky has_err monotonicity & finish-only-when-clean)
;   T5:    stdlib/cache.k              (fluent set preserves TtlCache quota invariants)
;   T6:    stdlib/resilience.k         (fluent RetryBudget deposit/try_retry conservation)

; ============================================================================
; T1: CorsPolicy sticky error monotonicity: once has_err is true, no fluent setter clears it
; ============================================================================
(push)
(declare-const err_before Bool)
(declare-const step_ok Bool)
(define-fun err_after () Bool (or err_before (not step_ok)))
(assert err_before)
(assert (not err_after))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T2: CorsPolicy policy_validate rejects any policy with has_err == true
; ============================================================================
(push)
(declare-const has_err Bool)
(declare-const allow_any Bool)
(declare-const allow_creds Bool)
(declare-const max_age Int)
(define-fun valid () Bool
  (and (not has_err) (not (and allow_any allow_creds)) (>= max_age 0)))
(assert has_err)
(assert valid)
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T3: multipart::Writer sticky error monotonicity across field/file/finish
; ============================================================================
(push)
(declare-const err_before Bool)
(declare-const write_ok Bool)
(define-fun err_after () Bool (or err_before (not write_ok)))
(define-fun ok_after () Bool (not err_after))
(assert err_before)
(assert ok_after)
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T4: multipart::Writer finish() never marks a failed builder as finished
; ============================================================================
(push)
(declare-const has_err Bool)
(declare-const fin_before Bool)
(assert (not fin_before))
(define-fun fin_after () Bool (ite (not has_err) true fin_before))
(assert has_err)
(assert fin_after)
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T5: TtlCache fluent set() never breaks active <= max_entries or bytes <= max_bytes
; ============================================================================
(push)
(declare-const max_e Int)
(declare-const max_b Int)
(declare-const active Int)
(declare-const bytes Int)
(declare-const need Int)
(declare-const accepted Bool)
(assert (>= max_e 1))
(assert (>= max_b 1))
(assert (and (<= 0 active) (<= active max_e)))
(assert (and (<= 0 bytes) (<= bytes max_b)))
(assert (=> accepted (and (< active max_e) (<= (+ bytes need) max_b) (>= need 1))))
(define-fun active_next () Int (ite accepted (+ active 1) active))
(define-fun bytes_next () Int (ite accepted (+ bytes need) bytes))
(assert (not (and (<= active_next max_e) (<= bytes_next max_b))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T6: RetryBudget fluent deposit() & try_retry() strictly preserve [0, max_tokens]
; ============================================================================
(push)
(declare-const max_t Int)
(declare-const dep Int)
(declare-const wd Int)
(declare-const tok Int)
(assert (>= max_t 1))
(assert (>= dep 1))
(assert (>= wd 1))
(assert (and (<= 0 tok) (<= tok max_t)))
(define-fun tok_dep () Int (+ tok (ite (> dep (- max_t tok)) (- max_t tok) dep)))
(define-fun tok_wd () Int (ite (>= tok_dep wd) (- tok_dep wd) tok_dep))
(assert (not (and (<= 0 tok_dep) (<= tok_dep max_t) (<= 0 tok_wd) (<= tok_wd max_t))))
(check-sat) ; expected: unsat
(pop)
