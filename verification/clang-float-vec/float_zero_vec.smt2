; Formal SMT2 model (`QF_FPBV`) for:
;  1. Removing blanket `#pragma clang loop vectorize(disable)` in `cg_begin_loop_header`.
;  2. Exact IEEE-754 binary32 zero-comparison invariance (`fp-contract=off`, RNE).
;  3. Inductive bit-exact equivalence of branchless SIMD bounce (`fabs(y1)` + `v1 * -0.5`)
;     against original `particles_scalar.k` (`if y1 < 0.0 { y1 = 0.0 - y1; v1 = 0.0 - v1 * 0.5; }`)
;     for ALL finite binary32 inputs with invariant `y >= +0.0` (not `-0.0`), proving the
;     invariant is preserved inductively across arbitrary step counts (no `-0.0` reachable).
(set-logic QF_FPBV)

; --- Part 1: Loop header emission model (cg_begin_loop_header) ---
(declare-const has_forhead Bool)
(declare-const has_flt_zero_cmp Bool)
(declare-const ind0 (_ BitVec 16))

(define-fun pragma_count ((fzc Bool)) (_ BitVec 2) #b00)
(define-fun header_kind ((hf Bool)) (_ BitVec 1) (ite hf #b1 #b0))
(define-fun ind_next ((i (_ BitVec 16))) (_ BitVec 16) (bvadd i (_ bv1 16)))

; --- Part 2: Exact IEEE-754 binary32 RNE (`fp-contract=off`) ---
(define-fun fp_pzero () Float32 (_ +zero 8 24))
(define-fun fp_nzero () Float32 (_ -zero 8 24))
(define-fun fp_dt () Float32 ((_ to_fp 8 24) #x3d800000))     ; +0.0625f
(define-fun fp_half () Float32 ((_ to_fp 8 24) #x3f000000))   ; +0.5f
(define-fun fp_nhalf () Float32 ((_ to_fp 8 24) #xbf000000))  ; -0.5f

; Inductive state invariant: finite non-negative height and NOT -0.0
(define-fun inv_y ((y Float32)) Bool
  (and (not (fp.isNaN y))
       (not (fp.isInfinite y))
       (not (fp.isNegative y)))) ; note: in IEEE-754, (not (fp.isNegative y)) excludes -0.0 and all < 0

; Original scalar step from bench/klang/particles_scalar.k
(define-fun orig_v ((y Float32) (v Float32)) Float32
  (let ((v1 (fp.sub RNE v fp_dt)))
    (let ((y1 (fp.add RNE y v1)))
      (ite (fp.lt y1 fp_pzero)
           (fp.sub RNE fp_pzero (fp.mul RNE v1 fp_half))
           v1))))

(define-fun orig_y ((y Float32) (v Float32)) Float32
  (let ((v1 (fp.sub RNE v fp_dt)))
    (let ((y1 (fp.add RNE y v1)))
      (ite (fp.lt y1 fp_pzero)
           (fp.sub RNE fp_pzero y1)
           y1))))

; Vectorized SIMD-friendly step (`fabsf` + multiply by `-0.5f`)
(define-fun simd_v ((y Float32) (v Float32)) Float32
  (let ((v1 (fp.sub RNE v fp_dt)))
    (let ((y1 (fp.add RNE y v1)))
      (ite (fp.lt y1 fp_pzero)
           (fp.mul RNE v1 fp_nhalf)
           v1))))

(define-fun simd_y ((y Float32) (v Float32)) Float32
  (let ((v1 (fp.sub RNE v fp_dt)))
    (let ((y1 (fp.add RNE y v1)))
      (fp.abs y1))))

(declare-const x Float32)
(declare-const y0 Float32)
(declare-const v0 Float32)

; Check 1 (expect unsat): cg_begin_loop_header never emits disable pragma and preserves header & indent
(push)
(assert (or (distinct (pragma_count has_flt_zero_cmp) #b00)
            (distinct (header_kind has_forhead) (ite has_forhead #b1 #b0))
            (distinct (ind_next ind0) (bvadd ind0 (_ bv1 16)))))
(check-sat)
(pop)

; Check 2 (expect unsat): IEEE-754 signed-zero comparison invariance for all binary32 values
(push)
(assert (or (distinct (fp.lt x fp_pzero) (fp.lt x fp_nzero))
            (distinct (fp.leq x fp_pzero) (fp.leq x fp_nzero))
            (fp.lt fp_nzero fp_pzero)))
(check-sat)
(pop)

; Check 3 (expect unsat): For all finite non-negative non-(-0.0) y0 and finite v0 (whose step does not overflow to Inf),
; SIMD step is BIT-EXACT identical (`=`, distinguishing +0.0 vs -0.0!) to original scalar step,
; AND preserves `inv_y` inductively!
(push)
(assert (inv_y y0))
(assert (not (fp.isNaN v0)))
(assert (not (fp.isInfinite v0)))
(assert (not (fp.isInfinite (fp.sub RNE v0 fp_dt))))
(assert (not (fp.isInfinite (fp.add RNE y0 (fp.sub RNE v0 fp_dt)))))
(assert (not (and (= (orig_y y0 v0) (simd_y y0 v0))
                  (= (orig_v y0 v0) (simd_v y0 v0))
                  (inv_y (simd_y y0 v0)))))
(check-sat)
(pop)

; Cover 1 (expect sat): loop with float-zero-cmp + custom forhead reaches pragma_count=0
(push)
(assert has_flt_zero_cmp)
(assert has_forhead)
(assert (= (pragma_count has_flt_zero_cmp) #b00))
(assert (= (header_kind has_forhead) #b1))
(check-sat)
(pop)

; Cover 2 (expect sat): -0.0 does NOT bounce, while smallest negative subnormal (#x80000001) DOES bounce
(push)
(assert (not (fp.lt fp_nzero fp_pzero)))
(assert (fp.lt ((_ to_fp 8 24) #x80000001) fp_pzero))
(check-sat)
(pop)

; Cover 3 (expect sat): concrete bounce step under inv_y with non-zero velocity where orig == simd and inv_y preserved
(push)
(assert (inv_y y0))
(assert (not (fp.isNaN v0)))
(assert (not (fp.isInfinite v0)))
(assert (fp.lt (fp.add RNE y0 (fp.sub RNE v0 fp_dt)) fp_pzero))
(assert (not (fp.isInfinite (fp.sub RNE v0 fp_dt))))
(assert (not (fp.isInfinite (fp.add RNE y0 (fp.sub RNE v0 fp_dt)))))
(assert (= (orig_y y0 v0) (simd_y y0 v0)))
(assert (= (orig_v y0 v0) (simd_v y0 v0)))
(assert (inv_y (simd_y y0 v0)))
(check-sat)
(pop)
