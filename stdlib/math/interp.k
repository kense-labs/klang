// The K standard library: `math.interp` — pure-K linear, piecewise-linear,
// and cubic Hermite smoothstep interpolation with V23 SOS and convex-hull
// formal verification proofs.

namespace interp;

import std;

fn interp_clamp01(t: f64) -> f64
    requires -1000000.0 <= t && t <= 1000000.0
    ensures unit: 0.0 <= result && result <= 1.0
{
    return clamp(t, 0.0, 1.0);
}

fn interp_smoothstep(t: f64) -> f64
    requires 0.0 <= t && t <= 1.0
    ensures unit_sos: 0.0 <= result && result <= 1.0
{
    return t * t * (3.0 - 2.0 * t);
}

fn interp_lerp(a: f64, b: f64, t: f64) -> f64
    requires -10000.0 <= a && a <= 10000.0 && -10000.0 <= b && b <= 10000.0 && a <= b && 0.0 <= t && t <= 1.0
    ensures convex: a <= result && result <= b
{
    return a + (b - a) * t;
}

fn smoothstep_range(edge0: f64, edge1: f64, x: f64) -> f64 {
    if edge1 <= edge0 { return if x < edge0 { 0.0 } else { 1.0 }; }
    let t = interp_clamp01((x - edge0) / (edge1 - edge0));
    return interp_smoothstep(t);
}

fn inverse_lerp(a: f64, b: f64, v: f64) -> f64 {
    if b == a { return 0.0; }
    return (v - a) / (b - a);
}

fn piecewise_linear(xs: const f64[:], ys: const f64[:], x: f64) -> f64 {
    let n = xs.len;
    if n == 0 || ys.len != n { return 0.0; }
    if n == 1 || x <= xs[0] { return ys[0]; }
    if x >= xs[n - 1] { return ys[n - 1]; }
    var lo: i64 = 0;
    var hi: i64 = n - 1;
    while lo + 1 < hi {
        let mid = lo + (hi - lo) / 2;
        if xs[mid] <= x { lo = mid; } else { hi = mid; }
    }
    let span = xs[hi] - xs[lo];
    if span <= 0.0 { return ys[lo]; }
    let t = (x - xs[lo]) / span;
    return ys[lo] + (ys[hi] - ys[lo]) * t;
}
