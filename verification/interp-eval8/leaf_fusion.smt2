; Formal bit-vector equivalence proof for two-sided commutative Num leaf fusion,
; double-negation elimination, and lossless `as! u32` narrowing in bench/klang/interp_eval8.k
; over modular arithmetic mod M = 1000003 for all lanes i in [0, 7], leaves lv, rv in [0, 999],
; and arbitrary reduced operand values x, b in [0, M - 1].
(set-logic QF_BV)

(define-fun M () (_ BitVec 64) (_ bv1000003 64))
(define-fun U32_MAX () (_ BitVec 64) (_ bv4294967295 64))

(declare-const lv (_ BitVec 64))
(declare-const rv (_ BitVec 64))
(declare-const b  (_ BitVec 64))
(declare-const x  (_ BitVec 64))
(declare-const i  (_ BitVec 64))

(assert (bvult lv (_ bv1000 64)))
(assert (bvult rv (_ bv1000 64)))
(assert (bvult b M))
(assert (bvult x M))
(assert (bvult i (_ bv8 64)))

(define-fun add_mod ((p (_ BitVec 64)) (q (_ BitVec 64))) (_ BitVec 64)
  (let ((s (bvadd p q)))
    (ite (bvuge s M) (bvsub s M) s)))

(define-fun mul_mod ((p (_ BitVec 64)) (q (_ BitVec 64))) (_ BitVec 64)
  (bvurem (bvmul p q) M))

(define-fun neg_mod ((v (_ BitVec 64))) (_ BitVec 64)
  (ite (= v (_ bv0 64)) (_ bv0 64) (bvsub M v)))

; Property 1: Add commutativity & both-leaf single-pass fusion (lv + i) + b == b + (lv + i)
; and (lv + i) + (rv + i) == (lv + rv) + 2*i (single-sub reduction matches exact mod M).
(push)
(assert (or
  (distinct (add_mod (bvadd lv i) b) (add_mod b (bvadd lv i)))
  (distinct (add_mod (bvadd lv i) b) (bvurem (bvadd (bvadd lv i) b) M))
  (distinct (add_mod (bvadd lv i) (bvadd rv i))
            (add_mod (bvadd lv rv) (bvmul i (_ bv2 64))))
  (bvugt (add_mod (bvadd lv i) b) U32_MAX)))
(check-sat) ; expect unsat
(pop)

; Property 2: Mul commutativity, leaf fusion, and lossless `as! u32` narrowing (< M <= U32_MAX).
(push)
(assert (or
  (distinct (mul_mod (bvadd lv i) b) (mul_mod b (bvadd lv i)))
  (bvugt (mul_mod (bvadd lv i) b) U32_MAX)
  (bvugt (mul_mod (bvadd lv i) (bvadd rv i)) U32_MAX)))
(check-sat) ; expect unsat
(pop)

; Property 3: Double-negation elimination neg_mod(neg_mod(x)) == x for all x in [0, M - 1].
(push)
(assert (distinct (neg_mod (neg_mod x)) x))
(check-sat) ; expect unsat
(pop)

; Property 4: Num-leaf negation matches exact (- (lv + i)) mod M.
(push)
(assert (distinct (neg_mod (bvadd lv i))
                  (bvurem (bvsub M (bvurem (bvadd lv i) M)) M)))
(check-sat) ; expect unsat
(pop)

; Cover 1: Wrap-around case where add_mod actually subtracts M.
(push)
(assert (bvuge (bvadd b (bvadd lv i)) M))
(check-sat) ; expect sat
(pop)

; Cover 2: Zero leaf negation case (lv = 0, i = 0 -> neg_mod = 0).
(push)
(assert (and (= (bvadd lv i) (_ bv0 64)) (= (neg_mod (bvadd lv i)) (_ bv0 64))))
(check-sat) ; expect sat
(pop)

; Cover 3: Non-zero double negation wrap case.
(push)
(assert (and (bvugt x (_ bv500000 64)) (= (neg_mod (neg_mod x)) x)))
(check-sat) ; expect sat
(pop)
