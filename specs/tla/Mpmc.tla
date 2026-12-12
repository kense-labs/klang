---- MODULE Mpmc ----
\* sync: 8aa4eb5df26a
EXTENDS Naturals, Sequences, FiniteSets
CONSTANT C, Limit
W == {1,2}
R == {3,4}
All == W \cup R
\* anchor owners: stdlib/mpmc.k:93@8aa4eb5df26a
\* anchor head: stdlib/mpmc.k:116@8aa4eb5df26a
\* anchor count: stdlib/mpmc.k:89@8aa4eb5df26a
\* anchor slots: stdlib/mpmc.k:97@8aa4eb5df26a
\* anchor closed: stdlib/mpmc.k:135@8aa4eb5df26a
\* anchor exited: bench/diagnostics/mpmc_stress.k:42-44@8aa4eb5df26a
\* anchor freed: stdlib/mpmc.k:75@8aa4eb5df26a
\* anchor sent: model-only — sequence number allocated at commit
\* anchor taken: model-only — history of committed receives
\* anchor seal: model-only — accepted sequence at close
\* anchor conflict: model-only — slot overwritten before retirement
\* anchor changed: model-only — a retry changed the abstract queue
VARIABLES owners, head, count, slots, closed, exited, freed, sent, taken, seal, conflict, changed
queue == <<owners,head,count,slots,closed>>
vars == <<queue,exited,freed,sent,taken,seal,conflict,changed>>
Init == /\ owners = {} /\ head = 0 /\ count = 0 /\ closed = FALSE
        /\ slots = [j \in 0..(C-1) |-> 0]
        /\ sent = 0 /\ taken = <<>> /\ seal = 0
        /\ exited = {} /\ freed = FALSE /\ conflict = FALSE /\ changed = FALSE
TailIndex == (head + count) % C
Can(i) == IF i \in W THEN ~closed /\ count < C /\ sent < Limit ELSE count > 0
\* Successful CAS compares every field. Even after a wrap the slot is
\* derived solely from the matching word. Failed probes can only retry.
\* anchor Acquire: stdlib/mpmc.k:82-93@8aa4eb5df26a
Acquire == \E i \in All \ exited :
    /\ owners = {} /\ Can(i)
    /\ owners' = owners \cup {i}
    /\ UNCHANGED <<head,count,slots,closed,exited,freed,sent,taken,seal,conflict,changed>>
\* anchor Retry: stdlib/mpmc.k:54-58@8aa4eb5df26a
Retry == /\ exited # All
         /\ UNCHANGED queue
         /\ changed' = (changed \/ queue' # queue)
         /\ UNCHANGED <<exited,freed,sent,taken,seal,conflict>>
\* anchor Publish: stdlib/mpmc.k:97-98@8aa4eb5df26a
Publish == /\ owners \cap W # {}
           /\ conflict' = (conflict \/ slots[TailIndex] # 0)
           /\ slots' = [slots EXCEPT ![TailIndex] = sent+1]
           /\ sent' = sent+1 /\ count' = count+1 /\ owners' = {}
           /\ UNCHANGED <<head,closed,exited,freed,taken,seal,changed>>
\* Zero marks retired storage in the model only.
\* anchor Retire: stdlib/mpmc.k:116-124@8aa4eb5df26a
Retire == /\ owners \cap R # {}
          /\ taken' = Append(taken,slots[head])
          /\ slots' = [slots EXCEPT ![head] = 0]
          /\ head' = (head+1) % C /\ count' = count-1 /\ owners' = {}
          /\ UNCHANGED <<closed,exited,freed,sent,seal,conflict,changed>>
\* anchor Close: stdlib/mpmc.k:133-135@8aa4eb5df26a
Close == /\ ~closed /\ owners = {}
         /\ closed' = TRUE /\ seal' = sent
         /\ UNCHANGED <<owners,head,count,slots,exited,freed,sent,taken,conflict,changed>>
\* anchor Exit: bench/diagnostics/mpmc_stress.k:42-44@8aa4eb5df26a
Exit == \E i \in All \ exited :
    /\ closed /\ i \notin owners /\ (i \in W \/ count = 0)
    /\ exited' = exited \cup {i}
    /\ UNCHANGED <<queue,freed,sent,taken,seal,conflict,changed>>
\* anchor Release: bench/diagnostics/mpmc_stress.k:32@8aa4eb5df26a
Release == /\ exited = All /\ ~freed /\ freed' = TRUE
           /\ UNCHANGED <<queue,exited,sent,taken,seal,conflict,changed>>
\* anchor Done: model-only — terminal stutter
Done == /\ freed /\ UNCHANGED vars
Next == Acquire \/ Retry \/ Publish \/ Retire \/ Close \/ Exit \/ Release \/ Done
Exclusive == Cardinality(owners) <= 1
NoOverwrite == ~conflict
FIFO == /\ Len(taken) + count = sent
        /\ \A j \in 1..Len(taken) : taken[j] = j
CloseSafe == closed => (owners \cap W = {} /\ sent = seal)
Drain == (closed /\ count > 0) => (ENABLED Retire \/ ENABLED Acquire)
RetrySafe == ~changed
Lifetime == freed => exited = All
====
