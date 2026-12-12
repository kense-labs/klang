---- MODULE Blocking ----
\* sync: 5f4ee38faa9b
EXTENDS Naturals, Sequences
CONSTANT Capacity, Limit
Senders == {1,2}
\* anchor q: src/runtime/runtime_os.h:2847-2850@5f4ee38faa9b
\* anchor closed: src/runtime/runtime_os.h:2724@5f4ee38faa9b
\* anchor tries: stdlib/channel.k:243@5f4ee38faa9b
\* anchor reads: stdlib/channel.k:254@5f4ee38faa9b
\* anchor sent: model-only — successful enqueue history
\* anchor taken: model-only — successful dequeue history
\* anchor failed: model-only — terminal send failures
\* anchor sealed: model-only — accepted history at close
\* anchor bad: model-only — observed retry for an ineligible status
VARIABLES q, closed, tries, reads, sent, taken, failed, sealed, bad
vars == <<q,closed,tries,reads,sent,taken,failed,sealed,bad>>
Init == /\ q = <<>> /\ sent = <<>> /\ taken = <<>> /\ sealed = <<>>
        /\ closed = FALSE /\ failed = {} /\ bad = FALSE
        /\ tries = [i \in Senders |-> 0] /\ reads = 0
Seen == {sent[j] : j \in 1..Len(sent)}
Pending == Senders \ (Seen \cup failed)
Full == ~closed /\ Len(q) = Capacity
Empty == ~closed /\ Len(q) = 0
\* A counter at Limit denotes waiting in join, with no further fast probes.
\* anchor RetrySend: stdlib/channel.k:243-246@5f4ee38faa9b
RetrySend == \E i \in Pending :
    /\ Full /\ tries[i] < Limit
    /\ tries' = [tries EXCEPT ![i] = @+1]
    /\ bad' = (bad \/ ~Full)
    /\ UNCHANGED <<q,closed,reads,sent,taken,failed,sealed>>
\* anchor RetryRead: stdlib/channel.k:254-257@5f4ee38faa9b
RetryRead == /\ Empty /\ reads < Limit
             /\ reads' = reads+1 /\ bad' = (bad \/ ~Empty)
             /\ UNCHANGED <<q,closed,tries,sent,taken,failed,sealed>>
\* Both fast and waiting send commit under the same lock (runtime_os.h:2957).
\* anchor Send: stdlib/channel.k:244-248@5f4ee38faa9b
Send == \E i \in Pending :
    /\ ~closed /\ Len(q) < Capacity
    /\ q' = Append(q,i) /\ sent' = Append(sent,i)
    /\ UNCHANGED <<closed,tries,reads,taken,failed,sealed,bad>>
\* Closed, oversized or allocation failure terminates this call.
\* anchor Fail: src/runtime/runtime_os.h:2834-2845@5f4ee38faa9b
Fail == \E i \in Pending :
    \* Oversize rejection precedes the capacity check.
    /\ failed' = failed \cup {i}
    /\ UNCHANGED <<q,closed,tries,reads,sent,taken,sealed,bad>>
\* Each receive starts a fresh budget after a successful take.
\* anchor Take: stdlib/channel.k:255-259@5f4ee38faa9b
Take == /\ Len(q) > 0
        /\ taken' = Append(taken,Head(q)) /\ q' = Tail(q) /\ reads' = 0
        /\ UNCHANGED <<closed,tries,sent,failed,sealed,bad>>
\* anchor Close: src/runtime/runtime_os.h:2724@5f4ee38faa9b
Close == /\ ~closed /\ closed' = TRUE /\ sealed' = sent
         /\ UNCHANGED <<q,tries,reads,sent,taken,failed,bad>>
\* anchor Done: model-only — all senders have returned and channel drained
Done == /\ closed /\ Pending = {} /\ q = <<>> /\ UNCHANGED vars
Next == RetrySend \/ RetryRead \/ Send \/ Fail \/ Take \/ Close \/ Done
RetryOnly == ~bad
Bounded == reads <= Limit /\ (\A i \in Senders : tries[i] <= Limit)
Once == \A j,k \in 1..Len(sent) : j # k => sent[j] # sent[k]
Terminal == Seen \cap failed = {}
FIFO == sent = taken \o q
NoLate == closed => sent = sealed
Drain == (closed /\ Len(q) > 0) => ENABLED Take
====
