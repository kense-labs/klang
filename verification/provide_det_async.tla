---- MODULE provide_det_async ----
EXTENDS Naturals, FiniteSets

CONSTANTS Mode

Tasks == {1, 2}
Deadlines == [t \in Tasks |-> IF t = 1 THEN 4 ELSE 1]

VARIABLES now, tState, winner, scopeExited, activeClock, workerState, workerAttached, provRef, workerNetCon

vars == <<now, tState, winner, scopeExited, activeClock, workerState, workerAttached, provRef, workerNetCon>>

Init ==
    /\ now = 0
    /\ tState = [t \in Tasks |-> "armed"]
    /\ winner = 0
    /\ scopeExited = FALSE
    /\ activeClock = TRUE
    /\ workerState = "none"
    /\ workerAttached = FALSE
    /\ provRef = 1
    /\ workerNetCon = FALSE

ArmedTasks == {t \in Tasks : tState[t] = "armed"}

MinDeadline(S) == CHOOSE d \in {Deadlines[t] : t \in S} : \A x \in S : d <= Deadlines[x]
MaxDeadline(S) == CHOOSE d \in {Deadlines[t] : t \in S} : \A x \in S : d >= Deadlines[x]

AdvanceToMinDeadline ==
    /\ activeClock
    /\ winner = 0
    /\ ArmedTasks # {}
    /\ \A t \in Tasks : tState[t] # "woken"
    /\ LET target == IF Mode = "mutant_advance_max" THEN MaxDeadline(ArmedTasks) ELSE MinDeadline(ArmedTasks)
           nextNow == IF target > now THEN target ELSE now
       IN /\ now' = nextNow
          /\ tState' = [t \in Tasks |->
                IF tState[t] = "armed" /\ Deadlines[t] <= nextNow THEN "woken" ELSE tState[t]]
          /\ UNCHANGED <<winner, scopeExited, activeClock, workerState, workerAttached, provRef, workerNetCon>>

CompleteWinner(t) ==
    /\ activeClock
    /\ winner = 0
    /\ tState[t] = "woken"
    /\ winner' = t
    /\ tState' = [x \in Tasks |->
          IF x = t THEN "finished"
          ELSE IF Mode = "mutant_skip_cancel" THEN tState[x]
          ELSE "cancelled"]
    /\ UNCHANGED <<now, scopeExited, activeClock, workerState, workerAttached, provRef, workerNetCon>>

DrainCancelled(t) ==
    /\ activeClock
    /\ tState[t] = "cancelled"
    /\ tState' = [tState EXCEPT ![t] = "finished"]
    /\ UNCHANGED <<now, winner, scopeExited, activeClock, workerState, workerAttached, provRef, workerNetCon>>

SpawnWorker ==
    /\ activeClock
    /\ workerState = "none"
    /\ workerState' = "running"
    /\ workerAttached' = IF Mode = "mutant_worker_escape" THEN FALSE ELSE TRUE
    /\ workerNetCon' = IF Mode = "mutant_drop_net_console" THEN FALSE ELSE TRUE
    /\ provRef' = IF Mode = "mutant_forget_refcount" THEN provRef ELSE provRef + 1
    /\ UNCHANGED <<now, tState, winner, scopeExited, activeClock>>

WorkerExit ==
    /\ workerState = "running"
    /\ workerState' = "done"
    /\ workerAttached' = FALSE
    /\ workerNetCon' = FALSE
    /\ provRef' = IF provRef > 0 THEN provRef - 1 ELSE 0
    /\ UNCHANGED <<now, tState, winner, scopeExited, activeClock>>

ExitScope ==
    /\ ~scopeExited
    /\ winner # 0
    /\ \A t \in Tasks : tState[t] = "finished"
    /\ scopeExited' = TRUE
    /\ activeClock' = IF Mode = "mutant_leak_clock" THEN TRUE ELSE FALSE
    /\ provRef' = IF provRef > 0 THEN provRef - 1 ELSE 0
    /\ UNCHANGED <<now, tState, winner, workerState, workerAttached, workerNetCon>>

DoneStutter ==
    /\ scopeExited
    /\ workerState # "running"
    /\ UNCHANGED vars

Next ==
    \/ AdvanceToMinDeadline
    \/ \E t \in Tasks : CompleteWinner(t)
    \/ \E t \in Tasks : DrainCancelled(t)
    \/ SpawnWorker
    \/ WorkerExit
    \/ ExitScope
    \/ DoneStutter

Spec == Init /\ [][Next]_vars

TypeOK ==
    /\ now \in 0..4
    /\ tState \in [Tasks -> {"armed", "woken", "cancelled", "finished"}]
    /\ winner \in {0, 1, 2}
    /\ scopeExited \in BOOLEAN
    /\ activeClock \in BOOLEAN
    /\ workerState \in {"none", "running", "done"}
    /\ workerAttached \in BOOLEAN
    /\ provRef \in 0..2
    /\ workerNetCon \in BOOLEAN

MonotonicVirtualClock ==
    winner # 0 => now >= Deadlines[winner]

EarliestDeadlineWins ==
    winner # 0 => \A t \in Tasks : Deadlines[winner] <= Deadlines[t]

WinnerCancelsLoser ==
    winner # 0 => \A t \in Tasks : t # winner => tState[t] \in {"cancelled", "finished"}

ScopeExitRestoresClock ==
    scopeExited => (~activeClock /\ \A t \in Tasks : tState[t] = "finished")

WorkerNeverEscapesHost ==
    workerState = "running" => (workerAttached /\ workerNetCon)

ProviderRefcountSafe ==
    /\ (workerState = "running" => provRef >= 1)
    /\ ((scopeExited /\ workerState # "running") => provRef = 0)

====
