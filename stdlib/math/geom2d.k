// The K standard library: `math.geom2d` — pure-K 2D computational geometry
// (Vec2, AABB2 with V17 pure-K builtin finite-float `struct invariant`, lerp,
// cross/dot products, triangle inclusion, and signed polygon area).

namespace geom2d;

import std;

struct Vec2 {
    x: f64 = 0.0,
    y: f64 = 0.0,
}

struct AABB2 {
    min_x: f64 = 0.0,
    max_x: f64 = 0.0,
    min_y: f64 = 0.0,
    max_y: f64 = 0.0,
    invariant ordered: -1000000.0 <= min_x && min_x <= max_x && max_x <= 1000000.0 &&
                       -1000000.0 <= min_y && min_y <= max_y && max_y <= 1000000.0,
}

fn aabb_make(x0: f64, y0: f64, x1: f64, y1: f64) -> AABB2
    requires -1000000.0 <= x0 && x0 <= x1 && x0 <= 1000000.0 && -1000000.0 <= x1 && x1 <= 1000000.0
    requires -1000000.0 <= y0 && y0 <= y1 && y0 <= 1000000.0 && -1000000.0 <= y1 && y1 <= 1000000.0
    ensures exact: result.min_x == x0 && result.max_x == x1 && result.min_y == y0 && result.max_y == y1
{
    return AABB2 { min_x: x0, max_x: x1, min_y: y0, max_y: y1 };
}

fn aabb_width(b: AABB2) -> f64
    ensures nonneg: result >= 0.0 && result <= 2000000.0
{
    return b.max_x - b.min_x;
}

fn aabb_height(b: AABB2) -> f64
    ensures nonneg: result >= 0.0 && result <= 2000000.0
{
    return b.max_y - b.min_y;
}

fn lerp_f64(a: f64, b: f64, t: f64) -> f64
    requires -1000.0 <= a && a <= 1000.0 && -1000.0 <= b && b <= 1000.0 && a <= b && 0.0 <= t && t <= 1.0
    ensures in_range: a <= result && result <= b
{
    return a + (b - a) * t;
}

fn aabb_contains(b: AABB2, p: Vec2) -> bool {
    return p.x >= b.min_x && p.x <= b.max_x && p.y >= b.min_y && p.y <= b.max_y;
}

fn aabb_intersects(a: AABB2, b: AABB2) -> bool {
    return a.min_x <= b.max_x && a.max_x >= b.min_x && a.min_y <= b.max_y && a.max_y >= b.min_y;
}

fn dot2(a: Vec2, b: Vec2) -> f64 {
    return a.x * b.x + a.y * b.y;
}

fn cross2(a: Vec2, b: Vec2) -> f64 {
    return a.x * b.y - a.y * b.x;
}

fn orient2d(a: Vec2, b: Vec2, c: Vec2) -> f64 {
    return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
}

// Returns true iff point `p` lies inside or on the boundary of triangle `(a, b, c)`.
fn point_in_triangle(p: Vec2, a: Vec2, b: Vec2, c: Vec2) -> bool {
    let d1 = orient2d(a, b, p);
    let d2 = orient2d(b, c, p);
    let d3 = orient2d(c, a, p);
    let has_neg = (d1 < 0.0) || (d2 < 0.0) || (d3 < 0.0);
    let has_pos = (d1 > 0.0) || (d2 > 0.0) || (d3 > 0.0);
    return !(has_neg && has_pos);
}

// Twice the signed area of a simple 2D polygon (positive for counter-clockwise winding).
fn polygon_area2(xs: const f64[:], ys: const f64[:]) -> f64 {
    if xs.len < 3 || xs.len != ys.len { return 0.0; }
    var acc: f64 = 0.0;
    let n = xs.len;
    for i in n {
        let j = if i + 1 < n { i + 1 } else { 0 };
        acc += xs[i] * ys[j] - xs[j] * ys[i];
    }
    return acc;
}
