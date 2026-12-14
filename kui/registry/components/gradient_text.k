// GradientText — Headline words cut from a flowing four-blob liquid gradient with entrance sweep
// and interactive cursor-scrubbing iridescent focal band.
// Source-to-source pure-K port of KUI registry/src/components/gradient_text.rs
// and apps/story/src/extra_story/affect_pro.rs.

namespace kui_gradient_text;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import components.pro_chrome;

let SWEEP_SECONDS: f32 = 1.10;
let LIGHT_DEFAULTS: u32[4] = [0xdd0674, 0x5e3ee0, 0xff5fae, 0x7c5cff];
let DARK_DEFAULTS: u32[4] = [0xf472b6, 0xa78bfa, 0xf9a8d4, 0xc4b5fd];

// Evaluate cubic-bezier(0.65, 0.0, 0.25, 1.0) on t in 0.0..=1.0.
fn gt_sweep_ease(t_in: f32) -> f32 {
    let t = kui_ui::clamp01(t_in);
    if t <= 0.0 || t >= 1.0 { return t; }
    var u = t;
    for _ in 0..7 {
        let inv = 1.0 - u;
        let x = 3.0 * inv * inv * u * 0.65 + 3.0 * inv * u * u * 0.25 + u * u * u;
        let dx = 3.0 * inv * inv * 0.65 + 6.0 * inv * u * (0.25 - 0.65) + 3.0 * u * u * 0.75;
        if abs(dx) < 0.00001 { break; }
        u = kui_ui::clamp01(u - (x - t) / dx);
    }
    u * u * (3.0 - 2.0 * u)
}

fn hex_to_rgb01(hex: u32) -> f32[3] {
    [
        ((hex >> 16) & 255) / 255.0,
        ((hex >> 8) & 255) / 255.0,
        (hex & 255) / 255.0,
    ]
}

fn interp_loop_keys(which: i64, phase: f32) -> f32, f32 {
    let p = (phase - floor(phase)) * 4.0;
    let seg = (floor(p) as i64) % 4;
    let local = p - floor(p);
    let s: f32 = (1.0 - cos(local * PI)) * 0.5;
    let ax: f32[4] = [-0.20, 0.40, 1.20, 0.60];
    let ay: f32[4] = [0.30, 1.10, 0.40, -0.30];
    let bx: f32[4] = [1.20, 0.60, -0.20, 0.30];
    let by: f32[4] = [0.70, -0.10, 0.40, 1.20];
    let cx: f32[4] = [0.50, 1.10, 0.40, -0.10];
    let cy: f32[4] = [-0.40, 0.60, 1.40, 0.30];
    let nxt = (seg + 1) % 4;
    if which == 0 {
        return ax[seg] + (ax[nxt] - ax[seg]) * s, ay[seg] + (ay[nxt] - ay[seg]) * s;
    }
    if which == 1 {
        return bx[seg] + (bx[nxt] - bx[seg]) * s, by[seg] + (by[nxt] - by[seg]) * s;
    }
    return cx[seg] + (cx[nxt] - cx[seg]) * s, cy[seg] + (cy[nxt] - cy[seg]) * s;
}

fn blend_radial_blob(
    acc: f32[3],
    col: f32[3],
    sw: f32,
    sh: f32,
    px_p: f32,
    py_p: f32,
    u: f32,
    v: f32,
) -> f32[3] {
    let cx = px_p * (1.0 - sw) + 0.5 * sw;
    let cy = py_p * (1.0 - sh) + 0.5 * sh;
    let dx = (u - cx) / max(0.05, 0.5 * sw);
    let dy = (v - cy) / max(0.05, 0.5 * sh);
    let dist = sqrt(dx * dx + dy * dy);
    if dist >= 1.0 { return acc; }
    let f = kui_ui::clamp01(1.0 - dist);
    let a = f * f * (3.0 - 2.0 * f);
    [
        acc[0] * (1.0 - a) + col[0] * a,
        acc[1] * (1.0 - a) + col[1] * a,
        acc[2] * (1.0 - a) + col[2] * a,
    ]
}

// Evaluate the four-layer liquid gradient (100deg linear base + 3 orbiting radial blobs),
// optionally pulled toward an interactive pointer-scrubbed focal band (scrub_u, scrub_v).
fn sample_liquid_gradient_scrubbed(
    u: f32,
    v: f32,
    phase: f32,
    dark: bool,
    scrub_u: f32,
    scrub_v: f32,
    scrub_mix: f32,
) -> kgpui::Hsla {
    let hexes = if dark { DARK_DEFAULTS } else { LIGHT_DEFAULTS };
    let c1 = hex_to_rgb01(hexes[0]);
    let c2 = hex_to_rgb01(hexes[1]);
    let c3 = hex_to_rgb01(hexes[2]);
    let c4 = hex_to_rgb01(hexes[3]);

    let mix = kui_ui::clamp01(scrub_mix);
    let u_warped = u - (scrub_u - 0.5) * 0.42 * mix;
    let proj = 0.5 + ((u_warped - 0.5) * 0.9848 + (v - 0.5) * 0.1736) / 1.1584;
    let t_lin = kui_ui::clamp01((proj - 0.10) / 0.80);

    var out: f32[3] = [
        c1[0] + (c2[0] - c1[0]) * t_lin,
        c1[1] + (c2[1] - c1[1]) * t_lin,
        c1[2] + (c2[2] - c1[2]) * t_lin,
    ];

    let eff_phase = phase + (scrub_u - 0.5) * 0.28 * mix;
    let pos_cx, pos_cy = interp_loop_keys(2, eff_phase);
    let pos_bx, pos_by = interp_loop_keys(1, eff_phase);
    var pos_ax, pos_ay = interp_loop_keys(0, eff_phase);
    if mix > 0.002 {
        pos_ax = pos_ax * (1.0 - mix) + scrub_u * mix;
        pos_ay = pos_ay * (1.0 - mix) + scrub_v * mix;
    }

    out = blend_radial_blob(out, c1, 0.60, 1.60, pos_cx, pos_cy, u, v);
    out = blend_radial_blob(out, c4, 0.80, 1.90, pos_bx, pos_by, u, v);
    out = blend_radial_blob(out, c3, 0.70, 1.70, pos_ax, pos_ay, u, v);

    // Iridescent focal band concentrated around the scrubbed cursor position.
    if mix > 0.002 {
        let focal: f32[3] = [
            min(1.0, c3[0] * 0.65 + c4[0] * 0.35 + 0.10),
            min(1.0, c3[1] * 0.65 + c4[1] * 0.35 + 0.08),
            min(1.0, c3[2] * 0.65 + c4[2] * 0.35 + 0.12),
        ];
        let band_dx = (u - scrub_u) / 0.24;
        let band_dy = (v - scrub_v) / 0.90;
        let dist = sqrt(band_dx * band_dx + band_dy * band_dy);
        if dist < 1.0 {
            let f = 1.0 - dist;
            let band_a = f * f * (3.0 - 2.0 * f) * 0.68 * mix;
            out = [
                out[0] * (1.0 - band_a) + focal[0] * band_a,
                out[1] * (1.0 - band_a) + focal[1] * band_a,
                out[2] * (1.0 - band_a) + focal[2] * band_a,
            ];
        }
    }

    kui_ui::rgba_to_hsla(kgpui::QuadColor {
        r: kui_ui::clamp01(out[0]),
        g: kui_ui::clamp01(out[1]),
        b: kui_ui::clamp01(out[2]),
        a: 1.0,
    })
}

struct ScrubSpringState {
    scrub_u: kui_ui::Slide = kui_ui::Slide {},
    scrub_v: kui_ui::Slide = kui_ui::Slide {},
    scrub_mix: kui_ui::Slide = kui_ui::Slide {},
}

struct GradientTextShowcase {
    id_str: const u8[:] = "gradient-text",
    replay_nonce: i64 = 0,
    flow_started: f64 = 0.0,
    sweep_started: f64 = -5.0,
    scrub: ScrubSpringState = ScrubSpringState {},
}

fn new(id: const u8[:] = "gradient-text") -> GradientTextShowcase {
    let now = kui_ui::now_secs();
    GradientTextShowcase {
        id_str: id,
        replay_nonce: 0,
        flow_started: now,
        sweep_started: now - 5.0,
        scrub: ScrubSpringState {
            scrub_u: kui_ui::slide_snappy(0.5),
            scrub_v: kui_ui::slide_snappy(0.5),
            scrub_mix: kui_ui::slide_new(0.0),
        },
    }
}

fn replay(st: GradientTextShowcase&) {
    st.replay_nonce += 1;
    st.sweep_started = kui_ui::now_secs();
}

fn render_gradient_text(
    ui: kui_ui::Ui&,
    text: const u8[:],
    font_px: f32,
    line_px: f32,
    base_ink: kgpui::Hsla,
    flow_phase: f32,
    sweep_progress: f32,
    dark: bool,
    scrub_u: f32,
    scrub_v: f32,
    scrub_mix: f32,
) -> kui_ui::El {
    let total_w = max(1.0, kui_ui::measure_text_width(text, font_px, kui_ui::FontFamily.Sans, kui_ui::FontWeight.SemiBold));
    var row = kui_ui::div(ui).flex_row().items_center().flex_none();
    var pos: i64 = 0;
    var cur_x: f32 = 0.0;
    while pos < text.len {
        let cp, nxt = kui_ui::utf8_next(text, pos);
        let cw = kui_ui::char_advance_ratio(cp, kui_ui::FontFamily.Sans, kui_ui::FontWeight.SemiBold) * font_px;
        let mid_u = kui_ui::clamp01((cur_x + cw * 0.5) / total_w);
        let v = kui_ui::clampf(0.48 + 0.14 * (mid_u - 0.5), 0.15, 0.85);
        let grad_c = sample_liquid_gradient_scrubbed(mid_u, v, flow_phase, dark, scrub_u, scrub_v, scrub_mix);
        let mix_a = kui_ui::clamp01((sweep_progress - mid_u * 0.88) * 5.0);
        let col = if mix_a >= 0.99 {
            grad_c
        } else if mix_a <= 0.01 {
            base_ink
        } else {
            kui_ui::mix_color(base_ink, grad_c, mix_a)
        };
        row = row.child(
            kui_ui::text_el(ui, text[pos..nxt])
                .text_size(font_px)
                .line_height(line_px)
                .font_semibold()
                .text_color(col)
                .whitespace_nowrap()
        );
        cur_x += cw;
        pos = nxt;
    }
    row
}

fn render(st: GradientTextShowcase&, ui: kui_ui::Ui&) -> kui_ui::El {
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(st.id_str);
    let head_id = kui_ui::eid_child(base, "hero-heading");
    let replay_id_str = "gradient-text:replay-btn";

    // Pointer scrubbing over heading smoothly pulls iridescent focal band
    let hb = ui.bounds_of(head_id);
    if !reduced && ui.is_hovered(head_id) && hb.size.width > 4.0 && hb.size.height > 4.0 {
        let u = kui_ui::clamp01((ui.mouse_pos.x - hb.origin.x) / hb.size.width);
        let v = kui_ui::clamp01((ui.mouse_pos.y - hb.origin.y) / hb.size.height);
        st.scrub.scrub_u.duration(u, 0.14, false);
        st.scrub.scrub_v.duration(v, 0.14, false);
        st.scrub.scrub_mix.duration(1.0, 0.20, false);
    } else {
        st.scrub.scrub_u.duration(0.5, 0.42, reduced);
        st.scrub.scrub_v.duration(0.5, 0.42, reduced);
        st.scrub.scrub_mix.duration(0.0, 0.36, reduced);
    }

    let su, sua = st.scrub.scrub_u.value(reduced);
    let sv, sva = st.scrub.scrub_v.value(reduced);
    let sm, sma = st.scrub.scrub_mix.value(reduced);

    let replay_btn, replay_clicked = kui::pro_btn(ui, replay_id_str, kui::tr(ui, "Replay", "重播"), kui::ProBtnStyle.Secondary, 28.0);
    if replay_clicked {
        st.replay();
    }

    let sweep_raw: f32 = if reduced { 1.0 } else { kui_ui::clamp01(((now - st.sweep_started) as f32) / SWEEP_SECONDS) };
    let sweep = gt_sweep_ease(sweep_raw);
    let flow_phase: f32 = if reduced {
        0.15
    } else {
        let f = max(0.0, (now - st.flow_started) as f32) / 8.0;
        f - floor(f)
    };
    if !reduced || sweep_raw < 1.0 || sua || sva || sma {
        ui.request_animation_frame();
    }

    let narrow = ui.viewport_w > 0.0 && ui.viewport_w < 540.0;
    let font_px: f32 = if narrow { 38.0 } else { 56.0 };
    let line_px: f32 = if narrow { 43.0 } else { 61.0 };
    let ink = if dark { kui_ui::rgb(0xededed) } else { kui_ui::rgb(0x171717) };

    let line1 = kui::tr(ui, "Interfaces people", "真正让人动容的");
    let line2_prefix = kui::tr(ui, "actually ", "交互");
    let payoff = kui::tr(ui, "feel.", "质感。");

    let payoff_el = render_gradient_text(ui, payoff, font_px, line_px, ink, flow_phase, sweep, dark, su, sv, sm);

    let heading = kui_ui::div(ui)
        .id_u64(head_id)
        .role(kgpui::Role.Heading)
        .aria_label(kui::tr(ui, "Interfaces people actually feel.", "真正让人动容的交互质感。"))
        .relative()
        .flex_col()
        .items_center()
        .cursor_ew_resize()
        .child(
            kui_ui::text_el(ui, line1)
                .text_size(font_px)
                .line_height(line_px)
                .font_semibold()
                .text_color(ink)
                .whitespace_nowrap()
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, line2_prefix)
                        .text_size(font_px)
                        .line_height(line_px)
                        .font_semibold()
                        .text_color(ink)
                        .whitespace_nowrap()
                )
                .child(payoff_el)
        );

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .h_full()
        .px_pad(24.0)
        .py_pad(32.0)
        .bg(if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) })
        .flex_col()
        .items_center()
        .justify_center()
        .child(heading)
        .child(kui_ui::div(ui).mt(28.0).child(replay_btn))
}

var g_gt: GradientTextShowcase = GradientTextShowcase {};
var g_gt_inited: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_gt_inited {
        g_gt = new("gradient-text");
        g_gt_inited = true;
    }
    g_gt.render(ui)
}
