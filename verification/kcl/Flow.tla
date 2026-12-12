------------------------------- MODULE Flow -------------------------------
EXTENDS Naturals, FiniteSets
CONSTANTS Writers, Attempts
\* sync: e1edab4506cf0adfddcc5bd1a3bcbcc9244ad752
\* anchor pc: src/k/project_graph.k:335-373@e1edab4
\* anchor left: model-only — bounded invocations per writer
\* anchor version: src/k/project_graph.k:363-370@e1edab4
\* anchor snapshot: src/k/project_graph.k:222-226@e1edab4
\* anchor disk: src/k/project_graph.k:342-346@e1edab4
\* anchor stale: model-only — record a stale replacement at publication time
\* anchor leak: model-only — remember a network request in offline mode
\* anchor bad: model-only — record acceptance of invalid strict input
\* anchor Acquire: src/k/project_graph.k:337-341@e1edab4
\* anchor Resolve: src/k/project_graph.k:348-356@e1edab4
\* anchor Stage: src/runtime/runtime_os.h:797-818@e1edab4
\* anchor Publish: src/k/project_graph.k:360-373@e1edab4
\* anchor Abort: src/k/project_graph.k:341@e1edab4
\* anchor Change: model-only — one external edit before the final snapshot check
\* anchor Replay: src/k/project_graph.k:148-174@e1edab4
\* anchor Replay: src/k/project_graph.k:342-347@e1edab4
VARIABLES pc, left, version, snapshot, disk, stale, leak, bad
W == 1..Writers
Busy == {i \in W : pc[i] # "idle"}
Init == /\ pc = [i \in W |-> "idle"]
        /\ left = [i \in W |-> Attempts]
        /\ version = 1 /\ snapshot = 0 /\ disk = 0
        /\ stale = FALSE /\ leak = FALSE /\ bad = FALSE
Acquire(i) ==
    /\ pc[i] = "idle" /\ left[i] > 0 /\ Busy = {}
    /\ pc' = [pc EXCEPT ![i] = "held"]
    /\ left' = [left EXCEPT ![i] = @ - 1]
    /\ UNCHANGED <<version, snapshot, disk, stale, leak, bad>>
Resolve(i) ==
    /\ pc[i] = "held" /\ snapshot' = version
    /\ pc' = [pc EXCEPT ![i] = "valid"]
    /\ UNCHANGED <<left, version, disk, stale, leak, bad>>
Stage(i) ==
    /\ pc[i] = "valid" /\ pc' = [pc EXCEPT ![i] = "staged"]
    /\ disk' = disk
    /\ UNCHANGED <<left, version, snapshot, stale, leak, bad>>
Publish(i) ==
    /\ pc[i] = "staged" /\ snapshot = version
    /\ disk' = snapshot /\ stale' = (snapshot # version)
    /\ pc' = [pc EXCEPT ![i] = "idle"]
    /\ UNCHANGED <<left, version, snapshot, leak, bad>>
Abort(i) ==
    /\ i \in Busy /\ pc' = [pc EXCEPT ![i] = "idle"]
    /\ disk' = disk
    /\ UNCHANGED <<left, version, snapshot, stale, leak, bad>>
Change ==
    /\ version = 1 /\ version' = 2
    /\ UNCHANGED <<pc, left, snapshot, disk, stale, leak, bad>>
Replay ==
    \E offline, cached, head, digest \in BOOLEAN :
        LET network == ~cached /\ ~offline
            ok == disk # 0 /\ disk = version /\ head /\ digest /\ (cached \/ network)
        IN /\ leak' = (offline /\ network)
           /\ bad' = (ok /\ (disk = 0 \/ disk # version \/ ~head \/ ~digest))
           /\ UNCHANGED <<pc, left, version, snapshot, disk, stale>>
Next == Change \/ Replay \/ (\E i \in W : Acquire(i) \/ Resolve(i) \/ Stage(i) \/ Publish(i) \/ Abort(i))
Exclusive == Cardinality(Busy) <= 1
Complete == disk \in 0..2
Fresh == ~stale
Offline == ~leak
Strict == ~bad
=============================================================================
