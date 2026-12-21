; Relation at any index i: high word is the successor, low word is the value.
; Write at i and compare at an arbitrary j, including j=i and sentinel aliases.
(set-logic QF_AUFBV)
(define-sort W () (_ BitVec 32))
(define-sort E () (_ BitVec 64))
(declare-const entries (Array W E))
(declare-const next (Array W W))
(declare-const value (Array W W))
(declare-const i W)
(declare-const j W)
(declare-const x W)
(define-fun related ((k W)) Bool
 (= (select entries k) (concat (select next k) (select value k))))
(assert (and (related i) (related j)))
(define-fun putNext () E (concat x ((_ extract 31 0) (select entries i))))
(define-fun putValue () E (concat ((_ extract 63 32) (select entries i)) x))
(assert (or
 (distinct (select (store entries i putNext) j)
           (concat (select (store next i x) j) (select value j)))
 (distinct (select (store entries i putValue) j)
           (concat (select next j) (select (store value i x) j)))))
(check-sat)
