; QF_LIA formal proof that u32 accumulators (next_active, next_bits) in
; bench/klang/graph_msbfs.k cannot overflow u32 for any graph with 0 <= V <= 2^29 - 1.
(set-logic QF_LIA)

(define-fun U32_MAX () Int 4294967295)
(define-fun MAX_V () Int 536870911)

(define-fun pop4 ((m Int)) Int
  (+ (mod m 2) (mod (div m 2) 2) (mod (div m 4) 2) (mod (div m 8) 2)))

(declare-const V Int)
(declare-const k Int)
(declare-const active_k Int)
(declare-const bits_k Int)
(declare-const add Int)

; Check 1 (expect unsat): For any 4-bit mask add in 0..15, pop4(add) in 0..4 and (add != 0 => pop4 >= 1)
(push)
(assert (and (>= add 0) (<= add 15)))
(assert (or (< (pop4 add) 0) (> (pop4 add) 4)
            (and (= add 0) (distinct (pop4 add) 0))
            (and (> add 0) (< (pop4 add) 1))))
(check-sat)
(pop)

; Check 2 (expect unsat): Inductive bound after step k -> k+1:
; active_{k+1} <= k+1 <= V <= U32_MAX and bits_{k+1} <= 4*(k+1) <= 4*V <= U32_MAX
(push)
(assert (and (>= V 0) (<= V MAX_V)))
(assert (and (>= k 0) (< k V)))
(assert (and (>= active_k 0) (<= active_k k)))
(assert (and (>= bits_k 0) (<= bits_k (* 4 k))))
(assert (and (>= add 0) (<= add 15)))
(assert (let ((active_next (+ active_k (ite (> add 0) 1 0)))
              (bits_next   (+ bits_k (pop4 add))))
          (or (> active_next (+ k 1))
              (> active_next U32_MAX)
              (> bits_next (* 4 (+ k 1)))
              (> bits_next U32_MAX))))
(check-sat)
(pop)

; Cover 1 (expect sat): V = 1000000 with full 4-source mask add = 15 reaches active=1M, bits=4M << U32_MAX
(push)
(assert (= V 1000000))
(assert (= add 15))
(assert (= (pop4 add) 4))
(assert (<= (* 4 V) U32_MAX))
(check-sat)
(pop)

; Cover 2 (expect sat): Boundary V = MAX_V reaches 4*V <= U32_MAX
(push)
(assert (= V MAX_V))
(assert (<= (* 4 V) U32_MAX))
(check-sat)
(pop)
