---- MODULE ByteInterval ----
\* sync: 6120f864e13f
EXTENDS Naturals
\* anchor x: model-only — enumerate the entire u8 input domain
VARIABLE x
Init == x = 0
\* anchor Advance: model-only — visit the next byte, including 255
Advance == x < 255 /\ x' = x + 1
\* anchor Done: model-only — terminal stutter
Done == x = 255 /\ UNCHANGED x
Next == Advance \/ Done
\* k_sub_u8 casts the difference back to uint8_t.
\* anchor Delta: src/runtime/runtime.h:789@6120f864e13f
Delta(lo) == (x + 256 - lo) % 256
Inside == \A lo \in 0..255 : \A hi \in lo..255 :
    (Delta(lo) <= hi - lo) <=> (x >= lo /\ x <= hi)
Outside == \A lo \in 0..255 : \A hi \in lo..255 :
    (Delta(lo) > hi - lo) <=> (x < lo \/ x > hi)
====
