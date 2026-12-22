// The K standard library: `collections.trie`: Arena-backed byte-key Prefix Tree
// with O(key.len) insert, lookup, remove, prefix count, and longest-prefix match.

namespace trie;

import std;

struct Edge {
    ch:    u8  = 0,
    child: i32 = -1,
    next:  i32 = -1,
}

struct Node {
    first_edge:    i32  = -1,
    terminal:      bool = false,
    value:         i64  = 0,
    subtree_count: i64  = 0,
}

root struct Trie {
    nodes: Node[>..] = [],
    edges: Edge[>..] = [],
}

fn trie_valid_node(idx: i64, n: i64) -> bool
    ensures valid: result == (0 <= idx && idx < n)
{
    return 0 <= idx && idx < n;
}

fn trie_next_count(cur: i64, delta: i64) -> i64
    requires 0 <= cur && cur <= 100000000 && (delta == 1 || (delta == -1 && cur > 0))
    ensures nonneg: result >= 0 && result == cur + delta
{
    return cur + delta;
}

proof fn trie_depth_nonneg(klen: nat, depth: nat)
    requires depth <= klen
    ensures rem: klen - depth >= 0
{}

// Initialize or reset `t` to an empty prefix tree.
fn init(t: Trie&) {
    t.nodes.resize(0);
    t.edges.resize(0);
    t.nodes.push(Node { .. });
}

fn find_child(t: const Trie&, node_idx: i32, ch: u8) -> i32 {
    var e = t.nodes[node_idx].first_edge;
    while e >= 0 {
        if t.edges[e].ch == ch { return t.edges[e].child; }
        e = t.edges[e].next;
    }
    return -1;
}

// Insert or update `key -> value`. Returns true if `key` is new, false if updated.
fn insert(t: Trie&, key: const u8[:], value: i64) -> bool {
    if t.nodes.len == 0 { init(t); }
    var path: i32[>..] = [];
    var cur:  i32      = 0;
    path.push(cur);
    for i in key.len {
        let ch = key[i];
        var nxt = find_child(t, cur, ch);
        if nxt < 0 {
            nxt = t.nodes.len as! i32;
            t.nodes.push(Node { .. });
            let edge_idx = t.edges.len as! i32;
            t.edges.push(Edge {
                ch:    ch,
                child: nxt,
                next:  t.nodes[cur].first_edge,
            });
            t.nodes[cur].first_edge = edge_idx;
        }
        cur = nxt;
        path.push(cur);
    }
    t.nodes[cur].value = value;
    if !t.nodes[cur].terminal {
        t.nodes[cur].terminal = true;
        for i in path.len {
            t.nodes[path[i]].subtree_count = trie_next_count(t.nodes[path[i]].subtree_count, 1);
        }
        return true;
    }
    return false;
}

// Exact lookup of `key`. Writes value to `out_val` and returns true if present.
fn get(t: const Trie&, key: const u8[:], out_val: i64&) -> bool {
    if !trie_valid_node(0, t.nodes.len) { return false; }
    var cur: i32 = 0;
    for i in key.len {
        cur = find_child(t, cur, key[i]);
        if cur < 0 { return false; }
    }
    if !t.nodes[cur].terminal { return false; }
    out_val = t.nodes[cur].value;
    return true;
}

// Remove `key` if present. Returns true if removed, false if not found.
fn remove(t: Trie&, key: const u8[:]) -> bool {
    if t.nodes.len == 0 { return false; }
    var path: i32[>..] = [];
    var cur:  i32      = 0;
    path.push(cur);
    for i in key.len {
        cur = find_child(t, cur, key[i]);
        if cur < 0 { return false; }
        path.push(cur);
    }
    if !t.nodes[cur].terminal { return false; }
    t.nodes[cur].terminal = false;
    t.nodes[cur].value = 0;
    for i in path.len {
        t.nodes[path[i]].subtree_count = trie_next_count(t.nodes[path[i]].subtree_count, -1);
    }
    return true;
}

// Count stored keys beginning with `prefix` in O(prefix.len) time.
fn count_with_prefix(t: const Trie&, prefix: const u8[:]) -> i64 {
    if t.nodes.len == 0 { return 0; }
    var cur: i32 = 0;
    for i in prefix.len {
        cur = find_child(t, cur, prefix[i]);
        if cur < 0 { return 0; }
    }
    return t.nodes[cur].subtree_count;
}

// Return true if at least one stored key starts with `prefix`.
fn has_prefix(t: const Trie&, prefix: const u8[:]) -> bool {
    return count_with_prefix(t, prefix) > 0;
}

// Find the longest stored key that is a prefix of `text`.
fn longest_prefix(t: const Trie&, text: const u8[:], out_len: i64&, out_val: i64&) -> bool {
    if t.nodes.len == 0 { return false; }
    var cur: i32 = 0;
    var found = false;
    var best_len: i64 = 0;
    var best_val: i64 = 0;
    if t.nodes[0].terminal {
        found = true;
        best_len = 0;
        best_val = t.nodes[0].value;
    }
    for i in text.len {
        cur = find_child(t, cur, text[i]);
        if cur < 0 { break; }
        if t.nodes[cur].terminal {
            found = true;
            best_len = i + 1;
            best_val = t.nodes[cur].value;
        }
    }
    if found {
        out_len = best_len;
        out_val = best_val;
    }
    return found;
}

// Total number of active keys stored in `t`.
fn size(t: const Trie&) -> i64 {
    if t.nodes.len == 0 { return 0; }
    return t.nodes[0].subtree_count;
}
