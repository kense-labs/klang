// ColorPicker — HSV picker where pointer, keyboard, swatches, and hex entry share one RGB result.
// Source-to-source pure-K port of KUI `registry/src/components/color_picker.rs` & `family_story/forms.rs`.

namespace kui_color_picker;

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
import primitives.editor;

struct ColorValue {
    rgb: u32 = 0x2f6bff,
}

fn hex_nibble(n: u32) -> u8 {
    let v = n & 15;
    if v < 10 { (48 + v) as u8 } else { (65 + (v - 10)) as u8 }
}

fn format_hex(v: ColorValue) -> u8[>..] {
    var out: u8[>..] = [];
    out.push('#');
    let n = v.rgb & 0xFFFFFF;
    out.push(hex_nibble(n >> 20));
    out.push(hex_nibble(n >> 16));
    out.push(hex_nibble(n >> 12));
    out.push(hex_nibble(n >> 8));
    out.push(hex_nibble(n >> 4));
    out.push(hex_nibble(n));
    out
}

fn parse_hex_u32(s: const u8[:]) -> u32, bool {
    var start: i64 = 0;
    if s.len > 0 && s[0] == '#' { start = 1; }
    if s.len - start != 6 { return 0, false; }
    var acc: u32 = 0;
    for i in start..s.len {
        let ch = s[i];
        var d: u32 = 0;
        if ch >= '0' && ch <= '9' { d = ch - '0'; }
        else if ch >= 'a' && ch <= 'f' { d = (ch - 'a') + 10; }
        else if ch >= 'A' && ch <= 'F' { d = (ch - 'A') + 10; }
        else { return 0, false; }
        acc = (acc << 4) | d;
    }
    return acc, true;
}

fn hsv_from_color(v: ColorValue) -> f32, f32, f32 {
    let n = v.rgb;
    let r: f32 = ((n >> 16) & 255) / 255.0;
    let g: f32 = ((n >> 8) & 255) / 255.0;
    let b: f32 = (n & 255) / 255.0;
    let hi = max(r, max(g, b));
    let lo = min(r, min(g, b));
    let d = hi - lo;
    var h: f32 = 0.0;
    if d > 0.00001 {
        if hi == r {
            h = (g - b) / d;
            if h < 0.0 { h += 6.0; }
        } else if hi == g {
            h = (b - r) / d + 2.0;
        } else {
            h = (r - g) / d + 4.0;
        }
    }
    let s: f32 = if hi <= 0.00001 { 0.0 } else { d / hi };
    return h / 6.0, s, hi;
}

fn rgb_from_hsv(h_in: f32, s_in: f32, v_in: f32) -> ColorValue {
    let h = kui_ui::clamp01(h_in);
    let s = kui_ui::clamp01(s_in);
    let v = kui_ui::clamp01(v_in);
    let i = floor(h * 6.0) as i64;
    let f = h * 6.0 - i;
    let a = v * (1.0 - s);
    let b = v * (1.0 - s * f);
    let c = v * (1.0 - s * (1.0 - f));
    var r: f32 = 0.0;
    var g: f32 = 0.0;
    var bl: f32 = 0.0;
    let sec = i % 6;
    if sec == 0 { r = v; g = c; bl = a; }
    else if sec == 1 { r = b; g = v; bl = a; }
    else if sec == 2 { r = a; g = v; bl = c; }
    else if sec == 3 { r = a; g = b; bl = v; }
    else if sec == 4 { r = c; g = a; bl = v; }
    else { r = v; g = a; bl = b; }
    let ri = max(0, min(255, round(r * 255.0) as i64)) as u32;
    let gi = max(0, min(255, round(g * 255.0) as i64)) as u32;
    let bi = max(0, min(255, round(bl * 255.0) as i64)) as u32;
    ColorValue { rgb: (ri << 16) | (gi << 8) | bi }
}

fn build_sv_canvas(ui: kui_ui::Ui&, w: f32, h: f32, hue: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let cols: i64 = 16;
    let rows: i64 = 12;
    let cw = w / cols;
    let ch = h / rows;
    for r_i in 0..rows {
        let v0: f32 = 1.0 - (r_i as f32) / rows;
        let v1: f32 = 1.0 - ((r_i + 1) as f32) / rows;
        let y0 = r_i * ch;
        let y1 = y0 + ch;
        for c_i in 0..cols {
            let s0: f32 = (c_i as f32) / cols;
            let s1: f32 = ((c_i + 1) as f32) / cols;
            let x0 = c_i * cw;
            let x1 = x0 + cw;
            let sm = (s0 + s1) * 0.5;
            let vm = (v0 + v1) * 0.5;
            let col = kui_ui::to_rgba(kui_ui::rgb(rgb_from_hsv(hue, sm, vm).rgb));
            dl.emit_tri(x0, y0, x1, y0, x1, y1, col);
            dl.emit_tri(x0, y0, x1, y1, x0, y1, col);
        }
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn build_hue_canvas(ui: kui_ui::Ui&, w: f32, h: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let steps: i64 = 36;
    let sw = w / steps;
    for i in 0..steps {
        let hue: f32 = (i + 0.5) / steps;
        let x0 = i * sw;
        let x1 = x0 + sw;
        let col = kui_ui::to_rgba(kui_ui::rgb(rgb_from_hsv(hue, 1.0, 1.0).rgb));
        dl.emit_tri(x0, 0.0, x1, 0.0, x1, h, col);
        dl.emit_tri(x0, 0.0, x1, h, x0, h, col);
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

struct ColorPicker {
    id_str: const u8[:],
    label: const u8[:],
    h: f32 = 0.618,
    s: f32 = 0.816,
    v: f32 = 1.0,
    open: bool = true,
}

fn new(id: const u8[:], label: const u8[:], val: ColorValue) -> ColorPicker {
    let h, s, v = hsv_from_color(val);
    ColorPicker { id_str: id, label: label, h: h, s: s, v: v, open: true }
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();

    let base = kui_ui::eid_hash("kui-color-picker");
    let st_hsv = kui_ui::eid_child(base, "hsv");
    let st_sw = kui_ui::eid_child(base, "swatches");
    let trig_id = kui_ui::eid_child(base, "trigger");
    let sv_id = kui_ui::eid_child(base, "sv");
    let hue_id = kui_ui::eid_child(base, "hue");
    let hex_id = kui_ui::eid_child(base, "hex");
    let save_id = kui_ui::eid_child(base, "save");

    // Default upstream accent 0x2f6bff and swatches [0x17171a, 0x2f6bff, 0x61af84, 0xf7af65, 0x9f72e5]
    let init_h, init_s, init_v = hsv_from_color(ColorValue { rgb: 0x2f6bff });
    var h: f32 = init_h;
    var s: f32 = init_s;
    var v: f32 = init_v;
    var open = true;
    var extra_swatches: u32[>..] = [];

    {
        let st .= ui.state_of(st_hsv);
        if !st.initialized {
            st.initialized = true;
            st.float_val = init_h;
            st.float_val2 = init_s;
            st.scroll_x = init_v;
            st.bool_val = true;
            st.primary_slide = kui_ui::slide_snappy(init_h);
            st.secondary_slide = kui_ui::slide_snappy(init_s);
            st.hover_slide = kui_ui::slide_snappy(init_v);
        }
        h = st.float_val;
        s = st.float_val2;
        v = st.scroll_x;
        open = st.bool_val;
    }

    // Stored saved swatch slots (up to 4 user-added swatches)
    var saved_count: i64 = 0;
    {
        let sws .= ui.state_of(st_sw);
        if !sws.initialized {
            sws.initialized = true;
            sws.int_val = 0;
        }
        saved_count = max(0, min(4, sws.int_val));
    }
    let presets: u32[5] = [0x17171a, 0x2f6bff, 0x61af84, 0xf7af65, 0x9f72e5];
    for p_col in presets { extra_swatches.push(p_col); }
    for si in 0..saved_count {
        let slot_id = kui_ui::eid_index(kui_ui::eid_child(base, "saved"), si);
        let ss .= ui.state_of(slot_id);
        extra_swatches.push((ss.int_val as u32) & 0xFFFFFF);
    }

    if ui.was_clicked(trig_id) { open = !open; }
    if open && ui.key_pressed_named("Escape") { open = false; }

    var hex_sync_needed = false;

    if open {
        // SV area click / drag
        let sv_b = ui.bounds_of(sv_id);
        let sv_drag = ui.mouse_down_left && ui.dragging_eid == sv_id;
        if (sv_drag || ui.was_clicked(sv_id)) && sv_b.size.width > 10.0 && sv_b.size.height > 10.0 {
            s = kui_ui::clamp01((ui.mouse_pos.x - sv_b.origin.x) / sv_b.size.width);
            v = kui_ui::clamp01(1.0 - (ui.mouse_pos.y - sv_b.origin.y) / sv_b.size.height);
            hex_sync_needed = true;
        }
        if ui.is_focused(sv_id) {
            if ui.key_pressed_named("Left") { s = kui_ui::clamp01(s - 0.04); hex_sync_needed = true; }
            else if ui.key_pressed_named("Right") { s = kui_ui::clamp01(s + 0.04); hex_sync_needed = true; }
            else if ui.key_pressed_named("Up") { v = kui_ui::clamp01(v + 0.04); hex_sync_needed = true; }
            else if ui.key_pressed_named("Down") { v = kui_ui::clamp01(v - 0.04); hex_sync_needed = true; }
        }

        // Hue bar click / drag
        let hue_b = ui.bounds_of(hue_id);
        let hue_drag = ui.mouse_down_left && ui.dragging_eid == hue_id;
        if (hue_drag || ui.was_clicked(hue_id)) && hue_b.size.width > 10.0 {
            h = kui_ui::clamp01((ui.mouse_pos.x - hue_b.origin.x) / hue_b.size.width);
            hex_sync_needed = true;
        }
        if ui.is_focused(hue_id) {
            if ui.key_pressed_named("Left") { h = kui_ui::clamp01(h - 0.02); hex_sync_needed = true; }
            else if ui.key_pressed_named("Right") { h = kui_ui::clamp01(h + 0.02); hex_sync_needed = true; }
        }

        // Swatch clicks
        for si in 0..extra_swatches.len {
            let sid = kui_ui::eid_index(kui_ui::eid_child(base, "sw"), si);
            if ui.was_clicked(sid) {
                let nh, ns, nv = hsv_from_color(ColorValue { rgb: extra_swatches[si] });
                h = nh; s = ns; v = nv;
                hex_sync_needed = true;
            }
        }

        // "+ Swatch" save button
        if ui.was_clicked(save_id) && saved_count < 4 {
            let cur_rgb = rgb_from_hsv(h, s, v).rgb;
            var exists = false;
            for existing in extra_swatches {
                if existing == cur_rgb { exists = true; break; }
            }
            if !exists {
                let slot_id = kui_ui::eid_index(kui_ui::eid_child(base, "saved"), saved_count);
                {
                    let ss .= ui.state_of(slot_id);
                    ss.int_val = cur_rgb;
                }
                extra_swatches.push(cur_rgb);
                saved_count += 1;
                {
                    let sws .= ui.state_of(st_sw);
                    sws.int_val = saved_count;
                }
            }
        }
    }

    let cur_val = rgb_from_hsv(h, s, v);
    let cur_hex = format_hex(cur_val);

    // Sync HEX editor
    var hex_ed = kui::editor_new("kui-color-hex-edit", kui::InputMode.Single, "#2F6BFF");
    hex_ed.id = hex_id;
    let stored_hex = ui.read_text_state(hex_id, cur_hex);
    if hex_sync_needed {
        hex_ed.set_text(cur_hex);
        ui.write_text_state(hex_id, cur_hex);
    } else {
        hex_ed.set_text(stored_hex);
    }

    var hex_el = kui_ui::div(ui);
    if open {
        let hel, hev = hex_ed.render_editor(ui);
        hex_el = hel;
        ui.write_text_state(hex_id, hex_ed.text_value());
        if hev == kui::EditEvent.Submitted {
            let parsed, ok = parse_hex_u32(hex_ed.text_value());
            if ok {
                let nh, ns, nv = hsv_from_color(ColorValue { rgb: parsed });
                h = nh; s = ns; v = nv;
                ui.write_text_state(hex_id, format_hex(ColorValue { rgb: parsed }));
            } else {
                ui.write_text_state(hex_id, cur_hex);
            }
        }
    }

    // Spring-smoothed knob positions
    var kh: f32 = h;
    var ks: f32 = s;
    var kv: f32 = v;
    var need_anim = false;
    {
        let st .= ui.state_of(st_hsv);
        st.float_val = h;
        st.float_val2 = s;
        st.scroll_x = v;
        st.bool_val = open;
        st.primary_slide.duration(h, 0.13, rm);
        st.secondary_slide.duration(s, 0.13, rm);
        st.hover_slide.duration(v, 0.13, rm);
        let h_v, h_a = st.primary_slide.value(rm);
        let s_v, s_a = st.secondary_slide.value(rm);
        let v_v, v_a = st.hover_slide.value(rm);
        kh = kui_ui::clamp01(h_v);
        ks = kui_ui::clamp01(s_v);
        kv = kui_ui::clamp01(v_v);
        if h_a || s_a || v_a { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    let final_val = rgb_from_hsv(h, s, v);
    let final_hex = format_hex(final_val);
    let label_txt = kui::tr(ui, "Accent", "强调色");
    let panel_w: f32 = min(285.0, max(240.0, ui.viewport_w - 32.0));
    let canvas_w: f32 = panel_w - 28.0;

    let trigger = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(label_txt)
        .expanded(open)
        .tab_index(0)
        .h(46.0)
        .px_pad(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(if open { p.focus } else { p.line })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(23.0)
                .flex_none()
                .rounded_full()
                .bg(kui_ui::rgb(final_val.rgb))
                .border_1()
                .border_color(p.line)
        )
        .child(
            kui_ui::div(ui)
                .flex_col()
                .child(kui_ui::text_el(ui, label_txt).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, final_hex).text_size(11.5).font_mono().text_color(p.secondary).whitespace_nowrap())
        );

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(panel_w).min_h(400.0)
        .flex_col()
        .items_start()
        .gap(8.0)
        .child(trigger);

    if open {
        let sv_h: f32 = 138.0;
        let sv_box = kui_ui::div(ui)
            .id_u64(sv_id)
            .role(kgpui::Role.Slider)
            .aria_label(kui::tr(ui, "Saturation and brightness", "饱和度和亮度"))
            .tab_index(0)
            .relative()
            .w(canvas_w)
            .h(sv_h)
            .rounded(r)
            .overflow_hidden()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(build_sv_canvas(ui, canvas_w, sv_h, h))
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(ks * canvas_w - 6.0)
                    .top((1.0 - kv) * sv_h - 6.0)
                    .size(12.0)
                    .rounded_full()
                    .border_2()
                    .border_color(kgpui::white())
                    .shadow_sm()
            );

        let hue_h: f32 = 18.0;
        let hue_box = kui_ui::div(ui)
            .id_u64(hue_id)
            .role(kgpui::Role.Slider)
            .aria_label(kui::tr(ui, "Hue", "色相"))
            .tab_index(0)
            .relative()
            .w(canvas_w)
            .h(hue_h)
            .rounded(r)
            .overflow_hidden()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(build_hue_canvas(ui, canvas_w, hue_h))
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(kh * canvas_w - 6.0)
                    .top(3.0)
                    .size(12.0)
                    .rounded_full()
                    .border_2()
                    .border_color(kgpui::white())
                    .shadow_sm()
            );

        let hex_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::text_el(ui, "HEX").text_size(12.0).font_mono().text_color(p.faint).flex_none())
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(hex_el));

        var sw_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0);
        for si in 0..extra_swatches.len {
            let col_u32 = extra_swatches[si];
            let sid = kui_ui::eid_index(kui_ui::eid_child(base, "sw"), si);
            let is_cur = col_u32 == final_val.rgb;
            sw_row = sw_row.child(
                kui_ui::div(ui)
                    .id_u64(sid)
                    .role(kgpui::Role.Button)
                    .aria_label(format_hex(ColorValue { rgb: col_u32 }))
                    .tab_index(0)
                    .size(24.0)
                    .flex_none()
                    .rounded(6.0)
                    .bg(kui_ui::rgb(col_u32))
                    .border_1()
                    .border_color(if is_cur { p.ink } else { p.line })
                    .cursor_pointer()
                    .focus_ring(p.focus)
            );
        }
        sw_row = sw_row.child(
            kui_ui::div(ui)
                .id_u64(save_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "+ Swatch", "+ 色样"))
                .tab_index(0)
                .h(24.0)
                .px_pad(8.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "+ Swatch", "+ 色样")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );

        let popover = kui_ui::div(ui)
            .w(panel_w)
            .p(14.0)
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_md()
            .flex_col()
            .gap(10.0)
            .child(sv_box)
            .child(hue_box)
            .child(hex_row)
            .child(sw_row);

        root = root.child(popover);
    }

    root
}
