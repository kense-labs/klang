---------------------------- MODULE CordisTcpStream ----------------------------
(*
 * TLA+ specification of Cordis TCP stream ring-buffer wakeups and dual-owner
 * lifecycle (`extensions/cordis/pkg/cordis_tcp.k`: `tcp_stream_poll_raw`,
 * `tcp_stream_arm_raw`, `tcp_stream_take_raw`, `tcp_stream_close_raw`,
 * `tcp_stream_finish_raw`).
 *
 * Models capacity Cap = 2 ring buffer, pump task lifecycle (`pumpLive`),
 * reader handle lifecycle (`readerOpen`), waker arming (`wakerArmed`), and
 * full-queue stall (`pumpBlockedFull`).
 *
 * Proves:
 *   1. NoLostWakeup: if pump is parked waiting for space (`pumpBlockedFull`)
 *      and `queued < Cap`, a wakeup must already have been delivered (`wakePending`).
 *   2. NoStreamDoubleFree: `stream_destroy` executes at most once (`destroyCount <= 1`).
 *   3. NoStreamLeak: once both reader and pump are closed, `destroyCount = 1`.
 *
 * Planted mutants (FALSE in production model; TRUE breaks invariants):
 *   - MutWakeBeforeDec: fires waker before decrementing `queued` outside mutex
 *     (original Pass-2 bug in `tcp_stream_take_raw`).
 *   - MutRacyDestroy: reads `FL_PUMP_LIVE`/`FL_READER_OPEN` unlocked (original
 *     Pass-2 bug in `tcp_stream_close_raw` / `tcp_stream_finish_raw`).
 *)
EXTENDS Naturals

CONSTANTS MutWakeBeforeDec, MutRacyDestroy

Cap == 2

VARIABLES
    queued,          \* 0..Cap chunks in ring buffer
    pumpLive,        \* TRUE while pump foreign task owns its reference
    readerOpen,      \* TRUE while reader handle owns its reference
    wakerArmed,      \* TRUE if pump task armed waker waiting for queue space
    pumpBlockedFull, \* TRUE if pump poll returned PENDING solely due to queued = Cap
    wakePending,     \* TRUE if a wakeup signal was delivered to pump executor
    closeReadLive,   \* For MutRacyDestroy: reader cached FL_PUMP_LIVE unlocked
    finishReadOpen,  \* For MutRacyDestroy: finish cached FL_READER_OPEN unlocked
    takeWokeEarly,   \* For MutWakeBeforeDec: take fired wake before decrementing queued
    destroyCount     \* Number of times stream_destroy(s) was called

vars == <<queued, pumpLive, readerOpen, wakerArmed, pumpBlockedFull, wakePending,
          closeReadLive, finishReadOpen, takeWokeEarly, destroyCount>>

TypeOK ==
    /\ queued \in 0..Cap
    /\ pumpLive \in BOOLEAN
    /\ readerOpen \in BOOLEAN
    /\ wakerArmed \in BOOLEAN
    /\ pumpBlockedFull \in BOOLEAN
    /\ wakePending \in BOOLEAN
    /\ closeReadLive \in {"none", "true", "false"}
    /\ finishReadOpen \in {"none", "true", "false"}
    /\ takeWokeEarly \in BOOLEAN
    /\ destroyCount \in 0..2

Init ==
    /\ queued = 0
    /\ pumpLive = TRUE
    /\ readerOpen = TRUE
    /\ wakerArmed = FALSE
    /\ pumpBlockedFull = FALSE
    /\ wakePending = FALSE
    /\ closeReadLive = "none"
    /\ finishReadOpen = "none"
    /\ takeWokeEarly = FALSE
    /\ destroyCount = 0

(* Worker pushes one chunk into the ring buffer when space exists. *)
WorkerPush ==
    /\ pumpLive
    /\ queued < Cap
    /\ ~takeWokeEarly
    /\ queued' = queued + 1
    /\ UNCHANGED <<pumpLive, readerOpen, wakerArmed, pumpBlockedFull, wakePending,
                   closeReadLive, finishReadOpen, takeWokeEarly, destroyCount>>

(* Pump polls and sees queued = Cap -> returns PENDING, then executor calls arm(). *)
PumpParkFull ==
    /\ pumpLive
    /\ queued = Cap
    /\ ~pumpBlockedFull
    /\ wakerArmed' = TRUE
    /\ pumpBlockedFull' = TRUE
    /\ wakePending' = FALSE
    /\ UNCHANGED <<queued, pumpLive, readerOpen, closeReadLive, finishReadOpen,
                   takeWokeEarly, destroyCount>>

(* Pump executor consumes a pending wakeup and re-polls. *)
PumpWakePoll ==
    /\ pumpLive
    /\ pumpBlockedFull
    /\ wakePending
    /\ IF queued < Cap THEN
           /\ pumpBlockedFull' = FALSE
           /\ wakerArmed' = FALSE
           /\ wakePending' = FALSE
       ELSE
           (* Re-polled while queued STILL == Cap (happens in MutWakeBeforeDec!):
              poll sees full, re-arms waker (which will NEVER be fired again)! *)
           /\ pumpBlockedFull' = TRUE
           /\ wakerArmed' = TRUE
           /\ wakePending' = FALSE
    /\ UNCHANGED <<queued, pumpLive, readerOpen, closeReadLive, finishReadOpen,
                   takeWokeEarly, destroyCount>>

(* Fixed Take: under mu, decrements queued FIRST, then fires waker if was full. *)
TakeFixed ==
    /\ ~MutWakeBeforeDec
    /\ readerOpen
    /\ queued > 0
    /\ LET wasFull == (queued = Cap)
       IN /\ queued' = queued - 1
          /\ IF wasFull /\ wakerArmed THEN
                 /\ wakerArmed' = FALSE
                 /\ wakePending' = TRUE
             ELSE
                 UNCHANGED <<wakerArmed, wakePending>>
    /\ UNCHANGED <<pumpLive, readerOpen, pumpBlockedFull, closeReadLive,
                   finishReadOpen, takeWokeEarly, destroyCount>>

(* Mutant Take step 1: fires waker BEFORE decrementing queued! *)
TakeMutStep1 ==
    /\ MutWakeBeforeDec
    /\ readerOpen
    /\ queued = Cap
    /\ ~takeWokeEarly
    /\ takeWokeEarly' = TRUE
    /\ IF wakerArmed THEN
           /\ wakerArmed' = FALSE
           /\ wakePending' = TRUE
       ELSE
           UNCHANGED <<wakerArmed, wakePending>>
    /\ UNCHANGED <<queued, pumpLive, readerOpen, pumpBlockedFull, closeReadLive,
                   finishReadOpen, destroyCount>>

(* Mutant Take step 2: finally decrements queued AFTER waker already ran. *)
TakeMutStep2 ==
    /\ MutWakeBeforeDec
    /\ takeWokeEarly
    /\ queued > 0
    /\ queued' = queued - 1
    /\ takeWokeEarly' = FALSE
    /\ UNCHANGED <<pumpLive, readerOpen, wakerArmed, pumpBlockedFull, wakePending,
                   closeReadLive, finishReadOpen, destroyCount>>

(* Fixed CloseReader: under mu, clears FL_READER_OPEN; destroys iff ~pumpLive. *)
CloseReaderFixed ==
    /\ ~MutRacyDestroy
    /\ readerOpen
    /\ readerOpen' = FALSE
    /\ IF ~pumpLive THEN
           destroyCount' = destroyCount + 1
       ELSE
           UNCHANGED destroyCount
    /\ UNCHANGED <<queued, pumpLive, wakerArmed, pumpBlockedFull, wakePending,
                   closeReadLive, finishReadOpen, takeWokeEarly>>

(* Fixed FinishPump: under mu, clears FL_PUMP_LIVE; destroys iff ~readerOpen. *)
FinishPumpFixed ==
    /\ ~MutRacyDestroy
    /\ pumpLive
    /\ pumpLive' = FALSE
    /\ pumpBlockedFull' = FALSE
    /\ wakerArmed' = FALSE
    /\ wakePending' = FALSE
    /\ IF ~readerOpen THEN
           destroyCount' = destroyCount + 1
       ELSE
           UNCHANGED destroyCount
    /\ UNCHANGED <<queued, readerOpen, closeReadLive, finishReadOpen, takeWokeEarly>>

(* Mutant unlocked close/finish split into read-flag then act. *)
CloseReaderMutRead ==
    /\ MutRacyDestroy /\ readerOpen /\ closeReadLive = "none"
    /\ closeReadLive' = IF pumpLive THEN "true" ELSE "false"
    /\ UNCHANGED <<queued, pumpLive, readerOpen, wakerArmed, pumpBlockedFull, wakePending,
                   finishReadOpen, takeWokeEarly, destroyCount>>

CloseReaderMutAct ==
    /\ MutRacyDestroy /\ readerOpen /\ closeReadLive /= "none"
    /\ readerOpen' = FALSE
    /\ closeReadLive' = "none"
    /\ IF closeReadLive = "false" THEN destroyCount' = destroyCount + 1 ELSE UNCHANGED destroyCount
    /\ UNCHANGED <<queued, pumpLive, wakerArmed, pumpBlockedFull, wakePending,
                   finishReadOpen, takeWokeEarly>>

FinishPumpMutRead ==
    /\ MutRacyDestroy /\ pumpLive /\ finishReadOpen = "none"
    /\ finishReadOpen' = IF readerOpen THEN "true" ELSE "false"
    /\ UNCHANGED <<queued, pumpLive, readerOpen, wakerArmed, pumpBlockedFull, wakePending,
                   closeReadLive, takeWokeEarly, destroyCount>>

FinishPumpMutAct ==
    /\ MutRacyDestroy /\ pumpLive /\ finishReadOpen /= "none"
    /\ pumpLive' = FALSE
    /\ pumpBlockedFull' = FALSE
    /\ wakerArmed' = FALSE
    /\ wakePending' = FALSE
    /\ finishReadOpen' = "none"
    /\ IF finishReadOpen = "false" THEN destroyCount' = destroyCount + 1 ELSE UNCHANGED destroyCount
    /\ UNCHANGED <<queued, readerOpen, closeReadLive, takeWokeEarly>>

DoneStutter ==
    /\ ~readerOpen /\ ~pumpLive /\ ~takeWokeEarly
    /\ UNCHANGED vars

Next ==
    \/ WorkerPush
    \/ PumpParkFull
    \/ PumpWakePoll
    \/ TakeFixed
    \/ TakeMutStep1
    \/ TakeMutStep2
    \/ CloseReaderFixed
    \/ FinishPumpFixed
    \/ CloseReaderMutRead
    \/ CloseReaderMutAct
    \/ FinishPumpMutRead
    \/ FinishPumpMutAct
    \/ DoneStutter

Spec == Init /\ [][Next]_vars

(* INVARIANT 1: Never parked waiting for space with space already available and no wake pending. *)
NoLostWakeup ==
    (pumpLive /\ pumpBlockedFull /\ queued < Cap) => wakePending

(* INVARIANT 2: stream_destroy is never called twice. *)
NoStreamDoubleFree ==
    destroyCount <= 1

(* INVARIANT 3: Once both owners exit, stream_destroy has been called exactly once. *)
NoStreamLeak ==
    (~readerOpen /\ ~pumpLive) => (destroyCount = 1)

================================================================================
