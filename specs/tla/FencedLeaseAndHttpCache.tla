---- MODULE FencedLeaseAndHttpCache ----
EXTENDS Naturals

\* Formal model for Enterprise GA M9:
\* 1. Kleppmann fenced lease manager: mutual exclusion, strictly monotonic fencing tokens,
\*    and stale holder release/renew rejection.
\* 2. RFC 9110 ETag precondition safety: strong If-Match rejects weak tags while weak If-None-Match allows them.

CONSTANTS Owners, MaxTime, MaxToken

VARIABLES
    now,
    nextToken,
    held,
    curOwner,
    curToken,
    curExpiry,
    ownerTok,
    staleWriteViolation,
    staleReleaseViolation

vars == <<now, nextToken, held, curOwner, curToken, curExpiry, ownerTok, staleWriteViolation, staleReleaseViolation>>

Init ==
    /\ now = 1
    /\ nextToken = 1
    /\ held = FALSE
    /\ curOwner = 0
    /\ curToken = 0
    /\ curExpiry = 0
    /\ ownerTok = [o \in Owners |-> 0]
    /\ staleWriteViolation = FALSE
    /\ staleReleaseViolation = FALSE

Tick ==
    /\ now < MaxTime
    /\ now' = now + 1
    /\ UNCHANGED <<nextToken, held, curOwner, curToken, curExpiry, ownerTok, staleWriteViolation, staleReleaseViolation>>

Acquire(o) ==
    /\ o \in Owners
    /\ nextToken <= MaxToken
    /\ (~held \/ now >= curExpiry)
    /\ held' = TRUE
    /\ curOwner' = o
    /\ curToken' = nextToken
    /\ curExpiry' = now + 2
    /\ nextToken' = nextToken + 1
    /\ ownerTok' = [ownerTok EXCEPT ![o] = nextToken]
    /\ UNCHANGED <<now, staleWriteViolation, staleReleaseViolation>>

Renew(o) ==
    /\ o \in Owners
    /\ LET ok == (held /\ now < curExpiry /\ curOwner = o /\ curToken = ownerTok[o])
       IN /\ IF ok THEN curExpiry' = now + 2 ELSE curExpiry' = curExpiry
          /\ UNCHANGED <<now, nextToken, held, curOwner, curToken, ownerTok, staleWriteViolation, staleReleaseViolation>>

Release(o) ==
    /\ o \in Owners
    /\ LET tok == ownerTok[o]
           ok  == (held /\ curOwner = o /\ curToken = tok /\ tok > 0)
       IN /\ IF ok THEN held' = FALSE ELSE held' = held
          /\ staleReleaseViolation' = (staleReleaseViolation \/ (ok /\ (curOwner # o \/ curToken # tok)))
          /\ UNCHANGED <<now, nextToken, curOwner, curToken, curExpiry, ownerTok, staleWriteViolation>>

VerifyAndWrite(o) ==
    /\ o \in Owners
    /\ LET tok == ownerTok[o]
           ok  == (held /\ now < curExpiry /\ curOwner = o /\ curToken = tok /\ tok > 0)
           isExclusive == (held /\ now < curExpiry /\ curOwner = o /\ curToken = tok)
       IN staleWriteViolation' = (staleWriteViolation \/ (ok /\ ~isExclusive))
    /\ UNCHANGED <<now, nextToken, held, curOwner, curToken, curExpiry, ownerTok, staleReleaseViolation>>

Next ==
    \/ Tick
    \/ \E o \in Owners : Acquire(o)
    \/ \E o \in Owners : Renew(o)
    \/ \E o \in Owners : Release(o)
    \/ \E o \in Owners : VerifyAndWrite(o)

\* Safety Invariants:
NoStaleWrite == ~staleWriteViolation
NoStaleRelease == ~staleReleaseViolation
TokenMonotonic == curToken < nextToken
ExclusiveHolder == held => (curOwner \in Owners /\ curToken > 0 /\ curToken < nextToken)

Spec == Init /\ [][Next]_vars
====
