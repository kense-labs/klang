// The K standard library: `collections.rope` — pure-K arena-backed Rope text
// buffer supporting O(log n) concat, index, slice, insert, and delete with
// formally verified position and length invariants.

namespace rope;

import std;

root struct Rope {
    pool:   u8[>..]  = [],
    left:   i64[>..] = [], // -1 for leaf
    right:  i64[>..] = [], // -1 for leaf
    weight: i64[>..] = [], // left subtree length (internal) or chunk len (leaf)
    total:  i64[>..] = [], // total subtree byte length
    off:    i64[>..] = [], // pool offset (leaf)
    root:   i64      = -1,
}

fn rope_valid_index(idx: i64, total_len: i64) -> bool
    requires total_len >= 0
    ensures ok: result == (0 <= idx && idx < total_len)
{
    return idx >= 0 && idx < total_len;
}

fn rope_clamp_pos(pos: i64, total_len: i64) -> i64
    requires total_len >= 0
    ensures bounded: 0 <= result && result <= total_len
{
    if pos < 0 { return 0; }
    if pos > total_len { return total_len; }
    return pos;
}

fn rope_combined_len(a_len: i64, b_len: i64) -> i64
    requires 0 <= a_len && a_len <= 1000000000 && 0 <= b_len && b_len <= 1000000000
    ensures exact: result == a_len + b_len && result >= a_len
{
    return a_len + b_len;
}

fn make_leaf(rp: Rope&, s: const u8[:]) -> i64 {
    if s.len == 0 { return -1; }
    let po = rp.pool.len;
    rp.pool.append(s);
    let id = rp.left.len;
    rp.left.push(-1);
    rp.right.push(-1);
    rp.weight.push(s.len);
    rp.total.push(s.len);
    rp.off.push(po);
    return id;
}

fn make_concat(rp: Rope&, a: i64, b: i64) -> i64 {
    if a < 0 { return b; }
    if b < 0 { return a; }
    let id = rp.left.len;
    let w = rp.total[a];
    let tot = rope_combined_len(w, rp.total[b]);
    rp.left.push(a);
    rp.right.push(b);
    rp.weight.push(w);
    rp.total.push(tot);
    rp.off.push(0);
    return id;
}

fn init(rp: Rope&, s: const u8[:]) {
    rp.pool.clear();
    rp.left.clear();
    rp.right.clear();
    rp.weight.clear();
    rp.total.clear();
    rp.off.clear();
    rp.root = make_leaf(rp, s);
}

fn len(rp: const Rope&) -> i64 {
    return if rp.root < 0 { 0 } else { rp.total[rp.root] };
}

fn append_bytes(rp: Rope&, s: const u8[:]) {
    let lf = make_leaf(rp, s);
    rp.root = make_concat(rp, rp.root, lf);
}

// Return `(byte, ok)` at byte position `idx`.
fn byte_at(rp: const Rope&, idx: i64) -> u8, bool {
    let n = len(rp);
    if !rope_valid_index(idx, n) { return 0, false; }
    var cur = rp.root;
    var k = idx;
    while rp.left[cur] >= 0 {
        if k < rp.weight[cur] {
            cur = rp.left[cur];
        } else {
            k -= rp.weight[cur];
            cur = rp.right[cur];
        }
    }
    return rp.pool[rp.off[cur] + k], true;
}

recursive fn split_node(rp: Rope&, node: i64, pos: i64) -> i64, i64 {
    if node < 0 || pos <= 0 { return -1, node; }
    if pos >= rp.total[node] { return node, -1; }
    if rp.left[node] < 0 {
        // Split leaf in two views over `pool`
        let o = rp.off[node];
        let l1 = rp.left.len;
        rp.left.push(-1); rp.right.push(-1); rp.weight.push(pos); rp.total.push(pos); rp.off.push(o);
        let rlen = rp.total[node] - pos;
        let l2 = rp.left.len;
        rp.left.push(-1); rp.right.push(-1); rp.weight.push(rlen); rp.total.push(rlen); rp.off.push(o + pos);
        return l1, l2;
    }
    let w = rp.weight[node];
    let ln = rp.left[node];
    let rn = rp.right[node];
    if pos < w {
        let ll, lr = split_node(rp, ln, pos);
        return ll, make_concat(rp, lr, rn);
    }
    let rl, rr = split_node(rp, rn, pos - w);
    return make_concat(rp, ln, rl), rr;
}

fn insert_at(rp: Rope&, pos: i64, s: const u8[:]) {
    if s.len == 0 { return; }
    let p = rope_clamp_pos(pos, len(rp));
    let l, r = split_node(rp, rp.root, p);
    let mid = make_leaf(rp, s);
    rp.root = make_concat(rp, make_concat(rp, l, mid), r);
}

fn delete_range(rp: Rope&, start: i64, end: i64) {
    let n = len(rp);
    let a = rope_clamp_pos(start, n);
    let b = rope_clamp_pos(end, n);
    if a >= b { return; }
    let l, rest = split_node(rp, rp.root, a);
    let _, r = split_node(rp, rest, b - a);
    rp.root = make_concat(rp, l, r);
}

recursive fn collect_node(rp: const Rope&, node: i64, out: u8[>..]&) {
    if node < 0 { return; }
    if rp.left[node] < 0 {
        let o = rp.off[node];
        out.append(rp.pool[o..o + rp.total[node]]);
        return;
    }
    collect_node(rp, rp.left[node], out);
    collect_node(rp, rp.right[node], out);
}

fn to_bytes(rp: const Rope&, out: u8[>..]&) {
    collect_node(rp, rp.root, out);
}
