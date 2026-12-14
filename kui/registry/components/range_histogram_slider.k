// RangeHistogramSlider — A two-thumb numeric range paired with a histogram of the available values.
// Source-to-source pure-K port of KUI `registry/src/components/range_histogram_slider.rs`,
// `histogram_range_track.rs`, and `extra_story/inputs.rs`.

namespace kui_range_histogram_slider;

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

struct HistogramRangeChanged {
    changed: bool = false,
    low: f64 = 0.0,
    high: f64 = 0.0,
}

fn histogram(data: const f64[:], min_val: f64, max_val: f64, bins: i64) -> i64[>..] {
    var counts: i64[>..] = [];
    if min_val >= max_val || bins <= 0 || bins > 4096 { return counts; }
    for _ in 0..bins { counts.push(0); }
    let span = max_val - min_val;
    for v in data {
        if is_finite(v) && v >= min_val && v <= max_val {
            var idx = floor(((v - min_val) / span) * bins) as i64;
            if idx < 0 { idx = 0; }
            if idx >= bins { idx = bins - 1; }
            counts[idx] += 1;
        }
    }
    counts
}

struct RangeHistogramSlider {
    id_str: const u8[:],
    label: const u8[:],
    min_val: f64 = 0.0,
    max_val: f64 = 500.0,
    step: f64 = 5.0,
    low: f64 = 80.0,
    high: f64 = 260.0,
    bin_count: i64 = 32,
    prefix: const u8[:] = "$",
    width: f32 = 390.0,
}

fn new(id: const u8[:], label: const u8[:], min_val: f64, max_val: f64, step: f64, low: f64, high: f64, bins: i64 = 32) -> RangeHistogramSlider {
    let lo = min(max_val, max(min_val, low));
    let hi = min(max_val, max(lo, high));
    RangeHistogramSlider {
        id_str: id,
        label: label,
        min_val: min_val,
        max_val: max_val,
        step: max(0.01, step),
        low: lo,
        high: hi,
        bin_count: max(1, bins),
        prefix: "$",
        width: 390.0,
    }
}

fn format_price(prefix: const u8[:], v: f64) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(prefix);
    let rounded = round(v) as i64;
    let digits = str(rounded);
    for i in 0..digits.len {
        if i > 0 && ((digits.len - i) % 3) == 0 { out.push(','); }
        out.push(digits[i]);
    }
    out
}

fn count_in_range(data: const f64[:], low: f64, high: f64) -> i64 {
    var n: i64 = 0;
    for v in data {
        if is_finite(v) && v >= low && v <= high { n += 1; }
    }
    n
}

fn render(rhs: RangeHistogramSlider&, ui: kui_ui::Ui&, data: const f64[:]) -> kui_ui::El, HistogramRangeChanged {
    let p = kui::paint_get();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(rhs.id_str);
    let chart_id = kui_ui::eid_child(base, "chart");
    let track_id = kui_ui::eid_child(base, "track");
    let thumb0_id = kui_ui::eid_child(base, "thumb0");
    let thumb1_id = kui_ui::eid_child(base, "thumb1");
    let drag_id = kui_ui::eid_child(base, "drag");
    let anim_id = kui_ui::eid_child(base, "anim");

    let span = max(0.0001, rhs.max_val - rhs.min_val);
    let tb = ui.bounds_of(track_id);
    let cb = ui.bounds_of(chart_id);
    let rail_w: f32 = if tb.size.width > 24.0 { tb.size.width - 22.0 } else { max(120.0, rhs.width - 22.0) };
    let rail_left: f32 = tb.origin.x + 11.0;

    var drag_thumb: i64 = -1;
    {
        let ds .= ui.state_of(drag_id);
        if !ds.initialized {
            ds.initialized = true;
            ds.int_val = -1;
        }
        drag_thumb = ds.int_val;
    }

    var changed = false;

    // Clicking on the histogram chart moves the nearest thumb snapped to bin edge
    if ui.was_clicked(chart_id) && cb.size.width > 24.0 {
        let cw = cb.size.width - 22.0;
        let frac = kui_ui::clamp01((ui.mouse_pos.x - (cb.origin.x + 11.0)) / max(1.0, cw)) as f64;
        let raw_v = rhs.min_val + frac * span;
        let bin_w = span / rhs.bin_count;
        let bin_snap = rhs.min_val + round((raw_v - rhs.min_val) / bin_w) * bin_w;
        let stepped = rhs.min_val + round((bin_snap - rhs.min_val) / rhs.step) * rhs.step;
        let is_hi = abs(rhs.high - raw_v) < abs(rhs.low - raw_v);
        if is_hi {
            let nv = min(rhs.max_val, max(rhs.low, stepped));
            if abs(nv - rhs.high) > 0.001 { rhs.high = nv; changed = true; }
        } else {
            let nv = min(rhs.high, max(rhs.min_val, stepped));
            if abs(nv - rhs.low) > 0.001 { rhs.low = nv; changed = true; }
        }
    }

    // Track / thumb drag or click
    let pressing = ui.mouse_down_left && (ui.dragging_eid == track_id || ui.dragging_eid == thumb0_id || ui.dragging_eid == thumb1_id);
    let clicked = ui.was_clicked(track_id) || ui.was_clicked(thumb0_id) || ui.was_clicked(thumb1_id);
    if (pressing || clicked) && tb.size.width > 24.0 {
        let frac = kui_ui::clamp01((ui.mouse_pos.x - rail_left) / max(1.0, rail_w)) as f64;
        let raw_v = rhs.min_val + frac * span;
        if drag_thumb < 0 {
            if ui.dragging_eid == thumb1_id { drag_thumb = 1; }
            else if ui.dragging_eid == thumb0_id { drag_thumb = 0; }
            else if abs(rhs.high - raw_v) < abs(rhs.low - raw_v) { drag_thumb = 1; }
            else { drag_thumb = 0; }
        }
        let stepped = rhs.min_val + round((raw_v - rhs.min_val) / rhs.step) * rhs.step;
        if drag_thumb == 1 {
            let nv = min(rhs.max_val, max(rhs.low, stepped));
            if abs(nv - rhs.high) > 0.001 { rhs.high = nv; changed = true; }
        } else {
            let nv = min(rhs.high, max(rhs.min_val, stepped));
            if abs(nv - rhs.low) > 0.001 { rhs.low = nv; changed = true; }
        }
        if !pressing { drag_thumb = -1; }
    } else if !ui.mouse_down_left && drag_thumb >= 0 {
        drag_thumb = -1;
    }

    // Keyboard navigation on focused thumbs
    let f0 = ui.is_focused(thumb0_id);
    let f1 = ui.is_focused(thumb1_id);
    if f0 || f1 {
        let is_hi = f1;
        let cur = if is_hi { rhs.high } else { rhs.low };
        var next = cur;
        var hit = false;
        if ui.key_pressed_named("Left") || ui.key_pressed_named("Down") { next = cur - rhs.step; hit = true; }
        else if ui.key_pressed_named("Right") || ui.key_pressed_named("Up") { next = cur + rhs.step; hit = true; }
        else if ui.key_pressed_named("Home") { next = rhs.min_val; hit = true; }
        else if ui.key_pressed_named("End") { next = rhs.max_val; hit = true; }
        if hit {
            let stepped = rhs.min_val + round((next - rhs.min_val) / rhs.step) * rhs.step;
            if is_hi {
                let nv = min(rhs.max_val, max(rhs.low, stepped));
                if abs(nv - rhs.high) > 0.001 { rhs.high = nv; changed = true; }
            } else {
                let nv = min(rhs.high, max(rhs.min_val, stepped));
                if abs(nv - rhs.low) > 0.001 { rhs.low = nv; changed = true; }
            }
        }
    }

    {
        let ds .= ui.state_of(drag_id);
        ds.int_val = drag_thumb;
    }

    let tf0 = ((rhs.low - rhs.min_val) / span) as f32;
    let tf1 = ((rhs.high - rhs.min_val) / span) as f32;
    var f_lo = tf0;
    var f_hi = tf1;
    var need_anim = false;
    {
        let st .= ui.state_of(anim_id);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_snappy(tf0);
            st.secondary_slide = kui_ui::slide_snappy(tf1);
        }
        if drag_thumb == 0 { st.primary_slide.reset(tf0); } else { st.primary_slide.duration(tf0, 0.24, rm); }
        if drag_thumb == 1 { st.secondary_slide.reset(tf1); } else { st.secondary_slide.duration(tf1, 0.24, rm); }
        let v0, a0 = st.primary_slide.value(rm);
        let v1, a1 = st.secondary_slide.value(rm);
        f_lo = kui_ui::clamp01(v0);
        f_hi = kui_ui::clampf(v1, f_lo, 1.0);
        if a0 || a1 { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    // Header
    var range_str: u8[>..] = [];
    range_str.append(format_price(rhs.prefix, rhs.low));
    range_str.append(" – ");
    range_str.append(format_price(rhs.prefix, rhs.high));

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(16.0)
        .child(kui_ui::text_el(ui, rhs.label).text_size(14.0).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, range_str).text_size(14.0).font_mono().text_color(p.secondary).whitespace_nowrap().flex_none());

    // Histogram bars (32 bins with per-bin partial selection overlay)
    let bins = histogram(data, rhs.min_val, rhs.max_val, rhs.bin_count);
    var largest: i64 = 0;
    for c in bins { if c > largest { largest = c; } }

    var bars = kui_ui::div(ui)
        .id_u64(chart_id)
        .relative()
        .w_full()
        .h(76.0)
        .px_pad(11.0)
        .flex_row()
        .items_end()
        .gap(2.0)
        .cursor_pointer();

    let n_bins = bins.len;
    let bin_w_val = if n_bins > 0 { span / n_bins } else { 1.0 };
    for bi in 0..n_bins {
        let count_v = bins[bi];
        let b_start = rhs.min_val + bi * bin_w_val;
        let sel_s = kui_ui::clamp01(((rhs.low - b_start) / bin_w_val) as f32);
        let sel_e = kui_ui::clamp01(((rhs.high - b_start) / bin_w_val) as f32);
        let h_px: f32 = if count_v == 0 || largest == 0 {
            0.0
        } else {
            max(76.0 * 0.04, (count_v as f32) / largest * 76.0)
        };
        var bar = kui_ui::div(ui)
            .relative()
            .overflow_hidden()
            .flex_1()
            .min_w(0.0)
            .h(h_px)
            .rounded_tl(3.0)
            .rounded_tr(3.0)
            .rounded_bl(1.0)
            .rounded_br(1.0)
            .bg(p.ink.opacity(0.11));
        if sel_e > sel_s {
            bar = bar.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(0.0)
                    .bottom(0.0)
                    .left(0.0)
                    .w_pct(sel_e - sel_s)
                    .bg(p.bright)
            );
        }
        bars = bars.child(bar);
    }

    // Active vertical drag guide
    if drag_thumb >= 0 {
        let gf = if drag_thumb == 1 { f_hi } else { f_lo };
        bars = bars.child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .bottom(-14.0)
                .left(11.0 + gf * rail_w)
                .w(1.0)
                .bg(p.ink.opacity(0.40))
        );
    }

    // Dual-handle track overlaid right beneath the bars
    let rail = kui_ui::div(ui)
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
                .left(f_lo * rail_w)
                .top(14.0)
                .w(max(0.0, (f_hi - f_lo) * rail_w))
                .h(5.0)
                .rounded_full()
                .bg(p.bright)
        )
        .child(
            kui_ui::div(ui)
                .id_u64(thumb0_id)
                .role(kgpui::Role.Slider)
                .aria_label(rhs.label)
                .tab_index(0)
                .absolute()
                .top(5.5)
                .left(f_lo * rail_w - 11.0)
                .size(22.0)
                .rounded_full()
                .bg(p.panel)
                .border_1()
                .border_color(if drag_thumb == 0 { p.bright } else { p.faint })
                .shadow_sm()
                .cursor_pointer()
                .focus_ring(p.focus)
        )
        .child(
            kui_ui::div(ui)
                .id_u64(thumb1_id)
                .role(kgpui::Role.Slider)
                .aria_label(rhs.label)
                .tab_index(0)
                .absolute()
                .top(5.5)
                .left(f_hi * rail_w - 11.0)
                .size(22.0)
                .rounded_full()
                .bg(p.panel)
                .border_1()
                .border_color(if drag_thumb == 1 { p.bright } else { p.faint })
                .shadow_sm()
                .cursor_pointer()
                .focus_ring(p.focus)
        );

    let track_wrap = kui_ui::div(ui)
        .id_u64(track_id)
        .relative()
        .mt(-14.0)
        .w_full()
        .h(34.0)
        .px_pad(11.0)
        .cursor_pointer()
        .child(rail);

    let in_range = count_in_range(data, rhs.low, rhs.high);
    let footer = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Stays in Lisbon in this range", "里斯本符合该价格区间的房源"))
                .text_size(13.0)
                .text_color(p.secondary)
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(4.0)
                .flex_none()
                .child(kui_ui::text_el(ui, str(in_range)).text_size(13.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "of", "/"), " ", data.len)).text_size(13.0).font_mono().text_color(p.secondary).whitespace_nowrap())
        );

    let el = kui_ui::div(ui)
        .id_u64(base)
        .w(rhs.width)
        .max_w(rhs.width)
        .flex_col()
        .gap(12.0)
        .child(header)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .child(bars)
                .child(track_wrap)
        )
        .child(footer);

    return el, HistogramRangeChanged { changed: changed, low: rhs.low, high: rhs.high };
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let w_px: f32 = min(390.0, max(300.0, ui.viewport_w - 48.0));
    let sid = kui_ui::eid_hash("demo:range-histogram-slider:state");
    var lo: f64 = 80.0;
    var hi: f64 = 260.0;
    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.float_val = 80.0;
            st.float_val2 = 260.0;
        }
        lo = st.float_val;
        hi = st.float_val2;
    }

    // Exact upstream deterministic 480-stay Lisbon distribution from extra_story/inputs.rs
    var data: f64[>..] = [];
    for i in 0..480 {
        let a = ((i * 37 % 149) as f64) / 149.0;
        let b = ((i * 83 % 157) as f64) / 157.0;
        data.push(round((a + b) * 210.0));
    }

    var ctrl = new("kui-range-histogram", kui::tr(ui, "Price per night", "每晚价格"), 0.0, 500.0, 5.0, lo, hi, 32);
    ctrl.width = w_px;
    let el, _ = ctrl.render(ui, data);

    {
        let st .= ui.state_of(sid);
        st.float_val = ctrl.low as f32;
        st.float_val2 = ctrl.high as f32;
    }

    el
}
