// InspectComposer — Isometric design-tool pixel inspection scene of an AI chat composer.
// Source-to-source pure-K translation of upstream `registry/src/components/inspect_composer.rs`.

namespace kui_inspect_composer;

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

// ── Upstream Types & Region Definitions ──────────────────────────────────────

enum InspectComposerRegion {
    Message,
    Toolbar,
    Selector,
    SendFooter,
}

fn region_from_index(idx: i64) -> InspectComposerRegion {
    let m = idx % 4;
    if m == 0 { return InspectComposerRegion.Message; }
    if m == 1 { return InspectComposerRegion.Toolbar; }
    if m == 2 { return InspectComposerRegion.Selector; }
    InspectComposerRegion.SendFooter
}

fn region_index(reg: InspectComposerRegion) -> i64 {
    match reg {
        Message => 0,
        Toolbar => 1,
        Selector => 2,
        SendFooter => 3,
    }
}

fn region_label(ui: kui_ui::Ui&, reg: InspectComposerRegion) -> const u8[:] {
    match reg {
        Message => kui::tr(ui, "Message", "输入框"),
        Toolbar => kui::tr(ui, "Toolbar", "工具栏"),
        Selector => kui::tr(ui, "Mode", "模式器"),
        SendFooter => kui::tr(ui, "Send & Apps", "发送与连接"),
    }
}

struct RegionBox {
    fx: f32,
    fy: f32,
    fw: f32,
    fh: f32,
    pad_px: f32,
    guide_x: f32,
    guide_y0: f32,
    guide_y1: f32,
    gap_label: const u8[:],
    dim_prefix: const u8[:],
    dim_px: const u8[:],
}

struct ComposerTargetBox {
    rb: RegionBox,
    region: InspectComposerRegion,
    tag_en: const u8[:],
    tag_zh: const u8[:],
    has_sub_tag: bool,
}

fn region_box(reg: InspectComposerRegion, mirror: bool) -> RegionBox {
    let gx_open: f32 = if mirror { 216.0 } else { 14.0 };
    match reg {
        Message => RegionBox {
            fx: 0.0, fy: 0.0, fw: 320.0, fh: 64.0, pad_px: 10.0,
            guide_x: gx_open, guide_y0: 54.0, guide_y1: 68.0,
            gap_label: "14px", dim_prefix: "W Fill", dim_px: "300 px",
        },
        Toolbar => RegionBox {
            fx: 0.0, fy: 58.0, fw: 320.0, fh: 48.0, pad_px: 10.0,
            guide_x: gx_open, guide_y0: 54.0, guide_y1: 68.0,
            gap_label: "14px", dim_prefix: "W Fill", dim_px: "300 px",
        },
        Selector => RegionBox {
            fx: 40.0, fy: 64.0, fw: 96.0, fh: 36.0, pad_px: 6.0,
            guide_x: 132.0, guide_y0: 56.0, guide_y1: 64.0,
            gap_label: "8px", dim_prefix: "W Hug", dim_px: "84 px",
        },
        SendFooter => RegionBox {
            fx: 0.0, fy: 104.0, fw: 320.0, fh: 38.0, pad_px: 6.0,
            guide_x: gx_open, guide_y0: 96.0, guide_y1: 106.0,
            gap_label: "10px", dim_prefix: "W Fill", dim_px: "308 px",
        },
    }
}

fn composer_target_box(target_idx: i64, mirror: bool) -> ComposerTargetBox {
    if target_idx >= 0 && target_idx <= 3 {
        let reg = region_from_index(target_idx);
        return ComposerTargetBox {
            rb: region_box(reg, mirror),
            region: reg,
            tag_en: "",
            tag_zh: "",
            has_sub_tag: false,
        };
    }
    if target_idx == 4 {
        return ComposerTargetBox {
            rb: RegionBox {
                fx: 6.0, fy: 64.0, fw: 34.0, fh: 36.0, pad_px: 3.0,
                guide_x: 118.0, guide_y0: 56.0, guide_y1: 64.0,
                gap_label: "8px", dim_prefix: "W Fixed", dim_px: "28 × 28 px",
            },
            region: InspectComposerRegion.Toolbar,
            tag_en: "Attach +", tag_zh: "添加附件", has_sub_tag: true,
        };
    }
    if target_idx == 5 {
        return ComposerTargetBox {
            rb: RegionBox {
                fx: 244.0, fy: 64.0, fw: 34.0, fh: 36.0, pad_px: 3.0,
                guide_x: 206.0, guide_y0: 56.0, guide_y1: 64.0,
                gap_label: "8px", dim_prefix: "W Fixed", dim_px: "28 × 28 px",
            },
            region: InspectComposerRegion.Toolbar,
            tag_en: "Voice Mic", tag_zh: "语音输入", has_sub_tag: true,
        };
    }
    if target_idx == 6 {
        return ComposerTargetBox {
            rb: RegionBox {
                fx: 278.0, fy: 64.0, fw: 34.0, fh: 36.0, pad_px: 3.0,
                guide_x: 214.0, guide_y0: 56.0, guide_y1: 64.0,
                gap_label: "8px", dim_prefix: "W Fixed", dim_px: "28 × 28 px",
            },
            region: InspectComposerRegion.Toolbar,
            tag_en: "Send Button", tag_zh: "发送按钮", has_sub_tag: true,
        };
    }
    if target_idx == 7 {
        return ComposerTargetBox {
            rb: RegionBox {
                fx: 8.0, fy: 107.0, fw: 132.0, fh: 30.0, pad_px: 4.0,
                guide_x: 146.0, guide_y0: 98.0, guide_y1: 107.0,
                gap_label: "9px", dim_prefix: "W Hug", dim_px: "124 px",
            },
            region: InspectComposerRegion.SendFooter,
            tag_en: "Folder Scope", tag_zh: "目录范围", has_sub_tag: true,
        };
    }
    ComposerTargetBox {
        rb: RegionBox {
            fx: 154.0, fy: 107.0, fw: 158.0, fh: 30.0, pad_px: 4.0,
            guide_x: 248.0, guide_y0: 98.0, guide_y1: 107.0,
            gap_label: "9px", dim_prefix: "W Hug", dim_px: "150 px",
        },
        region: InspectComposerRegion.SendFooter,
        tag_en: "Connect Apps", tag_zh: "连接应用", has_sub_tag: true,
    }
}

// ── 3D Perspective Homography (`ComposerTilt` from upstream) ─────────────────

struct ComposerTilt {
    flat: bool,
    mirror: bool,
    ox: f32,
    oy: f32,
}

fn ctilt_new(flat: bool, mirror: bool) -> ComposerTilt {
    var ox: f32 = 96.0;
    var oy: f32 = 172.0;
    if flat {
        ox = 58.0;
        oy = 150.0;
    } else if mirror {
        ox = 38.0;
        oy = 172.0;
    }
    ComposerTilt { flat: flat, mirror: mirror, ox: ox, oy: oy }
}

fn ctilt_scale(tf: ComposerTilt) -> f32 {
    if tf.flat { 1.0 } else { 1.15 }
}

fn ctilt_project(tf: ComposerTilt, u: f32, v: f32) -> f32, f32 {
    if tf.flat { return tf.ox + u, tf.oy + v; }
    let s: f32 = 1.15;
    if tf.mirror {
        let u_rel = u - 320.0;
        let xp = 0.963063 * u_rel + 0.118249 * v;
        let yp = 0.014517 * u_rel + 0.874312 * v;
        let wp = max(0.25, 1.0 + 0.000244 * u_rel - 0.000428 * v);
        return tf.ox + 320.0 * s + (xp / wp) * s, tf.oy + (yp / wp) * s;
    }
    let xp = 0.963063 * u - 0.118249 * v;
    let yp = -0.014517 * u + 0.874312 * v;
    let wp = max(0.25, 1.0 - 0.000244 * u - 0.000428 * v);
    return tf.ox + (xp / wp) * s, tf.oy + (yp / wp) * s;
}

fn ctilt_unproject(tf: ComposerTilt, sx: f32, sy: f32) -> f32, f32 {
    if tf.flat { return sx - tf.ox, sy - tf.oy; }
    let s: f32 = 1.15;
    if tf.mirror {
        let dx = (sx - (tf.ox + 320.0 * s)) / s;
        let dy = (sy - tf.oy) / s;
        let a11 = 0.963063 - 0.000244 * dx;
        let a12 = 0.118249 + 0.000428 * dx;
        let a21 = 0.014517 - 0.000244 * dy;
        let a22 = 0.874312 + 0.000428 * dy;
        let det = a11 * a22 - a12 * a21;
        if abs(det) < 1e-6 { return 0.0, 0.0; }
        return (dx * a22 - dy * a12) / det + 320.0, (a11 * dy - a21 * dx) / det;
    }
    let dx = (sx - tf.ox) / s;
    let dy = (sy - tf.oy) / s;
    let a11 = 0.963063 + 0.000244 * dx;
    let a12 = -0.118249 + 0.000428 * dx;
    let a21 = -0.014517 + 0.000244 * dy;
    let a22 = 0.874312 + 0.000428 * dy;
    let det = a11 * a22 - a12 * a21;
    if abs(det) < 1e-6 { return 0.0, 0.0; }
    return (dx * a22 - dy * a12) / det, (a11 * dy - a21 * dx) / det;
}

fn ic_smoothstep(e0: f32, e1: f32, x: f32) -> f32 {
    let t = max(0.0, min(1.0, (x - e0) / (e1 - e0)));
    t * t * (3.0 - 2.0 * t)
}

fn stage_mask_alpha(sx: f32, sy: f32, mirror: bool) -> f32 {
    let mx = if mirror {
        ic_smoothstep(8.0, 504.0 * 0.27, sx)
    } else {
        1.0 - ic_smoothstep(504.0 * 0.66, 504.0 * 0.94, sx)
    };
    let my_bot = 1.0 - ic_smoothstep(404.0 * 0.64, 404.0 * 0.87, sy);
    let my_top = ic_smoothstep(14.0, 404.0 * 0.25, sy);
    max(0.0, min(1.0, mx * my_bot * my_top))
}

fn step_composer_timeline(playing: bool, hold_ms: i64, delay_ms: i64, elapsed_ms: i64) -> InspectComposerRegion, f32 {
    if !playing || elapsed_ms < delay_ms {
        return InspectComposerRegion.Message, 1.0;
    }
    let active_ms = elapsed_ms - delay_ms;
    let enter_ms: i64 = 520;
    let exit_ms: i64 = 180;
    let hold_c = if hold_ms < 400 { 400 } else { hold_ms };
    let cycle_ms = enter_ms + hold_c + exit_ms;
    let reg_idx = ((active_ms / cycle_ms) + 1) % 4;
    let within = active_ms % cycle_ms;
    let reveal: f32 = if within < enter_ms {
        (within as f32) / (enter_ms as f32)
    } else if within < enter_ms + hold_c {
        1.0
    } else {
        1.0 - max(0.0, min(1.0, ((within - enter_ms - hold_c) as f32) / (exit_ms as f32)))
    };
    return region_from_index(reg_idx), reveal;
}

fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}

// ── Vector Geometry Helpers ──────────────────────────────────────────────────

fn build_proj_round_rect(pb: kui_ui::PathBuilder&, tf: ComposerTilt, u0: f32, v0: f32, u1: f32, v1: f32, rad: f32) {
    pb.reset();
    let r = min(rad, min((u1 - u0) * 0.5, (v1 - v0) * 0.5));
    let pi_f = PI as f32;
    let cxs: f32[4] = [u1 - r, u1 - r, u0 + r, u0 + r];
    let cys: f32[4] = [v0 + r, v1 - r, v1 - r, v0 + r];
    let a0s: f32[4] = [-pi_f * 0.5, 0.0, pi_f * 0.5, pi_f];
    var first = true;
    for ci in 0..4 {
        for si in 0..5 {
            let ang = a0s[ci] + pi_f * 0.5 * (si / 4.0);
            let pu = cxs[ci] + cos(ang) * r;
            let pv = cys[ci] + sin(ang) * r;
            let sx, sy = ctilt_project(tf, pu, pv);
            let pt = kui_ui::point(sx, sy);
            if first { pb.move_to(pt); first = false; } else { pb.line_to(pt); }
        }
    }
    pb.close();
}

fn build_proj_circle(pb: kui_ui::PathBuilder&, tf: ComposerTilt, cu: f32, cv: f32, rad: f32) {
    pb.reset();
    for i in 0..19 {
        let a: f32 = (i / 18.0) * (TAU as f32);
        let sx, sy = ctilt_project(tf, cu + cos(a) * rad, cv + sin(a) * rad);
        let pt = kui_ui::point(sx, sy);
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.close();
}

fn stroke_proj_line(pb: kui_ui::PathBuilder&, dl: kui_ui::DrawList&, tf: ComposerTilt, u0: f32, v0: f32, u1: f32, v1: f32, w: f32, col: kgpui::Hsla) {
    let x0, y0 = ctilt_project(tf, u0, v0);
    let x1, y1 = ctilt_project(tf, u1, v1);
    pb.reset();
    pb.move_to(kui_ui::point(x0, y0));
    pb.line_to(kui_ui::point(x1, y1));
    pb.stroke_into(dl, w, col);
}

fn draw_diag_hatch(pb: kui_ui::PathBuilder&, dl: kui_ui::DrawList&, tf: ComposerTilt, x0: f32, y0: f32, x1: f32, y1: f32, step: f32, col: kgpui::Hsla) {
    if x1 <= x0 + 0.5 || y1 <= y0 + 0.5 { return; }
    let k_min = x0 + y0;
    let k_max = x1 + y1;
    var k = floor(k_min / step) * step;
    while k <= k_max + step {
        let u_a = max(x0, k - y1);
        let u_b = min(x1, k - y0);
        if u_b > u_a + 0.4 {
            stroke_proj_line(pb, dl, tf, u_a, k - u_a, u_b, k - u_b, 0.9, col);
        }
        k += step;
    }
}

fn draw_proj_dashed_rect(pb: kui_ui::PathBuilder&, dl: kui_ui::DrawList&, tf: ComposerTilt, x0: f32, y0: f32, x1: f32, y1: f32, col: kgpui::Hsla) {
    let dash: f32 = 4.0;
    let stride: f32 = 7.0;
    var u = x0;
    while u < x1 {
        let u2 = min(x1, u + dash);
        stroke_proj_line(pb, dl, tf, u, y0, u2, y0, 0.95, col);
        stroke_proj_line(pb, dl, tf, u, y1, u2, y1, 0.95, col);
        u += stride;
    }
    var v = y0;
    while v < y1 {
        let v2 = min(y1, v + dash);
        stroke_proj_line(pb, dl, tf, x0, v, x0, v2, 0.95, col);
        stroke_proj_line(pb, dl, tf, x1, v, x1, v2, 0.95, col);
        v += stride;
    }
}

fn paint_composer_shell(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    tf: ComposerTilt,
    u_off: f32,
    v_off: f32,
    fade: f32,
    tray_c: kgpui::Hsla,
    card_c: kgpui::Hsla,
    bdr_c: kgpui::Hsla,
    send_c: kgpui::Hsla,
) {
    build_proj_round_rect(pb, tf, u_off, v_off, u_off + 320.0, v_off + 142.0, 16.0);
    pb.fill_into(dl, tray_c.with_alpha(fade));
    pb.stroke_into(dl, 1.0, bdr_c.with_alpha(bdr_c.a * fade));

    build_proj_round_rect(pb, tf, u_off, v_off, u_off + 320.0, v_off + 106.0, 16.0);
    pb.fill_into(dl, card_c.with_alpha(fade));
    pb.stroke_into(dl, 1.0, bdr_c.with_alpha(bdr_c.a * fade));

    build_proj_circle(pb, tf, u_off + 296.0, v_off + 82.0, 14.0);
    pb.fill_into(dl, send_c.with_alpha(send_c.a * fade));
}

// ── State ────────────────────────────────────────────────────────────────────

struct InspectComposer {
    id_str: const u8[:],
    playing: bool = true,
    hold_ms: i64 = 1600,
    delay_ms: i64 = 600,
    mirror: bool = true,
    flat: bool = false,
    manual_target: i64 = -1,
    pinned_target: i64 = -1,
    fx_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    fy_slide: kui_ui::Slide = kui_ui::slide_new(0.0),
    fw_slide: kui_ui::Slide = kui_ui::slide_new(320.0),
    fh_slide: kui_ui::Slide = kui_ui::slide_new(64.0),
    pad_slide: kui_ui::Slide = kui_ui::slide_new(10.0),
    gx_slide: kui_ui::Slide = kui_ui::slide_new(216.0),
    gy0_slide: kui_ui::Slide = kui_ui::slide_new(54.0),
    gy1_slide: kui_ui::Slide = kui_ui::slide_new(68.0),
    press_slide: kui_ui::Slide = kui_ui::slide_snappy(0.0),
    clock_start: f64 = 0.0,
    inited: bool = false,
}

var g_inspect_comp: InspectComposer = InspectComposer { id_str: "inspect-composer" };

fn ensure_init(st: InspectComposer&, now: f64) {
    if !st.inited {
        let r0 = region_box(InspectComposerRegion.Message, st.mirror);
        st.fx_slide = kui_ui::slide_new(r0.fx);
        st.fy_slide = kui_ui::slide_new(r0.fy);
        st.fw_slide = kui_ui::slide_new(r0.fw);
        st.fh_slide = kui_ui::slide_new(r0.fh);
        st.pad_slide = kui_ui::slide_new(r0.pad_px);
        st.gx_slide = kui_ui::slide_new(r0.guide_x);
        st.gy0_slide = kui_ui::slide_new(r0.guide_y0);
        st.gy1_slide = kui_ui::slide_new(r0.guide_y1);
        st.press_slide = kui_ui::slide_snappy(0.0);
        st.clock_start = now;
        st.inited = true;
    }
}

fn hit_target_uv(u: f32, v: f32) -> i64 {
    if u < 0.0 || u > 320.0 || v < 0.0 || v > 142.0 { return -1; }
    if v < 60.0 { return 0; }
    if v < 104.0 {
        if u >= 4.0 && u <= 39.0 { return 4; }
        if u >= 40.0 && u <= 142.0 { return 2; }
        if u >= 242.0 && u <= 277.0 { return 5; }
        if u >= 278.0 && u <= 316.0 { return 6; }
        return 1;
    }
    if u >= 6.0 && u <= 142.0 { return 7; }
    if u >= 152.0 && u <= 314.0 { return 8; }
    3
}

fn append_composer_contents(
    scene: kui_ui::El,
    ui: kui_ui::Ui&,
    message: const u8[:],
    mode_str: const u8[:],
    tf: ComposerTilt,
    u_off: f32,
    v_off: f32,
    dark: bool,
    mirror: bool,
    extra_fade: f32,
) -> kui_ui::El {
    var out = scene;
    let s_ui = ctilt_scale(tf);
    let hint_c = if dark { kgpui::white().with_alpha(0.38) } else { kgpui::black().with_alpha(0.36) };
    let icon_c = if dark { kgpui::white().with_alpha(0.55) } else { kgpui::black().with_alpha(0.45) };
    let muted_c = if dark { kgpui::white().with_alpha(0.50) } else { kgpui::black().with_alpha(0.45) };
    let faint_c = if dark { kgpui::white().with_alpha(0.30) } else { kgpui::black().with_alpha(0.28) };
    let tile_bg = if dark { kui_ui::rgb(0x27272b) } else { kgpui::white() };
    let tile_bdr = if dark { kgpui::white().with_alpha(0.09) } else { kgpui::black().with_alpha(0.07) };

    // Row A: Prompt message (`u=14, v=14`)
    let mx, my = ctilt_project(tf, 14.0 + u_off, 14.0 + v_off);
    let m_alpha = stage_mask_alpha(mx + 120.0 * s_ui, my + 12.0 * s_ui, mirror) * extra_fade;
    if m_alpha > 0.02 {
        out = out.child(
            kui_ui::div(ui)
                .absolute()
                .left(mx)
                .top(my)
                .w(286.0 * s_ui)
                .h(40.0 * s_ui)
                .overflow_hidden()
                .opacity(m_alpha)
                .child(kui_ui::text_el(ui, message).text_size(13.0 * s_ui).text_color(hint_c))
        );
    }

    // Row B: Toolbar (`u=10..310, v=68`)
    let tx, ty = ctilt_project(tf, 10.0 + u_off, 68.0 + v_off);
    let t_alpha = stage_mask_alpha(tx + 140.0 * s_ui, ty + 14.0 * s_ui, mirror) * extra_fade;
    if t_alpha > 0.02 {
        let plus_svg = "<path fill=\"currentColor\" d=\"M8 2.5c.28 0 .5.22.5.5v4.5H13a.5.5 0 0 1 0 1H8.5V13a.5.5 0 0 1-1 0V8.5H3a.5.5 0 0 1 0-1h4.5V3c0-.28.22-.5.5-.5Z\"/>";
        let hand_svg = "<path d=\"M52.5 32.7V24.8a5 5 0 0 1 10 0V42a20.4 20.4 0 0 1-20.4 20.4H34.2M22.7 39.8L15.9 31.9a5.8 5.8 0 0 0-4.4-2h-.4a5.4 5.4 0 0 0-4.5 8.4l9.8 14.7A21.3 21.3 0 0 0 34.1 62.5M52.5 24.1v-7.8a5 5 0 0 0-9.9 0v13.5m0 0V10.7a5 5 0 0 0-10 0v17.7m0 0v-12.1a5 5 0 0 0-9.9 0v23.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

        out = out.child(
            kui_ui::div(ui)
                .absolute()
                .left(tx)
                .top(ty)
                .w(300.0 * s_ui)
                .h(28.0 * s_ui)
                .flex_row()
                .items_center()
                .justify_between()
                .opacity(t_alpha)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0 * s_ui)
                        .child(
                            kui_ui::div(ui)
                                .size(28.0 * s_ui)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui_ui::svg_el(ui, plus_svg, 16.0 * s_ui, 16.0, icon_c))
                        )
                        .child(
                            kui_ui::div(ui)
                                .h(28.0 * s_ui)
                                .px_pad(8.0 * s_ui)
                                .flex_row()
                                .items_center()
                                .gap(6.0 * s_ui)
                                .child(kui_ui::svg_el(ui, hand_svg, 15.0 * s_ui, 68.155, icon_c).flex_none())
                                .child(kui_ui::text_el(ui, mode_str).text_size(13.0 * s_ui).text_color(muted_c).whitespace_nowrap())
                                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0 * s_ui, faint_c).flex_none())
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0 * s_ui)
                        .child(
                            kui_ui::div(ui)
                                .size(28.0 * s_ui)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Mic, 15.0 * s_ui, icon_c))
                        )
                        .child(
                            kui_ui::div(ui)
                                .size(28.0 * s_ui)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0 * s_ui, faint_c))
                        )
                )
        );
    }

    // Row C: Tray footer (`Work in a folder` + `Connect apps` with Gmail, Slack, ClickUp)
    let fx_p, fy_p = ctilt_project(tf, 12.0 + u_off, 111.0 + v_off);
    let f_alpha = stage_mask_alpha(fx_p + 150.0 * s_ui, fy_p + 12.0 * s_ui, mirror) * extra_fade;
    if f_alpha > 0.02 {
        let chip_sz = 18.5 * s_ui;
        let folder_svg = "<path d=\"M11.2 15.4v15.4h44.7v-7a7 7 0 0 0-7-7H33.5l-3.9-5.9a5.6 5.6 0 0 0-4.6-2.5h-6.8a7 7 0 0 0-7 7Z\" fill=\"currentColor\"/>";
        let folder_front_svg = "<path d=\"M6.6 42.4c-1-5.3-1.6-7.9-.1-9.7l.3-.3c1.7-1.7 4.6-1.7 10.5-1.7h32.5c5.9 0 8.8 0 10.5 1.7l.3.3c1.5 1.8 1 4.4-.1 9.7-1.5 7.6-2.3 11.3-5.1 13.7l-.6.5c-3 2.1-7.2 2.1-15.7 2.1H28c-8.4 0-12.6 0-15.7-2.1l-.6-.5c-2.8-2.3-3.6-6.1-5.1-13.7Z\" fill=\"currentColor\"/>";
        let cu_top_svg = "<path fill=\"currentColor\" d=\"M24.95 15.33L8.63 29.39L1.1 20.59L25.04 0L48.81 20.59L41.19 29.3L24.95 15.33Z\"/>";
        let cu_bot_svg = "<path fill=\"currentColor\" d=\"M0 45.9L9.16 38.82C14.06 45.17 19.23 48.17 24.95 48.17C30.66 48.17 35.74 45.27 40.37 38.92L49.71 45.81C43.0 54.88 34.65 59.69 24.95 59.69C15.33 59.69 6.89 54.88 0 45.9Z\"/>";

        let folder_ic = kui_ui::div(ui)
            .size(15.0 * s_ui)
            .relative()
            .flex_none()
            .child(kui_ui::svg_el(ui, folder_svg, 15.0 * s_ui, 67.0, kui_ui::rgb(0x00a1ff)).absolute().left(0.0).top(0.0))
            .child(kui_ui::svg_el(ui, folder_front_svg, 15.0 * s_ui, 67.0, kui_ui::rgb(0x3cc7ff)).absolute().left(0.0).top(0.0));

        let clickup_tile = kui_ui::div(ui)
            .size(chip_sz)
            .rounded(4.5 * s_ui)
            .bg(tile_bg)
            .border_1()
            .border_color(tile_bdr)
            .flex_none()
            .relative()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::svg_el(ui, cu_bot_svg, 11.5 * s_ui, 60.0, kui_ui::rgb(0x7b68ee)).absolute().left((chip_sz - 11.5 * s_ui) * 0.5).top((chip_sz - 11.5 * s_ui) * 0.5))
            .child(kui_ui::svg_el(ui, cu_top_svg, 11.5 * s_ui, 60.0, kui_ui::rgb(0xff4081)).absolute().left((chip_sz - 11.5 * s_ui) * 0.5).top((chip_sz - 11.5 * s_ui) * 0.5));

        out = out.child(
            kui_ui::div(ui)
                .absolute()
                .left(fx_p)
                .top(fy_p)
                .w(296.0 * s_ui)
                .h(24.0 * s_ui)
                .flex_row()
                .items_center()
                .justify_between()
                .opacity(f_alpha)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0 * s_ui)
                        .child(folder_ic)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Work in a folder", "在文件夹中协作")).text_size(12.0 * s_ui).text_color(muted_c).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(7.0 * s_ui)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Connect apps", "连接应用")).text_size(12.0 * s_ui).text_color(muted_c).whitespace_nowrap())
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(3.5 * s_ui)
                                .child(kui::pro_app_tile(ui, "gmail", chip_sz).flex_none())
                                .child(kui::pro_app_tile(ui, "slack", chip_sz).flex_none())
                                .child(clickup_tile)
                        )
                )
        );
    }
    out
}

fn push_i64_str(buf: u8[..48]&, v: i64) {
    var n = v;
    if n < 0 { buf.push('-'); n = -n; }
    if n == 0 { buf.push('0'); return; }
    var rev: u8[..16] = [];
    while n > 0 {
        rev.push(('0' as i64 + (n % 10)) as u8);
        n = n / 10;
    }
    var i = rev.len - 1;
    while i >= 0 {
        buf.push(rev[i]);
        i -= 1;
    }
}

fn render(st: InspectComposer&, ui: kui_ui::Ui&) -> kui_ui::El {
    let dark = ui.dark_mode;
    let reduced = ui.reduced_motion;
    let now = kui_ui::now_secs();
    ensure_init(st, now);

    let base = kui_ui::eid_hash(st.id_str);
    let scene_id = kui_ui::eid_child(base, "scene");

    for ev in ui.events {
        match ev.kind {
            KeyDown => {
                let k = ui.event_key_name(ev);
                if k == "ArrowDown" || k == "ArrowRight" || k == "j" {
                    let cur = if st.pinned_target >= 0 { st.pinned_target } else { 0 };
                    st.pinned_target = (cur + 1) % 9;
                } else if k == "ArrowUp" || k == "ArrowLeft" || k == "k" {
                    let cur = if st.pinned_target >= 0 { st.pinned_target } else { 0 };
                    st.pinned_target = (cur + 8) % 9;
                } else if k == "Escape" {
                    st.pinned_target = -1;
                    st.manual_target = -1;
                    st.clock_start = now;
                } else if k == "Enter" || k == "Space" || k == " " {
                    st.playing = !st.playing;
                    st.clock_start = now;
                }
            },
            _ => {},
        }
    }

    let tf = ctilt_new(st.flat, st.mirror);
    let is_hov = ui.is_hovered(scene_id);
    if is_hov {
        let hb = ui.bounds_of(scene_id);
        if hb.size.width > 4.0 {
            let sx = ui.mouse_pos.x - hb.origin.x;
            let sy = ui.mouse_pos.y - hb.origin.y;
            let u, v = ctilt_unproject(tf, sx, sy);
            st.manual_target = hit_target_uv(u, v);
        }
    } else if st.manual_target >= 0 {
        st.manual_target = -1;
        if st.pinned_target < 0 { st.clock_start = now; }
    }

    st.press_slide.duration(if ui.is_pressed(scene_id) { 1.0 } else { 0.0 }, 0.10, reduced);
    if ui.was_clicked(scene_id) {
        let hit = st.manual_target;
        if hit >= 0 {
            if st.pinned_target == hit { st.pinned_target = -1; } else { st.pinned_target = hit; }
        } else {
            st.pinned_target = -1;
        }
    }

    let elapsed_ms = ((now - st.clock_start) * 1000.0) as i64;
    let interactive_override = if st.manual_target >= 0 { st.manual_target } else { st.pinned_target };
    var active_target_idx: i64 = 0;
    var reveal: f32 = 1.0;
    if interactive_override >= 0 {
        active_target_idx = interactive_override;
        reveal = 1.0;
    } else if reduced || !st.playing {
        active_target_idx = 0;
        reveal = 1.0;
    } else {
        let reg, rev = step_composer_timeline(st.playing, st.hold_ms, st.delay_ms, elapsed_ms);
        active_target_idx = region_index(reg);
        reveal = rev;
    }

    if !reduced && st.playing && interactive_override < 0 {
        ui.request_animation_frame();
    }

    let tb = composer_target_box(active_target_idx, st.mirror);
    let rb = tb.rb;
    st.fx_slide.duration(rb.fx, 0.24, reduced);
    st.fy_slide.duration(rb.fy, 0.24, reduced);
    st.fw_slide.duration(rb.fw, 0.24, reduced);
    st.fh_slide.duration(rb.fh, 0.24, reduced);
    st.pad_slide.duration(rb.pad_px, 0.22, reduced);
    st.gx_slide.duration(rb.guide_x, 0.24, reduced);
    st.gy0_slide.duration(rb.guide_y0, 0.24, reduced);
    st.gy1_slide.duration(rb.guide_y1, 0.24, reduced);

    let cur_fx = if reduced { rb.fx } else { slide_get(st.fx_slide, ui) };
    let cur_fy = if reduced { rb.fy } else { slide_get(st.fy_slide, ui) };
    let cur_fw = if reduced { rb.fw } else { slide_get(st.fw_slide, ui) };
    let cur_fh = if reduced { rb.fh } else { slide_get(st.fh_slide, ui) };
    let cur_pad = if reduced { rb.pad_px } else { slide_get(st.pad_slide, ui) };
    let cur_gx = if reduced { rb.guide_x } else { slide_get(st.gx_slide, ui) };
    let cur_gy0 = if reduced { rb.guide_y0 } else { slide_get(st.gy0_slide, ui) };
    let cur_gy1 = if reduced { rb.guide_y1 } else { slide_get(st.gy1_slide, ui) };
    let press_t = if reduced { 0.0 } else { slide_get(st.press_slide, ui) };

    let box_alpha = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.10) / 0.45)));
    let handle_alpha = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.24) / 0.45)));
    let guide_alpha = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.42) / 0.48)));

    let tray_c = if dark { kui_ui::rgb(0x141416) } else { kui_ui::rgb(0xf5f5f5) };
    let card_c = if dark { kui_ui::rgb(0x1c1c1f) } else { kgpui::white() };
    let bdr_c = if dark { kgpui::white().with_alpha(0.095) } else { kgpui::black().with_alpha(0.07) };
    let send_c = if dark { kgpui::white().with_alpha(0.085) } else { kgpui::black().with_alpha(0.06) };
    let blue_c = if dark { kui_ui::rgb(0x3b82f6) } else { kui_ui::rgb(0x0190fe) };
    let red_c = kui_ui::rgb(0xff3b30);
    let handle_fill = if dark { kui_ui::rgb(0x19191b) } else { kgpui::white() };
    let hatch_a: f32 = if dark { 0.30 } else { 0.26 };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 1) Faded predecessor composer shell above
    let above_u_off: f32 = if st.mirror { 16.0 } else { -16.0 };
    let above_v_off: f32 = -(142.0 + 20.0);
    paint_composer_shell(pb, dl, tf, above_u_off, above_v_off, 0.52, tray_c, card_c, bdr_c, send_c);

    // 2) Soft elevation shadow beneath foreground composer
    for si in 0..4 {
        let frac: f32 = si / 3.0;
        let sp = 2.0 + frac * 11.0;
        let a_sh = (if dark { 0.14 } else { 0.045 }) * (1.0 - frac * 0.65);
        build_proj_round_rect(pb, tf, 4.0 - sp, 10.0 - sp * 0.4, 316.0 + sp, 144.0 + sp, 16.0);
        pb.fill_into(dl, kgpui::black().with_alpha(a_sh));
    }

    // 3) Foreground composer tray + write card + circular send button
    paint_composer_shell(pb, dl, tf, 0.0, 0.0, 1.0, tray_c, card_c, bdr_c, send_c);

    // 4) `#0190fe` Selection box + diagonal padding hatch + inner dashed contour + 4 corner handles
    if box_alpha > 0.01 {
        let fr = cur_fx + cur_fw;
        let fb = cur_fy + cur_fh;
        let hcol = blue_c.with_alpha(hatch_a * box_alpha);
        let tint_c = blue_c.with_alpha(0.08 * box_alpha);

        build_proj_round_rect(pb, tf, cur_fx, cur_fy, fr, cur_fy + cur_pad, 0.0);
        pb.fill_into(dl, tint_c);
        build_proj_round_rect(pb, tf, cur_fx, fb - cur_pad, fr, fb, 0.0);
        pb.fill_into(dl, tint_c);
        build_proj_round_rect(pb, tf, cur_fx, cur_fy + cur_pad, cur_fx + cur_pad, fb - cur_pad, 0.0);
        pb.fill_into(dl, tint_c);
        build_proj_round_rect(pb, tf, fr - cur_pad, cur_fy + cur_pad, fr, fb - cur_pad, 0.0);
        pb.fill_into(dl, tint_c);

        draw_diag_hatch(pb, dl, tf, cur_fx, cur_fy, fr, cur_fy + cur_pad, 5.5, hcol);
        draw_diag_hatch(pb, dl, tf, cur_fx, fb - cur_pad, fr, fb, 5.5, hcol);
        draw_diag_hatch(pb, dl, tf, cur_fx, cur_fy + cur_pad, cur_fx + cur_pad, fb - cur_pad, 5.5, hcol);
        draw_diag_hatch(pb, dl, tf, fr - cur_pad, cur_fy + cur_pad, fr, fb - cur_pad, 5.5, hcol);

        draw_proj_dashed_rect(pb, dl, tf, cur_fx + cur_pad, cur_fy + cur_pad, fr - cur_pad, fb - cur_pad, blue_c.with_alpha(0.52 * box_alpha));

        stroke_proj_line(pb, dl, tf, cur_fx, cur_fy, fr, cur_fy, 1.4, blue_c.with_alpha(0.95 * box_alpha));
        stroke_proj_line(pb, dl, tf, fr, cur_fy, fr, fb, 1.4, blue_c.with_alpha(0.95 * box_alpha));
        stroke_proj_line(pb, dl, tf, fr, fb, cur_fx, fb, 1.4, blue_c.with_alpha(0.95 * box_alpha));
        stroke_proj_line(pb, dl, tf, cur_fx, fb, cur_fx, cur_fy, 1.4, blue_c.with_alpha(0.95 * box_alpha));

        if handle_alpha > 0.01 {
            let hu: f32[4] = [cur_fx, fr, cur_fx, fr];
            let hv: f32[4] = [cur_fy, cur_fy, fb, fb];
            for hi in 0..4 {
                let hx_c, hy_c = ctilt_project(tf, hu[hi], hv[hi]);
                pb.reset();
                pb.add_rect(hx_c - 3.0, hy_c - 3.0, 6.0, 6.0);
                pb.fill_into(dl, handle_fill.with_alpha(handle_alpha));
                pb.stroke_into(dl, 1.3, blue_c.with_alpha(handle_alpha));
            }
        }
    }

    // 5) `#ff3b30` Red vertical spacing guide
    if guide_alpha > 0.01 {
        let gcol = red_c.with_alpha(0.92 * guide_alpha);
        stroke_proj_line(pb, dl, tf, cur_gx, cur_gy0, cur_gx, cur_gy1, 1.35, gcol);
        stroke_proj_line(pb, dl, tf, cur_gx - 4.5, cur_gy0, cur_gx + 4.5, cur_gy0, 1.25, gcol);
        stroke_proj_line(pb, dl, tf, cur_gx - 4.5, cur_gy1, cur_gx + 4.5, cur_gy1, 1.25, gcol);
    }

    let main_msg = kui::tr(
        ui,
        "Ask the agents to ship the new pricing page",
        "让智能体团队构建并上线全新定价页面",
    );
    let above_msg = kui::tr(
        ui,
        "Summarize the pricing research for the team",
        "为团队整理五家竞品的定价调研结论",
    );
    let mode_str = kui::tr(ui, "Auto", "自动");

    var scene = kui_ui::div(ui)
        .id_u64(scene_id)
        .relative()
        .w(504.0)
        .h(404.0)
        .flex_none()
        .overflow_hidden()
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, 504.0, 404.0, dl.vertices).absolute().left(0.0).top(0.0));

    scene = append_composer_contents(scene, ui, above_msg, mode_str, tf, above_u_off, above_v_off, dark, st.mirror, 0.55);
    scene = append_composer_contents(scene, ui, main_msg, mode_str, tf, 0.0, 0.0, dark, st.mirror, 1.0);

    // ── Figma Inspection Pills ──
    let white_ink = kgpui::white();
    let tag_a = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.30) / 0.45)));
    let pad_a = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.38) / 0.45)));
    let dim_a = kui::pro_ease(max(0.0, min(1.0, (reveal - 0.48) / 0.45)));
    let cur_a = kui::pro_ease(max(0.0, min(1.0, reveal / 0.38)));

    let layer_svg = "<rect x=\"1.5\" y=\"2\" width=\"9\" height=\"3\" rx=\"1\" fill=\"currentColor\"/><rect x=\"1.5\" y=\"7\" width=\"6\" height=\"3\" rx=\"1\" fill=\"currentColor\"/>";
    let tag_u: f32 = if st.mirror {
        max(cur_fx, min(cur_fx + cur_fw - 68.0, cur_fx + 44.0))
    } else if cur_fy > 12.0 {
        cur_fx - 14.0
    } else {
        cur_fx
    };
    let _, tag_top_y = ctilt_project(tf, tag_u, cur_fy);
    let tag_x, _ = ctilt_project(tf, tag_u, cur_fy - 18.0);
    let tag_y = tag_top_y - 18.0 + press_t * 1.0;

    var tag_buf: u8[..48] = [];
    if tb.has_sub_tag {
        tag_buf.append(kui::tr(ui, tb.tag_en, tb.tag_zh));
    } else {
        tag_buf.append(region_label(ui, tb.region));
    }
    if st.pinned_target >= 0 {
        tag_buf.append(" •");
    }

    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(tag_x)
            .top(tag_y)
            .h(15.0)
            .px_pad(5.0)
            .rounded(3.0)
            .bg(blue_c)
            .flex_row()
            .items_center()
            .gap(3.0)
            .opacity(tag_a * stage_mask_alpha(tag_x + 24.0, tag_y + 7.0, st.mirror))
            .child(kui_ui::svg_el(ui, layer_svg, 9.0, 12.0, white_ink).flex_none())
            .child(kui_ui::text_el(ui, tag_buf[..]).text_size(9.0).text_color(white_ink).whitespace_nowrap())
    );

    var pad_num: u8[..48] = [];
    push_i64_str(pad_num, (cur_pad + 0.5) as i64);

    if cur_fw >= 88.0 {
        let pt_x, pt_edge_y = ctilt_project(tf, cur_fx + cur_fw * 0.48, cur_fy);
        let pt_y = pt_edge_y - 6.5;
        scene = scene.child(
            kui_ui::div(ui)
                .absolute()
                .left(pt_x)
                .top(pt_y)
                .h(13.0)
                .px_pad(3.5)
                .rounded(3.0)
                .bg(blue_c)
                .flex_row()
                .items_center()
                .justify_center()
                .opacity(pad_a * stage_mask_alpha(pt_x, pt_y + 6.0, st.mirror))
                .child(kui_ui::text_el(ui, pad_num[..]).text_size(8.5).text_color(white_ink).whitespace_nowrap())
        );
    }

    let pad_side_u = if st.mirror { cur_fx + cur_fw + 5.0 } else { cur_fx - 20.0 };
    let ps_x, ps_mid_y = ctilt_project(tf, pad_side_u, cur_fy + cur_fh * 0.5);
    let ps_y = ps_mid_y - 6.5;
    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(ps_x)
            .top(ps_y)
            .h(13.0)
            .px_pad(3.5)
            .rounded(3.0)
            .bg(blue_c)
            .flex_row()
            .items_center()
            .justify_center()
            .opacity(pad_a * stage_mask_alpha(ps_x + 12.0, ps_y + 6.0, st.mirror))
            .child(kui_ui::text_el(ui, pad_num[..]).text_size(8.5).text_color(white_ink).whitespace_nowrap())
    );

    let red_u = if !st.mirror && cur_gx < 30.0 { cur_gx - 42.0 } else { cur_gx + 6.0 };
    let rx, r_mid_y = ctilt_project(tf, red_u, (cur_gy0 + cur_gy1) * 0.5);
    let ry = r_mid_y - 6.5;
    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(rx)
            .top(ry)
            .h(13.0)
            .px_pad(4.0)
            .rounded(3.0)
            .bg(red_c)
            .flex_row()
            .items_center()
            .justify_center()
            .opacity(dim_a * stage_mask_alpha(rx + 14.0, ry + 6.0, st.mirror))
            .child(kui_ui::text_el(ui, rb.gap_label).text_size(8.5).text_color(white_ink).whitespace_nowrap())
    );

    let size_u: f32 = if cur_fy < 10.0 && cur_fw > 200.0 {
        148.0
    } else if st.mirror {
        max(cur_fx, cur_fx + cur_fw - 96.0)
    } else {
        cur_fx + max(0.0, cur_fw - 96.0)
    };
    let size_base_v: f32 = if (cur_fy + cur_fh) >= 96.0 && (cur_fy + cur_fh) < 136.0 { 142.0 } else { cur_fy + cur_fh };
    let sz_x, sz_bot_y = ctilt_project(tf, size_u, size_base_v);
    let sz_y = sz_bot_y + 6.0;
    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(sz_x)
            .top(sz_y)
            .h(15.0)
            .px_pad(5.0)
            .rounded(3.0)
            .bg(blue_c)
            .flex_row()
            .items_center()
            .gap(4.0)
            .opacity(dim_a * stage_mask_alpha(sz_x + 25.0, sz_y, st.mirror))
            .child(kui_ui::text_el(ui, rb.dim_prefix).text_size(9.0).text_color(white_ink.with_alpha(0.76)).whitespace_nowrap())
            .child(kui_ui::text_el(ui, rb.dim_px).text_size(9.0).text_color(white_ink).whitespace_nowrap())
    );

    // Hand cursor
    let cur_u = if cur_fw > 200.0 { 196.0 } else { cur_fx + cur_fw * 0.68 };
    let cx_p, cy_p = ctilt_project(tf, cur_u, cur_fy + cur_fh - 16.0 + press_t * 1.5);
    let cur_slide = (1.0 - cur_a) * 6.0;
    let hand_fill_svg = "<path d=\"M9 11V4.5a1.5 1.5 0 0 1 3 0V10m0-1.5a1.5 1.5 0 0 1 3 0V11m0-1a1.5 1.5 0 0 1 3 0v1.5m0 0a1.5 1.5 0 0 1 3 0V15a7 7 0 0 1-7 7h-1.2a6 6 0 0 1-4.6-2.2L4.6 16.4a1.6 1.6 0 0 1 2.4-2.1L9 16V11\" fill=\"currentColor\"/>";
    let hand_stroke_svg = "<path d=\"M9 11V4.5a1.5 1.5 0 0 1 3 0V10m0-1.5a1.5 1.5 0 0 1 3 0V11m0-1a1.5 1.5 0 0 1 3 0v1.5m0 0a1.5 1.5 0 0 1 3 0V15a7 7 0 0 1-7 7h-1.2a6 6 0 0 1-4.6-2.2L4.6 16.4a1.6 1.6 0 0 1 2.4-2.1L9 16V11\" stroke=\"currentColor\" stroke-width=\"1.45\" stroke-linejoin=\"round\"/>";

    scene = scene.child(
        kui_ui::div(ui)
            .absolute()
            .left(cx_p + cur_slide)
            .top(cy_p + cur_slide)
            .size(19.0)
            .opacity(cur_a * stage_mask_alpha(cx_p, cy_p, st.mirror))
            .child(kui_ui::svg_el(ui, hand_fill_svg, 19.0, 24.0, kgpui::white()).absolute().left(0.0).top(0.0))
            .child(kui_ui::svg_el(ui, hand_stroke_svg, 19.0, 24.0, kui_ui::rgb(0x111111)).absolute().left(0.0).top(0.0))
    );

    // Soft top / left / bottom edge dissolve matching mirrored `stage_mask_alpha`
    let fade_bg = if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) };
    scene = scene
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(0.0)
                .w(504.0)
                .h(72.0)
                .bg_gradient(fade_bg, fade_bg.with_alpha(0.0), 1.5708)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .bottom(0.0)
                .w(504.0)
                .h(84.0)
                .bg_gradient(fade_bg.with_alpha(0.0), fade_bg, 1.5708)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(0.0)
                .w(108.0)
                .h(404.0)
                .bg_gradient(fade_bg, fade_bg.with_alpha(0.0), 0.0)
        );

    let a11y = kui::tr(
        ui,
        "Design-tool pixel inspection of a tilted AI chat composer",
        "三维透视倾斜 AI 对话输入框的像素间距检视场景",
    );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Image)
        .aria_label(a11y)
        .w_full()
        .min_h(404.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(scene)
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
        .child(render(g_inspect_comp, ui))
}
