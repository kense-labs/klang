---- MODULE Spsc ----
\* sync: be7f988d6c61
EXTENDS Integers
CONSTANT C, Limit
\* anchor head: stdlib/spsc.k:63@be7f988d6c61
\* anchor tail: stdlib/spsc.k:44@be7f988d6c61
\* anchor slots: stdlib/spsc.k:48@be7f988d6c61
\* anchor writing: model-only — producer between payload and cursor stores
\* anchor reading: model-only — consumer between payload load and cursor store
\* anchor sent: model-only — published sequence count
\* anchor taken: model-only — retired sequence count
\* anchor sealed: model-only — published count at close
\* anchor freed: bench/diagnostics/spsc_handoff.k:21@be7f988d6c61
VARIABLES head, tail, slots, writing, reading, sent, taken, sealed, freed
vars == <<head,tail,slots,writing,reading,sent,taken,sealed,freed>>
Init == /\ head = 0 /\ tail = 0 /\ slots = [i \in 0..(C-1) |-> 0]
        /\ writing = FALSE /\ reading = 0 /\ sent = 0 /\ taken = 0
        /\ sealed = -1 /\ freed = FALSE
\* anchor Write: stdlib/spsc.k:44-48@be7f988d6c61
Write == /\ ~freed /\ ~writing /\ sent < Limit /\ tail >= 0
         /\ tail # head + C /\ head # tail + C
         /\ slots' = [slots EXCEPT ![tail % C] = sent + 1]
         /\ writing' = TRUE
         /\ UNCHANGED <<head,tail,reading,sent,taken,sealed,freed>>
\* anchor Publish: stdlib/spsc.k:49@be7f988d6c61
Publish == /\ writing /\ tail' = (tail+1) % (2*C)
           /\ sent' = sent + 1 /\ writing' = FALSE
           /\ UNCHANGED <<head,slots,reading,taken,sealed,freed>>
\* anchor Read: stdlib/spsc.k:63-67@be7f988d6c61
Read == /\ ~freed /\ reading = 0 /\ head # tail
        /\ ~(tail < 0 /\ head = -1 - tail)
        /\ reading' = slots[head % C]
        /\ UNCHANGED <<head,tail,slots,writing,sent,taken,sealed,freed>>
\* anchor Retire: stdlib/spsc.k:68@be7f988d6c61
Retire == /\ reading # 0 /\ head' = (head+1) % (2*C)
          /\ taken' = taken + 1 /\ reading' = 0
          /\ UNCHANGED <<tail,slots,writing,sent,sealed,freed>>
\* anchor Close: stdlib/spsc.k:54-57@be7f988d6c61
Close == /\ tail >= 0 /\ ~writing /\ tail' = -1 - tail /\ sealed' = sent
         /\ UNCHANGED <<head,slots,writing,reading,sent,taken,freed>>
\* anchor Release: bench/diagnostics/spsc_handoff.k:35-36@be7f988d6c61
Release == /\ ~freed /\ tail < 0 /\ head = -1 - tail /\ reading = 0
           /\ freed' = TRUE
           /\ UNCHANGED <<head,tail,slots,writing,reading,sent,taken,sealed>>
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
