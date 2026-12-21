# Enterprise GA Milestone 5 (Wave 16) Formal Verification

This directory documents the formal verification proofs for Enterprise GA Milestone 5 (100% pure K, zero C runtime additions):

1. `stdlib/crypto/x509.k` — RFC 5280 X.509 v3 DER/PEM certificate parser, UTCTime/GeneralizedTime validity verification, RFC 6125 strict wildcard hostname matching, and multi-algorithm issuer signature verification (RSA-SHA256, ECDSA-P256-SHA256, Ed25519)
2. `stdlib/jwt.k` — asymmetric enterprise OIDC/JWS algorithms (`RS256`, `PS256`, `ES256`, `EdDSA`) + RFC 7518 `der_ecdsa_to_raw64`
3. `stdlib/resilience.k` — `CircuitBreaker` FSM (`Closed`/`Open`/`HalfOpen`), overflow-safe `backoff_delay_ms` with deterministic full jitter, and Envoy-style `RetryBudget`

## 1. Z3 SMT2 Proofs (`m5_proofs.smt2`)

Run with:
```bash
z3 verification/ga-m5/m5_proofs.smt2
```

All **8/8 theorems** prove **`unsat`** (zero counterexamples), and **8/8 planted mutants** are killed (`sat`):

| ID | Property | Target | Result |
|----|----------|--------|--------|
| T1 | RFC 5280 §4.1.2.5.1 UTCTime 2-digit year pivot maps `[0, 99]` into `[1950, 2049]` | `stdlib/crypto/x509.k` | `unsat` (mutant killed) |
| T2 | X.509 validity window soundness (`not_before <= not_after`) | `stdlib/crypto/x509.k` | `unsat` (mutant killed) |
| T3 | RFC 6125 wildcard suffix inner-dot requirement implies `suf_len >= 4` (blocks `*.com`) | `stdlib/crypto/x509.k` | `unsat` (mutant killed) |
| T4 | RFC 7518 `der_ecdsa_to_raw64` slice copy stays strictly in `[0, 63]` | `stdlib/jwt.k` | `unsat` (mutant killed) |
| T5 | `backoff_delay_ms` doubling step never overflows `i64` and stays in `[cap, max_ms]` | `stdlib/resilience.k` | `unsat` (mutant killed) |
| T6 | `backoff_delay_ms` full jitter stays bounded in `[0, cap] <= max_ms` | `stdlib/resilience.k` | `unsat` (mutant killed) |
| T7 | `CircuitBreaker` half-open probe admission never exceeds `half_open_max` | `stdlib/resilience.k` | `unsat` (mutant killed) |
| T8 | `RetryBudget` deposit & withdraw strictly preserve `0 <= tokens <= max_tokens` | `stdlib/resilience.k` | `unsat` (mutant killed) |

## 2. TLA+ Safety Model (`specs/tla/CircuitBreakerAndBudget.tla`)

Models `CircuitBreaker` (`CLOSED`/`OPEN`/`HALF_OPEN`, `FAIL_THRESHOLD = 2`, `HALF_OPEN_MAX = 2`) and `RetryBudget` (`MAX_TOKENS = 4`, `DEPOSIT = 1`, `WITHDRAW = 2`).

- **Invariants**: `TypeOK`, `ClosedFailsBelowThreshold`, `NonHalfOpenZeroProbes`, `HalfOpenProbesBounded`, `BudgetTokensBounded`
- **Exhaustive state-space check (isomorphic Python BFS verifier — local host has no JDK for `tlc2.TLC`)**:
  - **30 distinct states**, **133 transitions**, **9/9 actions covered**, **0 violations**
  - **4/4 planted mutants killed** (`M1_NEVER_OPEN`, `M2_PROBE_OVERFLOW`, `M3_LEAK_PROBES`, `M4_UNCLAMPED_DEPOSIT`)
