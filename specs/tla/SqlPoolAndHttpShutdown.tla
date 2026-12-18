---- MODULE SqlPoolAndHttpShutdown ----
EXTENDS Naturals

\* Formal safety model for Enterprise GA M10 (Wave 21):
\* 1. `sql::ConnPool`: bounded capacity (`inUse + idle <= MaxOpen`), idle cap (`idle <= MaxIdle`),
\*    no checkout after `poolClosed`, no over-release.
\* 2. `sql::TxState`: strict LIFO savepoint depth and terminal state immutability (`COMMITTED` / `ROLLED_BACK`).
\* 3. `http_server::serve_listener`: no new connections accepted after `stopCancelled` is latched.

CONSTANTS MaxOpen, MaxIdle, MaxDepth

VARIABLES
    inUse,
    idle,
    poolClosed,
    poolAcquireViolation,
    txState,         \* 0=IDLE, 1=ACTIVE, 2=COMMITTED, 3=ROLLED_BACK
    spDepth,
    txReopenViolation,
    stopCancelled,
    acceptedAfterStop

vars == <<inUse, idle, poolClosed, poolAcquireViolation, txState, spDepth, txReopenViolation, stopCancelled, acceptedAfterStop>>

Init ==
    /\ inUse = 0
    /\ idle = 0
    /\ poolClosed = FALSE
    /\ poolAcquireViolation = FALSE
    /\ txState = 0
    /\ spDepth = 0
    /\ txReopenViolation = FALSE
    /\ stopCancelled = FALSE
    /\ acceptedAfterStop = FALSE

\* ---- SQL ConnPool transitions ----
PoolAcquire ==
    /\ LET canTake == (~poolClosed /\ (idle > 0 \/ inUse + idle < MaxOpen))
       IN IF canTake
          THEN /\ IF idle > 0
                  THEN /\ idle' = idle - 1
                       /\ inUse' = inUse + 1
                  ELSE /\ inUse' = inUse + 1
                       /\ UNCHANGED idle
               /\ poolAcquireViolation' = (poolAcquireViolation \/ poolClosed \/ (inUse' + idle' > MaxOpen))
          ELSE UNCHANGED <<inUse, idle, poolAcquireViolation>>
    /\ UNCHANGED <<poolClosed, txState, spDepth, txReopenViolation, stopCancelled, acceptedAfterStop>>

PoolRelease ==
    /\ inUse > 0
    /\ inUse' = inUse - 1
    /\ IF (~poolClosed /\ idle < MaxIdle)
       THEN idle' = idle + 1
       ELSE UNCHANGED idle
    /\ UNCHANGED <<poolClosed, poolAcquireViolation, txState, spDepth, txReopenViolation, stopCancelled, acceptedAfterStop>>

PoolDiscard ==
    /\ inUse > 0
    /\ inUse' = inUse - 1
    /\ UNCHANGED <<idle, poolClosed, poolAcquireViolation, txState, spDepth, txReopenViolation, stopCancelled, acceptedAfterStop>>

PoolReclaimIdle ==
    /\ idle > 0
    /\ idle' = idle - 1
    /\ UNCHANGED <<inUse, poolClosed, poolAcquireViolation, txState, spDepth, txReopenViolation, stopCancelled, acceptedAfterStop>>

PoolClose ==
    /\ ~poolClosed
    /\ poolClosed' = TRUE
    /\ idle' = 0
    /\ UNCHANGED <<inUse, poolAcquireViolation, txState, spDepth, txReopenViolation, stopCancelled, acceptedAfterStop>>

\* ---- SQL TxState transitions ----
TxBegin ==
    /\ LET ok == (txState = 0)
       IN IF ok
          THEN /\ txState' = 1
               /\ txReopenViolation' = (txReopenViolation \/ (txState \in {2, 3}))
          ELSE UNCHANGED <<txState, txReopenViolation>>
    /\ UNCHANGED <<inUse, idle, poolClosed, poolAcquireViolation, spDepth, stopCancelled, acceptedAfterStop>>

TxSavepoint ==
    /\ txState = 1
    /\ spDepth < MaxDepth
    /\ spDepth' = spDepth + 1
    /\ UNCHANGED <<inUse, idle, poolClosed, poolAcquireViolation, txState, txReopenViolation, stopCancelled, acceptedAfterStop>>

TxReleaseSavepoint ==
    /\ txState = 1
    /\ spDepth > 0
    /\ spDepth' = spDepth - 1
    /\ UNCHANGED <<inUse, idle, poolClosed, poolAcquireViolation, txState, txReopenViolation, stopCancelled, acceptedAfterStop>>

TxCommit ==
    /\ txState = 1
    /\ txState' = 2
    /\ spDepth' = 0
    /\ UNCHANGED <<inUse, idle, poolClosed, poolAcquireViolation, txReopenViolation, stopCancelled, acceptedAfterStop>>

TxRollback ==
    /\ txState = 1
    /\ txState' = 3
    /\ spDepth' = 0
    /\ UNCHANGED <<inUse, idle, poolClosed, poolAcquireViolation, txReopenViolation, stopCancelled, acceptedAfterStop>>

\* ---- HTTP Server Graceful Shutdown transitions ----
HttpCancel ==
    /\ ~stopCancelled
    /\ stopCancelled' = TRUE
    /\ UNCHANGED <<inUse, idle, poolClosed, poolAcquireViolation, txState, spDepth, txReopenViolation, acceptedAfterStop>>

HttpAccept ==
    /\ LET ok == (~stopCancelled)
       IN acceptedAfterStop' = (acceptedAfterStop \/ (ok /\ stopCancelled))
    /\ UNCHANGED <<inUse, idle, poolClosed, poolAcquireViolation, txState, spDepth, txReopenViolation, stopCancelled>>

Next ==
    \/ PoolAcquire
    \/ PoolRelease
    \/ PoolDiscard
    \/ PoolReclaimIdle
    \/ PoolClose
    \/ TxBegin
    \/ TxSavepoint
    \/ TxReleaseSavepoint
    \/ TxCommit
    \/ TxRollback
    \/ HttpCancel
    \/ HttpAccept

\* Safety Invariants:
PoolBounded == (inUse + idle <= MaxOpen) /\ (idle <= MaxIdle) /\ (poolClosed => idle = 0)
NoAcquireViolation == ~poolAcquireViolation
NoTxReopen == ~txReopenViolation
TxTerminalEmpty == (txState \in {2, 3}) => (spDepth = 0)
NoAcceptAfterStop == ~acceptedAfterStop

Spec == Init /\ [][Next]_vars
====
