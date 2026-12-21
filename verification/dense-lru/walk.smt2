; A remaining sequence has first key x, middle hash m and last key y.
; q = 31^length(middle). p = 31^length(already consumed suffix).
; One step must preserve hash(prefix ++ remaining ++ suffix).
(set-logic QF_BV)
(define-sort W () (_ BitVec 64))
(declare-const f W)
(declare-const x W)
(declare-const m W)
(declare-const y W)
(declare-const q W)
(declare-const p W)
(declare-const s W)
(define-fun base () W (_ bv31 64))
(define-fun append ((a W) (power W) (b W)) W (bvadd (bvmul a power) b))
(define-fun mid () W (append (append f base x) q m))
(define-fun before () W (append (append mid base y) p s))
(define-fun after () W (append mid (bvmul p base) (append y p s)))
(assert (distinct before after))
(check-sat-using (then (using-params simplify :som true) smt))
