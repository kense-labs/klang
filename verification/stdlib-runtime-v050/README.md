# Formal Verification & Bounded Model Checking — K `v0.5.0` Stdlib & Runtime Primitives

This directory holds reproducible formal proofs and bounded model checks covering the critical arithmetic, calendar, constant-time, and dynamic concurrency primitives added in `v0.5.0`.

## Summary of Verified Properties

| Artifact | Engine | Scope / Bound | Verified Invariants | Planted Mutants |
| :--- | :--- | :--- | :--- | :--- |
| [`mul_wide.smt2`](mul_wide.smt2) | Z3 (`QF_NIA`) | All 64-bit unsigned pairs `(a, b) ∈ [0, 2^64-1]^2` | Exact equivalence of 32-bit portable `k_mul_wide_u64` fallback to true `a * b` in 128-bit arithmetic; zero 64-bit overflow in intermediate `mid` and `hi` limbs | 1/1 killed (`sat`) |
| [`utc_bijection.smt2`](utc_bijection.smt2) | Z3 (`QF_LIA`) | All timestamps `sec ∈ [-62167219200, 253402300799]` (years `0000`–`9999`, incl. leap years, `2000`, `2038+`, `2100`) | Exact bijection `utc_to_unix(unix_to_utc(sec)) == sec`, valid Gregorian `(year, month, day, hour, minute, second, weekday)` bounds, leap-year exactness | 2/2 killed (`sat`) |
| [`verify.c`](verify.c) (`verify_wide_arith`) | CBMC 6.11.0 | All 64-bit `(a, b, cin)` | Exact 128-bit identities for `add_carry_u64` and `sub_borrow_u64`, carry/borrow `∈ {0, 1}`, zero UB/overflow | 2/2 killed (`MUTANT_ADD_CARRY`, `MUTANT_SUB_BORROW`) |
| [`verify.c`](verify.c) (`verify_ct_prims`) | CBMC 6.11.0 | All `cond, a, b : u64` and all byte slices of length `0..8` | Functional equivalence of branchless `ct_select_u64` and `ct_eq`, full bounds & pointer safety | 1/1 killed (`MUTANT_CT_SELECT`) |
| [`verify_scope_exhaustive.c`](verify_scope_exhaustive.c) | Clang ASan + UBSan (+ LSan on Linux) | Exhaustive **1,554** interleavings (`cap ∈ 1..3`, `spawns ∈ 0..3`, `polls_left ∈ 0..2`, mid-spawn `step()`, normal drain vs early `shutdown`) directly against [`src/runtime/runtime_tasks.h`](../../src/runtime/runtime_tasks.h) | Concurrency cap (`scope.count <= cap`), zero use-after-free, zero memory leaks, exactly-once `finish` delivery for every spawned task | 1/1 killed (`MUTANT_CAP`) |

## Reproduce

```sh
# 1. Z3 SMT2 proofs
z3 verification/stdlib-runtime-v050/mul_wide.smt2
z3 verification/stdlib-runtime-v050/utc_bijection.smt2

# 2. CBMC bounded model checking + planted mutants
cd verification/stdlib-runtime-v050
cbmc verify.c --function verify_wide_arith --bounds-check --pointer-check --signed-overflow-check --div-by-zero-check --slice-formula
cbmc verify.c --function verify_ct_prims --bounds-check --pointer-check --signed-overflow-check --unwind 9 --unwinding-assertions --slice-formula

# 3. Exhaustive runtime_tasks.h dynamic scope lifecycle check under ASan + UBSan
clang -std=c11 -O1 -g -fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=all \
  verify_scope_exhaustive.c -o /tmp/verify_scope_ex && /tmp/verify_scope_ex
```
