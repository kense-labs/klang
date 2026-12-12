---- MODULE DllFaultCleanup ----
EXTENDS Naturals
\* sync: c9b6e092446e
\* anchor target: src/k/compiler/cg_emit.k:3008-3016@c9b6e092446e
\* anchor loaded: model-only — DLL or program lifetime
\* anchor registered: src/k/compiler/cg_emit.k:3013-3015@c9b6e092446e
\* anchor active: src/runtime_inline.h:2120-2125@c9b6e092446e
\* anchor initialized: src/k/compiler/cg_emit.k:3002-3007@c9b6e092446e
\* anchor balance: model-only — installations minus removals
\* anchor Init: model-only — fresh module
\* anchor Start: src/k/compiler/cg_emit.k:3002-3023@c9b6e092446e
\* anchor Reject: src/k/compiler/cg_emit.k:3014@c9b6e092446e
\* anchor Exit: src/k/compiler/cg_emit.k:3079@c9b6e092446e
\* anchor Exit: src/runtime_inline.h:3559-3563@c9b6e092446e
\* anchor Unload: src/runtime_inline.h:2162-2173@c9b6e092446e
\* anchor Done: model-only — terminal stutter
VARIABLES target, loaded, registered, active, initialized, balance
vars == <<target, loaded, registered, active, initialized, balance>>
Init == /\ target \in {"embedded", "separate", "other_os", "executable"}
        /\ loaded = TRUE /\ active = FALSE /\ initialized = FALSE
        /\ registered = 0 /\ balance = 0
Eligible == target = "embedded"
Start == /\ loaded /\ ~initialized
         /\ registered' = IF Eligible /\ registered = 0 THEN registered + 1 ELSE registered
         /\ initialized' = TRUE /\ active' = Eligible
         /\ balance' = IF Eligible THEN balance + 1 ELSE balance
         /\ UNCHANGED <<target, loaded>>
Reject == /\ loaded /\ ~initialized /\ Eligible /\ registered = 0
          /\ loaded' = FALSE
          /\ UNCHANGED <<target, registered, active, initialized, balance>>
Exit == /\ loaded /\ initialized
        /\ initialized' = FALSE /\ active' = FALSE
        /\ balance' = IF active THEN balance - 1 ELSE balance
        /\ UNCHANGED <<target, loaded, registered>>
Unload == /\ loaded /\ loaded' = FALSE /\ initialized' = FALSE
          /\ active' = IF registered = 1 THEN FALSE ELSE active
          /\ balance' = IF registered = 1 /\ active THEN balance - 1 ELSE balance
          /\ UNCHANGED <<target, registered>>
Done == /\ ~loaded /\ UNCHANGED vars
Next == Start \/ Reject \/ Exit \/ Unload \/ Done
Single == registered \in 0..1 /\ (~Eligible => registered = 0)
Safe == /\ (active <=> (Eligible /\ loaded /\ initialized))
        /\ (active => registered = 1)
        /\ balance = (IF active THEN 1 ELSE 0)
====
