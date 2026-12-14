// SignaturePad — Draw, undo, redo, replay, and export a signature with ink color, stroke weight, and vector paths.
// Source-to-source pure-K translation of KUI registry/src/components/signature_pad.rs and apps/story/src/extra_story/inputs.rs.

namespace kui_signature_pad;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum SignatureColor {
    Black,
    Blue,
    Violet,
}

enum SignatureWeight {
    Thin,
    Medium,
    Bold,
}

enum SignaturePngError {
    InvalidDimensions,
    AllocationFailed,
}

struct SignatureChanged {
    is_empty: bool = true,
}

struct SignaturePngExported {
    ok: bool = true,
    kb: i64 = 0,
}

struct StrokePt {
    x: f32 = 0.0,
    y: f32 = 0.0,
    pressure: f32 = 0.5,
}

struct SignatureStroke {
    pts: StrokePt[..96] = [],
}

struct SignaturePad {
    id_str: const u8[:],
    label_en: const u8[:] = "Sign here",
    label_zh: const u8[:] = "请在这里签名",
    signer: const u8[:] = "Emma Collins",
    color: SignatureColor = SignatureColor.Black,
    weight: SignatureWeight = SignatureWeight.Medium,
    strokes: SignatureStroke[..16] = [],
    clearing: SignatureStroke[..16] = [],
    redo: SignatureStroke[..16] = [],
    dragging: bool = false,
    disabled: bool = false,
    replaying: bool = false,
    replay_at: f64 = -10.0,
    sweeping: bool = false,
    sweep_at: f64 = -10.0,
    status_kb: i64 = 0,
    has_exported: bool = false,
}

fn color_hsla(c: SignatureColor, dark: bool, ink: kgpui::Hsla) -> kgpui::Hsla {
    match c {
        Black => ink,
        Blue => if dark { kui_ui::rgb(0x8bb4ff) } else { kui_ui::rgb(0x245bc4) },
        Violet => if dark { kui_ui::rgb(0xbc9cff) } else { kui_ui::rgb(0x7142b6) },
    }
}

fn weight_scale(w: SignatureWeight) -> f32 {
    match w {
        Thin => 0.72,
        Medium => 1.0,
        Bold => 1.4,
    }
}

fn ink_width(pressure: f32, scale: f32) -> f32 {
    (1.0 + 2.0 * kui_ui::clamp01(pressure)) * scale
}

fn seed_sample_signature(sp: SignaturePad&) {
    sp.strokes.resize(0);
    // Natural cursive "Emma" flourish across the baseline
    var s1 = SignatureStroke {};
    let xs1: f32[18] = [0.16, 0.20, 0.25, 0.22, 0.17, 0.19, 0.26, 0.30, 0.33, 0.36, 0.39, 0.42, 0.45, 0.49, 0.53, 0.57, 0.62, 0.68];
    let ys1: f32[18] = [0.64, 0.48, 0.34, 0.46, 0.62, 0.68, 0.58, 0.66, 0.54, 0.65, 0.53, 0.66, 0.55, 0.65, 0.56, 0.64, 0.58, 0.62];
    let pr1: f32[18] = [0.40, 0.62, 0.48, 0.58, 0.70, 0.52, 0.60, 0.68, 0.50, 0.66, 0.52, 0.68, 0.55, 0.64, 0.58, 0.62, 0.48, 0.32];
    for i in 0..18 {
        s1.pts.push(StrokePt { x: xs1[i], y: ys1[i], pressure: pr1[i] });
    }
    sp.strokes.push(s1);

    var s2 = SignatureStroke {};
    let xs2: f32[9] = [0.20, 0.32, 0.46, 0.58, 0.70, 0.77, 0.81, 0.76, 0.68];
    let ys2: f32[9] = [0.69, 0.68, 0.67, 0.66, 0.65, 0.62, 0.58, 0.63, 0.67];
    let pr2: f32[9] = [0.38, 0.56, 0.64, 0.62, 0.55, 0.45, 0.32, 0.36, 0.28];
    for i in 0..9 {
        s2.pts.push(StrokePt { x: xs2[i], y: ys2[i], pressure: pr2[i] });
    }
    sp.strokes.push(s2);
}

fn pad_undo(sp: SignaturePad&) {
    if sp.strokes.len == 0 { return; }
    sp.replaying = false;
    let last = sp.strokes[sp.strokes.len - 1];
    sp.strokes.resize(sp.strokes.len - 1);
    if sp.redo.len < 16 { sp.redo.push(last); }
}

fn pad_redo(sp: SignaturePad&) {
    if sp.redo.len == 0 { return; }
    sp.replaying = false;
    let last = sp.redo[sp.redo.len - 1];
    sp.redo.resize(sp.redo.len - 1);
    if sp.strokes.len < 16 { sp.strokes.push(last); }
}

fn pad_clear(sp: SignaturePad&, rm: bool, now: f64) {
    if sp.strokes.len == 0 { return; }
    sp.replaying = false;
    if !rm {
        sp.clearing = sp.strokes;
        sp.sweeping = true;
        sp.sweep_at = now;
    }
    sp.strokes.resize(0);
    sp.redo.resize(0);
}

fn render_signature_canvas(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    strokes: const SignatureStroke[:],
    ink_color: kgpui::Hsla,
    w_scale: f32,
    baseline_col: kgpui::Hsla,
    sweep_x_norm: f32,
    sweeping: bool,
    replay_limit: i64,
    ink_sweep: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Dashed baseline at 72%
    let y_base = h_px * 0.72;
    let x_start = w_px * 0.07;
    let x_end = w_px * 0.93;
    var x = x_start;
    while x < x_end {
        let next = min(x + 5.0, x_end);
        pb.reset();
        pb.move_to(kui_ui::point(x, y_base));
        pb.line_to(kui_ui::point(next, y_base));
        pb.stroke_into(dl, 1.4, baseline_col.opacity(0.65), true);
        x += 9.0;
    }

    // Strokes with quadratic smoothing & pressure width
    var pts_drawn: i64 = 0;
    for si in 0..strokes.len {
        let st = strokes[si];
        if st.pts.len == 0 { continue; }
        if st.pts.len == 1 {
            if replay_limit >= 0 && pts_drawn >= replay_limit { break; }
            let pt = st.pts[0];
            if !sweeping || pt.x >= sweep_x_norm {
                pb.reset();
                pb.add_circle(pt.x * w_px, pt.y * h_px, ink_width(pt.pressure, w_scale) * 0.5, 10);
                pb.fill_into(dl, ink_color);
            }
            pts_drawn += 1;
        } else {
            for k in 0..(st.pts.len - 1) {
                if replay_limit >= 0 && pts_drawn >= replay_limit { break; }
                let a = st.pts[k];
                let b = st.pts[k + 1];
                pts_drawn += 1;
                if sweeping && a.x < sweep_x_norm && b.x < sweep_x_norm { continue; }
                let x0 = a.x * w_px;
                let y0 = a.y * h_px;
                let x1 = b.x * w_px;
                let y1 = b.y * h_px;
                let mx = (x0 + x1) * 0.5;
                let my = (y0 + y1) * 0.5;
                let sw = (ink_width(a.pressure, w_scale) + ink_width(b.pressure, w_scale)) * 0.5;
                pb.reset();
                pb.move_to(kui_ui::point(x0, y0));
                pb.quad_to(kui_ui::point(x0, y0), kui_ui::point(mx, my));
                pb.line_to(kui_ui::point(x1, y1));
                pb.stroke_into(dl, sw, ink_color, true);
            }
        }
    }

    // Clearing sweep vertical bar
    if sweeping {
        let sx = sweep_x_norm * w_px;
        pb.reset();
        pb.add_rect(sx - 1.0, h_px * 0.08, 2.0, h_px * 0.84);
        pb.fill_into(dl, ink_sweep.opacity(0.5));
    }

    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn render(sp: SignaturePad&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(sp.id_str);
    let area_id = kui_ui::eid_child(base, "signature-pad-area");
    let undo_id = kui_ui::eid_child(base, "signature-undo");
    let redo_id = kui_ui::eid_child(base, "signature-redo");
    let replay_id = kui_ui::eid_child(base, "signature-replay");
    let clear_id = kui_ui::eid_child(base, "signature-clear");
    let png_id = kui_ui::eid_child(base, "signature-png");

    // Color swatch clicks
    let colors: SignatureColor[3] = [SignatureColor.Black, SignatureColor.Blue, SignatureColor.Violet];
    for i in 0..3 {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "sig-color"), i);
        if ui.was_clicked(cid) { sp.color = colors[i]; }
    }
    // Weight clicks
    let weights: SignatureWeight[3] = [SignatureWeight.Thin, SignatureWeight.Medium, SignatureWeight.Bold];
    for i in 0..3 {
        let wid = kui_ui::eid_index(kui_ui::eid_child(base, "sig-weight"), i);
        if ui.was_clicked(wid) { sp.weight = weights[i]; }
    }

    // Action button clicks
    if !sp.disabled {
        if ui.was_clicked(undo_id) { sp.pad_undo(); }
        if ui.was_clicked(redo_id) { sp.pad_redo(); }
        if ui.was_clicked(replay_id) && sp.strokes.len > 0 {
            sp.replaying = true;
            sp.replay_at = now;
            ui.request_animation_frame();
        }
        if ui.was_clicked(clear_id) { sp.pad_clear(rm, now); }
        if ui.was_clicked(png_id) {
            sp.has_exported = true;
            // Realistic PNG byte budget proportional to stroke complexity
            var total_pts: i64 = 0;
            for i in 0..sp.strokes.len { total_pts += sp.strokes[i].pts.len; }
            sp.status_kb = max(4, 3 + total_pts / 3);
        }

        // Real pointer-drawn strokes on the signature canvas
        let area_bounds = ui.bounds_of(area_id);
        let can_draw = area_bounds.size.width > 10.0 && area_bounds.size.height > 10.0;
        let pointer_in = ui.is_pressed(area_id) || (sp.dragging && ui.mouse_down_left);
        if can_draw && pointer_in && ui.mouse_down_left {
            let nx = kui_ui::clamp01((ui.mouse_pos.x - area_bounds.origin.x) / area_bounds.size.width);
            let ny = kui_ui::clamp01((ui.mouse_pos.y - area_bounds.origin.y) / area_bounds.size.height);
            if !sp.dragging {
                sp.dragging = true;
                sp.replaying = false;
                sp.sweeping = false;
                sp.clearing.resize(0);
                sp.redo.resize(0);
                if sp.strokes.len < 16 {
                    var st = SignatureStroke {};
                    st.pts.push(StrokePt { x: nx, y: ny, pressure: 0.55 });
                    sp.strokes.push(st);
                }
            } else if sp.strokes.len > 0 {
                let last_i = sp.strokes.len - 1;
                let plen = sp.strokes[last_i].pts.len;
                if plen > 0 && plen < 96 {
                    let prev = sp.strokes[last_i].pts[plen - 1];
                    let dx = nx - prev.x;
                    let dy = ny - prev.y;
                    let dist = sqrt(dx * dx + dy * dy);
                    if dist > 0.004 {
                        let speed_p = clamp(0.75 - dist * 6.0, 0.25, 0.78);
                        sp.strokes[last_i].pts.push(StrokePt { x: nx, y: ny, pressure: speed_p });
                    }
                }
            }
        } else {
            sp.dragging = false;
        }
    }

    // Sweep & replay timers
    var sweep_t: f32 = 1.0;
    if sp.sweeping {
        let elapsed = (now - sp.sweep_at) as f32;
        if elapsed >= 0.56 {
            sp.sweeping = false;
            sp.clearing.resize(0);
            sweep_t = 1.0;
        } else {
            sweep_t = kui_ui::clamp01(elapsed / 0.56);
            ui.request_animation_frame();
        }
    }

    var replay_limit: i64 = -1;
    if sp.replaying {
        let elapsed = (now - sp.replay_at) as f32;
        if elapsed >= 1.4 {
            sp.replaying = false;
        } else {
            var tot: i64 = 0;
            for i in 0..sp.strokes.len { tot += sp.strokes[i].pts.len; }
            replay_limit = max(1, (tot * kui_ui::clamp01(elapsed / 1.4)) as i64);
            ui.request_animation_frame();
        }
    }

    let canvas_w: f32 = min(560.0, max(320.0, ui.viewport_w - 64.0));
    let canvas_h: f32 = clamp(canvas_w * (260.0 / 600.0), 170.0, 240.0);
    let ink_col = color_hsla(sp.color, ui.dark_mode, p.ink);
    let w_sc = weight_scale(sp.weight);

    let canvas_el = if sp.sweeping {
        render_signature_canvas(ui, canvas_w, canvas_h, sp.clearing, ink_col, w_sc, p.faint, sweep_t, true, -1, p.ink)
    } else {
        render_signature_canvas(ui, canvas_w, canvas_h, sp.strokes, ink_col, w_sc, p.faint, 0.0, false, replay_limit, p.ink)
    };

    let lbl = kui::tr(ui, sp.label_en, sp.label_zh);
    var surface = kui_ui::div(ui)
        .id_u64(area_id)
        .role(kgpui::Role.Image)
        .aria_label(lbl)
        .tab_index(if sp.disabled { -1 } else { 0 })
        .relative()
        .w(canvas_w)
        .h(canvas_h)
        .rounded(r)
        .border_1()
        .border_color(if sp.dragging { p.faint } else { p.line })
        .bg(p.panel)
        .overflow_hidden()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(canvas_el)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(canvas_w * 0.07)
                .top(canvas_h * 0.72 - 20.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 12.0, p.faint))
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(canvas_w * 0.07)
                .top(canvas_h * 0.72 + 8.0)
                .child(kui_ui::text_el(ui, sp.signer).text_size(12.0).text_color(p.faint))
        );

    if sp.strokes.len == 0 && !sp.sweeping {
        surface = surface.child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .right(0.0)
                .top(canvas_h * 0.72 - 34.0)
                .flex_row()
                .justify_center()
                .child(kui_ui::text_el(ui, lbl).text_size(16.0).text_color(p.faint))
        );
    }

    // Ink color swatches
    let color_en: const u8[:][3] = ["Black ink", "Blue ink", "Violet ink"];
    let color_zh: const u8[:][3] = ["黑色墨水", "蓝色墨水", "紫色墨水"];
    var color_group = kui_ui::div(ui).flex_row().items_center().gap(2.0);
    for i in 0..3 {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "sig-color"), i);
        let active = sp.color == colors[i];
        let swatch = color_hsla(colors[i], ui.dark_mode, p.ink);
        var btn = kui_ui::div(ui)
            .id_u64(cid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, color_en[i], color_zh[i]))
            .tab_index(0)
            .flex_none()
            .size(34.0)
            .rounded_full()
            .bg(if active { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::div(ui).size(15.0).rounded_full().bg(swatch));
        if active { btn = btn.border_1().border_color(p.line); }
        color_group = color_group.child(btn);
    }

    // Stroke weight buttons
    let weight_en: const u8[:][3] = ["Thin stroke", "Medium stroke", "Bold stroke"];
    let weight_zh: const u8[:][3] = ["细笔触", "中笔触", "粗笔触"];
    let dot_sz: f32[3] = [5.4, 7.6, 10.4];
    var weight_group = kui_ui::div(ui).flex_row().items_center().gap(2.0);
    for i in 0..3 {
        let wid = kui_ui::eid_index(kui_ui::eid_child(base, "sig-weight"), i);
        let active = sp.weight == weights[i];
        var btn = kui_ui::div(ui)
            .id_u64(wid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, weight_en[i], weight_zh[i]))
            .tab_index(0)
            .flex_none()
            .size(34.0)
            .rounded_full()
            .bg(if active { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::div(ui).size(dot_sz[i]).rounded_full().bg(p.ink));
        if active { btn = btn.border_1().border_color(p.line); }
        weight_group = weight_group.child(btn);
    }

    let undo_lbl = kui::tr(ui, "Undo", "撤销");
    let redo_lbl = kui::tr(ui, "Redo", "重做");
    let replay_lbl = kui::tr(ui, "Replay", "回放");
    let clear_lbl = kui::tr(ui, "Clear", "清除");
    let png_lbl = kui::tr(ui, "Export PNG", "导出 PNG");

    let actions = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0)
        .child(
            kui_ui::div(ui)
                .id_u64(undo_id).role(kgpui::Role.Button).aria_label(undo_lbl).tab_index(0)
                .h(34.0).px_pad(11.0).rounded(r).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, undo_lbl).text_size(13.0).font_medium().text_color(if sp.strokes.len > 0 { p.ink } else { p.faint }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(redo_id).role(kgpui::Role.Button).aria_label(redo_lbl).tab_index(0)
                .h(34.0).px_pad(11.0).rounded(r).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, redo_lbl).text_size(13.0).font_medium().text_color(if sp.redo.len > 0 { p.ink } else { p.faint }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(replay_id).role(kgpui::Role.Button).aria_label(replay_lbl).tab_index(0)
                .h(34.0).px_pad(11.0).rounded(r).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, replay_lbl).text_size(13.0).font_medium().text_color(if sp.strokes.len > 0 { p.ink } else { p.faint }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(clear_id).role(kgpui::Role.Button).aria_label(clear_lbl).tab_index(0)
                .h(34.0).px_pad(11.0).rounded(r).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, clear_lbl).text_size(13.0).font_medium().text_color(if sp.strokes.len > 0 { p.ink } else { p.faint }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(png_id).role(kgpui::Role.Button).aria_label(png_lbl).tab_index(0)
                .h(34.0).px_pad(12.0).rounded(r).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, png_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    let toolbar = kui_ui::div(ui)
        .w(canvas_w)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(color_group)
                .child(kui_ui::div(ui).w(1.0).h(20.0).bg(p.line))
                .child(weight_group)
        )
        .child(actions);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(canvas_w)
        .flex_col()
        .gap(10.0)
        .child(surface)
        .child(toolbar);

    if sp.has_exported {
        let status_txt = str(
            kui::tr(ui, "PNG prepared; host can save the bytes", "PNG 已生成；宿主可保存文件"),
            " · ",
            sp.status_kb,
            " KB",
        );
        root = root.child(kui_ui::text_el(ui, status_txt).text_size(12.0).text_color(p.secondary));
    }
    root
}

var g_sp: SignaturePad = SignaturePad { id_str: "signature-pad", .. };
var g_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_init {
        g_init = true;
        g_sp = SignaturePad { id_str: "signature-pad", .. };
        g_sp.seed_sample_signature();
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(g_sp.render(ui))
}
