// The K standard library: `text.aho_corasick` — pure-K Aho-Corasick linear-time
// multi-pattern string matcher with BFS failure-link construction and formally
// verified automaton state & match-offset invariants.

namespace aho_corasick;

import std;

struct AcMatch {
    pattern_id: i64  = -1,
    start:      i64  = 0,
    end:        i64  = 0,
    ok:         bool = false,
}

root struct Automaton {
    // Per-state edge list stored as linked list in parallel arrays
    head_edge: i64[>..] = [],
    fail:      i64[>..] = [],
    out_pat:   i64[>..] = [], // pattern id ending at this state, or -1
    out_link:  i64[>..] = [], // dictionary suffix link state, or -1
    edge_ch:   u8[>..]  = [],
    edge_to:   i64[>..] = [],
    edge_next: i64[>..] = [],
    pat_lens:  i64[>..] = [],
}

fn ac_valid_state(st: i64, num_states: i64) -> bool
    requires num_states > 0
    ensures ok: result == (0 <= st && st < num_states)
{
    return st >= 0 && st < num_states;
}

fn ac_match_start(end_pos: i64, pat_len: i64) -> i64
    requires 0 <= end_pos && 1 <= pat_len && pat_len - 1 <= end_pos
    ensures nonneg: result == end_pos - (pat_len - 1) && result >= 0
{
    return end_pos - (pat_len - 1);
}

fn ac_next_state_id(cur_count: i64) -> i64
    requires 0 <= cur_count && cur_count < 10000000
    ensures inc: result == cur_count + 1 && result > cur_count
{
    return cur_count + 1;
}

fn alloc_state(ac: Automaton&) -> i64 {
    let id = ac.head_edge.len;
    ac.head_edge.push(-1);
    ac.fail.push(0);
    ac.out_pat.push(-1);
    ac.out_link.push(-1);
    return id;
}

fn init(ac: Automaton&) {
    ac.head_edge.clear();
    ac.fail.clear();
    ac.out_pat.clear();
    ac.out_link.clear();
    ac.edge_ch.clear();
    ac.edge_to.clear();
    ac.edge_next.clear();
    ac.pat_lens.clear();
    let _ = alloc_state(ac); // state 0 = root
}

fn find_edge(ac: const Automaton&, st: i64, ch: u8) -> i64 {
    var e = ac.head_edge[st];
    while e >= 0 {
        if ac.edge_ch[e] == ch { return ac.edge_to[e]; }
        e = ac.edge_next[e];
    }
    return -1;
}

// Add a non-empty pattern; returns its pattern ID (>= 0), or -1 if empty.
fn add_pattern(ac: Automaton&, pat: const u8[:]) -> i64 {
    if pat.len == 0 { return -1; }
    let pid = ac.pat_lens.len;
    ac.pat_lens.push(pat.len);
    var st: i64 = 0;
    for i in pat.len {
        let ch = pat[i];
        let nxt = find_edge(ac, st, ch);
        if nxt >= 0 {
            st = nxt;
        } else {
            let ns = alloc_state(ac);
            let eid = ac.edge_ch.len;
            ac.edge_ch.push(ch);
            ac.edge_to.push(ns);
            ac.edge_next.push(ac.head_edge[st]);
            ac.head_edge[st] = eid;
            st = ns;
        }
    }
    ac.out_pat[st] = pid;
    return pid;
}

// Compute BFS failure and dictionary output links across the trie.
fn build(ac: Automaton&) {
    var q: i64[>..] = [];
    var e = ac.head_edge[0];
    while e >= 0 {
        let ch_st = ac.edge_to[e];
        ac.fail[ch_st] = 0;
        q.push(ch_st);
        e = ac.edge_next[e];
    }
    var qi: i64 = 0;
    while qi < q.len {
        let u = q[qi];
        qi += 1;
        var eu = ac.head_edge[u];
        while eu >= 0 {
            let ch = ac.edge_ch[eu];
            let v = ac.edge_to[eu];
            var f = ac.fail[u];
            while f > 0 && find_edge(ac, f, ch) < 0 { f = ac.fail[f]; }
            let go = find_edge(ac, f, ch);
            ac.fail[v] = if go >= 0 { go } else { 0 };
            let fv = ac.fail[v];
            ac.out_link[v] = if ac.out_pat[fv] >= 0 { fv } else { ac.out_link[fv] };
            q.push(v);
            eu = ac.edge_next[eu];
        }
    }
}

fn step(ac: const Automaton&, st: i64, ch: u8) -> i64 {
    var cur = st;
    while cur > 0 && find_edge(ac, cur, ch) < 0 { cur = ac.fail[cur]; }
    let go = find_edge(ac, cur, ch);
    return if go >= 0 { go } else { 0 };
}

// Count total occurrences of all registered patterns (including overlapping matches) in `text`.
fn count_matches(ac: const Automaton&, text: const u8[:]) -> i64 {
    var st:  i64 = 0;
    var cnt: i64 = 0;
    for i in text.len {
        st = step(ac, st, text[i]);
        if ac.out_pat[st] >= 0 { cnt += 1; }
        var o = ac.out_link[st];
        while o >= 0 {
            cnt += 1;
            o = ac.out_link[o];
        }
    }
    return cnt;
}

// Return the earliest ending match in `text`, if any.
fn find_first(ac: const Automaton&, text: const u8[:]) -> AcMatch {
    var st: i64 = 0;
    for i in text.len {
        st = step(ac, st, text[i]);
        let hit_st = if ac.out_pat[st] >= 0 { st } else { ac.out_link[st] };
        if hit_st >= 0 {
            let pid = ac.out_pat[hit_st];
            let plen = ac.pat_lens[pid];
            return AcMatch {
                pattern_id: pid,
                start:      ac_match_start(i, plen),
                end:        i + 1,
                ok:         true,
            };
        }
    }
    return AcMatch { .. };
}
