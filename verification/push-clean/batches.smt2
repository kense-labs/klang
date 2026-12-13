; QF_LIA formal proof of full-batch + incremental base + single-stop split in push_block.k.
; Proves exact equivalence to (i mod 97) for every batch >= 0 and lane in 0..count,
; exact full*64 + rem == N partition, and valid mark positions.
(set-logic QF_LIA)

(define-fun next-base ((base Int)) Int
  (ite (>= (+ base 64) 97) (- (+ base 64) 97) (+ base 64)))

(define-fun batch-stop ((base Int) (count Int)) Int
  (ite (< count (- 97 base)) count (- 97 base)))

(define-fun full-stop ((base Int)) Int
  (ite (<= base 33) 64 (- 97 base)))

(define-fun lane-val ((base Int) (stop Int) (lane Int)) Int
  (ite (< lane stop) (+ base lane) (- lane stop)))

(declare-const b Int)
(declare-const base Int)
(declare-const count Int)
(declare-const lane Int)
(declare-const N Int)

; Check 1 (expect unsat): Incremental base step equals ((b + 1) * 64) mod 97
(push)
(assert (>= b 0))
(assert (= base (mod (* b 64) 97)))
(assert (distinct (next-base base) (mod (* (+ b 1) 64) 97)))
(check-sat)
(pop)

; Check 2 (expect unsat): full-stop matches batch-stop(base, 64) for all base in 0..96
(push)
(assert (and (>= base 0) (< base 97)))
(assert (distinct (full-stop base) (batch-stop base 64)))
(check-sat)
(pop)

; Check 3 (expect unsat): For any batch >= 0, count in 1..64, lane in 0..count-1,
; lane-val(base, stop, lane) == (b*64 + lane) mod 97 and lies in 0..96.
(push)
(assert (>= b 0))
(assert (= base (mod (* b 64) 97)))
(assert (and (>= count 1) (<= count 64)))
(assert (and (>= lane 0) (< lane count)))
(assert (let ((st (batch-stop base count)))
          (let ((v (lane-val base st lane)))
            (or (distinct v (mod (+ (* b 64) lane) 97))
                (< v 0) (>= v 97)))))
(check-sat)
(pop)

; Check 4 (expect unsat): Partition N = full*64 + rem with 0 <= rem < 64
(push)
(assert (>= N 0))
(assert (let ((full (div N 64)))
          (let ((rem (- N (* full 64))))
            (or (distinct (+ (* full 64) rem) N)
                (< rem 0) (>= rem 64)))))
(check-sat)
(pop)

; Cover 1 (expect sat): Wrap occurs inside a full batch (base = 64, stop = 33, lane = 33 -> val = 0)
(push)
(assert (and (= b 1) (= base 64) (= count 64) (= lane 33)))
(assert (= (full-stop base) 33))
(assert (= (lane-val base (full-stop base) lane) 0))
(check-sat)
(pop)

; Cover 2 (expect sat): Exact boundary base = 33 -> no wrap in 64-item batch (stop = 64, lane = 63 -> val = 96)
(push)
(assert (and (= base 33) (= count 64) (= lane 63)))
(assert (= (full-stop base) 64))
(assert (= (lane-val base (full-stop base) lane) 96))
(check-sat)
(pop)

; Cover 3 (expect sat): Non-multiple-of-64 tail with wrap (N = 100 -> full = 1, rem = 36, base = 64, stop = 33, lane = 35 -> val = 2)
(push)
(assert (and (= N 100) (= b 1) (= base 64) (= count 36) (= lane 35)))
(assert (= (batch-stop base count) 33))
(assert (= (lane-val base (batch-stop base count) lane) 2))
(check-sat)
(pop)
