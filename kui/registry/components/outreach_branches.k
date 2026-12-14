// OutreachBranches — Branching channel curves fanning out to Gmail, Slack, and Notion tiles with traveling light comets.
// Source-to-source pure-K translation of upstream `registry/src/components/outreach_branches.rs`.

namespace kui_outreach_branches;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

// ── Upstream Channel Specs & Comet Math ──────────────────────────────────────

struct TileSpec {
    x: f32,
    y: f32,
    side: f32,
    rx: f32,
    id_str: const u8[:],
    name: const u8[:],
    accent_hex: u32,
}

fn tile_spec(b: i64) -> TileSpec {
    if b == 0 {
        return TileSpec { x: 44.0, y: 130.0, side: 56.0, rx: 12.0, id_str: "gmail", name: "Gmail", accent_hex: 0xff8a96 };
    }
    if b == 1 {
        return TileSpec { x: 128.0, y: 120.0, side: 64.0, rx: 14.0, id_str: "slack", name: "Slack", accent_hex: 0xc8a8e5 };
    }
    TileSpec { x: 220.0, y: 130.0, side: 56.0, rx: 12.0, id_str: "notion", name: "Notion", accent_hex: 0x8e9dff }
}

// Evaluate `cubic-bezier(0.7, 0.0, 0.3, 1.0)` matching upstream pulse easing.
fn pulse_bezier(t_in: f32) -> f32 {
    let t = max(0.0, min(1.0, t_in));
    if t <= 0.0 || t >= 1.0 { return t; }
    var u = t;
    for _ in 0..7 {
        let inv = 1.0 - u;
        let x = 3.0 * inv * inv * u * 0.7 + 3.0 * inv * u * u * 0.3 + u * u * u;
        let dx = 3.0 * inv * inv * 0.7 + 6.0 * inv * u * (0.3 - 0.7) + 3.0 * u * u * 0.7;
        if abs(dx) < 1e-5 { break; }
        u = max(0.0, min(1.0, u - (x - t) / dx));
    }
    let inv = 1.0 - u;
    3.0 * inv * u * u + u * u * u
}

// Sample the horizontal 4-stop pulse gradient (`x` in `40..280`).
fn pulse_gradient_color(art_x: f32) -> kgpui::Hsla {
    let u = max(0.0, min(1.0, (art_x - 40.0) / 240.0));
    let c0 = kui_ui::rgb(0xff8a96);
    let c1 = kui_ui::rgb(0xffa77f);
    let c2 = kui_ui::rgb(0xb98ee5);
    let c3 = kui_ui::rgb(0x8e9dff);
    if u < 0.33 { return kui::pro_mix_color(c0, c1, u / 0.33); }
    if u < 0.66 { return kui::pro_mix_color(c1, c2, (u - 0.33) / 0.33); }
    kui::pro_mix_color(c2, c3, (u - 0.66) / 0.34)
}

fn center_edge_color(u_in: f32, dark: bool) -> kgpui::Hsla {
    let gray = if dark { kui_ui::rgb(0x3a3a3f) } else { kui_ui::rgb(0xe4e7ec) };
    let s1 = kui_ui::rgb(0xffb5bc);
    let s2 = kui_ui::rgb(0xffc5ab);
    let s3 = kui_ui::rgb(0xd5bbef);
    let s4 = kui_ui::rgb(0xb5c0ff);
    let u = max(0.0, min(1.0, u_in));
    if u < 0.18 { return kui::pro_mix_color(gray, s1, u / 0.18); }
    if u < 0.40 { return kui::pro_mix_color(s1, s2, (u - 0.18) / 0.22); }
    if u < 0.60 { return kui::pro_mix_color(s2, s3, (u - 0.40) / 0.20); }
    if u < 0.82 { return kui::pro_mix_color(s3, s4, (u - 0.60) / 0.22); }
    kui::pro_mix_color(s4, gray, (u - 0.82) / 0.18)
}

fn eval_branch_pt(branch: i64, t: f32) -> f32, f32 {
    let x0: f32 = 160.0;
    let y0: f32 = 52.0;
    if branch == 1 {
        return x0, y0 + (120.0 - y0) * t;
    }
    let tx: f32 = if branch == 0 { 72.0 } else { 248.0 };
    let ty: f32 = 130.0;
    let inv = 1.0 - t;
    let bx = inv * inv * inv * x0 + 3.0 * inv * inv * t * 160.0 + 3.0 * inv * t * t * tx + t * t * t * tx;
    let by = inv * inv * inv * y0 + 3.0 * inv * inv * t * 86.0 + 3.0 * inv * t * t * 86.0 + t * t * t * ty;
    return bx, by;
}

// Fill half of a destination tile's rounded-rectangle perimeter from top-center to bottom-center.
fn fill_tile_half_pts(tile: TileSpec, left_half: bool, xs: f32[..48]&, ys: f32[..48]&) {
    xs.resize(0);
    ys.resize(0);
    let cx_mid = tile.x + tile.side * 0.5;
    let r = tile.rx;
    let pi_f = PI as f32;
    let hpi = pi_f * 0.5;
    xs.push(cx_mid);
    ys.push(tile.y);
    if left_half {
        for i in 1..7 {
            let u: f32 = i / 6.0;
            xs.push(cx_mid + (tile.x + r - cx_mid) * u);
            ys.push(tile.y);
        }
        for i in 1..9 {
            let a = -hpi - (i / 8.0) * hpi;
            xs.push(tile.x + r + r * cos(a));
            ys.push(tile.y + r + r * sin(a));
        }
        for i in 1..11 {
            let u: f32 = i / 10.0;
            xs.push(tile.x);
            ys.push(tile.y + r + (tile.side - 2.0 * r) * u);
        }
        for i in 1..9 {
            let a = pi_f - (i / 8.0) * hpi;
            xs.push(tile.x + r + r * cos(a));
            ys.push(tile.y + tile.side - r + r * sin(a));
        }
        for i in 1..7 {
            let u: f32 = i / 6.0;
            xs.push(tile.x + r + (cx_mid - (tile.x + r)) * u);
            ys.push(tile.y + tile.side);
        }
    } else {
        let rx_e = tile.x + tile.side;
        for i in 1..7 {
            let u: f32 = i / 6.0;
            xs.push(cx_mid + (rx_e - r - cx_mid) * u);
            ys.push(tile.y);
        }
        for i in 1..9 {
            let a = -hpi + (i / 8.0) * hpi;
            xs.push(rx_e - r + r * cos(a));
            ys.push(tile.y + r + r * sin(a));
        }
        for i in 1..11 {
            let u: f32 = i / 10.0;
            xs.push(rx_e);
            ys.push(tile.y + r + (tile.side - 2.0 * r) * u);
        }
        for i in 1..9 {
            let a = (i / 8.0) * hpi;
            xs.push(rx_e - r + r * cos(a));
            ys.push(tile.y + tile.side - r + r * sin(a));
        }
        for i in 1..7 {
            let u: f32 = i / 6.0;
            xs.push(rx_e - r + (cx_mid - (rx_e - r)) * u);
            ys.push(tile.y + tile.side);
        }
    }
}

// Paint a 4-layer tapered comet pulse along polyline `(xs, ys)` matching upstream `strokeDasharray` stack.
fn paint_comet_along(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    xs: const f32[:],
    ys: const f32[:],
    progress: f32,
    max_opacity: f32,
    stroke_w: f32,
    s: f32,
) {
    let n = xs.len;
    if n < 2 || max_opacity <= 0.004 { return; }
    var cum: f32[..64] = [];
    var total: f32 = 0.0;
    cum.push(0.0);
    for i in 1..n {
        let dx = xs[i] - xs[i - 1];
        let dy = ys[i] - ys[i - 1];
        total += sqrt(dx * dx + dy * dy);
        cum.push(total);
    }
    if total < 0.001 { return; }

    let head_pct = -18.0 + max(0.0, min(1.0, progress)) * 136.0;
    let dash_pcts: f32[4] = [36.0, 25.0, 15.0, 7.0];
    let rel_alphas: f32[4] = [0.18, 0.38, 0.70, 1.0];

    for li in 0..4 {
        let half = dash_pcts[li] * 0.5;
        let s0 = max(0.0, min(total, (head_pct - half) / 100.0 * total));
        let s1 = max(0.0, min(total, (head_pct + half) / 100.0 * total));
        if s1 - s0 <= 0.25 { continue; }
        let mid_s = (s0 + s1) * 0.5;
        var sample_x = xs[0];
        pb.reset();
        var started = false;
        for i in 0..(n - 1) {
            let a_s = cum[i];
            let b_s = cum[i + 1];
            if a_s <= mid_s && mid_s <= b_s {
                let u = max(0.0, min(1.0, (mid_s - a_s) / max(1e-5, b_s - a_s)));
                sample_x = xs[i] + (xs[i + 1] - xs[i]) * u;
            }
            if b_s <= s0 || a_s >= s1 { continue; }
            let seg_len = max(1e-5, b_s - a_s);
            let u0 = max(0.0, min(1.0, (s0 - a_s) / seg_len));
            let u1 = max(0.0, min(1.0, (s1 - a_s) / seg_len));
            let p0 = kui_ui::point((xs[i] + (xs[i + 1] - xs[i]) * u0) * s, (ys[i] + (ys[i + 1] - ys[i]) * u0) * s);
            let p1 = kui_ui::point((xs[i] + (xs[i + 1] - xs[i]) * u1) * s, (ys[i] + (ys[i + 1] - ys[i]) * u1) * s);
            if !started { pb.move_to(p0); started = true; }
            pb.line_to(p1);
        }
        if started {
            let col = pulse_gradient_color(sample_x).with_alpha(min(1.0, rel_alphas[li] * max_opacity));
            pb.stroke_into(dl, stroke_w, col);
        }
    }
}

// Evaluate `(has_line, line_prog, has_wrap, wrap_prog, land_glow)` for one branch at `cycle_t`.
fn branch_phase_state(cycle_t: f32) -> bool, f32, bool, f32, f32 {
    let t = cycle_t - floor(cycle_t);
    var has_line = false;
    var lp: f32 = 0.0;
    if t <= 0.40 {
        has_line = true;
        lp = pulse_bezier(t / 0.40);
    }
    var has_wrap = false;
    var wp: f32 = 0.0;
    if t >= 0.233 && t <= 0.618 {
        has_wrap = true;
        wp = pulse_bezier((t - 0.233) / (0.618 - 0.233));
    }
    var glow: f32 = 0.0;
    if t >= 0.20 && t <= 0.72 {
        let u = (t - 0.20) / 0.52;
        glow = max(0.0, min(1.0, sin(u * (PI as f32))));
    }
    return has_line, lp, has_wrap, wp, glow;
}

fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}

// ── State ────────────────────────────────────────────────────────────────────

struct OutreachBranches {
    id_str: const u8[:],
    playing: bool = true,
    focused_branch: i64 = -1,
    hovered_branch: i64 = -1,
    source_hovered: bool = false,
    branch_illum: kui_ui::Slide[3] = [kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0)],
    tile_press: kui_ui::Slide[3] = [kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0)],
    apex_illum: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    apex_press: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    burst_at: f64[3] = [-10.0, -10.0, -10.0],
    started_at: f64 = 0.0,
    inited: bool = false,
}

var g_outreach: OutreachBranches = OutreachBranches { id_str: "outreach-branches" };

fn ensure_init(st: OutreachBranches&, now: f64) {
    if !st.inited {
        st.started_at = now;
        st.inited = true;
    }
}

fn render(st: OutreachBranches&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = ui.dark_mode;
    let reduced = ui.reduced_motion;
    let now = kui_ui::now_secs();
    ensure_init(st, now);

    let base = kui_ui::eid_hash(st.id_str);
    let apex_id = kui_ui::eid_child(base, "apex-trigger");

    // Keyboard navigation (`ArrowLeft/Right/Up/Down`, `Enter/Space`, `Escape`)
    for ev in ui.events {
        match ev.kind {
            KeyDown => {
                let k = ui.event_key_name(ev);
                if k == "ArrowRight" || k == "ArrowDown" {
                    let next = if st.focused_branch < 0 { 0 } else { (st.focused_branch + 1) % 3 };
                    st.focused_branch = next;
                    st.burst_at[next] = now;
                } else if k == "ArrowLeft" || k == "ArrowUp" {
                    let prev = if st.focused_branch < 0 { 2 } else { (st.focused_branch + 2) % 3 };
                    st.focused_branch = prev;
                    st.burst_at[prev] = now;
                } else if k == "Enter" || k == "Space" || k == " " {
                    if st.focused_branch >= 0 {
                        st.burst_at[st.focused_branch] = now;
                    } else {
                        st.burst_at[0] = now;
                        st.burst_at[1] = now;
                        st.burst_at[2] = now;
                    }
                } else if k == "Escape" {
                    st.focused_branch = -1;
                }
            },
            _ => {},
        }
    }

    // Interactions on apex trigger & 3 destination tiles
    st.source_hovered = ui.is_hovered(apex_id);
    st.apex_press.duration(if ui.is_pressed(apex_id) { 1.0 } else { 0.0 }, 0.10, reduced);
    if ui.was_clicked(apex_id) {
        st.burst_at[0] = now;
        st.burst_at[1] = now;
        st.burst_at[2] = now;
        st.focused_branch = -1;
    }

    var new_hov: i64 = -1;
    for b in 0..3 {
        let tid = kui_ui::eid_index(base, 20 + b);
        if ui.is_hovered(tid) {
            new_hov = b;
            if st.hovered_branch != b {
                st.burst_at[b] = now;
            }
        }
        st.tile_press[b].duration(if ui.is_pressed(tid) { 1.0 } else { 0.0 }, 0.10, reduced);
        if ui.was_clicked(tid) {
            st.burst_at[b] = now;
            if st.focused_branch == b { st.focused_branch = -1; } else { st.focused_branch = b; }
        }
    }
    st.hovered_branch = new_hov;

    // Evaluate staggered & burst light pulse phases
    let loop_secs: f32 = 4.2;
    let staggers: f32[3] = [0.6, 0.0, 1.2];
    let elapsed = (now - st.started_at) as f32;
    let animate_loop = st.playing && !reduced;

    var has_lines: bool[3] = [false, false, false];
    var line_progs: f32[3] = [0.0, 0.0, 0.0];
    var has_wraps: bool[3] = [false, false, false];
    var wrap_progs: f32[3] = [0.0, 0.0, 0.0];
    var land_glows: f32[3] = [0.0, 0.0, 0.0];
    var any_burst = false;

    for b in 0..3 {
        let b_age = (now - st.burst_at[b]) as f32;
        if b_age >= 0.0 && b_age < 2.6 && !reduced {
            any_burst = true;
            let hl, lp, hw, wp, gl = branch_phase_state(b_age / loop_secs);
            has_lines[b] = hl; line_progs[b] = lp;
            has_wraps[b] = hw; wrap_progs[b] = wp;
            land_glows[b] = gl;
        } else if animate_loop {
            let shifted = (elapsed - staggers[b]) / loop_secs;
            if shifted >= 0.0 {
                let hl, lp, hw, wp, gl = branch_phase_state(shifted);
                has_lines[b] = hl; line_progs[b] = lp;
                has_wraps[b] = hw; wrap_progs[b] = wp;
                land_glows[b] = gl;
            }
        }
    }

    if animate_loop || any_burst { ui.request_animation_frame(); }

    let active_focus = if st.hovered_branch >= 0 { st.hovered_branch } else { st.focused_branch };
    var illums: f32[3] = [0.0, 0.0, 0.0];
    var downs: f32[3] = [0.0, 0.0, 0.0];
    for b in 0..3 {
        let has_b = ((now - st.burst_at[b]) as f32) < 2.6 && ((now - st.burst_at[b]) as f32) >= 0.0;
        let tgt: f32 = if st.hovered_branch == b || st.source_hovered {
            1.0
        } else if st.focused_branch == b {
            0.85
        } else if has_b {
            0.65
        } else {
            0.0
        };
        st.branch_illum[b].duration(tgt, 0.18, reduced);
        illums[b] = max(0.0, min(1.0, slide_get(st.branch_illum[b], ui)));
        downs[b] = max(0.0, min(1.0, slide_get(st.tile_press[b], ui)));
    }
    st.apex_illum.duration(if st.source_hovered { 1.0 } else { 0.0 }, 0.18, reduced);
    let apex_illum_v = max(0.0, min(1.0, slide_get(st.apex_illum, ui)));
    let apex_down_v = max(0.0, min(1.0, slide_get(st.apex_press, ui)));

    // Scale `320 x 240` artboard crisply into viewport
    let s: f32 = 1.45;
    let stage_w = 320.0 * s;
    let stage_h = 240.0 * s;

    // ── Vector Canvas: 3 branching curves + apex halo + center pastel rim + 4-layer comets & tile wraps ──
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    let base_line_col = if dark { kgpui::white().with_alpha(0.16) } else { kgpui::hsla(220.0 / 360.0, 0.13, 0.46, 0.22) };

    for b in 0..3 {
        let spec = tile_spec(b);
        let illum = illums[b];
        let dim: f32 = if active_focus >= 0 && active_focus != b && illum < 0.05 { 0.48 } else { 1.0 };
        let sw = max(1.0, (1.2 + 0.9 * illum) * s);
        pb.reset();
        for k in 0..45 {
            let ax, ay = eval_branch_pt(b, k / 44.0);
            let pt = kui_ui::point(ax * s, ay * s);
            if k == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
        }
        let acc = kui_ui::rgb(spec.accent_hex);
        let lit_col = kui::pro_mix_color(base_line_col.with_alpha(base_line_col.a * dim), acc.with_alpha(if dark { 0.68 } else { 0.78 }), illum * 0.85);
        pb.stroke_into(dl, sw, lit_col);
    }

    // Source apex node glow
    let apex_r = (3.2 + 2.8 * apex_illum_v - 0.8 * apex_down_v) * s;
    pb.reset();
    pb.add_circle(160.0 * s, 52.0 * s, apex_r, 16);
    pb.fill_into(dl, kui_ui::rgb(0xb98ee5).with_alpha(min(0.70, 0.22 + 0.36 * apex_illum_v + 0.20 * apex_down_v)));

    // Center Slack tile bottom pastel rim highlight
    let pi_f = PI as f32;
    let hpi = pi_f * 0.5;
    var rim_x: f32[..32] = [];
    var rim_y: f32[..32] = [];
    for k in 0..9 {
        let a = pi_f - (k / 8.0) * hpi;
        rim_x.push(142.0 + 14.0 * cos(a));
        rim_y.push(170.0 + 14.0 * sin(a));
    }
    for k in 1..11 {
        rim_x.push(142.0 + 36.0 * (k / 10.0));
        rim_y.push(184.0);
    }
    for k in 1..9 {
        let a = hpi - (k / 8.0) * hpi;
        rim_x.push(178.0 + 14.0 * cos(a));
        rim_y.push(170.0 + 14.0 * sin(a));
    }
    for i in 0..(rim_x.len - 1) {
        let u = ((rim_x[i] + rim_x[i + 1]) * 0.5 - 128.0) / 64.0;
        pb.reset();
        pb.move_to(kui_ui::point(rim_x[i] * s, rim_y[i] * s));
        pb.line_to(kui_ui::point(rim_x[i + 1] * s, rim_y[i + 1] * s));
        pb.stroke_into(dl, max(0.85, 0.9 * s), center_edge_color(u, dark));
    }

    // Flowing 4-layer colored comet pulses along branches and wrapping tile perimeters
    var b_xs: f32[..52] = [];
    var b_ys: f32[..52] = [];
    var l_xs: f32[..48] = [];
    var l_ys: f32[..48] = [];
    var r_xs: f32[..48] = [];
    var r_ys: f32[..48] = [];
    for b in 0..3 {
        let focus_sc: f32 = if active_focus >= 0 && active_focus != b { 0.35 } else { 1.0 };
        if has_lines[b] {
            b_xs.resize(0);
            b_ys.resize(0);
            for k in 0..49 {
                let ax, ay = eval_branch_pt(b, k / 48.0);
                b_xs.push(ax);
                b_ys.push(ay);
            }
            paint_comet_along(pb, dl, b_xs[..], b_ys[..], line_progs[b], 0.86 * focus_sc, max(1.1, 1.35 * s), s);
        }
        if has_wraps[b] {
            let spec = tile_spec(b);
            fill_tile_half_pts(spec, true, l_xs, l_ys);
            fill_tile_half_pts(spec, false, r_xs, r_ys);
            paint_comet_along(pb, dl, l_xs[..], l_ys[..], wrap_progs[b], 0.56 * focus_sc, max(0.95, 1.05 * s), s);
            paint_comet_along(pb, dl, r_xs[..], r_ys[..], wrap_progs[b], 0.56 * focus_sc, max(0.95, 1.05 * s), s);
        }
    }

    // ── Compose Art Stage: Pastel Under-Glows + 3 App Tiles + Vector Canvas + Apex Button ──
    let tile_bg = if dark { kui_ui::rgb(0x1f1f24) } else { kgpui::white() };
    let tile_border = if dark { kgpui::white().with_alpha(0.09) } else { kui_ui::rgb(0xe4e7ec) };
    let sliver_col = if dark { kui_ui::rgb(0x1a1a1c) } else { kui_ui::rgb(0xeaecef) };
    let shadow_col = if dark { kgpui::black().with_alpha(0.40) } else { kgpui::black().with_alpha(0.06) };

    var art_stage = kui_ui::div(ui).relative().w(stage_w).h(stage_h).flex_none();

    // Ambient center Slack pastel under-glow (coral-peach-lavender-periwinkle triad)
    let cg_a = min(1.0, (if dark { 0.48 } else { 0.62 }) + 0.22 * land_glows[1]);
    art_stage = art_stage
        .child(kui_ui::radial_glow_el(ui, 120.0 * s, 56.0 * s, kui_ui::rgb(0xffa0ab).with_alpha(cg_a * 0.65)).absolute().left(110.0 * s - 60.0 * s).top(180.0 * s - 28.0 * s))
        .child(kui_ui::radial_glow_el(ui, 130.0 * s, 60.0 * s, kui_ui::rgb(0xc8a8e5).with_alpha(cg_a * 0.72)).absolute().left(160.0 * s - 65.0 * s).top(184.0 * s - 30.0 * s))
        .child(kui_ui::radial_glow_el(ui, 120.0 * s, 56.0 * s, kui_ui::rgb(0xa8b5ff).with_alpha(cg_a * 0.65)).absolute().left(210.0 * s - 60.0 * s).top(180.0 * s - 28.0 * s));

    // Landing blooms on left (Gmail) and right (Notion) tiles
    for bi in 0..2 {
        let b: i64 = if bi == 0 { 0 } else { 2 };
        let bloom = land_glows[b] + (if active_focus == b { 0.45 } else { 0.0 });
        if bloom > 0.02 {
            let spec = tile_spec(b);
            let gw = 104.0 * s;
            let gh = 48.0 * s;
            let cx_a = spec.x + spec.side * 0.5;
            let cy_a = spec.y + spec.side;
            art_stage = art_stage.child(
                kui_ui::radial_glow_el(ui, gw, gh, kui_ui::rgb(spec.accent_hex).with_alpha(min(0.68, bloom * (if dark { 0.48 } else { 0.62 }))))
                    .absolute()
                    .left(cx_a * s - gw * 0.5)
                    .top(cy_a * s - gh * 0.45)
            );
        }
    }

    // Curves & comets layer
    art_stage = art_stage.child(kui_ui::canvas_el(ui, stage_w, stage_h, dl.vertices).absolute().left(0.0).top(0.0));

    // Three tactile destination tiles (Gmail, Slack, Notion)
    for b in 0..3 {
        let spec = tile_spec(b);
        let illum = illums[b];
        let down = downs[b];
        let lift = (-2.0 * illum * (1.0 - down) + 1.6 * down) * s;
        let press_inset = 1.1 * down * s;
        let tx = spec.x * s + press_inset;
        let ty = spec.y * s + lift + press_inset;
        let t_side = max(16.0, spec.side * s - press_inset * 2.0);
        let t_rx = spec.rx * s;
        let mark_w = (if b == 1 { 30.0 } else { 28.0 }) * s * (1.0 - 0.06 * down);
        let border_mix = min(1.0, land_glows[b] * 0.75 + illum * 0.72 + down * 0.35);
        let border_c = kui::pro_mix_color(tile_border, kui_ui::rgb(spec.accent_hex).with_alpha(if dark { 0.60 } else { 0.80 }), border_mix);
        let tid = kui_ui::eid_index(base, 20 + b);

        // Soft drop shadow
        art_stage = art_stage.child(
            kui_ui::div(ui)
                .absolute()
                .left(tx + 1.0 * s)
                .top(ty + (3.0 - 1.2 * down) * s)
                .size(max(4.0, t_side - 2.0 * s))
                .rounded(t_rx)
                .bg(shadow_col)
        );

        // Tile body with inner bevel lip + crisp app mark
        art_stage = art_stage.child(
            kui_ui::div(ui)
                .id_u64(tid)
                .role(kgpui::Role.Button)
                .aria_label(spec.name)
                .absolute()
                .left(tx)
                .top(ty)
                .size(t_side)
                .rounded(t_rx)
                .bg(sliver_col)
                .border_1()
                .border_color(border_c)
                .overflow_hidden()
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(max(1.0, t_side - (2.4 - 1.4 * down) * s))
                        .rounded(max(2.0, t_rx - 0.8 * s))
                        .bg(tile_bg)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_app_tile(ui, spec.id_str, mark_w))
                )
        );
    }

    // Source apex trigger button at `(160, 52)`
    let apex_hit = max(20.0, 24.0 * s);
    art_stage = art_stage.child(
        kui_ui::div(ui)
            .id_u64(apex_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Send pulse to all channels", "向所有渠道发送脉冲"))
            .absolute()
            .left(160.0 * s - apex_hit * 0.5)
            .top(52.0 * s - apex_hit * 0.5)
            .size(apex_hit)
            .rounded_full()
            .cursor_pointer()
    );

    let a11y = kui::tr(
        ui,
        "Lines branching out to Gmail, Slack and Notion tiles",
        "分支连接至 Gmail、Slack 与 Notion 卡片的动态流向插画",
    );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Image)
        .aria_label(a11y)
        .w_full()
        .min_h(stage_h)
        .flex_row()
        .items_center()
        .justify_center()
        .child(art_stage)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let dark = ui.dark_mode;
    let stage_bg = if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) };
    let border_c = if dark { kgpui::white().with_alpha(0.08) } else { kgpui::black().with_alpha(0.06) };

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .rounded(16.0)
        .bg(stage_bg)
        .border_1()
        .border_color(border_c)
        .flex_col()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(render(g_outreach, ui))
}
