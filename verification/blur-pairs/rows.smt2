; Integer model of the variable-row stencil. All five queries must be unsat.
(set-logic QF_NIA)
(declare-const width Int)
(assert (or (= width 2) (= width 4) (= width 6) (= width 8)))
(declare-const w Int)
(declare-const x Int)
(declare-const y Int)
(declare-const b Int)
(declare-const lane Int)
(define-fun batches () Int (div (- w 2) width))
(define-fun tail () Int (+ 1 (* width batches)))
(define-fun row () Int (+ 1 (* width b) lane))
(define-fun interior ((i Int)) Bool (and (< 0 i) (< i (- w 1))))
(define-fun full ((j Int) (l Int)) Bool
  (and (<= 0 j) (< j batches) (<= 0 l) (< l width)))
(assert (and (<= 3 w) (<= (* w w) 9223372036854775807)))

; The last partial group has fewer than width interior rows.
(push)
(assert (not (and (<= 1 tail) (<= tail (- w 1)) (< (- w 1 tail) width))))
(check-sat)
(pop)

; Each interior y belongs to exactly one schedule, with an inverse
; for the group and lane when it belongs to the grouped prefix.
(push)
(assert (interior y))
(define-fun j () Int (div (- y 1) width))
(define-fun l () Int (mod (- y 1) width))
(assert (not (and (xor (full j l) (<= tail y))
                  (= y (+ 1 (* width j) l))
                  (<= 0 (- y 1)) (< (+ y 1) w))))
(check-sat)
(pop)

; All generated lanes have that inverse. The input rows fit and
; the output rows are disjoint from the tail and the borders.
(push)
(assert (full b lane))
(assert (not (and (= b (div (- row 1) width)) (= lane (mod (- row 1) width))
                  (interior row) (< row tail)
                  (<= 0 (* width b)) (<= (+ (* width b) (+ width 2)) w))))
(check-sat)
(pop)

; Horizontal neighbours and the output column.
(push)
(assert (interior x))
(assert (not (and (<= 0 (- x 1)) (< (+ x 1) w))))
(check-sat)
(pop)

; Any valid row and column map inside their own half-open slice.
; All intermediate offsets are nonnegative and fit signed i64.
(push)
(assert (and (<= 0 y) (< y w) (<= 0 x) (< x w)))
(define-fun lo () Int (* y w))
(define-fun hi () Int (* (+ y 1) w))
(assert (not (and (<= 0 lo) (<= lo (+ lo x)) (< (+ lo x) hi)
                  (<= hi (* w w)) (<= hi 9223372036854775807))))
(check-sat)
(pop)
