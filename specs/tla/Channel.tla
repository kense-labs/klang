---- MODULE Channel ----
\* sync: 8d4609104c89
\* Successful inline sends and takes linearize under the same bucket lock.
EXTENDS Naturals, Sequences
CONSTANT Capacity, Messages
\* anchor ring: src/runtime/runtime_os.h:2871@8d4609104c89
\* anchor count: src/runtime/runtime_os.h:3095@8d4609104c89
\* anchor head: src/runtime/runtime_os.h:3151@8d4609104c89
\* anchor tail: src/runtime/runtime_os.h:3094@8d4609104c89
\* anchor closed: src/runtime/runtime_os.h:2996@8d4609104c89
\* anchor sent: model-only — unique sequence numbers assigned at enqueue
\* anchor received: model-only — observed order of successful dequeues
\* anchor sealed: model-only — count of accepted messages when closed
VARIABLES ring, count, head, tail, closed, sent, received, sealed
vars == <<ring, count, head, tail, closed, sent, received, sealed>>
Init == /\ ring = [i \in 0..(Capacity-1) |-> 0]
        /\ count = 0 /\ head = 0 /\ tail = 0 /\ closed = FALSE
        /\ sent = 0 /\ received = <<>> /\ sealed = 0
\* anchor Send: src/runtime/runtime_os.h:3093-3118@8d4609104c89
Send == /\ sent < Messages
        /\ ~closed
        /\ count < Capacity
        /\ ring' = [ring EXCEPT ![tail] = sent+1]
        /\ tail' = (tail+1) % Capacity
        /\ count' = count+1 /\ sent' = sent+1
        /\ UNCHANGED <<head, closed, received, sealed>>
\* anchor Take: src/runtime/runtime_os.h:3145-3154@8d4609104c89
Take == /\ count > 0
        /\ received' = Append(received, ring[head])
        /\ head' = (head+1) % Capacity
        /\ count' = count-1
        /\ UNCHANGED <<tail, ring, closed, sent, sealed>>
\* anchor Close: src/runtime/runtime_os.h:2990-3008@8d4609104c89
Close == /\ ~closed /\ closed' = TRUE /\ sealed' = sent
         /\ UNCHANGED <<ring,count,head,tail,sent,received>>
\* anchor Done: model-only — terminal stutter after draining
Done == /\ closed /\ count = 0 /\ UNCHANGED vars
Next == Send \/ Take \/ Close \/ Done
Bounded == count \in 0..Capacity
FIFO == \A i \in 1..Len(received) : received[i] = i
NoLateSend == closed => sent = sealed
Drainable == closed => (Len(received) + count = sealed /\ (count > 0 => ENABLED Take))
====
