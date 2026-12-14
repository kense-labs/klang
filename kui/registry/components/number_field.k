// NumberField — Bounded numeric draft with two steppers, direct entry, hold acceleration, and keyboard increments.
// Source-to-source pure-K translation of KUI registry/src/components/number_field.rs and apps/story/src/family_story/forms.rs.

namespace kui_number_field;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.form_chrome;
import primitives.glyph;

struct HoldState {
    active: bool = false,
    plus: bool = true,
    started_at: f64 = 0.0,
    next_at: f64 = 0.40,
    count: i64 = 0,
}

struct NumberField {
    id_str: const u8[:],
    label: const u8[:] = "",
    min_val: f64 = 1.0,
    max_val: f64 = 100.0,
    step: f64 = 1.0,
    value: f64 = 8.0,
    suffix: const u8[:] = "",
    help: u8[..128] = [],
    edit: kui::Editor = kui::Editor { id: 0, .. },
    direction: f32 = 1.0,
    change_at: f64 = -10.0,
    limit_at: f64 = -10.0,
    hold: HoldState = HoldState {},
}

fn format_num_buf(v: f64) -> u8[..32] {
    var out: u8[..32] = [];
    let rounded = round(v);
    if abs(v - rounded) < 0.0001 {
        let iv = rounded as i64;
        format(out, iv);
    } else {
        let tenths = round(v * 10.0) as i64;
        let neg = tenths < 0;
        let a = if neg { -tenths } else { tenths };
        if neg { out.push('-'); }
        format(out, a / 10, ".", a % 10);
    }
    out
}

fn format_price_buf(v: f64) -> u8[..32] {
    var out: u8[..32] = [];
    let rounded = round(v);
    if abs(v - rounded) < 0.001 {
        format(out, rounded as i64);
    } else {
        let tenths = round(v * 10.0) as i64;
        let neg = tenths < 0;
        let a = if neg { -tenths } else { tenths };
        if neg { out.push('-'); }
        format(out, a / 10, ".", a % 10);
    }
    out
}

fn parse_f64_simple(s: const u8[:]) -> f64, bool {
    var i: i64 = 0;
    while i < s.len && (s[i] == ' ' || s[i] == '\t') { i += 1; }
    if i >= s.len { return 0.0, false; }
    var neg = false;
    if s[i] == '-' { neg = true; i += 1; }
    else if s[i] == '+' { i += 1; }
    var has_digit = false;
    var int_part: f64 = 0.0;
    while i < s.len && s[i] >= '0' && s[i] <= '9' {
        has_digit = true;
        int_part = int_part * 10.0 + (s[i] - '0');
        i += 1;
    }
    var frac_part: f64 = 0.0;
    var frac_div: f64 = 1.0;
    if i < s.len && s[i] == '.' {
        i += 1;
        while i < s.len && s[i] >= '0' && s[i] <= '9' {
            has_digit = true;
            frac_div *= 10.0;
            frac_part += (s[i] - '0') / frac_div;
            i += 1;
        }
    }
    while i < s.len && (s[i] == ' ' || s[i] == '\t') { i += 1; }
    if !has_digit || i < s.len { return 0.0, false; }
    let res = int_part + frac_part;
    return (if neg { -res } else { res }), true;
}

fn set_description(nf: NumberField&, text: const u8[:]) {
    nf.help.resize(0);
    let n = min(text.len, 128);
    if n > 0 { nf.help.append(text[0..n]); }
}

fn new(
    id_str: const u8[:],
    label: const u8[:],
    value: f64,
    min_val: f64,
    max_val: f64,
    step: f64,
) -> NumberField {
    let clamped = clamp(value, min_val, max_val);
    var nf = NumberField {
        id_str: id_str,
        label: label,
        min_val: min_val,
        max_val: max_val,
        step: if step > 0.0 { step } else { 1.0 },
        value: clamped,
        edit: kui::editor_new(str(id_str, "-edit"), kui::InputMode.Single, ""),
        ..
    };
    let s = format_num_buf(clamped);
    nf.edit.set_text(s);
    nf
}

fn with_suffix(nf: NumberField, s: const u8[:]) -> NumberField {
    var out = nf;
    out.suffix = s;
    out
}

fn with_description(nf: NumberField, s: const u8[:]) -> NumberField {
    var out = nf;
    out.set_description(s);
    out
}

fn value(nf: const NumberField&) -> f64 {
    nf.value
}

fn set_value(nf: NumberField&, n_in: f64, now: f64) -> bool {
    if n_in < nf.min_val || n_in > nf.max_val {
        nf.limit_at = now;
        nf.direction = if n_in > nf.max_val { 1.0 } else { -1.0 };
    }
    var snapped = nf.value;
    if is_finite(n_in) {
        let steps = round((n_in - nf.min_val) / nf.step);
        let raw = clamp(nf.min_val + steps * nf.step, nf.min_val, nf.max_val);
        snapped = round(raw * 100000000.0) / 100000000.0;
    }
    var changed = false;
    if abs(nf.value - snapped) > 0.0000001 {
        nf.direction = if snapped > nf.value { 1.0 } else { -1.0 };
        nf.change_at = now;
        nf.value = snapped;
        changed = true;
    }
    let s = format_num_buf(nf.value);
    nf.edit.set_text(s);
    changed
}

fn render(nf: NumberField&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(nf.id_str);
    let dec_id = kui_ui::eid_child(base, "step-0");
    let inc_id = kui_ui::eid_child(base, "step-2");
    var changed = false;

    // Keyboard increments when the number field or its editor is focused
    if ui.is_focused(base) || ui.is_focused(nf.edit.id) {
        if ui.key_pressed_named("Up") {
            if nf.set_value(nf.value + nf.step, now) { changed = true; }
        } else if ui.key_pressed_named("Down") {
            if nf.set_value(nf.value - nf.step, now) { changed = true; }
        } else if ui.key_pressed_named("Home") {
            if nf.set_value(nf.min_val, now) { changed = true; }
        } else if ui.key_pressed_named("End") {
            if nf.set_value(nf.max_val, now) { changed = true; }
        }
    }

    // Stepper clicks
    if ui.was_clicked(dec_id) {
        if nf.set_value(nf.value - nf.step, now) { changed = true; }
    }
    if ui.was_clicked(inc_id) {
        if nf.set_value(nf.value + nf.step, now) { changed = true; }
    }

    // Hold-to-repeat acceleration when pointer held on stepper
    let dec_held = ui.is_pressed(dec_id) && ui.mouse_down_left;
    let inc_held = ui.is_pressed(inc_id) && ui.mouse_down_left;
    if dec_held || inc_held {
        let plus = inc_held;
        if !nf.hold.active || nf.hold.plus != plus {
            nf.hold.active = true;
            nf.hold.plus = plus;
            nf.hold.started_at = now;
            nf.hold.next_at = 0.40;
            nf.hold.count = 0;
        } else {
            let elapsed = now - nf.hold.started_at;
            if elapsed >= nf.hold.next_at {
                let delta = if plus { nf.step } else { -nf.step };
                if nf.set_value(nf.value + delta, now) { changed = true; }
                nf.hold.count += 1;
                var interval: f64 = 0.150;
                for _ in 0..nf.hold.count { interval *= 0.86; }
                if interval < 0.040 { interval = 0.040; }
                nf.hold.next_at = elapsed + interval;
            }
        }
        ui.request_animation_frame();
    } else {
        nf.hold.active = false;
    }

    // Handle direct text entry
    let ed_ev = nf.edit.handle_input(ui);
    if ed_ev == kui::EditEvent.Submitted || ed_ev == kui::EditEvent.Cancelled {
        let parsed, ok = parse_f64_simple(nf.edit.text_value());
        if ok {
            if nf.set_value(parsed, now) { changed = true; }
        } else {
            let s = format_num_buf(nf.value);
            nf.edit.set_text(s);
        }
    } else if ed_ev == kui::EditEvent.Changed {
        let parsed, ok = parse_f64_simple(nf.edit.text_value());
        if ok && parsed >= nf.min_val && parsed <= nf.max_val {
            nf.value = parsed;
            changed = true;
        }
    }

    // Limit bump and rolling value animations
    let limit_age = if rm { 1.0 } else { (now - nf.limit_at) as f32 };
    let bump = if limit_age >= 0.0 && limit_age < 0.32 {
        ui.request_animation_frame();
        limit_age / 0.32
    } else {
        1.0
    };
    let bump_y: f32 = if bump < 1.0 {
        -nf.direction * sin(bump * PI) * 2.5
    } else {
        0.0
    };
    let change_age = if rm { 1.0 } else { (now - nf.change_at) as f32 };
    let moving = change_age >= 0.0 && change_age < 0.24 && !ui.is_focused(nf.edit.id);
    if moving { ui.request_animation_frame(); }
    let slide_y: f32 = if moving {
        let t = kui_ui::clamp01(change_age / 0.24);
        let ease_t = 1.0 - (1.0 - t) * (1.0 - t) * (1.0 - t);
        nf.direction * (1.0 - ease_t) * 8.0
    } else {
        0.0
    };

    let dec_enabled = nf.value > nf.min_val;
    let inc_enabled = nf.value < nf.max_val;
    let dec_lbl = kui::tr(ui, "Decrease", "减少");
    let inc_lbl = kui::tr(ui, "Increase", "增加");
    let ed_focused = ui.is_focused(nf.edit.id);

    var dec_btn = kui_ui::div(ui)
        .id_u64(dec_id)
        .role(kgpui::Role.Button)
        .aria_label(dec_lbl)
        .tab_index(if dec_enabled { 0 } else { -1 })
        .flex_none()
        .size(34.0)
        .rounded(4.0)
        .flex_row()
        .items_center()
        .justify_center()
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::glyph_icon(ui, kui::Glyph.Minus, 15.0, p.ink));
    if !dec_enabled { dec_btn = dec_btn.opacity(0.32); }

    var inc_btn = kui_ui::div(ui)
        .id_u64(inc_id)
        .role(kgpui::Role.Button)
        .aria_label(inc_lbl)
        .tab_index(if inc_enabled { 0 } else { -1 })
        .flex_none()
        .size(34.0)
        .rounded(4.0)
        .flex_row()
        .items_center()
        .justify_center()
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::glyph_icon(ui, kui::Glyph.Plus, 15.0, p.ink));
    if !inc_enabled { inc_btn = inc_btn.opacity(0.32); }

    let fmt_val = format_num_buf(nf.value);
    let display_txt = if ed_focused { nf.edit.text_value() } else { fmt_val };
    var center_val = kui_ui::div(ui)
        .id_u64(nf.edit.id)
        .role(kgpui::Role.TextInput)
        .aria_label(nf.label)
        .tab_index(0)
        .relative()
        .top(bump_y + slide_y)
        .h(28.0)
        .min_w(24.0)
        .px_pad(4.0)
        .rounded(4.0)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_text()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, display_txt)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );
    if ed_focused {
        center_val = center_val.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).bg(p.bright));
    }

    var mid_row = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(4.0)
        .child(center_val);
    if nf.suffix.len > 0 {
        mid_row = mid_row.child(
            kui_ui::text_el(ui, nf.suffix)
                .text_size(14.0)
                .text_color(p.secondary)
                .whitespace_nowrap()
                .flex_none()
        );
    }

    let strip = kui_ui::div(ui)
        .w_full()
        .min_h(44.0)
        .p(3.0)
        .gap(2.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(if ed_focused { p.faint } else { p.line })
        .flex_row()
        .items_center()
        .child(dec_btn)
        .child(mid_row)
        .child(inc_btn);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(196.0)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, nf.label)
                .text_size(14.0).line_height(20.0)
                .text_color(p.ink)
        )
        .child(strip);
    if nf.help.len > 0 {
        root = root.child(
            kui_ui::text_el(ui, nf.help)
                .text_size(12.0).line_height(17.0)
                .text_color(p.faint)
        );
    }
    return root, changed;
}

var seats_demos: NumberField[24] = [NumberField { id_str: "number-seats", .. }; 24];
var passes_demos: NumberField[24] = [NumberField { id_str: "number-passes", .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_seats .= seats_demos[ui.preview_slot];
    let g_passes .= passes_demos[ui.preview_slot];
    let session .= ui.state_of(kui_ui::eid_hash("demo:number_field:session"));
    if !session.initialized {
        session.initialized = true;
        g_seats = new("number-seats", "Seats", 8.0, 1.0, 100.0, 1.0);
        g_passes = new("number-passes", "Guest passes", 1.0, 0.0, 3.0, 1.0);
    }
    g_seats.label = kui::tr(ui, "Seats", "席位");
    g_seats.suffix = kui::tr(ui, "seats", "席位");
    g_passes.label = kui::tr(ui, "Guest passes", "访客通行证");
    g_passes.set_description(kui::tr(
        ui,
        "$4 each, up to 3 per workspace",
        "每份 4 美元，每个工作区最多 3 份",
    ));

    let price = g_seats.value * 12.5;
    let price_str = format_price_buf(price);
    var seats_desc: u8[>..] = [];
    if ui.chinese {
        seats_desc.append("每月 ");
        seats_desc.append(price_str);
        seats_desc.append(" 美元，按月计费");
    } else {
        seats_desc.append("$");
        seats_desc.append(price_str);
        seats_desc.append(" per month, billed monthly");
    }
    g_seats.set_description(seats_desc);

    let seats_el, seats_changed = g_seats.render(ui);
    if seats_changed {
        let p2 = g_seats.value * 12.5;
        let ps2 = format_price_buf(p2);
        var d2: u8[>..] = [];
        if ui.chinese {
            d2.append("每月 ");
            d2.append(ps2);
            d2.append(" 美元，按月计费");
        } else {
            d2.append("$");
            d2.append(ps2);
            d2.append(" per month, billed monthly");
        }
        g_seats.set_description(d2);
    }
    let passes_el, _ = g_passes.render(ui);

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(16.0)
        .child(seats_el)
        .child(passes_el)
}
