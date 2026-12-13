; Bit-packing, non-zero sentinel, key injectivity and 12-bit carry rollover for
; verification/words-step/carry/carry.k.
; Expected Z3 output: unsat, sat, sat, sat.
(set-logic QF_BV)

(define-fun low-mask ((n (_ BitVec 64))) (_ BitVec 64)
  (ite (bvult n (_ bv8 64))
       (bvsub (bvshl (_ bv1 64) (bvmul (_ bv8 64) n)) (_ bv1 64))
       #xffffffffffffffff))

(define-fun high-mask ((n (_ BitVec 64))) (_ BitVec 64)
  (ite (bvugt n (_ bv8 64))
       (bvsub (bvshl (_ bv1 64) (bvmul (_ bv8 64) (bvsub n (_ bv8 64)))) (_ bv1 64))
       (_ bv0 64)))

(define-fun pack-b ((hi (_ BitVec 64)) (n (_ BitVec 64))) (_ BitVec 64)
  (bvor hi (bvshl n (_ bv56 64))))

(define-fun pack-key ((b (_ BitVec 64)) (n (_ BitVec 64))) (_ BitVec 64)
  (bvor (bvand b #x0000ffffffffffff) (bvshl n (_ bv48 64))))

(define-fun key-mask () (_ BitVec 64) #x000fffffffffffff)
(define-fun unit () (_ BitVec 64) #x0010000000000000)

(declare-const n1 (_ BitVec 64))
(declare-const n2 (_ BitVec 64))
(declare-const raw-a1 (_ BitVec 64))
(declare-const raw-b1 (_ BitVec 64))
(declare-const raw-a2 (_ BitVec 64))
(declare-const raw-b2 (_ BitVec 64))
(declare-const c (_ BitVec 64))
(declare-const carries (_ BitVec 64))

; Generator domain: word lengths 3..14, 12-bit inline count 0..4095,
; total occurrences <= 16,000,000 (carries <= 3906).
(assert (and (bvule (_ bv3 64) n1) (bvule n1 (_ bv14 64))))
(assert (and (bvule (_ bv3 64) n2) (bvule n2 (_ bv14 64))))
(assert (bvule c (_ bv4095 64)))
(assert (bvule carries (_ bv3906 64)))

(define-fun a1 () (_ BitVec 64) (bvand raw-a1 (low-mask n1)))
(define-fun hi1 () (_ BitVec 64) (bvand raw-b1 (high-mask n1)))
(define-fun b1 () (_ BitVec 64) (pack-b hi1 n1))
(define-fun k1 () (_ BitVec 64) (pack-key b1 n1))

(define-fun a2 () (_ BitVec 64) (bvand raw-a2 (low-mask n2)))
(define-fun hi2 () (_ BitVec 64) (bvand raw-b2 (high-mask n2)))
(define-fun b2 () (_ BitVec 64) (pack-b hi2 n2))
(define-fun k2 () (_ BitVec 64) (pack-key b2 n2))

(define-fun old () (_ BitVec 64) (bvor k1 (bvshl c (_ bv52 64))))
(define-fun carry-step () Bool (= (bvlshr old (_ bv52 64)) (_ bv4095 64)))
(define-fun next-b () (_ BitVec 64) (ite carry-step k1 (bvadd old unit)))
(define-fun next-carries () (_ BitVec 64) (ite carry-step (bvadd carries (_ bv1 64)) carries))

(define-fun total-before () (_ BitVec 64) (bvadd c (bvmul (_ bv4096 64) carries)))
(define-fun total-after () (_ BitVec 64)
  (bvadd (bvlshr next-b (_ bv52 64)) (bvmul (_ bv4096 64) next-carries)))
(define-fun weight () (_ BitVec 64)
  (bvadd (bvand (bvlshr next-b (_ bv48 64)) (_ bv15 64)) (bvand a1 (_ bv255 64))))
(define-fun expected-weight () (_ BitVec 64)
  (bvadd n1 (bvand a1 (_ bv255 64))))

; Check 1 (must be unsat): no counterexample to packing, non-zero sentinel,
; key injectivity, carry rollover, or weighted sum recovery.
(push)
(assert (or
  ; Key roundtrip and disjoint fields
  (distinct (bvand k1 #x0000ffffffffffff) hi1)
  (distinct (bvand (bvlshr k1 (_ bv48 64)) (_ bv15 64)) n1)
  (distinct (bvlshr k1 (_ bv52 64)) (_ bv0 64))
  ; Occupied slot never aliases empty sentinel 0 (initial insert, any state, after step)
  (= (bvor k1 unit) (_ bv0 64))
  (= old (_ bv0 64))
  (= next-b (_ bv0 64))
  ; Key comparison matches iff (n, a, hi) all match
  (distinct (and (= a1 a2) (= (bvand old key-mask) k2))
            (and (= n1 n2) (= a1 a2) (= hi1 hi2)))
  ; Step preserves key, keeps inline count in 0..4095, and adds exactly 1
  (distinct (bvand next-b key-mask) k1)
  (bvugt (bvlshr next-b (_ bv52 64)) (_ bv4095 64))
  (distinct total-after (bvadd total-before (_ bv1 64)))
  ; Weighted contribution matches direct multiplication
  (distinct weight expected-weight)
  (distinct (bvadd (bvmul (bvlshr next-b (_ bv52 64)) weight)
                   (bvmul next-carries (bvmul (_ bv4096 64) weight)))
            (bvmul total-after expected-weight))
))
(check-sat)
(pop)

; Cover 1 (must be sat): carry rollover at count 4095 -> 0 on max-length word
; with non-zero 14th byte leaves occupied slot non-zero.
(push)
(assert (and (= n1 (_ bv14 64))
             (distinct (bvand (bvlshr hi1 (_ bv40 64)) (_ bv255 64)) (_ bv0 64))
             carry-step
             (= (bvlshr next-b (_ bv52 64)) (_ bv0 64))
             (distinct next-b (_ bv0 64))))
(check-sat)
(pop)

; Cover 2 (must be sat): same prefix bytes with different lengths (3 vs 4) do not match.
(push)
(assert (and (= n1 (_ bv3 64)) (= n2 (_ bv4 64))
             (= a1 a2) (= hi1 hi2)
             (not (and (= a1 a2) (= (bvand old key-mask) k2)))))
(check-sat)
(pop)

; Cover 3 (must be sat): 14-byte words differing only in byte 13 do not match.
(push)
(assert (and (= n1 (_ bv14 64)) (= n2 (_ bv14 64))
             (= a1 a2)
             (= (bvand hi1 #x000000ffffffffff) (bvand hi2 #x000000ffffffffff))
             (distinct hi1 hi2)
             (not (and (= a1 a2) (= (bvand old key-mask) k2)))))
(check-sat)
(pop)
