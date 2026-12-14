// DnsResolution — Interactive 6-stage isometric DNS lookup visualizer with quadratic arcs,
// animated glowing packet + comet trail, elliptical TTL cache ring, and bilingual stage scrubber.
// Direct pure-K port of upstream KUI `registry/src/components/dns_resolution.rs`
// and `apps/story/src/extra_story/dns_resolution.rs`.

namespace kui_dns_resolution;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.path;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.pro_icons;
import components.pro_chrome;

// Upstream 16-second playback cue times.
const MARK_0: f32 = 0.0;
const MARK_1: f32 = 1.9;
const MARK_2: f32 = 4.1;
const MARK_3: f32 = 6.3;
const MARK_4: f32 = 8.4;
const MARK_5: f32 = 11.0;
const MARK_6: f32 = 16.0;
const ANSWER_T: f32 = 8.4;
const CONNECTED_T: f32 = 10.3;
const HIT_T: f32 = 12.1;
const CACHED_T: f32 = 12.8;
const EXPIRE_T: f32 = 14.9;
const TAU_F32: f32 = 6.2831853;
const PI_F32: f32 = 3.1415927;

enum DnsNodeKind {
    Browser,
    Resolver,
    Root,
    Tld,
    Authoritative,
}

struct DnsNode {
    label: const u8[:] = "",
    meta: const u8[:] = "",
    detail: const u8[:] = "",
}

struct DnsResolutionOptions {
    domain: const u8[:] = "app.acme.dev",
    tld: const u8[:] = ".dev",
    base: const u8[:] = "acme.dev",
    address: const u8[:] = "203.0.113.24",
    ttl: i64 = 300,
    lookup_ms: i64 = 84,
    cached_ms: i64 = 1,
    speed: f32 = 1.0,
    paused: bool = false,
    controls: bool = true,
    caption: bool = true,
}

struct Snapshot {
    time: f32,
    stage: i64,
    expired: bool,
}

struct Platform {
    x: f32,
    y: f32,
    half: f32,
    depth: f32,
    label_y: f32,
}

struct DnsArc {
    sx: f32,
    sy: f32,
    cx: f32,
    cy: f32,
    ex: f32,
    ey: f32,
}

struct DnsResolution {
    id_str: const u8[:],
    options: DnsResolutionOptions,
    elapsed: f32 = 0.8,
    paused: bool = false,
    selected_node: i64 = -1,
}

fn new(id: const u8[:]) -> DnsResolution {
    DnsResolution {
        id_str: id,
        options: DnsResolutionOptions {},
        elapsed: 0.8,
        paused: false,
        selected_node: -1,
    }
}

fn mark_at(i: i64) -> f32 {
    if i <= 0 { return MARK_0; }
    if i == 1 { return MARK_1; }
    if i == 2 { return MARK_2; }
    if i == 3 { return MARK_3; }
    if i == 4 { return MARK_4; }
    if i == 5 { return MARK_5; }
    MARK_6
}

fn clamp01(v: f32) -> f32 {
    if v < 0.0 { return 0.0; }
    if v > 1.0 { return 1.0; }
    v
}

fn snap_at(raw_t: f32) -> Snapshot {
    var t = raw_t;
    while t >= MARK_6 { t = t - MARK_6; }
    while t < 0.0 { t = t + MARK_6; }
    var stg: i64 = 0;
    if t >= MARK_5 { stg = 5; }
    else if t >= MARK_4 { stg = 4; }
    else if t >= MARK_3 { stg = 3; }
    else if t >= MARK_2 { stg = 2; }
    else if t >= MARK_1 { stg = 1; }
    Snapshot {
        time: t,
        stage: stg,
        expired: t >= EXPIRE_T,
    }
}

fn snap_frac(sn: Snapshot, start: f32, end: f32) -> f32 {
    if end <= start { return 0.0; }
    clamp01((sn.time - start) / (end - start))
}

fn snap_ttl(sn: Snapshot) -> f32 {
    let f = snap_frac(sn, ANSWER_T, EXPIRE_T);
    // Approximate f^1.17 smoothly without needing powf.
    let curved = f * (0.82 + 0.18 * f);
    clamp01(1.0 - curved)
}

fn snap_alpha(sn: Snapshot) -> f32 {
    1.0 - snap_frac(sn, 15.62, 16.0)
}

fn wide_platform(i: i64) -> Platform {
    if i == 0 { return Platform { x: 160.0, y: 290.0, half: 74.0, depth: 14.0, label_y: 353.0 }; }
    if i == 1 { return Platform { x: 480.0, y: 290.0, half: 84.0, depth: 20.0, label_y: 364.0 }; }
    if i == 2 { return Platform { x: 850.0, y: 80.0, half: 58.0, depth: 26.0, label_y: 147.0 }; }
    if i == 3 { return Platform { x: 850.0, y: 272.0, half: 58.0, depth: 26.0, label_y: 339.0 }; }
    Platform { x: 850.0, y: 464.0, half: 58.0, depth: 26.0, label_y: 531.0 }
}

fn wide_arc(i: i64) -> DnsArc {
    let n0 = wide_platform(0);
    let n1 = wide_platform(1);
    let rx = n1.x;
    let ry = n1.y - 12.0;
    if i == 0 {
        return DnsArc { sx: n0.x, sy: n0.y, cx: 320.0, cy: 166.0, ex: rx, ey: ry };
    }
    if i == 1 {
        let n2 = wide_platform(2);
        return DnsArc { sx: rx, sy: ry, cx: 625.0, cy: 87.0, ex: n2.x, ey: n2.y };
    }
    if i == 2 {
        let n3 = wide_platform(3);
        return DnsArc { sx: rx, sy: ry, cx: 665.0, cy: 171.0, ex: n3.x, ey: n3.y };
    }
    let n4 = wide_platform(4);
    DnsArc { sx: rx, sy: ry, cx: 689.0, cy: 311.0, ex: n4.x, ey: n4.y }
}

fn arc_point_x(a: DnsArc, t: f32) -> f32 {
    let s = 1.0 - t;
    s * s * a.sx + 2.0 * s * t * a.cx + t * t * a.ex
}

fn arc_point_y(a: DnsArc, t: f32) -> f32 {
    let s = 1.0 - t;
    s * s * a.sy + 2.0 * s * t * a.cy + t * t * a.ey
}

fn draw_poly_quad(
    dl: kui_ui::DrawList&,
    x0: f32, y0: f32,
    x1: f32, y1: f32,
    x2: f32, y2: f32,
    x3: f32, y3: f32,
    fill_col: kgpui::Hsla,
    line_col: kgpui::Hsla
) {
    var pf = kui_ui::PathBuilder { .. };
    pf.move_to(kgpui::Point { x: x0, y: y0 });
    pf.line_to(kgpui::Point { x: x1, y: y1 });
    pf.line_to(kgpui::Point { x: x2, y: y2 });
    pf.line_to(kgpui::Point { x: x3, y: y3 });
    pf.close();
    pf.fill_into(dl, fill_col);

    var po = kui_ui::PathBuilder { .. };
    po.move_to(kgpui::Point { x: x0, y: y0 });
    po.line_to(kgpui::Point { x: x1, y: y1 });
    po.line_to(kgpui::Point { x: x2, y: y2 });
    po.line_to(kgpui::Point { x: x3, y: y3 });
    po.close();
    po.stroke_into(dl, 1.0, line_col, true);
}

fn draw_iso_platform(
    dl: kui_ui::DrawList&,
    n: Platform,
    sx: f32,
    sy: f32,
    p: kui::Paint
) {
    let fore = n.y + n.half * 0.5;
    let tx0 = n.x * sx;
    let ty0 = (n.y - n.half * 0.5) * sy;
    let tx1 = (n.x + n.half) * sx;
    let ty1 = n.y * sy;
    let tx2 = n.x * sx;
    let ty2 = fore * sy;
    let tx3 = (n.x - n.half) * sx;
    let ty3 = n.y * sy;

    let d_fore = (fore + n.depth) * sy;
    let d_side = (n.y + n.depth) * sy;
    let line = p.ink.opacity(0.20);

    // Left extruded wall.
    draw_poly_quad(dl, tx3, ty3, tx2, ty2, tx2, d_fore, tx3, d_side, p.tray, line);
    // Right extruded wall.
    draw_poly_quad(dl, tx2, ty2, tx1, ty1, tx1, d_side, tx2, d_fore, p.hover, line);
    // Top diamond deck.
    draw_poly_quad(dl, tx0, ty0, tx1, ty1, tx2, ty2, tx3, ty3, p.panel, line);
}

fn draw_dot(dl: kui_ui::DrawList&, cx: f32, cy: f32, r: f32, col: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(cx, cy, r, 14);
    pb.fill_into(dl, col);
}

fn append_str(buf: u8[..128]&, s: const u8[:]) {
    var i: i64 = 0;
    while i < s.len {
        buf.push(s[i]);
        i = i + 1;
    }
}

fn append_int(buf: u8[..128]&, raw_v: i64) {
    var v = raw_v;
    if v < 0 {
        buf.push('-');
        v = -v;
    }
    if v >= 1000 {
        buf.push('0' + ((v / 1000) % 10) as u8);
        buf.push('0' + ((v / 100) % 10) as u8);
        buf.push('0' + ((v / 10) % 10) as u8);
        buf.push('0' + (v % 10) as u8);
    } else if v >= 100 {
        buf.push('0' + ((v / 100) % 10) as u8);
        buf.push('0' + ((v / 10) % 10) as u8);
        buf.push('0' + (v % 10) as u8);
    } else if v >= 10 {
        buf.push('0' + ((v / 10) % 10) as u8);
        buf.push('0' + (v % 10) as u8);
    } else {
        buf.push('0' + (v % 10) as u8);
    }
}

fn step_short_label(ui: kui_ui::Ui&, i: i64, tld: const u8[:]) -> const u8[:] {
    if i == 0 { return kui::tr(ui, "Ask", "查询"); }
    if i == 1 { return kui::tr(ui, "Root", "根"); }
    if i == 2 {
        if ui.chinese { return "顶级域"; }
        return tld;
    }
    if i == 3 { return kui::tr(ui, "Nameserver", "权威"); }
    if i == 4 { return kui::tr(ui, "Answer", "应答"); }
    kui::tr(ui, "Cache", "缓存")
}

fn step_title(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    if i == 0 { return kui::tr(ui, "Ask the resolver", "向解析器查询"); }
    if i == 1 { return kui::tr(ui, "Root server", "根服务器"); }
    if i == 2 { return kui::tr(ui, "TLD server", "顶级域服务器"); }
    if i == 3 { return kui::tr(ui, "Authoritative nameserver", "权威域名服务器"); }
    if i == 4 { return kui::tr(ui, "Answer and connect", "应答并建立连接"); }
    kui::tr(ui, "Answered from cache", "从缓存应答")
}

fn node_label(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    if i == 0 { return kui::tr(ui, "Browser", "浏览器"); }
    if i == 1 { return kui::tr(ui, "Resolver", "解析器"); }
    if i == 2 { return kui::tr(ui, "Root server", "根服务器"); }
    if i == 3 { return kui::tr(ui, "TLD server", "顶级域服务器"); }
    kui::tr(ui, "Nameserver", "权威域名服务器")
}

fn node_detail(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    if i == 0 { return kui::tr(ui, "Needs an address before it can connect", "需要地址才能建立连接"); }
    if i == 1 { return kui::tr(ui, "Finds and caches the answer", "查询并缓存应答"); }
    if i == 2 { return kui::tr(ui, "Points to top-level domain servers", "指向顶级域服务器"); }
    if i == 3 { return kui::tr(ui, "Points to the authoritative nameserver", "指向权威域名服务器"); }
    kui::tr(ui, "Holds the address record", "保存地址记录")
}

fn resolver_cloudflare_mark(ui: kui_ui::Ui&) -> kui_ui::El {
    // Stylized orange cloud mark mirroring upstream Cloudflare resolver badge in extra_story/dns_resolution.rs.
    var dl = kui_ui::DrawList { .. };
    let orange = kui_ui::rgb(0xf38020);
    var c1 = kui_ui::PathBuilder { .. };
    c1.add_circle(6.2, 8.2, 3.6, 16);
    c1.fill_into(dl, orange);
    var c2 = kui_ui::PathBuilder { .. };
    c2.add_circle(9.8, 7.6, 3.2, 16);
    c2.fill_into(dl, orange);
    var base = kui_ui::PathBuilder { .. };
    base.add_rounded_rect(2.4, 7.8, 10.8, 4.2, 2.0, 2.0);
    base.fill_into(dl, orange);
    kui_ui::canvas_el(ui, 15.0, 14.0, dl.vertices)
}

fn render(dr: DnsResolution&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let accent = p.bright;
    let radius = 10.0;
    let root_id = kui_ui::eid_hash(dr.id_str);
    let now = kui_ui::now_secs();

    // Persistent playback clock + step seek state.
    var elapsed = dr.elapsed;
    var paused = dr.paused;
    var sel_node = dr.selected_node;
    {
        let st .= ui.state_of(root_id);
        if !st.initialized {
            st.initialized = true;
            st.float_val = dr.elapsed;
            st.clock.start_secs = now;
            st.bool_val = dr.paused;
            st.int_val = -1;
        } else {
            paused = st.bool_val;
            sel_node = st.int_val;
            let dt = now - st.clock.start_secs;
            st.clock.start_secs = now;
            if !paused && dt > 0.0 {
                let capped = if dt > 0.12 { 0.12 } else { dt };
                let slow: f64 = if sel_node >= 0 { 0.55 } else { 1.0 };
                var next_e = st.float_val + capped * dr.options.speed * slow;
                while next_e >= MARK_6 { next_e = next_e - MARK_6; }
                st.float_val = next_e as f32;
            }
            elapsed = st.float_val;
        }
    }
    dr.elapsed = elapsed;
    dr.paused = paused;
    dr.selected_node = sel_node;

    let frame = snap_at(elapsed);
    let stage = frame.stage;
    let alpha = snap_alpha(frame);

    // Determine active packet (route_idx, eased progress, reverse, answer_phase).
    var pkt_active = false;
    var pkt_route: i64 = 0;
    var pkt_prog: f32 = 0.0;
    var pkt_rev = false;
    let pkt_ans = stage >= 4;
    if stage == 0 {
        pkt_active = true;
        pkt_route = 0;
        let raw_f = snap_frac(frame, 0.0, MARK_1 - 0.16);
        pkt_prog = (1.0 - cos(PI_F32 * raw_f)) * 0.5;
    } else if stage >= 1 && stage <= 3 {
        pkt_active = true;
        pkt_route = stage;
        let tt = snap_frac(frame, mark_at(stage), mark_at(stage + 1) - 0.15);
        let tri = 1.0 - abs(2.0 * tt - 1.0);
        pkt_rev = tt >= 0.5;
        pkt_prog = (1.0 - cos(PI_F32 * tri)) * 0.5;
    } else if stage == 4 {
        pkt_active = true;
        pkt_route = 0;
        let raw_f = 1.0 - snap_frac(frame, ANSWER_T + 0.14, CONNECTED_T);
        pkt_rev = true;
        pkt_prog = (1.0 - cos(PI_F32 * raw_f)) * 0.5;
    } else if frame.time >= MARK_5 + 0.14 && frame.time < CACHED_T {
        pkt_active = true;
        pkt_route = 0;
        let tt = snap_frac(frame, MARK_5 + 0.14, CACHED_T);
        let tri = 1.0 - abs(2.0 * tt - 1.0);
        pkt_rev = tt >= 0.5;
        pkt_prog = (1.0 - cos(PI_F32 * tri)) * 0.5;
    }

    // Responsive stage geometry scaled from upstream (1000 x 612) to (720 x 408) — fits 800x500 cleanly!
    let stage_w: f32 = 720.0;
    let stage_h: f32 = 408.0;
    let sx = stage_w / 1000.0;
    let sy = stage_h / 612.0;

    var dl = kui_ui::DrawList { .. };

    // 1. Dashed floor shadows connecting platforms.
    var ri: i64 = 0;
    while ri < 4 {
        let na = wide_platform(if ri == 0 { 0 } else { 1 });
        let nz = wide_platform(if ri == 0 { 1 } else { ri + 1 });
        var j: i64 = 0;
        while j < 24 {
            let t0 = j / 24.0;
            let t1 = (j + 1) / 24.0;
            let fx0 = (na.x + (nz.x - na.x) * t0) * sx;
            let fy0 = (na.y + na.depth + (nz.y + nz.depth - na.y - na.depth) * t0) * sy;
            let fx1 = (na.x + (nz.x - na.x) * t1) * sx;
            let fy1 = (na.y + na.depth + (nz.y + nz.depth - na.y - na.depth) * t1) * sy;
            var g = kui_ui::PathBuilder { .. };
            g.move_to(kgpui::Point { x: fx0, y: fy0 });
            g.line_to(kgpui::Point { x: fx1, y: fy1 });
            g.stroke_into(dl, 1.0, p.ink.opacity(0.07), false);
            j = j + 2;
        }
        ri = ri + 1;
    }

    // 2. Isometric 3D platforms in painter's back-to-front order [2, 3, 0, 1, 4].
    var ord: i64 = 0;
    while ord < 5 {
        let ni: i64 = if ord == 0 { 2 } else if ord == 1 { 3 } else if ord == 2 { 0 } else if ord == 3 { 1 } else { 4 };
        let n = wide_platform(ni);
        draw_iso_platform(dl, n, sx, sy, p);

        if ni == 1 {
            // Double-stacked Resolver cache deck + elliptical TTL ring.
            let upper = Platform { x: n.x, y: n.y - 12.0, half: n.half * 0.58, depth: 12.0, label_y: n.label_y };
            draw_iso_platform(dl, upper, sx, sy, p);
            let rcx = n.x * sx;
            let rcy = (n.y - 12.0) * sy;
            let rx_r = 30.0 * sx;
            let ry_r = 15.0 * sy;

            // Background full ellipse ring.
            var ring_bg = kui_ui::PathBuilder { .. };
            var k: i64 = 0;
            while k <= 32 {
                let ang = TAU_F32 * k / 32.0 - TAU_F32 * 0.25;
                let px_pt = rcx + cos(ang) * rx_r;
                let py_pt = rcy + sin(ang) * ry_r;
                if k == 0 { ring_bg.move_to(kgpui::Point { x: px_pt, y: py_pt }); }
                else { ring_bg.line_to(kgpui::Point { x: px_pt, y: py_pt }); }
                k = k + 1;
            }
            ring_bg.stroke_into(dl, 1.3, p.ink.opacity(0.11), true);

            // Active TTL countdown arc.
            if frame.time >= ANSWER_T {
                let ttl_f = snap_ttl(frame);
                if ttl_f > 0.01 {
                    var ring_fg = kui_ui::PathBuilder { .. };
                    let segs = max(2, floor(ttl_f * 32.0 + 0.5) as i64);
                    var m: i64 = 0;
                    while m <= segs {
                        let ang = TAU_F32 * ttl_f * m / segs - TAU_F32 * 0.25;
                        let px_pt = rcx + cos(ang) * rx_r;
                        let py_pt = rcy + sin(ang) * ry_r;
                        if m == 0 { ring_fg.move_to(kgpui::Point { x: px_pt, y: py_pt }); }
                        else { ring_fg.line_to(kgpui::Point { x: px_pt, y: py_pt }); }
                        m = m + 1;
                    }
                    ring_fg.stroke_into(dl, 1.8, accent.opacity(alpha), true);
                }
            }
        } else if ni == 0 {
            // Browser content lines drawn across top deck.
            let line_cnt: i64 = if frame.time >= CONNECTED_T { 5 } else { 3 };
            let line_op: f32 = if frame.time >= CONNECTED_T { 0.16 } else { 0.09 };
            var j: i64 = 0;
            while j < line_cnt {
                let shift = j * n.half * 0.14;
                var ln = kui_ui::PathBuilder { .. };
                ln.move_to(kgpui::Point { x: (n.x - n.half * 0.13 - shift) * sx, y: (n.y - n.half * 0.33 + shift * 0.5) * sy });
                ln.line_to(kgpui::Point { x: (n.x + n.half * 0.64 - shift) * sx, y: (n.y + n.half * 0.055 + shift * 0.5) * sy });
                ln.stroke_into(dl, 1.1, p.ink.opacity(line_op), true);
                j = j + 1;
            }
        } else {
            // Server chassis LED indicator dot on right wall.
            draw_dot(dl, (n.x + n.half * 0.8) * sx, (n.y + n.depth * 0.58) * sy, 1.6, p.ink.opacity(0.24));
        }
        ord = ord + 1;
    }

    // 3. Elevated quadratic Bezier arcs + terminal port dots.
    var ai: i64 = 0;
    while ai < 4 {
        let a = wide_arc(ai);
        var pb = kui_ui::PathBuilder { .. };
        pb.move_to(kgpui::Point { x: a.sx * sx, y: a.sy * sy });
        pb.quad_to(
            kgpui::Point { x: a.cx * sx, y: a.cy * sy },
            kgpui::Point { x: a.ex * sx, y: a.ey * sy }
        );
        let arc_col = if stage > ai {
            accent.opacity(0.36 * alpha)
        } else if stage == ai && pkt_active {
            accent.opacity(0.55)
        } else {
            p.ink.opacity(0.20)
        };
        pb.stroke_into(dl, 1.35, arc_col, true);

        let port_x = if ai == 0 { a.sx * sx } else { a.ex * sx };
        let port_y = if ai == 0 { a.sy * sy } else { a.ey * sy };
        draw_dot(dl, port_x, port_y, 2.5, p.ink.opacity(0.30));
        draw_dot(dl, port_x, port_y, 1.2, p.panel);
        ai = ai + 1;
    }

    // 4. Traveling glowing packet with 5-dot comet trail & floor shadow.
    var pkt_x: f32 = 0.0;
    var pkt_y: f32 = 0.0;
    if pkt_active {
        let a = wide_arc(pkt_route);
        let raw_x = arc_point_x(a, pkt_prog);
        let raw_y = arc_point_y(a, pkt_prog);
        pkt_x = raw_x * sx;
        pkt_y = raw_y * sy;
        let floor_y = a.sy + (a.ey - a.sy) * pkt_prog + 25.0;
        let sh_r = max(1.4, min(3.8, 3.8 - abs(floor_y - raw_y) * 0.02));
        draw_dot(dl, pkt_x, floor_y * sy, sh_r, p.ink.opacity(0.14));

        var ti: i64 = 5;
        while ti >= 1 {
            let dir: f32 = if pkt_rev { 1.0 } else { -1.0 };
            let tp = clamp01(pkt_prog + ti * 0.011 * dir);
            let tx = arc_point_x(a, tp) * sx;
            let ty = arc_point_y(a, tp) * sy;
            draw_dot(dl, tx, ty, 2.3, accent.opacity((6 - ti) * 0.11));
            ti = ti - 1;
        }
        draw_dot(dl, pkt_x, pkt_y, 5.5, accent.opacity(0.22));
        draw_dot(dl, pkt_x, pkt_y, 3.5, accent);
    }

    var scene = kui_ui::div(ui)
        .relative().w(stage_w).h(stage_h).flex_none()
        .child(
            kui_ui::div(ui).absolute().left(0.0).top(0.0)
                .child(kui_ui::canvas_el(ui, stage_w, stage_h, dl.vertices))
        );

    // Pre-format dynamic node status strings.
    var s0_buf: u8[..128] = [];
    if frame.time >= CACHED_T {
        append_str(s0_buf, kui::tr(ui, "Connected in ", "连接耗时 "));
        append_int(s0_buf, dr.options.cached_ms);
        append_str(s0_buf, " ms");
    } else if frame.time >= CONNECTED_T {
        append_str(s0_buf, kui::tr(ui, "Connected in ", "连接耗时 "));
        append_int(s0_buf, dr.options.lookup_ms);
        append_str(s0_buf, " ms");
    } else {
        let ms = floor(dr.options.lookup_ms * snap_frac(frame, 0.36, 9.6) + 0.5) as i64;
        append_str(s0_buf, kui::tr(ui, "Resolving ", "解析中 "));
        append_int(s0_buf, ms);
        append_str(s0_buf, " ms");
    }

    var s1_buf: u8[..128] = [];
    if frame.time >= EXPIRE_T { append_str(s1_buf, kui::tr(ui, "Expired", "已过期")); }
    else if frame.time >= HIT_T { append_str(s1_buf, kui::tr(ui, "Cache hit", "命中缓存")); }
    else if frame.time >= ANSWER_T { append_str(s1_buf, kui::tr(ui, "Answer cached", "应答已缓存")); }
    else if frame.time >= MARK_3 { append_str(s1_buf, kui::tr(ui, "Asking nameserver", "查询权威服务器")); }
    else if frame.time >= MARK_2 {
        append_str(s1_buf, kui::tr(ui, "Asking ", "查询 "));
        append_str(s1_buf, dr.options.tld);
    }
    else if frame.time >= MARK_1 + 0.06 { append_str(s1_buf, kui::tr(ui, "Asking root", "查询根服务器")); }
    else if frame.time >= 1.7 { append_str(s1_buf, kui::tr(ui, "Not cached", "尚未缓存")); }
    else { append_str(s1_buf, kui::tr(ui, "Waiting", "等待")); }

    var s2_buf: u8[..128] = [];
    if stage >= 2 {
        append_str(s2_buf, kui::tr(ui, "Try ", "转向 "));
        append_str(s2_buf, dr.options.tld);
    } else {
        append_str(s2_buf, kui::tr(ui, "Looking up", "查询中"));
    }

    var ns_meta_buf: u8[..128] = [];
    append_str(ns_meta_buf, "ns1.");
    append_str(ns_meta_buf, dr.options.base);

    var tld_meta_buf: u8[..128] = [];
    append_str(tld_meta_buf, dr.options.tld);
    append_str(tld_meta_buf, " registry");

    var s3_buf: u8[..128] = [];
    if stage >= 3 {
        append_str(s3_buf, kui::tr(ui, "Try ", "转向 "));
        append_str(s3_buf, ns_meta_buf);
    } else {
        append_str(s3_buf, kui::tr(ui, "Looking up", "查询中"));
    }

    var s4_buf: u8[..128] = [];
    if stage >= 4 {
        append_str(s4_buf, dr.options.address);
    } else {
        append_str(s4_buf, kui::tr(ui, "Looking up", "查询中"));
    }

    // 5. Render the 5 interactive node readouts & Resolver cache card.
    var clicked_node: i64 = -1;
    let label_w: f32 = 196.0;
    var ni: i64 = 0;
    while ni < 5 {
        let n = wide_platform(ni);
        let nid = kui_ui::eid_index(kui_ui::eid_child(root_id, "node"), ni);
        if ui.was_clicked(nid) { clicked_node = ni; }
        let is_sel = sel_node == ni;
        let show_status = ni < 2 || stage >= ni - 1;
        let ready = if ni == 0 {
            frame.time >= CONNECTED_T
        } else if ni == 1 {
            frame.time >= ANSWER_T && !frame.expired
        } else if ni == 4 {
            stage >= 4
        } else {
            false
        };

        let meta_txt: const u8[:] = if ni == 0 {
            dr.options.domain
        } else if ni == 1 {
            "1.1.1.1"
        } else if ni == 2 {
            "a.root-servers.net"
        } else if ni == 3 {
            tld_meta_buf
        } else {
            ns_meta_buf
        };

        let stat_txt: const u8[:] = if ni == 0 {
            s0_buf
        } else if ni == 1 {
            s1_buf
        } else if ni == 2 {
            s2_buf
        } else if ni == 3 {
            s3_buf
        } else {
            s4_buf
        };

        var title_row = kui_ui::div(ui).flex().items_center().justify_center().gap(4.0);
        if ni == 1 {
            title_row = title_row.child(resolver_cloudflare_mark(ui));
        }
        title_row = title_row.child(
            kui_ui::div(ui)
                .text_size(13.0).line_height(17.0).font_medium()
                .text_color(if is_sel { accent } else { p.ink })
                .whitespace_nowrap()
                .text(node_label(ui, ni))
        );

        let lx = max(0.0, min(n.x * sx - label_w * 0.5, stage_w - label_w));
        let ly = n.label_y * sy;

        var col = kui_ui::div(ui)
            .id_u64(nid).role(kgpui::Role.Button).cursor_pointer()
            .absolute().left(lx).top(ly).w(label_w)
            .flex().flex_col().items_center().gap(2.0)
            .child(title_row)
            .child(
                kui_ui::div(ui)
                    .text_size(11.0).line_height(14.0).font_mono()
                    .text_color(p.secondary).whitespace_nowrap()
                    .text(meta_txt)
            );

        if show_status {
            col = col.child(
                kui_ui::div(ui)
                    .flex().items_center().gap(4.0)
                    .px_pad(6.0).h(18.0)
                    .rounded(6.0).border_1()
                    .border_color(if ready { p.success.opacity(0.45) } else { p.line })
                    .bg(p.panel)
                    .child(kui_ui::div(ui).w(4.5).h(4.5).flex_none().rounded(999.0).bg(if ready { p.success } else { p.faint.opacity(0.65) }))
                    .child(
                        kui_ui::div(ui)
                            .text_size(10.5).line_height(14.0)
                            .text_color(if ready { p.ink } else { p.secondary })
                            .whitespace_nowrap()
                            .text(stat_txt)
                    )
            );
        }

        // Resolver cache entry card when answer is cached (stage >= 4).
        if ni == 1 && frame.time >= ANSWER_T {
            var ttl_buf: u8[..128] = [];
            if frame.expired {
                append_str(ttl_buf, kui::tr(ui, "Expired", "已过期"));
            } else {
                append_str(ttl_buf, "TTL ");
                let rem_s = floor(dr.options.ttl * snap_ttl(frame) + 0.99) as i64;
                append_int(ttl_buf, rem_s);
                append_str(ttl_buf, " s");
            }
            var a_rec_buf: u8[..128] = [];
            append_str(a_rec_buf, "A ");
            append_str(a_rec_buf, dr.options.address);

            col = col.child(
                kui_ui::div(ui)
                    .mt(5.0).w(178.0).px_pad(8.0).py_pad(5.0)
                    .rounded(8.0).border_1().border_color(p.line.opacity(alpha))
                    .bg(p.panel)
                    .flex().flex_col().gap(2.0)
                    .child(
                        kui_ui::div(ui)
                            .text_size(10.5).line_height(13.0)
                            .text_color(p.secondary.opacity(alpha)).truncate()
                            .text(dr.options.domain)
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full().flex().items_center().justify_between().gap(4.0)
                            .child(
                                kui_ui::div(ui)
                                    .text_size(10.5).font_mono().font_medium()
                                    .text_color(p.ink.opacity(alpha)).whitespace_nowrap()
                                    .text(a_rec_buf)
                            )
                            .child(
                                kui_ui::div(ui)
                                    .text_size(10.5).font_mono()
                                    .text_color(if frame.expired { p.danger } else { p.secondary.opacity(alpha) })
                                    .whitespace_nowrap()
                                    .text(ttl_buf)
                            )
                    )
            );
        }

        if is_sel {
            col = col.child(
                kui_ui::div(ui)
                    .mt(2.0).px_pad(6.0).py_pad(2.0)
                    .rounded(5.0).bg(kui_ui::mix_color(p.panel, accent, 0.10))
                    .text_size(10.0).text_color(p.secondary).text_center()
                    .text(node_detail(ui, ni))
            );
        }

        scene = scene.child(col);
        ni = ni + 1;
    }

    // 6. Floating DNS record packet tag (A? app.acme.dev / NS .dev / NS ns1.acme.dev / A 203.0.113.24).
    if pkt_active {
        var rec_buf: u8[..128] = [];
        if pkt_ans && pkt_rev {
            append_str(rec_buf, "A ");
            append_str(rec_buf, dr.options.address);
        } else if pkt_rev && pkt_route == 1 {
            append_str(rec_buf, "NS ");
            append_str(rec_buf, dr.options.tld);
        } else if pkt_rev && pkt_route == 2 {
            append_str(rec_buf, "NS ");
            append_str(rec_buf, ns_meta_buf);
        } else if pkt_rev && pkt_route == 3 {
            append_str(rec_buf, "A ");
            append_str(rec_buf, dr.options.address);
        } else {
            append_str(rec_buf, "A? ");
            append_str(rec_buf, dr.options.domain);
        }
        let chip_w: f32 = 128.0;
        let chip_l = max(4.0, min(pkt_x - chip_w * 0.5, stage_w - chip_w - 4.0));
        let chip_t = max(4.0, min(pkt_y - 28.0, stage_h - 24.0));
        scene = scene.child(
            kui_ui::div(ui)
                .absolute().left(chip_l).top(chip_t)
                .w(chip_w).h(21.0).px_pad(6.0)
                .flex().items_center().justify_center()
                .rounded(7.0).border_1().border_color(accent.opacity(0.45))
                .bg(p.panel)
                .text_size(10.5).font_mono().text_color(p.ink)
                .child(kui_ui::div(ui).truncate().text(rec_buf))
        );
    }

    // 7. Interactive 6-step scrubber + Play/Pause button.
    let play_id = kui_ui::eid_child(root_id, "playback");
    let play_clicked = ui.was_clicked(play_id);
    var seek_stage: i64 = -1;

    var scrubber = kui_ui::div(ui)
        .w(640.0).flex_none().px_pad(4.0)
        .flex().items_center().gap(6.0)
        .child(
            kui_ui::div(ui)
                .id_u64(play_id).role(kgpui::Role.Button).cursor_pointer()
                .w(36.0).h(36.0).flex_none()
                .flex().items_center().justify_center()
                .rounded(radius).border_1().border_color(p.line).bg(p.panel)
                .child(kui::glyph_icon(
                    ui,
                    if paused { kui::Glyph.Play } else { kui::Glyph.Pause },
                    14.0,
                    p.secondary
                ))
        );

    var si: i64 = 0;
    while si < 6 {
        let sid = kui_ui::eid_index(kui_ui::eid_child(root_id, "step"), si);
        if ui.was_clicked(sid) { seek_stage = si; }
        let prog = snap_frac(frame, mark_at(si), mark_at(si + 1));
        let is_cur = si == stage;
        scrubber = scrubber.child(
            kui_ui::div(ui)
                .id_u64(sid).role(kgpui::Role.Button).cursor_pointer()
                .flex_1().min_w(0.0).h(36.0).px_pad(4.0)
                .flex().flex_col().items_center().justify_center().gap(4.0)
                .rounded(8.0)
                .bg(if is_cur { kui_ui::mix_color(p.panel, accent, 0.08) } else { p.panel.opacity(0.0) })
                .child(
                    kui_ui::div(ui)
                        .w_full().h(3.0).rounded(999.0).bg(p.line).overflow_hidden()
                        .child(kui_ui::div(ui).h_full().w_pct(prog).rounded(999.0).bg(accent))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full().min_w(0.0).truncate().text_center()
                        .text_size(11.0).whitespace_nowrap()
                        .font_weight(if is_cur { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(if is_cur { p.ink } else { p.secondary })
                        .text(step_short_label(ui, si, dr.options.tld))
                )
        );
        si = si + 1;
    }

    // Apply interactions cleanly after rendering.
    {
        let st .= ui.state_of(root_id);
        if play_clicked {
            st.bool_val = !st.bool_val;
            st.clock.start_secs = now;
        }
        if seek_stage >= 0 {
            st.float_val = mark_at(seek_stage) + 0.05;
            st.clock.start_secs = now;
        }
        if clicked_node >= 0 {
            if st.int_val == clicked_node { st.int_val = -1; }
            else { st.int_val = clicked_node; }
        }
    }

    // 8. Bilingual stage explanation caption matching upstream verbatim.
    var cap_buf: u8[..128] = [];
    if ui.chinese {
        if stage == 0 {
            append_str(cap_buf, "浏览器向解析器查询 ");
            append_str(cap_buf, dr.options.domain);
            append_str(cap_buf, "。缓存中还没有这条记录。");
        } else if stage == 1 {
            append_str(cap_buf, "根服务器不知道地址，它会指向 ");
            append_str(cap_buf, dr.options.tld);
            append_str(cap_buf, " 的服务器。");
        } else if stage == 2 {
            append_str(cap_buf, dr.options.tld);
            append_str(cap_buf, " 服务器指向 ");
            append_str(cap_buf, dr.options.base);
            append_str(cap_buf, " 的权威域名服务器 ");
            append_str(cap_buf, ns_meta_buf);
            append_str(cap_buf, "。");
        } else if stage == 3 {
            append_str(cap_buf, ns_meta_buf);
            append_str(cap_buf, " 返回地址 ");
            append_str(cap_buf, dr.options.address);
            append_str(cap_buf, "。");
        } else if stage == 4 {
            append_str(cap_buf, "解析器将应答缓存 ");
            append_int(cap_buf, dr.options.ttl);
            append_str(cap_buf, " 秒，浏览器在 ");
            append_int(cap_buf, dr.options.lookup_ms);
            append_str(cap_buf, " ms 内建立连接。");
        } else {
            append_str(cap_buf, "TTL 到期之前，下次查询直接从缓存应答，耗时 ");
            append_int(cap_buf, dr.options.cached_ms);
            append_str(cap_buf, " ms。");
        }
    } else {
        if stage == 0 {
            append_str(cap_buf, "Your browser asks the resolver for ");
            append_str(cap_buf, dr.options.domain);
            append_str(cap_buf, ". It is not in the cache yet.");
        } else if stage == 1 {
            append_str(cap_buf, "The root server points the resolver to the ");
            append_str(cap_buf, dr.options.tld);
            append_str(cap_buf, " servers.");
        } else if stage == 2 {
            append_str(cap_buf, "The ");
            append_str(cap_buf, dr.options.tld);
            append_str(cap_buf, " server points to ");
            append_str(cap_buf, ns_meta_buf);
            append_str(cap_buf, ", the nameserver for ");
            append_str(cap_buf, dr.options.base);
            append_str(cap_buf, ".");
        } else if stage == 3 {
            append_str(cap_buf, ns_meta_buf);
            append_str(cap_buf, " answers with the address ");
            append_str(cap_buf, dr.options.address);
            append_str(cap_buf, ".");
        } else if stage == 4 {
            append_str(cap_buf, "The resolver caches the answer for ");
            append_int(cap_buf, dr.options.ttl);
            append_str(cap_buf, " s and the browser connects in ");
            append_int(cap_buf, dr.options.lookup_ms);
            append_str(cap_buf, " ms.");
        } else {
            append_str(cap_buf, "The next lookup comes straight from the cache in ");
            append_int(cap_buf, dr.options.cached_ms);
            append_str(cap_buf, " ms, until the TTL runs out.");
        }
    }

    var root = kui_ui::div(ui)
        .id_u64(root_id).role(kgpui::Role.Image)
        .w(stage_w).flex_none()
        .flex().flex_col().items_center().gap(10.0)
        .child(scene);

    if dr.options.controls {
        root = root.child(scrubber);
    }
    if dr.options.caption {
        root = root.child(
            kui_ui::div(ui)
                .w_full().px_pad(8.0)
                .flex().flex_col().items_center().gap(3.0)
                .child(
                    kui_ui::div(ui)
                        .text_size(13.0).font_medium().text_color(p.ink)
                        .text(step_title(ui, stage))
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(12.5).line_height(17.0).text_color(p.secondary).text_center()
                        .text(cap_buf)
                )
        );
    }
    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var dr = new("dns_resolution_demo");
    kui_ui::div(ui)
        .w_full().py_pad(10.0).px_pad(12.0)
        .flex().items_center().justify_center()
        .child(render(dr, ui))
}
