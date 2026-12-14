// ScrubInput — Compact numeric input with horizontal drag-to-scrub, arithmetic expressions, unit cycling, and live canvas artboard.
// Source-to-source pure-K translation of KUI registry/src/components/scrub_input.rs and apps/story/src/extra_story/inputs.rs.

namespace kui_scrub_input;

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
import primitives.editor;

struct ScrubChanged {
    value: f64 = 0.0,
}

struct ScrubCommitted {
    value: f64 = 0.0,
}

struct ScrubUnitChanged {
    unit: const u8[:] = "",
}

struct ScrubInput {
    id_str: const u8[:],
    label_en: const u8[:] = "",
    label_zh: const u8[:] = "",
    unit_idx: i64 = 0,
    unit_count: i64 = 1,
    unit0: const u8[:] = "px",
    unit1: const u8[:] = "%",
    min_val: f64 = 0.0,
    max_val: f64 = 100.0,
    step: f64 = 1.0,
    value: f64 = 50.0,
    default_value: f64 = 50.0,
    editor: kui::Editor = kui::Editor { id: 0, .. },
    dragging: bool = false,
    drag_prev_x: f32 = 0.0,
    drag_raw: f64 = 0.0,
    drag_factor: f64 = 1.0,
    strain_px: f32 = 0.0,
    wrap: bool = false,
    disabled: bool = false,
}

struct ExprParser {
    text: const u8[:],
    i: i64 = 0,
    depth: i64 = 0,
}

fn ws(ep: ExprParser&) {
    while ep.i < ep.text.len && (ep.text[ep.i] == ' ' || ep.text[ep.i] == '\t') {
        ep.i += 1;
    }
}

fn eat(ep: ExprParser&, c: u8) -> bool {
    ep.ws();
    if ep.i < ep.text.len && ep.text[ep.i] == c {
        ep.i += 1;
        return true;
    }
    false
}

fn parse_num(ep: ExprParser&) -> f64, bool {
    ep.ws();
    var digits: i64 = 0;
    var int_p: f64 = 0.0;
    var frac_p: f64 = 0.0;
    var frac_d: f64 = 1.0;
    var in_frac = false;
    while ep.i < ep.text.len {
        let ch = ep.text[ep.i];
        if ch >= '0' && ch <= '9' {
            digits += 1;
            if in_frac {
                frac_d *= 10.0;
                frac_p += (ch - '0') / frac_d;
            } else {
                int_p = int_p * 10.0 + (ch - '0');
            }
            ep.i += 1;
        } else if ch == '.' || ch == ',' {
            if in_frac { return 0.0, false; }
            in_frac = true;
            ep.i += 1;
        } else {
            break;
        }
    }
    if digits == 0 { return 0.0, false; }
    return int_p + frac_p, true;
}

recursive fn parse_expr_rec(ep: ExprParser&) -> f64, bool {
    let v, ok = parse_term_rec(ep);
    if !ok { return 0.0, false; }
    var acc = v;
    while true {
        if ep.eat('+') {
            let rhs, ok2 = parse_term_rec(ep);
            if !ok2 { return 0.0, false; }
            acc += rhs;
        } else if ep.eat('-') {
            let rhs, ok2 = parse_term_rec(ep);
            if !ok2 { return 0.0, false; }
            acc -= rhs;
        } else {
            return acc, true;
        }
    }
    return acc, true;
}

recursive fn parse_term_rec(ep: ExprParser&) -> f64, bool {
    let v, ok = parse_atom_rec(ep);
    if !ok { return 0.0, false; }
    var acc = v;
    while true {
        if ep.eat('*') {
            let rhs, ok2 = parse_atom_rec(ep);
            if !ok2 { return 0.0, false; }
            acc *= rhs;
        } else if ep.eat('/') {
            let rhs, ok2 = parse_atom_rec(ep);
            if !ok2 || abs(rhs) < 0.0000001 { return 0.0, false; }
            acc /= rhs;
        } else {
            return acc, true;
        }
    }
    return acc, true;
}

recursive fn parse_atom_rec(ep: ExprParser&) -> f64, bool {
    if ep.depth > 16 { return 0.0, false; }
    if ep.eat('+') {
        ep.depth += 1;
        let v, ok = parse_atom_rec(ep);
        ep.depth -= 1;
        return v, ok;
    }
    if ep.eat('-') {
        ep.depth += 1;
        let v, ok = parse_atom_rec(ep);
        ep.depth -= 1;
        return -v, ok;
    }
    if ep.eat('(') {
        ep.depth += 1;
        let v, ok = parse_expr_rec(ep);
        ep.depth -= 1;
        if !ok || !ep.eat(')') { return 0.0, false; }
        return v, true;
    }
    parse_num(ep)
}

fn parse_expression(text: const u8[:]) -> f64, bool {
    if text.len == 0 || text.len > 128 { return 0.0, false; }
    var ep = ExprParser { text: text, i: 0, depth: 0 };
    let v, ok = parse_expr_rec(ep);
    if !ok { return 0.0, false; }
    ep.ws();
    if ep.i != text.len || !is_finite(v) { return 0.0, false; }
    return v, true;
}

fn format_scrub_val(v: f64) -> u8[..24] {
    var out: u8[..24] = [];
    let r = round(v);
    if abs(v - r) < 0.001 {
        format(out, r as i64);
    } else {
        let t = round(v * 10.0) as i64;
        let neg = t < 0;
        let a = if neg { -t } else { t };
        if neg { out.push('-'); }
        format(out, a / 10, ".", a % 10);
    }
    out
}

fn current_unit(si: const ScrubInput&) -> const u8[:] {
    if si.unit_idx == 1 && si.unit_count > 1 { return si.unit1; }
    si.unit0
}

fn set_at_step(si: ScrubInput&, raw: f64, step: f64) -> bool {
    if !is_finite(raw) { return false; }
    var v = raw;
    let span = si.max_val - si.min_val;
    if si.wrap && span > 0.0 {
        while v < si.min_val { v += span; }
        while v >= si.max_val { v -= span; }
    } else {
        v = clamp(v, si.min_val, si.max_val);
    }
    let st = if step > 0.0 { step } else { 1.0 };
    var snapped = clamp(si.min_val + round((v - si.min_val) / st) * st, si.min_val, si.max_val);
    if si.wrap && span > 0.0 && snapped >= si.max_val {
        snapped = si.min_val;
    }
    snapped = round(snapped * 100000000.0) / 100000000.0;
    let changed = abs(snapped - si.value) > 0.0000001;
    si.value = snapped;
    si.editor.set_text(format_scrub_val(snapped));
    changed
}

fn make_scrub(id_str: const u8[:], en: const u8[:], zh: const u8[:], lo: f64, hi: f64, step: f64, val: f64, u0: const u8[:], wrap: bool = false, u1: const u8[:] = "", ucount: i64 = 1) -> ScrubInput {
    var si = ScrubInput {
        id_str: id_str,
        label_en: en,
        label_zh: zh,
        unit0: u0,
        unit1: u1,
        unit_count: ucount,
        min_val: lo,
        max_val: hi,
        step: step,
        value: clamp(val, lo, hi),
        default_value: clamp(val, lo, hi),
        editor: kui::editor_new(str(id_str, "-ed"), kui::InputMode.Single, ""),
        wrap: wrap,
        ..
    };
    si.editor.set_text(format_scrub_val(si.value));
    si
}

fn render(si: ScrubInput&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(si.id_str);
    let handle_id = kui_ui::eid_child(base, "scrub-handle");
    let unit_id = kui_ui::eid_child(base, "scrub-unit");
    var changed = false;

    // Unit cycling click
    if !si.disabled && si.unit_count > 1 && ui.was_clicked(unit_id) {
        si.unit_idx = (si.unit_idx + 1) % si.unit_count;
    }

    // Horizontal drag-to-scrub on label handle
    if !si.disabled {
        if ui.double_clicked_eid == handle_id {
            if si.set_at_step(si.default_value, si.step) { changed = true; }
        }
        let pressing = ui.is_pressed(handle_id) || (si.dragging && ui.mouse_down_left);
        if pressing && ui.mouse_down_left {
            if !si.dragging {
                si.dragging = true;
                si.drag_prev_x = ui.mouse_pos.x;
                si.drag_raw = si.value;
                si.drag_factor = 1.0;
            } else {
                let dx = ui.mouse_pos.x - si.drag_prev_x;
                if abs(dx) > 0.1 {
                    var factor: f64 = 1.0;
                    for ev in ui.events {
                        if ev.shift { factor = 10.0; }
                        else if ev.alt { factor = 0.1; }
                    }
                    si.drag_factor = factor;
                    si.drag_raw = si.drag_raw + dx * si.step * factor * 0.5;
                    si.drag_prev_x = ui.mouse_pos.x;
                    if !si.wrap {
                        let over = (si.drag_raw - clamp(si.drag_raw, si.min_val, si.max_val)) / si.step;
                        if abs(over) > 0.01 {
                            let sgn: f32 = if over > 0.0 { 1.0 } else { -1.0 };
                            si.strain_px = sgn * min(10.0, (abs(over) * 0.8) as f32);
                        } else {
                            si.strain_px = 0.0;
                        }
                    }
                    if si.set_at_step(si.drag_raw, si.step * factor) { changed = true; }
                }
            }
        } else {
            if si.dragging {
                si.dragging = false;
                si.drag_factor = 1.0;
            }
            si.strain_px *= 0.65;
            if abs(si.strain_px) < 0.2 { si.strain_px = 0.0; }
        }

        // Keyboard up/down stepping and expression evaluation
        if ui.is_focused(si.editor.id) {
            for ev in ui.events {
                if ev.kind == kui_ui::UiEventKind.KeyDown {
                    let k = ui.event_key_name(ev);
                    if k == "Up" || k == "Down" {
                        let factor: f64 = if ev.shift { 10.0 } else if ev.alt { 0.1 } else { 1.0 };
                        let dir: f64 = if k == "Down" { -1.0 } else { 1.0 };
                        if si.set_at_step(si.value + si.step * factor * dir, si.step * factor) {
                            changed = true;
                        }
                    }
                }
            }
        }
        let eev = si.editor.handle_input(ui);
        if eev == kui::EditEvent.Submitted {
            let parsed, ok = parse_expression(si.editor.text_value());
            if ok {
                if si.set_at_step(parsed, si.step) { changed = true; }
            } else {
                si.editor.set_text(format_scrub_val(si.value));
            }
        } else if eev == kui::EditEvent.Cancelled {
            si.editor.set_text(format_scrub_val(si.value));
        }
    }

    let focused = ui.is_focused(si.editor.id);
    let fill_frac: f32 = if si.max_val > si.min_val {
        kui_ui::clamp01(((si.value - si.min_val) / (si.max_val - si.min_val)) as f32)
    } else {
        0.0
    };
    let lbl = kui::tr(ui, si.label_en, si.label_zh);
    let unit_str = si.current_unit();
    let fmt_v = format_scrub_val(si.value);
    let shown_v = if focused { si.editor.text_value() } else { fmt_v };

    let handle = kui_ui::div(ui)
        .id_u64(handle_id)
        .role(kgpui::Role.Button)
        .aria_label(lbl)
        .tab_index(-1)
        .flex_none()
        .h_full()
        .min_w(32.0)
        .pl(10.0)
        .pr(6.0)
        .cursor_ew_resize()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, lbl).text_size(13.0).font_medium().text_color(if si.dragging { p.ink } else { p.secondary }).whitespace_nowrap());

    var ed_el = kui_ui::div(ui)
        .id_u64(si.editor.id)
        .role(kgpui::Role.TextInput)
        .aria_label(lbl)
        .tab_index(if si.disabled { -1 } else { 0 })
        .flex_1()
        .min_w(0.0)
        .h_full()
        .px_pad(4.0)
        .cursor_text()
        .flex_row()
        .items_center()
        .child(kui_ui::text_el(ui, shown_v).text_size(13.5).font_mono().text_color(p.ink).truncate());
    if focused {
        ed_el = ed_el.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).bg(p.bright));
    }

    let unit_el = if si.unit_count > 1 && !si.disabled {
        kui_ui::div(ui)
            .id_u64(unit_id)
            .role(kgpui::Role.Button)
            .aria_label(str(kui::tr(ui, "Change unit", "切换单位"), ": ", unit_str))
            .tab_index(0)
            .flex_none()
            .mr(8.0)
            .min_w(22.0)
            .h(22.0)
            .px_pad(5.0)
            .rounded(5.0)
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, unit_str).text_size(11.5).text_color(p.faint).whitespace_nowrap())
    } else {
        kui_ui::div(ui)
            .flex_none()
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .child(kui_ui::text_el(ui, unit_str).text_size(11.5).text_color(p.faint).whitespace_nowrap())
    };

    var box_el = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .left(si.strain_px)
        .w_full()
        .h(36.0)
        .rounded(r)
        .border_1()
        .border_color(if focused || si.dragging { p.faint } else { p.line })
        .bg(if focused { p.panel } else { p.tray })
        .overflow_hidden()
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(kui_ui::div(ui).h_full().w_pct(fill_frac).bg(p.ink.opacity(if si.dragging { 0.10 } else { 0.06 })))
        )
        .child(handle)
        .child(ed_el)
        .child(unit_el);
    if si.disabled { box_el = box_el.opacity(0.5); }
    return box_el, changed;
}

fn render_artboard_canvas(ui: kui_ui::Ui&, bw: f32, bh: f32, w_val: f64, h_val: f64, rot_val: f64, op_val: f64, p: kui::Paint) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Dot grid background
    var y: f32 = 14.0;
    while y < bh - 8.0 {
        var x: f32 = 14.0;
        while x < bw - 8.0 {
            pb.reset();
            pb.add_rect(x, y, 1.5, 1.5);
            pb.fill_into(dl, p.faint.opacity(0.24));
            x += 16.0;
        }
        y += 16.0;
    }

    let art_w = clamp((w_val as f32) * 0.64, 32.0, 188.0);
    let art_h = clamp((h_val as f32) * 0.64, 32.0, 148.0);
    let angle = radians(rot_val as f32);
    let alpha = clamp((op_val as f32) / 100.0, 0.1, 1.0);
    let cx = bw * 0.5;
    let cy = bh * 0.5;
    let sa = sin(angle);
    let ca = cos(angle);
    let hw = art_w * 0.5;
    let hh = art_h * 0.5;

    let rx: f32[4] = [-hw, hw, hw, -hw];
    let ry: f32[4] = [-hh, -hh, hh, hh];
    var c_pts: kgpui::Point[4] = [kgpui::Point { .. }, kgpui::Point { .. }, kgpui::Point { .. }, kgpui::Point { .. }];
    for i in 0..4 {
        c_pts[i] = kui_ui::point(cx + rx[i] * ca - ry[i] * sa, cy + rx[i] * sa + ry[i] * ca);
    }

    // Outer rotated translucent blue frame fill
    pb.reset();
    pb.move_to(c_pts[0]);
    for i in 1..4 { pb.line_to(c_pts[i]); }
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0x3b82f6).opacity(0.18 * alpha));

    // Inner rotated indigo rect
    pb.reset();
    for i in 0..4 {
        let ix = rx[i] * 0.58;
        let iy = ry[i] * 0.42;
        let pt = kui_ui::point(cx + ix * ca - iy * sa, cy + ix * sa + iy * ca);
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    pb.close();
    pb.fill_into(dl, kui_ui::rgb(0x6366f1).opacity(0.55 * alpha));

    // Outer stroke
    pb.reset();
    pb.move_to(c_pts[0]);
    for i in 1..4 { pb.line_to(c_pts[i]); }
    pb.close();
    pb.stroke_into(dl, 1.25, p.ink.opacity(0.65 * alpha), true);

    // 4 corner resize handles
    for i in 0..4 {
        let pt = c_pts[i];
        pb.reset();
        pb.add_rect(pt.x - 3.0, pt.y - 3.0, 6.0, 6.0);
        pb.fill_into(dl, p.panel);
        pb.stroke_into(dl, 1.2, p.ink.opacity(0.8), true);
    }

    kui_ui::canvas_el(ui, bw, bh, dl.vertices)
}

var g_w: ScrubInput = ScrubInput { id_str: "scrub-w", .. };
var g_h: ScrubInput = ScrubInput { id_str: "scrub-h", .. };
var g_rot: ScrubInput = ScrubInput { id_str: "scrub-rot", .. };
var g_op: ScrubInput = ScrubInput { id_str: "scrub-op", .. };
var g_init: bool = false;

fn reset_all() {
    g_w = make_scrub("scrub-w", "W", "W", 48.0, 280.0, 1.0, 176.0, "px", false, "%", 2);
    g_h = make_scrub("scrub-h", "H", "H", 48.0, 220.0, 1.0, 120.0, "px");
    g_rot = make_scrub("scrub-rot", "Rotation", "旋转", 0.0, 360.0, 1.0, 12.0, "°", true);
    g_op = make_scrub("scrub-op", "Opacity", "不透明度", 10.0, 100.0, 1.0, 100.0, "%");
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_init {
        g_init = true;
        reset_all();
    }
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let reset_id = kui_ui::eid_hash("scrub-reset");
    if ui.was_clicked(reset_id) {
        reset_all();
    }

    let side_by_side = ui.viewport_w >= 540.0;
    let w_el, _ = g_w.render(ui);
    let h_el, _ = g_h.render(ui);
    let rot_el, _ = g_rot.render(ui);
    let op_el, _ = g_op.render(ui);

    let readout = str(round(g_w.value) as i64, " × ", round(g_h.value) as i64, " · ", round(g_rot.value) as i64, "°");
    let cw: f32 = if side_by_side { 286.0 } else { 360.0 };
    let ch: f32 = if side_by_side { 264.0 } else { 210.0 };

    let artboard = kui_ui::div(ui)
        .relative()
        .w(cw)
        .h(ch)
        .flex_none()
        .bg(p.stage.opacity(0.60))
        .child(render_artboard_canvas(ui, cw, ch, g_w.value, g_h.value, g_rot.value, g_op.value, p))
        .child(
            kui_ui::div(ui)
                .absolute().top(10.0).left(10.0)
                .px_pad(8.0).py_pad(3.0).rounded(r)
                .bg(p.panel.opacity(0.88)).border_1().border_color(p.line)
                .child(kui_ui::text_el(ui, readout).text_size(11.5).font_mono().text_color(p.secondary).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .absolute().bottom(10.0).right(10.0)
                .id_u64(reset_id).role(kgpui::Role.Button).tab_index(0)
                .h(28.0).px_pad(10.0).rounded(r).bg(p.panel).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Reset frame", "重置画框")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    var inspector = kui_ui::div(ui)
        .flex_1()
        .min_w(220.0)
        .p(16.0)
        .gap(10.0)
        .flex_col()
        .justify_center()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Frame transform", "画框变换")).text_size(13.0).font_semibold().text_color(p.ink))
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(w_el))
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(h_el))
        )
        .child(rot_el)
        .child(op_el)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Drag label to scrub · Double-click to reset · Shift 10× · Alt 0.1×", "拖动标签微调 · 双击重置 · Shift 10× · Alt 0.1×"))
                .text_size(11.0)
                .text_color(p.faint)
        );
    if side_by_side {
        inspector = inspector.border_l_1().border_color(p.line);
    } else {
        inspector = inspector.border_t_1().border_color(p.line);
    }

    var shell = kui_ui::div(ui)
        .w_full()
        .max_w(552.0)
        .rounded(r)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .overflow_hidden()
        .child(artboard)
        .child(inspector);
    if side_by_side { shell = shell.flex_row().items_stretch(); } else { shell = shell.flex_col(); }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(shell)
}
