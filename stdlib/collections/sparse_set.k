// The K standard library: `collections.sparse_set` — O(1) insert, remove,
// contains, and cache-friendly dense iteration over integer entity IDs `[0, cap)`.

namespace sparse_set;

import std;

root struct SparseSet {
    dense:  i32[>..] = [],
    sparse: i32[>..] = [],
    cap:    i64      = 0,
}

fn ss_valid_id(id: i32, cap: i64) -> bool
    ensures iff_valid: result == (0 <= id && id < cap)
{
    return id >= 0 && id < cap;
}

fn init(s: SparseSet&, cap: i64) -> bool {
    if cap <= 0 { return false; }
    s.dense.resize(0);
    s.sparse.resize(0);
    s.sparse.resize(cap, -1);
    s.cap = cap;
    return true;
}

fn len(s: const SparseSet&) -> i64 { return s.dense.len; }
fn capacity(s: const SparseSet&) -> i64 { return s.cap; }
fn is_empty(s: const SparseSet&) -> bool { return s.dense.len == 0; }
fn dense_slice(s: const SparseSet&) -> const i32[:] { return s.dense[..]; }

fn contains(s: const SparseSet&, id: i32) -> bool {
    if !ss_valid_id(id, s.cap) { return false; }
    let pos = s.sparse[id];
    return pos >= 0 && pos < s.dense.len && s.dense[pos] == id;
}

fn insert(s: SparseSet&, id: i32) -> bool {
    if !ss_valid_id(id, s.cap) || contains(s, id) { return false; }
    let pos = s.dense.len as! i32;
    s.dense.push(id);
    s.sparse[id] = pos;
    return true;
}

fn remove(s: SparseSet&, id: i32) -> bool {
    if !contains(s, id) { return false; }
    let pos = s.sparse[id];
    let last_id = s.dense[s.dense.len - 1];
    s.dense[pos] = last_id;
    s.sparse[last_id] = pos;
    s.dense.pop();
    s.sparse[id] = -1;
    return true;
}

fn clear(s: SparseSet&) {
    for i in s.dense.len { s.sparse[s.dense[i]] = -1; }
    s.dense.resize(0);
}
