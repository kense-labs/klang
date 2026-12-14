// RulerSlider — A precise measurement control with a fixed needle, edge-faded moving ruler and rolling readout.
// Source-to-source pure-K port of KUI `registry/src/components/ruler_slider.rs` & `extra_story/inputs.rs`.

namespace kui_ruler_slider;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;

struct RulerChanged {
    changed: bool = false,
    committed: bool = false,
    value: f64 = 0.0,
}

struct RulerSlider {
    id_str: const u8[:],
    label: const u8[:],
    unit: const u8[:] = "",
    min_val: f64 = 0.0,
    max_val: f64 = 100.0,
    step: f64 = 1.0,
    value: f64 = 50.0,
    precision: i32 = 0,
    major_every: i64 = 10,
    spacing: f64 = 10.0,
    disabled: bool = false,
    width: f32 = 390.0,
}

fn new(id: const u8[:], label: const u8[:], min_val: f64, max_val: f64, step: f64, val: f64) -> RulerSlider {
    let safe_step = max(0.001, step);
    let clamped = min(max_val, max(min_val, val));
    let snapped = min(max_val, max(min_val, min_val + round((clamped - min_val) / safe_step) * safe_step));
    let prec: i32 = if abs(safe_step - round(safe_step)) > 0.001 { 1 } else { 0 };
    RulerSlider {
        id_str: id,
        label: label,
        unit: "",
        min_val: min_val,
        max_val: max_val,
        step: safe_step,
        value: snapped,
        precision: prec,
        major_every: 10,
        spacing: 10.0,
        disabled: false,
        width: 390.0,
    }
}

fn with_unit(rs: RulerSlider, unit: const u8[:]) -> RulerSlider {
    RulerSlider { unit: unit, ..rs }
}

fn with_major_every(rs: RulerSlider, count: i64) -> RulerSlider {
    RulerSlider { major_every: max(1, count), ..rs }
}

fn with_spacing(rs: RulerSlider, spacing: f64) -> RulerSlider {
    RulerSlider { spacing: max(2.0, spacing), ..rs }
}

fn format_ruler_value(v: f64, precision: i32) -> u8[>..] {
    var out: u8[>..] = [];
    if precision <= 0 {
        format(out, round(v) as i64);
    } else {
        let v10 = round(v * 10.0) as i64;
        format(out, v10 / 10, ".", abs(v10 % 10));
    }
    out
}

fn render(rs: RulerSlider&, ui: kui_ui::Ui&) -> kui_ui::El, RulerChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(rs.id_str);
    let tape_id = kui_ui::eid_child(base, "tape");
    let drag_id = kui_ui::eid_child(base, "drag");
    let anim_id = kui_ui::eid_child(base, "anim");

    let span = max(0.0001, rs.max_val - rs.min_val);
    let tb = ui.bounds_of(tape_id);
    let tape_w: f32 = if tb.size.width > 40.0 { tb.size.width } else { rs.width };

    var changed = false;
    var committed = false;

    // Load drag state: bool_val = dragging, float_val = start_val_on_drag_begin
    var dragging = false;
    var drag_start_val: f64 = rs.value;
    {
        let ds .= ui.state_of(drag_id);
        if !ds.initialized {
            ds.initialized = true;
            ds.bool_val = false;
            ds.float_val = rs.value as f32;
        }
        dragging = ds.bool_val;
        drag_start_val = ds.float_val;
    }

    var current_val = rs.value;
    {
        let st .= ui.state_of(anim_id);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_snappy(((rs.value - rs.min_val) / span) as f32);
        }
        let pos_f, _ = st.primary_slide.value(rm);
        current_val = rs.min_val + pos_f * span;
    }

    if !rs.disabled {
        if ui.mouse_down_left && ui.dragging_eid == tape_id {
            if !dragging {
                dragging = true;
                drag_start_val = current_val;
            }
            let dx = (ui.mouse_pos.x - ui.drag_start.x) as f64;
            let raw = min(rs.max_val, max(rs.min_val, drag_start_val - dx / rs.spacing * rs.step));
            let snapped = min(rs.max_val, max(rs.min_val, rs.min_val + round((raw - rs.min_val) / rs.step) * rs.step));
            if abs(snapped - rs.value) > 0.0001 {
                rs.value = snapped;
                changed = true;
            }
            let st .= ui.state_of(anim_id);
            st.primary_slide.reset(((raw - rs.min_val) / span) as f32);
        } else if dragging && !ui.mouse_down_left {
            dragging = false;
            let dx = abs(ui.mouse_pos.x - ui.drag_start.x);
            if dx < 4.0 && tb.size.width > 40.0 {
                let center_x = tb.origin.x + tb.size.width * 0.5;
                let click_raw = drag_start_val + (ui.mouse_pos.x - center_x) / rs.spacing * rs.step;
                let snapped = min(rs.max_val, max(rs.min_val, rs.min_val + round((click_raw - rs.min_val) / rs.step) * rs.step));
                if abs(snapped - rs.value) > 0.0001 {
                    rs.value = snapped;
                    changed = true;
                }
            }
            committed = true;
            let st .= ui.state_of(anim_id);
            st.primary_slide.duration(((rs.value - rs.min_val) / span) as f32, 0.35, rm);
        } else if ui.was_clicked(tape_id) && tb.size.width > 40.0 {
            let center_x = tb.origin.x + tb.size.width * 0.5;
            let click_raw = rs.value + (ui.mouse_pos.x - center_x) / rs.spacing * rs.step;
            let snapped = min(rs.max_val, max(rs.min_val, rs.min_val + round((click_raw - rs.min_val) / rs.step) * rs.step));
            if abs(snapped - rs.value) > 0.0001 {
                rs.value = snapped;
                changed = true;
            }
            committed = true;
            let st .= ui.state_of(anim_id);
            st.primary_slide.duration(((rs.value - rs.min_val) / span) as f32, 0.30, rm);
        }

        // Scroll wheel when hovered
        if ui.is_hovered(tape_id) {
            let wy = ui.wheel_delta_y();
            if abs(wy) > 0.01 {
                let target = rs.value - wy * rs.step;
                let snapped = min(rs.max_val, max(rs.min_val, rs.min_val + round((target - rs.min_val) / rs.step) * rs.step));
                if abs(snapped - rs.value) > 0.0001 {
                    rs.value = snapped;
                    changed = true;
                    committed = true;
                }
            }
        }

        // Keyboard navigation when focused
        if ui.is_focused(tape_id) {
            var next = rs.value;
            var hit = false;
            if ui.key_pressed_named("Left") || ui.key_pressed_named("Down") { next = rs.value - rs.step; hit = true; }
            else if ui.key_pressed_named("Right") || ui.key_pressed_named("Up") { next = rs.value + rs.step; hit = true; }
            else if ui.key_pressed_named("PageDown") { next = rs.value - rs.step * rs.major_every; hit = true; }
            else if ui.key_pressed_named("PageUp") { next = rs.value + rs.step * rs.major_every; hit = true; }
            else if ui.key_pressed_named("Home") { next = rs.min_val; hit = true; }
            else if ui.key_pressed_named("End") { next = rs.max_val; hit = true; }
            if hit {
                let snapped = min(rs.max_val, max(rs.min_val, rs.min_val + round((next - rs.min_val) / rs.step) * rs.step));
                if abs(snapped - rs.value) > 0.0001 {
                    rs.value = snapped;
                    changed = true;
                    committed = true;
                }
            }
        }
    }

    {
        let ds .= ui.state_of(drag_id);
        ds.bool_val = dragging;
        ds.float_val = drag_start_val as f32;
    }

    var disp_val = rs.value;
    var need_anim = false;
    {
        let st .= ui.state_of(anim_id);
        if !dragging {
            st.primary_slide.duration(((rs.value - rs.min_val) / span) as f32, 0.26, rm);
        }
        let fv, fa = st.primary_slide.value(rm);
        disp_val = rs.min_val + fv * span;
        if fa { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    // Render crisp vector ruler ticks + center needle into DrawList canvas
    let tape_h: f32 = 72.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let fade_zone: f32 = max(16.0, tape_w * 0.22);
    let half_steps = ((tape_w as f64) * 0.5 / rs.spacing + 2.0) * rs.step;
    let left_v = max(rs.min_val, disp_val - half_steps);
    let right_v = min(rs.max_val, disp_val + half_steps);
    let start_i = max(0, ceil((left_v - rs.min_val) / rs.step) as i64);
    let end_i = min(start_i + 256, max(0, floor((right_v - rs.min_val) / rs.step) as i64));
    let half_major = max(1, rs.major_every / 2);

    var label_layer = kui_ui::div(ui).absolute().inset_0();
    for i in start_i..end_i + 1 {
        let val = rs.min_val + i * rs.step;
        let x: f32 = tape_w * 0.5 + (((val - disp_val) / rs.step * rs.spacing) as f32);
        let edge_alpha = kui_ui::clamp01(min(x / fade_zone, (tape_w - x) / fade_zone));
        if edge_alpha <= 0.01 { continue; }
        let is_major = (i % rs.major_every) == 0;
        let is_mid = (i % half_major) == 0;
        let tick_h: f32 = if is_major { 28.0 } else if is_mid { 20.0 } else { 12.0 };
        let base_a: f32 = if is_major { 0.48 } else { 0.20 };
        pb.reset();
        pb.move_to(kgpui::Point { x: x, y: 0.0 });
        pb.line_to(kgpui::Point { x: x, y: tick_h });
        pb.stroke_into(dl, 1.2, p.ink.opacity(base_a * edge_alpha), false);

        if is_major {
            let lbl = format_ruler_value(val, 0);
            let lw: f32 = lbl.len * 6.8 + 4.0;
            label_layer = label_layer.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(x - lw * 0.5)
                    .top(36.0)
                    .w(lw)
                    .flex_row()
                    .justify_center()
                    .child(
                        kui_ui::text_el(ui, lbl)
                            .text_size(11.0)
                            .font_mono()
                            .text_color(p.faint.opacity(edge_alpha))
                            .whitespace_nowrap()
                    )
            );
        }
    }

    // Center fixed needle (2px x 36px rounded bottom)
    pb.reset();
    pb.move_to(kgpui::Point { x: tape_w * 0.5, y: 0.0 });
    pb.line_to(kgpui::Point { x: tape_w * 0.5, y: 36.0 });
    pb.stroke_into(dl, 2.2, p.bright, true);

    let tape = kui_ui::div(ui)
        .id_u64(tape_id)
        .role(kgpui::Role.Slider)
        .aria_label(rs.label)
        .tab_index(if rs.disabled { -1 } else { 0 })
        .relative()
        .w(tape_w)
        .h(tape_h)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .cursor_ew_resize()
        .focus_ring(p.focus)
        .child(kui_ui::canvas_el(ui, tape_w, tape_h, dl.vertices))
        .child(label_layer);

    let val_str = format_ruler_value(rs.value, rs.precision);
    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(tape_w)
        .max_w(tape_w)
        .flex_col()
        .items_center()
        .gap(4.0)
        .child(kui_ui::text_el(ui, rs.label).text_size(14.0).text_color(p.secondary))
        .child(
            kui_ui::div(ui)
                .mb(10.0)
                .flex_row()
                .items_end()
                .gap(8.0)
                .child(kui_ui::text_el(ui, val_str).text_size(28.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, rs.unit).text_size(16.0).text_color(p.secondary).whitespace_nowrap())
        )
        .child(tape);

    if rs.disabled { root = root.opacity(0.5); }

    return root, RulerChanged { changed: changed, committed: committed, value: rs.value };
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let w_px: f32 = min(390.0, max(300.0, ui.viewport_w - 48.0));
    let sid = kui_ui::eid_hash("demo:ruler-slider:state");
    var height_v: f64 = 172.0;
    var weight_v: f64 = 68.5;
    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.float_val = 172.0;
            st.float_val2 = 68.5;
        }
        height_v = st.float_val;
        weight_v = st.float_val2;
    }

    var h_ctrl = new("ruler-height", kui::tr(ui, "Height", "身高"), 120.0, 220.0, 1.0, height_v)
        .with_unit("cm");
    h_ctrl.width = w_px;
    let h_el, _ = h_ctrl.render(ui);

    var w_ctrl = new("ruler-weight", kui::tr(ui, "Weight", "体重"), 35.0, 140.0, 0.5, weight_v)
        .with_unit("kg");
    w_ctrl.width = w_px;
    let w_el, _ = w_ctrl.render(ui);

    {
        let st .= ui.state_of(sid);
        st.float_val = h_ctrl.value as f32;
        st.float_val2 = w_ctrl.value as f32;
    }

    kui_ui::div(ui)
        .w(w_px)
        .max_w(390.0)
        .flex_col()
        .items_center()
        .gap(24.0)
        .child(h_el)
        .child(w_el)
}
