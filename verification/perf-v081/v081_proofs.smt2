; Klang v0.8.1 First-Principles Module Audit SMT2 Proofs (Z3)
; Every theorem below checks for a counterexample; `unsat` proves soundness.

; --- Part A: Exact arbitrary-precision integer theorems (QF_NIA) ---
(set-logic QF_NIA)

; 1. Saturating k_os_deadline_ns: for all 0 <= now <= INT64_MAX and tms >= 1,
;    clamping when tms > (INT64_MAX - now) div 1000000 is exact to min(INT64_MAX, now + tms * 1000000)
;    and never overflows signed 64-bit integer arithmetic.
(push)
(declare-const now Int)
(declare-const tms Int)
(define-fun I64MAX () Int 9223372036854775807)
(assert (<= 0 now))
(assert (<= now I64MAX))
(assert (<= 1 tms))
(assert (<= tms I64MAX))
(define-fun max_tms () Int (div (- I64MAX now) 1000000))
(define-fun dl () Int (ite (> tms max_tms) I64MAX (+ now (* tms 1000000))))
(define-fun exact () Int (+ now (* tms 1000000)))
(define-fun clamped () Int (ite (> exact I64MAX) I64MAX exact))
(assert (or (not (= dl clamped)) (< dl now) (> dl I64MAX)))
(check-sat) ; expected: unsat
(pop)

; 2. Tensor slice_axis count = 1 + (end - start - 1) div step never overflows i64
;    and equals ceil((end - start) / step) for all 0 <= start < end <= INT64_MAX, step >= 1.
(push)
(declare-const start Int)
(declare-const end_  Int)
(declare-const step  Int)
(define-fun I64MAX () Int 9223372036854775807)
(assert (<= 0 start))
(assert (< start end_))
(assert (<= end_ I64MAX))
(assert (<= 1 step))
(assert (<= step I64MAX))
(define-fun span () Int (- end_ start))
(define-fun count () Int (+ 1 (div (- span 1) step)))
; ceil(span / step) is the unique integer c such that (c - 1) * step < span <= c * step
(assert (or (< count 1)
            (> count I64MAX)
            (not (< (* (- count 1) step) span))
            (not (<= span (* count step)))))
(check-sat) ; expected: unsat
(pop)

; --- Part B: Bit-vector & boolean theorems (QF_BV) ---
(reset)
(set-logic QF_BV)

; 3. Tensor unsigned absolute value of negative i64 stride handles INT64_MIN cleanly.
(push)
(declare-const st (_ BitVec 64))
(assert (bvslt st (_ bv0 64)))
(define-fun abs_u64 () (_ BitVec 64) (bvsub (_ bv0 64) st))
(define-fun exact_neg128 () (_ BitVec 128) (bvneg ((_ sign_extend 64) st)))
(assert (not (= ((_ zero_extend 64) abs_u64) exact_neg128)))
(check-sat) ; expected: unsat
(pop)

; 4. k_os_chan 24-bit slot (< 0xFFFFFF) + 40-bit gen (> 0) packing is bijective (no ABA / wrap).
(push)
(declare-const slot1 (_ BitVec 64))
(declare-const slot2 (_ BitVec 64))
(declare-const gen1  (_ BitVec 64))
(declare-const gen2  (_ BitVec 64))
(assert (bvult slot1 #x0000000000ffffff))
(assert (bvult slot2 #x0000000000ffffff))
(assert (bvugt gen1 (_ bv0 64)))
(assert (bvugt gen2 (_ bv0 64)))
(assert (bvule gen1 #x000000ffffffffff))
(assert (bvule gen2 #x000000ffffffffff))
(define-fun id1 () (_ BitVec 64) (bvor (bvshl gen1 (_ bv24 64)) (bvadd slot1 (_ bv1 64))))
(define-fun id2 () (_ BitVec 64) (bvor (bvshl gen2 (_ bv24 64)) (bvadd slot2 (_ bv1 64))))
(assert (= id1 id2))
(assert (or (not (= slot1 slot2)) (not (= gen1 gen2))))
(check-sat) ; expected: unsat
(pop)

; 5. ONNX request locked destroy partition: serializing finish (clear TASK_LIVE) and
;    close (clear OWNER_OPEN) destroys the request strictly once (no leak, no double-free).
(push)
(declare-const close_first Bool)
(define-fun f0 () (_ BitVec 8) #x05) ; OWNER_OPEN(1) | TASK_LIVE(4)
(define-fun d_close_first () (_ BitVec 8)
  (let ((f1 (bvand f0 (bvnot #x01))))
    (let ((d1 (ite (= (bvand f1 #x04) #x00) #x01 #x00)))
      (let ((f2 (bvand f1 (bvnot #x04))))
        (let ((d2 (ite (= (bvand f2 #x01) #x00) #x01 #x00)))
          (bvadd d1 d2))))))
(define-fun d_finish_first () (_ BitVec 8)
  (let ((f1 (bvand f0 (bvnot #x04))))
    (let ((d1 (ite (= (bvand f1 #x01) #x00) #x01 #x00)))
      (let ((f2 (bvand f1 (bvnot #x01))))
        (let ((d2 (ite (= (bvand f2 #x04) #x00) #x01 #x00)))
          (bvadd d1 d2))))))
(define-fun destroyed () (_ BitVec 8) (ite close_first d_close_first d_finish_first))
(assert (not (= destroyed #x01)))
(check-sat) ; expected: unsat
(pop)

; 6. Linux aarch64 vs x86_64 O_DIRECTORY/O_NOFOLLOW bitmasks are disjoint from O_RDONLY/O_WRONLY/O_CREAT/O_EXCL/O_CLOEXEC.
(push)
(declare-const is_arm64 Bool)
(define-fun o_dir () (_ BitVec 32) (ite is_arm64 (_ bv16384 32) (_ bv65536 32)))
(define-fun o_nof () (_ BitVec 32) (ite is_arm64 (_ bv32768 32) (_ bv131072 32)))
(define-fun base_flags () (_ BitVec 32) (bvor (_ bv1 32) (bvor (_ bv64 32) (bvor (_ bv128 32) (_ bv524288 32)))))
(assert (not (and (= (bvand o_dir o_nof) (_ bv0 32))
                  (= (bvand o_dir base_flags) (_ bv0 32))
                  (= (bvand o_nof base_flags) (_ bv0 32)))))
(check-sat) ; expected: unsat
(pop)
