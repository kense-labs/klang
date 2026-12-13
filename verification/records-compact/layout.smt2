; Formal Z3 model of `bench/klang/records_compact.k` direct length-prefixed layout & u64 replay sum.
; Proves:
; 1. Word length n in [4, 15] fits in 1-byte varint (< 128) and u8/i16 without loss.
; 2. All Header narrowing casts (id -> i32, dx/dy -> i16, code -> i16, first -> u8 -> i16) are lossless.
; 3. Exact 4-pass replay sum over N=4,000,000 events fits strictly inside signed i64 [-2^63, 2^63-1],
;    so two's-complement u64 accumulation cast back via `as! i64` equals exact mathematical sum.
(set-logic QF_LIA)

(declare-const n Int)
(declare-const id Int)
(declare-const dx_raw Int)
(declare-const code Int)
(declare-const ch_off Int)
(declare-const elem_sum Int)
(declare-const total_sum Int)

; Generator bounds from rng.k (xs_mod)
(assert (and (>= n 4) (<= n 15)))
(assert (and (>= id 0) (< id 100000)))
(assert (and (>= dx_raw 0) (< dx_raw 201)))
(assert (and (>= code 0) (< code 256)))
(assert (and (>= ch_off 0) (< ch_off 26)))

(define-fun dx () Int (- dx_raw 100))
(define-fun first_byte () Int (+ 97 ch_off))

; Property 1: 1-byte length prefix equals varint encoding (0 <= n < 128) and fits u8 & i16.
(push)
(assert (or (< n 0) (>= n 128) (> n 255) (> n 32767)))
(check-sat) ; expect unsat
(pop)

; Property 2: All Header fields fit cleanly in i32 / i16 / u8 without wrap or truncation.
(push)
(assert (or (< id (- 2147483648)) (> id 2147483647)
            (< dx (- 32768)) (> dx 32767)
            (< code (- 32768)) (> code 32767)
            (< first_byte 0) (> first_byte 255)
            (> first_byte 32767)))
(check-sat) ; expect unsat
(pop)

; Property 3: Per-event sum e.id + e.x + e.y is bounded by [-200, 100255], so 4 * 4,000,000 * elem_sum
; stays strictly inside signed 64-bit integer range [-2^63, 2^63 - 1] (zero signed overflow ->
; two's-complement u64 sum equals exact integer sum).
(define-fun I64_MIN () Int (- 9223372036854775808))
(define-fun I64_MAX () Int 9223372036854775807)

(push)
(assert (and (>= elem_sum (- 200)) (<= elem_sum 100255)))
(assert (and (>= total_sum (* 16000000 (- 200))) (<= total_sum (* 16000000 100255))))
(assert (or (< total_sum I64_MIN) (> total_sum I64_MAX)))
(check-sat) ; expect unsat
(pop)

; Property 4: Every event variant's sum (Move, Say, Quit, Tick) lies within [-200, 100255].
(push)
(assert (or (< (+ id dx dx) (- 200)) (> (+ id dx dx) 100255)
            (< (+ id n first_byte) (- 200)) (> (+ id n first_byte) 100255)
            (< (+ id code) (- 200)) (> (+ id code) 100255)
            (< 1 (- 200)) (> 1 100255)))
(check-sat) ; expect unsat
(pop)

; Cover 1: Move with minimum negative coordinates (id=0, dx=-100, dy=-100 -> -200).
(push)
(assert (= id 0))
(assert (= dx (- 100)))
(assert (= (+ id dx dx) (- 200)))
(check-sat) ; expect sat
(pop)

; Cover 2: Quit at maximum (id=99999, code=255 -> 100254 <= 100255).
(push)
(assert (= id 99999))
(assert (= code 255))
(assert (= (+ id code) 100254))
(check-sat) ; expect sat
(pop)

; Cover 3: Say at maximum word length (n=15, first='z'=122).
(push)
(assert (= n 15))
(assert (= first_byte 122))
(check-sat) ; expect sat
(pop)
