; Exact 64-bit Bitvector & Integer SMT2 Formal Proofs for Wave 11 Pure-K Stdlib (Z3).
; Every theorem asserts the negation of the invariant and MUST return `unsat`.

; Theorem 1: fmt::parse_i64_base overflow-free magnitude check (`stdlib/fmt.k`):
; For any base b in [2, 36], limit L in {2^63 - 1, 2^63}, acc in [0, L], digit d in [0, b - 1],
; if acc < floor(L / b) OR (acc == floor(L / b) AND d <= L mod b), then acc * b + d <= L.
(push)
(declare-const b Int)
(declare-const L Int)
(declare-const acc Int)
(declare-const d Int)
(assert (and (>= b 2) (<= b 36)))
(assert (or (= L 9223372036854775807) (= L 9223372036854775808)))
(assert (and (>= acc 0) (<= acc L)))
(assert (and (>= d 0) (< d b)))
(assert (or (< acc (div L b))
            (and (= acc (div L b)) (<= d (mod L b)))))
; Negation: exact product + digit exceeds L
(assert (> (+ (* acc b) d) L))
(check-sat)
(pop)

; Theorem 2: fmt::parse_u64_base overflow-free unsigned check (`stdlib/fmt.k`):
; Exact 64-bit unsigned bitvector proof: cutoff = umax / b, cutlim = umax % b guarantees
; no 64-bit unsigned wraparound on (acc * b + d).
(push)
(declare-const b (_ BitVec 64))
(declare-const acc (_ BitVec 64))
(declare-const d (_ BitVec 64))
(define-fun umax () (_ BitVec 64) #xffffffffffffffff)
(assert (and (bvuge b (_ bv2 64)) (bvule b (_ bv36 64))))
(assert (bvult d b))
(define-fun cutoff () (_ BitVec 64) (bvudiv umax b))
(define-fun cutlim () (_ BitVec 64) (bvurem umax b))
(assert (or (bvult acc cutoff) (and (= acc cutoff) (bvule d cutlim))))
; Zero-extend to 128 bits and check exact value <= 2^64 - 1
(define-fun b128 () (_ BitVec 128) ((_ zero_extend 64) b))
(define-fun acc128 () (_ BitVec 128) ((_ zero_extend 64) acc))
(define-fun d128 () (_ BitVec 128) ((_ zero_extend 64) d))
(define-fun res128 () (_ BitVec 128) (bvadd (bvmul acc128 b128) d128))
(assert (bvugt res128 ((_ zero_extend 64) umax)))
(check-sat)
(pop)

; Theorem 3: io::reader_seek overflow-free range safety (`stdlib/io.k`):
; For len >= 0, base in [0, len], any signed offset, if guard
; `!(offset > 0 && base > len - offset) && !(offset < 0 && base < -offset)` holds,
; then `next = base + offset` never overflows i64 and stays strictly in [0, len].
(push)
(declare-const len Int)
(declare-const base Int)
(declare-const offset Int)
(define-fun I64_MAX () Int 9223372036854775807)
(assert (and (>= len 0) (<= len I64_MAX)))
(assert (and (>= base 0) (<= base len)))
(assert (not (and (> offset 0) (> base (- len offset)))))
(assert (not (and (< offset 0) (< base (- offset)))))
(define-fun nxt () Int (+ base offset))
(assert (or (< nxt 0) (> nxt len)))
(check-sat)
(pop)

; Theorem 4: collections.btree split & merge key-count invariants (`stdlib/collections/btree.k`):
; With T = 4 (MIN_KEYS = 3, MAX_KEYS = 7):
;  (a) Splitting a full node (n = 7) yields two nodes of size 3 and 3 plus 1 lifted median: 3 + 3 + 1 = 7, both in [3, 7].
;  (b) Merging two minimal children (n1 = 3, n2 = 3) with 1 parent separator yields 3 + 1 + 3 = 7 <= MAX_KEYS.
(push)
(declare-const t Int)
(assert (= t 4))
(define-fun min_k () Int (- t 1))
(define-fun max_k () Int (- (* 2 t) 1))
(define-fun split_left () Int min_k)
(define-fun split_right () Int min_k)
(define-fun merge_sz () Int (+ min_k 1 min_k))
(assert (or (not (= (+ split_left split_right 1) max_k))
            (< split_left min_k) (> split_left max_k)
            (< split_right min_k) (> split_right max_k)
            (not (= merge_sz max_k))))
(check-sat)
(pop)

; Theorem 5: rand::next_u64_bound exact zero-bias rejection threshold (`stdlib/rand.k`):
; For any bound B in [2, 2^64 - 1], threshold = (2^64 - B) mod B guarantees
; (2^64 - threshold) is an exact multiple of B (so every residue 0..B-1 occurs identically often).
(push)
(declare-const B Int)
(define-fun W () Int 18446744073709551616) ; 2^64
(assert (and (>= B 2) (< B W)))
(define-fun thr () Int (mod (- W B) B))
(assert (or (< thr 0) (>= thr B) (not (= (mod (- W thr) B) 0))))
(check-sat)
(pop)

; Theorem 6: time.tz TZif binary search interval invariant (`stdlib/time/tz.k`):
; Given sorted transition times t0 <= t1 <= t2 <= t3 and query x >= t0,
; the invariant `trans[lo] <= x && (hi == n || x < trans[hi])` at termination (lo + 1 == hi)
; guarantees `trans[lo] <= x` and either `lo == n - 1` or `x < trans[lo + 1]`.
(push)
(declare-const t0 Int)
(declare-const t1 Int)
(declare-const t2 Int)
(declare-const x Int)
(declare-const lo Int)
(declare-const hi Int)
(assert (and (<= t0 t1) (<= t1 t2) (>= x t0)))
(assert (and (>= lo 0) (<= lo 2) (= hi (+ lo 1))))
(assert (ite (= lo 0) (<= t0 x) (ite (= lo 1) (<= t1 x) (<= t2 x))))
(assert (ite (= hi 1) (< x t1) (ite (= hi 2) (< x t2) true)))
; Negation: lo is not the unique largest index with trans[lo] <= x
(assert (or (and (= lo 0) (<= t1 x))
            (and (= lo 1) (or (> t1 x) (<= t2 x)))
            (and (= lo 2) (> t2 x))))
(check-sat)
(pop)

; Theorem 7: sync::RwLock CAS mutual-exclusion transition soundness (`stdlib/sync.k`):
; From any valid state `s >= -1`, reader acquire (s >= 0 -> s + 1), reader release (s > 0 -> s - 1),
; writer acquire (s == 0 -> -1), and writer release (s == -1 -> 0) never produce s < -1 and never
; allow simultaneous readers and writer.
(push)
(declare-const s Int)
(declare-const s_next Int)
(assert (>= s (- 1)))
(assert (or (and (>= s 0) (= s_next (+ s 1)))
            (and (> s 0) (= s_next (- s 1)))
            (and (= s 0) (= s_next (- 1)))
            (and (= s (- 1)) (= s_next 0))))
(assert (< s_next (- 1)))
(check-sat)
(pop)

; Theorem 8: json.stream container depth stack bounds (`stdlib/json/stream.k`):
; For MAX_DEPTH = 64 and valid depth in [0, 64], pushing checks `depth < 64` (writes ctx[depth] in [0, 63]
; and yields depth' in [1, 64]), and popping checks `depth > 0` (reads ctx[depth - 1] in [0, 63]
; and yields depth' in [0, 63]).
(push)
(declare-const depth Int)
(define-fun MAX_D () Int 64)
(assert (and (>= depth 0) (<= depth MAX_D)))
(assert (or
    (and (< depth MAX_D) (or (< depth 0) (>= depth MAX_D) (< (+ depth 1) 0) (> (+ depth 1) MAX_D)))
    (and (> depth 0) (or (< (- depth 1) 0) (>= (- depth 1) MAX_D)))))
(check-sat)
(pop)
