// TimePicker — Fixed-step local wall-clock selection with listbox popup and keyboard navigation.
// Source-to-source pure-K port of KUI `registry/src/components/time_picker.rs` & `family_story/forms.rs`.

namespace kui_time_picker;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct WallTime {
    minutes: i32 = 570, // 9:30 AM default
}

fn wall_time_new(hour: i32, minute: i32) -> WallTime {
    let h = max(0, min(23, hour));
    let m = max(0, min(59, minute));
    WallTime { minutes: h * 60 + m }
}

fn hour(t: WallTime) -> i32 { t.minutes / 60 }
fn minute(t: WallTime) -> i32 { t.minutes % 60 }

fn display_time(t: WallTime, full_24h: bool) -> u8[>..] {
    var out: u8[>..] = [];
    let h = hour(t);
    let m = minute(t);
    if full_24h {
        if h < 10 { out.push('0'); }
        format(out, h, ":");
        if m < 10 { out.push('0'); }
        format(out, m);
    } else {
        let h12 = if (h % 12) == 0 { 12 } else { h % 12 };
        format(out, h12, ":");
        if m < 10 { out.push('0'); }
        format(out, m, if h < 12 { " AM" } else { " PM" });
    }
    out
}

struct TimePicker {
    id_str: const u8[:],
    label: const u8[:],
    description: const u8[:] = "",
    value: WallTime = WallTime { minutes: 570 },
    step: i32 = 15,
    full_24h: bool = false,
    open: bool = false,
    active_mins: i32 = 570,
}

fn new(id: const u8[:], label: const u8[:], val: WallTime) -> TimePicker {
    TimePicker {
        id_str: id,
        label: label,
        description: "",
        value: val,
        step: 15,
        full_24h: false,
        open: false,
        active_mins: val.minutes,
    }
}

fn render(tp: TimePicker&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(tp.id_str);
    let trig_id = kui_ui::eid_child(base, "trigger");
    let list_id = kui_ui::eid_child(base, "times");
    let anim_id = kui_ui::eid_child(base, "anim");

    var changed = false;
    let step = max(1, tp.step);
    let slot_count = 1440 / step;

    if tp.open && ui.mouse_down_left && !ui.bounds_of(base).contains(ui.mouse_pos) {
        tp.open = false;
    }
    let was_open = tp.open;
    let trigger_key = ui.is_focused(trig_id) && (ui.key_pressed_named("Down") || ui.key_pressed_named("Up"));
    if !tp.open && (ui.was_clicked(trig_id) || trigger_key) {
        tp.open = true;
        tp.active_mins = (tp.value.minutes / step) * step;
    } else if tp.open && ui.was_clicked(trig_id) && !ui.key_pressed_named("Return") && !ui.key_pressed_named("Space") {
        tp.open = false;
    } else if tp.open {
        if ui.key_pressed_named("Escape") {
            tp.open = false;
        } else if ui.key_pressed_named("Up") {
            tp.active_mins = (tp.active_mins + 1440 - step) % 1440;
        } else if ui.key_pressed_named("Down") {
            tp.active_mins = (tp.active_mins + step) % 1440;
        } else if ui.key_pressed_named("Home") {
            tp.active_mins = 0;
        } else if ui.key_pressed_named("End") {
            tp.active_mins = 1440 - step;
        } else if ui.key_pressed_named("Return") || ui.key_pressed_named("Space") {
            if tp.value.minutes != tp.active_mins {
                tp.value = WallTime { minutes: tp.active_mins };
                changed = true;
            }
            tp.open = false;
        }
    }

    // Windowed view of slots around active_mins (show 7 slots centered, scroll with wheel or buttons)
    let active_idx = max(0, min(slot_count - 1, tp.active_mins / step));
    var start_slot = max(0, min(slot_count - 7, active_idx - 3));
    let scroll_id = kui_ui::eid_child(base, "scroll");
    {
        let ss .= ui.state_of(scroll_id);
        if !ss.initialized || (tp.open && !was_open) {
            ss.initialized = true;
            ss.int_val = start_slot;
        }
        start_slot = ss.int_val as i32;
        if tp.open && (ui.key_pressed_named("Down") || ui.key_pressed_named("Up") ||
                       ui.key_pressed_named("Home") || ui.key_pressed_named("End")) {
            start_slot = min(active_idx, max(active_idx - 6, start_slot));
        }
        if tp.open && ui.is_hovered(list_id) {
            let wy = ui.wheel_delta_y();
            if wy < -0.1 { start_slot = min(slot_count - 7, start_slot + 2); }
            else if wy > 0.1 { start_slot = max(0, start_slot - 2); }
        }
        start_slot = max(0, min(slot_count - 7, start_slot));
        ss.int_val = start_slot;
    }

    let up_id = kui_ui::eid_child(base, "up");
    let dn_id = kui_ui::eid_child(base, "dn");
    if tp.open {
        if ui.was_clicked(up_id) {
            start_slot = max(0, start_slot - 4);
            let ss .= ui.state_of(scroll_id);
            ss.int_val = start_slot;
        }
        if ui.was_clicked(dn_id) {
            start_slot = min(slot_count - 7, start_slot + 4);
            let ss .= ui.state_of(scroll_id);
            ss.int_val = start_slot;
        }
        for k in 0..7 {
            let idx = start_slot + (k as i32);
            if idx >= slot_count { break; }
            let sid = kui_ui::eid_index(kui_ui::eid_child(base, "slot"), k);
            let mins = idx * step;
            if ui.is_hovered(sid) {
                tp.active_mins = mins;
            }
            if ui.was_clicked(sid) {
                if tp.value.minutes != mins {
                    tp.value = WallTime { minutes: mins };
                    changed = true;
                }
                tp.active_mins = mins;
                tp.open = false;
            }
        }
    }

    var progress: f32 = if tp.open { 1.0 } else { 0.0 };
    var need_anim = false;
    {
        let st .= ui.state_of(anim_id);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_snappy(progress);
        }
        st.primary_slide.duration(if tp.open { 1.0 } else { 0.0 }, if tp.open { 0.26 } else { 0.14 }, rm);
        let pv, pa = st.primary_slide.value(rm);
        progress = kui_ui::clamp01(pv);
        if pa { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    let w_px: f32 = min(340.0, max(1.0, ui.viewport_w - (if ui.viewport_w < 532.0 { 34.0 } else { 16.0 })));
    let trigger = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(tp.label)
        .expanded(tp.open)
        .tab_index(0)
        .w_full()
        .h(44.0)
        .px_pad(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(if ui.is_hovered(trig_id) { p.faint } else { p.line })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(9.0)
        .child(kui::glyph_icon(ui, kui::Glyph.Clock, 16.0, p.faint))
        .child(
            kui_ui::text_el(ui, display_time(tp.value, tp.full_24h))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
                .flex_1()
                .min_w(0.0)
                .whitespace_nowrap()
        )
        .child(kui::glyph_icon(ui, if tp.open { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.faint));

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(w_px)
        .flex_col()
        .gap(8.0)
        .child(kui_ui::text_el(ui, tp.label).text_size(14.0).line_height(20.0).text_color(p.ink))
        .child(trigger);

    if tp.open || progress > 0.02 {
        var menu = kui_ui::div(ui)
            .id_u64(list_id)
            .role(kgpui::Role.ListBox)
            .w_full()
            .p(5.0)
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .opacity(progress)
            .flex_col()
            .gap(1.0);

        // Scroll-up bar
        menu = menu.child(
            kui_ui::div(ui)
                .id_u64(up_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Earlier times", "更早时间"))
                .w_full()
                .h(22.0)
                .rounded(4.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row().items_center().justify_center()
                .opacity(if start_slot > 0 { 1.0 } else { 0.3 })
                .child(kui::glyph_icon(ui, kui::Glyph.Up, 12.0, p.secondary))
        );

        for k in 0..7 {
            let idx = start_slot + (k as i32);
            if idx >= slot_count { break; }
            let mins = idx * step;
            let wt = WallTime { minutes: mins };
            let is_sel = mins == tp.value.minutes;
            let is_act = mins == tp.active_mins;
            let sid = kui_ui::eid_index(kui_ui::eid_child(base, "slot"), k);
            let lbl = display_time(wt, tp.full_24h);

            var row = kui_ui::div(ui)
                .id_u64(sid)
                .role(kgpui::Role.ListBoxOption)
                .aria_label(lbl)
                .selected(is_sel)
                .w_full()
                .h(34.0)
                .px_pad(12.0)
                .rounded(r)
                .bg(if is_act { p.stage } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, lbl).text_size(13.5).font_mono().text_color(p.ink).whitespace_nowrap());
            if is_sel {
                row = row.child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.ink).flex_none());
            }
            menu = menu.child(row);
        }

        // Scroll-down bar
        menu = menu.child(
            kui_ui::div(ui)
                .id_u64(dn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Later times", "更晚时间"))
                .w_full()
                .h(22.0)
                .rounded(4.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row().items_center().justify_center()
                .opacity(if start_slot + 7 < slot_count { 1.0 } else { 0.3 })
                .child(kui::glyph_icon(ui, kui::Glyph.Down, 12.0, p.secondary))
        );

        root = root.child(menu);
    } else if tp.description.len > 0 {
        root = root.child(
            kui_ui::text_el(ui, tp.description)
                .text_size(12.0).line_height(17.0)
                .text_color(p.faint)
        );
    }

    return root, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:time-picker:state");
    var tp = new("kui-time-picker-demo", kui::tr(ui, "Review time", "评审时间"), wall_time_new(9, 30));
    tp.description = kui::tr(ui, "Local time for the review.", "评审使用当地时间。");

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 570;
            st.float_val = 570.0;
            st.bool_val = false;
        }
        tp.value = WallTime { minutes: st.int_val as i32 };
        tp.active_mins = round(st.float_val) as i32;
        tp.open = st.bool_val;
    }

    let el, _ = tp.render(ui);

    {
        let st .= ui.state_of(sid);
        st.int_val = tp.value.minutes;
        st.float_val = tp.active_mins;
        st.bool_val = tp.open;
    }

    el
}
