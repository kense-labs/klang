---- MODULE provide_det_async ----
EXTENDS Naturals, FiniteSets

CONSTANTS Mode

Tasks == {1, 2}
Deadlines == [t \in Tasks |-> IF t = 1 THEN 4 ELSE 1]

VARIABLES now, tState, winner, scopeExited, activeClock

vars == <<now, tState, winner, scopeExited, activeClock>>

Init ==
    /\ now = 0
    /\ tState = [t \in Tasks |-> "armed"]
    /\ winner = 0
    /\ scopeExited = FALSE
    /\ activeClock = TRUE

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
          /\ UNCHANGED <<winner, scopeExited, activeClock>>

CompleteWinner(t) ==
    /\ activeClock
    /\ winner = 0
    /\ tState[t] = "woken"
    /\ winner' = t
    /\ tState' = [x \in Tasks |->
          IF x = t THEN "finished"
          ELSE IF Mode = "mutant_skip_cancel" THEN tState[x]
          ELSE "cancelled"]
    /\ UNCHANGED <<now, scopeExited, activeClock>>

DrainCancelled(t) ==
    /\ activeClock
    /\ tState[t] = "cancelled"
    /\ tState' = [tState EXCEPT ![t] = "finished"]
    /\ UNCHANGED <<now, winner, scopeExited, activeClock>>

ExitScope ==
    /\ ~scopeExited
    /\ winner # 0
    /\ \A t \in Tasks : tState[t] = "finished"
    /\ scopeExited' = TRUE
    /\ activeClock' = IF Mode = "mutant_leak_clock" THEN TRUE ELSE FALSE
    /\ UNCHANGED <<now, tState, winner>>

DoneStutter ==
    /\ scopeExited
    /\ UNCHANGED vars

Next ==
    \/ AdvanceToMinDeadline
    \/ \E t \in Tasks : CompleteWinner(t)
    \/ \E t \in Tasks : DrainCancelled(t)
    \/ ExitScope
    \/ DoneStutter

Spec == Init /\ [][Next]_vars

TypeOK ==
    /\ now \in 0..4
    /\ tState \in [Tasks -> {"armed", "woken", "cancelled", "finished"}]
    /\ winner \in {0, 1, 2}
    /\ scopeExited \in BOOLEAN
    /\ activeClock \in BOOLEAN

MonotonicVirtualClock ==
    winner # 0 => now >= Deadlines[winner]

EarliestDeadlineWins ==
    winner # 0 => \A t \in Tasks : Deadlines[winner] <= Deadlines[t]

WinnerCancelsLoser ==
    winner # 0 => \A t \in Tasks : t # winner => tState[t] \in {"cancelled", "finished"}

ScopeExitRestoresClock ==
    scopeExited => (~activeClock /\ \A t \in Tasks : tState[t] = "finished")

====
