; Bit-parallel 4-source MS-BFS equivalence and lane-isolation proof for
; bench/klang/graph_msbfs.k.
; Expected Z3 output: unsat, sat, sat, sat.
(set-logic QF_BV)

(define-fun mask4 () (_ BitVec 8) #x0f)

(define-fun bit-at ((x (_ BitVec 8)) (s (_ BitVec 8))) Bool
  (distinct (bvand (bvlshr x s) (_ bv1 8)) (_ bv0 8)))

(define-fun pop4 ((m (_ BitVec 8))) (_ BitVec 8)
  (bvadd (bvand m (_ bv1 8))
         (bvadd (bvand (bvlshr m (_ bv1 8)) (_ bv1 8))
                (bvadd (bvand (bvlshr m (_ bv2 8)) (_ bv1 8))
                       (bvand (bvlshr m (_ bv3 8)) (_ bv1 8))))))

; Lookup table matching pop4[16] in bench/klang/graph_msbfs.k
(define-fun pop4-lut ((m (_ BitVec 8))) (_ BitVec 8)
  (ite (= m (_ bv0 8)) (_ bv0 8)
  (ite (= m (_ bv1 8)) (_ bv1 8)
  (ite (= m (_ bv2 8)) (_ bv1 8)
  (ite (= m (_ bv3 8)) (_ bv2 8)
  (ite (= m (_ bv4 8)) (_ bv1 8)
  (ite (= m (_ bv5 8)) (_ bv2 8)
  (ite (= m (_ bv6 8)) (_ bv2 8)
  (ite (= m (_ bv7 8)) (_ bv3 8)
  (ite (= m (_ bv8 8)) (_ bv1 8)
  (ite (= m (_ bv9 8)) (_ bv2 8)
  (ite (= m (_ bv10 8)) (_ bv2 8)
  (ite (= m (_ bv11 8)) (_ bv3 8)
  (ite (= m (_ bv12 8)) (_ bv2 8)
  (ite (= m (_ bv13 8)) (_ bv3 8)
  (ite (= m (_ bv14 8)) (_ bv3 8)
                        (_ bv4 8))))))))))))))))
)

(declare-const seen0 (_ BitVec 8))
(declare-const m1 (_ BitVec 8))
(declare-const m2 (_ BitVec 8))
(declare-const nxt0 (_ BitVec 8))

; Invariant domain: all bitmasks live strictly in bits 0..3.
(assert (bvule seen0 mask4))
(assert (bvule m1 mask4))
(assert (bvule m2 mask4))
(assert (bvule nxt0 mask4))
; In sparse mode, nxt0 holds only bits newly discovered at this depth (disjoint from pre-depth seen0,
; or already merged into seen_before = seen0 | nxt0).
(define-fun seen-before () (_ BitVec 8) (bvor seen0 nxt0))

; Sparse updates for two consecutive incoming edges carrying masks m1, m2 to the same vertex w:
(define-fun sp-add1 () (_ BitVec 8) (bvand m1 (bvxor seen-before mask4)))
(define-fun sp-seen1 () (_ BitVec 8) (bvor seen-before sp-add1))
(define-fun sp-nxt1 () (_ BitVec 8) (bvor nxt0 sp-add1))
(define-fun sp-add2 () (_ BitVec 8) (bvand m2 (bvxor sp-seen1 mask4)))
(define-fun sp-seen2 () (_ BitVec 8) (bvor sp-seen1 sp-add2))
(define-fun sp-nxt2 () (_ BitVec 8) (bvor sp-nxt1 sp-add2))

; Dense updates for the same two incoming edges followed by the post-pass:
(define-fun dn-raw () (_ BitVec 8) (bvor (bvor nxt0 m1) m2))
(define-fun dn-add () (_ BitVec 8) (bvand dn-raw (bvxor seen0 mask4)))
(define-fun dn-seen () (_ BitVec 8) (bvor seen0 dn-add))

; Independent single-source semantics for each lane s in {0, 1, 2, 3}:
(define-fun lane-ok ((s (_ BitVec 8))) Bool
  (let ((was (bit-at seen0 s))
        (in-edge (or (bit-at nxt0 s) (bit-at m1 s) (bit-at m2 s))))
    (and (= (bit-at dn-add s) (and (not was) in-edge))
         (= (bit-at dn-seen s) (or was in-edge)))))

; Check 1 (must be unsat): sparse and dense transitions match each other and match
; four independent single-source BFS transitions, preserve 4-bit bounds, and match pop4 LUT.
(push)
(assert (or
  ; Domain preservation
  (bvugt sp-seen2 mask4)
  (bvugt sp-nxt2 mask4)
  (bvugt dn-seen mask4)
  (bvugt dn-add mask4)
  ; Sparse == dense exact equivalence (when nxt0 is disjoint from seen0, i.e., fresh discoveries at depth+1)
  (and (= (bvand seen0 nxt0) (_ bv0 8))
       (or (distinct sp-seen2 dn-seen)
           (distinct sp-nxt2 dn-add)))
  ; Per-lane independence across all 4 sources
  (not (lane-ok (_ bv0 8)))
  (not (lane-ok (_ bv1 8)))
  (not (lane-ok (_ bv2 8)))
  (not (lane-ok (_ bv3 8)))
  ; pop4 lookup table matches exact 4-bit popcount for all 4-bit masks
  (distinct (pop4-lut dn-add) (pop4 dn-add))
  (distinct (pop4-lut (bvand dn-seen mask4)) (pop4 dn-seen))
  ; Queue deduplication: if nxt0 == 0 and sp-add1 != 0 then sp-nxt1 != 0,
  ; so second edge (m2) sees sp-nxt1 != 0 and never pushes w twice.
  (and (= nxt0 (_ bv0 8)) (distinct sp-add1 (_ bv0 8)) (= sp-nxt1 (_ bv0 8)))
))
(check-sat)
(pop)

; Cover 1 (must be sat): partial overlap where two sources already saw w,
; one arrives on m1, one arrives on m2 -> sparse == dense and pop4 == 2.
(push)
(assert (and (= (bvand seen0 nxt0) (_ bv0 8))
             (= seen0 #x05) (= nxt0 #x00) (= m1 #x03) (= m2 #x0c)
             (= dn-add #x0a) (= sp-nxt2 #x0a) (= (pop4-lut dn-add) (_ bv2 8))))
(check-sat)
(pop)

; Cover 2 (must be sat): all 4 sources collide on the same start vertex -> pop4 == 4.
(push)
(assert (and (= seen0 #x00) (= nxt0 #x00) (= m1 #x0f) (= m2 #x00)
             (= dn-add #x0f) (= (pop4-lut dn-add) (_ bv4 8))))
(check-sat)
(pop)

; Cover 3 (must be sat): already-seen vertex (seen0 == 0x0f) produces zero new bits.
(push)
(assert (and (= seen0 #x0f) (= nxt0 #x00) (= m1 #x0f) (= m2 #x0f)
             (= dn-add #x00) (= (pop4-lut dn-add) (_ bv0 8))))
(check-sat)
(pop)
