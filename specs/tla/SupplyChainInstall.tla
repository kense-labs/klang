---- MODULE SupplyChainInstall ----
EXTENDS Integers, FiniteSets

(*
 * GA-5a Formal Supply Chain Verification Model
 * Anchored to: src/k/cli_update.k (sh_run_update --verify-sig) &
 *              src/k/project_cli.k (kp_publish --sign-key / kp_command --locked --offline)
 *
 * Models an adversary that can tamper with downloaded archives, forge or drop
 * SHA256SUMS.sig, or attempt downgrade replay against an existing installation.
 *)

CONSTANTS MaxVer, Mode

VARIABLES
    installedVer,    \* Current installed version (1..MaxVer)
    prevVer,         \* Previous installed version before transition (for downgrade check)
    candVer,         \* Candidate release version fetched (0 = none, 1..MaxVer)
    archiveValid,    \* TRUE iff archive SHA-256 matches SHA256SUMS entry
    sigPresent,      \* TRUE iff SHA256SUMS.sig was downloaded
    sigValid,        \* TRUE iff Ed25519 signature over SHA256SUMS verifies under pinned pubkey
    requireSig,      \* TRUE iff --verify-sig / KLANG_VERIFY_PUBKEY is active
    allowDowngrade,  \* TRUE iff --force / explicit rollback version requested
    state            \* "idle" | "fetched" | "installed" | "rejected"

vars == <<installedVer, prevVer, candVer, archiveValid, sigPresent, sigValid, requireSig, allowDowngrade, state>>

TypeOK ==
    /\ installedVer \in 1..MaxVer
    /\ prevVer \in 1..MaxVer
    /\ candVer \in 0..MaxVer
    /\ archiveValid \in BOOLEAN
    /\ sigPresent \in BOOLEAN
    /\ sigValid \in BOOLEAN
    /\ requireSig \in BOOLEAN
    /\ allowDowngrade \in BOOLEAN
    /\ state \in {"idle", "fetched", "installed", "rejected"}

Init ==
    /\ installedVer = 1
    /\ prevVer = 1
    /\ candVer = 0
    /\ archiveValid = FALSE
    /\ sigPresent = FALSE
    /\ sigValid = FALSE
    /\ requireSig \in BOOLEAN
    /\ allowDowngrade \in BOOLEAN
    /\ state = "idle"

FetchRelease ==
    /\ state = "idle"
    /\ \E v \in 1..MaxVer, aOk \in BOOLEAN, sPres \in BOOLEAN, sOk \in BOOLEAN:
        /\ candVer' = v
        /\ archiveValid' = aOk
        /\ sigPresent' = sPres
        /\ sigValid' = IF sPres THEN sOk ELSE FALSE
        /\ state' = "fetched"
    /\ UNCHANGED <<installedVer, prevVer, requireSig, allowDowngrade>>

VerifyAndInstall ==
    /\ state = "fetched"
    /\ LET shaOk == IF Mode = "mutant_skip_sha" THEN TRUE ELSE archiveValid
           sigOk == IF Mode = "mutant_skip_sig" THEN TRUE ELSE (~requireSig \/ (sigPresent /\ sigValid))
           verOk == IF Mode = "mutant_skip_downgrade" THEN TRUE ELSE (allowDowngrade \/ candVer >= installedVer)
       IN IF shaOk /\ sigOk /\ verOk
          THEN
             /\ prevVer' = installedVer
             /\ installedVer' = candVer
             /\ state' = "installed"
          ELSE
             /\ state' = "rejected"
             /\ UNCHANGED <<installedVer, prevVer>>
    /\ UNCHANGED <<candVer, archiveValid, sigPresent, sigValid, requireSig, allowDowngrade>>

Reset ==
    /\ state \in {"installed", "rejected"}
    /\ candVer' = 0
    /\ archiveValid' = FALSE
    /\ sigPresent' = FALSE
    /\ sigValid' = FALSE
    /\ state' = "idle"
    /\ UNCHANGED <<installedVer, prevVer, requireSig, allowDowngrade>>

Next == FetchRelease \/ VerifyAndInstall \/ Reset

Spec == Init /\ [][Next]_vars

\* Invariants: fail-closed on tampered archive, missing/invalid signature, and unauthorized downgrade.
SafetyNoTamperedInstall ==
    (state = "installed") => archiveValid

SafetyFailClosedOnSignature ==
    (state = "installed" /\ requireSig) => (sigPresent /\ sigValid)

SafetyNoUnauthorizedDowngrade ==
    (state = "installed" /\ ~allowDowngrade) => (installedVer >= prevVer)

====
