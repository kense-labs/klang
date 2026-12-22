// The K standard library: `collections.treap` — pure-K arena-backed
// randomized balanced BST (Treap: BST on key, max-heap on priority,
// split/merge, order-statistic k-th key) with formally verified invariants.

namespace treap;

import std;

root struct Treap {
    keys:      i64[>..] = [],
    vals:      i64[>..] = [],
    prios:     i64[>..] = [],
    left:      i64[>..] = [],
    right:     i64[>..] = [],
    sizes:     i64[>..] = [],
    root_idx:  i64      = -1,
    rng_state: u64      = 0x243f6a8885a308d3,
}

fn treap_valid_node(idx: i64, n: i64) -> bool
    ensures valid: result == (0 <= idx && idx < n)
{
    return 0 <= idx && idx < n;
}

opaque spec fn treap_size_spec(l: nat, r: nat) -> int {
    return l + r + 1;
}

broadcast proof fn treap_size_pos(l: nat, r: nat)
    ensures pos: treap_size_spec(l, r) >= 1
{
    reveal(treap_size_spec);
}

proof fn treap_heap_transitive(a: int, b: int, c: int)
    requires a >= b && b >= c
    ensures trans: a >= c
{}

fn treap_subtree_size(left_sz: i64, right_sz: i64) -> i64
    requires 0 <= left_sz && left_sz <= 100000000 && 0 <= right_sz && right_sz <= 100000000
    ensures exact: result == left_sz + right_sz + 1 && result >= 1 && treap_size_spec(left_sz as nat, right_sz as nat) >= 1
{
    ghost {
        broadcast use treap_size_pos;
        prove(treap_size_spec(left_sz as nat, right_sz as nat) == (left_sz as int) + right_sz + 1) by {
            reveal(treap_size_spec);
        }
    }
    return left_sz + right_sz + 1;
}

fn treap_heap_ok(parent_prio: i64, child_prio: i64) -> bool
    ensures exact: result == (parent_prio >= child_prio)
{
    return parent_prio >= child_prio;
}

fn init(t: Treap&) {
    t.keys.clear();
    t.vals.clear();
    t.prios.clear();
    t.left.clear();
    t.right.clear();
    t.sizes.clear();
    t.root_idx = -1;
    t.rng_state = 0x243f6a8885a308d3;
}

fn node_sz(t: const Treap&, idx: i64) -> i64 {
    return if treap_valid_node(idx, t.sizes.len) { t.sizes[idx] } else { 0 };
}

fn pull(t: Treap&, idx: i64) {
    t.sizes[idx] = treap_subtree_size(node_sz(t, t.left[idx]), node_sz(t, t.right[idx]));
}

fn next_prio(t: Treap&) -> i64 {
    t.rng_state = t.rng_state * 6364136223846793005 + 1442695040888963407;
    return ((t.rng_state >> 1) & 0x7FFFFFFFFFFFFFFF) as! i64;
}

recursive fn split_lt(t: Treap&, cur: i64, key: i64) -> i64, i64 {
    if cur < 0 { return -1, -1; }
    if t.keys[cur] < key {
        var r1: i64 = -1;
        var r2: i64 = -1;
        r1, r2 = split_lt(t, t.right[cur], key);
        t.right[cur] = r1;
        pull(t, cur);
        return cur, r2;
    }
    var l1: i64 = -1;
    var l2: i64 = -1;
    l1, l2 = split_lt(t, t.left[cur], key);
    t.left[cur] = l2;
    pull(t, cur);
    return l1, cur;
}

recursive fn merge(t: Treap&, a: i64, b: i64) -> i64 {
    if a < 0 { return b; }
    if b < 0 { return a; }
    if treap_heap_ok(t.prios[a], t.prios[b]) {
        t.right[a] = merge(t, t.right[a], b);
        pull(t, a);
        return a;
    }
    t.left[b] = merge(t, a, t.left[b]);
    pull(t, b);
    return b;
}

fn insert(t: Treap&, key: i64, val: i64) {
    // Replace existing key if present, else allocate a new node and merge.
    var cur = t.root_idx;
    while cur >= 0 {
        if key == t.keys[cur] {
            t.vals[cur] = val;
            return;
        }
        cur = if key < t.keys[cur] { t.left[cur] } else { t.right[cur] };
    }
    let idx = t.keys.len;
    t.keys.push(key);
    t.vals.push(val);
    t.prios.push(next_prio(t));
    t.left.push(-1);
    t.right.push(-1);
    t.sizes.push(1);
    var l: i64 = -1;
    var r: i64 = -1;
    l, r = split_lt(t, t.root_idx, key);
    t.root_idx = merge(t, merge(t, l, idx), r);
}

fn find(t: const Treap&, key: i64, out: i64&) -> bool {
    var cur = t.root_idx;
    while cur >= 0 {
        if key == t.keys[cur] {
            out = t.vals[cur];
            return true;
        }
        cur = if key < t.keys[cur] { t.left[cur] } else { t.right[cur] };
    }
    return false;
}

fn erase(t: Treap&, key: i64) -> bool {
    var l:  i64 = -1;
    var mr: i64 = -1;
    l, mr = split_lt(t, t.root_idx, key);
    var m: i64 = -1;
    var r: i64 = -1;
    m, r = split_lt(t, mr, key + 1);
    t.root_idx = merge(t, l, r);
    return m >= 0;
}

fn size(t: const Treap&) -> i64 {
    return node_sz(t, t.root_idx);
}

fn kth_key(t: const Treap&, k: i64, out: i64&) -> bool {
    if k < 0 || k >= size(t) { return false; }
    var cur = t.root_idx;
    var rem = k;
    while cur >= 0 {
        let lsz = node_sz(t, t.left[cur]);
        if rem < lsz {
            cur = t.left[cur];
        } else if rem == lsz {
            out = t.keys[cur];
            return true;
        } else {
            rem -= lsz + 1;
            cur = t.right[cur];
        }
    }
    return false;
}
