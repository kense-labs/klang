; Bit-packing, 8-bit hit-carry rollover, stale-entry rejection, ring index
; injectivity, and 16-wide ctz eviction order proof for bench/klang/lru_log.k.
; Expected Z3 output: unsat, sat, sat, sat.
(set-logic QF_BV)

(define-fun stamp-mask () (_ BitVec 32) #x00ffffff)

(declare-const t1 (_ BitVec 32))
(declare-const t2 (_ BitVec 32))
(declare-const hi (_ BitVec 32))
(declare-const blocks (_ BitVec 32))
(declare-const evict (_ BitVec 32))
(declare-const e1 (_ BitVec 32))
(declare-const e2 (_ BitVec 32))
(declare-const m (_ BitVec 16))
(declare-const j (_ BitVec 16))

; Domain: live timestamps in 1..0xfffffe, 8-bit hit delta in 0..255,
; total hit blocks bounded for N <= 32,000,000 (blocks <= 125000).
(assert (and (bvule (_ bv1 32) t1) (bvule t1 #x00fffffe)))
(assert (and (bvule (_ bv1 32) t2) (bvule t2 #x00fffffe)))
(assert (bvult t1 t2))
(assert (bvule hi (_ bv255 32)))
(assert (bvule blocks (_ bv125000 32)))

(define-fun slot-before () (_ BitVec 32) (bvor (bvshl hi (_ bv24 32)) t1))
(define-fun carry-step () Bool (= (bvlshr slot-before (_ bv24 32)) (_ bv255 32)))
(define-fun next-hi () (_ BitVec 32) (ite carry-step (_ bv0 32) (bvadd (bvlshr slot-before (_ bv24 32)) (_ bv1 32))))
(define-fun next-blocks () (_ BitVec 32) (ite carry-step (bvadd blocks (_ bv1 32)) blocks))
(define-fun slot-after () (_ BitVec 32) (bvor (bvshl next-hi (_ bv24 32)) t2))

(define-fun total-before () (_ BitVec 32) (bvadd hi (bvmul (_ bv256 32) blocks)))
(define-fun total-after () (_ BitVec 32) (bvadd (bvlshr slot-after (_ bv24 32)) (bvmul (_ bv256 32) next-blocks)))

; Ring buffer injectivity for power-of-2 ring = 2^21 (rmask = 0x1fffff).
(define-fun ring () (_ BitVec 32) #x00200000)
(define-fun rmask () (_ BitVec 32) #x001fffff)
(assert (and (bvule (_ bv1 32) evict) (bvule evict #x00d00000)))
(assert (and (bvule evict e1) (bvult e1 e2) (bvult (bvsub e2 evict) ring)))

; 16-wide ctz definition over bitvector m != 0.
(define-fun ctz16 ((x (_ BitVec 16))) (_ BitVec 16)
  (ite (distinct (bvand x #x0001) #x0000) (_ bv0 16)
  (ite (distinct (bvand x #x0002) #x0000) (_ bv1 16)
  (ite (distinct (bvand x #x0004) #x0000) (_ bv2 16)
  (ite (distinct (bvand x #x0008) #x0000) (_ bv3 16)
  (ite (distinct (bvand x #x0010) #x0000) (_ bv4 16)
  (ite (distinct (bvand x #x0020) #x0000) (_ bv5 16)
  (ite (distinct (bvand x #x0040) #x0000) (_ bv6 16)
  (ite (distinct (bvand x #x0080) #x0000) (_ bv7 16)
  (ite (distinct (bvand x #x0100) #x0000) (_ bv8 16)
  (ite (distinct (bvand x #x0200) #x0000) (_ bv9 16)
  (ite (distinct (bvand x #x0400) #x0000) (_ bv10 16)
  (ite (distinct (bvand x #x0800) #x0000) (_ bv11 16)
  (ite (distinct (bvand x #x1000) #x0000) (_ bv12 16)
  (ite (distinct (bvand x #x2000) #x0000) (_ bv13 16)
  (ite (distinct (bvand x #x4000) #x0000) (_ bv14 16)
                                          (_ bv15 16))))))))))))))))
)

(assert (distinct m #x0000))
(assert (bvult j (_ bv16 16)))
(define-fun off () (_ BitVec 16) (ctz16 m))
(define-fun m-rem () (_ BitVec 16) (bvand m (bvsub m (_ bv1 16))))

; Check 1 (must be unsat): no violation of packing, non-zero stamp, hit carry,
; stale rejection, ring injectivity, or ctz minimum-offset eviction order.
(push)
(assert (or
  ; Field roundtrip and non-zero stamp invariant (even when hi wraps to 0)
  (distinct (bvand slot-before stamp-mask) t1)
  (distinct (bvlshr slot-before (_ bv24 32)) hi)
  (= (bvand slot-after stamp-mask) (_ bv0 32))
  (distinct (bvand slot-after stamp-mask) t2)
  ; Stale timestamp t1 is strictly rejected after update to t2
  (= (bvand slot-after stamp-mask) t1)
  ; Exact hit-count conservation across normal increment and 255 -> 0 carry rollover
  (bvugt (bvlshr slot-after (_ bv24 32)) (_ bv255 32))
  (distinct total-after (bvadd total-before (_ bv1 32)))
  ; Ring buffer indices for distinct live timestamps never collide
  (= (bvand e1 rmask) (bvand e2 rmask))
  ; ctz selects a set bit, no smaller offset j is set, and m & (m - 1) clears only off
  (= (bvand m (bvshl (_ bv1 16) off)) #x0000)
  (and (bvult j off) (distinct (bvand m (bvshl (_ bv1 16) j)) #x0000))
  (distinct m-rem (bvxor m (bvshl (_ bv1 16) off)))
))
(check-sat)
(pop)

; Cover 1 (must be sat): 8-bit hit delta wraps 255 -> 0 with non-zero stamp.
(push)
(assert (and carry-step (= (bvlshr slot-after (_ bv24 32)) (_ bv0 32))
             (distinct (bvand slot-after stamp-mask) (_ bv0 32))
             (= next-blocks (bvadd blocks (_ bv1 32)))))
(check-sat)
(pop)

; Cover 2 (must be sat): two live victims at offsets 5 and 11 -> ctz picks 5 then 11.
(push)
(assert (and (= m #x0820) (= off (_ bv5 16)) (= (ctz16 m-rem) (_ bv11 16))))
(check-sat)
(pop)

; Cover 3 (must be sat): ring wraparound across 2^21 boundary keeps distinct indices.
(push)
(assert (and (= evict #x001ffffd) (= e1 #x001ffffe) (= e2 #x00200003)
             (distinct (bvand e1 rmask) (bvand e2 rmask))))
(check-sat)
(pop)
