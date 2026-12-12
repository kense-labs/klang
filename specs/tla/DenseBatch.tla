---- MODULE DenseBatch ----
\* sync: 68e4b7f51371
EXTENDS Naturals, Sequences, FiniteSets
CONSTANT C, Limit, Width
Keys == 2..(2*C+1)
\* anchor pred: bench/klang/lru_dense.k:17@68e4b7f51371
\* anchor succ: bench/klang/lru_dense.k:16@68e4b7f51371
\* anchor val: bench/klang/lru_dense.k:45@68e4b7f51371
\* anchor count: bench/klang/lru_dense.k:25@68e4b7f51371
\* anchor order: model-only — reference sequence
\* anchor expected: model-only — reference values
\* anchor step: model-only — finite history
\* anchor Update: bench/klang/lru_dense.k:35-61@68e4b7f51371
\* anchor Access: bench/klang/lru_dense.k:44-61@68e4b7f51371
\* anchor Invalidate: bench/klang/lru_dense.k:36-43@68e4b7f51371
\* anchor Done: model-only — terminal stutter
\* anchor pending: model-only — batch of arbitrary keys and invalidation flags
\* anchor generated: model-only — operation stream before consumption
\* anchor read: model-only — operation stream consumed so far
\* anchor Generate: model-only — prepare a full or final partial batch
VARIABLES pending, generated, read, pred, succ, val, count, order, expected, step
vars == <<pending,generated,read,pred,succ,val,count,order,expected,step>>
Init ==
    /\ pending = <<>> /\ generated = <<>> /\ read = <<>>
    /\ pred = [i \in {1} \cup Keys |-> IF i=1 THEN 1 ELSE 0]
    /\ succ = pred
    /\ val = [i \in Keys |-> 0]
    /\ count = 0 /\ step = 0
    /\ order = <<>> /\ expected = val
Present == {order[j] : j \in DOMAIN order}
MinLen(s) == IF Len(s)>C THEN C ELSE Len(s)
Update(i, drop) ==
    LET hit == pred[i] # 0
        full == count = C
        cut == hit \/ (~drop /\ full)
        x == IF hit THEN i ELSE pred[1]
        p == IF cut THEN [pred EXCEPT ![succ[x]]=pred[x], ![x]=0] ELSE pred
        q == IF cut THEN [succ EXCEPT ![pred[x]]=succ[x]] ELSE succ
        rest == SelectSeq(order,LAMBDA k: k # i)
        pushed == <<i>> \o rest
    IN /\ pred' = IF drop THEN p ELSE [p EXCEPT ![i]=1, ![q[1]]=i]
       /\ succ' = IF drop THEN q ELSE [q EXCEPT ![i]=q[1], ![1]=i]
       /\ val' = IF drop THEN val ELSE [val EXCEPT ![i]=IF hit THEN @+1 ELSE i-2]
       /\ count' = IF drop THEN (IF hit THEN count-1 ELSE count)
                   ELSE (IF hit \/ full THEN count ELSE count+1)
       /\ order' = IF drop THEN rest ELSE SubSeq(pushed,1,MinLen(pushed))
       /\ expected' = IF drop THEN expected ELSE
            [expected EXCEPT ![i]=IF i \in Present THEN @+1 ELSE i-2]
Stop == IF step + Width < Limit THEN step + Width ELSE Limit
Generate ==
    /\ pending = <<>> /\ step < Limit
    /\ \E batch \in [1..(Stop-step) -> (Keys \X BOOLEAN)] :
          /\ pending' = batch /\ generated' = generated \o batch
    /\ UNCHANGED <<read, pred, succ, val, count, order, expected, step>>
Consume(drop) ==
    /\ pending # <<>> /\ Head(pending)[2] = drop
    /\ Update(Head(pending)[1],drop)
    /\ step' = step+1 /\ pending' = Tail(pending)
    /\ read' = Append(read,Head(pending)) /\ UNCHANGED generated
Access == Consume(FALSE)
Invalidate == Consume(TRUE)
Done == step = Limit /\ UNCHANGED vars
Next == Generate \/ Access \/ Invalidate \/ Done
BatchOrder == /\ generated = read \o pending
              /\ Len(read) = step /\ Len(generated) <= Limit
              /\ Len(pending) <= Width
              /\ step = Limit => pending = <<>>
Capacity == count = Len(order) /\ count <= C /\ Cardinality(Present) = count
Membership == {i \in Keys : pred[i] # 0} = Present
Links == LET chain == <<1>> \o order \o <<1>>
         IN \A j \in 1..(Len(order)+1) :
            /\ succ[chain[j]] = chain[j+1]
            /\ pred[chain[j+1]] = chain[j]
Values == \A i \in Present : val[i] = expected[i]
====
