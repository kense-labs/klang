---- MODULE IoReactor ----
\* sync: 9be769621677
\* Shared-FD multi-waiter OS event-loop reactor (kqueue/epoll ONESHOT + in_cb drain).
EXTENDS Naturals, Sequences
CONSTANTS Ops, BatchCap, MaxRounds
\* anchor fdList: src/runtime/runtime_os.h:1734-1737@9be769621677
\* anchor armed: src/runtime/runtime_os.h:1852-1859@9be769621677
\* anchor state: src/runtime/runtime_os.h:1726@9be769621677
\* anchor inCb: src/runtime/runtime_os.h:1727@9be769621677
\* anchor rounds: model-only — bounded re-submissions per op (spurious wakeup re-arm)
VARIABLES fdList, armed, state, inCb, rounds
vars == <<fdList, armed, state, inCb, rounds>>

OpIds == 1..Ops
InSeq(s, x) == \E k \in 1..Len(s) : s[k] = x
Min(a, b) == IF a < b THEN a ELSE b
Remove(s, x) == SelectSeq(s, LAMBDA e : e # x)

Init == /\ fdList = <<>>
        /\ armed = FALSE
        /\ state = [i \in OpIds |-> "idle"]
        /\ inCb = [i \in OpIds |-> FALSE]
        /\ rounds = [i \in OpIds |-> 0]

\* anchor Submit: src/runtime/runtime_os.h:2129-2167@9be769621677
Submit(i) ==
    /\ state[i] \in {"idle", "ready"}
    /\ rounds[i] < MaxRounds
    /\ ~inCb[i]
    /\ fdList' = <<i >> \o fdList
    /\ armed' = TRUE
    /\ state' = [state EXCEPT ![i] = "waiting"]
    /\ rounds' = [rounds EXCEPT ![i] = @ + 1]
    /\ UNCHANGED inCb

\* anchor ReactorFire: src/runtime/runtime_os.h:2002-2016@9be769621677
ReactorFire ==
    /\ armed
    /\ Len(fdList) > 0
    /\ LET k == Min(BatchCap, Len(fdList))
           popped == SubSeq(fdList, 1, k)
           rem == SubSeq(fdList, k + 1, Len(fdList))
       IN /\ fdList' = rem
          /\ armed' = (Len(rem) > 0)
          /\ state' = [i \in OpIds |-> IF InSeq(popped, i) THEN "ready" ELSE state[i]]
          /\ inCb' = [i \in OpIds |-> IF InSeq(popped, i) THEN TRUE ELSE inCb[i]]
          /\ UNCHANGED rounds

\* anchor ReactorDeliver: src/runtime/runtime_os.h:2068-2076@9be769621677
ReactorDeliver(i) ==
    /\ inCb[i]
    /\ inCb' = [inCb EXCEPT ![i] = FALSE]
    /\ UNCHANGED <<fdList, armed, state, rounds>>

\* anchor CancelNoWait: src/runtime/runtime_os.h:2238-2246@9be769621677
CancelNoWait(i) ==
    /\ state[i] = "waiting"
    /\ LET rem == Remove(fdList, i)
       IN /\ fdList' = rem
          /\ armed' = (Len(rem) > 0)
          /\ state' = [state EXCEPT ![i] = "ready"]
          /\ UNCHANGED <<inCb, rounds>>

\* anchor DrainFree: src/runtime/runtime_os.h:2238-2249@9be769621677
DrainFree(i) ==
    /\ state[i] \in {"idle", "waiting", "ready"}
    /\ ~inCb[i]
    /\ LET rem == Remove(fdList, i)
       IN /\ fdList' = rem
          /\ armed' = (Len(rem) > 0)
          /\ state' = [state EXCEPT ![i] = "freed"]
          /\ UNCHANGED <<inCb, rounds>>

\* anchor Done: model-only — terminal stutter once all ops are drained and freed
Done ==
    /\ \A i \in OpIds : state[i] = "freed" /\ ~inCb[i]
    /\ UNCHANGED vars

Next ==
    \/ (\E i \in OpIds : Submit(i))
    \/ ReactorFire
    \/ (\E i \in OpIds : ReactorDeliver(i))
    \/ (\E i \in OpIds : CancelNoWait(i))
    \/ (\E i \in OpIds : DrainFree(i))
    \/ Done

ArmedIffNonEmpty == armed <=> (Len(fdList) > 0)
NoCallbackUAF == \A i \in OpIds : ~(state[i] = "freed" /\ (inCb[i] \/ InSeq(fdList, i)))
NoResubmitRace == \A i \in OpIds : ~(inCb[i] /\ InSeq(fdList, i))
NoDuplicateWaiter == \A a, b \in 1..Len(fdList) : a # b => fdList[a] # fdList[b]
WaitingIffInList == \A i \in OpIds : (state[i] = "waiting") <=> InSeq(fdList, i)
====
