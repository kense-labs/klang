---------------------- MODULE CircuitBreakerAndBudget ----------------------
EXTENDS Naturals

(*
 * Enterprise GA M5 (Wave 16) TLA+ Safety Specification for `stdlib/resilience.k`:
 *   1. CircuitBreaker FSM (CLOSED=0 -> OPEN=1 -> HALF_OPEN=2) with bounded probes
 *   2. RetryBudget token conservation (0 <= tokens <= MAX_TOKENS)
 *)

CONSTANTS
    FAIL_THRESHOLD,  \* e.g. 2
    HALF_OPEN_MAX,   \* e.g. 2
    MAX_TOKENS,      \* e.g. 4
    DEPOSIT,         \* e.g. 1
    WITHDRAW         \* e.g. 2

VARIABLES
    cb_state,        \* 0=CLOSED, 1=OPEN, 2=HALF_OPEN
    cb_fails,        \* 0..FAIL_THRESHOLD
    cb_probes,       \* 0..HALF_OPEN_MAX
    rb_tokens        \* 0..MAX_TOKENS

vars == <<cb_state, cb_fails, cb_probes, rb_tokens>>

Init ==
    /\ cb_state = 0
    /\ cb_fails = 0
    /\ cb_probes = 0
    /\ rb_tokens = MAX_TOKENS

\* --- CircuitBreaker actions ---
CbSuccessClosed ==
    /\ cb_state = 0
    /\ cb_fails' = 0
    /\ UNCHANGED <<cb_state, cb_probes, rb_tokens>>

CbFailClosed ==
    /\ cb_state = 0
    /\ IF cb_fails + 1 >= FAIL_THRESHOLD THEN
         /\ cb_state' = 1
         /\ cb_fails' = cb_fails + 1
       ELSE
         /\ cb_state' = 0
         /\ cb_fails' = cb_fails + 1
    /\ UNCHANGED <<cb_probes, rb_tokens>>

CbCooldownToHalfOpen ==
    /\ cb_state = 1
    /\ cb_state' = 2
    /\ cb_probes' = 0
    /\ UNCHANGED <<cb_fails, rb_tokens>>

CbAllowHalfOpenProbe ==
    /\ cb_state = 2
    /\ cb_probes < HALF_OPEN_MAX
    /\ cb_probes' = cb_probes + 1
    /\ UNCHANGED <<cb_state, cb_fails, rb_tokens>>

CbHalfOpenSuccess ==
    /\ cb_state = 2
    /\ cb_probes >= 1
    /\ cb_state' = 0
    /\ cb_fails' = 0
    /\ cb_probes' = 0
    /\ UNCHANGED <<rb_tokens>>

CbHalfOpenFail ==
    /\ cb_state = 2
    /\ cb_probes >= 1
    /\ cb_state' = 1
    /\ cb_probes' = 0
    /\ UNCHANGED <<cb_fails, rb_tokens>>

CbReset ==
    /\ cb_state' = 0
    /\ cb_fails' = 0
    /\ cb_probes' = 0
    /\ UNCHANGED <<rb_tokens>>

\* --- RetryBudget actions ---
RbDeposit ==
    /\ rb_tokens' = IF rb_tokens + DEPOSIT > MAX_TOKENS THEN MAX_TOKENS ELSE rb_tokens + DEPOSIT
    /\ UNCHANGED <<cb_state, cb_fails, cb_probes>>

RbTryRetry ==
    /\ rb_tokens >= WITHDRAW
    /\ rb_tokens' = rb_tokens - WITHDRAW
    /\ UNCHANGED <<cb_state, cb_fails, cb_probes>>

Next ==
    \/ CbSuccessClosed
    \/ CbFailClosed
    \/ CbCooldownToHalfOpen
    \/ CbAllowHalfOpenProbe
    \/ CbHalfOpenSuccess
    \/ CbHalfOpenFail
    \/ CbReset
    \/ RbDeposit
    \/ RbTryRetry

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---
TypeOK ==
    /\ cb_state \in {0, 1, 2}
    /\ cb_fails \in 0..FAIL_THRESHOLD
    /\ cb_probes \in 0..HALF_OPEN_MAX
    /\ rb_tokens \in 0..MAX_TOKENS

ClosedFailsBelowThreshold ==
    (cb_state = 0) => (cb_fails < FAIL_THRESHOLD)

NonHalfOpenZeroProbes ==
    (cb_state # 2) => (cb_probes = 0)

HalfOpenProbesBounded ==
    cb_probes <= HALF_OPEN_MAX

BudgetTokensBounded ==
    rb_tokens >= 0 /\ rb_tokens <= MAX_TOKENS

=============================================================================
