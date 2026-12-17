------------------------ MODULE CacheAndSingleflight ------------------------
EXTENDS Naturals, FiniteSets

(*
 * Enterprise GA M4 (Wave 15) TLA+ Safety Specification for:
 *   1. Bounded TTL + byte-quota LRU cache (`stdlib/cache.k`: TtlCache)
 *   2. Zero-latency OS Condvar-backed `Singleflight` coalescer (`stdlib/cache.k`)
 *)

CONSTANTS
    MAX_ENTRIES,   \* e.g. 2
    MAX_BYTES,     \* e.g. 4
    KEYS,          \* e.g. {1, 2, 3}
    WORKERS        \* e.g. {1, 2, 3}

VARIABLES
    \* --- TtlCache state ---
    c_alive,       \* subset of KEYS currently alive
    c_size,        \* function KEYS -> 0..MAX_BYTES (0 if dead)
    c_bytes,       \* tracked bytes_used
    c_active,      \* tracked active count
    \* --- Singleflight state ---
    sf_state,      \* 0 = idle, 1 = in_flight, 2 = done
    sf_wstate,     \* function WORKERS -> {"idle", "leader", "waiting", "done"}
    sf_loads       \* number of upstream loads executed in current flight epoch

vars == <<c_alive, c_size, c_bytes, c_active, sf_state, sf_wstate, sf_loads>>

RECURSIVE SumSizes(_, _)
SumSizes(S, f) ==
    IF S = {} THEN 0
    ELSE LET k == CHOOSE x \in S : TRUE
         IN f[k] + SumSizes(S \ {k}, f)

Init ==
    /\ c_alive = {}
    /\ c_size = [k \in KEYS |-> 0]
    /\ c_bytes = 0
    /\ c_active = 0
    /\ sf_state = 0
    /\ sf_wstate = [w \in WORKERS |-> "idle"]
    /\ sf_loads = 0

\* --- TtlCache actions ---
CachePut(k, sz) ==
    /\ sz \in 1..MAX_BYTES
    /\ LET alive0 == c_alive \ {k}
           bytes0 == c_bytes - c_size[k]
           act0   == Cardinality(alive0)
       IN /\ act0 < MAX_ENTRIES
          /\ bytes0 + sz <= MAX_BYTES
          /\ c_alive' = alive0 \union {k}
          /\ c_size' = [c_size EXCEPT ![k] = sz]
          /\ c_bytes' = bytes0 + sz
          /\ c_active' = act0 + 1
          /\ UNCHANGED <<sf_state, sf_wstate, sf_loads>>

CacheEvictOrDelete(k) ==
    /\ k \in c_alive
    /\ c_alive' = c_alive \ {k}
    /\ c_size' = [c_size EXCEPT ![k] = 0]
    /\ c_bytes' = c_bytes - c_size[k]
    /\ c_active' = c_active - 1
    /\ UNCHANGED <<sf_state, sf_wstate, sf_loads>>

\* --- Singleflight actions ---
SfEnterLeader(w) ==
    /\ sf_wstate[w] = "idle"
    /\ sf_state = 0
    /\ sf_state' = 1
    /\ sf_wstate' = [sf_wstate EXCEPT ![w] = "leader"]
    /\ UNCHANGED <<c_alive, c_size, c_bytes, c_active, sf_loads>>

SfEnterFollowerWait(w) ==
    /\ sf_wstate[w] = "idle"
    /\ sf_state = 1
    /\ sf_wstate' = [sf_wstate EXCEPT ![w] = "waiting"]
    /\ UNCHANGED <<c_alive, c_size, c_bytes, c_active, sf_state, sf_loads>>

SfEnterAlreadyDone(w) ==
    /\ sf_wstate[w] = "idle"
    /\ sf_state = 2
    /\ sf_wstate' = [sf_wstate EXCEPT ![w] = "done"]
    /\ UNCHANGED <<c_alive, c_size, c_bytes, c_active, sf_state, sf_loads>>

SfLeaderComplete(w) ==
    /\ sf_wstate[w] = "leader"
    /\ sf_state = 1
    /\ sf_state' = 2
    /\ sf_loads' = sf_loads + 1
    /\ sf_wstate' = [sf_wstate EXCEPT ![w] = "done"]
    /\ UNCHANGED <<c_alive, c_size, c_bytes, c_active>>

SfFollowerWake(w) ==
    /\ sf_wstate[w] = "waiting"
    /\ sf_state = 2
    /\ sf_wstate' = [sf_wstate EXCEPT ![w] = "done"]
    /\ UNCHANGED <<c_alive, c_size, c_bytes, c_active, sf_state, sf_loads>>

SfReset ==
    /\ sf_state = 2
    /\ \A w \in WORKERS : sf_wstate[w] \in {"idle", "done"}
    /\ sf_state' = 0
    /\ sf_loads' = 0
    /\ sf_wstate' = [w \in WORKERS |-> "idle"]
    /\ UNCHANGED <<c_alive, c_size, c_bytes, c_active>>

Next ==
    \/ \E k \in KEYS, sz \in 1..MAX_BYTES : CachePut(k, sz)
    \/ \E k \in KEYS : CacheEvictOrDelete(k)
    \/ \E w \in WORKERS : SfEnterLeader(w)
    \/ \E w \in WORKERS : SfEnterFollowerWait(w)
    \/ \E w \in WORKERS : SfEnterAlreadyDone(w)
    \/ \E w \in WORKERS : SfLeaderComplete(w)
    \/ \E w \in WORKERS : SfFollowerWake(w)
    \/ SfReset

Spec == Init /\ [][Next]_vars

\* --- Safety Invariants ---
TypeOK ==
    /\ c_alive \subseteq KEYS
    /\ c_active \in 0..MAX_ENTRIES
    /\ c_bytes \in 0..MAX_BYTES
    /\ sf_state \in {0, 1, 2}
    /\ sf_loads \in {0, 1}

CacheBounded ==
    /\ c_active <= MAX_ENTRIES
    /\ c_bytes <= MAX_BYTES

CacheAccountingExact ==
    /\ c_active = Cardinality(c_alive)
    /\ c_bytes = SumSizes(c_alive, c_size)

SingleflightAtMostOneLeader ==
    Cardinality({w \in WORKERS : sf_wstate[w] = "leader"}) <= 1

SingleflightSingleLoad ==
    /\ (sf_state = 2 => sf_loads = 1)
    /\ (sf_state \in {0, 1} => sf_loads = 0)

SingleflightNoPrematureFollowerDone ==
    (sf_state = 1) => (\A w \in WORKERS : sf_wstate[w] # "done")

=============================================================================
