------------------------- MODULE FluentStickyError -------------------------
EXTENDS Naturals

(*
 * Enterprise GA M7 (Wave 18) TLA+ Safety Specification for Fluent UFCS Builders
 * with Sticky Error Semantics (`stdlib/http/cors.k`, `stdlib/encoding/multipart.k`).
 *
 * Guarantees:
 *   1. Once any intermediate fluent step fails (`has_err = TRUE`), no subsequent
 *      chaining step (`StepOk`, `StepFail`, `Finish`) can clear `has_err`.
 *   2. Only explicit `Reset` returns the builder to a clean state.
 *   3. A builder with `has_err = TRUE` can never validate or finish cleanly.
 *)

CONSTANTS MAX_STEPS

VARIABLES
    has_err,      \* BOOLEAN: sticky error latch
    finished,     \* BOOLEAN: terminal finalized state
    steps,        \* 0..MAX_STEPS valid writes applied
    had_fail      \* ghost history variable: TRUE iff a failure occurred since last Reset

vars == <<has_err, finished, steps, had_fail>>

Init ==
    /\ has_err = FALSE
    /\ finished = FALSE
    /\ steps = 0
    /\ had_fail = FALSE

StepOk ==
    /\ ~finished
    /\ steps < MAX_STEPS
    /\ IF has_err THEN
         UNCHANGED <<has_err, finished, steps, had_fail>>
       ELSE
         /\ steps' = steps + 1
         /\ UNCHANGED <<has_err, finished, had_fail>>

StepFail ==
    /\ ~finished
    /\ has_err' = TRUE
    /\ had_fail' = TRUE
    /\ UNCHANGED <<finished, steps>>

Finish ==
    /\ ~finished
    /\ IF has_err THEN
         UNCHANGED <<has_err, finished, steps, had_fail>>
       ELSE
         /\ finished' = TRUE
         /\ UNCHANGED <<has_err, steps, had_fail>>

Reset ==
    /\ has_err' = FALSE
    /\ finished' = FALSE
    /\ steps' = 0
    /\ had_fail' = FALSE

Next ==
    \/ StepOk
    \/ StepFail
    \/ Finish
    \/ Reset

Spec == Init /\ [][Next]_vars

TypeOK ==
    /\ has_err \in BOOLEAN
    /\ finished \in BOOLEAN
    /\ steps \in 0..MAX_STEPS
    /\ had_fail \in BOOLEAN

StickyErrorNeverLost ==
    had_fail => has_err

FinishedImpliesClean ==
    finished => (~has_err /\ ~had_fail)

StepsBounded ==
    steps <= MAX_STEPS

=============================================================================
