# Enterprise GA Milestone 4 (Wave 15) Formal Verification

This directory documents the formal verification proofs for Enterprise GA Milestone 4 (100% pure K, zero C runtime additions):

1. `stdlib/crypto/rsa.k` — RFC 8017 RSA-2048/3072/4096 CIOS Montgomery `mod_exp`, constant-time `verify_pkcs1_v15_sha256`, and `verify_pss_sha256` (TLS 1.3 `rsa_pss_rsae_sha256` / OIDC `PS256`)
2. `stdlib/cache.k` — bounded TTL + byte-quota LRU cache (`TtlCache` with tombstone compaction) and zero-latency OS `Condvar`-backed `Singleflight` request coalescer
3. `stdlib/encoding/multipart.k` — RFC 7578 HTTP `multipart/form-data` boundary parser, streaming `Writer`, and DoS-bounded `parse_form`

## 1. Z3 SMT2 Proofs (`m4_proofs.smt2`)

Run with:
```bash
z3 verification/ga-m4/m4_proofs.smt2
```

All **8/8 theorems** prove **`unsat`** (zero counterexamples), and **8/8 planted mutants** are killed (`sat`):

| ID | Property | Target | Result |
|----|----------|--------|--------|
| T1 | PKCS#1 v1.5 `ps_len >= 8` & exact `2 + ps_len + 1 + 19 + 32 == k` (`k ∈ [62, 512]`) | `stdlib/crypto/rsa.k` | `unsat` (mutant killed) |
| T2 | RSA-PSS `em_off ∈ {0,1}`, `unused_bits ∈ [0,7]`, `db_len >= salt_len + 1`, `ps_len >= 0`, `db_len + 33 == em_len` | `stdlib/crypto/rsa.k` | `unsat` (mutant killed) |
| T3 | CIOS Montgomery multiply-accumulate `a*b + t + carry <= 2^64 - 1` & `next_carry <= 2^32 - 1` | `stdlib/crypto/rsa.k` | `unsat` (mutant killed) |
| T4 | Exact 32-bit bitvector proof: for ALL odd `n0 : (_ BitVec 32)`, 5 Newton-Raphson rounds give `n0 * n0inv ≡ -1 (mod 2^32)` | `stdlib/crypto/rsa.k` | `unsat` (mutant killed) |
| T5 | `TtlCache` `cache_put` strictly preserves `active <= max_entries` and `bytes_used <= max_bytes` | `stdlib/cache.k` | `unsat` (mutant killed) |
| T6 | `TtlCache` `drop_entry` preserves `active >= 0`, `bytes_used >= 0`, and empty-pool reclamation | `stdlib/cache.k` | `unsat` (mutant killed) |
| T7 | RFC 2046 boundary length `blen ∈ [1, 70]` implies `delim_len ∈ [3, 72]` | `stdlib/encoding/multipart.k` | `unsat` (mutant killed) |
| T8 | `parse_form` strict anti-DoS caps (`parts_len <= max_parts`, `total_bytes <= max_total_bytes`) | `stdlib/encoding/multipart.k` | `unsat` (mutant killed) |

## 2. TLA+ Safety Model (`specs/tla/CacheAndSingleflight.tla`)

Models both bounded `TtlCache` (`MAX_ENTRIES = 2`, `MAX_BYTES = 4`, `KEYS = {1,2,3}`) and concurrent `Singleflight` (`WORKERS = {1,2,3}`, `idle`/`leader`/`waiting`/`done`).

- **Invariants**: `TypeOK`, `CacheBounded`, `CacheAccountingExact`, `SingleflightAtMostOneLeader`, `SingleflightSingleLoad`, `SingleflightNoPrematureFollowerDone`
- **Exhaustive state-space check (isomorphic Python BFS verifier — local host has no JDK for `tlc2.TLC`)**:
  - **992 distinct states**, **9,280 transitions**, **8/8 actions covered**, **0 violations**
  - **4/4 planted mutants killed** (`M1_OVER_ENTRIES`, `M2_BAD_BYTES`, `M3_TWO_LEADERS`, `M4_EARLY_WAKE`)
