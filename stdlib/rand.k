// The K standard library: `rand` — fast Xoshiro256** PRNG with SplitMix64 &
// OS CSPRNG seeding, unbiased bounded integers, statistical distributions,
// Fisher-Yates shuffle, weighted sampling, and Floyd's O(k) k-of-n sampling.

namespace rand;

import std;
import math;
import os;

struct Rng {
    s: u64[4] = [0; 4],
}

fn rotl64(x: u64, k: u64) -> u64 {
    return (x << k) | (x >> (64 - k));
}

fn splitmix64(state: u64&) -> u64 {
    state = state + 0x9e3779b97f4a7c15;
    var z = state;
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9;
    z = (z ^ (z >> 27)) * 0x94d049bb133111eb;
    return z ^ (z >> 31);
}

// Deterministic seedable PRNG (Xoshiro256** initialized via SplitMix64).
fn from_seed(seed: u64) -> Rng {
    var sm = seed;
    var r = Rng { .. };
    for i in 4 { r.s[i] = splitmix64(sm); }
    return r;
}

// Non-deterministic PRNG seeded from the OS CSPRNG (`os::random_bytes`).
fn from_os() -> Rng, bool {
    var raw: u8[32] = [0; 32];
    if !random_bytes(raw[..]) { return from_seed(1), false; }
    var r = Rng { .. };
    for i in 4 {
        var v: u64 = 0;
        for j in 8 { v |= (raw[i * 8 + j] as u64) << ((j * 8) as u64); }
        r.s[i] = v;
    }
    if (r.s[0] | r.s[1] | r.s[2] | r.s[3]) == 0 { r = from_seed(1); }
    return r, true;
}

fn next_u64(r: Rng&) -> u64 {
    let result = rotl64(r.s[1] * 5, 7) * 9;
    let t = r.s[1] << 17;
    r.s[2] ^= r.s[0];
    r.s[3] ^= r.s[1];
    r.s[1] ^= r.s[2];
    r.s[0] ^= r.s[3];
    r.s[2] ^= t;
    r.s[3] = rotl64(r.s[3], 45);
    return result;
}

// Unbiased uniform integer in `[0, bound)` via exact rejection sampling (zero modulo bias).
fn next_u64_bound(r: Rng&, bound: u64) -> u64 {
    if bound <= 1 { return 0; }
    // threshold = (2^64 - bound) % bound = (-bound) % bound
    let zero: u64 = 0;
    let threshold = (zero - bound) % bound;
    loop {
        let v = next_u64(r);
        if v >= threshold { return v % bound; }
    }
}

// Unbiased uniform signed integer in `[lo, hi)` (returns `lo` if `hi <= lo`).
fn range_i64(r: Rng&, lo: i64, hi: i64) -> i64 {
    if hi <= lo { return lo; }
    let span: u64 = (hi as! u64) - (lo as! u64);
    return ((lo as! u64) + next_u64_bound(r, span)) as! i64;
}

// Exact 53-bit uniform `f64` in `[0.0, 1.0)`.
fn next_f64(r: Rng&) -> f64 {
    let bits = next_u64(r) >> 11;
    return (bits as f64) * (1.0 / 9007199254740992.0);
}

fn uniform_f64(r: Rng&, lo: f64, hi: f64) -> f64 {
    return lo + (hi - lo) * next_f64(r);
}

fn bernoulli(r: Rng&, p: f64) -> bool {
    if p <= 0.0 { return false; }
    if p >= 1.0 { return true; }
    return next_f64(r) < p;
}

// Standard Gaussian sample N(mean, stddev^2) via Box-Muller transform.
fn normal_f64(r: Rng&, mean: f64 = 0.0, stddev: f64 = 1.0) -> f64 {
    var u1 = next_f64(r);
    if u1 < 1e-15 { u1 = 1e-15; }
    let u2 = next_f64(r);
    let mag = sqrt(-2.0 * log(u1));
    let z = mag * cos(6.28318530717958647692 * u2);
    return mean + stddev * z;
}

// Exponential distribution with rate `lambda > 0` (returns 0.0 if `lambda <= 0`).
fn exp_f64(r: Rng&, lambda: f64) -> f64 {
    if lambda <= 0.0 { return 0.0; }
    var u = next_f64(r);
    if u < 1e-15 { u = 1e-15; }
    return -log(u) / lambda;
}

// In-place Fisher-Yates unbiased shuffle of an `i64` slice.
fn shuffle_i64(r: Rng&, xs: i64[:]) {
    var i = xs.len;
    while i > 1 {
        i -= 1;
        let j = next_u64_bound(r, (i + 1) as! u64) as! i64;
        let tmp = xs[i];
        xs[i] = xs[j];
        xs[j] = tmp;
    }
}

// Sample an index `0..weights.len` proportional to positive `weights` (returns -1 if total <= 0).
fn weighted_index(r: Rng&, weights: const f64[:]) -> i64 {
    var total: f64 = 0.0;
    for i in weights.len {
        if weights[i] > 0.0 { total += weights[i]; }
    }
    if total <= 0.0 { return -1; }
    let target = next_f64(r) * total;
    var acc:      f64 = 0.0;
    var last_pos: i64 = 0;
    for i in weights.len {
        if weights[i] > 0.0 {
            last_pos = i;
            acc += weights[i];
            if target < acc { return i; }
        }
    }
    return last_pos;
}

// Floyd's exact unbiased O(k) algorithm to sample `k` distinct indices from `[0, n)` without replacement.
fn sample_k(r: Rng&, n: i64, k: i64, out: i64[>..]&) -> bool {
    out.clear();
    if k < 0 || n < 0 || k > n { return false; }
    for j in (n - k)..n {
        let t = range_i64(r, 0, j + 1);
        var dup = false;
        for idx in out.len {
            if out[idx] == t {
                dup = true;
                break;
            }
        }
        out.push(if dup { j } else { t });
    }
    return true;
}
