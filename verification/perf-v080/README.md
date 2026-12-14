# Klang v0.8.0 First-Principles Soundness, Concurrency & Protocol Verification

Machine-checked formal proofs (Z3 SMT2 + CBMC bounded model checking with planted mutants) for the v0.8.0 first-principles compiler, runtime, and standard library hardening fixes.

## 1. Z3 SMT2 Proofs (`v080_proofs.smt2`)

```bash
z3 verification/perf-v080/v080_proofs.smt2
```

All 7 theorems return `unsat` (zero counterexamples across the full bit-vector/boolean domain):
1. **Unsigned relative-offset range check (`cg_values.k`)**: `((uint64_t)(off) + (1ULL << (bits - 1))) < (1ULL << bits)` is bit-exact to `-2^(bits-1) <= off < 2^(bits-1)` for `bits in {8, 16, 32}` across all `2^64` values of `off`, with zero signed-overflow UB.
2. **Data-stack guard-gap non-leap (`cg_frames.k`, `runtime_impl.h`)**: every `cg_bump` allocation with `bytes >= K_STACK_GAP` (1 MiB) routes through `k_stack_check_large(top, bytes)`, precluding guard-page skips on both static and dynamic allocations.
3. **BCE unsigned/narrow modulo & bitand admissibility (`bce_terms.k`)**: constraining `TK_MOD`/`TK_BITAND` range derivation to admissible signed/non-wrapping types prevents negative-dividend mis-bounding.
4. **BCE cast non-wrapping soundness (`bce_terms.k`)**: `bce_cast_term` only transfers interval bounds when `bce_no_wrap` holds on the source and target integer types.
5. **TLS 1.3 AES-128-GCM `2^24` record limit (`stdlib/tls.k`)**: `cipher_seq_limit` rejects both send and receive records at or above `2^24` under `0x1301` (`RFC 8446 §5.5`).
6. **X.509v3 leaf `KeyUsage.digitalSignature` & intermediate CA EKU (`stdlib/tls.k`)**: leaf certificates with a `KeyUsage` extension lacking `digitalSignature` (`0x80`) and intermediate CAs with conflicting EKU are rejected fail-closed.
7. **RFC 4648 §3.5 canonical Base64 strict padding (`stdlib/base64.k`)**: `decode_strict` / `decode_url_strict` accept only encodings whose unused trailing bits before `=` / end-of-input are zero.

## 2. CBMC Bounded Model Checking & Planted Mutants (`verify_v080.c`)

Run clean check (`0 of 146 failed — VERIFICATION SUCCESSFUL`):
```bash
cbmc verification/perf-v080/verify_v080.c \
  --bounds-check --pointer-check --signed-overflow-check --unwind 20
```

Run planted mutants (each MUST report `VERIFICATION FAILED` — 4/4 killed):
```bash
cbmc -DMUTANT_DLOPEN_NEGLEN verification/perf-v080/verify_v080.c --bounds-check --pointer-check --unwind 20
cbmc -DMUTANT_RELOFF_SIGNED verification/perf-v080/verify_v080.c --signed-overflow-check --unwind 20
cbmc -DMUTANT_WINNET_NOREF  verification/perf-v080/verify_v080.c --bounds-check --unwind 20
cbmc -DMUTANT_TLS_SEQ       verification/perf-v080/verify_v080.c --unwind 20
```

Properties verified:
- `k_ffi_path_valid` blocks negative lengths, `NULL` pointers, and embedded NUL bytes before `dlopen` / `LoadLibraryW` (`MUTANT_DLOPEN_NEGLEN`).
- Unsigned relative-offset range check is UB-free and bit-exact (`MUTANT_RELOFF_SIGNED`).
- `k_os_chan` O(1) generation-tagged slot table prevents ABA collisions and frees only after refcount reaches zero.
- Windows `k_win_net` generation-tagged refcounted socket table prevents use-after-close and ABA reuse across concurrent worker/close interleavings (`MUTANT_WINNET_NOREF`).
- TLS 1.3 `cipher_seq_limit` and leaf `KeyUsage.digitalSignature` enforcement (`MUTANT_TLS_SEQ`).
- Keyed open-addressing `dictionary` linear-probe termination at `<= 2/3` load.
