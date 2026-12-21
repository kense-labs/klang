// The K standard library: `fsm` — deterministic table-driven finite state
// machine with transition history and BFS state reachability analysis.

namespace fsm;

import std;

struct Transition {
    from:  i32 = 0,
    event: i32 = 0,
    to:    i32 = 0,
}

root struct Machine {
    state:       i32             = 0,
    initial:     i32             = 0,
    num_states:  i32             = 0,
    transitions: Transition[>..] = [],
    history:     i32[>..]        = [],
}

fn fsm_valid_state(s: i32, num_states: i32) -> bool
    ensures iff_valid: result == (0 <= s && s < num_states)
{
    return s >= 0 && s < num_states;
}

fn init(m: Machine&, num_states: i32, initial: i32) -> bool {
    if num_states <= 0 || !fsm_valid_state(initial, num_states) { return false; }
    m.num_states = num_states;
    m.initial = initial;
    m.state = initial;
    m.transitions.resize(0);
    m.history.resize(0);
    m.history.push(initial);
    return true;
}

fn add_transition(m: Machine&, from: i32, event: i32, to: i32) -> bool {
    if !fsm_valid_state(from, m.num_states) || !fsm_valid_state(to, m.num_states) { return false; }
    for i in m.transitions.len {
        let tr = m.transitions[i];
        if tr.from == from && tr.event == event { return false; }
    }
    m.transitions.push(Transition { from: from, event: event, to: to });
    return true;
}

fn current(m: const Machine&) -> i32 { return m.state; }
fn history_slice(m: const Machine&) -> const i32[:] { return m.history[..]; }

fn can_step(m: const Machine&, event: i32) -> bool {
    for i in m.transitions.len {
        let tr = m.transitions[i];
        if tr.from == m.state && tr.event == event { return true; }
    }
    return false;
}

fn step(m: Machine&, event: i32) -> bool {
    for i in m.transitions.len {
        let tr = m.transitions[i];
        if tr.from == m.state && tr.event == event {
            m.state = tr.to;
            m.history.push(tr.to);
            return true;
        }
    }
    return false;
}

fn reset(m: Machine&) {
    m.state = m.initial;
    m.history.resize(0);
    m.history.push(m.initial);
}

// Return true iff `target` is reachable from the current state via 0 or more transitions.
fn is_reachable(m: const Machine&, target: i32) -> bool {
    if !fsm_valid_state(target, m.num_states) { return false; }
    if m.state == target { return true; }
    var visited: u8[>..] = [];
    visited.resize(m.num_states, 0);
    var queue: i32[>..] = [];
    visited[m.state] = 1;
    queue.push(m.state);
    var qh: i64 = 0;
    while qh < queue.len {
        let cur = queue[qh];
        qh += 1;
        for i in m.transitions.len {
            let tr = m.transitions[i];
            if tr.from == cur && visited[tr.to] == 0 {
                if tr.to == target { return true; }
                visited[tr.to] = 1;
                queue.push(tr.to);
            }
        }
    }
    return false;
}
