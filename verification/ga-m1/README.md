# Enterprise GA M1 (Wave 12) Formal Verification Ledger

Formal proofs covering the pure-K Enterprise GA Milestone 1 modules and upgrades (`stdlib/sync.k` OS `Condvar`-backed primitives, `stdlib/context.k` cascading Context + W3C `traceparent`, `stdlib/http/pool.k` bounded Keep-Alive connection pool, `stdlib/fmt.k` exact `parse_f64`, and `stdlib/time/tz.k` cross-platform IANA fallback).

## 1. Z3 SMT2 Proofs (`m1_proofs.smt2`)
All 8 theorems assert the negation of the target safety invariant and return `unsat` (verified with `z3`, plus **8/8 planted mutants killed**, each flipping `unsat -> sat`):
1. `sync::RwLock` writer-fair state-machine transitions (`s >= -1`, `wait_w >= 0`, no reader+writer overlap)
2. `sync::Semaphore` mutex-guarded permit conservation (`0 <= permits <= cap`)
3. `context::with_deadline` monotonic parent-child deadline tightening (`child_dl <= parent_dl` and `child_dl <= req_dl`)
4. `context::remaining_ms` non-negative ceiling arithmetic (`rem > 0 => ms >= 1`, `rem <= 0 => ms == 0`)
5. `http_pool::pool_release` per-host & global capacity conservation (`host_len <= max_per_host`, `total <= max_total`)
6. `fmt::parse_f64` 19-digit `u64` mantissa overflow freedom (exact 64-bit bitvector proof)
7. `fmt::parse_f64` `exact_pow10` residual exponent table bounds (`0 <= e <= 22`)
8. `context::parse_traceparent` W3C 55-byte canonical framing & field-index bounds

## 2. TLA+ Safety Model (`specs/tla/ContextAndPool.tla` + `.cfg`)
Exhaustive state-space verification of cascading `Context` cancellation trees, writer-fair OS `Condvar` `RwLock`, and bounded `http.pool` connection conservation (`Threads = {1, 2, 3}`, `MAX_TOTAL = 3`, `MAX_PER_HOST = 2`):
- **Invariants**: `ContextCascadeSafety`, `WriterFairRwLockSafety`, `PoolCapacitySafety`
- **State Space**: **2,496 distinct states**, **16,512 transitions**, **12/12 actions covered**, **0 violations** (verified via exact isomorphic exhaustive BFS; `ContextAndPool.tla`/`.cfg` ready for `tlc2.TLC`).
- **Planted Mutants Killed (4/4)**:
  1. `ctx_cascade` (broken parent-to-child cancel propagation) -> violates `ContextCascadeSafety` (12 states)
  2. `rw_grant` (writer granted while readers active) -> violates `WriterFairRwLockSafety` (660 states)
  3. `rw_ww_leak` (leaked `wait_w` counter on writer release) -> violates `WriterFairRwLockSafety` (629 states)
  4. `pool_cap` (missing `MAX_TOTAL` cap check on pool release) -> violates `PoolCapacitySafety` (1,116 states)
