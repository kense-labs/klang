# Enterprise GA Milestone 6 (Wave 17) Formal Verification

This directory documents the formal verification proofs for Enterprise GA Milestone 6 (100% pure K, zero C runtime additions):

1. `stdlib/encoding/jwk.k` — RFC 7517 JWK / JWKS parser (`RSA`, `EC P-256`, `OKP Ed25519`), `kid` key selector, and zero-trust OIDC JWT verification (`RS256` / `PS256` / `ES256` / `EdDSA`)
2. `stdlib/json/patch.k` — RFC 7396 JSON Merge Patch (`merge_patch`) and atomic RFC 6902 JSON Patch (`apply_patch`: `add`, `remove`, `replace`, `move`, `copy`, `test`)
3. `stdlib/http/cors.k` — Fetch-spec CORS policy validator, preflight/request evaluator, and HTTP response header formatter

## 1. Z3 SMT2 Proofs (`m6_proofs.smt2`)

Run with:
```bash
z3 verification/ga-m6/m6_proofs.smt2
```

All **8/8 theorems** prove **`unsat`** (zero counterexamples), and **8/8 planted mutants** are killed (`sat`):

| ID | Property | Target | Result |
|----|----------|--------|--------|
| T1 | JWKS `parse_jwks` strictly enforces `keys_len <= max_keys` | `stdlib/encoding/jwk.k` | `unsat` (mutant killed) |
| T2 | EC P-256 JWK uncompressed SEC1 length `1 + 32 + 32 == 65` | `stdlib/encoding/jwk.k` | `unsat` (mutant killed) |
| T3 | JWK `verify_jwt` eliminates cross-family `kty` ↔ `alg` confusion | `stdlib/encoding/jwk.k` | `unsat` (mutant killed) |
| T4 | RFC 7396 `merge_rec` recursion depth stays strictly bounded by `max_depth` | `stdlib/json/patch.k` | `unsat` (mutant killed) |
| T5 | RFC 6902 `apply_patch` strictly enforces executed `ops <= max_ops` | `stdlib/json/patch.k` | `unsat` (mutant killed) |
| T6 | RFC 6902 `arr_insert` index bounds `0 <= idx <= n` yield `n' = n + 1 >= 1` | `stdlib/json/patch.k` | `unsat` (mutant killed) |
| T7 | CORS `policy_validate` strictly forbids wildcard `*` + `allow_credentials = true` | `stdlib/http/cors.k` | `unsat` (mutant killed) |
| T8 | CORS preflight approval requires valid policy, origin, method, and headers | `stdlib/http/cors.k` | `unsat` (mutant killed) |

## 2. TLA+ Safety Model (`specs/tla/JsonPatchAndCors.tla`)

Models atomic RFC 6902 patch staging (`MAX_OPS = 3`, rollback-on-failure) and Fetch-spec CORS policy evaluation.

- **Invariants**: `TypeOK`, `PatchOpsBounded`, `PatchCommitRequiresAtLeastOneOp`, `CorsNoWildcardWithCredentials`, `CorsPreflightSound`, `CorsDisallowedEmitsNothing`
- **Exhaustive state-space check (isomorphic Python BFS verifier — local host has no JDK for `tlc2.TLC`)**:
  - **496 distinct states**, **32,528 transitions**, **5/5 actions covered**, **0 violations**
  - **4/4 planted mutants killed** (`M1_OVER_OPS`, `M2_EMPTY_COMMIT`, `M3_WILDCARD_CREDS`, `M4_SKIP_HDRS`)
