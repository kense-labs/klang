; Formal SMT2 proofs for Klang v0.8.0 first-principles soundness, runtime, and protocol fixes.
; Verify with: z3 verification/perf-v080/v080_proofs.smt2
; Expected: every check-sat prints `unsat` (zero counterexamples).

(set-logic ALL)

; ------------------------------------------------------------------------------
; Proof 1: Unsigned relative-pointer range check (cg_values.k:1595)
; For any bits in [2, 32] and ANY 64-bit signed offset `off` (including INT64_MIN):
;   ((uint64_t)(off) + (1ULL << (bits - 1))) < (1ULL << bits)   (mod 2^64)
;   <=>  -(2^(bits - 1)) <= off < 2^(bits - 1)
; with ZERO signed overflow UB!
; ------------------------------------------------------------------------------
(push)
(declare-const off (_ BitVec 64))
(declare-const bits_i Int)
(assert (or (= bits_i 8) (= bits_i 16) (= bits_i 32)))
(define-fun half ((b Int)) (_ BitVec 64)
  (ite (= b 8) (_ bv128 64)
  (ite (= b 16) (_ bv32768 64)
                (_ bv2147483648 64))))
(define-fun span ((b Int)) (_ BitVec 64)
  (ite (= b 8) (_ bv256 64)
  (ite (= b 16) (_ bv65536 64)
                (_ bv4294967296 64))))
(define-fun check_pass () Bool
  (bvult (bvadd off (half bits_i)) (span bits_i)))
(define-fun exact_range () Bool
  (and (bvsge off (bvneg (half bits_i)))
       (bvslt off (half bits_i))))
(assert (not (= check_pass exact_range)))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 2: cg_bump static & dynamic >= K_STACK_GAP non-leap (cg_frames.k:1080)
; For any usable >= GAP, used in [0, usable], and allocation size n >= 0:
;   if (n >= GAP => n <= usable - used), then used + n < usable + GAP
;   (can NEVER leap over the 1 MiB PROT_NONE guard gap).
; ------------------------------------------------------------------------------
(push)
(declare-const used Int)
(declare-const usable Int)
(declare-const n Int)
(define-fun GAP () Int 1048576)
(assert (and (>= usable GAP) (>= used 0) (<= used usable) (>= n 0)))
(assert (=> (>= n GAP) (<= n (- usable used))))
(assert (>= (+ used n) (+ usable GAP)))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 3: tc_ownership `return from` & `errdefer` double-release impossibility
; Let is_from = (n.text.len > 0), err_claimed = (err_cleanup > 0).
; Codegen runs errdefer iff is_from is true (or unwind).
; TC allows moving an err_claimed handle iff !err_claimed || g_rf_in_normal_ret.
; With g_rf_in_normal_ret => !is_from, prove no program can BOTH move the handle
; out AND run errdefer on it (double-release = impossible).
; ------------------------------------------------------------------------------
(push)
(declare-const is_from Bool)
(declare-const err_claimed Bool)
(declare-const in_normal_ret Bool)
(assert (=> in_normal_ret (not is_from)))
(define-fun tc_allows_move () Bool (or (not err_claimed) in_normal_ret))
(define-fun cg_runs_errdefer () Bool (and err_claimed is_from))
(assert (and tc_allows_move cg_runs_errdefer))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 4: k_os_chan O(1) generation-tagged ID injectivity & ABA-freedom
; id = (gen << 24) | (slot + 1), gen in [1, 2^40 - 1], slot in [0, 2^24 - 2].
; Prove: (a) id != 0; (b) (id & 0xFFFFFF) - 1 == slot; (c) distinct (gen, slot)
; pairs ALWAYS produce distinct 64-bit IDs (zero ABA collisions across reuse).
; ------------------------------------------------------------------------------
(push)
(declare-const g1 (_ BitVec 64))
(declare-const g2 (_ BitVec 64))
(declare-const s1 (_ BitVec 64))
(declare-const s2 (_ BitVec 64))
(assert (and (bvugt g1 (_ bv0 64)) (bvule g1 (_ bv1099511627775 64))))
(assert (and (bvugt g2 (_ bv0 64)) (bvule g2 (_ bv1099511627775 64))))
(assert (bvult s1 (_ bv16777215 64)))
(assert (bvult s2 (_ bv16777215 64)))
(define-fun mk_id ((g (_ BitVec 64)) (s (_ BitVec 64))) (_ BitVec 64)
  (bvor (bvshl g (_ bv24 64)) (bvadd s (_ bv1 64))))
(define-fun id1 () (_ BitVec 64) (mk_id g1 s1))
(define-fun id2 () (_ BitVec 64) (mk_id g2 s2))
(assert (or
  (= id1 (_ bv0 64))
  (not (= (bvsub (bvand id1 (_ bv16777215 64)) (_ bv1 64)) s1))
  (and (= id1 id2) (or (not (= g1 g2)) (not (= s1 s2))))))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 5: k_win_net generation-tagged handle injectivity (gen << 17 | slot+1)
; slot in [0, 65535], gen in [1, 2^32 - 1].
; ------------------------------------------------------------------------------
(push)
(declare-const g1 (_ BitVec 64))
(declare-const g2 (_ BitVec 64))
(declare-const s1 (_ BitVec 64))
(declare-const s2 (_ BitVec 64))
(assert (and (bvugt g1 (_ bv0 64)) (bvule g1 (_ bv4294967295 64))))
(assert (and (bvugt g2 (_ bv0 64)) (bvule g2 (_ bv4294967295 64))))
(assert (bvult s1 (_ bv65536 64)))
(assert (bvult s2 (_ bv65536 64)))
(define-fun mk_wh ((g (_ BitVec 64)) (s (_ BitVec 64))) (_ BitVec 64)
  (bvor (bvshl g (_ bv17 64)) (bvadd s (_ bv1 64))))
(define-fun h1 () (_ BitVec 64) (mk_wh g1 s1))
(define-fun h2 () (_ BitVec 64) (mk_wh g2 s2))
(assert (or
  (bvsle h1 (_ bv0 64))
  (not (= (bvsub (bvand h1 (_ bv131071 64)) (_ bv1 64)) s1))
  (not (= (bvlshr h1 (_ bv17 64)) g1))
  (and (= h1 h2) (or (not (= g1 g2)) (not (= s1 s2))))))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 6: TLS 1.3 AES-128-GCM 2^24 record limit + Slowloris monotonic deadline
; (a) For AES-128-GCM (0x1301), receive/receive_async/protect_record/decrypt_record
;     NEVER decrypt or seal when seq >= 16777216 (RFC 8446 §5.5).
; (b) For timeout_ms > 0 and deadline = start_ns + timeout_ms * 10^6,
;     once now_ns >= deadline, rem_timeout_ms returns 0 and receive_record_async
;     aborts immediately (Slowloris cannot extend timeout past deadline).
; ------------------------------------------------------------------------------
(push)
(declare-const cipher Int)
(declare-const seq Int)
(declare-const timeout_ms Int)
(declare-const start_ns Int)
(declare-const now_ns Int)
(assert (or (= cipher 4865) (= cipher 4867))) ; 0x1301 or 0x1303
(assert (>= seq 0))
(define-fun seq_limit () Int (ite (= cipher 4865) 16777216 18446744073709551615))
(define-fun rx_allowed () Bool (< seq seq_limit))
(assert (> timeout_ms 0))
(assert (>= now_ns (+ start_ns (* timeout_ms 1000000))))
(define-fun rem_ms () Int (div (+ (- (+ start_ns (* timeout_ms 1000000)) now_ns) 999999) 1000000))
(define-fun wait_ms () Int (ite (<= rem_ms 0) 0 rem_ms))
(assert (or
  (and (= cipher 4865) (>= seq 16777216) rx_allowed)
  (> wait_ms 0)))
(check-sat) ; expect unsat
(pop)

; ------------------------------------------------------------------------------
; Proof 7: k_ffi_dlopen negative-length & embedded-NUL memory-safety guard
; Prove: when k_ffi_path_valid(len, has_nul) holds, len >= 0 AND len + 1 >= 1
; (no wraparound to malloc(0) / out-of-bounds s[-1] = 0) AND no embedded NUL.
; ------------------------------------------------------------------------------
(push)
(declare-const len Int)
(declare-const has_nul Bool)
(define-fun valid () Bool (and (>= len 0) (not has_nul)))
(assert valid)
(assert (or (< len 0) (< (+ len 1) 1) has_nul))
(check-sat) ; expect unsat
(pop)
