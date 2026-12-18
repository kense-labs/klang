; Enterprise GA M5 (Wave 16) Formal Verification Proofs (Z3 SMT2)
; Covers:
;   T1-T3: stdlib/crypto/x509.k (RFC 5280 UTCTime pivot, validity window, RFC 6125 wildcard safety)
;   T4:    stdlib/jwt.k         (RFC 7518 DER-to-raw64 ECDSA padding & bounds safety)
;   T5-T8: stdlib/resilience.k  (overflow-free exponential backoff, jitter bounds, CB probe cap, RetryBudget)
; Every theorem is proved by asserting the negation of the safety property and checking `unsat`.

; ============================================================================
; T1: X.509 RFC 5280 UTCTime 2-digit year pivot maps [0,99] into [1950,2049]
; ============================================================================
(push)
(declare-const yy Int)
(assert (and (<= 0 yy) (<= yy 99)))
(define-fun year () Int (ite (>= yy 50) (+ 1900 yy) (+ 2000 yy)))
(assert (not (and (>= year 1950) (<= year 2049))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T2: X.509 validity window soundness (not_before <= not_after)
; ============================================================================
(push)
(declare-const nb Int)
(declare-const na Int)
(declare-const now Int)
(assert (<= nb na))
(define-fun valid () Bool (and (>= now nb) (<= now na)))
(assert (not (and
  (=> valid (and (<= nb now) (<= now na)))
  (=> (or (< now nb) (> now na)) (not valid)))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T3: RFC 6125 wildcard suffix requires inner dot (at least 2 non-empty labels, suf_len >= 4)
; ============================================================================
(push)
(declare-const suf_len Int)
(declare-const dot_pos Int)
(assert (> dot_pos 1))
(assert (< (+ dot_pos 1) suf_len))
(assert (not (>= suf_len 4)))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T4: JWT DER-to-raw64 ECDSA slice copy stays strictly within [0, 63]
; ============================================================================
(push)
(declare-const part Int)
(declare-const src_len Int)
(declare-const i Int)
(assert (or (= part 0) (= part 1)))
(assert (and (<= 0 src_len) (<= src_len 32)))
(assert (and (<= 0 i) (< i src_len)))
(define-fun pad_len () Int (- 32 src_len))
(define-fun idx () Int (+ (* part 32) pad_len i))
(assert (not (and (<= 0 pad_len) (<= pad_len 32) (<= 0 idx) (< idx 64))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T5: Backoff doubling step never overflows i64 and stays monotonically in [cap, max_ms]
; ============================================================================
(push)
(declare-const cap Int)
(declare-const max_ms Int)
(define-fun I64_MAX () Int 9223372036854775807)
(assert (and (<= 1 cap) (<= cap max_ms) (<= max_ms I64_MAX)))
(define-fun half () Int (div max_ms 2))
(define-fun next_cap () Int (ite (> cap half) max_ms (* cap 2)))
(assert (not (and
  (<= cap next_cap)
  (<= next_cap max_ms)
  (=> (<= cap half) (<= (* cap 2) I64_MAX)))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T6: Backoff full jitter is always bounded in [0, cap] <= max_ms
; ============================================================================
(push)
(declare-const cap Int)
(declare-const max_ms Int)
(declare-const z Int)
(assert (and (<= 0 cap) (<= cap max_ms)))
(assert (>= z 0))
(define-fun delay () Int (mod z (+ cap 1)))
(assert (not (and (<= 0 delay) (<= delay cap) (<= delay max_ms))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T7: CircuitBreaker half-open probe admission never exceeds half_open_max
; ============================================================================
(push)
(declare-const half_open_max Int)
(declare-const in_flight Int)
(assert (>= half_open_max 1))
(assert (and (<= 0 in_flight) (< in_flight half_open_max)))
(assert (not (and (<= (+ in_flight 1) half_open_max) (>= (+ in_flight 1) 1))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T8: RetryBudget deposit & withdraw strictly preserve 0 <= tokens <= max_tokens
; ============================================================================
(push)
(declare-const max_tokens Int)
(declare-const deposit Int)
(declare-const withdraw Int)
(declare-const tokens Int)
(assert (>= max_tokens 1))
(assert (>= deposit 1))
(assert (>= withdraw 1))
(assert (and (<= 0 tokens) (<= tokens max_tokens)))
(define-fun rem () Int (- max_tokens tokens))
(define-fun after_dep () Int (+ tokens (ite (> deposit rem) rem deposit)))
(define-fun can_w () Bool (>= tokens withdraw))
(define-fun after_w () Int (ite can_w (- tokens withdraw) tokens))
(assert (not (and
  (<= 0 after_dep) (<= after_dep max_tokens)
  (<= 0 after_w) (<= after_w max_tokens))))
(check-sat) ; expected: unsat
(pop)
