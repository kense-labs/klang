// KUI GPU UI Engine — 2D Vector PathBuilder with bezier flattening,
// elliptical arcs, polygon ear-clipping fill, and anti-aliased stroke tessellation.

namespace kui_ui;

import std;
import math;
import kgpui;
import .color;
import .geom;
import .draw;

struct SubPath {
    start: i32,
    count: i32,
    closed: bool,
}

root struct PathBuilder {
    pts: kgpui::Point[>..] = [],
    subs: SubPath[>..] = [],
    cur: kgpui::Point = kgpui::Point { .. },
    sub_start: kgpui::Point = kgpui::Point { .. },
    has_cur: bool = false,
    quad_tolerance: f32 = 0.0,
}

fn reset(pb: PathBuilder&) {
    pb.pts.resize(0);
    pb.subs.resize(0);
    pb.cur = kgpui::Point { .. };
    pb.sub_start = kgpui::Point { .. };
    pb.has_cur = false;
}

fn move_to(pb: PathBuilder&, p: kgpui::Point) {
    let start = pb.pts.len as i32;
    pb.pts.push(p);
    pb.subs.push(SubPath { start: start, count: 1, closed: false });
    pb.cur = p;
    pb.sub_start = p;
    pb.has_cur = true;
}

fn line_to(pb: PathBuilder&, p: kgpui::Point) {
    if !pb.has_cur || pb.subs.len == 0 {
        pb.move_to(p);
        return;
    }
    let dx = p.x - pb.cur.x;
    let dy = p.y - pb.cur.y;
    if dx * dx + dy * dy < 0.0001 { return; }
    pb.pts.push(p);
    let last = pb.subs.len - 1;
    pb.subs[last].count += 1;
    pb.cur = p;
}

fn close(pb: PathBuilder&) {
    if pb.subs.len == 0 { return; }
    let last = pb.subs.len - 1;
    pb.subs[last].closed = true;
    pb.cur = pb.sub_start;
}

fn quad_to(pb: PathBuilder&, ctrl: kgpui::Point, to: kgpui::Point) {
    if !pb.has_cur { pb.move_to(kgpui::Point { .. }); }
    let p0 = pb.cur;
    // For n equal intervals the maximum chord error of a quadratic is
    // |P0 - 2P1 + P2| / (4*n*n). Small outlines need very few segments.
    var steps: i64 = 14;
    if pb.quad_tolerance > 0.0 {
        let dx = p0.x - 2.0*ctrl.x + to.x;
        let dy = p0.y - 2.0*ctrl.y + to.y;
        let segments = sqrt(sqrt(dx*dx + dy*dy) / (4.0 * pb.quad_tolerance));
        steps = min(64, max(1, ceil(segments) as i64));
    }
    for i in 1..steps + 1 {
        let t = (i as f32) / steps;
        let inv = 1.0 - t;
        let x = inv * inv * p0.x + 2.0 * inv * t * ctrl.x + t * t * to.x;
        let y = inv * inv * p0.y + 2.0 * inv * t * ctrl.y + t * t * to.y;
        pb.line_to(kgpui::Point { x: x, y: y });
    }
}

fn cubic_to(pb: PathBuilder&, c1: kgpui::Point, c2: kgpui::Point, to: kgpui::Point) {
    if !pb.has_cur { pb.move_to(kgpui::Point { .. }); }
    let p0 = pb.cur;
    let steps = 20;
    for i in 1..steps + 1 {
        let t = (i as f32) / steps;
        let inv = 1.0 - t;
        let inv2 = inv * inv;
        let t2 = t * t;
        let x = inv2 * inv * p0.x + 3.0 * inv2 * t * c1.x + 3.0 * inv * t2 * c2.x + t2 * t * to.x;
        let y = inv2 * inv * p0.y + 3.0 * inv2 * t * c1.y + 3.0 * inv * t2 * c2.y + t2 * t * to.y;
        pb.line_to(kgpui::Point { x: x, y: y });
    }
}

// SVG elliptical arc conversion (W3C SVG 1.1 F.6.5 implementation).
fn svg_arc_to(
    pb: PathBuilder&,
    rx_in: f32,
    ry_in: f32,
    x_rot_deg: f32,
    large_arc: bool,
    sweep: bool,
    to: kgpui::Point,
) {
    if !pb.has_cur { pb.move_to(to); return; }
    let p0 = pb.cur;
    var rx = abs(rx_in);
    var ry = abs(ry_in);
    if rx < 0.0001 || ry < 0.0001 {
        pb.line_to(to);
        return;
    }
    let dx2 = (p0.x - to.x) * 0.5;
    let dy2 = (p0.y - to.y) * 0.5;
    if dx2 * dx2 + dy2 * dy2 < 0.000001 { return; }

    let phi = radians(x_rot_deg);
    let cos_p = cos(phi);
    let sin_p = sin(phi);
    let x1p = cos_p * dx2 + sin_p * dy2;
    let y1p = -sin_p * dx2 + cos_p * dy2;

    var rx2 = rx * rx;
    var ry2 = ry * ry;
    let x1p2 = x1p * x1p;
    let y1p2 = y1p * y1p;
    let lam = x1p2 / rx2 + y1p2 / ry2;
    if lam > 1.0 {
        let s = sqrt(lam);
        rx *= s;
        ry *= s;
        rx2 = rx * rx;
        ry2 = ry * ry;
    }

    let num = max(0.0, rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2);
    let den = rx2 * y1p2 + ry2 * x1p2;
    var coef = if den > 0.000001 { sqrt(num / den) } else { 0.0 };
    if large_arc == sweep { coef = -coef; }
    let cxp = coef * (rx * y1p / ry);
    let cyp = coef * (-ry * x1p / rx);

    let cx = cos_p * cxp - sin_p * cyp + (p0.x + to.x) * 0.5;
    let cy = sin_p * cxp + cos_p * cyp + (p0.y + to.y) * 0.5;

    let ux = (x1p - cxp) / rx;
    let uy = (y1p - cyp) / ry;
    let vx = (-x1p - cxp) / rx;
    let vy = (-y1p - cyp) / ry;

    let theta1 = atan2(uy, ux);
    var dtheta = atan2(ux * vy - uy * vx, ux * vx + uy * vy);
    if !sweep && dtheta > 0.0 { dtheta -= TAU; }
    else if sweep && dtheta < 0.0 { dtheta += TAU; }

    let segs = max(6, ((abs(dtheta) / 0.25) as i64) + 1);
    for i in 1..segs + 1 {
        let ang = theta1 + dtheta * ((i as f32) / segs);
        let ex = rx * cos(ang);
        let ey = ry * sin(ang);
        let x = cos_p * ex - sin_p * ey + cx;
        let y = sin_p * ex + cos_p * ey + cy;
        pb.line_to(kgpui::Point { x: x, y: y });
    }
}

fn add_circle(pb: PathBuilder&, cx: f32, cy: f32, r: f32, segments: i64 = 24) {
    if r <= 0.0 { return; }
    let n = max(8, segments);
    for i in 0..n {
        let ang = ((i as f32) / n) * TAU;
        let p = kgpui::Point { x: cx + cos(ang) * r, y: cy + sin(ang) * r };
        if i == 0 { pb.move_to(p); } else { pb.line_to(p); }
    }
    pb.close();
}

fn add_arc(pb: PathBuilder&, cx: f32, cy: f32, r: f32, a0: f32, a1: f32, segments: i64 = 24) {
    let n = max(4, segments);
    for i in 0..n + 1 {
        let t = (i as f32) / n;
        let ang = a0 + (a1 - a0) * t;
        let p = kgpui::Point { x: cx + cos(ang) * r, y: cy + sin(ang) * r };
        if i == 0 { pb.move_to(p); } else { pb.line_to(p); }
    }
}

fn add_ellipse(pb: PathBuilder&, cx: f32, cy: f32, rx: f32, ry: f32, segments: i64 = 28) {
    if rx <= 0.0 || ry <= 0.0 { return; }
    let n = max(8, segments);
    for i in 0..n {
        let ang = ((i as f32) / n) * TAU;
        let p = kgpui::Point { x: cx + cos(ang) * rx, y: cy + sin(ang) * ry };
        if i == 0 { pb.move_to(p); } else { pb.line_to(p); }
    }
    pb.close();
}

fn add_rounded_rect(pb: PathBuilder&, x: f32, y: f32, w: f32, h: f32, rx_in: f32, ry_in: f32) {
    let rx = min(rx_in, w * 0.5);
    let ry = min(ry_in, h * 0.5);
    if rx <= 0.01 && ry <= 0.01 {
        pb.add_rect(x, y, w, h);
        return;
    }
    let k: f32 = 0.55228475;
    pb.move_to(kgpui::Point { x: x + rx, y: y });
    pb.line_to(kgpui::Point { x: x + w - rx, y: y });
    pb.cubic_to(
        kgpui::Point { x: x + w - rx * (1.0 - k), y: y },
        kgpui::Point { x: x + w, y: y + ry * (1.0 - k) },
        kgpui::Point { x: x + w, y: y + ry },
    );
    pb.line_to(kgpui::Point { x: x + w, y: y + h - ry });
    pb.cubic_to(
        kgpui::Point { x: x + w, y: y + h - ry * (1.0 - k) },
        kgpui::Point { x: x + w - rx * (1.0 - k), y: y + h },
        kgpui::Point { x: x + w - rx, y: y + h },
    );
    pb.line_to(kgpui::Point { x: x + rx, y: y + h });
    pb.cubic_to(
        kgpui::Point { x: x + rx * (1.0 - k), y: y + h },
        kgpui::Point { x: x, y: y + h - ry * (1.0 - k) },
        kgpui::Point { x: x, y: y + h - ry },
    );
    pb.line_to(kgpui::Point { x: x, y: y + ry });
    pb.cubic_to(
        kgpui::Point { x: x, y: y + ry * (1.0 - k) },
        kgpui::Point { x: x + rx * (1.0 - k), y: y },
        kgpui::Point { x: x + rx, y: y },
    );
    pb.close();
}

fn add_rect(pb: PathBuilder&, x: f32, y: f32, w: f32, h: f32) {
    pb.move_to(kgpui::Point { x: x, y: y });
    pb.line_to(kgpui::Point { x: x + w, y: y });
    pb.line_to(kgpui::Point { x: x + w, y: y + h });
    pb.line_to(kgpui::Point { x: x, y: y + h });
    pb.close();
}

fn cross2(a: kgpui::Point, b: kgpui::Point, c: kgpui::Point) -> f32 {
    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
}

fn point_in_tri(p: kgpui::Point, a: kgpui::Point, b: kgpui::Point, c: kgpui::Point) -> bool {
    let d1 = cross2(p, a, b);
    let d2 = cross2(p, b, c);
    let d3 = cross2(p, c, a);
    let has_neg = (d1 < 0.0) || (d2 < 0.0) || (d3 < 0.0);
    let has_pos = (d1 > 0.0) || (d2 > 0.0) || (d3 > 0.0);
    !(has_neg && has_pos)
}

fn point_in_poly_idx(pb: const PathBuilder&, poly: const i32[:], p: kgpui::Point) -> bool {
    var inside = false;
    let n = poly.len;
    if n < 3 { return false; }
    var j = n - 1;
    for i in 0..n {
        let pi = pb.pts[poly[i]];
        let pj = pb.pts[poly[j]];
        let yi = pi.y > p.y;
        let yj = pj.y > p.y;
        if yi != yj {
            let denom = pj.y - pi.y;
            if denom != 0.0 {
                let x_hit = (pj.x - pi.x) * (p.y - pi.y) / denom + pi.x;
                if p.x < x_hit { inside = !inside; }
            }
        }
        j = i;
    }
    inside
}

fn poly_signed_area(pb: const PathBuilder&, poly: const i32[:]) -> f32 {
    var area: f32 = 0.0;
    let n = poly.len;
    for i in 0..n {
        let p0 = pb.pts[poly[i]];
        let p1 = pb.pts[poly[(i + 1) % n]];
        area += (p0.x * p1.y - p1.x * p0.y);
    }
    area * 0.5
}

fn reverse_i32(arr: i32[>..]&) {
    var lo: i64 = 0;
    var hi: i64 = arr.len - 1;
    while lo < hi {
        let tmp = arr[lo];
        arr[lo] = arr[hi];
        arr[hi] = tmp;
        lo += 1;
        hi -= 1;
    }
}

fn seg_intersect_proper(a: kgpui::Point, b: kgpui::Point, c: kgpui::Point, d: kgpui::Point) -> bool {
    let c1 = cross2(a, b, c);
    let c2 = cross2(a, b, d);
    let c3 = cross2(c, d, a);
    let c4 = cross2(c, d, b);
    ((c1 > 0.0 && c2 < 0.0) || (c1 < 0.0 && c2 > 0.0))
        && ((c3 > 0.0 && c4 < 0.0) || (c3 < 0.0 && c4 > 0.0))
}

fn splice_hole(pb: const PathBuilder&, outer: i32[>..]&, hole: const i32[:]) {
    if outer.len < 3 || hole.len < 3 { return; }
    // Pick rightmost vertex of hole
    var h_idx: i64 = 0;
    var best_x: f32 = pb.pts[hole[0]].x;
    for i in 1..hole.len {
        let vx = pb.pts[hole[i]].x;
        if vx > best_x { best_x = vx; h_idx = i; }
    }
    let hp = pb.pts[hole[h_idx]];

    // Find closest mutually-visible vertex on outer (preferring x >= hp.x)
    var b_idx: i64 = -1;
    var best_d2: f32 = 1e30;
    for pass in 0..2 {
        for i in 0..outer.len {
            let op = pb.pts[outer[i]];
            if pass == 0 && op.x < hp.x - 0.001 { continue; }
            let dx = op.x - hp.x;
            let dy = op.y - hp.y;
            let d2 = dx * dx + dy * dy;
            if d2 >= best_d2 { continue; }
            var blocked = false;
            // Check bridge does not intersect any outer edge
            for e in 0..outer.len {
                let e0 = outer[e];
                let e1 = outer[(e + 1) % outer.len];
                if e0 == outer[i] || e1 == outer[i] { continue; }
                if seg_intersect_proper(hp, op, pb.pts[e0], pb.pts[e1]) {
                    blocked = true;
                    break;
                }
            }
            if !blocked {
                // Check bridge does not intersect any hole edge
                for e in 0..hole.len {
                    let e0 = hole[e];
                    let e1 = hole[(e + 1) % hole.len];
                    if e0 == hole[h_idx] || e1 == hole[h_idx] { continue; }
                    if seg_intersect_proper(hp, op, pb.pts[e0], pb.pts[e1]) {
                        blocked = true;
                        break;
                    }
                }
            }
            if !blocked {
                best_d2 = d2;
                b_idx = i;
            }
        }
        if b_idx >= 0 { break; }
    }
    if b_idx < 0 { b_idx = 0; }

    var merged: i32[>..] = [];
    for i in 0..(b_idx + 1) { merged.push(outer[i]); }
    for k in 0..hole.len { merged.push(hole[(h_idx + k) % hole.len]); }
    merged.push(hole[h_idx]);
    merged.push(outer[b_idx]);
    for i in (b_idx + 1)..outer.len { merged.push(outer[i]); }
    outer.resize(0);
    for v in merged { outer.push(v); }
}

fn ear_clip_polygon(pb: const PathBuilder&, dl: DrawList&, idx_in: const i32[:], c: kgpui::QuadColor) {
    var idx: i32[>..] = [];
    for v in idx_in { idx.push(v); }
    var guard_iters: i64 = idx.len * idx.len + 32;
    while idx.len > 3 && guard_iters > 0 {
        guard_iters -= 1;
        var ear_found = false;
        for i in 0..idx.len {
            let n = idx.len;
            let prev = idx[(i + n - 1) % n];
            let curr = idx[i];
            let next = idx[(i + 1) % n];
            if prev == curr || curr == next || prev == next {
                remove_at(idx, i);
                ear_found = true;
                break;
            }
            let a = pb.pts[prev];
            let b = pb.pts[curr];
            let d = pb.pts[next];
            if cross2(a, b, d) <= 0.00001 { continue; }
            var inside = false;
            for j in 0..n {
                let vj = idx[j];
                if vj == prev || vj == curr || vj == next { continue; }
                let pj = pb.pts[vj];
                if (pj.x == a.x && pj.y == a.y) || (pj.x == b.x && pj.y == b.y) || (pj.x == d.x && pj.y == d.y) { continue; }
                if point_in_tri(pj, a, b, d) {
                    inside = true;
                    break;
                }
            }
            if !inside {
                dl.emit_tri(a.x, a.y, b.x, b.y, d.x, d.y, c);
                remove_at(idx, i);
                ear_found = true;
                break;
            }
        }
        if !ear_found {
            let p0 = pb.pts[idx[0]];
            for i in 1..idx.len - 1 {
                let p1 = pb.pts[idx[i]];
                let p2 = pb.pts[idx[i + 1]];
                dl.emit_tri(p0.x, p0.y, p1.x, p1.y, p2.x, p2.y, c);
            }
            idx.resize(0);
            break;
        }
    }
    if idx.len == 3 {
        let a = pb.pts[idx[0]];
        let b = pb.pts[idx[1]];
        let d = pb.pts[idx[2]];
        dl.emit_tri(a.x, a.y, b.x, b.y, d.x, d.y, c);
    }
}

// Triangulate and emit filled subpaths (hole-aware ear-clipping for arbitrary even-odd compound polygons).
fn fill_into(pb: const PathBuilder&, dl: DrawList&, color: kgpui::Hsla) {
    if color.is_transparent() || pb.subs.len == 0 { return; }
    let c = color.to_rgba();
    let start_v = dl.begin_tris();

    // Flatten cleaned subpaths into one pool + span table
    var pool: i32[>..] = [];
    var p_start: i64[>..] = [];
    var p_len: i64[>..] = [];
    var p_area: f32[>..] = [];
    var p_maxx: f32[>..] = [];

    for s in 0..pb.subs.len {
        let sub = pb.subs[s];
        if sub.count < 3 { continue; }
        let st = pool.len;
        for k in 0..sub.count {
            let v = sub.start + k;
            if pool.len > st {
                let prev = pb.pts[pool[pool.len - 1]];
                let cur = pb.pts[v];
                let dx = cur.x - prev.x;
                let dy = cur.y - prev.y;
                if dx * dx + dy * dy < 0.0001 { continue; }
            }
            pool.push(v);
        }
        while pool.len - st >= 3 {
            let first = pb.pts[pool[st]];
            let last = pb.pts[pool[pool.len - 1]];
            let dx = first.x - last.x;
            let dy = first.y - last.y;
            if dx * dx + dy * dy < 0.0001 { pool.resize(pool.len - 1); } else { break; }
        }
        let ln = pool.len - st;
        if ln < 3 {
            pool.resize(st);
            continue;
        }
        let ar = poly_signed_area(pb, pool[st..pool.len]);
        if abs(ar) < 0.0001 {
            pool.resize(st);
            continue;
        }
        var mx: f32 = pb.pts[pool[st]].x;
        for k in (st + 1)..pool.len {
            if pb.pts[pool[k]].x > mx { mx = pb.pts[pool[k]].x; }
        }
        p_start.push(st);
        p_len.push(ln);
        p_area.push(abs(ar));
        p_maxx.push(mx);
    }

    let m = p_start.len;
    if m == 0 {
        dl.end_tris(start_v);
        return;
    }

    // Determine even-odd nesting depth & immediate enclosing parent for each subpath
    var depth: i32[>..] = [];
    var parent: i64[>..] = [];
    for i in 0..m {
        var d: i32 = 0;
        var best_p: i64 = -1;
        var best_a: f32 = 1e30;
        let sample = pb.pts[pool[p_start[i]]];
        for j in 0..m {
            if i == j { continue; }
            if p_area[j] <= p_area[i] { continue; }
            let poly_j = pool[p_start[j]..(p_start[j] + p_len[j])];
            if point_in_poly_idx(pb, poly_j, sample) {
                d += 1;
                if p_area[j] < best_a {
                    best_a = p_area[j];
                    best_p = j;
                }
            }
        }
        depth.push(d);
        parent.push(best_p);
    }

    // For every even-depth outer polygon, splice its odd-depth direct holes (sorted rightmost-first)
    var outer: i32[>..] = [];
    var holes: i64[>..] = [];
    var hole_buf: i32[>..] = [];
    for i in 0..m {
        if (depth[i] % 2) != 0 { continue; }
        outer.resize(0);
        let st = p_start[i];
        let ln = p_len[i];
        for k in 0..ln { outer.push(pool[st + k]); }
        if poly_signed_area(pb, outer) < 0.0 { reverse_i32(outer); }

        holes.resize(0);
        for j in 0..m {
            if (depth[j] % 2) == 1 && parent[j] == i { holes.push(j); }
        }
        // Sort holes by rightmost X descending so earlier bridges don't intersect later holes
        for a in 0..holes.len {
            for b in (a + 1)..holes.len {
                if p_maxx[holes[b]] > p_maxx[holes[a]] {
                    let tmp = holes[a];
                    holes[a] = holes[b];
                    holes[b] = tmp;
                }
            }
        }
        for h in holes {
            hole_buf.resize(0);
            let hst = p_start[h];
            let hln = p_len[h];
            for k in 0..hln { hole_buf.push(pool[hst + k]); }
            // Hole must have opposite winding (negative signed area)
            if poly_signed_area(pb, hole_buf) > 0.0 { reverse_i32(hole_buf); }
            splice_hole(pb, outer, hole_buf);
        }
        ear_clip_polygon(pb, dl, outer, c);
    }
    dl.end_tris(start_v);
}

// Emit round cap disk at p with radius r.
fn emit_cap(dl: DrawList&, p: kgpui::Point, r: f32, c: kgpui::QuadColor) {
    let segs = 10;
    for i in 0..segs {
        let a0 = ((i as f32) / segs) * TAU;
        let a1 = (((i + 1) as f32) / segs) * TAU;
        dl.emit_tri(
            p.x, p.y,
            p.x + cos(a0) * r, p.y + sin(a0) * r,
            p.x + cos(a1) * r, p.y + sin(a1) * r,
            c,
        );
    }
}

// Emit outward half-disk round cap at p facing direction angle base_ang (no overlap with segment body!).
fn emit_half_cap(dl: DrawList&, p: kgpui::Point, r: f32, base_ang: f32, c: kgpui::QuadColor) {
    let segs = 8;
    for i in 0..segs {
        let a0 = base_ang - (PI as f32) * 0.5 + ((i as f32) / segs) * PI;
        let a1 = base_ang - (PI as f32) * 0.5 + (((i + 1) as f32) / segs) * PI;
        dl.emit_tri(
            p.x, p.y,
            p.x + cos(a0) * r, p.y + sin(a0) * r,
            p.x + cos(a1) * r, p.y + sin(a1) * r,
            c,
        );
    }
}

// Emit stroked subpaths with seamless mitered joins (zero double-alpha overlap on translucent strokes!)
// and outward half-disk round caps on open endpoints.
fn stroke_into(pb: const PathBuilder&, dl: DrawList&, width: f32, color: kgpui::Hsla, round_caps: bool = true) {
    if color.is_transparent() || width <= 0.0 || pb.subs.len == 0 { return; }
    let c = color.to_rgba();
    let half = width * 0.5;
    let start_v = dl.begin_tris();
    for s in 0..pb.subs.len {
        let sub = pb.subs[s];
        if sub.count == 0 { continue; }
        if sub.count == 1 {
            emit_cap(dl, pb.pts[sub.start], half, c);
            continue;
        }

        // Compute per-vertex averaged/mitered normals so adjacent quads share exact edge vertices!
        let n_pts = sub.count as i64;
        var vnx: f32[>..] = [];
        var vny: f32[>..] = [];
        for k in 0..n_pts {
            let p_cur = pb.pts[sub.start + (k as i32)];
            var n0x: f32 = 0.0; var n0y: f32 = 0.0; var has0 = false;
            var n1x: f32 = 0.0; var n1y: f32 = 0.0; var has1 = false;

            if k > 0 || sub.closed {
                let pi = if k > 0 { k - 1 } else { n_pts - 1 };
                let pp = pb.pts[sub.start + (pi as i32)];
                let dx = p_cur.x - pp.x;
                let dy = p_cur.y - pp.y;
                let l = sqrt(dx * dx + dy * dy);
                if l > 0.0001 { n0x = -dy / l; n0y = dx / l; has0 = true; }
            }
            if k + 1 < n_pts || sub.closed {
                let ni = (k + 1) % n_pts;
                let pn = pb.pts[sub.start + (ni as i32)];
                let dx = pn.x - p_cur.x;
                let dy = pn.y - p_cur.y;
                let l = sqrt(dx * dx + dy * dy);
                if l > 0.0001 { n1x = -dy / l; n1y = dx / l; has1 = true; }
            }

            if has0 && has1 {
                var mx = n0x + n1x;
                var my = n0y + n1y;
                let ml = sqrt(mx * mx + my * my);
                if ml > 0.001 {
                    mx /= ml; my /= ml;
                    let dot = max(0.5, mx * n1x + my * n1y);
                    let scale = min(1.8, 1.0 / dot) * half;
                    vnx.push(mx * scale);
                    vny.push(my * scale);
                } else {
                    vnx.push(n1x * half);
                    vny.push(n1y * half);
                }
            } else if has1 {
                vnx.push(n1x * half);
                vny.push(n1y * half);
            } else if has0 {
                vnx.push(n0x * half);
                vny.push(n0y * half);
            } else {
                vnx.push(0.0);
                vny.push(half);
            }
        }

        let seg_count = if sub.closed { n_pts } else { n_pts - 1 };
        for k in 0..seg_count {
            let k1 = (k + 1) % n_pts;
            let p0 = pb.pts[sub.start + (k as i32)];
            let p1 = pb.pts[sub.start + (k1 as i32)];
            let a0x = p0.x + vnx[k];  let a0y = p0.y + vny[k];
            let b0x = p0.x - vnx[k];  let b0y = p0.y - vny[k];
            let a1x = p1.x + vnx[k1]; let a1y = p1.y + vny[k1];
            let b1x = p1.x - vnx[k1]; let b1y = p1.y - vny[k1];
            dl.emit_tri(a0x, a0y, a1x, a1y, b1x, b1y, c);
            dl.emit_tri(a0x, a0y, b1x, b1y, b0x, b0y, c);
        }

        if round_caps && !sub.closed && n_pts >= 2 {
            let p0 = pb.pts[sub.start];
            let p1 = pb.pts[sub.start + 1];
            let ang0 = atan2(p0.y - p1.y, p0.x - p1.x);
            emit_half_cap(dl, p0, half, ang0, c);

            let pe = pb.pts[sub.start + ((n_pts - 1) as i32)];
            let pp = pb.pts[sub.start + ((n_pts - 2) as i32)];
            let ang1 = atan2(pe.y - pp.y, pe.x - pp.x);
            emit_half_cap(dl, pe, half, ang1, c);
        }
    }
    dl.end_tris(start_v);
}
