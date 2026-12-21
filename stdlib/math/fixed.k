// The K standard library: `math.fixed` — pure-K signed Q47.16 fixed-point
// arithmetic (scale = 65536) with formally verified scaling, bounds, clamp,
// and absolute-value invariants.

namespace fixed;

import std;

const Q16_SHIFT: i64 = 16;
const Q16_SCALE: i64 = 65536;

fn fixed_from_int(n: i64) -> i64
    requires -1000000 <= n && n <= 1000000
    ensures exact: result == n * Q16_SCALE
{
    return n * Q16_SCALE;
}

fn fixed_add(a: i64, b: i64) -> i64
    requires -1000000000 <= a && a <= 1000000000 && -1000000000 <= b && b <= 1000000000
    ensures exact: result == a + b
{
    return a + b;
}

fn fixed_clamp(x: i64, lo: i64, hi: i64) -> i64
    requires lo <= hi
    ensures bounded: lo <= result && result <= hi
{
    return clamp(x, lo, hi);
}

fn fixed_abs(x: i64) -> i64
    requires -1000000000 <= x && x <= 1000000000
    ensures nonneg: result >= 0 && (result == x || result == -x)
{
    return abs(x);
}

fn to_int(q: i64) -> i64 {
    return q / Q16_SCALE;
}

fn from_f64(v: f64) -> i64 {
    return (v * 65536.0) as! i64;
}

fn to_f64(q: i64) -> f64 {
    return (q as f64) / 65536.0;
}

fn sub(a: i64, b: i64) -> i64 {
    return a - b;
}

fn mul(a: i64, b: i64) -> i64 {
    return (a * b) / Q16_SCALE;
}

fn div(a: i64, b: i64) -> bool, i64 {
    if b == 0 { return false, 0; }
    return true, (a * Q16_SCALE) / b;
}

fn lerp(a: i64, b: i64, t_q16: i64) -> i64 {
    return a + mul(b - a, t_q16);
}
