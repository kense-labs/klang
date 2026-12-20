// The K standard library: `collections.fenwick`: Binary Indexed Tree (Fenwick Tree)
// supporting O(log n) point updates, prefix/range sums, and order-statistic lower_bound.

namespace fenwick;

import std;

root struct Fenwick {
    tree: i64[>..] = [],
}

// Initialize a Fenwick tree of `n >= 0` zero-initialized elements.
fn init(f: Fenwick&, n: i64) -> bool {
    if n < 0 { return false; }
    f.tree.resize(0);
    f.tree.resize(n + 1, 0);
    return true;
}

fn len(f: const Fenwick&) -> i64 {
    return if f.tree.len > 0 { f.tree.len - 1 } else { 0 };
}

fn fenwick_valid_idx(idx: i64, n: i64) -> bool
    ensures iff_valid: result == (0 <= idx && idx < n)
{
    return idx >= 0 && idx < n;
}

fn fenwick_clamp_count(count: i64, n: i64) -> i64
    requires 0 <= n
    ensures clamped: 0 <= result && result <= n && ((count <= 0 && result == 0) || (0 < count && count <= n && result == count) || (count > n && result == n))
{
    if count <= 0 { return 0; }
    return if count > n { n } else { count };
}

// Add `delta` to 0-based index `idx` in O(log n). Returns false if out of bounds.
fn add(f: Fenwick&, idx: i64, delta: i64) -> bool {
    let n = len(f);
    if !fenwick_valid_idx(idx, n) { return false; }
    var i = idx + 1;
    while i <= n {
        f.tree[i] += delta;
        i += i & (-i);
    }
    return true;
}

// Sum of elements in `[0 .. count)` in O(log n), clamped to `[0, len(f)]`.
fn prefix_sum(f: const Fenwick&, count: i64) -> i64 {
    let n = len(f);
    var i = fenwick_clamp_count(count, n);
    if i == 0 { return 0; }
    var sum: i64 = 0;
    while i > 0 {
        sum += f.tree[i];
        i -= i & (-i);
    }
    return sum;
}

// Sum of elements in half-open range `[lo .. hi)` in O(log n).
fn range_sum(f: const Fenwick&, lo: i64, hi: i64) -> i64 {
    if hi <= lo { return 0; }
    return prefix_sum(f, hi) - prefix_sum(f, lo);
}

// Point query for element at 0-based `idx` (0 if out of bounds).
fn get(f: const Fenwick&, idx: i64) -> i64 {
    if idx < 0 || idx >= len(f) { return 0; }
    return range_sum(f, idx, idx + 1);
}

// Set element at 0-based `idx` to `val` in O(log n). Returns false if out of bounds.
fn set(f: Fenwick&, idx: i64, val: i64) -> bool {
    if idx < 0 || idx >= len(f) { return false; }
    return add(f, idx, val - get(f, idx));
}

// Return the smallest 0-based index `idx` where `prefix_sum(idx + 1) >= target`
// (for non-negative trees), or `len(f)` if total sum < `target`.
fn lower_bound(f: const Fenwick&, target: i64) -> i64 {
    let n = len(f);
    if target <= 0 || n == 0 { return 0; }
    var bit: i64 = 1;
    while (bit << 1) <= n { bit <<= 1; }
    var pos: i64 = 0;
    var acc: i64 = 0;
    while bit > 0 {
        let nxt = pos + bit;
        if nxt <= n && acc + f.tree[nxt] < target {
            pos = nxt;
            acc += f.tree[nxt];
        }
        bit >>= 1;
    }
    return pos;
}
