// The K standard library: `collections.cms`: Count-Min Sketch streaming
// frequency estimator (4 double-hashed rows via SipHash-2-4 + FNV-1a-64).

namespace cms;

import std;
import hash;

const DEPTH:  i64 = 4;
const SIP_K0: u64 = 0x0706050403020100;
const SIP_K1: u64 = 0x0f0e0d0c0b0a0908;

root struct Sketch {
    counts: i64[>..] = [],
    width:  i64      = 0,
    total:  i64      = 0,
}

fn cms_valid_width(width: i64) -> bool
    ensures valid: result == (width > 0)
{
    return width > 0;
}

fn cms_slot_index(row: i64, col: i64, width: i64) -> i64
    requires 0 <= row && row < DEPTH && 0 <= col && col < width && width <= 1000000
    ensures in_bounds: 0 <= result && result < DEPTH * width
{
    if row == 0 { return col; }
    if row == 1 { return width + col; }
    if row == 2 { return width * 2 + col; }
    return width * 3 + col;
}

proof fn cms_estimate_monotone(a: nat, b: nat, d: nat)
    requires a <= b
    ensures mono: a + d <= b + d
{}

// Initialize a Count-Min Sketch with `DEPTH = 4` rows and `width > 0` counters per row.
fn init(s: Sketch&, width: i64) -> bool {
    if !cms_valid_width(width) { return false; }
    s.counts.resize(0);
    s.counts.resize(DEPTH * width, 0);
    s.width = width;
    s.total = 0;
    return true;
}

// Increment the frequency of `key` by `delta > 0`.
fn add(s: Sketch&, key: const u8[:], delta: i64) {
    if s.width <= 0 || delta <= 0 { return; }
    let h1 = hash::siphash24(SIP_K0, SIP_K1, key);
    let h2 = hash::fnv1a_64(key) | 1;
    let w: u64 = s.width as! u64;
    for row in DEPTH {
        let col: i64 = ((h1 + (row as! u64) * h2) % w) as! i64;
        s.counts[cms_slot_index(row, col, s.width)] += delta;
    }
    s.total += delta;
}

// Estimate the frequency of `key` (guaranteed upper bound >= true count).
fn estimate(s: const Sketch&, key: const u8[:]) -> i64 {
    if s.width <= 0 { return 0; }
    let h1 = hash::siphash24(SIP_K0, SIP_K1, key);
    let h2 = hash::fnv1a_64(key) | 1;
    let w: u64 = s.width as! u64;
    var best: i64 = 0x7fffffffffffffff;
    for row in DEPTH {
        let col: i64 = ((h1 + (row as! u64) * h2) % w) as! i64;
        let v = s.counts[cms_slot_index(row, col, s.width)];
        if v < best { best = v; }
    }
    return best;
}

// Merge `src` into `dst` (element-wise sum). Requires matching width.
fn merge(dst: Sketch&, src: const Sketch&) -> bool {
    if dst.width <= 0 || dst.width != src.width { return false; }
    for i in dst.counts.len { dst.counts[i] += src.counts[i]; }
    dst.total += src.total;
    return true;
}

fn clear(s: Sketch&) {
    for i in s.counts.len { s.counts[i] = 0; }
    s.total = 0;
}

fn total_count(s: const Sketch&) -> i64 { return s.total; }
