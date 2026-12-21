# Formal Verification & Concurrency Audit — K `v0.5.1` Hardening & OS Event-Loop Reactor

This directory records the reproducible formal proofs, model checking results, and sanitizer runs verifying the `v0.5.1` cryptographic hardening, RFC 6125 / X.509v3 / TLS 1.3 security fixes, shared OS event-loop reactor (`kqueue`/`epoll`), and lock-free directed Waker (`src/runtime/runtime_tasks.h`).

## Summary of Verified Properties

| Artifact | Engine | Scope / Bound | Verified Invariants | Planted Mutants |
| :--- | :--- | :--- | :--- | :--- |
| [`specs/tla/IoReactor.tla`](../../specs/tla/IoReactor.tla) (`IoReactor.cfg`) | TLC 1.7.4 (`model-check-design`) | `Ops=2, BatchCap=1, MaxRounds=2` (**104** distinct states, **0** queued, all 6 actions enabled, deadlock check ON) | `ArmedIffNonEmpty`, `NoCallbackUAF`, `NoResubmitRace`, `NoDuplicateWaiter`, `WaitingIffInList` | 5/5 `ABLE TO FAIL` (`VIOLATION`) |
| [`specs/tla/IoReactor.tla`](../../specs/tla/IoReactor.tla) (`IoReactorLarger.cfg`) | TLC 1.7.4 (`model-check-design`) | `Ops=3, BatchCap=2, MaxRounds=2` (**1,136** distinct states, **0** queued, all 6 actions enabled, deadlock check ON) | Same 5 frozen invariants (`IoReactor.frozen`) | Verified against frozen spec |
| [`verify_v051.c`](verify_v051.c) (`verify_aes_sbox_ct`) | CBMC 5.12 | Full `u8` domain `[0..255]` (`--unwind 9 --unwinding-assertions`) | Exact equivalence of branchless algebraic $GF(2^8)$ `aes_sbox_ct` & `aes_xtime` (`stdlib/crypto.k:448-485`) to NIST FIPS 197 §5.1.1 (**0/158** failed) | 1/1 caught (`MUTANT_SBOX`) |
| [`verify_v051.c`](verify_v051.c) (`verify_ct_u256`) | CBMC 5.12 | Full symbolic 256-bit unsigned integers (`--unwind 5 --unwinding-assertions`) | Exact equivalence of constant-time `u64_eq_ct`, `u256_lt_ct`, `u256_eq_ct`, `u256_cmp`, and canonical ECDSA P-256 low-S normalization `s <= n/2` (`stdlib/crypto.k:921-950`) (**0/158** failed) | 2/2 caught (`MUTANT_U256_LT`, `MUTANT_LOW_S`) |
| [`verify_v051.c`](verify_v051.c) (`verify_dns_match_rfc6125`) | CBMC 5.12 | All symbolic `(pat, host)` byte slices up to length 10 (`--unwind 12 --unwinding-assertions`) | Memory/bounds safety, NUL rejection, IPv4 wildcard rejection, and strict RFC 6125 §6.4.3 single-label leftmost wildcard matching (**0/171** failed) | 1/1 caught (`MUTANT_WILDCARD_MULTI`) |
| [`verify_scope_exhaustive.c`](../stdlib-runtime-v050/verify_scope_exhaustive.c) | Apple Clang 21 ASan + UBSan | Exhaustive **1,554** dynamic `task_scope` schedules against updated `src/runtime/runtime_tasks.h` (directed Waker + lock-free MPSC `wake_stack`) | Concurrency cap exact, 0 UAF, 0 leaks, exactly-once `finish` | 1/1 caught (`MUTANT_CAP`) |
| `stdlib_reactor_stress.k`, `stdlib_tls_security.k`, `stdlib_tls.k` | Apple Clang 21 ThreadSanitizer (`-fsanitize=thread`) | 1,000 concurrent timers + 64 concurrent shared-listener TCP connections on 1 reactor thread + 14 adversarial TLS 1.3/mTLS/KeyUpdate flows | **0 data races** across reactor thread, executor thread, MPSC `wake_stack`, and `in_cb` drain handshake | Caught & fixed non-atomic `wake_stack` read + mutable `task->scope` read during TSan audit |
| `stdlib_crypto.k`, `stdlib_tls.k`, `stdlib_tls_security.k`, `stdlib_reactor_stress.k`, `task_scope_const_arg.k` | Linux ARM64 Clang 18 ASan + UBSan + LSan (`detect_leaks=1`) | Native Linux `epoll` + `eventfd` reactor, `SYS_accept4`/`SYS_pipe2`, ARMv8 Crypto CE | **0 leaks, 0 UB, 0 ASan errors** across all 5 suites | — |

## Reproduce

```sh
# 1. TLA+ model checking (TLC 1.7.4)
S=/path/to/model-check-design/scripts
bash "$S/freeze.sh" check specs/tla/IoReactor.tla --config specs/tla/IoReactor.cfg
bash "$S/model-check-design.sh" specs/tla/IoReactor.tla --config specs/tla/IoReactor.cfg --workers 2
bash "$S/model-check-design.sh" specs/tla/IoReactor.tla --config specs/tla/IoReactorLarger.cfg --workers 2

# 2. CBMC bounded model checking + planted mutants
cbmc --function verify_aes_sbox_ct --bounds-check --pointer-check --signed-overflow-check --div-by-zero-check --unwind 9 --unwinding-assertions --slice-formula verification/hardening-v051/verify_v051.c
cbmc --function verify_ct_u256 --bounds-check --pointer-check --signed-overflow-check --div-by-zero-check --unwind 5 --unwinding-assertions --slice-formula verification/hardening-v051/verify_v051.c
cbmc --function verify_dns_match_rfc6125 --bounds-check --pointer-check --signed-overflow-check --div-by-zero-check --unwind 12 --unwinding-assertions --slice-formula verification/hardening-v051/verify_v051.c

# 3. ThreadSanitizer on async reactor + TLS 1.3
for t in test/stdlib/stdlib_reactor_stress.k test/stdlib/stdlib_tls_security.k test/stdlib/stdlib_tls.k; do
  ./build/k -o /tmp/tsan_test.c --standalone --stdlib stdlib -O2 "$t"
  clang -std=c11 -O2 -g -fsanitize=thread /tmp/tsan_test.c -o /tmp/tsan_test -lm -lpthread
  TSAN_OPTIONS=halt_on_error=1 /tmp/tsan_test
done
```
