---- MODULE ContextAndPool ----
EXTENDS Integers, FiniteSets

(*
 * Formal TLA+ safety model for Enterprise GA M1 (Wave 12):
 *   1. Cascading Context Cancellation Tree (root -> mid -> leaf) with monotonic deadline tightening
 *   2. Writer-Fair OS Condvar RwLock (`wait_w > 0` blocks new readers, zero reader/writer overlap)
 *   3. Bounded HTTP/1.1 Keep-Alive Pool (`0 <= host_conns <= total_conns <= MAX_TOTAL`)
 *)

CONSTANTS
    Threads,        \* {1, 2, 3}
    MAX_TOTAL,      \* 3
    MAX_PER_HOST    \* 2

VARIABLES
    \* Context tree: root, mid, leaf cancel booleans + deadlines
    ctx_root_c, ctx_mid_c, ctx_leaf_c,
    ctx_root_dl, ctx_mid_dl, ctx_leaf_dl,
    \* Writer-fair RwLock
    rw_state, rw_wait_w, rw_mode,
    \* Bounded Keep-Alive Pool (2 hosts: h1, h2)
    pool_h1, pool_h2

vars == <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl,
          rw_state, rw_wait_w, rw_mode, pool_h1, pool_h2>>

Init ==
    /\ ctx_root_c = FALSE
    /\ ctx_mid_c = FALSE
    /\ ctx_leaf_c = FALSE
    /\ ctx_root_dl = 10
    /\ ctx_mid_dl = 6
    /\ ctx_leaf_dl = 4
    /\ rw_state = 0
    /\ rw_wait_w = 0
    /\ rw_mode = [t \in Threads |-> "idle"]
    /\ pool_h1 = 0
    /\ pool_h2 = 0

\* Context cancellation actions (monotonic: once canceled, stays canceled; child sees ancestor cancel)
CancelRoot ==
    /\ ~ctx_root_c
    /\ ctx_root_c' = TRUE
    /\ UNCHANGED <<ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_state, rw_wait_w, rw_mode, pool_h1, pool_h2>>

CancelMid ==
    /\ ~ctx_mid_c
    /\ ctx_mid_c' = TRUE
    /\ UNCHANGED <<ctx_root_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_state, rw_wait_w, rw_mode, pool_h1, pool_h2>>

CancelLeaf ==
    /\ ~ctx_leaf_c
    /\ ctx_leaf_c' = TRUE
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_state, rw_wait_w, rw_mode, pool_h1, pool_h2>>

\* Writer-fair Condvar RwLock actions
RwAcquireRead(t) ==
    /\ rw_mode[t] = "idle"
    /\ rw_state >= 0
    /\ rw_wait_w = 0
    /\ rw_state' = rw_state + 1
    /\ rw_mode' = [rw_mode EXCEPT ![t] = "reading"]
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_wait_w, pool_h1, pool_h2>>

RwReleaseRead(t) ==
    /\ rw_mode[t] = "reading"
    /\ rw_state > 0
    /\ rw_state' = rw_state - 1
    /\ rw_mode' = [rw_mode EXCEPT ![t] = "idle"]
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_wait_w, pool_h1, pool_h2>>

RwQueueWrite(t) ==
    /\ rw_mode[t] = "idle"
    /\ rw_wait_w' = rw_wait_w + 1
    /\ rw_mode' = [rw_mode EXCEPT ![t] = "wait_w"]
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_state, pool_h1, pool_h2>>

RwGrantWrite(t) ==
    /\ rw_mode[t] = "wait_w"
    /\ rw_state = 0
    /\ rw_wait_w > 0
    /\ rw_state' = -1
    /\ rw_wait_w' = rw_wait_w - 1
    /\ rw_mode' = [rw_mode EXCEPT ![t] = "writing"]
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, pool_h1, pool_h2>>

RwReleaseWrite(t) ==
    /\ rw_mode[t] = "writing"
    /\ rw_state = -1
    /\ rw_state' = 0
    /\ rw_mode' = [rw_mode EXCEPT ![t] = "idle"]
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_wait_w, pool_h1, pool_h2>>

\* Bounded Keep-Alive Pool actions
PoolReleaseH1 ==
    /\ pool_h1 + pool_h2 < MAX_TOTAL
    /\ pool_h1 < MAX_PER_HOST
    /\ pool_h1' = pool_h1 + 1
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_state, rw_wait_w, rw_mode, pool_h2>>

PoolAcquireH1 ==
    /\ pool_h1 > 0
    /\ pool_h1' = pool_h1 - 1
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_state, rw_wait_w, rw_mode, pool_h2>>

PoolReleaseH2 ==
    /\ pool_h1 + pool_h2 < MAX_TOTAL
    /\ pool_h2 < MAX_PER_HOST
    /\ pool_h2' = pool_h2 + 1
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_state, rw_wait_w, rw_mode, pool_h1>>

PoolAcquireH2 ==
    /\ pool_h2 > 0
    /\ pool_h2' = pool_h2 - 1
    /\ UNCHANGED <<ctx_root_c, ctx_mid_c, ctx_leaf_c, ctx_root_dl, ctx_mid_dl, ctx_leaf_dl, rw_state, rw_wait_w, rw_mode, pool_h1>>

Next ==
    \/ CancelRoot \/ CancelMid \/ CancelLeaf
    \/ PoolReleaseH1 \/ PoolAcquireH1 \/ PoolReleaseH2 \/ PoolAcquireH2
    \/ \E t \in Threads :
        \/ RwAcquireRead(t)
        \/ RwReleaseRead(t)
        \/ RwQueueWrite(t)
        \/ RwGrantWrite(t)
        \/ RwReleaseWrite(t)

Spec == Init /\ [][Next]_vars

\* ---- Safety Invariants ----
EffectiveRootCanceled == ctx_root_c
EffectiveMidCanceled  == ctx_mid_c \/ ctx_root_c
EffectiveLeafCanceled == ctx_leaf_c \/ ctx_mid_c \/ ctx_root_c

Readers == {t \in Threads : rw_mode[t] = "reading"}
Writers == {t \in Threads : rw_mode[t] = "writing"}
WaitingWriters == {t \in Threads : rw_mode[t] = "wait_w"}

ContextCascadeSafety ==
    /\ EffectiveRootCanceled => EffectiveMidCanceled
    /\ EffectiveMidCanceled => EffectiveLeafCanceled
    /\ ctx_leaf_dl <= ctx_mid_dl
    /\ ctx_mid_dl <= ctx_root_dl

WriterFairRwLockSafety ==
    /\ rw_wait_w = Cardinality(WaitingWriters)
    /\ Cardinality(Writers) <= 1
    /\ (Cardinality(Writers) = 1) => (Cardinality(Readers) = 0 /\ rw_state = -1)
    /\ (Cardinality(Writers) = 0) => (rw_state = Cardinality(Readers))

PoolCapacitySafety ==
    /\ pool_h1 >= 0 /\ pool_h1 <= MAX_PER_HOST
    /\ pool_h2 >= 0 /\ pool_h2 <= MAX_PER_HOST
    /\ pool_h1 + pool_h2 <= MAX_TOTAL

====
