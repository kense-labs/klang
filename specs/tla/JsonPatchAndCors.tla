----------------------- MODULE JsonPatchAndCors -----------------------
EXTENDS Naturals

(*
 * Enterprise GA M6 (Wave 17) TLA+ Safety Specification for:
 *   1. Atomic RFC 6902 JSON Patch staging (`stdlib/json/patch.k`):
 *      partial mutations are NEVER exposed to output if any operation fails.
 *   2. Fetch-spec CORS policy & decision engine (`stdlib/http/cors.k`):
 *      wildcard `*` is NEVER combined with `Access-Control-Allow-Credentials: true`,
 *      and preflight approval strictly requires allowed origin, method, and headers.
 *)

CONSTANTS
    MAX_OPS        \* e.g. 3

VARIABLES
    \* --- Atomic Patch State ---
    p_state,       \* 0=idle, 1=applying, 2=failed, 3=committed
    p_ops,         \* 0..MAX_OPS staged operations in current batch
    p_out_ver,     \* committed output version (only advances on full commit)
    \* --- CORS Decision State ---
    c_allowed,     \* BOOLEAN
    c_wildcard,    \* BOOLEAN (Access-Control-Allow-Origin: *)
    c_creds,       \* BOOLEAN (Access-Control-Allow-Credentials: true)
    c_preflight,   \* BOOLEAN
    c_method_ok,   \* BOOLEAN
    c_headers_ok   \* BOOLEAN

vars == <<p_state, p_ops, p_out_ver, c_allowed, c_wildcard, c_creds, c_preflight, c_method_ok, c_headers_ok>>

Init ==
    /\ p_state = 0
    /\ p_ops = 0
    /\ p_out_ver = 0
    /\ c_allowed = FALSE
    /\ c_wildcard = FALSE
    /\ c_creds = FALSE
    /\ c_preflight = FALSE
    /\ c_method_ok = FALSE
    /\ c_headers_ok = FALSE

\* --- Atomic Patch Actions ---
PatchBegin ==
    /\ p_state \in {0, 2, 3}
    /\ p_state' = 1
    /\ p_ops' = 0
    /\ UNCHANGED <<p_out_ver, c_allowed, c_wildcard, c_creds, c_preflight, c_method_ok, c_headers_ok>>

PatchStepOk ==
    /\ p_state = 1
    /\ p_ops < MAX_OPS
    /\ p_ops' = p_ops + 1
    /\ UNCHANGED <<p_state, p_out_ver, c_allowed, c_wildcard, c_creds, c_preflight, c_method_ok, c_headers_ok>>

PatchStepFail ==
    /\ p_state = 1
    /\ p_state' = 2
    /\ UNCHANGED <<p_ops, p_out_ver, c_allowed, c_wildcard, c_creds, c_preflight, c_method_ok, c_headers_ok>>

PatchCommit ==
    /\ p_state = 1
    /\ p_ops >= 1
    /\ p_state' = 3
    /\ p_out_ver' = IF p_out_ver < 2 THEN p_out_ver + 1 ELSE 2
    /\ UNCHANGED <<p_ops, c_allowed, c_wildcard, c_creds, c_preflight, c_method_ok, c_headers_ok>>

\* --- CORS Evaluation Actions ---
CorsEval(allow_any, allow_creds, origin_ok, preflight, m_ok, h_ok) ==
    LET pol_ok == ~(allow_any /\ allow_creds)
        ok == pol_ok /\ origin_ok /\ (~preflight \/ (m_ok /\ h_ok))
    IN /\ c_allowed' = ok
       /\ c_wildcard' = (ok /\ allow_any)
       /\ c_creds' = (ok /\ allow_creds)
       /\ c_preflight' = (ok /\ preflight)
       /\ c_method_ok' = (ok /\ m_ok)
       /\ c_headers_ok' = (ok /\ h_ok)
       /\ UNCHANGED <<p_state, p_ops, p_out_ver>>

Next ==
    \/ PatchBegin
    \/ PatchStepOk
    \/ PatchStepFail
    \/ PatchCommit
    \/ \E a, cr, o, pf, m, h \in BOOLEAN : CorsEval(a, cr, o, pf, m, h)

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---
TypeOK ==
    /\ p_state \in {0, 1, 2, 3}
    /\ p_ops \in 0..MAX_OPS
    /\ p_out_ver \in 0..2
    /\ c_allowed \in BOOLEAN
    /\ c_wildcard \in BOOLEAN
    /\ c_creds \in BOOLEAN

PatchOpsBounded ==
    p_ops <= MAX_OPS

PatchCommitRequiresAtLeastOneOp ==
    (p_state = 3) => (p_ops >= 1)

CorsNoWildcardWithCredentials ==
    ~(c_wildcard /\ c_creds)

CorsPreflightSound ==
    (c_allowed /\ c_preflight) => (c_method_ok /\ c_headers_ok)

CorsDisallowedEmitsNothing ==
    (~c_allowed) => (~c_wildcard /\ ~c_creds /\ ~c_preflight)

=============================================================================
