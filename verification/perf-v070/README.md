# Formal Verification — Klang v0.7.0 First-Principles Compiler & Stdlib Suite

This directory verifies the soundness and bounded safety of the v0.7.0 compiler, AArch64 native backend, BCE loop-break lattice, cryptography, time formatting, X.509v3 extension checks, and runtime file-copy fixes.

## 1. Z3 SMT2 Proofs (`v070_proofs.smt2`)

Run:
```sh
z3 verification/perf-v070/v070_proofs.smt2
```

All 6 theorems return `unsat` (zero counterexamples across the entire bit-vector domain):
1. **AArch64 narrow-integer shift masking (`mc_lower.k`)**: `s & 7 == s urem 8` and `s & 15 == s urem 16` for all 32-bit shift counts.
2. **`INT64_MIN` negation guard (`mc_arm64.k`)**: `a64_add_off` and `a64_cmp_imm_signed` reject `INT64_MIN` from immediate encoding and guarantee `1 <= -off <= 4095` whenever the negative-immediate branch is taken.
3. **BCE `NK_LOOPEXPR` break-exit lattice meet (`bce_domain.k`, `bce.k`)**: every bound retained by the break-exit meet holds on all post-loop executions.
4. **64-bit timestamp bounds guard (`stdlib/time.k`)**: `UNIX_MIN_0000..UNIX_MAX_9999` and `UNIX_MIN_1950..UNIX_MAX_2049` preclude `i32` year truncation wraparound.
5. **X.509v3 RFC 5280 §4.2 fail-closed extension acceptance (`stdlib/tls.k`)**: no unrecognized critical extension and no duplicate BasicConstraints/SAN extension can ever be accepted.
6. **FIPS 186-5 Appendix A.2.2 constant-time P-256 keygen (`stdlib/crypto.k`)**: for all 384-bit uniform inputs, `(raw mod (n - 1)) + 1` is strictly in `[1, n - 1]`.

## 2. CBMC Bounded Model Checking & Planted Mutants (`verify_v070.c`)

Run clean check:
```sh
cbmc verification/perf-v070/verify_v070.c --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check --unwind 66
```

Run planted mutants (each MUST FAIL — 4/4 killed):
```sh
cbmc -DMUTANT_FE_SQ_CARRY=1 verification/perf-v070/verify_v070.c --unwind 66
cbmc -DMUTANT_CYCLE_BUDGET=1 verification/perf-v070/verify_v070.c --unwind 66
cbmc -DMUTANT_FIXUP_RANGE=1 verification/perf-v070/verify_v070.c --unwind 66
cbmc -DMUTANT_GHASH_POLY=1 verification/perf-v070/verify_v070.c --unwind 66
```

## 3. Verified Run Results (Apple M6 / macOS arm64)

- **Z3 (`v070_proofs.smt2`)**: `6/6 unsat` (`26 ms`).
- **CBMC 6.11.0 (`verify_v070.c`)**: `0 of 94 failed — VERIFICATION SUCCESSFUL`; `4/4` planted mutants killed.
- **Regression Formal Suites**: `v060_proofs.smt2` (`4/4 unsat`), `verify_v060.c` (`0 of 56 failed`), `verify_scope_exhaustive.c` (`1554 schedules, 0 leaks, 0 UAF, cap exact`), and all 15 TLA+ specs (`16` TLC runs) PASS.
- **Paired Benchmarks vs Extreme Rust (`rustc 1.98.1`, `opt-level=3, lto=fat, codegen-units=1, panic=abort, -C target-cpu=native`, 7 pairs × 20 workloads)**:
  - Overall (all 20 workloads): **`1.240x`** `[1.223, 1.258]` (`--first k`) / **`1.227x`** `[1.211, 1.243]` (`--first rust`)
  - Matched score: **`1.125x`** / **`1.124x`**
  - Idiomatic holdout (`sexp-owned`): **`1.408x`** / **`1.395x`**
  - Idiomatic score: **`1.867x`** / **`1.882x`**
