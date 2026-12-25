// The K standard library: `verify.model` — Pure-K Bounded Finite-State Model Checker (v1.2).
//
// Zero external dependencies; runnable directly inside `k test` in milliseconds.
// Explores all reachable states via BFS up to `(max_states, max_depth)`, checks a user
// safety invariant and optional deadlock freedom at every reachable state, and reconstructs
// the shortest counterexample action trace on violation.
//
// Complements (never replaces) K's builtin SMT prover (`k verify --solver builtin`) and
// external TLA+/TLC / Z3 system-level verification gates.
namespace verify;

import std;

const MODEL_OK:         i32 = 0;
const MODEL_INVARIANT:  i32 = 1;
const MODEL_DEADLOCK:   i32 = 2;
const MODEL_BUDGET_HIT: i32 = 3;
const MODEL_BAD_CONFIG: i32 = 4;

struct ModelConfig {
    max_states:     i64  = 4096,
    max_depth:      i64  = 64,
    check_deadlock: bool = true,
}

struct StepOut {
    next:    u64  = 0,
    enabled: bool = false,
}

root struct ModelResult {
    status:            i32      = MODEL_OK,
    explored:          i64      = 0,
    max_depth_reached: i64      = 0,
    violating_state:   u64      = 0,
    trace_actions:     i32[>..] = [],
    trace_states:      u64[>..] = [],
}

// ============================================================================
// Formally Verified Helpers (`k verify stdlib/verify/model.k --solver builtin --stats`)
// ============================================================================

pure fn model_config_valid(max_states: i64, max_depth: i64) -> bool
    ensures exact: result == (max_states >= 1 && max_states <= 1000000 && max_depth >= 0 && max_depth <= 10000)
{
    return max_states >= 1 && max_states <= 1000000 && max_depth >= 0 && max_depth <= 10000;
}

pure fn model_next_depth(depth: i64, max_depth: i64) -> i64
    requires valid: depth >= 0 && depth < max_depth && max_depth <= 10000
    ensures monotonic: result == depth + 1 && result <= max_depth
{
    return depth + 1;
}

pure fn model_bucket_index(hash_val: u64, mask: u64) -> i64
    requires valid_mask: mask >= 1 && mask <= 4194303
    ensures in_bounds: result >= 0 && result <= 4194303
{
    return (hash_val & mask) as i64;
}

pure fn model_hash_u64(x: u64) -> u64 {
    var h = x ^ (x >> 33);
    h *= 0xff51afd7ed558ccd;
    h ^= h >> 33;
    h *= 0xc4ceb9fe1a85ec53;
    return h ^ (h >> 33);
}

fn model_find_seen(keys: const u64[:], used: const u8[:], mask: u64, state: u64) -> bool {
    var slot = model_bucket_index(model_hash_u64(state), mask);
    var probes: i64 = 0;
    while probes < used.len {
        if used[slot] == 0 { return false; }
        if keys[slot] == state { return true; }
        slot = ((slot as u64 + 1) & mask) as i64;
        probes += 1;
    }
    return false;
}

fn model_insert_seen(keys: u64[:], used: u8[:], mask: u64, state: u64) -> bool {
    var slot = model_bucket_index(model_hash_u64(state), mask);
    var probes: i64 = 0;
    while probes < used.len {
        if used[slot] == 0 {
            used[slot] = 1;
            keys[slot] = state;
            return true;
        }
        if keys[slot] == state { return false; }
        slot = ((slot as u64 + 1) & mask) as i64;
        probes += 1;
    }
    return false;
}

fn model_reconstruct_trace(node_idx: i64, states: const u64[:], parents: const i64[:],
                           actions: const i32[:], out: ModelResult&) {
    var rev_st: u64[>..] = [];
    var rev_ac: i32[>..] = [];
    var cur = node_idx;
    while cur >= 0 {
        rev_st.push(states[cur]);
        if parents[cur] >= 0 {
            rev_ac.push(actions[cur]);
        }
        cur = parents[cur];
    }
    out.trace_states.clear();
    out.trace_actions.clear();
    var i = rev_st.len - 1;
    while i >= 0 {
        out.trace_states.push(rev_st[i]);
        i -= 1;
    }
    var j = rev_ac.len - 1;
    while j >= 0 {
        out.trace_actions.push(rev_ac[j]);
        j -= 1;
    }
}

// Exhaustive BFS model checker over compact `u64`-encoded finite states:
//   - `init_state`: initial encoded state
//   - `num_actions`: number of discrete transitions (`0..num_actions`)
//   - `Step(state: u64, action: i32) -> (next_state: u64, enabled: bool)`
//   - `Invariant(state: u64) -> bool`
//   - `IsTerminal(state: u64) -> bool` (deadlock is ignored on valid terminal states)
fn check_model<Inv, Term, Step>(init_state: u64, num_actions: i32, cfg: ModelConfig,
                                inv: Inv, is_term: Term, out: ModelResult&) -> bool {
    out.status = MODEL_OK;
    out.explored = 0;
    out.max_depth_reached = 0;
    out.violating_state = 0;
    out.trace_actions.clear();
    out.trace_states.clear();

    if !model_config_valid(cfg.max_states, cfg.max_depth) || num_actions <= 0 {
        out.status = MODEL_BAD_CONFIG;
        return false;
    }

    var table_cap: u64 = 16;
    while table_cap < ((cfg.max_states as u64) * 2) && table_cap < 4194304 {
        table_cap = table_cap << 1;
    }
    let mask = table_cap - 1;
    var seen_keys: u64[>..] = [];
    var seen_used: u8[>..]  = [];
    for _ in (table_cap as i64) {
        seen_keys.push(0);
        seen_used.push(0);
    }

    var q_states:  u64[>..] = [];
    var q_parents: i64[>..] = [];
    var q_actions: i32[>..] = [];
    var q_depths:  i64[>..] = [];

    let _ = model_insert_seen(seen_keys[..], seen_used[..], mask, init_state);
    q_states.push(init_state);
    q_parents.push(-1);
    q_actions.push(-1);
    q_depths.push(0);

    var head: i64 = 0;
    while head < q_states.len {
        let cur = q_states[head];
        let dep = q_depths[head];
        out.explored += 1;
        if dep > out.max_depth_reached { out.max_depth_reached = dep; }

        if !inv(cur) {
            out.status = MODEL_INVARIANT;
            out.violating_state = cur;
            model_reconstruct_trace(head, q_states[..], q_parents[..], q_actions[..], out);
            return false;
        }

        var any_enabled = false;
        var a: i32 = 0;
        while a < num_actions {
            let so = Step(cur, a);
            if so.enabled {
                let nxt = so.next;
                any_enabled = true;
                any_enabled = true;
                if dep < cfg.max_depth && !model_find_seen(seen_keys[..], seen_used[..], mask, nxt) {
                    if q_states.len >= cfg.max_states {
                        out.status = MODEL_BUDGET_HIT;
                        return false;
                    }
                    let _ = model_insert_seen(seen_keys[..], seen_used[..], mask, nxt);
                    q_states.push(nxt);
                    q_parents.push(head);
                    q_actions.push(a);
                    q_depths.push(model_next_depth(dep, cfg.max_depth));
                }
            }
            a += 1;
        }

        if cfg.check_deadlock && !any_enabled && !is_term(cur) {
            out.status = MODEL_DEADLOCK;
            out.violating_state = cur;
            model_reconstruct_trace(head, q_states[..], q_parents[..], q_actions[..], out);
            return false;
        }
        head += 1;
    }

    return true;
}
