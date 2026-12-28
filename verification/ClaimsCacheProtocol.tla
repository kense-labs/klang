------------------------ MODULE ClaimsCacheProtocol ------------------------
(*
 * Formal TLA+ model of K compiler's claims verification, FFI trust-boundary
 * propagation, `abortfree` enforcement, and content-addressed build cache
 * (`cli_cache_source_id` / `cli_can_cache_sources` / `comp_format_claims`).
 *
 * Models the exact soundness properties inspired by Rattle's THREAT_MODEL:
 *   1. NoStaleCacheHit: a cached executable/verdict is never reused after
 *      source, contract strictness, FFI extern set, or compiler flags change.
 *   2. NoSilentFFIBypass: with fail_on_ffi=TRUE, any reachable extern makes
 *      an OK verdict impossible.
 *   3. AbortFreeImpliesNoKept: an OK verdict under abortfree strictness
 *      requires zero kept bounds/abort/div0/assert checks.
 *   4. ReportingNeverPoisonsCache: `k claims` and `--native-fallback-report`
 *      never write into or hit the executable cache.
 *)

EXTENDS Naturals, FiniteSets

CONSTANTS
    MaxVer,         \* Max source revision number (e.g. 2)
    CacheKeyMode    \* "sound" (full key) or "mutant_drop_flags" (planted bug)

Strictness == {"none", "checkfree", "abortfree"}
Commands   == {"build", "claims", "fallback_report", "verify_cert", "check_cert"}
CertStates == {"none", "valid", "stale", "tampered"}

VARIABLES
    srcVer,         \* Current source revision (1..MaxVer)
    strictness,     \* Current function strictness mode
    hasKeptCheck,   \* TRUE iff an unproved bounds/abort/assert/div0 check exists
    hasFFI,         \* TRUE iff any transitive extern/FFI call is reachable
    noRestrict,     \* Compiler flag --no-restrict
    failOnFFI,      \* Flag --fail-on-assumed-ffi
    cache,          \* Set of cached build records: [key |-> ..., ver |-> ..., strict |-> ..., ffi |-> ..., nr |-> ...]
    lastCmd,        \* Last executed command
    lastVerdict,    \* "none" | "ok" | "fail"
    lastFromCache,  \* TRUE if last build hit cache
    lastServedVer,  \* Snapshot of served build metadata to check freshness
    lastServedStrict,
    lastServedFFI,
    lastServedNR,
    certState,      \* Offline proof-certificate state: "none" | "valid" | "stale" | "tampered"
    lastBOk,        \* Last cross-check builtin verdict
    lastZOk         \* Last cross-check z3 verdict

vars == <<srcVer, strictness, hasKeptCheck, hasFFI, noRestrict, failOnFFI,
          cache, lastCmd, lastVerdict, lastFromCache,
          lastServedVer, lastServedStrict, lastServedFFI, lastServedNR, certState,
          lastBOk, lastZOk>>

CacheKey(v, kept, st, ffi, nr) ==
    IF CacheKeyMode = "sound"
    THEN <<2, v, kept, st, ffi, nr>>         \* cache-schema-v2 + full parsed source & flags digest
    ELSE <<1, v, kept, "ignored", ffi, nr>>  \* planted mutant: omits strictness from key

CanCache(cmd) == cmd = "build"

ClaimsPass(st, kept, ffi, fffi) ==
    /\ (st \in {"checkfree", "abortfree"} => ~kept)
    /\ (fffi => ~ffi)

Init ==
    /\ srcVer = 1
    /\ strictness = "none"
    /\ hasKeptCheck = FALSE
    /\ hasFFI = FALSE
    /\ noRestrict = FALSE
    /\ failOnFFI = FALSE
    /\ cache = {}
    /\ lastCmd = "build"
    /\ lastVerdict = "none"
    /\ lastFromCache = FALSE
    /\ lastServedVer = 1
    /\ lastServedStrict = "none"
    /\ lastServedFFI = FALSE
    /\ lastServedNR = FALSE
    /\ certState = "none"
    /\ lastBOk = FALSE
    /\ lastZOk = FALSE

\* Edit source, strictness, checks, or FFI (clears previous command verdict until next run)
EditProgram ==
    /\ \E v \in 1..MaxVer, st \in Strictness, kept \in BOOLEAN, ffi \in BOOLEAN :
        /\ srcVer' = v
        /\ strictness' = st
        /\ hasKeptCheck' = kept
        /\ hasFFI' = ffi
        /\ certState' = IF certState = "valid" /\ (v # srcVer \/ st # strictness \/ kept # hasKeptCheck \/ ffi # hasFFI)
                        THEN "stale"
                        ELSE certState
    /\ lastVerdict' = "none"
    /\ lastFromCache' = FALSE
    /\ UNCHANGED <<noRestrict, failOnFFI, cache, lastCmd,
                   lastServedVer, lastServedStrict, lastServedFFI, lastServedNR, lastBOk, lastZOk>>

ToggleFlags ==
    /\ \E nr \in BOOLEAN, fffi \in BOOLEAN :
        /\ noRestrict' = nr
        /\ failOnFFI' = fffi
    /\ lastVerdict' = "none"
    /\ lastFromCache' = FALSE
    /\ UNCHANGED <<srcVer, strictness, hasKeptCheck, hasFFI, cache, lastCmd,
                   lastServedVer, lastServedStrict, lastServedFFI, lastServedNR, certState, lastBOk, lastZOk>>

\* Run `k build`: may hit cache ONLY if key matches; on miss, compile & verify
RunBuild ==
    LET k == CacheKey(srcVer, hasKeptCheck, strictness, hasFFI, noRestrict)
        hits == {e \in cache : e.key = k}
    IN
    /\ lastCmd' = "build"
    /\ IF hits # {}
       THEN \E e \in hits :
            /\ lastFromCache' = TRUE
            /\ lastVerdict' = "ok"
            /\ lastServedVer' = e.ver
            /\ lastServedStrict' = e.strict
            /\ lastServedFFI' = e.ffi
            /\ lastServedNR' = e.nr
            /\ UNCHANGED cache
       ELSE /\ lastFromCache' = FALSE
            /\ IF ClaimsPass(strictness, hasKeptCheck, hasFFI, FALSE)
               THEN /\ lastVerdict' = "ok"
                    /\ lastServedVer' = srcVer
                    /\ lastServedStrict' = strictness
                    /\ lastServedFFI' = hasFFI
                    /\ lastServedNR' = noRestrict
                    /\ IF Cardinality(cache) < 2
                       THEN cache' = cache \cup {[key |-> k, ver |-> srcVer, strict |-> strictness,
                                                  ffi |-> hasFFI, nr |-> noRestrict]}
                       ELSE \E evict \in cache :
                            cache' = (cache \ {evict}) \cup {[key |-> k, ver |-> srcVer, strict |-> strictness,
                                                              ffi |-> hasFFI, nr |-> noRestrict]}
               ELSE /\ lastVerdict' = "fail"
                    /\ UNCHANGED <<cache, lastServedVer, lastServedStrict, lastServedFFI, lastServedNR>>
    /\ UNCHANGED <<srcVer, strictness, hasKeptCheck, hasFFI, noRestrict, failOnFFI, certState, lastBOk, lastZOk>>

\* Run `k claims` or `--native-fallback-report`: never uses or mutates executable cache
RunClaims ==
    /\ lastCmd' = "claims"
    /\ lastFromCache' = FALSE
    /\ lastVerdict' = IF ClaimsPass(strictness, hasKeptCheck, hasFFI, failOnFFI) THEN "ok" ELSE "fail"
    /\ lastServedVer' = srcVer
    /\ lastServedStrict' = strictness
    /\ lastServedFFI' = hasFFI
    /\ lastServedNR' = noRestrict
    /\ UNCHANGED <<srcVer, strictness, hasKeptCheck, hasFFI, noRestrict, failOnFFI, cache, certState, lastBOk, lastZOk>>

RunFallbackReport ==
    /\ lastCmd' = "fallback_report"
    /\ lastFromCache' = FALSE
    /\ lastVerdict' = "ok"
    /\ UNCHANGED <<srcVer, strictness, hasKeptCheck, hasFFI, noRestrict, failOnFFI, cache,
                   lastServedVer, lastServedStrict, lastServedFFI, lastServedNR, certState, lastBOk, lastZOk>>

\* Run `k verify --proof-cert`: issues tamper-evident certificate ONLY when all specs pass
RunVerifyCert ==
    /\ lastCmd' = "verify_cert"
    /\ lastFromCache' = FALSE
    /\ lastVerdict' = IF CacheKeyMode = "mutant_cert_skip_check"
                      THEN "ok"
                      ELSE IF ClaimsPass(strictness, hasKeptCheck, hasFFI, failOnFFI) THEN "ok" ELSE "fail"
    /\ certState' = IF (CacheKeyMode = "mutant_cert_skip_check" \/ ClaimsPass(strictness, hasKeptCheck, hasFFI, failOnFFI))
                    THEN "valid"
                    ELSE certState
    /\ lastServedVer' = srcVer
    /\ lastServedStrict' = strictness
    /\ lastServedFFI' = hasFFI
    /\ lastServedNR' = noRestrict
    /\ UNCHANGED <<srcVer, strictness, hasKeptCheck, hasFFI, noRestrict, failOnFFI, cache, lastBOk, lastZOk>>

\* Adversary tampers with an on-disk proof certificate JSON file
TamperCert ==
    /\ certState \in {"valid", "stale"}
    /\ certState' = "tampered"
    /\ lastVerdict' = "none"
    /\ lastFromCache' = FALSE
    /\ UNCHANGED <<srcVer, strictness, hasKeptCheck, hasFFI, noRestrict, failOnFFI, cache,
                   lastCmd, lastServedVer, lastServedStrict, lastServedFFI, lastServedNR, lastBOk, lastZOk>>

\* Run `k verify --verify-cert <cert.json> <file.k>`: offline SHA-256 verification
RunCheckCert ==
    /\ lastCmd' = "check_cert"
    /\ lastFromCache' = FALSE
    /\ lastVerdict' = IF CacheKeyMode = "mutant_verify_cert_skip_hash"
                      THEN "ok"
                      ELSE IF certState = "valid" THEN "ok" ELSE "fail"
    /\ UNCHANGED <<srcVer, strictness, hasKeptCheck, hasFFI, noRestrict, failOnFFI, cache,
                   lastServedVer, lastServedStrict, lastServedFFI, lastServedNR, certState, lastBOk, lastZOk>>
    \* Run `k verify --cross-check` below

\* Run `k verify --cross-check`: differentially run builtin + z3 (fail closed on any disagreement)
RunCrossCheck ==
    \E bOk \in BOOLEAN, zOk \in BOOLEAN :
        /\ lastCmd' = "cross_check"
        /\ lastFromCache' = FALSE
        /\ lastBOk' = bOk
        /\ lastZOk' = zOk
        /\ lastVerdict' = IF CacheKeyMode = "mutant_cross_check_accept_disagree"
                          THEN IF (bOk \/ zOk) THEN "ok" ELSE "fail"
                          ELSE IF (bOk /\ zOk /\ ClaimsPass(strictness, hasKeptCheck, hasFFI, failOnFFI)) THEN "ok" ELSE "fail"
        /\ lastServedVer' = srcVer
        /\ lastServedStrict' = strictness
        /\ lastServedFFI' = hasFFI
        /\ lastServedNR' = noRestrict
        /\ UNCHANGED <<srcVer, strictness, hasKeptCheck, hasFFI, noRestrict, failOnFFI, cache, certState, lastBOk, lastZOk>>

Next ==
    \/ EditProgram
    \/ ToggleFlags
    \/ RunBuild
    \/ RunClaims
    \/ RunFallbackReport
    \/ RunVerifyCert
    \/ TamperCert
    \/ RunCheckCert
    \/ RunCrossCheck

Spec == Init /\ [][Next]_vars

\* ---- Safety Invariants ----

NoStaleCacheHit ==
    (lastCmd = "build" /\ lastFromCache) =>
        /\ lastServedVer = srcVer
        /\ lastServedStrict = strictness
        /\ lastServedFFI = hasFFI
        /\ lastServedNR = noRestrict

NoSilentFFIBypass ==
    (lastCmd = "claims" /\ failOnFFI /\ hasFFI) => (lastVerdict # "ok")

AbortFreeImpliesNoKept ==
    (lastCmd \in {"build", "claims"} /\ lastVerdict = "ok" /\ strictness = "abortfree") =>
        ~hasKeptCheck

ReportingNeverHitsCache ==
    (lastCmd \in {"claims", "fallback_report", "verify_cert", "check_cert", "cross_check"}) => ~lastFromCache

CertBindsAllSpecs ==
    (lastCmd = "verify_cert" /\ lastVerdict = "ok") =>
        /\ ClaimsPass(strictness, hasKeptCheck, hasFFI, failOnFFI)
        /\ lastServedVer = srcVer
        /\ lastServedStrict = strictness
        /\ lastServedFFI = hasFFI
        /\ lastServedNR = noRestrict
        /\ ~lastFromCache

VerifyCertDetectsTampering ==
    (lastCmd = "check_cert" /\ lastVerdict = "ok") =>
        /\ certState = "valid"
        /\ ~lastFromCache

CrossCheckDisagreementFailsClosed ==
    (lastCmd = "cross_check" /\ lastVerdict = "ok") =>
        /\ lastBOk
        /\ lastZOk
        /\ ClaimsPass(strictness, hasKeptCheck, hasFFI, failOnFFI)
        /\ ~lastFromCache

============================================================================
