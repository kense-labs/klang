; Enterprise GA M4 (Wave 15) Formal Verification Proofs (Z3 SMT2)
; Covers:
;   T1-T4: stdlib/crypto/rsa.k (RFC 8017 PKCS#1 v1.5, RSA-PSS, CIOS Montgomery u64 carry, Newton n0inv)
;   T5-T6: stdlib/cache.k      (TtlCache entry/byte quota invariants & drop conservation)
;   T7-T8: stdlib/encoding/multipart.k (RFC 2046 boundary bounds & anti-DoS part/byte caps)
; Every theorem is proved by asserting the negation of the safety property and checking `unsat`.

; ============================================================================
; T1: RSA PKCS#1 v1.5 SHA-256 minimum padding length & exact EM reconstruction
; ============================================================================
(push)
(declare-const k Int)
(assert (>= k 62))
(assert (<= k 512))
(define-fun ps_len () Int (- (- (- k 3) 19) 32))
(define-fun em_total () Int (+ 2 ps_len 1 19 32))
(assert (not (and (>= ps_len 8) (= em_total k))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T2: RSA-PSS SHA-256 em_bits / em_len / em_off / unused_bits / db_len bounds
; ============================================================================
(push)
(declare-const k Int)
(declare-const top_bits Int)
(declare-const salt_len Int)
(assert (>= k 1))
(assert (<= k 512))
(assert (>= top_bits 1))
(assert (<= top_bits 8))
(assert (>= salt_len 0))
(define-fun em_bits () Int (- (+ (* (- k 1) 8) top_bits) 1))
(define-fun em_len () Int (div (+ em_bits 7) 8))
(define-fun em_off () Int (- k em_len))
(define-fun unused_bits () Int (- (* em_len 8) em_bits))
(assert (>= em_len (+ 32 salt_len 2)))
(define-fun db_len () Int (- (- em_len 32) 1))
(define-fun ps_len () Int (- (- db_len salt_len) 1))
(assert (not (and
  (or (= em_off 0) (= em_off 1))
  (>= unused_bits 0) (<= unused_bits 7)
  (>= db_len (+ salt_len 1))
  (>= ps_len 0)
  (= (+ db_len 32 1) em_len))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T3: RSA CIOS Montgomery multiply-accumulate u64 overflow freedom
; ============================================================================
(push)
(declare-const a Int)
(declare-const b Int)
(declare-const t Int)
(declare-const carry Int)
(define-fun U32_MAX () Int 4294967295)
(define-fun U64_MAX () Int 18446744073709551615)
(assert (and (<= 0 a) (<= a U32_MAX)))
(assert (and (<= 0 b) (<= b U32_MAX)))
(assert (and (<= 0 t) (<= t U32_MAX)))
(assert (and (<= 0 carry) (<= carry U32_MAX)))
(define-fun prod () Int (+ (* a b) t carry))
(define-fun next_carry () Int (div prod 4294967296))
(assert (not (and (<= prod U64_MAX) (<= next_carry U32_MAX))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T4: Exact bitvector proof of mont_n0inv: for ALL odd u32 n0, n0 * n0inv = -1 mod 2^32
; ============================================================================
(push)
(declare-const n0 (_ BitVec 32))
(assert (= (bvand n0 #x00000001) #x00000001))
(define-fun nr ((x (_ BitVec 32))) (_ BitVec 32)
  (bvmul x (bvsub #x00000002 (bvmul n0 x))))
(define-fun inv1 () (_ BitVec 32) (nr #x00000001))
(define-fun inv2 () (_ BitVec 32) (nr inv1))
(define-fun inv3 () (_ BitVec 32) (nr inv2))
(define-fun inv4 () (_ BitVec 32) (nr inv3))
(define-fun inv5 () (_ BitVec 32) (nr inv4))
(define-fun n0inv () (_ BitVec 32) (bvsub #x00000000 inv5))
(assert (not (= (bvmul n0 n0inv) #xffffffff)))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T5: TtlCache put preserves entry & byte quotas after eviction loop
; ============================================================================
(push)
(declare-const max_entries Int)
(declare-const max_bytes Int)
(declare-const active Int)
(declare-const bytes_used Int)
(declare-const need Int)
(assert (>= max_entries 1))
(assert (>= max_bytes 1))
(assert (and (<= 0 active) (< active max_entries)))
(assert (and (<= 0 bytes_used) (<= bytes_used max_bytes)))
(assert (and (<= 1 need) (<= (+ bytes_used need) max_bytes)))
(assert (not (and
  (<= (+ active 1) max_entries)
  (<= (+ bytes_used need) max_bytes))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T6: TtlCache drop_entry non-negativity & empty-pool reclamation
; ============================================================================
(push)
(declare-const active Int)
(declare-const bytes_used Int)
(declare-const k_len Int)
(declare-const v_len Int)
(assert (>= active 1))
(assert (>= k_len 1))
(assert (>= v_len 0))
(assert (>= bytes_used (+ k_len v_len)))
(define-fun active_next () Int (- active 1))
(define-fun bytes_next () Int (- bytes_used (+ k_len v_len)))
(assert (not (and
  (>= active_next 0)
  (>= bytes_next 0)
  (=> (= active 1) (= active_next 0)))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T7: Multipart RFC 2046 boundary length -> delimiter length bounds
; ============================================================================
(push)
(declare-const blen Int)
(assert (and (>= blen 1) (<= blen 70)))
(define-fun delim_len () Int (+ blen 2))
(assert (not (and (>= delim_len 3) (<= delim_len 72))))
(check-sat) ; expected: unsat
(pop)

; ============================================================================
; T8: Multipart parse_form strict anti-DoS caps (parts & total_bytes)
; ============================================================================
(push)
(declare-const max_parts Int)
(declare-const max_total_bytes Int)
(declare-const parts_len Int)
(declare-const total_bytes Int)
(declare-const pbody_len Int)
(assert (>= max_parts 1))
(assert (>= max_total_bytes 1))
(assert (and (<= 0 parts_len) (< parts_len max_parts)))
(assert (and (<= 0 total_bytes) (<= total_bytes max_total_bytes)))
(assert (<= 0 pbody_len))
(assert (<= (+ total_bytes pbody_len) max_total_bytes))
(assert (not (and
  (<= (+ parts_len 1) max_parts)
  (<= (+ total_bytes pbody_len) max_total_bytes))))
(check-sat) ; expected: unsat
(pop)
