---- MODULE ResultStack ----
\* sync: 69fbc10f729c
\* One parent, serialized direct awaits, and at most one reusable result stack.
EXTENDS Naturals
CONSTANT Calls
\* anchor phase: src/runtime/runtime_tasks.h:503-519@69fbc10f729c
\* anchor parent: src/k/compiler/cg_emit.k:1345-1350@69fbc10f729c
\* anchor child: src/k/compiler/cg_body.k:8095-8103@69fbc10f729c
\* anchor copied: model-only — number of completed payload copies
\* anchor started: model-only — number of initialized children
\* anchor opens: model-only — number of successful stack allocations
\* anchor closes: model-only — number of non-null stack releases
VARIABLES phase, parent, child, copied, started, opens, closes
vars == <<phase, parent, child, copied, started, opens, closes>>
Init == /\ phase = "idle" /\ parent = FALSE /\ child = FALSE
        /\ copied = 0 /\ started = 0 /\ opens = 0 /\ closes = 0
\* anchor Start: src/k/compiler/cg_body.k:8095-8103@69fbc10f729c
Start == /\ phase = "idle" /\ started < Calls
         /\ phase' = "poll" /\ started' = started + 1
         /\ child' = parent /\ parent' = FALSE
         /\ UNCHANGED <<copied, opens, closes>>
\* anchor Park: src/runtime/runtime_tasks.h:515-518@69fbc10f729c
Park == /\ phase = "poll" /\ phase' = "pending"
        /\ UNCHANGED <<parent, child, copied, started, opens, closes>>
\* anchor Wake: src/k/compiler/cg_body.k:8202-8209@69fbc10f729c
Wake == /\ phase = "pending" /\ phase' = "poll"
        /\ UNCHANGED <<parent, child, copied, started, opens, closes>>
\* anchor Return: src/k/compiler/cg_body.k:12489-12505@69fbc10f729c
\* anchor Return: src/k/compiler/cg_emit.k:1641-1646@69fbc10f729c
Return == /\ phase = "poll" /\ phase' = "ready"
          /\ opens' = IF child THEN opens ELSE opens + 1
          /\ child' = TRUE /\ UNCHANGED <<parent, copied, started, closes>>
\* anchor Copy: src/k/compiler/cg_body.k:7858-7925@69fbc10f729c
Copy == /\ phase = "ready" /\ phase' = "copied"
        /\ copied' = copied + 1 /\ UNCHANGED <<parent, child, started, opens, closes>>
\* anchor Recycle: src/k/compiler/cg_body.k:7798-7812@69fbc10f729c
Recycle == /\ phase = "copied" /\ phase' = "idle"
           /\ parent' = child /\ child' = FALSE
           /\ UNCHANGED <<copied, started, opens, closes>>
\* anchor Abort: src/runtime/runtime_tasks.h:503-510@69fbc10f729c
\* anchor Abort: src/k/compiler/cg_emit.k:1589@69fbc10f729c
\* anchor Abort: src/k/compiler/cg_emit.k:1785@69fbc10f729c
Abort == /\ phase \in {"poll", "pending"} /\ phase' = "failed"
         /\ closes' = IF child THEN closes + 1 ELSE closes
         /\ child' = FALSE /\ UNCHANGED <<parent, copied, started, opens>>
\* anchor Finish: src/k/compiler/cg_emit.k:1531-1536@69fbc10f729c
Finish == /\ phase \in {"idle", "failed"} /\ phase' = "done"
          /\ closes' = IF parent THEN closes + 1 ELSE closes
          /\ parent' = FALSE /\ UNCHANGED <<child, copied, started, opens>>
\* anchor Done: model-only — terminal stutter
Done == phase = "done" /\ UNCHANGED vars
Next == Start \/ Park \/ Wake \/ Return \/ Copy \/ Recycle \/ Abort \/ Finish \/ Done
Exclusive == ~(parent /\ child)
AfterCopy == parent => (copied = started /\ copied > 0)
Preserved == phase = "pending" => (~parent /\ (child = (opens > 0)) /\ closes = 0)
NoDoubleRelease == closes <= opens /\ opens <= 1
NoLeak == phase = "done" => (~child /\ ~parent /\ closes = opens)
====
