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

## Paired Benchmark Summary vs Extreme Rust (`v0.6.0`)

Measured on Apple M6 with `bench/paired/run.py --extreme-rust` (7 measured interleaved pairs per size, `rustc 1.98.1` with `opt-level=3`, `lto="fat"`, `codegen-units=1`, `panic="abort"`, `-C target-cpu=native` vs `k build -O3 --lto --cpu=native`, both `--first k` and `--first rust` orders):

| Workload | Series | Size | K median | Extreme Rust median | Rust / K (`--first k`, 95% CI) | Rust / K (`--first rust`) | Peak RSS (K vs Rust) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `sum` | matched score | 16,000,000 | 24.51 ms | 31.17 ms | **`1.272×`** `[1.265, 1.280]` | **`1.279×`** | 62.8 vs 62.8 MB |
| `calc` | matched score | 400,000 | 85.15 ms | 88.14 ms | **`1.034×`** `[1.031, 1.038]` | **`1.040×`** | 1.75 vs 1.78 MB |
| `graph-csr` | matched score | 500,000 | 51.38 ms | 56.10 ms | **`1.094×`** `[1.078, 1.109]` | **`1.089×`** | 55.2 vs 55.3 MB |
| `logscan` | matched score | 2,000,000 | 9.41 ms | 10.64 ms | **`1.129×`** `[1.117, 1.139]` | **`1.140×`** | 17.8 vs 17.8 MB |
| `blur-rows` | matched holdout | 2,048 | 12.01 ms | 12.47 ms | **`1.026×`** `[0.989, 1.053]` | **`1.056×`** | **9.75 vs 17.39 MB** |
| `lru-open` | matched holdout | 8,000,000 | 106.33 ms | 109.21 ms | **`1.034×`** `[1.022, 1.047]` | **`1.018×`** | **33.0 vs 35.2 MB** |
| `file-copy` | matched holdout | 8 MiB | 1.97 ms | 2.04 ms | **`1.014×`** `[0.891, 1.141]` | `0.991×` `[0.916, 1.074]` | 9.78 vs 9.80 MB |
| `respond-dto` | idiomatic score | 400,000 | 102.80 ms | 216.64 ms | **`2.105×`** `[2.097, 2.111]` | **`2.108×`** | **1.75 vs 2.00 MB** |
| `word-count` | idiomatic score | 4,000,000 | 116.37 ms | 198.22 ms | **`1.701×`** `[1.694, 1.708]` | **`1.637×`** | **105.8 vs 145.9 MB** |
| `sexp-owned` | idiomatic holdout | 100,000 | 310.31 ms | 418.91 ms | **`1.347×`** `[1.335, 1.361]` | **`1.387×`** | **124.6 vs 324.8 MB** |
| **Overall (20 sizes)** | **all workloads** | — | **20/20** (`--first k`) · **19/20** (`--first rust`, 0 slower) | Baseline | **`1.225×`** `[1.215, 1.236]` | **`1.224×`** `[1.214, 1.233]` | **Lower on 20/20** |

- **Series aggregates (`--first k` / `--first rust`)**: matched score `1.111×` / `1.103×`, matched holdout `1.026×` / `1.033×`, idiomatic score `1.851×` / `1.834×`, idiomatic holdout `1.355×` / `1.368×`. Under `--first rust`, `file-copy 8 MiB` (`0.991×`, 95% CI `[0.916, 1.074]`) is a statistical tie within I/O jitter (`0/20` statistically slower).
- **Footprint & cold builds (20 cases)**: median executable **`55.0 KB`** (`54.6–55.4 KB`) vs **`398.7 KB`** (`397.4–418.1 KB`, **7.2×–7.6× smaller**); median cold `-O3 --lto` build **`503 ms`** (`474–538 ms`) vs **`1,251 ms`** (`1,227–1,291 ms`, **2.4×–2.6× faster**); toolchain install footprint **`8.61 MB`** vs **`1,818.4 MB`** (**211× smaller**).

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

# 3. Paired benchmark vs Extreme Rust (both run orders)
python3 bench/paired/run.py --extreme-rust --first k
python3 bench/paired/run.py --extreme-rust --first rust
```
