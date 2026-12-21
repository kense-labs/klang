# Klang v0.7.1 First-Principles Boundary & Soundness Verification

Machine-checked formal proofs (Z3 SMT2 + CBMC bounded model checking with planted mutants) for the v0.7.1 compiler, runtime, and standard library boundary fixes.

## Z3 SMT2 Proofs (`v071_proofs.smt2`)

```bash
z3 verification/perf-v071/v071_proofs.smt2
```

Proves (6/6 `unsat`):
1. `[; cap]` guard-gap non-leap & unsigned overflow safety (`cg_body.k` + `runtime_impl.h`).
2. `bce_max_before_add` (`INT64_MAX - c`) wrap-free shift threshold soundness (`bce_domain.k`).
3. `time::unix_to_utc` Euclidean split overflow-freedom over full `[INT64_MIN, INT64_MAX]` (`stdlib/time.k`).
4. Windows `k_os_clock_ns` exact 64-bit integer nanosecond conversion (`runtime_os.h`).
5. `k_os_chan` quiesce-before-free protocol safety (`runtime_os.h`).
6. X.509v3 `KeyUsage` + `ExtendedKeyUsage` + critical extension fail-closed invariant (`stdlib/tls.k`).

## CBMC Bounded Model Checking (`verify_v071.c`)

```bash
cbmc verification/perf-v071/verify_v071.c \
  --bounds-check --pointer-check --signed-overflow-check --unsigned-overflow-check --unwind 30
```

Planted mutants (each must report `VERIFICATION FAILED`):
- `-DMUTANT_STACK_GAP=1`: omitting `k_stack_check_large` allows leaping over the 1 MiB guard gap.
- `-DMUTANT_BCE_INF=1`: returning `INT64_MAX` in `bce_max_before_add` allows signed `i64` wraparound.
- `-DMUTANT_CLOCK_DOUBLE=1`: `double` conversion loses precision past `2^53` QPC ticks (>104 days uptime).
- `-DMUTANT_WIN_PROC_ABA=1`: raw slot index lookup suffers ABA collision on slot reuse.
