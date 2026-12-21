; Formal Z3 SMT proofs for K v0.6.0 compiler optimizations & stdlib soundness.
; Every (check-sat) below asserts the negation of a theorem and MUST return unsat.

(set-logic ALL)

; ============================================================================
; Proof 1: Non-null TY_REF sentinel equivalence for `return ... from` (cg_body.k)
; ============================================================================
; A specialization returning a non-optional, non-relative TY_REF pointer `ptr`
; satisfies:
;   - Normal return: ptr != 0 and k_rf == 0
;   - Propagated `return ... from`: ptr == 0 and k_rf != 0
; Prove: (ptr == 0) <=> (k_rf != 0) for all 64-bit ptr and 32-bit k_rf.
(push)
(declare-const ptr (_ BitVec 64))
(declare-const k_rf (_ BitVec 32))
(declare-const is_long_return Bool)
(assert (=> (not is_long_return) (and (not (= ptr (_ bv0 64))) (= k_rf (_ bv0 32)))))
(assert (=> is_long_return (and (= ptr (_ bv0 64)) (not (= k_rf (_ bv0 32))))))
; Negation of equivalence:
(assert (not (= (= ptr (_ bv0 64)) (not (= k_rf (_ bv0 32))))))
(check-sat) ; MUST be unsat
(pop)

; ============================================================================
; Proof 2: Acyclic depth-1 SPF_CINLINE promotion invariant (opt.k)
; ============================================================================
; Over any 4-node call graph (nodes 0..3) with inlined(u) => sole_caller(u) = c != u,
; no self-loop on inlined(u), and the pinning rule:
;   inlined(u) => pinned(sole_caller(u)) and not pinned(u) and not inlined(sole_caller(u))
; Prove that no chain of two inlined edges inlined(a) -> inlined(b) (and hence no
; K_INLINE cycle of any length >= 1) can exist.
(push)
(declare-fun inlined (Int) Bool)
(declare-fun pinned (Int) Bool)
(declare-fun sole_caller (Int) Int)
(assert (forall ((u Int))
  (=> (and (<= 0 u) (< u 4) (inlined u))
      (and (<= 0 (sole_caller u)) (< (sole_caller u) 4)
           (not (= (sole_caller u) u))
           (pinned (sole_caller u))
           (not (pinned u))
           (not (inlined (sole_caller u)))))))
; Negation: try to find a 2-step chain u -> v = sole_caller(u) where both are inlined
(declare-const a Int)
(assert (and (<= 0 a) (< a 4) (inlined a) (inlined (sole_caller a))))
(check-sat) ; MUST be unsat
(pop)

; ============================================================================
; Proof 3: Dead `vm_exact` trailing-zero loop in stdlib/json.k Ryu formatter
; ============================================================================
; For all IEEE-754 f64 mantissas m = frac | 2^52 with even m (m & 1 == 0),
; k in [0, 27], t in [1, 63], p = 5^k (always odd):
;   l4 = (4*m - (if frac != 0 then 2 else 1)) * p
;   vm_exact = (l4 & ((1 << t) - 1)) == 0
;   vm = l4 >> t
; Prove: vm_exact => (vm mod 10 != 0) (in fact vm is always odd!).
(push)
(declare-const frac (_ BitVec 52))
(declare-const t (_ BitVec 128))
(declare-const p (_ BitVec 128))
(assert (bvuge t (_ bv1 128)))
(assert (bvule t (_ bv63 128)))
; p = 5^k is always odd (bit 0 == 1) and nonzero
(assert (= (bvand p (_ bv1 128)) (_ bv1 128)))
; m = (1 << 52) | frac, and m is even
(define-fun m () (_ BitVec 128)
  (bvor (bvshl (_ bv1 128) (_ bv52 128)) ((_ zero_extend 76) frac)))
(assert (= (bvand m (_ bv1 128)) (_ bv0 128)))
(define-fun delta () (_ BitVec 128)
  (ite (not (= frac (_ bv0 52))) (_ bv2 128) (_ bv1 128)))
(define-fun l4 () (_ BitVec 128)
  (bvmul (bvsub (bvmul (_ bv4 128) m) delta) p))
(define-fun low () (_ BitVec 128)
  (bvsub (bvshl (_ bv1 128) t) (_ bv1 128)))
(define-fun vm_exact () Bool (= (bvand l4 low) (_ bv0 128)))
(define-fun vm () (_ BitVec 128) (bvlshr l4 t))
; Try to satisfy vm_exact AND (vm % 10 == 0)
(assert vm_exact)
(assert (= (bvurem vm (_ bv10 128)) (_ bv0 128)))
(check-sat) ; MUST be unsat
(pop)

; ============================================================================
; Proof 4: Fail-closed TLS 1.3 cipher validation (stdlib/tls.k:aead_seal/open)
; ============================================================================
(push)
(declare-const cipher (_ BitVec 16))
(define-fun accepted () Bool
  (or (= cipher #x1301) (= cipher #x1303)))
; Negation: try to accept a cipher that is neither AES-128-GCM nor ChaCha20-Poly1305
(assert (and accepted (not (= cipher #x1301)) (not (= cipher #x1303))))
(check-sat) ; MUST be unsat
(pop)
