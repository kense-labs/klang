; QF_BV formal proof that fusing per-particle checksum accumulation inside the
; B-wide tile loop + tail loop in particles_vec.k is bit-exact identical to a
; separate post-loop pass over all particles under 64-bit two's-complement addition.
(set-logic QF_BV)

(define-fun step-sum ((acc (_ BitVec 64)) (px (_ BitVec 64)) (py (_ BitVec 64)) (pz (_ BitVec 64))) (_ BitVec 64)
  (bvadd acc (bvadd (bvadd px py) pz)))

(declare-const acc0 (_ BitVec 64))
(declare-const x0 (_ BitVec 64)) (declare-const y0 (_ BitVec 64)) (declare-const z0 (_ BitVec 64))
(declare-const x1 (_ BitVec 64)) (declare-const y1 (_ BitVec 64)) (declare-const z1 (_ BitVec 64))

; Check 1 (expect unsat): Inductive tile-step equivalence (acc -> p0 -> p1 matches sequential post-pass)
(push)
(assert (let ((fused (step-sum (step-sum acc0 x0 y0 z0) x1 y1 z1))
              (post  (bvadd acc0 (bvadd (bvadd (bvadd x0 y0) z0) (bvadd (bvadd x1 y1) z1)))))
          (distinct fused post)))
(check-sat)
(pop)

; Check 2 (expect unsat): Partition N = k*B + rem covers every index 0..N-1 exactly once
; Modeled on 32-bit unsigned counts with B = 32 and N < 2^31.
(declare-const n (_ BitVec 32))
(push)
(assert (bvult n #x80000000))
(assert (let ((full (bvudiv n #x00000020))
              (rem  (bvurem n #x00000020)))
          (let ((covered (bvadd (bvmul full #x00000020) rem)))
            (or (distinct covered n) (bvuge rem #x00000020)))))
(check-sat)
(pop)

; Cover 1 (expect sat): Negative and wrap-around 64-bit terms match identically
(push)
(assert (= acc0 #x7fffffffffffffff))
(assert (= x0 #x0000000000000005))
(assert (= y0 #xfffffffffffffff0))
(assert (= z0 #x0000000000000003))
(assert (= (step-sum acc0 x0 y0 z0) (bvadd acc0 (bvadd (bvadd x0 y0) z0))))
(check-sat)
(pop)

; Cover 2 (expect sat): Non-multiple-of-32 N = 1000003 has full = 31250, rem = 3
(push)
(assert (= n #x000f4243))
(assert (= (bvudiv n #x00000020) #x00007a12))
(assert (= (bvurem n #x00000020) #x00000003))
(check-sat)
(pop)
