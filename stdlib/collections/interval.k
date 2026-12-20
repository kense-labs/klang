// The K standard library: `collections.interval`: Sorted, coalescing 1D half-open
// interval set `[start, end)` supporting add, remove/split, binary-search lookup,
// overlap query, and total coverage length.

namespace interval;

import std;

struct Interval {
    start: i64 = 0,
    end:   i64 = 0,
}

root struct IntervalSet {
    items: Interval[>..] = [],
}

fn count(s: const IntervalSet&) -> i64 { return s.items.len; }
fn clear(s: IntervalSet&) { s.items.resize(0); }

fn interval_valid(start: i64, end: i64) -> bool
    ensures iff_valid: result == (start < end)
{
    return start < end;
}

fn interval_contains(iv: Interval, point: i64) -> bool
    ensures iff_in: result == (iv.start <= point && point < iv.end)
{
    return iv.start <= point && point < iv.end;
}

fn interval_disjoint(a: Interval, b: Interval) -> bool
    ensures iff_disj: result == (a.end <= b.start || b.end <= a.start)
{
    return a.end <= b.start || b.end <= a.start;
}

// Insert half-open interval `[start, end)`, merging any overlapping or adjacent intervals.
// Returns false if `start >= end`.
fn add(s: IntervalSet&, start: i64, end: i64) -> bool {
    if !interval_valid(start, end) { return false; }
    var ns = start;
    var ne = end;
    var out: Interval[>..] = [];
    var inserted = false;
    for i in s.items.len {
        let cur = s.items[i];
        if cur.end < ns {
            out.push(cur);
        } else if cur.start > ne {
            if !inserted {
                out.push(Interval { start: ns, end: ne });
                inserted = true;
            }
            out.push(cur);
        } else {
            if cur.start < ns { ns = cur.start; }
            if cur.end > ne { ne = cur.end; }
        }
    }
    if !inserted { out.push(Interval { start: ns, end: ne }); }
    s.items.resize(0);
    s.items.append(out[..]);
    return true;
}

// Subtract half-open interval `[start, end)`, trimming or splitting existing intervals.
// Returns false if `start >= end`.
fn remove(s: IntervalSet&, start: i64, end: i64) -> bool {
    if !interval_valid(start, end) { return false; }
    let cut = Interval { start: start, end: end };
    var out: Interval[>..] = [];
    for i in s.items.len {
        let cur = s.items[i];
        if interval_disjoint(cur, cut) {
            out.push(cur);
        } else {
            if cur.start < start {
                out.push(Interval { start: cur.start, end: start });
            }
            if cur.end > end {
                out.push(Interval { start: end, end: cur.end });
            }
        }
    }
    s.items.resize(0);
    if out.len > 0 { s.items.append(out[..]); }
    return true;
}

// Return true if `point` lies in some `[start, end)` in O(log n) binary search.
fn contains(s: const IntervalSet&, point: i64) -> bool {
    var lo: i64 = 0;
    var hi = s.items.len;
    while lo < hi {
        let mid = lo + ((hi - lo) >> 1);
        let cur = s.items[mid];
        if interval_contains(cur, point) {
            return true;
        } else if point < cur.start {
            hi = mid;
        } else {
            lo = mid + 1;
        }
    }
    return false;
}

// Return true if `[start, end)` has non-empty intersection with any interval in `s`.
fn overlaps(s: const IntervalSet&, start: i64, end: i64) -> bool {
    if start >= end { return false; }
    var lo: i64 = 0;
    var hi = s.items.len;
    while lo < hi {
        let mid = lo + ((hi - lo) >> 1);
        if s.items[mid].end <= start {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return lo < s.items.len && s.items[lo].start < end;
}

// Total covered length summed over all disjoint intervals.
fn total_length(s: const IntervalSet&) -> i64 {
    var tot: i64 = 0;
    for i in s.items.len { tot += s.items[i].end - s.items[i].start; }
    return tot;
}
