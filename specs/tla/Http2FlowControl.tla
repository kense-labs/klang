---- MODULE Http2FlowControl ----
EXTENDS Integers, FiniteSets

(*
 * Formal TLA+ safety model for RFC 9113 HTTP/2 Flow Control, Stream Lifecycle,
 * CVE-2023-44487 Rapid-Reset Defense, and RFC 7541 HPACK Dynamic Table Eviction.
 *)

CONSTANTS
    MAX_WIN,        \* e.g. 6
    INIT_WIN,       \* e.g. 4
    MAX_CONC,       \* e.g. 2
    RST_BUDGET,     \* e.g. 2
    HPACK_MAX       \* e.g. 64

VARIABLES
    conn_win,       \* Connection send window in 0..MAX_WIN
    s1_state,       \* 0=idle, 1=open, 2=hc_local, 3=hc_remote, 4=closed
    s2_state,
    s1_win,         \* Stream 1 send window in 0..MAX_WIN
    s2_win,         \* Stream 2 send window in 0..MAX_WIN
    rst_count,      \* Accepted RST_STREAM count in 0..RST_BUDGET
    hpack_cur       \* HPACK dynamic table byte usage in 0..HPACK_MAX

vars == <<conn_win, s1_state, s2_state, s1_win, s2_win, rst_count, hpack_cur>>

ActiveCount == (IF s1_state \in {1, 2, 3} THEN 1 ELSE 0) + (IF s2_state \in {1, 2, 3} THEN 1 ELSE 0)

Init ==
    /\ conn_win = INIT_WIN
    /\ s1_state = 0
    /\ s2_state = 0
    /\ s1_win = INIT_WIN
    /\ s2_win = INIT_WIN
    /\ rst_count = 0
    /\ hpack_cur = 0

OpenS1 ==
    /\ s1_state = 0
    /\ ActiveCount < MAX_CONC
    /\ s1_state' = 1
    /\ UNCHANGED <<conn_win, s2_state, s1_win, s2_win, rst_count, hpack_cur>>

OpenS2 ==
    /\ s2_state = 0
    /\ ActiveCount < MAX_CONC
    /\ s2_state' = 1
    /\ UNCHANGED <<conn_win, s1_state, s1_win, s2_win, rst_count, hpack_cur>>

SendDataS1 ==
    /\ s1_state \in {1, 3}
    /\ conn_win >= 2
    /\ s1_win >= 2
    /\ conn_win' = conn_win - 2
    /\ s1_win' = s1_win - 2
    /\ UNCHANGED <<s1_state, s2_state, s2_win, rst_count, hpack_cur>>

WinUpdateConn ==
    /\ conn_win + 2 <= MAX_WIN
    /\ conn_win' = conn_win + 2
    /\ UNCHANGED <<s1_state, s2_state, s1_win, s2_win, rst_count, hpack_cur>>

WinUpdateS1 ==
    /\ s1_state \in {1, 2, 3}
    /\ s1_win + 2 <= MAX_WIN
    /\ s1_win' = s1_win + 2
    /\ UNCHANGED <<conn_win, s1_state, s2_state, s2_win, rst_count, hpack_cur>>

EndS1Local ==
    /\ s1_state \in {1, 3}
    /\ s1_state' = IF s1_state = 1 THEN 2 ELSE 4
    /\ UNCHANGED <<conn_win, s2_state, s1_win, s2_win, rst_count, hpack_cur>>

EndS1Remote ==
    /\ s1_state \in {1, 2}
    /\ s1_state' = IF s1_state = 1 THEN 3 ELSE 4
    /\ UNCHANGED <<conn_win, s2_state, s1_win, s2_win, rst_count, hpack_cur>>

ResetS1 ==
    /\ s1_state \in {1, 2, 3}
    /\ rst_count < RST_BUDGET
    /\ s1_state' = 4
    /\ rst_count' = rst_count + 1
    /\ UNCHANGED <<conn_win, s2_state, s1_win, s2_win, hpack_cur>>

ResetS2 ==
    /\ s2_state \in {1, 2, 3}
    /\ rst_count < RST_BUDGET
    /\ s2_state' = 4
    /\ rst_count' = rst_count + 1
    /\ UNCHANGED <<conn_win, s1_state, s1_win, s2_win, hpack_cur>>

HpackInsert ==
    /\ hpack_cur' = IF hpack_cur + 32 <= HPACK_MAX THEN hpack_cur + 32 ELSE 32
    /\ UNCHANGED <<conn_win, s1_state, s2_state, s1_win, s2_win, rst_count>>

Next ==
    \/ OpenS1 \/ OpenS2 \/ SendDataS1 \/ WinUpdateConn \/ WinUpdateS1
    \/ EndS1Local \/ EndS1Remote \/ ResetS1 \/ ResetS2 \/ HpackInsert

Spec == Init /\ [][Next]_vars

FlowWindowSafety ==
    /\ conn_win >= 0 /\ conn_win <= MAX_WIN
    /\ s1_win >= 0 /\ s1_win <= MAX_WIN
    /\ s2_win >= 0 /\ s2_win <= MAX_WIN

ConcurrencyAndRapidResetSafety ==
    /\ ActiveCount <= MAX_CONC
    /\ rst_count >= 0 /\ rst_count <= RST_BUDGET

HpackTableBoundSafety ==
    /\ hpack_cur >= 0 /\ hpack_cur <= HPACK_MAX

====
