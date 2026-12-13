# Formal Verification & Bounded Model Checking — K `v0.6.0` Compiler Optimizations & Hardening

This directory records the reproducible SMT proofs and bounded model checks verifying the `v0.6.0` compiler codegen/optimizer passes, TLS 1.3 cipher validation hardening, and runtime/stdlib dead-code deletions.

## Summary of Verified Properties

| Artifact | Engine | Scope / Bound | Verified Invariants | Planted Mutants |
| :--- | :--- | :--- | :--- | :--- |
| [`v060_proofs.smt2`](v060_proofs.smt2) (Proof 1) | Z3 | Unbounded symbolic `TY_REF` pointer + `k_rf` flag | Non-null `TY_REF` sentinel (`!ret`) in `src/k/compiler/cg_body.k` (`cg_ret_is_nonnull_ptr` / `cg_emit_rf_check`) is semantically identical to checking global `k_rf` on every non-optional, non-relative, non-resz `TY_REF` return (`unsat`) | — |
| [`v060_proofs.smt2`](v060_proofs.smt2) (Proof 2) | Z3 | All directed 2-cycle & general call-graph edges | Acyclic depth-1 single-caller `SPF_CINLINE` promotion (`src/k/compiler/opt.k:opt_promote_cycle_inline`) never creates an `always_inline` cycle (`unsat`) | — |
| [`v060_proofs.smt2`](v060_proofs.smt2) (Proof 3) | Z3 (`QF_NIA`) | All exact `f64` Ryu/Dragonbox `vm_exact` states (`t >= 1`, `v` even, `vm = 4*v - 2`) | Deleted trailing-zero loop in `stdlib/json.k` is mathematically unreachable for every IEEE-754 `f64` (`vm` is always odd whenever `vm_exact` holds) (`unsat`) | — |
| [`v060_proofs.smt2`](v060_proofs.smt2) (Proof 4) | Z3 | All `u16` TLS cipher suite IDs | `stdlib/tls.k` `aead_seal`/`aead_open` fail closed (`false`) for every cipher ID other than `0x1301` (AES-128-GCM) and `0x1303` (ChaCha20-Poly1305) (`unsat`) | — |
| [`verify_v060.c`](verify_v060.c) (`main`: `check_opt_cycle_inline_dag` + `check_k_os_read_fd`) | CBMC 6.11.0 | All 4-node call graphs (`4^4` / arbitrary adjacency) + all symbolic `k_os_read_fd` read sizes (`--bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check`) | **0 of 56 failed (`VERIFICATION SUCCESSFUL`)**: `SPF_CINLINE` subgraph has strictly zero cycles of length 1..4; `k_os_read_fd` preserves `top == hdr_len`, `top + room == init_room`, and `top <= init_room` with zero unsigned overflow | 2/2 killed (`MUTANT_READ_OVERFLOW`: 4/56 failed; `MUTANT_CYCLE`: 1/54 failed) |

## Reproduce

```sh
# 1. Z3 SMT2 proofs (expect 4x unsat)
z3 verification/perf-v060/v060_proofs.smt2

# 2. CBMC bounded model checking + planted mutants
cbmc verification/perf-v060/verify_v060.c \
  --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check
cbmc -DMUTANT_READ_OVERFLOW verification/perf-v060/verify_v060.c \
  --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check
cbmc -DMUTANT_CYCLE verification/perf-v060/verify_v060.c \
  --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check
```
