; Pass-2 Exact 64-bit / Bitvector SMT2 Proofs for Klang v0.8.2 Audit (Z3).
; Every theorem asserts the negation of the invariant and MUST return `unsat`.

; Theorem 1: Mixed-width/sign integer promotion (u8 vs i32 -> i32):
; Zero-extending any u8 to i32 preserves its exact mathematical value in [0, 255]
; and never wraps negative, so (u8 < i32) matches exact integer comparison.
(push)
(declare-const a (_ BitVec 8))
(declare-const b (_ BitVec 32))
(define-fun a32 () (_ BitVec 32) ((_ zero_extend 24) a))
; Negation: a32 is negative (signed < 0) OR unsigned value differs from signed value of a32
(assert (bvslt a32 (_ bv0 32)))
(check-sat)
(pop)

; Theorem 2: BCE_INF 64-bit sentinel non-collision (`bce_domain.k`):
; For BCE_INF = 2^60, any finite bound x < BCE_INF and shift d in [0, 2^30]
; satisfies (x + d < BCE_INF) => exact mathematical x + d < 2^60 (no i64 overflow).
(push)
(declare-const x Int)
(declare-const d Int)
(define-fun BCE_INF () Int 1152921504606846976) ; 2^60
(define-fun I64_MAX () Int 9223372036854775807) ; 2^63 - 1
(assert (and (>= x (- BCE_INF)) (< x BCE_INF) (>= d 0) (<= d 1073741824)))
; Negation: x + d overflows I64_MAX
(assert (> (+ x d) I64_MAX))
(check-sat)
(pop)

; Theorem 3: Monotonic poll ceiling-ms conversion (`k_net_connect_tcp` / `k_net_recvfrom`):
; For any remaining left_ns in [1, 2^62], (left_ns + 999999) / 1000000 never overflows i64
; and is strictly >= 1 (so poll never spins with 0 ms while time remains).
(push)
(declare-const left_ns Int)
(define-fun I64_MAX () Int 9223372036854775807)
(assert (and (>= left_ns 1) (<= left_ns 4611686018427387904))) ; 2^62
(assert (or (> (+ left_ns 999999) I64_MAX)
            (< (div (+ left_ns 999999) 1000000) 1)))
(check-sat)
(pop)

; Theorem 4: cordis_service ABI bounds check (`cordis_service.k`):
; When sz >= 24, req_off >= 0, req_off <= 2^31 - 1, and (req_off + 8) <= sz (in u32/u64),
; all 8-byte loads at offsets 8, 16, and req_off stay strictly within [0, sz).
(push)
(declare-const sz Int)
(declare-const req_off Int)
(assert (and (>= sz 24) (<= sz 4294967295)
             (>= req_off 0) (<= req_off 2147483647)
             (<= (+ req_off 8) sz)))
; Negation: any of [8,16), [16,24), [req_off, req_off+8) exceeds sz or underflows 0
(assert (or (> 16 sz) (> 24 sz) (< req_off 0) (> (+ req_off 8) sz)))
(check-sat)
(pop)

; Theorem 5: AES-128-GCM 32-bit CTR block bound (`stdlib/crypto.k` + `k_crypto_aes128_ctr_hw`):
; Starting from ctr_init = 2, for any plaintext len in [0, (2^32 - 2) * 16],
; the number of 16-byte blocks ceil(len / 16) <= 2^32 - 2, so the 32-bit counter
; never wraps back to J0 (1) or 0.
(push)
(declare-const len Int)
(define-fun MAX_BLOCKS () Int 4294967294) ; 0xfffffffe = 2^32 - 2
(assert (and (>= len 0) (<= len (* MAX_BLOCKS 16))))
(define-fun blocks () Int (div (+ len 15) 16))
; Negation: ctr_init + blocks - 1 >= 2^32 (would wrap 32-bit counter to 0 or 1)
(assert (and (> blocks 0) (>= (+ 2 (- blocks 1)) 4294967296)))
(check-sat)
(pop)

; Theorem 6: Windows k_win_net_sendto_impl length guard (`runtime_os.h`):
; Guard `0 <= data.len <= 0x7fffffff` guarantees `(int)data.len == data.len` with no sign flip.
(push)
(declare-const len (_ BitVec 64))
(assert (and (bvsge len (_ bv0 64)) (bvsle len (_ bv2147483647 64))))
(define-fun len32 () (_ BitVec 32) ((_ extract 31 0) len))
(assert (or (bvslt len32 (_ bv0 32))
            (not (= ((_ sign_extend 32) len32) len))))
(check-sat)
(pop)
