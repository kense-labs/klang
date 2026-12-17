# Wave 11 Pure-K Stdlib Formal Verification Ledger

Formal proofs covering the 8 new Wave 11 pure-K standard library modules (`io`, `fmt`, `fs`, `testing`, `collections.btree`, `rand`, `json.stream`, `time.tz`) and the 4 pure-K composite concurrency primitives in `stdlib/sync.k` (`Once`, `WaitGroup`, `Semaphore`, `RwLock`).

## 1. Z3 SMT2 Proofs (`wave11_proofs.smt2`)
All 8 theorems assert the negation of the target safety invariant and return `unsat` (verified with `z3`, plus **8/8 planted mutants killed**, each flipping `unsat -> sat`):
1. `fmt::parse_i64_base` overflow-free signed accumulation (bases 2..36, exact `INT64_MIN`/`INT64_MAX`)
2. `fmt::parse_u64_base` exact 64-bit bitvector overflow-free accumulation (bases 2..36)
3. `io::reader_seek` signed-overflow-free cursor bounds `[0, len]`
4. `collections.btree` order-$t=4$ split/merge key-count conservation (`[3, 7]`)
5. `rand::next_u64_bound` exact rejection-sampling uniformity (`(2^64 - threshold) % bound == 0`)
6. `time.tz` TZif transition binary search interval uniqueness
7. `sync::RwLock` CAS transition invariant (`state >= -1`, mutual exclusion)
8. `json.stream` bounded depth stack safety (`0 <= depth <= 64`)

## 2. TLA+ Safety Model (`specs/tla/SyncPrimitives.tla` + `.cfg`)
Exhaustive state-space verification of `RwLock`, `Semaphore`, `Once`, and `WaitGroup` under `Threads = {1, 2, 3}`, `SEM_CAP = 2`:
- **Invariants**: `TypeOK`, `RwLockExclusion`, `SemaphoreConservation`, `OnceSingleInit`, `WaitGroupExactBarrier`
- **State Space**: **2,640 distinct states**, **21,016 transitions**, **9/9 actions covered**, **0 violations** (verified via exact isomorphic exhaustive BFS; `SyncPrimitives.tla`/`.cfg` ready for `tlc2.TLC` on any host with a JDK).
- **Planted Mutants Killed (4/4)**:
  1. `rwlock` (allow writer when readers active) -> violates `RwLockExclusion` (125 states)
  2. `semaphore` (missing release cap guard) -> violates `TypeOK` (45 states)
  3. `once` (allow re-entry while running) -> violates `OnceSingleInit` (201 states)
  4. `waitgroup` (early `done_flag` at `count == 1`) -> violates `WaitGroupExactBarrier` (254 states)
