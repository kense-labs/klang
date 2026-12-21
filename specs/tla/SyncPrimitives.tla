---- MODULE SyncPrimitives ----
EXTENDS Integers, FiniteSets

(*
 * Formal TLA+ model of Klang stdlib/sync.k composite concurrency primitives:
 *   - RwLock: state == 0 (unlocked), >0 (active readers), -1 (exclusive writer)
 *   - Semaphore: 0 <= permits <= SEM_CAP with exact permit conservation
 *   - Once: state \in {0 (uninit), 1 (running), 2 (done)}, single initializer
 *   - WaitGroup: count >= 0, done_flag set iff all wg_add workers completed
 *
 * Anchors:
 *   stdlib/sync.k: once_begin/once_finish, wg_add/wg_done/wg_wait,
 *                  sem_try_acquire/sem_release, rwlock_try_read_lock/rwlock_try_write_lock
 *)

CONSTANTS
    Threads,        \* e.g. {1, 2, 3}
    SEM_CAP         \* e.g. 2

VARIABLES
    \* RwLock state & per-thread mode ("idle", "reading", "writing")
    rw_state,
    rw_mode,
    \* Semaphore state & per-thread held permit count
    sem_permits,
    sem_held,
    \* Once state (0, 1, 2) & initializer execution count
    once_state,
    once_runs,
    \* WaitGroup count, active worker set, done flag
    wg_count,
    wg_active,
    wg_done_flag

vars == <<rw_state, rw_mode, sem_permits, sem_held, once_state, once_runs, wg_count, wg_active, wg_done_flag>>

SumHeld ==
    LET RECURSIVE Sum(_)
        Sum(S) == IF S = {} THEN 0
                  ELSE LET t == CHOOSE x \in S : TRUE
                       IN sem_held[t] + Sum(S \ {t})
    IN Sum(Threads)

Init ==
    /\ rw_state = 0
    /\ rw_mode = [t \in Threads |-> "idle"]
    /\ sem_permits = SEM_CAP
    /\ sem_held = [t \in Threads |-> 0]
    /\ once_state = 0
    /\ once_runs = 0
    /\ wg_count = Cardinality(Threads)
    /\ wg_active = Threads
    /\ wg_done_flag = FALSE

\* ---- RwLock actions (CAS on rw_state) ----
RwAcquireRead(t) ==
    /\ rw_mode[t] = "idle"
    /\ rw_state >= 0
    /\ rw_state' = rw_state + 1
    /\ rw_mode' = [rw_mode EXCEPT ![t] = "reading"]
    /\ UNCHANGED <<sem_permits, sem_held, once_state, once_runs, wg_count, wg_active, wg_done_flag>>

RwReleaseRead(t) ==
    /\ rw_mode[t] = "reading"
    /\ rw_state > 0
    /\ rw_state' = rw_state - 1
    /\ rw_mode' = [rw_mode EXCEPT ![t] = "idle"]
    /\ UNCHANGED <<sem_permits, sem_held, once_state, once_runs, wg_count, wg_active, wg_done_flag>>

RwAcquireWrite(t) ==
    /\ rw_mode[t] = "idle"
    /\ rw_state = 0
    /\ rw_state' = -1
    /\ rw_mode' = [rw_mode EXCEPT ![t] = "writing"]
    /\ UNCHANGED <<sem_permits, sem_held, once_state, once_runs, wg_count, wg_active, wg_done_flag>>

RwReleaseWrite(t) ==
    /\ rw_mode[t] = "writing"
    /\ rw_state = -1
    /\ rw_state' = 0
    /\ rw_mode' = [rw_mode EXCEPT ![t] = "idle"]
    /\ UNCHANGED <<sem_permits, sem_held, once_state, once_runs, wg_count, wg_active, wg_done_flag>>

\* ---- Semaphore actions (CAS on sem_permits) ----
SemAcquire(t) ==
    /\ sem_permits > 0
    /\ sem_held[t] < SEM_CAP
    /\ sem_permits' = sem_permits - 1
    /\ sem_held' = [sem_held EXCEPT ![t] = @ + 1]
    /\ UNCHANGED <<rw_state, rw_mode, once_state, once_runs, wg_count, wg_active, wg_done_flag>>

SemRelease(t) ==
    /\ sem_held[t] > 0
    /\ sem_permits < SEM_CAP
    /\ sem_permits' = sem_permits + 1
    /\ sem_held' = [sem_held EXCEPT ![t] = @ - 1]
    /\ UNCHANGED <<rw_state, rw_mode, once_state, once_runs, wg_count, wg_active, wg_done_flag>>

\* ---- Once actions (CAS 0 -> 1, store 2) ----
OnceBegin(t) ==
    /\ once_state = 0
    /\ once_state' = 1
    /\ once_runs' = once_runs + 1
    /\ UNCHANGED <<rw_state, rw_mode, sem_permits, sem_held, wg_count, wg_active, wg_done_flag>>

OnceFinish ==
    /\ once_state = 1
    /\ once_state' = 2
    /\ UNCHANGED <<rw_state, rw_mode, sem_permits, sem_held, once_runs, wg_count, wg_active, wg_done_flag>>

\* ---- WaitGroup actions (mutex-protected decrement + mark_done on 0) ----
WgDone(t) ==
    /\ t \in wg_active
    /\ wg_count > 0
    /\ wg_active' = wg_active \ {t}
    /\ wg_count' = wg_count - 1
    /\ wg_done_flag' = (wg_count - 1 = 0)
    /\ UNCHANGED <<rw_state, rw_mode, sem_permits, sem_held, once_state, once_runs>>

Next ==
    \/ \E t \in Threads :
        \/ RwAcquireRead(t)
        \/ RwReleaseRead(t)
        \/ RwAcquireWrite(t)
        \/ RwReleaseWrite(t)
        \/ SemAcquire(t)
        \/ SemRelease(t)
        \/ OnceBegin(t)
        \/ WgDone(t)
    \/ OnceFinish

Spec == Init /\ [][Next]_vars

\* ---- Safety Invariants ----
Readers == {t \in Threads : rw_mode[t] = "reading"}
Writers == {t \in Threads : rw_mode[t] = "writing"}

TypeOK ==
    /\ rw_state \in (-1)..Cardinality(Threads)
    /\ sem_permits \in 0..SEM_CAP
    /\ once_state \in {0, 1, 2}
    /\ wg_count \in 0..Cardinality(Threads)

RwLockExclusion ==
    /\ Cardinality(Writers) <= 1
    /\ (Cardinality(Writers) = 1) => (Cardinality(Readers) = 0 /\ rw_state = -1)
    /\ (Cardinality(Writers) = 0) => (rw_state = Cardinality(Readers))

SemaphoreConservation ==
    /\ sem_permits >= 0
    /\ sem_permits <= SEM_CAP
    /\ sem_permits + SumHeld = SEM_CAP

OnceSingleInit ==
    /\ once_runs <= 1
    /\ (once_state = 2) => (once_runs = 1)

WaitGroupExactBarrier ==
    /\ wg_count = Cardinality(wg_active)
    /\ wg_done_flag <=> (wg_active = {})

====
