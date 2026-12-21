---------------------------- MODULE IoReactorFdReuse ----------------------------
(*
 * TLA+ specification of Klang's POSIX kqueue/epoll I/O reactor FD lifecycle
 * (`src/runtime/runtime_os.h`: `k_reactor_submit`, `k_reactor_on_fd_close`,
 * `k_net_close`, `k_reactor_thread`, `k_reactor_cancel`).
 *
 * Models a single recyclable OS file descriptor number with generation counter
 * `fdGen` (incremented each time the OS closes and recycles the FD number) and
 * two reactor operations `o1`, `o2`.
 *
 * Proves:
 *   1. NoRecycledFdHang: no stale op from an earlier FD generation remains
 *      attached to a recycled FD.
 *   2. NoStaleFdCancel: cancelling a detached/stale op from an earlier FD
 *      generation never removes the kernel watch of a newer FD generation.
 *   3. NoCallbackUAF: an operation is never freed while its waker callback is
 *      still executing (`opInCb[o] = TRUE`).
 *
 * Planted mutant constants (FALSE in production model; TRUE breaks invariants):
 *   - MutSkipOnFdClose: omits `k_reactor_on_fd_close(fd)` before `close(fd)`.
 *   - MutFreeInCb: omits `k_reactor_wait_drain_locked(op)` before freeing op.
 *)
EXTENDS Naturals

CONSTANTS MutSkipOnFdClose, MutFreeInCb

Ops == {1, 2}

VARIABLES
    fdOpen,         \* TRUE while current FD generation is open
    fdGen,          \* 1 or 2 (models kernel FD number reuse after close)
    kernArmed,      \* TRUE iff kqueue/epoll currently has a watch registered for fd
    kernGen,        \* FD generation the kernel watch belongs to (0 if unarmed)
    opState,        \* [Ops -> {"init", "pending", "done", "freed"}]
    opAttached,     \* [Ops -> BOOLEAN] TRUE iff op is linked in fd_map[fd]
    opGen,          \* [Ops -> 0..2] FD generation op was submitted against
    opInCb          \* [Ops -> BOOLEAN] TRUE while reactor thread is firing waker

vars == <<fdOpen, fdGen, kernArmed, kernGen, opState, opAttached, opGen, opInCb>>

TypeOK ==
    /\ fdOpen \in BOOLEAN
    /\ fdGen \in {1, 2}
    /\ kernArmed \in BOOLEAN
    /\ kernGen \in 0..2
    /\ opState \in [Ops -> {"init", "pending", "done", "freed"}]
    /\ opAttached \in [Ops -> BOOLEAN]
    /\ opGen \in [Ops -> 0..2]
    /\ opInCb \in [Ops -> BOOLEAN]

Init ==
    /\ fdOpen = TRUE
    /\ fdGen = 1
    /\ kernArmed = FALSE
    /\ kernGen = 0
    /\ opState = [o \in Ops |-> "init"]
    /\ opAttached = [o \in Ops |-> FALSE]
    /\ opGen = [o \in Ops |-> 0]
    /\ opInCb = [o \in Ops |-> FALSE]

(* Submit op o onto the currently open FD generation. *)
Submit(o) ==
    /\ fdOpen
    /\ opState[o] = "init"
    /\ opState' = [opState EXCEPT ![o] = "pending"]
    /\ opAttached' = [opAttached EXCEPT ![o] = TRUE]
    /\ opGen' = [opGen EXCEPT ![o] = fdGen]
    /\ kernArmed' = TRUE
    /\ kernGen' = fdGen
    /\ UNCHANGED <<fdOpen, fdGen, opInCb>>

(* k_net_close(fd): in fixed code, calls k_reactor_on_fd_close(fd) BEFORE close(fd). *)
CloseFd ==
    /\ fdOpen
    /\ fdOpen' = FALSE
    /\ IF MutSkipOnFdClose THEN
           (* Mutant: close(fd) without detaching fd_map[fd] ops *)
           /\ kernArmed' = FALSE
           /\ kernGen' = 0
           /\ UNCHANGED <<fdGen, opState, opAttached, opGen, opInCb>>
       ELSE
           (* Fixed: k_reactor_on_fd_close detaches all ops on fd, marks done=3, removes watch *)
           /\ kernArmed' = FALSE
           /\ kernGen' = 0
           /\ opState' = [o \in Ops |-> IF opAttached[o] THEN "done" ELSE opState[o]]
           /\ opAttached' = [o \in Ops |-> FALSE]
           /\ opInCb' = [o \in Ops |-> IF opAttached[o] THEN TRUE ELSE opInCb[o]]
           /\ UNCHANGED <<fdGen, opGen>>

(* OS recycles the closed FD number for a brand new socket (fdGen 1 -> 2). *)
ReuseFd ==
    /\ ~fdOpen
    /\ fdGen = 1
    /\ fdOpen' = TRUE
    /\ fdGen' = 2
    /\ UNCHANGED <<kernArmed, kernGen, opState, opAttached, opGen, opInCb>>

(* Reactor thread fires readiness for currently attached ops when kernel watch triggers. *)
ReactorFire ==
    /\ fdOpen
    /\ kernArmed
    /\ \E o \in Ops: opAttached[o]
    /\ kernArmed' = FALSE
    /\ kernGen' = 0
    /\ opState' = [o \in Ops |-> IF opAttached[o] THEN "done" ELSE opState[o]]
    /\ opAttached' = [o \in Ops |-> FALSE]
    /\ opInCb' = [o \in Ops |-> IF opAttached[o] THEN TRUE ELSE opInCb[o]]
    /\ UNCHANGED <<fdOpen, fdGen, opGen>>

(* Reactor callback finishes and clears in_cb, waking any drain waiter. *)
FinishCb(o) ==
    /\ opInCb[o]
    /\ opInCb' = [opInCb EXCEPT ![o] = FALSE]
    /\ UNCHANGED <<fdOpen, fdGen, kernArmed, kernGen, opState, opAttached, opGen>>

(* k_reactor_cancel(op): unlinks op if still attached; if it was the last attached op,
   issues EV_DELETE / EPOLL_CTL_DEL on the FD number! *)
CancelOp(o) ==
    /\ opState[o] = "pending"
    /\ opState' = [opState EXCEPT ![o] = "done"]
    /\ opAttached' = [opAttached EXCEPT ![o] = FALSE]
    /\ LET stillAttached == \E other \in Ops: other /= o /\ opAttached[other]
       IN /\ IF opAttached[o] /\ ~stillAttached THEN
                 /\ kernArmed' = FALSE
                 /\ kernGen' = 0
             ELSE
                 UNCHANGED <<kernArmed, kernGen>>
    /\ UNCHANGED <<fdOpen, fdGen, opGen, opInCb>>

(* Free op after cancel/completion; fixed code waits for ~opInCb[o]. *)
FreeOp(o) ==
    /\ opState[o] = "done"
    /\ (MutFreeInCb \/ ~opInCb[o])
    /\ opState' = [opState EXCEPT ![o] = "freed"]
    /\ UNCHANGED <<fdOpen, fdGen, kernArmed, kernGen, opAttached, opGen, opInCb>>

(* Terminal quiescence stuttering step once fd is permanently closed and no op is active. *)
DoneStutter ==
    /\ ~fdOpen
    /\ fdGen = 2
    /\ \A o \in Ops: opState[o] \in {"init", "freed"} /\ ~opInCb[o]
    /\ UNCHANGED vars

Next ==
    \/ \E o \in Ops: Submit(o)
    \/ CloseFd
    \/ ReuseFd
    \/ ReactorFire
    \/ \E o \in Ops: FinishCb(o)
    \/ \E o \in Ops: CancelOp(o)
    \/ \E o \in Ops: FreeOp(o)
    \/ DoneStutter

Spec == Init /\ [][Next]_vars

(* INVARIANT 1: No stale op from an earlier FD generation remains attached to a recycled FD. *)
NoRecycledFdHang ==
    fdOpen => \A o \in Ops: opAttached[o] => opGen[o] = fdGen

(* INVARIANT 2: If an active op is attached on the current open FD, the kernel watch
   must still be armed for this exact generation (never torn down by a stale cancel). *)
NoStaleFdCancel ==
    (fdOpen /\ \E o \in Ops: opAttached[o] /\ opGen[o] = fdGen)
        => (kernArmed /\ kernGen = fdGen)

(* INVARIANT 3: An op is never freed while its waker callback is executing. *)
NoCallbackUAF ==
    \A o \in Ops: opState[o] = "freed" => ~opInCb[o]

================================================================================
