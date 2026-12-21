; QF_BV inductive step equivalence model for bench/klang/sexp_inline.k
; Verifies over full 8-bit bytes and 64-bit bitvectors:
;  1. Unsigned byte subtraction digit test `(ch - '0') <= 9` equals `'0' <= ch <= '9'`.
;  2. Fast-path delimiter guard `b <= ')' && (b == ' ' || b == '(' || b == ')')` equals `b in {' ', '(', ')'}`.
;  3. Step homomorphism for tail-recursive sibling walk `walk_chain(c, p, acc)`:
;     For EVERY node variant (Null, Sym, Num, List with arbitrary nested child sum `val`),
;     `tail-step(t, val, p, acc0) = bvadd(acc0, node-val(t, val, p))` over all 64-bit bitvectors.
;     Combined with associativity of modular addition (Z / 2^64 Z) and base case Null -> acc0,
;     this proves `walk_chain(c, p, acc0) = acc0 + orig_walk_chain(c, p)` for all list lengths.
(set-logic QF_BV)

(define-fun is-digit-orig ((c (_ BitVec 8))) Bool
  (and (bvuge c #x30) (bvule c #x39)))

(define-fun is-digit-opt ((c (_ BitVec 8))) Bool
  (bvule (bvsub c #x30) #x09))

(define-fun is-delim-orig ((b (_ BitVec 8))) Bool
  (or (= b #x20) (= b #x28) (= b #x29)))

(define-fun is-delim-opt ((b (_ BitVec 8))) Bool
  (and (bvule b #x29) (or (= b #x20) (= b #x28) (= b #x29))))

; Node tags: 0 = Null, 1 = Sym, 2 = Num, 3 = List
(define-fun node-val ((t (_ BitVec 2)) (val (_ BitVec 64)) (p (_ BitVec 64))) (_ BitVec 64)
  (ite (= t #b01) (bvadd val p)
  (ite (= t #b10) (bvxor val p)
  (ite (= t #b11) (bvadd #x0000000000000001 val)
       #x0000000000000000))))

; One tail-recursive step matching siblings(Sym/Num/List, p, acc)
(define-fun tail-step ((t (_ BitVec 2)) (val (_ BitVec 64)) (p (_ BitVec 64)) (acc (_ BitVec 64))) (_ BitVec 64)
  (ite (= t #b01) (bvadd acc (bvadd val p))
  (ite (= t #b10) (bvadd acc (bvxor val p))
  (ite (= t #b11) (bvadd acc (bvadd #x0000000000000001 val))
       acc))))

(declare-const ch (_ BitVec 8))
(declare-const b (_ BitVec 8))
(declare-const t (_ BitVec 2))
(declare-const val (_ BitVec 64))
(declare-const p (_ BitVec 64))
(declare-const acc0 (_ BitVec 64))

; Check 1: digit classification equivalence over all 256 bytes (expect unsat)
(push)
(assert (not (= (is-digit-orig ch) (is-digit-opt ch))))
(check-sat)
(pop)

; Check 2: delimiter guard equivalence over all 256 bytes (expect unsat)
(push)
(assert (not (= (is-delim-orig b) (is-delim-opt b))))
(check-sat)
(pop)

; Check 3: tail-step homomorphism over all 4 variants and all 64-bit values (expect unsat)
(push)
(assert (not (= (tail-step t val p acc0) (bvadd acc0 (node-val t val p)))))
(check-sat)
(pop)

; Cover 1: wrapping byte '/' (#x2f) below '0' is rejected, '9' (#x39) accepted (expect sat)
(push)
(assert (= ch #x2f))
(assert (not (is-digit-opt ch)))
(assert (is-digit-opt #x39))
(check-sat)
(pop)

; Cover 2: non-delimiter byte '!' (#x21 <= ')') is not falsely stopped; ')' IS stopped (expect sat)
(push)
(assert (= b #x21))
(assert (not (is-delim-opt b)))
(assert (is-delim-opt #x29))
(check-sat)
(pop)

; Cover 3: non-trivial List step with non-zero acc0, val, and p=3 (expect sat)
(push)
(assert (= t #b11))
(assert (= p #x0000000000000003))
(assert (not (= acc0 #x0000000000000000)))
(assert (not (= val #x0000000000000000)))
(assert (= (tail-step t val p acc0) (bvadd acc0 (node-val t val p))))
(check-sat)
(pop)
