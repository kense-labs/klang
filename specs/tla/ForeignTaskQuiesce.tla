---- MODULE ForeignTaskQuiesce ----
\* Detached-worker foreign task waker quiescence & refcount lifecycle
\* (k_os_file_read_task, k_os_file_write_task, POSIX k_net_connect_task).
EXTENDS Naturals

\* anchor driverState: src/runtime/runtime_os.h (started/finished lifecycle)
\* anchor workerState: src/runtime/runtime_os.h (k_os_file_read_worker / k_os_file_write_worker / k_net_connect_worker)
\* anchor inCb:        src/runtime/runtime_os.h (in_cb + cb_cv quiescence barrier)
\* anchor refs:        src/runtime/runtime_os.h (refs counter for driver + detached worker)
\* anchor taskAlive:   model-only — parent k_task/k_task_scope memory freed once finish() returns
VARIABLES driverState, workerState, wakerArmed, inCb, refs, destroyed, taskAlive
vars == <<driverState, workerState, wakerArmed, inCb, refs, destroyed, taskAlive>>

Init ==
    /\ driverState = "open"
    /\ workerState = "idle"
    /\ wakerArmed = FALSE
    /\ inCb = FALSE
    /\ refs = 1
    /\ destroyed = FALSE
    /\ taskAlive = TRUE

\* Driver polls first time and spawns detached worker (refs: 1 -> 2).
Start ==
    /\ driverState = "open"
    /\ workerState = "idle"
    /\ driverState' = "started"
    /\ workerState' = "running"
    /\ refs' = refs + 1
    /\ UNCHANGED <<wakerArmed, inCb, destroyed, taskAlive>>

\* Driver arms waker while worker is still running.
Arm ==
    /\ driverState = "started"
    /\ workerState = "running"
    /\ ~wakerArmed
    /\ wakerArmed' = TRUE
    /\ UNCHANGED <<driverState, workerState, inCb, refs, destroyed, taskAlive>>

\* Driver cancels task and clears waker before finish().
Cancel ==
    /\ driverState \in {"open", "started"}
    /\ wakerArmed' = FALSE
    /\ UNCHANGED <<driverState, workerState, inCb, refs, destroyed, taskAlive>>

\* Worker completes when no waker is armed: drops its ref directly.
WorkerCompleteNoWaker ==
    /\ workerState = "running"
    /\ ~wakerArmed
    /\ workerState' = "exited"
    /\ refs' = refs - 1
    /\ destroyed' = (destroyed \/ (refs - 1 = 0))
    /\ UNCHANGED <<driverState, wakerArmed, inCb, taskAlive>>

\* Worker completes with armed waker: sets inCb=TRUE under mutex, releases lock, enters w.signal.
WorkerEnterCb ==
    /\ workerState = "running"
    /\ wakerArmed
    /\ workerState' = "in_cb"
    /\ wakerArmed' = FALSE
    /\ inCb' = TRUE
    /\ UNCHANGED <<driverState, refs, destroyed, taskAlive>>

\* Worker finishes w.signal, re-acquires mutex, clears inCb, broadcasts cb_cv, drops its ref.
WorkerExitCb ==
    /\ workerState = "in_cb"
    /\ inCb
    /\ workerState' = "exited"
    /\ inCb' = FALSE
    /\ refs' = refs - 1
    /\ destroyed' = (destroyed \/ (refs - 1 = 0))
    /\ UNCHANGED <<driverState, wakerArmed, taskAlive>>

\* Driver calls finish(): clears waker, waits until ~inCb, drops its ref, then returns (parent frees taskAlive).
DriverFinish ==
    /\ driverState \in {"open", "started"}
    /\ ~inCb
    /\ driverState' = "finished"
    /\ wakerArmed' = FALSE
    /\ refs' = refs - 1
    /\ destroyed' = (destroyed \/ (refs - 1 = 0))
    /\ taskAlive' = FALSE
    /\ UNCHANGED <<workerState, inCb>>

\* Terminal stutter once driver finished and worker is no longer active.
Done ==
    /\ driverState = "finished"
    /\ workerState \in {"idle", "exited"}
    /\ UNCHANGED vars

Next ==
    \/ Start
    \/ Arm
    \/ Cancel
    \/ WorkerCompleteNoWaker
    \/ WorkerEnterCb
    \/ WorkerExitCb
    \/ DriverFinish
    \/ Done

TypeOK ==
    /\ driverState \in {"open", "started", "finished"}
    /\ workerState \in {"idle", "running", "in_cb", "exited"}
    /\ wakerArmed \in BOOLEAN
    /\ inCb \in BOOLEAN
    /\ refs \in 0..2
    /\ destroyed \in BOOLEAN
    /\ taskAlive \in BOOLEAN

\* Core safety: worker NEVER runs w.signal after DriverFinish returned & freed parent k_task.
NoWakerUAF == (workerState = "in_cb") => taskAlive

\* Core safety: task struct is NEVER destroyed while either driver or active worker still holds a ref.
NoStructUAF ==
    /\ (workerState \in {"running", "in_cb"}) => ~destroyed
    /\ (driverState \in {"open", "started"}) => ~destroyed

\* Refcount integrity: destroyed iff refs reached 0; once both sides finish, struct is freed (no leak).
RefcountExact == destroyed <=> (refs = 0)
NoLeak == (driverState = "finished" /\ workerState \in {"idle", "exited"}) => destroyed

====
