; Formal model of `-fno-trapping-math` emission in `src/k/build_flags.k:sh_build_cflags`.
; Verifies exact predicate equivalence, exclusion of MSVC/WASI/debug/coverage/opt<3,
; and reachability of key paths (cover checks).
(set-logic QF_LIA)

(define-fun emit-ntm ((is_msvc Bool) (debug Bool) (coverage Bool) (wasi Bool) (opt Int)) Bool
  (and (not is_msvc) (not debug) (not coverage) (not wasi) (>= opt 3)))

(define-fun impl-ntm ((is_msvc Bool) (debug Bool) (coverage Bool) (wasi Bool) (opt Int)) Bool
  (ite is_msvc
       false
       (ite (or debug coverage)
            false
            (ite (>= opt 3)
                 (not wasi)
                 false))))

(declare-const is_msvc Bool)
(declare-const debug Bool)
(declare-const coverage Bool)
(declare-const wasi Bool)
(declare-const opt Int)

; Check 1 (expect unsat): Implementation matches exact specification for all inputs
(push)
(assert (and (>= opt 0) (<= opt 3)))
(assert (distinct (impl-ntm is_msvc debug coverage wasi opt)
                  (emit-ntm is_msvc debug coverage wasi opt)))
(check-sat)
(pop)

; Check 2 (expect unsat): Never emitted for MSVC, WASI, debug, coverage, or opt < 3
(push)
(assert (and (>= opt 0) (<= opt 3)))
(assert (or is_msvc wasi debug coverage (< opt 3)))
(assert (impl-ntm is_msvc debug coverage wasi opt))
(check-sat)
(pop)

; Cover 1 (expect sat): Native GCC/Clang -O3 emits -fno-trapping-math
(push)
(assert (and (not is_msvc) (not debug) (not coverage) (not wasi) (= opt 3)))
(assert (impl-ntm is_msvc debug coverage wasi opt))
(check-sat)
(pop)

; Cover 2 (expect sat): WASI -O3 excludes -fno-trapping-math
(push)
(assert (and (not is_msvc) (not debug) (not coverage) wasi (= opt 3)))
(assert (not (impl-ntm is_msvc debug coverage wasi opt)))
(check-sat)
(pop)

; Cover 3 (expect sat): MSVC -O3 excludes -fno-trapping-math
(push)
(assert (and is_msvc (not debug) (not coverage) (not wasi) (= opt 3)))
(assert (not (impl-ntm is_msvc debug coverage wasi opt)))
(check-sat)
(pop)
