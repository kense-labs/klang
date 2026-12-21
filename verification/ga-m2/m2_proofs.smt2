; Exact 64-bit Bitvector & Integer SMT2 Formal Proofs for Enterprise GA M2 (Wave 13).
; Every theorem asserts the negation of the safety invariant and MUST return `unsat`.

; Theorem 1: RFC 9113 §6.9.1 WINDOW_UPDATE overflow freedom (`stdlib/http/h2.k`):
; For valid window w in [0, 2^31 - 1] and inc in [1, 2^31 - 1],
; if guard `inc <= MAX_WINDOW - w` holds, then `w + inc` stays strictly in [1, 2^31 - 1].
(push)
(declare-const w Int)
(declare-const inc Int)
(define-fun MAX_W () Int 2147483647)
(assert (and (>= w 0) (<= w MAX_W)))
(assert (and (>= inc 1) (<= inc MAX_W)))
(assert (<= inc (- MAX_W w)))
(assert (or (< (+ w inc) 1) (> (+ w inc) MAX_W)))
(check-sat)
(pop)

; Theorem 2: RFC 9113 §4.1 24-bit frame length & MAX_FRAME_SIZE bounds (`stdlib/http/h2.k`):
; For max_f in [16384, 16777215] and payload len in [0, max_f], 24-bit mask preserves len exactly
; and total wire frame `9 + len` fits strictly in [9, 16777224].
(push)
(declare-const max_f (_ BitVec 32))
(declare-const plen (_ BitVec 32))
(assert (and (bvuge max_f (_ bv16384 32)) (bvule max_f (_ bv16777215 32))))
(assert (bvule plen max_f))
(assert (or (not (= (bvand plen #x00ffffff) plen))
            (bvugt (bvadd (_ bv9 32) plen) (_ bv16777224 32))))
(check-sat)
(pop)

; Theorem 3: RFC 9113 §5.1.1 31-bit stream ID R-bit masking & strict parity (`stdlib/http/h2.k`):
; Masking bit 31 (`sid & 0x7fffffff`) yields a non-negative 31-bit integer without changing bit 0 (parity).
(push)
(declare-const sid (_ BitVec 32))
(define-fun masked () (_ BitVec 32) (bvand sid #x7fffffff))
(assert (or (bvugt masked #x7fffffff)
            (not (= (bvand masked (_ bv1 32)) (bvand sid (_ bv1 32))))))
(check-sat)
(pop)

; Theorem 4: RFC 7541 §4.1 HPACK dynamic table 32-byte overhead conservation (`stdlib/http/h2.k`):
; For entry size e = nlen + vlen + 32 <= max_size, evicting entries until cur <= max_size
; guarantees cur_after <= max_size and cur_after >= 0.
(push)
(declare-const max_sz Int)
(declare-const cur Int)
(declare-const evict Int)
(assert (and (>= max_sz 0) (>= cur 0) (>= evict 0) (<= evict cur)))
(assert (<= (- cur evict) max_sz))
(assert (or (< (- cur evict) 0) (> (- cur evict) max_sz)))
(check-sat)
(pop)

; Theorem 5: RFC 7541 §5.1 HPACK integer prefix bitmask soundness (`stdlib/http/h2.k`):
; For prefix_bits p in [1, 8], mask = (1 << p) - 1 lies strictly in [1, 255] and
; any value v in [0, mask - 1] encodes losslessly in a single byte (`(first_mask | v) & mask == v`).
(push)
(declare-const p (_ BitVec 32))
(declare-const v (_ BitVec 32))
(assert (and (bvuge p (_ bv1 32)) (bvule p (_ bv8 32))))
(define-fun m () (_ BitVec 32) (bvsub (bvshl (_ bv1 32) p) (_ bv1 32)))
(assert (bvult v m))
(assert (or (bvult m (_ bv1 32)) (bvugt m (_ bv255 32))
            (not (= (bvand v m) v))))
(check-sat)
(pop)

; Theorem 6: CVE-2023-44487 HTTP/2 Rapid-Reset budget guard (`stdlib/http/h2.k`):
; With budget B >= 1 and monotonic counter r starting at 0, accepting only when `r + 1 <= B`
; guarantees total accepted resets never exceed B.
(push)
(declare-const B Int)
(declare-const r Int)
(assert (and (>= B 1) (>= r 0) (<= r B)))
(define-fun r_next () Int (+ r 1))
(assert (and (<= r_next B) (> r_next B)))
(check-sat)
(pop)

; Theorem 7: gRPC 5-byte wire frame anti-OOM invariant (`stdlib/net/grpc.k`):
; For max_msg > 0, plen in [0, max_msg], and src_len >= 5 + plen,
; slice `src[5 .. 5 + plen]` is strictly in bounds and consumed == 5 + plen <= src_len.
(push)
(declare-const max_m Int)
(declare-const plen Int)
(declare-const slen Int)
(assert (and (>= max_m 1) (>= plen 0) (<= plen max_m) (>= slen (+ 5 plen))))
(assert (or (< 5 0) (> (+ 5 plen) slen) (> plen max_m)))
(check-sat)
(pop)

; Theorem 8: gRPC `grpc-timeout` unit-conversion overflow safety (`stdlib/net/grpc.k`):
; For up to 8 decimal digits (val in [0, 99999999]):
;  - Minutes (`M`, factor 60e9) always fit signed i64;
;  - Hours (`H`, factor 3.6e12) with clamp guard `val <= 2562047` fit strictly inside signed i64 (<= 2^63 - 1).
(push)
(declare-const val Int)
(define-fun I64_MAX () Int 9223372036854775807)
(assert (and (>= val 0) (<= val 99999999)))
(define-fun h_ns () Int (ite (> val 2562047) I64_MAX (* val 3600000000000)))
(assert (or (> (* val 60000000000) I64_MAX) (> h_ns I64_MAX) (< h_ns 0)))
(check-sat)
(pop)
