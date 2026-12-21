; QF_NIA formal model of the unified 3-platform gate & no-compensation rule
; (`verification/platforms/rules.md`). Ratios scaled by 10000 (1.0 = 10000, 1.10 = 11000).
(set-logic QF_NIA)

(define-fun ONE () Int 10000)

; A single case passes iff all 3 medians >= 1.0, all 3 lower95 > 1.0, and hi * 10 <= lo * 11
(define-fun min3 ((a Int) (b Int) (c Int)) Int
  (ite (<= a b) (ite (<= a c) a c) (ite (<= b c) b c)))
(define-fun max3 ((a Int) (b Int) (c Int)) Int
  (ite (>= a b) (ite (>= a c) a c) (ite (>= b c) b c)))

(define-fun case-slower ((a Int) (b Int) (c Int)) Bool
  (< (min3 a b c) ONE))

(define-fun case-wide ((a Int) (b Int) (c Int)) Bool
  (> (* (max3 a b c) 10) (* (min3 a b c) 11)))

(define-fun case-retest ((la Int) (lb Int) (lc Int)) Bool
  (or (<= la ONE) (<= lb ONE) (<= lc ONE)))

(define-fun case-fail ((a Int) (b Int) (c Int)) Bool
  (or (case-slower a b c) (case-wide a b c)))

(define-fun exit-code ((fails Int) (retests Int)) Int
  (ite (> fails 0) 1 (ite (> retests 0) 3 0)))

(declare-const a Int) (declare-const b Int) (declare-const c Int)
(declare-const la Int) (declare-const lb Int) (declare-const lc Int)
(declare-const fails Int) (declare-const retests Int)

; Check 1 (expect unsat): No fast platform can mask a slower platform (< 1.0)
(push)
(assert (and (> a 0) (> b 0) (> c 0)))
(assert (or (< a ONE) (< b ONE) (< c ONE)))
(assert (not (case-fail a b c)))
(check-sat)
(pop)

; Check 2 (expect unsat): Spread > 10% always triggers case-fail even when all 3 platforms >= 1.0
(push)
(assert (and (>= a ONE) (>= b ONE) (>= c ONE)))
(assert (> (* (max3 a b c) 10) (* (min3 a b c) 11)))
(assert (not (case-fail a b c)))
(check-sat)
(pop)

; Check 3 (expect unsat): Fail-closed exit code: exit-code == 0 iff fails == 0 and retests == 0
(push)
(assert (and (>= fails 0) (>= retests 0)))
(assert (distinct (= (exit-code fails retests) 0) (and (= fails 0) (= retests 0))))
(check-sat)
(pop)

; Check 4 (expect unsat): Any lower95 <= 1.0 triggers retest flag
(push)
(assert (or (<= la ONE) (<= lb ONE) (<= lc ONE)))
(assert (not (case-retest la lb lc)))
(check-sat)
(pop)

; Cover 1 (expect sat): Passing case (like sexp_inline: 1.163 / 1.218 / 1.210, spread 4.7%)
(push)
(assert (and (= a 11630) (= b 12180) (= c 12100) (= la 11570) (= lb 12130) (= lc 11820)))
(assert (not (case-fail a b c)))
(assert (not (case-retest la lb lc)))
(assert (= (exit-code 0 0) 0))
(check-sat)
(pop)

; Cover 2 (expect sat): Retest-only case (like interp_eval8 vs all Rust: 1.098 / 1.044 / 1.043, lb=0.981)
(push)
(assert (and (= a 10980) (= b 10440) (= c 10430) (= la 10430) (= lb 9810) (= lc 10150)))
(assert (not (case-fail a b c)))
(assert (case-retest la lb lc))
(assert (= (exit-code 0 1) 3))
(check-sat)
(pop)

; Cover 3 (expect sat): Wide spread failure despite all > 1.0 (like words carry: 1.718 / 1.139 / 1.203)
(push)
(assert (and (= a 17180) (= b 11390) (= c 12030)))
(assert (not (case-slower a b c)))
(assert (case-wide a b c))
(assert (= (exit-code 1 0) 1))
(check-sat)
(pop)
