// The K standard library: `collections.btree` — cache-friendly arena-backed
// ordered B-Tree map (`i64 -> i64`) supporting O(log n) insert/get/remove,
// min/max, lower_bound/upper_bound, sorted range queries, and invariant verification.

namespace btree;

import std;

// Minimum degree T = 4: non-root nodes hold [T-1 = 3, 2T-1 = 7] keys and [4, 8] children.
const T:        i32 = 4;
const MAX_KEYS: i32 = 7;
const MIN_KEYS: i32 = 3;

struct Node {
    n:        i32    = 0,
    leaf:     bool   = true,
    keys:     i64[7] = [0; 7],
    vals:     i64[7] = [0; 7],
    children: i32[8] = [-1; 8],
}

struct BTreeMap {
    root:  i32       = -1,
    count: i64       = 0,
    nodes: Node[>..] = [],
}

fn new_map() -> BTreeMap { return BTreeMap { .. }; }

fn len(m: BTreeMap&) -> i64 { return m.count; }

fn is_empty(m: BTreeMap&) -> bool { return m.count == 0; }

fn alloc_node(m: BTreeMap&, leaf: bool) -> i32 {
    let idx = m.nodes.len as! i32;
    m.nodes.push(Node { leaf: leaf });
    return idx;
}

// Binary search smallest index `i` in `[0, n]` such that `keys[i] >= key`.
fn node_lower_idx(nd: Node, key: i64) -> i32 {
    var lo: i32 = 0;
    var hi: i32 = nd.n;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        if nd.keys[mid] < key { lo = mid + 1; } else { hi = mid; }
    }
    return lo;
}

fn get(m: BTreeMap&, key: i64) -> i64, bool {
    var cur = m.root;
    while cur >= 0 {
        let nd = m.nodes[cur];
        let i = node_lower_idx(nd, key);
        if i < nd.n && nd.keys[i] == key { return nd.vals[i], true; }
        if nd.leaf { return 0, false; }
        cur = nd.children[i];
    }
    return 0, false;
}

fn contains(m: BTreeMap&, key: i64) -> bool {
    let _, ok = get(m, key);
    return ok;
}

// Split full child `y = parent.children[ci]` (which has MAX_KEYS = 7 keys) into `y` (3 keys)
// and new right sibling `z` (3 keys), lifting median key[3] into `parent` at index `ci`.
fn split_child(m: BTreeMap&, parent_idx: i32, ci: i32) {
    let y_idx = m.nodes[parent_idx].children[ci];
    let z_idx = alloc_node(m, m.nodes[y_idx].leaf);

    var y = m.nodes[y_idx];
    var z = m.nodes[z_idx];
    var p = m.nodes[parent_idx];

    z.n = MIN_KEYS;
    for j in MIN_KEYS {
        z.keys[j] = y.keys[j + T];
        z.vals[j] = y.vals[j + T];
    }
    if !y.leaf {
        for j in T { z.children[j] = y.children[j + T]; }
    }
    let med_k = y.keys[MIN_KEYS];
    let med_v = y.vals[MIN_KEYS];
    y.n = MIN_KEYS;

    var j = p.n;
    while j > ci {
        p.children[j + 1] = p.children[j];
        p.keys[j] = p.keys[j - 1];
        p.vals[j] = p.vals[j - 1];
        j -= 1;
    }
    p.children[ci + 1] = z_idx;
    p.keys[ci] = med_k;
    p.vals[ci] = med_v;
    p.n += 1;

    m.nodes[y_idx] = y;
    m.nodes[z_idx] = z;
    m.nodes[parent_idx] = p;
}

// Upsert `(key, val)`. Returns true if inserted new key, false if updated existing key.
fn insert(m: BTreeMap&, key: i64, val: i64) -> bool {
    // Fast update check so inserting an existing key never needlessly splits nodes.
    var probe = m.root;
    while probe >= 0 {
        let nd = m.nodes[probe];
        let i = node_lower_idx(nd, key);
        if i < nd.n && nd.keys[i] == key {
            m.nodes[probe].vals[i] = val;
            return false;
        }
        if nd.leaf { break; }
        probe = nd.children[i];
    }

    if m.root < 0 {
        let r = alloc_node(m, true);
        m.nodes[r].keys[0] = key;
        m.nodes[r].vals[0] = val;
        m.nodes[r].n = 1;
        m.root = r;
        m.count = 1;
        return true;
    }

    if m.nodes[m.root].n == MAX_KEYS {
        let s = alloc_node(m, false);
        m.nodes[s].children[0] = m.root;
        m.root = s;
        split_child(m, s, 0);
    }

    var cur = m.root;
    loop {
        var nd = m.nodes[cur];
        var i = node_lower_idx(nd, key);
        if nd.leaf {
            var j = nd.n;
            while j > i {
                nd.keys[j] = nd.keys[j - 1];
                nd.vals[j] = nd.vals[j - 1];
                j -= 1;
            }
            nd.keys[i] = key;
            nd.vals[i] = val;
            nd.n += 1;
            m.nodes[cur] = nd;
            m.count += 1;
            return true;
        }
        let child_idx = nd.children[i];
        if m.nodes[child_idx].n == MAX_KEYS {
            split_child(m, cur, i);
            if key > m.nodes[cur].keys[i] { i += 1; }
        }
        cur = m.nodes[cur].children[i];
    }
}

// Merge `parent.children[idx]` + `parent.keys[idx]` + `parent.children[idx + 1]` into left child.
fn merge_children(m: BTreeMap&, parent_idx: i32, idx: i32) {
    var p = m.nodes[parent_idx];
    let l_idx = p.children[idx];
    let r_idx = p.children[idx + 1];
    var l = m.nodes[l_idx];
    let r = m.nodes[r_idx];

    l.keys[MIN_KEYS] = p.keys[idx];
    l.vals[MIN_KEYS] = p.vals[idx];
    for j in r.n {
        l.keys[j + T] = r.keys[j];
        l.vals[j + T] = r.vals[j];
    }
    if !l.leaf {
        for j in r.n + 1 { l.children[j + T] = r.children[j]; }
    }
    l.n += r.n + 1;

    for j in idx..(p.n - 1) {
        p.keys[j] = p.keys[j + 1];
        p.vals[j] = p.vals[j + 1];
        p.children[j + 1] = p.children[j + 2];
    }
    p.n -= 1;

    m.nodes[l_idx] = l;
    m.nodes[parent_idx] = p;
}

fn borrow_from_prev(m: BTreeMap&, parent_idx: i32, idx: i32) {
    var p = m.nodes[parent_idx];
    let c_idx = p.children[idx];
    let s_idx = p.children[idx - 1];
    var c = m.nodes[c_idx];
    var s = m.nodes[s_idx];

    var j = c.n;
    while j > 0 {
        c.keys[j] = c.keys[j - 1];
        c.vals[j] = c.vals[j - 1];
        j -= 1;
    }
    if !c.leaf {
        var cj = c.n + 1;
        while cj > 0 {
            c.children[cj] = c.children[cj - 1];
            cj -= 1;
        }
        c.children[0] = s.children[s.n];
    }
    c.keys[0] = p.keys[idx - 1];
    c.vals[0] = p.vals[idx - 1];
    p.keys[idx - 1] = s.keys[s.n - 1];
    p.vals[idx - 1] = s.vals[s.n - 1];
    c.n += 1;
    s.n -= 1;

    m.nodes[c_idx] = c;
    m.nodes[s_idx] = s;
    m.nodes[parent_idx] = p;
}

fn borrow_from_next(m: BTreeMap&, parent_idx: i32, idx: i32) {
    var p = m.nodes[parent_idx];
    let c_idx = p.children[idx];
    let s_idx = p.children[idx + 1];
    var c = m.nodes[c_idx];
    var s = m.nodes[s_idx];

    c.keys[c.n] = p.keys[idx];
    c.vals[c.n] = p.vals[idx];
    if !c.leaf { c.children[c.n + 1] = s.children[0]; }
    p.keys[idx] = s.keys[0];
    p.vals[idx] = s.vals[0];

    for j in 0..(s.n - 1) {
        s.keys[j] = s.keys[j + 1];
        s.vals[j] = s.vals[j + 1];
    }
    if !s.leaf {
        for j in 0..s.n { s.children[j] = s.children[j + 1]; }
    }
    c.n += 1;
    s.n -= 1;

    m.nodes[c_idx] = c;
    m.nodes[s_idx] = s;
    m.nodes[parent_idx] = p;
}

fn ensure_child_min(m: BTreeMap&, parent_idx: i32, idx: i32) -> i32 {
    let p = m.nodes[parent_idx];
    if idx > 0 && m.nodes[p.children[idx - 1]].n >= T {
        borrow_from_prev(m, parent_idx, idx);
        return idx;
    }
    if idx < p.n && m.nodes[p.children[idx + 1]].n >= T {
        borrow_from_next(m, parent_idx, idx);
        return idx;
    }
    if idx < p.n {
        merge_children(m, parent_idx, idx);
        return idx;
    }
    merge_children(m, parent_idx, idx - 1);
    return idx - 1;
}

fn remove_from_node(m: BTreeMap&, node_idx: i32, key: i64) {
    var cur = node_idx;
    var target = key;
    loop {
        var nd = m.nodes[cur];
        var i = node_lower_idx(nd, target);
        if i < nd.n && nd.keys[i] == target {
            if nd.leaf {
                for j in i..(nd.n - 1) {
                    nd.keys[j] = nd.keys[j + 1];
                    nd.vals[j] = nd.vals[j + 1];
                }
                nd.n -= 1;
                m.nodes[cur] = nd;
                return;
            }
            let l_idx = nd.children[i];
            let r_idx = nd.children[i + 1];
            if m.nodes[l_idx].n >= T {
                // Replace with predecessor from left subtree and delete predecessor iteratively.
                var pred = l_idx;
                while !m.nodes[pred].leaf { pred = m.nodes[pred].children[m.nodes[pred].n]; }
                let pn = m.nodes[pred].n - 1;
                let pk = m.nodes[pred].keys[pn];
                let pv = m.nodes[pred].vals[pn];
                m.nodes[cur].keys[i] = pk;
                m.nodes[cur].vals[i] = pv;
                cur = l_idx;
                target = pk;
            } else if m.nodes[r_idx].n >= T {
                // Replace with successor from right subtree and delete successor iteratively.
                var succ = r_idx;
                while !m.nodes[succ].leaf { succ = m.nodes[succ].children[0]; }
                let sk = m.nodes[succ].keys[0];
                let sv = m.nodes[succ].vals[0];
                m.nodes[cur].keys[i] = sk;
                m.nodes[cur].vals[i] = sv;
                cur = r_idx;
                target = sk;
            } else {
                merge_children(m, cur, i);
                cur = l_idx;
            }
        } else {
            var ci = i;
            if m.nodes[nd.children[ci]].n == MIN_KEYS {
                ci = ensure_child_min(m, cur, ci);
            }
            cur = m.nodes[cur].children[ci];
        }
    }
}

// Delete `key` from `m`. Returns true if removed, false if not present.
fn remove(m: BTreeMap&, key: i64) -> bool {
    if !contains(m, key) { return false; }
    remove_from_node(m, m.root, key);
    m.count -= 1;
    if m.nodes[m.root].n == 0 {
        m.root = if m.nodes[m.root].leaf { -1 } else { m.nodes[m.root].children[0] };
    }
    return true;
}

fn min_key(m: BTreeMap&) -> i64, i64, bool {
    if m.root < 0 { return 0, 0, false; }
    var cur = m.root;
    while !m.nodes[cur].leaf { cur = m.nodes[cur].children[0]; }
    return m.nodes[cur].keys[0], m.nodes[cur].vals[0], true;
}

fn max_key(m: BTreeMap&) -> i64, i64, bool {
    if m.root < 0 { return 0, 0, false; }
    var cur = m.root;
    while !m.nodes[cur].leaf { cur = m.nodes[cur].children[m.nodes[cur].n]; }
    let last = m.nodes[cur].n - 1;
    return m.nodes[cur].keys[last], m.nodes[cur].vals[last], true;
}

// Smallest entry with `entry.key >= key`.
fn lower_bound(m: BTreeMap&, key: i64) -> i64, i64, bool {
    var cur = m.root;
    var found = false;
    var bk: i64 = 0;
    var bv: i64 = 0;
    while cur >= 0 {
        let nd = m.nodes[cur];
        let i = node_lower_idx(nd, key);
        if i < nd.n {
            found = true;
            bk = nd.keys[i];
            bv = nd.vals[i];
            if bk == key { return bk, bv, true; }
        }
        if nd.leaf { break; }
        cur = nd.children[i];
    }
    return bk, bv, found;
}

// Smallest entry with `entry.key > key`.
fn upper_bound(m: BTreeMap&, key: i64) -> i64, i64, bool {
    var cur = m.root;
    var found = false;
    var bk: i64 = 0;
    var bv: i64 = 0;
    while cur >= 0 {
        let nd = m.nodes[cur];
        var i = node_lower_idx(nd, key);
        if i < nd.n && nd.keys[i] == key { i += 1; }
        if i < nd.n {
            found = true;
            bk = nd.keys[i];
            bv = nd.vals[i];
        }
        if nd.leaf { break; }
        cur = nd.children[i];
    }
    return bk, bv, found;
}

// Collect all `(key, val)` pairs with `lo <= key <= hi` in ascending key order.
fn range_query(m: BTreeMap&, lo: i64, hi: i64, out_keys: i64[>..]&, out_vals: i64[>..]&) {
    if m.root < 0 || lo > hi { return; }
    var st_node: i32[>..] = [];
    var st_idx:  i32[>..] = [];
    st_node.push(m.root);
    st_idx.push(node_lower_idx(m.nodes[m.root], lo));

    while st_node.len > 0 {
        let top = st_node.len - 1;
        let nid = st_node[top];
        let idx = st_idx[top];
        let nd = m.nodes[nid];
        if nd.leaf {
            var i = idx;
            while i < nd.n && nd.keys[i] <= hi {
                if nd.keys[i] >= lo {
                    out_keys.push(nd.keys[i]);
                    out_vals.push(nd.vals[i]);
                }
                i += 1;
            }
            st_node.pop();
            st_idx.pop();
        } else if idx <= nd.n {
            st_idx[top] = idx + 1;
            if idx > 0 {
                let k = nd.keys[idx - 1];
                if k > hi {
                    st_node.pop();
                    st_idx.pop();
                    continue;
                }
                if k >= lo {
                    out_keys.push(k);
                    out_vals.push(nd.vals[idx - 1]);
                }
            }
            if idx == nd.n || nd.keys[idx] >= lo {
                let ch = nd.children[idx];
                st_node.push(ch);
                st_idx.push(node_lower_idx(m.nodes[ch], lo));
            }
        } else {
            st_node.pop();
            st_idx.pop();
        }
    }
}

// Verify all B-Tree structural invariants: key counts, sorted order, uniform leaf depth, exact count.
fn verify_invariants(m: BTreeMap&) -> bool {
    if m.root < 0 { return m.count == 0; }
    var st_node:    i32[>..] = [m.root];
    var st_depth:   i32[>..] = [0];
    var leaf_depth: i32      = -1;
    var total:      i64      = 0;

    while st_node.len > 0 {
        let top = st_node.len - 1;
        let nid = st_node[top];
        let dep = st_depth[top];
        st_node.pop();
        st_depth.pop();
        let nd = m.nodes[nid];
        let min_k = if nid == m.root { 1 } else { MIN_KEYS };
        if nd.n < min_k || nd.n > MAX_KEYS { return false; }
        for i in 1..nd.n {
            if nd.keys[i - 1] >= nd.keys[i] { return false; }
        }
        total += nd.n;
        if nd.leaf {
            if leaf_depth < 0 { leaf_depth = dep; }
            else if leaf_depth != dep { return false; }
        } else {
            for i in 0..(nd.n + 1) {
                st_node.push(nd.children[i]);
                st_depth.push(dep + 1);
            }
        }
    }
    return total == m.count;
}
