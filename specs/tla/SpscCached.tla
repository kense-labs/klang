---- MODULE SpscCached ----
\* sync: d42325bd0503
EXTENDS Integers
CONSTANT C, Limit
\* anchor head: stdlib/spsc.k:99@d42325bd0503
\* anchor tail: stdlib/spsc.k:69@d42325bd0503
\* anchor slots: stdlib/spsc.k:66@d42325bd0503
\* anchor writing: model-only — producer between payload and cursor stores
\* anchor reading: model-only — consumer between payload load and cursor store
\* anchor sent: model-only — published sequence count
\* anchor taken: model-only — retired sequence count
\* anchor sealed: model-only — published count at close
\* anchor freed: bench/diagnostics/spsc_handoff.k:21@d42325bd0503
\* anchor seenHead: stdlib/spsc.k:59-63@d42325bd0503
\* anchor seenTail: stdlib/spsc.k:87-93@d42325bd0503
VARIABLES seenHead, seenTail, head, tail, slots, writing, reading, sent, taken, sealed, freed
vars == <<seenHead,seenTail,head,tail,slots,writing,reading,sent,taken,sealed,freed>>
Full(h) == tail = h + C \/ h = tail + C
RefreshHead == Full(seenHead)
RefreshTail == head = seenTail
End == IF tail < 0 THEN -1 - tail ELSE tail
Init == /\ seenHead = 0 /\ seenTail = 0
        /\ head = 0 /\ tail = 0 /\ slots = [i \in 0..(C-1) |-> 0]
        /\ writing = FALSE /\ reading = 0 /\ sent = 0 /\ taken = 0
        /\ sealed = -1 /\ freed = FALSE
\* anchor Write: stdlib/spsc.k:57-66@d42325bd0503
Write == /\ ~freed /\ ~writing /\ sent < Limit /\ tail >= 0
         /\ (~RefreshHead \/ ~Full(head))
         /\ seenHead' = (IF RefreshHead THEN head ELSE seenHead)
         /\ UNCHANGED seenTail
         /\ slots' = [slots EXCEPT ![tail % C] = sent + 1]
         /\ writing' = TRUE
         /\ UNCHANGED <<head,tail,reading,sent,taken,sealed,freed>>
\* anchor Publish: stdlib/spsc.k:67-69@d42325bd0503
Publish == /\ writing /\ tail' = (tail+1) % (2*C)
           /\ sent' = sent + 1 /\ writing' = FALSE
           /\ UNCHANGED <<seenHead,seenTail,head,slots,reading,taken,sealed,freed>>
\* anchor Read: stdlib/spsc.k:86-96@d42325bd0503
Read == /\ ~freed /\ reading = 0 /\ (~RefreshTail \/ head # End)
        /\ seenTail' = (IF RefreshTail THEN End ELSE seenTail)
        /\ UNCHANGED seenHead
        /\ reading' = slots[head % C]
        /\ UNCHANGED <<head,tail,slots,writing,sent,taken,sealed,freed>>
\* anchor Retire: stdlib/spsc.k:97-99@d42325bd0503
Retire == /\ reading # 0 /\ head' = (head+1) % (2*C)
          /\ taken' = taken + 1 /\ reading' = 0
          /\ UNCHANGED <<seenHead,seenTail,tail,slots,writing,sent,sealed,freed>>
\* anchor Close: stdlib/spsc.k:74-79@d42325bd0503
Close == /\ tail >= 0 /\ ~writing /\ tail' = -1 - tail /\ sealed' = sent
         /\ UNCHANGED <<seenHead,seenTail,head,slots,writing,reading,sent,taken,freed>>
\* anchor Release: bench/diagnostics/spsc_handoff.k:35-36@d42325bd0503
Release == /\ ~freed /\ tail < 0 /\ head = -1 - tail /\ reading = 0
           /\ freed' = TRUE
           /\ UNCHANGED <<seenHead,seenTail,head,tail,slots,writing,reading,sent,taken,sealed>>
\* anchor Done: model-only — terminal stutter
Done == freed /\ UNCHANGED vars
Next == Write \/ Publish \/ Read \/ Retire \/ Close \/ Release \/ Done
NoOverwrite == sent - taken + (IF writing THEN 1 ELSE 0) <= C
Published == (ENABLED Read) => taken < sent
FIFO == reading # 0 => reading = taken + 1
Closed == sealed >= 0 => sent = sealed /\ ~writing
Drain == sealed >= 0 => IF taken < sealed THEN reading # 0 \/ ENABLED Read
                        ELSE freed \/ ENABLED Release
SafeFree == freed => sealed = taken /\ ~writing /\ reading = 0
====
