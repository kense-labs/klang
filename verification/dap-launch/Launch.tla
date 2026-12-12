---- MODULE Launch ----
EXTENDS Naturals, Sequences
VARIABLES pending, queue, delivered, init, configured, closed, defer, verdict, client
vars == <<pending, queue, delivered, init, configured, closed, defer, verdict, client>>
Init == /\ pending = 2 /\ queue = <<>> /\ delivered = <<>>
        /\ init = FALSE /\ configured = FALSE /\ closed = FALSE
        /\ defer \in BOOLEAN /\ verdict \in BOOLEAN /\ client \in {7, 11}
Initialized == /\ ~init /\ ~closed /\ init' = TRUE
               /\ UNCHANGED <<pending,queue,delivered,configured,closed,defer,verdict,client>>
Configure == /\ init /\ ~configured /\ ~closed /\ configured' = TRUE
             /\ UNCHANGED <<pending,queue,delivered,init,closed,defer,verdict,client>>
Receive == /\ ~closed /\ Len(queue) < 2
           /\ \E id \in {1,2} : /\ (id # 2 \/ ~defer \/ configured)
                                 /\ queue' = Append(queue,id)
           /\ UNCHANGED <<pending,delivered,init,configured,closed,defer,verdict,client>>
Eof == /\ ~closed /\ closed' = TRUE /\ queue' = Append(queue,0)
       /\ UNCHANGED <<pending,delivered,init,configured,defer,verdict,client>>
Drain == /\ queue # <<>> /\ queue' = Tail(queue)
         /\ LET id == Head(queue)
                accept == pending # 0 /\ (id = 0 \/ pending = id)
            IN /\ pending' = IF accept THEN 0 ELSE pending
               /\ delivered' = IF accept THEN Append(delivered,<<client,id, id # 0 /\ verdict>>) ELSE delivered
         /\ UNCHANGED <<init,configured,closed,defer,verdict,client>>
Done == /\ closed /\ queue = <<>> /\ UNCHANGED vars
Next == Initialized \/ Configure \/ Receive \/ Eof \/ Drain \/ Done
OneReply == Len(delivered) <= 1
Match == \A j \in 1..Len(delivered) :
           LET r == delivered[j] IN
           /\ r[1] = client /\ r[2] \in {0,2}
           /\ r[3] = (r[2] = 2 /\ verdict)
           /\ (r[2] = 2 \/ closed)
Available == (init /\ ~closed /\ ~configured) => ENABLED Configure
Settled == (closed /\ queue = <<>>) => (pending = 0 /\ Len(delivered) = 1)
====
