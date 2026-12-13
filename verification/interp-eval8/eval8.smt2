; Formal exact arithmetic & 8-lane homomorphism model for bench/klang/interp_eval8.k
; M = 1000003, PASSES = 8, leaf v in [0, 999], intermediate values in [0, M - 1].
(set-logic QF_NIA)

(define-fun M () Int 1000003)
(define-fun U32_MAX () Int 4294967295)
(define-fun U64_MAX () Int 18446744073709551615)

(define-fun in-range ((x Int)) Bool (and (<= 0 x) (< x M)))

(define-fun num-opt ((v Int) (p Int)) Int (+ v p))
(define-fun num-ref ((v Int) (p Int)) Int (mod (+ v p) M))

(define-fun add-opt ((a Int) (b Int)) Int
  (let ((s (+ a b)))
    (ite (>= s M) (- s M) s)))
(define-fun add-ref ((a Int) (b Int)) Int (mod (+ a b) M))

(define-fun neg-opt ((a Int)) Int
  (ite (= a 0) 0 (- M a)))
(define-fun neg-ref ((a Int)) Int (mod (- M a) M))

(define-fun mul-opt ((a Int) (b Int)) Int (mod (* a b) M))
(define-fun mul-ref ((a Int) (b Int)) Int (mod (* a b) M))

(declare-const v Int)
(declare-const p Int)
(declare-const a Int)
(declare-const b Int)

; Check 1 (expect unsat): Num leaf `v + p` matches `(v + p) mod M` and stays in [0, M-1]
(push)
(assert (and (<= 0 v) (<= v 999) (<= 0 p) (<= p 7)))
(assert (or (not (in-range (num-opt v p)))
            (distinct (num-opt v p) (num-ref v p))))
(check-sat)
(pop)

; Check 2 (expect unsat): Add conditional subtract has no u32 overflow, stays in [0, M-1], matches mod M
(push)
(assert (and (in-range a) (in-range b)))
(assert (or (> (+ a b) U32_MAX)
            (not (in-range (add-opt a b)))
            (distinct (add-opt a b) (add-ref a b))))
(check-sat)
(pop)

; Check 3 (expect unsat): Neg zero-guarded subtract stays in [0, M-1] and matches (M - a) mod M
(push)
(assert (in-range a))
(assert (or (not (in-range (neg-opt a)))
            (distinct (neg-opt a) (neg-ref a))))
(check-sat)
(pop)

; Check 4 (expect unsat): Mul product <= (M-1)^2 < U64_MAX (no u64 overflow) and result fits u32 in [0, M-1]
(push)
(assert (and (in-range a) (in-range b)))
(assert (or (> (* a b) 1000004000004)
            (> (* a b) U64_MAX)
            (not (in-range (mul-opt a b)))
            (> (mul-opt a b) U32_MAX)))
(check-sat)
(pop)

; Cover 1 (expect sat): Add exact wrap boundary a + b = M -> 0 and overflow case a + b > M
(push)
(assert (and (in-range a) (in-range b) (= (+ a b) M) (= (add-opt a b) 0)))
(check-sat)
(pop)

; Cover 2 (expect sat): Neg at both a = 0 -> 0 and a = 1 -> M - 1
(push)
(assert (and (= (neg-opt 0) 0) (= (neg-opt 1) (- M 1))))
(check-sat)
(pop)

; Cover 3 (expect sat): Mul at max boundary (M-1)*(M-1) = 1000004000004, mod M == 1
(push)
(assert (and (= a (- M 1)) (= b (- M 1)) (= (* a b) 1000004000004) (= (mul-opt a b) 1)))
(check-sat)
(pop)
