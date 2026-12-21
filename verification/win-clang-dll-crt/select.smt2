; Formal model of Windows MSVC-ABI Clang dynamic UCRT flag selection
; (`src/k/build_driver.k:bd_flags_mask` bit 9 + `src/k/build_flags.k:sh_build_cflags`).
; Proves exact trigger equivalence, zero interference with non-Windows/MinGW/WASI/debug/coverage/MSVC,
; and mutual exclusion between GCC bit 8 (256) and Windows MSVC-ABI Clang bit 9 (512).
(set-logic QF_LIA)

(declare-const style_cc Bool)
(declare-const name_id Int) ; 0=cl, 1=gcc, 2=clang, 3=cc
(declare-const banner_fsf Bool)
(declare-const banner_kind Int) ; 0=cc, 1=gcc, 2=clang
(declare-const banner_target_win_msvc Bool)
(declare-const opt_level Int)
(declare-const debug Bool)
(declare-const lto Bool)
(declare-const wasi Bool)
(declare-const coverage Bool)

(assert (and (>= name_id 0) (<= name_id 3)))
(assert (and (>= banner_kind 0) (<= banner_kind 2)))
(assert (and (>= opt_level 0) (<= opt_level 3)))

; Model of bd_flags_mask bit 8 (confirmed GCC) and bit 9 (confirmed Windows MSVC-ABI Clang)
(define-fun bit8_gcc () Bool
  (and (= name_id 1) style_cc banner_fsf (= banner_kind 1)))

(define-fun bit9_win_msvc_clang () Bool
  (and (= name_id 2) style_cc banner_target_win_msvc (= banner_kind 2)))

; Model of sh_build_cflags emission of `-fms-runtime-lib=dll`
(define-fun emit_dll_crt () Bool
  (and style_cc (not debug) (not coverage) (not wasi) bit9_win_msvc_clang))

; Intended specification
(define-fun spec_dll_crt () Bool
  (and style_cc (= name_id 2) (= banner_kind 2) banner_target_win_msvc
       (not debug) (not coverage) (not wasi)))

; Property 1: Exact equivalence between implementation and specification.
(push)
(assert (distinct emit_dll_crt spec_dll_crt))
(check-sat) ; expect unsat
(pop)

; Property 2: Never emitted for MSVC, GCC, MinGW/non-MSVC target, WASI, debug, or coverage.
(push)
(assert (and emit_dll_crt
             (or (not style_cc) (= name_id 0) (= name_id 1) (= name_id 3)
                 (not banner_target_win_msvc) wasi debug coverage)))
(check-sat) ; expect unsat
(pop)

; Property 3: Bit 8 (GCC) and Bit 9 (Windows MSVC-ABI Clang) are mutually exclusive.
(push)
(assert (and bit8_gcc bit9_win_msvc_clang))
(check-sat) ; expect unsat
(pop)

; Cover 1: Positive release -O3 Windows MSVC-ABI Clang emits `-fms-runtime-lib=dll`.
(push)
(assert (and emit_dll_crt (= opt_level 3) lto))
(check-sat) ; expect sat
(pop)

; Cover 2: Positive release -O2 Windows MSVC-ABI Clang also emits `-fms-runtime-lib=dll`.
(push)
(assert (and emit_dll_crt (= opt_level 2) (not lto)))
(check-sat) ; expect sat
(pop)

; Cover 3: MinGW Clang (`banner_target_win_msvc = false`) does NOT emit `-fms-runtime-lib=dll`.
(push)
(assert (and style_cc (= name_id 2) (= banner_kind 2)
             (not banner_target_win_msvc) (not debug) (not coverage) (not wasi)
             (not emit_dll_crt)))
(check-sat) ; expect sat
(pop)
