; Exact Z3 NIA formal proof that the portable 32-bit split implementation of
; k_mul_wide_u64 (src/runtime/runtime_ext.h) equals the exact 128-bit product
; a * b for ALL u64 inputs a, b in [0, 2^64 - 1], with no 64-bit intermediate overflow.
(set-logic QF_NIA)

(declare-const a Int)
(declare-const b Int)
(declare-const a0 Int)
(declare-const a1 Int)
(declare-const b0 Int)
(declare-const b1 Int)
(declare-const p00 Int)
(declare-const p01 Int)
(declare-const p10 Int)
(declare-const p11 Int)
(declare-const mid Int)
(declare-const lo Int)
(declare-const hi Int)

(define-fun B32 () Int 4294967296)
(define-fun B64 () Int 18446744073709551616)

(assert (and (<= 0 a0) (< a0 B32) (<= 0 a1) (< a1 B32)))
(assert (and (<= 0 b0) (< b0 B32) (<= 0 b1) (< b1 B32)))
(assert (= a (+ a0 (* a1 B32))))
(assert (= b (+ b0 (* b1 B32))))

(assert (= p00 (* a0 b0)))
(assert (= p01 (* a0 b1)))
(assert (= p10 (* a1 b0)))
(assert (= p11 (* a1 b1)))
(assert (= mid (+ (div p00 B32) (mod p01 B32) (mod p10 B32))))
(assert (= lo (+ (mod p00 B32) (* (mod mid B32) B32))))
(assert (= hi (+ p11 (div p01 B32) (div p10 B32) (div mid B32))))

; Proof 1: No 64-bit unsigned overflow in mid, lo, or hi
(push)
(assert (or (>= mid B64) (>= lo B64) (>= hi B64) (< lo 0) (< hi 0)))
(check-sat) ; expected: unsat
(pop)

; Proof 2: Exact 128-bit product identity lo + hi * 2^64 == a * b for ALL (a, b)
(push)
(assert (not (= (+ lo (* hi B64)) (* a b))))
(check-sat) ; expected: unsat
(pop)

; Cover check: maximal inputs a = b = 2^64 - 1 produce lo = 1, hi = 2^64 - 2
(push)
(assert (= a (- B64 1)))
(assert (= b (- B64 1)))
(assert (and (= lo 1) (= hi (- B64 2))))
(check-sat) ; expected: sat
(pop)
