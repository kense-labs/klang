; Refinement of M1/M2: compare each term before its addition to the u64 sum.
(set-logic QF_BV)
(declare-const x (_ BitVec 32))
(declare-const m (_ BitVec 32))
(define-fun wide () (_ BitVec 64) ((_ sign_extend 32) x))
(define-fun mask () (_ BitVec 64) ((_ zero_extend 32) m))
(define-fun same () Bool
  (and (= ((_ sign_extend 32) (bvand x m)) (bvand wide mask))
       (= ((_ sign_extend 32) (bvand x (bvnot m))) (bvand wide (bvnot mask)))))
(assert (not same))
(push 1)
; Covers all low masks including n = 2^31, even noncontiguous ones.
(assert (bvule m #x7fffffff))
(check-sat)
(pop 1)
; Negative control: extending the optimization to n = 2^32 is unsound.
(assert (= m #xffffffff))
(assert (= x #x80000000))
(check-sat)
