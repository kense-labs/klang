// The K standard library: `collections.union_find`: Disjoint-Set Union
// (Union-Find) with path halving and union by size (O(alpha(n)) amortized).

namespace union_find;

import std;

root struct UnionFind {
    parent: i32[>..] = [],
    sz:     i32[>..] = [],
    comps:  i64      = 0,
}

// Initialize `uf` with `n >= 0` singleton sets `0 .. n-1`.
fn init(uf: UnionFind&, n: i64) -> bool {
    if n < 0 { return false; }
    uf.parent.resize(0);
    uf.sz.resize(0);
    for i in n {
        uf.parent.push(i as! i32);
        uf.sz.push(1);
    }
    uf.comps = n;
    return true;
}

fn len(uf: const UnionFind&) -> i64 { return uf.parent.len; }
fn components(uf: const UnionFind&) -> i64 { return uf.comps; }

fn uf_valid_elem(x: i32, n: i64) -> bool
    ensures iff_valid: result == (0 <= x && x < n)
{
    return x >= 0 && x < n;
}

fn uf_merged_comps(comps: i64) -> i64
    requires comps >= 2
    ensures dec: result == comps - 1 && result >= 1
{
    return comps - 1;
}

// Find the representative root of `x` with path halving. Returns -1 if out of bounds.
fn find(uf: UnionFind&, x: i32) -> i32 {
    if !uf_valid_elem(x, uf.parent.len) { return -1; }
    var cur = x;
    while uf.parent[cur] != cur {
        let gp = uf.parent[uf.parent[cur]];
        uf.parent[cur] = gp;
        cur = gp;
    }
    return cur;
}

// Merge the sets containing `a` and `b`. Returns true if two distinct sets were merged.
fn unite(uf: UnionFind&, a: i32, b: i32) -> bool {
    var ra = find(uf, a);
    var rb = find(uf, b);
    if ra < 0 || rb < 0 || ra == rb { return false; }
    if uf.sz[ra] < uf.sz[rb] {
        let tmp = ra;
        ra = rb;
        rb = tmp;
    }
    uf.parent[rb] = ra;
    uf.sz[ra] += uf.sz[rb];
    uf.comps = uf_merged_comps(uf.comps);
    return true;
}

// Return true if `a` and `b` belong to the same connected component.
fn connected(uf: UnionFind&, a: i32, b: i32) -> bool {
    let ra = find(uf, a);
    let rb = find(uf, b);
    return ra >= 0 && ra == rb;
}

// Return the size of `x`'s component, or 0 if `x` is out of bounds.
fn component_size(uf: UnionFind&, x: i32) -> i64 {
    let r = find(uf, x);
    if r < 0 { return 0; }
    return uf.sz[r];
}
