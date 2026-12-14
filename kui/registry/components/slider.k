// Slider — Single and two-ended sliders with independent, non-crossing keyboard stops and elastic overscroll.
// Source-to-source pure-K port of KUI `registry/src/components/slider.rs` & `family_story/forms.rs`.

namespace kui_slider;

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

struct SlideValue {
    low: f64,
    high: f64 = 0.0,
    has_high: bool = false,
}

struct Slider {
    id_str: const u8[:],
    label: const u8[:],
    min_val: f64 = 0.0,
    max_val: f64 = 100.0,
    step: f64 = 1.0,
    value: SlideValue = SlideValue { low: 50.0, high: 50.0, has_high: false },
    prefix: const u8[:] = "",
    suffix: const u8[:] = "",
    width: f32 = 420.0,
}

fn new(id: const u8[:], label: const u8[:], min_val: f64, max_val: f64, step: f64, val: SlideValue) -> Slider {
    let lo = min(max_val, max(min_val, val.low));
    let hi = if val.has_high { min(max_val, max(lo, val.high)) } else { lo };
    Slider {
        id_str: id,
        label: label,
        min_val: min_val,
        max_val: max_val,
        step: max(0.0001, step),
        value: SlideValue { low: lo, high: hi, has_high: val.has_high },
        prefix: "",
        suffix: "",
        width: 420.0,
    }
}

fn with_prefix(s: Slider, prefix: const u8[:]) -> Slider {
    Slider { prefix: prefix, ..s }
}

fn with_suffix(s: Slider, suffix: const u8[:]) -> Slider {
    Slider { suffix: suffix, ..s }
}

fn format_slider_val(prefix: const u8[:], suffix: const u8[:], v: f64) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(prefix);
    let rounded = round(v) as i64;
    if abs(v - rounded) < 0.001 {
        let neg = rounded < 0;
        let mag = if neg { -rounded } else { rounded };
        if neg { out.push('-'); }
        let digits = str(mag);
        if prefix == "$" {
            for i in 0..digits.len {
                if i > 0 && ((digits.len - i) % 3) == 0 { out.push(','); }
                out.push(digits[i]);
            }
        } else {
            out.append(digits);
        }
    } else {
        let v100 = round(v * 100.0) as i64;
        let whole = v100 / 100;
        let frac = abs(v100 % 100);
        if frac % 10 == 0 {
            format(out, whole, ".", frac / 10);
        } else if frac < 10 {
            format(out, whole, ".0", frac);
        } else {
            format(out, whole, ".", frac);
        }
    }
    out.append(suffix);
    out
}

fn snap_step(s: const Slider&, raw: f64) -> f64 {
    let snapped = s.min_val + round((raw - s.min_val) / s.step) * s.step;
    min(s.max_val, max(s.min_val, snapped))
}

fn render(s: Slider&, ui: kui_ui::Ui&, detents: const f64[:]) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(s.id_str);
    let track_id = kui_ui::eid_child(base, "track");
    let thumb0_id = kui_ui::eid_child(base, "thumb0");
    let thumb1_id = kui_ui::eid_child(base, "thumb1");
    let drag_id = kui_ui::eid_child(base, "drag");
    let pos0_id = kui_ui::eid_child(base, "pos0");
    let pos1_id = kui_ui::eid_child(base, "pos1");

    let span = max(0.0001, s.max_val - s.min_val);
    let tb = ui.bounds_of(track_id);
    let rail_w: f32 = if tb.size.width > 24.0 { tb.size.width - 22.0 } else { max(120.0, s.width - 22.0) };
    let rail_left: f32 = tb.origin.x + 11.0;

    // Load drag state: int_val = -1 (none), 0 (low), 1 (high); float_val = last_thumb
    var drag_thumb: i64 = -1;
    var last_thumb: i64 = 0;
    {
        let ds .= ui.state_of(drag_id);
        if !ds.initialized {
            ds.initialized = true;
            ds.int_val = -1;
            ds.float_val = 0.0;
        }
        drag_thumb = ds.int_val;
        last_thumb = round(ds.float_val) as i64;
    }

    var changed = false;
    var active_stretch_frac: f32 = -999.0;

    let pressing_slider = ui.mouse_down_left && (ui.dragging_eid == track_id || ui.dragging_eid == thumb0_id || ui.dragging_eid == thumb1_id);
    let clicked_slider = ui.was_clicked(track_id) || ui.was_clicked(thumb0_id) || ui.was_clicked(thumb1_id);

    if (pressing_slider || clicked_slider) && tb.size.width > 24.0 {
        let raw_f = ((ui.mouse_pos.x - rail_left) / max(1.0, rail_w)) as f64;
        let raw_v = s.min_val + raw_f * span;

        if drag_thumb < 0 {
            if ui.dragging_eid == thumb1_id && s.value.has_high {
                drag_thumb = 1;
            } else if ui.dragging_eid == thumb0_id {
                drag_thumb = 0;
            } else if s.value.has_high && abs(s.value.high - raw_v) < abs(s.value.low - raw_v) {
                drag_thumb = 1;
            } else {
                drag_thumb = 0;
            }
            last_thumb = drag_thumb;
        }

        // Apply optional detent snapping (within 8px)
        var target_v = raw_v;
        if detents.len > 0 {
            let tol = span * 8.0 / max(1.0, rail_w);
            var best_d = tol + 1.0;
            for dv in detents {
                let d = abs(dv - raw_v);
                if d <= tol && d < best_d {
                    best_d = d;
                    target_v = dv;
                }
            }
        }

        let is_high = drag_thumb == 1 && s.value.has_high;
        let stop_lo = if is_high { s.value.low } else { s.min_val };
        let stop_hi = if is_high { s.max_val } else if s.value.has_high { s.value.high } else { s.max_val };
        let clamped_stop = min(stop_hi, max(stop_lo, target_v));

        // Elastic overscroll past stop (exact upstream formula: outside * 0.55 / (1 + |outside| * 0.55 / 9))
        let outside = (target_v - clamped_stop) / span * rail_w;
        let resistance = if rm { 0.0 } else { outside * 0.55 / (1.0 + abs(outside) * 0.55 / 9.0) };
        active_stretch_frac = (((clamped_stop - s.min_val) / span) + resistance / rail_w) as f32;

        let snapped = min(stop_hi, max(stop_lo, snap_step(s, target_v)));
        if is_high {
            if abs(snapped - s.value.high) > 0.0001 {
                s.value.high = snapped;
                changed = true;
            }
        } else {
            if abs(snapped - s.value.low) > 0.0001 {
                s.value.low = snapped;
                changed = true;
            }
        }

        if !pressing_slider {
            drag_thumb = -1;
            let ds .= ui.state_of(drag_id);
            ds.clock.restart(rm);
        }
    } else if !ui.mouse_down_left && drag_thumb >= 0 {
        drag_thumb = -1;
        let ds .= ui.state_of(drag_id);
        ds.clock.restart(rm);
    }

    // Keyboard support on focused thumbs
    let f0 = ui.is_focused(thumb0_id);
    let f1 = s.value.has_high && ui.is_focused(thumb1_id);
    if f0 || f1 {
        let is_high = f1;
        let cur = if is_high { s.value.high } else { s.value.low };
        var next = cur;
        var key_hit = false;
        if ui.key_pressed_named("Left") || ui.key_pressed_named("Down") {
            next = cur - s.step;
            key_hit = true;
        } else if ui.key_pressed_named("Right") || ui.key_pressed_named("Up") {
            next = cur + s.step;
            key_hit = true;
        } else if ui.key_pressed_named("Home") {
            next = s.min_val;
            key_hit = true;
        } else if ui.key_pressed_named("End") {
            next = s.max_val;
            key_hit = true;
        }
        if key_hit {
            let stop_lo = if is_high { s.value.low } else { s.min_val };
            let stop_hi = if is_high { s.max_val } else if s.value.has_high { s.value.high } else { s.max_val };
            let snapped = min(stop_hi, max(stop_lo, snap_step(s, next)));
            if is_high {
                if abs(snapped - s.value.high) > 0.0001 { s.value.high = snapped; changed = true; }
            } else {
                if abs(snapped - s.value.low) > 0.0001 { s.value.low = snapped; changed = true; }
            }
            last_thumb = if is_high { 1 } else { 0 };
            let ds .= ui.state_of(drag_id);
            ds.clock.restart(rm);
        }
    }

    var linger = false;
    var need_anim = false;
    {
        let ds .= ui.state_of(drag_id);
        ds.int_val = drag_thumb;
        ds.float_val = last_thumb;
        let lt, la = ds.clock.time(0.70, rm);
        linger = lt < 0.70 && la;
        if la { need_anim = true; }
    }

    let target_f0 = ((s.value.low - s.min_val) / span) as f32;
    let target_f1 = if s.value.has_high { ((s.value.high - s.min_val) / span) as f32 } else { target_f0 };

    var frac0 = target_f0;
    var bubble0: f32 = 0.0;
    {
        let p0 .= ui.state_of(pos0_id);
        if !p0.initialized {
            p0.initialized = true;
            p0.primary_slide = kui_ui::slide_snappy(target_f0);
            p0.secondary_slide = kui_ui::slide_snappy(0.0);
        }
        if drag_thumb == 0 && active_stretch_frac > -100.0 {
            p0.primary_slide.reset(active_stretch_frac);
        } else {
            p0.primary_slide.duration(target_f0, 0.26, rm);
        }
        let show0 = drag_thumb == 0 || (last_thumb == 0 && linger) || ui.is_focus_visible(thumb0_id);
        p0.secondary_slide.duration(if show0 { 1.0 } else { 0.0 }, if show0 { 0.26 } else { 0.16 }, rm);
        let fv, fa = p0.primary_slide.value(rm);
        let bv, ba = p0.secondary_slide.value(rm);
        frac0 = fv;
        bubble0 = kui_ui::clamp01(bv);
        if fa || ba { need_anim = true; }
    }

    var frac1 = target_f1;
    var bubble1: f32 = 0.0;
    if s.value.has_high {
        let p1 .= ui.state_of(pos1_id);
        if !p1.initialized {
            p1.initialized = true;
            p1.primary_slide = kui_ui::slide_snappy(target_f1);
            p1.secondary_slide = kui_ui::slide_snappy(0.0);
        }
        if drag_thumb == 1 && active_stretch_frac > -100.0 {
            p1.primary_slide.reset(active_stretch_frac);
        } else {
            p1.primary_slide.duration(target_f1, 0.26, rm);
        }
        let show1 = drag_thumb == 1 || (last_thumb == 1 && linger) || ui.is_focus_visible(thumb1_id);
        p1.secondary_slide.duration(if show1 { 1.0 } else { 0.0 }, if show1 { 0.26 } else { 0.16 }, rm);
        let fv, fa = p1.primary_slide.value(rm);
        let bv, ba = p1.secondary_slide.value(rm);
        frac1 = fv;
        bubble1 = kui_ui::clamp01(bv);
        if fa || ba { need_anim = true; }
    }

    if need_anim { ui.request_animation_frame(); }

    let origin_f = if s.value.has_high { kui_ui::clamp01(frac0) } else { 0.0 };
    let end_f = kui_ui::clampf(if s.value.has_high { frac1 } else { frac0 }, origin_f, 1.0);

    var rail = kui_ui::div(ui)
        .relative()
        .w_full()
        .h(34.0)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(14.0)
                .w_full()
                .h(5.0)
                .rounded_full()
                .bg(p.hover)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(origin_f * rail_w)
                .top(14.0)
                .w(max(0.0, (end_f - origin_f) * rail_w))
                .h(5.0)
                .rounded_full()
                .bg(p.bright)
        );

    // Optional detent ticks
    for dv in detents {
        let df = kui_ui::clamp01(((dv - s.min_val) / span) as f32);
        rail = rail.child(
            kui_ui::div(ui)
                .absolute()
                .left(df * rail_w - 1.0)
                .top(12.0)
                .w(2.0)
                .h(9.0)
                .bg(p.faint)
        );
    }

    // Thumbs + floating value bubbles
    let thumb_count: i64 = if s.value.has_high { 2 } else { 1 };
    for ti in 0..thumb_count {
        let is_high = ti == 1;
        let anchor = if is_high { frac1 } else { frac0 };
        let lift = if is_high { bubble1 } else { bubble0 };
        let active = drag_thumb == ti;
        let val = if is_high { s.value.high } else { s.value.low };
        let grow_f: f32 = if active { 0.16 * lift } else { 0.0 };
        let side: f32 = 22.0 * (1.0 + grow_f);
        let tid = if is_high { thumb1_id } else { thumb0_id };
        let val_str = format_slider_val(s.prefix, s.suffix, val);

        if lift > 0.02 {
            let bw: f32 = max(44.0, (val_str.len as f32) * 8.4 + 16.0);
            let cx = kui_ui::clampf(anchor * rail_w, bw * 0.5, max(bw * 0.5, rail_w - bw * 0.5));
            rail = rail.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(cx - bw * 0.5)
                    .top(-28.0 + (1.0 - lift) * 5.0)
                    .h(26.0)
                    .w(bw)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .rounded(r)
                    .bg(p.bright)
                    .opacity(lift)
                    .child(kui_ui::text_el(ui, val_str).text_size(13.0).font_medium().text_color(p.inverse).whitespace_nowrap())
            );
        }

        let thumb = kui_ui::div(ui)
            .id_u64(tid)
            .role(kgpui::Role.Slider)
            .aria_label(s.label)
            .tab_index(0)
            .absolute()
            .top(16.5 - side * 0.5)
            .left(anchor * rail_w - side * 0.5)
            .size(side)
            .rounded_full()
            .bg(p.panel)
            .border_1()
            .border_color(if active { p.bright } else { p.faint })
            .shadow_sm()
            .cursor_pointer()
            .focus_ring(p.focus);
        rail = rail.child(thumb);
    }

    var readout: u8[>..] = [];
    if s.value.has_high {
        let lo_s = format_slider_val(s.prefix, s.suffix, s.value.low);
        let hi_s = format_slider_val(s.prefix, s.suffix, s.value.high);
        readout.append(lo_s);
        readout.append(" – ");
        readout.append(hi_s);
    } else {
        readout = format_slider_val(s.prefix, s.suffix, s.value.low);
    }

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(kui_ui::text_el(ui, s.label).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, readout).text_size(14.0).font_mono().text_color(p.secondary).whitespace_nowrap().flex_none());

    let track_wrap = kui_ui::div(ui)
        .id_u64(track_id)
        .relative()
        .w_full()
        .h(34.0)
        .px_pad(11.0)
        .cursor_pointer()
        .child(rail);

    let el = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(s.width)
        .flex_col()
        .gap(4.0)
        .child(header)
        .child(track_wrap);

    return el, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let w_px: f32 = min(420.0, max(300.0, ui.viewport_w - 48.0));

    let bud_sid = kui_ui::eid_hash("demo:slider:budget:state");
    let vol_sid = kui_ui::eid_hash("demo:slider:volume:state");
    let mute_id = kui_ui::eid_hash("demo:slider:mute");

    var bud_lo: f64 = 2000.0;
    var bud_hi: f64 = 8000.0;
    {
        let st .= ui.state_of(bud_sid);
        if !st.initialized {
            st.initialized = true;
            st.float_val = 2000.0;
            st.float_val2 = 8000.0;
        }
        bud_lo = st.float_val;
        bud_hi = st.float_val2;
    }

    var vol_v: f64 = 60.0;
    var prior_vol: f64 = 60.0;
    {
        let st .= ui.state_of(vol_sid);
        if !st.initialized {
            st.initialized = true;
            st.float_val = 60.0;
            st.float_val2 = 60.0;
        }
        vol_v = st.float_val;
        prior_vol = st.float_val2;
    }

    if ui.was_clicked(mute_id) {
        if vol_v > 0.0 {
            prior_vol = vol_v;
            vol_v = 0.0;
        } else {
            vol_v = max(1.0, prior_vol);
        }
    }

    var budget = new("kui-slider-budget", kui::tr(ui, "Budget", "预算"), 0.0, 10000.0, 250.0, SlideValue { low: bud_lo, high: bud_hi, has_high: true })
        .with_prefix("$");
    budget.width = w_px;
    let empty_detents: f64[0] = [];
    let bud_el, _ = budget.render(ui, empty_detents);

    var volume = new("kui-slider-volume", kui::tr(ui, "Volume", "音量"), 0.0, 100.0, 1.0, SlideValue { low: vol_v, high: vol_v, has_high: false })
        .with_suffix("%");
    volume.width = w_px;
    let vol_el, _ = volume.render(ui, empty_detents);

    {
        let st .= ui.state_of(bud_sid);
        st.float_val = budget.value.low as f32;
        st.float_val2 = budget.value.high as f32;
    }
    {
        let st .= ui.state_of(vol_sid);
        st.float_val = volume.value.low as f32;
        st.float_val2 = prior_vol as f32;
    }

    // Exact 32 shortlisted studio prices from upstream family_story/forms.rs
    let prices: i64[32] = [
        300, 700, 1200, 1500, 1900, 2000, 2150, 2300, 2450, 2600, 2850, 3100, 3300,
        3700, 3900, 4100, 4300, 4500, 4900, 5000, 5400, 5700, 6200, 6500, 7100,
        7500, 7900, 8000, 8200, 8700, 9300, 10000,
    ];
    var matching: i64 = 0;
    for pr in prices {
        let pf = pr as f64;
        if pf >= budget.value.low && pf <= budget.value.high { matching += 1; }
    }
    let studio_note = if zh {
        str("32 家候选工作室中有 ", matching, " 家报价在此范围内")
    } else {
        str(matching, " of 32 shortlisted studios quote in this range")
    };

    let marks: const u8[:][5] = ["0%", "25%", "50%", "75%", "100%"];
    var mark_row = kui_ui::div(ui).w_full().flex_row().items_center().justify_between();
    for m in marks {
        mark_row = mark_row.child(kui_ui::text_el(ui, m).text_size(12.0).text_color(p.faint));
    }

    let mute_btn = kui_ui::div(ui)
        .id_u64(mute_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Mute / unmute", "静音／恢复"))
        .tab_index(0)
        .h(34.0)
        .px_pad(14.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Mute / unmute", "静音／恢复"))
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    kui_ui::div(ui)
        .w(w_px)
        .max_w(420.0)
        .flex_col()
        .gap(20.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(4.0)
                .child(bud_el)
                .child(kui_ui::text_el(ui, studio_note).text_size(12.0).text_color(p.secondary))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(2.0)
                .child(vol_el)
                .child(mark_row)
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .child(mute_btn)
        )
}
