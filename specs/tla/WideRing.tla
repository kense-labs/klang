---- MODULE WideRing ----
\* sync: 960e536fe1ee
EXTENDS Naturals, Sequences, FiniteSets
CONSTANT C, Limit
W == {1,2}
R == {3,4}
\* anchor writers: stdlib/mpmc.k:101@960e536fe1ee
\* anchor readers: stdlib/mpmc.k:127@960e536fe1ee
\* anchor head: stdlib/mpmc.k:131@960e536fe1ee
\* anchor tail: stdlib/mpmc.k:105@960e536fe1ee
\* anchor sh: stdlib/mpmc.k:115@960e536fe1ee
\* anchor st: stdlib/mpmc.k:141@960e536fe1ee
\* anchor slots: stdlib/mpmc.k:117@960e536fe1ee
\* anchor writing: model-only — after payload store and before publication
\* anchor reading: stdlib/mpmc.k:143@960e536fe1ee
\* anchor sent: model-only — commit sequence number
\* anchor taken: model-only — count of retired messages
\* anchor sealed: model-only — accepted message count when close sets the tag
\* anchor closing: stdlib/mpmc.k:232@960e536fe1ee
\* anchor changed: model-only — did a failed probe alter queue contents
VARIABLES writers,readers,head,tail,sh,st,slots,writing,reading,sent,taken,sealed,closing,changed
q == <<head,tail,slots,sent,taken,sealed>>
vars == <<q,writers,readers,sh,st,writing,reading,closing,changed>>
Init == /\ writers = {} /\ readers = {} /\ closing = FALSE
        /\ head = 0 /\ tail = 0 /\ sh = 0 /\ st = 0
        /\ slots = [i \in 0..(C-1) |-> 0] /\ writing = FALSE /\ reading = 0
        /\ sent = 0 /\ taken = 0 /\ sealed = 0 /\ changed = FALSE
WriteSlot == tail % C
Full(h) == tail = h + C \/ h = tail + C
\* anchor Writer: stdlib/mpmc.k:101-106@960e536fe1ee
Writer == \E i \in W :
    /\ writers = {} /\ ~closing /\ sealed = 0 /\ sent < Limit
    /\ writers' = writers \cup {i}
    /\ UNCHANGED <<q,readers,sh,st,writing,reading,closing,changed>>
\* anchor Reader: stdlib/mpmc.k:127-132@960e536fe1ee
Reader == \E i \in R :
    /\ readers = {} /\ readers' = readers \cup {i}
    /\ UNCHANGED <<q,writers,sh,st,writing,reading,closing,changed>>
\* Refresh only when the cached cursor would block the operation.
\* anchor Store: stdlib/mpmc.k:107-117@960e536fe1ee
Store == /\ writers # {} /\ ~writing /\ (~Full(sh) \/ ~Full(head))
         /\ sh' = IF Full(sh) THEN head ELSE sh
         /\ slots' = [slots EXCEPT ![WriteSlot] = sent+1] /\ writing' = TRUE
         /\ UNCHANGED <<head,tail,sent,taken,sealed,writers,readers,st,reading,closing,changed>>
\* anchor Publish: stdlib/mpmc.k:118-119@960e536fe1ee
Publish == /\ writing /\ tail' = (tail+1) % (2*C) /\ sent' = sent+1
           /\ writers' = {} /\ writing' = FALSE
           /\ UNCHANGED <<head,slots,taken,sealed,readers,sh,st,reading,closing,changed>>
\* anchor Load: stdlib/mpmc.k:132-143@960e536fe1ee
Load == /\ readers # {} /\ reading = 0 /\ (head # st \/ head # tail)
        /\ st' = IF head = st THEN tail ELSE st
        /\ reading' = slots[head % C]
        /\ UNCHANGED <<q,writers,readers,sh,writing,closing,changed>>
\* anchor Retire: stdlib/mpmc.k:144-145@960e536fe1ee
Retire == /\ reading # 0 /\ head' = (head+1) % (2*C) /\ taken' = taken+1
          /\ readers' = {} /\ reading' = 0
          /\ UNCHANGED <<tail,slots,sent,sealed,writers,sh,st,writing,closing,changed>>
\* anchor Retry: stdlib/mpmc.k:110-113@960e536fe1ee
Retry == /\ UNCHANGED q
         /\ changed' = (changed \/ q' # q)
         /\ writers' = IF ~writing /\ Full(sh) /\ Full(head) THEN {} ELSE writers
         /\ readers' = IF reading = 0 /\ head = st /\ head = tail THEN {} ELSE readers
         /\ UNCHANGED <<sh,st,writing,reading,closing>>
\* anchor BeginClose: stdlib/mpmc.k:232@960e536fe1ee
BeginClose == /\ writers = {} /\ ~closing /\ sealed = 0 /\ closing' = TRUE
              /\ UNCHANGED <<q,writers,readers,sh,st,writing,reading,changed>>
\* A positive sealed value is one plus the count, allowing close at zero.
\* anchor Close: stdlib/mpmc.k:233-235@960e536fe1ee
Close == /\ closing /\ closing' = FALSE /\ sealed' = sent+1
         /\ UNCHANGED <<head,tail,slots,sent,taken,writers,readers,sh,st,writing,reading,changed>>
Next == Writer \/ Reader \/ Store \/ Publish \/ Load \/ Retire \/ Retry \/ BeginClose \/ Close
Exclusive == Cardinality(writers) <= 1 /\ Cardinality(readers) <= 1
Separate == ((writing \/ ENABLED Store) /\ (reading # 0 \/ ENABLED Load)) => WriteSlot # head % C
NoOverwrite == sent + (IF writing THEN 1 ELSE 0) <= taken + C
Published == (ENABLED Load) => taken < sent
FIFO == reading # 0 => reading = taken+1
CloseSafe == /\ closing => writers = {}
             /\ sealed > 0 => (sent+1 = sealed /\ writers = {})
Drain == (sealed > 0 /\ taken < sent) => (reading # 0 \/ ENABLED Load \/ ENABLED Reader)
RetrySafe == ~changed
====
