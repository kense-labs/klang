# K Compiler Soundness & Verification Record

This document tracks the trusted computing base (TCB), formal soundness proofs,
red-team findings, and known boundaries of K's compiler-checked claims (`checkfree`,
`abortfree`, `prove(...)`, `k claims`, C `__restrict`, and build cache keys).

## 1. Trusted Computing Base (TCB) & Explicit Boundaries

- **Verified by the K compiler on every build**:
  - Static-root memory safety and lifetime checks (`src/k/compiler/tc_*.k`).
  - Difference-constraint bounds-check elimination (`bce_domain.k`, `bce_terms.k`, `bce.k`),
    enforcing `checkfree`, `abortfree`, and zero-overhead `prove(...)`.
  - Distinct concrete exact root non-aliasing (`RGF_EXACT` + `RGF_CONCRETE` + distinct positive `cls`,
    no globals/captures) for C `__restrict` emission.
- **Trusted / Assumed (explicitly surfaced in `k claims`)**:
  - Every reachable `extern` / dynamic FFI declaration is reported under `Assumed (FFI / external)`
    and can be gated in CI via `k claims --fail-on-assumed-ffi`.
  - Host C compiler (`clang`/`gcc`/`msvc`/TinyCC), OS kernel, and stack/heap resource limits
    (an `abortfree` function rules out bounds/slice/assert/pop/div-by-zero/abort/exit traps,
    not OS stack exhaustion).

## 2. Formal Verification Artifacts

Run all formal checks fail-closed with:

```sh
python3 verification/verify_all.py
```

| Artifact | Engine | Properties Proved | Planted Mutant Verified |
| :--- | :--- | :--- | :--- |
| `verification/bce_and_restrict.smt2` | Z3 (`ALL`) | Index bounds, slice bounds, `abortfree` signed division (`INT64_MIN/-1`), shift bounds, `move_from` equality, distinct concrete exact root `restrict` disjointness, V2 `requires` soundness, V4.1 binary-search midpoint & sum-congruence soundness, V3 `decreases` well-founded termination, V6 self-closing witness/mutant gate soundness, slice quantifier soundness, V7 Hoare loop induction soundness, and V8 modular interprocedural contract composition, McCarthy array `select`/`store` loop induction, & Euclidean bitwise/divmod soundness (16 theorems) | 10 planted mutants caught (`b != 0` alone, missing `rhs >= 0`, dropping `RGF_CONCRETE`, dropping unproved `requires` runtime guard, dropping `BCE_CCAP` sum overflow guard, dropping `decreases >= 0` lower bound, dropping `K_WITNESS` vacuity gate, dropping loop base case VC, dropping call-site `requires` check, forgetting to havoc mutated slice across loop) |
| `verification/ClaimsCacheProtocol.tla` | TLA+ TLC | `NoStaleCacheHit`, `NoSilentFFIBypass`, `AbortFreeImpliesNoKept`, `ReportingNeverHitsCache` | Dropping strictness from cache key violates `NoStaleCacheHit` |

## 3. Soundness Audit Ledger

| ID | Area | Finding | Status | Regression Test |
| :--- | :--- | :--- | :--- | :--- |
| S-001 | C `__restrict` & `distinct()` | Relying on `RGF_EXACT` + distinct `cls` without `RGF_CONCRETE` allowed aliasing across recursive/closure wrappers (`stack_alias_params.k`). | Fixed (`cg_frames.k`, `bce.k`) & proved via Z3 mutant | `test/codegen/stack_alias_params.k`, `verification/bce_and_restrict.smt2` |
| S-002 | `k claims` FFI audit | Small wrapper functions calling `extern` were inlined at `-O2`, hiding the wrapper's own `assumed_ffi` attribution. | Fixed (`bce.k` scans non-live spec bodies for `FNF_EXTERN`) | `test/claims_and_restrict.py` |
| S-003 | Cache invalidation | Reporting flags (`claims`, `--native-fallback-report`) must never read/poison executable caches; schema versioned (`cache-schema-v2`). | Fixed (`cli_main.k`) & model-checked via TLC | `test/diff_backends.py`, `verification/ClaimsCacheProtocol.tla` |
| S-004 | `abortfree` signed division | Proving `b != 0` alone still allows signed `INT64_MIN / -1` hardware trap. | Fixed (`bce_div_provably_safe` requires `b > 0 ∨ b <= -2 ∨ (b < 0 ∧ a >= 0)`) & proved via Z3 Theorem 3 + mutant | `test/diff_backends.py`, `verification/bce_and_restrict.smt2` |
| S-005 | `abortfree` transitive callees & limited/resize aborts | Out-of-line callees at `-O0`, `AK_LIMITED` `push`/`append`, and `resize(n < 0)` were not yet enforced under `abortfree`. | Fixed (`g_bce_af_owner` BFS + `B_PUSH`/`B_APPEND`/`B_RESIZE` checks in `bce.k`) | `test/diff_backends.py` |
| S-006 | V2 `ensures` out-of-line `var` param aliasing | Out-of-line `ensures` propagation must not substitute a mutable `var` parameter with its pre-call argument value, since `ensures` evaluates at return time. | Prevented (`bce_contract_arg_term` requires `!pm.is_var` and `bce_base_still_live(b)`) & `requires` soundness proved via Z3 Theorem 7 + mutant | `test/diff_backends.py`, `verification/bce_and_restrict.smt2` |
| S-007 | V4.1 `BceSum` overflow & shift soundness | Adding two unbounded `i64` variables can wrap negative; in-place `bce_shift_core` mutates a var without bumping gen. | Prevented (`BceSum` requires bounded operands within `[-BCE_CCAP, BCE_CCAP]`, drops shifted vars in `bce_shift_core`, Houdini loop fails closed if non-convergent) & proved via Z3 Theorems 8–9 + Mutant 5 | `test/diff_backends.py`, `verification/bce_and_restrict.smt2` |
| S-008 | V4.2 `struct invariant` mutation backdoor | Mutating a field through an untracked mutable reference (`w: W&`, `ws[i].lo = ...`) or `default(Pos)` could violate struct invariants if only struct literals were checked. | Prevented (checked on `NK_STRUCTLIT`, `B_DEFAULT`, and tracked field writes; untracked ref field mutation rejected; `const S&` param fields invalidated & re-assumed on calls/writes) | `test/diff_backends.py` |
| S-009 | V3 `total` / `K_ATTR_CONST` / `K_ATTR_PURE` soundness | C `__attribute__((const/pure))` is UB if a function traps, diverges, mutates memory, or reads hidden state. | Restricted strictly to `pure` + `total` (abort-free + well-founded termination) non-exported scalar-returning functions with no globals/captures/out-params; proved termination via Z3 Theorem 10 + mutant | `test/diff_backends.py`, `verification/bce_and_restrict.smt2` |
| S-010 | V5 `k verify` SMT-LIB2 overflow & modular soundness | Integer theory (`Int`) ignores 64-bit wraparound unless overflow is checked; single-call BCE specialization can mask invalid postconditions. | `k verify` checks `ensures` modularly over all inputs in `requires`, emits path-sensitive machine-integer range & division-by-zero obligations alongside postconditions, translates `sat` models back to K param names, and fails closed on `unknown`/unsupported constructs | `src/k/verify_smt.k`, `test/diff_backends.py` |
| S-011 | V6 Self-Closing Proof Loops (Zero-Dependency Pure-K Prover, Vacuity, Planted Mutants, Freeze, Replay, Rattle Specs) | Contradictory `requires` can prove arbitrary `ensures` vacuously (`false => P`); tautological `ensures` (`result == result`) cannot catch broken implementations; edits can silently weaken contracts or add FFI; requiring external Z3 adds install friction. | Default `--solver builtin` pure-K native prover (`src/k/verify_native.k`, exact `I128` arithmetic, polynomial normal form, SOS/quadratic discriminant, Fourier-Motzkin LIA, slice array congruence + quantifier E-matching, verified counterexamples; optional `--solver z3`), 3-phase `K_WITNESS`/`K_MUTANT`/`K_PROOF` fail-closed gate, SHA-256 cache, `--freeze`/`--check-freeze` `ESCAPE_HATCH` guard, `--emit-repro`/`--replay`, erased `spec fn`, `forall`/`exists`, `old(x)`, and `requires distinct(a, b)`; proved via Z3 Theorems 11–12 + Mutant 7 | `src/k/verify_native.k`, `src/k/verify_smt.k`, `test/diff_backends.py`, `verification/bce_and_restrict.smt2` |
| S-012 | V7 Inductive Loop Verification (`while`/`for` + `invariant` + `decreases` + `forall`) | Loops previously rejected by `k verify`; dropping base case or leaking exit facts into step VCs would permit unsound loop proofs. | Header `invariant` clauses on `while`/`for` (`ast.k`, `parser.k`, `clone.k`, `dump.k`, `tc_check.k`) with independent fail-closed Base / Preservation / Termination / Body-Safety / Exit Hoare VCs in both `--solver builtin` (with algebraic equality substitution, 2-var difference tightening, exact Skolemization & boundary-split E-matching) and `--solver z3`; proved via Z3 Theorem 13 + Mutant 8 | `src/k/verify_native.k`, `src/k/verify_smt.k`, `test/diff_backends.py`, `verification/bce_and_restrict.smt2` |
| S-013 | V8 Complete Native Formal Verification Self-Closure (Modular Calls, Nested Loops, Mutable Slices, Bitwise/DivMod, `assert`, Seamless `k run`, `--emit-bmc`) | Calling contracted functions, nested loops, in-place mutable slice writes (`xs[i] = v`), bitwise/shift/div/mod, and `assert(...)` previously returned `Unknown`; assuming `assert`/`callee ensures` before checking its own precondition would be circular; `k run`/`k build` previously rejected valid nonlinear `ensures` outside BCE's linear domain. | 32-variable `I128` polynomial engine, point-in-time Hoare safety VCs for `assert(...)` and modular call `requires` BEFORE assuming continuation/callee `ensures`, nested `loop_depth`-isolated Hoare VCs, McCarthy `select(store(a, i, v), j)` + slice loop havoc + void `ensures` + void planted-mutant check, Euclidean div/mod/shift/bitwise linearization, automatic fail-closed pure-K prover fallback for `ensures` in `k check`/`build`/`run`, `may_abort` attribution in `k claims` + freeze lock, and `--emit-bmc`/`--bmc` C11 CBMC harness; proved via Z3 Theorems 14–16 + Mutants 9–10 | `src/k/verify_native.k`, `src/k/verify_smt.k`, `src/k/selfhost.k`, `src/k/compiler/bce.k`, `test/diff_backends.py`, `test/claims_and_restrict.py`, `verification/bce_and_restrict.smt2` |
