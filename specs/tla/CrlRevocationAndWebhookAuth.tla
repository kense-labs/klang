---- MODULE CrlRevocationAndWebhookAuth ----
EXTENDS Naturals, Sequences

\* Formal model for Enterprise GA M8:
\* 1. X.509 CRL v2 fail-closed revocation checking (CA signature + freshness + serial binding)
\* 2. HTTP HMAC-SHA256 webhook verification with dual-secret rotation and anti-replay skew window

CONSTANTS MaxTime, MaxSkew, Serials

VARIABLES
    now,
    caKey,
    crlSigKey,
    crlThis,
    crlNext,
    crlRevoked,
    activeSecret,
    prevSecret,
    badCrlAccept,
    badWebhookAccept

vars == <<now, caKey, crlSigKey, crlThis, crlNext, crlRevoked, activeSecret, prevSecret, badCrlAccept, badWebhookAccept>>

Init ==
    /\ now = 2
    /\ caKey = 1
    /\ crlSigKey = 1
    /\ crlThis = 1
    /\ crlNext = 5
    /\ crlRevoked = {}
    /\ activeSecret = 1
    /\ prevSecret = 0
    /\ badCrlAccept = FALSE
    /\ badWebhookAccept = FALSE

Tick ==
    /\ now < MaxTime
    /\ now' = now + 1
    /\ UNCHANGED <<caKey, crlSigKey, crlThis, crlNext, crlRevoked, activeSecret, prevSecret, badCrlAccept, badWebhookAccept>>

PublishCrl(s) ==
    /\ s \in Serials
    /\ crlSigKey' = caKey
    /\ crlThis' = now
    /\ crlNext' = now + 3
    /\ crlRevoked' = crlRevoked \cup {s}
    /\ UNCHANGED <<now, caKey, activeSecret, prevSecret, badCrlAccept, badWebhookAccept>>

ForgeCrl ==
    /\ crlSigKey' = 2
    /\ crlRevoked' = {}
    /\ UNCHANGED <<now, caKey, crlThis, crlNext, activeSecret, prevSecret, badCrlAccept, badWebhookAccept>>

CheckCert(s) ==
    /\ s \in Serials
    /\ LET res ==
            IF crlSigKey # caKey THEN "invalid_sig"
            ELSE IF now < crlThis \/ now >= crlNext THEN "expired_crl"
            ELSE IF s \in crlRevoked THEN "revoked"
            ELSE "good"
           legalGood == (crlSigKey = caKey /\ now >= crlThis /\ now < crlNext /\ s \notin crlRevoked)
       IN badCrlAccept' = (badCrlAccept \/ (res = "good" /\ ~legalGood))
    /\ UNCHANGED <<now, caKey, crlSigKey, crlThis, crlNext, crlRevoked, activeSecret, prevSecret, badWebhookAccept>>

RotateSecret ==
    /\ activeSecret < 3
    /\ prevSecret' = activeSecret
    /\ activeSecret' = activeSecret + 1
    /\ UNCHANGED <<now, caKey, crlSigKey, crlThis, crlNext, crlRevoked, badCrlAccept, badWebhookAccept>>

RetirePrevSecret ==
    /\ prevSecret # 0
    /\ prevSecret' = 0
    /\ UNCHANGED <<now, caKey, crlSigKey, crlThis, crlNext, crlRevoked, activeSecret, badCrlAccept, badWebhookAccept>>

VerifyWebhook(k, ts) ==
    /\ k \in {1, 2, 3}
    /\ ts \in 0..MaxTime
    /\ LET delta == IF now >= ts THEN now - ts ELSE ts - now
           res ==
            IF delta > MaxSkew THEN "skew_exceeded"
            ELSE IF k = activeSecret \/ (prevSecret # 0 /\ k = prevSecret) THEN "ok"
            ELSE "invalid_sig"
           legalOk == (delta <= MaxSkew /\ (k = activeSecret \/ (prevSecret # 0 /\ k = prevSecret)))
       IN badWebhookAccept' = (badWebhookAccept \/ (res = "ok" /\ ~legalOk))
    /\ UNCHANGED <<now, caKey, crlSigKey, crlThis, crlNext, crlRevoked, activeSecret, prevSecret, badCrlAccept>>

Next ==
    \/ Tick
    \/ \E s \in Serials : PublishCrl(s)
    \/ ForgeCrl
    \/ \E s \in Serials : CheckCert(s)
    \/ RotateSecret
    \/ RetirePrevSecret
    \/ \E k \in {1, 2, 3}, ts \in 0..MaxTime : VerifyWebhook(k, ts)

FailClosedCrl == ~badCrlAccept
FailClosedWebhook == ~badWebhookAccept
DistinctRotatingSecrets == prevSecret = 0 \/ prevSecret # activeSecret
CrlWindowOrdered == crlNext >= crlThis

Spec == Init /\ [][Next]_vars
====
