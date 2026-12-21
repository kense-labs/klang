# Enterprise GA Milestone 7 (Wave 18) Formal Verification

This directory documents the formal verification proofs for Enterprise GA Milestone 7 (100% pure K, zero C runtime additions) — Fluent UFCS Builder Chaining APIs with Sticky-Error Monotonicity across `stdlib/http/cors.k`, `stdlib/encoding/multipart.k`, `stdlib/cache.k`, `stdlib/resilience.k`, and `stdlib/errors.k`.

## 1. Z3 SMT2 Proofs (`m7_proofs.smt2`)

Run with:
```bash
z3 verification/ga-m7/m7_proofs.smt2
```

All **6/6 theorems** prove **`unsat`**, and **6/6 planted mutants** are killed (`sat`):

| ID | Property | Target | Result |
|----|----------|--------|--------|
| T1 | `CorsPolicy` sticky `has_err` monotonicity across fluent setters | `stdlib/http/cors.k` | `unsat` (mutant killed) |
| T2 | `CorsPolicy::policy_validate` rejects any policy with `has_err == true` | `stdlib/http/cors.k` | `unsat` (mutant killed) |
| T3 | `multipart::Writer` sticky `has_err` monotonicity across `field`/`file` | `stdlib/encoding/multipart.k` | `unsat` (mutant killed) |
| T4 | `multipart::Writer::finish` never marks a failed builder as `finished` | `stdlib/encoding/multipart.k` | `unsat` (mutant killed) |
| T5 | `TtlCache` fluent `set()` strictly preserves `active <= max_entries` and `bytes <= max_bytes` | `stdlib/cache.k` | `unsat` (mutant killed) |
| T6 | `RetryBudget` fluent `deposit()` & `try_retry()` preserve `0 <= tokens <= max_tokens` | `stdlib/resilience.k` | `unsat` (mutant killed) |

## 2. TLA+ Model Checking (`tlc2.TLC` on OpenJDK 21)

Verified with real **`tlc2.TLC`** (deadlock check ON, 0 queue left, 100% action coverage):

| Spec | Distinct States | Generated | Depth | Verdict |
|------|----------------:|----------:|------:|---------|
| `specs/tla/FluentStickyError.tla` | 15 | 44 | 6 | `PASS` (4/4 actions, 2/2 TLC mutants killed) |
| `specs/tla/CacheAndSingleflight.tla` | 992 | 9,281 | 8 | `PASS` (8/8 actions) |
| `specs/tla/CircuitBreakerAndBudget.tla` | 30 | 134 | 9 | `PASS` (9/9 actions) |
| `specs/tla/JsonPatchAndCors.tla` | 496 | 32,529 | 13 | `PASS` (5/5 actions) |
