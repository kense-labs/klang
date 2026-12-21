// The K standard library: `diag.histogram` — pure-K logarithmic HDR latency
// histogram (64 power-of-two buckets, exact count/min/max/mean/percentile,
// basis-point bucket share) with V23 scaled-ratio formal verification proofs.

namespace histogram;

import std;

const HDR_BUCKETS: i64 = 64;

struct Histogram {
    buckets: i64[64] = [0; 64],
    count:   i64     = 0,
    sum:     i64     = 0,
    min_val: i64     = 0,
    max_val: i64     = 0,
}

fn hdr_valid_bucket(idx: i64) -> bool
    ensures valid: result == (0 <= idx && idx < HDR_BUCKETS)
{
    return 0 <= idx && idx < HDR_BUCKETS;
}

fn hdr_share_bps(bucket_cnt: i64, total_cnt: i64) -> i64
    requires 0 <= bucket_cnt && bucket_cnt <= total_cnt && 1 <= total_cnt && total_cnt <= 1000000000
    ensures bounded_bps: 0 <= result && result <= 10000
{
    return (bucket_cnt * 10000) / total_cnt;
}

fn hdr_target_rank(total: i64, pct_bps: i64) -> i64
    requires 1 <= total && total <= 1000000000 && 0 <= pct_bps && pct_bps <= 10000
    ensures exact_endpoints: 0 <= result && (pct_bps != 0 || result == 0) && (pct_bps != 10000 || result == total)
{
    return (pct_bps * total) / 10000;
}

fn init(h: Histogram&) {
    for i in HDR_BUCKETS { h.buckets[i] = 0; }
    h.count = 0;
    h.sum = 0;
    h.min_val = 0;
    h.max_val = 0;
}

fn bucket_for(v: i64) -> i64 {
    if v <= 0 { return 0; }
    var b: i64 = 1;
    var x = v;
    while x > 1 && b < HDR_BUCKETS - 1 {
        x >>= 1;
        b += 1;
    }
    return b;
}

fn bucket_upper(idx: i64) -> i64 {
    if !hdr_valid_bucket(idx) || idx == 0 { return 0; }
    if idx >= 62 { return 0x3FFFFFFFFFFFFFFF; }
    return (1 << idx) - 1;
}

fn record(h: Histogram&, v: i64) -> bool {
    if v < 0 { return false; }
    let b = bucket_for(v);
    h.buckets[b] += 1;
    if h.count == 0 {
        h.min_val = v;
        h.max_val = v;
    } else {
        if v < h.min_val { h.min_val = v; }
        if v > h.max_val { h.max_val = v; }
    }
    h.count += 1;
    h.sum += v;
    return true;
}

fn total_count(h: const Histogram&) -> i64 {
    return h.count;
}

fn mean(h: const Histogram&) -> f64 {
    if h.count == 0 { return 0.0; }
    return (h.sum as f64) / h.count;
}

// Return upper bound of bucket containing `pct_bps` (0..10000, e.g. 9500 = p95).
fn percentile(h: const Histogram&, pct_bps: i64) -> i64 {
    if h.count == 0 { return 0; }
    let clamped = clamp(pct_bps, 0, 10000);
    let rank = hdr_target_rank(h.count, clamped);
    let need = if rank < 1 { 1 } else { rank };
    var seen: i64 = 0;
    for i in HDR_BUCKETS {
        seen += h.buckets[i];
        if seen >= need { return bucket_upper(i); }
    }
    return h.max_val;
}
