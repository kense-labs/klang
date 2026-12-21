---- MODULE DirectAwait ----
\* sync: ac9a71364bcd
EXTENDS Naturals
\* Single await. The parent owns the destination throughout this transition.
\* anchor flags: model-only — suspension, cleanup, loans and other ABI exclusions
\* anchor phase: model-only — control point
\* anchor direct: src/k/compiler/cg_emit.k:1766-1775@ac9a71364bcd
\* anchor scratch: src/k/compiler/cg_body.k:7984-7987@ac9a71364bcd
\* anchor writes: model-only — number of direct publications
\* anchor owned: model-only — parent retains its destination
VARIABLES flags, phase, direct, scratch, writes, owned
vars == <<flags, phase, direct, scratch, writes, owned>>
Init == /\ flags \in SUBSET {"flow", "cleanup", "loan", "other"}
        /\ phase = "entry" /\ direct = FALSE /\ scratch = 0 /\ writes = 0 /\ owned = TRUE
\* anchor Choose: src/k/compiler/cg_body.k:7967-7974@ac9a71364bcd
Choose == /\ phase = "entry"
          /\ direct' = (flags = {})
          /\ phase' = IF direct' THEN "guard" ELSE "poll"
          /\ UNCHANGED <<flags, scratch, writes, owned>>
\* anchor Run: src/k/compiler/cg_body.k:7980-7989@ac9a71364bcd
Run == /\ phase = "guard" /\ phase' = "ready"
       /\ scratch' = 1 /\ writes' = writes + 1
       /\ UNCHANGED <<flags, direct, owned>>
\* anchor Cancel: src/k/compiler/cg_body.k:7978-7979@ac9a71364bcd
Cancel == /\ phase = "guard" /\ phase' = "cancelled"
          /\ owned' = owned /\ UNCHANGED <<flags, direct, scratch, writes>>
\* anchor Poll: src/k/compiler/cg_body.k:8225-8237@ac9a71364bcd
Poll == /\ phase = "poll" /\ phase' \in {"poll", "fallback"}
        /\ UNCHANGED <<flags, direct, scratch, writes, owned>>
\* anchor Done: model-only — terminal stutter
Done == phase \in {"ready", "cancelled", "fallback"} /\ UNCHANGED vars
Next == Choose \/ Run \/ Cancel \/ Poll \/ Done
Eligible == direct => flags \cap {"cleanup", "loan", "other"} = {}
FlowPoll == "flow" \in flags => phase \in {"entry", "poll", "fallback"}
Separate == phase = "ready" => scratch > 0
Once == phase = "ready" => writes = 1
Cancelled == phase = "cancelled" => (owned /\ writes = 0 /\ scratch = 0)
====
