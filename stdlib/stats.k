// Pure-K descriptive statistics, quantiles (P50/P95/P99), linear regression,
// and numerically stable O(1)-memory Welford/Chan online `RunningStats`.
namespace stats;

import std;
import math;

fn mean(xs: const f64[:]) -> f64 {
    if xs.len == 0 { return 0.0; }
    var sum: f64 = 0.0;
    for i in xs.len { sum += xs[i]; }
    return sum / xs.len;
}

// Sample variance (Bessel's correction `n - 1`) when `sample == true`, population variance (`n`) otherwise.
fn variance(xs: const f64[:], sample: bool) -> f64 {
    if xs.len == 0 || (sample && xs.len < 2) { return 0.0; }
    let m = mean(xs);
    var acc: f64 = 0.0;
    for i in xs.len {
        let d = xs[i] - m;
        acc += d * d;
    }
    let denom = if sample { (xs.len - 1) as f64 } else { xs.len as f64 };
    return acc / denom;
}

fn stddev(xs: const f64[:], sample: bool) -> f64 { return sqrt(variance(xs, sample)); }

fn min_max(xs: const f64[:]) -> f64, f64, bool {
    if xs.len == 0 { return 0.0, 0.0, false; }
    var lo = xs[0];
    var hi = xs[0];
    for i in xs.len {
        if xs[i] < lo { lo = xs[i]; }
        if xs[i] > hi { hi = xs[i]; }
    }
    return lo, hi, true;
}

// Linear-interpolation percentile (`p` in `0.0..100.0`, e.g. 50.0, 95.0, 99.0).
// Does not mutate `xs`. Returns `(val, ok)`.
fn percentile(xs: const f64[:], p: f64) -> f64, bool {
    if xs.len == 0 || p < 0.0 || p > 100.0 { return 0.0, false; }
    var sorted: f64[>..] = [];
    for i in xs.len { sorted.push(xs[i]); }
    sort(sorted[..]);
    if sorted.len == 1 { return sorted[0], true; }
    let rank = (p / 100.0) * (sorted.len - 1);
    let lo = rank as! i64;
    let hi = if lo + 1 < sorted.len { lo + 1 } else { lo };
    let frac = rank - lo;
    return sorted[lo] + frac * (sorted[hi] - sorted[lo]), true;
}

fn median(xs: const f64[:]) -> f64, bool { return percentile(xs, 50.0); }

// Sample covariance between equal-length slices `xs` and `ys`.
fn covariance(xs: const f64[:], ys: const f64[:]) -> f64, bool {
    if xs.len != ys.len || xs.len < 2 { return 0.0, false; }
    let mx = mean(xs);
    let my = mean(ys);
    var acc: f64 = 0.0;
    for i in xs.len { acc += (xs[i] - mx) * (ys[i] - my); }
    return acc / (xs.len - 1), true;
}

// Pearson correlation coefficient `r` in `[-1.0, 1.0]`.
fn pearson_corr(xs: const f64[:], ys: const f64[:]) -> f64, bool {
    let cov, ok = covariance(xs, ys);
    if !ok { return 0.0, false; }
    let sx = stddev(xs, true);
    let sy = stddev(ys, true);
    if sx == 0.0 || sy == 0.0 { return 0.0, false; }
    return cov / (sx * sy), true;
}

struct LinReg {
    slope:     f64 = 0.0,
    intercept: f64 = 0.0,
    r2:        f64 = 0.0,
}

// Ordinary least-squares simple linear regression `y = slope * x + intercept`.
fn linear_regression(xs: const f64[:], ys: const f64[:], out: LinReg&) -> bool {
    if xs.len != ys.len || xs.len < 2 { return false; }
    let mx = mean(xs);
    let my = mean(ys);
    var sxx: f64 = 0.0;
    var syy: f64 = 0.0;
    var sxy: f64 = 0.0;
    for i in xs.len {
        let dx = xs[i] - mx;
        let dy = ys[i] - my;
        sxx += dx * dx;
        syy += dy * dy;
        sxy += dx * dy;
    }
    if sxx == 0.0 { return false; }
    let slope = sxy / sxx;
    let intercept = my - slope * mx;
    let r2 = if syy == 0.0 { 1.0 } else { (sxy * sxy) / (sxx * syy) };
    out = LinReg { slope: slope, intercept: intercept, r2: r2 };
    return true;
}

// ---- Welford's online O(1)-memory running statistics + Chan's parallel merge ----

struct RunningStats {
    count:  u64 = 0,
    mean_v: f64 = 0.0,
    m2:     f64 = 0.0,
    min_v:  f64 = 0.0,
    max_v:  f64 = 0.0,
}

fn rs_push(rs: RunningStats&, x: f64) {
    if rs.count == 0 {
        rs.min_v = x;
        rs.max_v = x;
    } else {
        if x < rs.min_v { rs.min_v = x; }
        if x > rs.max_v { rs.max_v = x; }
    }
    rs.count += 1;
    let delta = x - rs.mean_v;
    rs.mean_v += delta / rs.count;
    let delta2 = x - rs.mean_v;
    rs.m2 += delta * delta2;
}

fn rs_variance(rs: RunningStats, sample: bool) -> f64 {
    if rs.count == 0 || (sample && rs.count < 2) { return 0.0; }
    let denom = if sample { (rs.count - 1) as f64 } else { rs.count as f64 };
    return rs.m2 / denom;
}

fn rs_stddev(rs: RunningStats, sample: bool) -> f64 { return sqrt(rs_variance(rs, sample)); }

// Merge two independent `RunningStats` accumulators via Chan's parallel formula.
fn rs_merge(a: RunningStats, b: RunningStats) -> RunningStats {
    if a.count == 0 { return b; }
    if b.count == 0 { return a; }
    let n = a.count + b.count;
    let delta = b.mean_v - a.mean_v;
    let nf = n as f64;
    let af = a.count as f64;
    let bf = b.count as f64;
    return RunningStats {
        count:  n,
        mean_v: a.mean_v + delta * (bf / nf),
        m2:     a.m2 + b.m2 + delta * delta * (af * bf / nf),
        min_v:  if a.min_v < b.min_v { a.min_v } else { b.min_v },
        max_v:  if a.max_v > b.max_v { a.max_v } else { b.max_v },
    };
}
