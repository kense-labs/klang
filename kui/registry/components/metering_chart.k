// MeteringChart — Daily usage metering bar chart with blue-to-lilac gradients, live Today bar,
// floating inverted-contrast breakdown popover, and rolling totals.
// Source-to-source port of upstream KUI registry/src/components/metering_chart.rs.

namespace kui_metering_chart;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import engine.motion;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.presentation;
import primitives.brand_mark;
import components.pro_chrome;

struct MeteringTotal {
    label_en: const u8[:],
    label_zh: const u8[:],
    value: f32,
}

struct MeteringBreakdownPart {
    label_en: const u8[:],
    label_zh: const u8[:],
    pct: i64,
}

struct State {
    id_str: const u8[:],
    pinned_day: i64 = -1,
    burst_calls: i64 = 0,
    live: bool = true,
}

fn new(id: const u8[:] = "metering-chart") -> State {
    State { id_str: id, pinned_day: -1, burst_calls: 0, live: true }
}

fn meter_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { lo } else if v > hi { hi } else { v }
}

fn meter_nice_ceiling(max_val: f32) -> f32 {
    if max_val <= 1500.0 { return 1500.0; }
    if max_val <= 3000.0 { return 3000.0; }
    if max_val <= 4500.0 { return 4500.0; }
    if max_val <= 6000.0 { return 6000.0; }
    if max_val <= 9000.0 { return 9000.0; }
    12000.0
}

fn meter_ramp(t: f32) -> kgpui::Hsla {
    let c0 = kui_ui::rgb(0x78b7ff);
    let c1 = kui_ui::rgb(0x9da8ff);
    let c2 = kui_ui::rgb(0xc19bff);
    let c3 = kui_ui::rgb(0xdc94ef);
    let pos = meter_clamp(t, 0.0, 1.0) * 3.0;
    if pos < 1.0 {
        kui_ui::mix_color(c0, c1, pos)
    } else if pos < 2.0 {
        kui_ui::mix_color(c1, c2, pos - 1.0)
    } else {
        kui_ui::mix_color(c2, c3, pos - 2.0)
    }
}

fn meter_dock_prox(dist: f32) -> f32 {
    let ad = if dist < 0.0 { -dist } else { dist };
    let t = meter_clamp(1.0 - ad / 2.65, 0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

fn meter_fmt_axis(v: f32) -> u8[>..] {
    if v <= 0.5 { return str("0"); }
    if v >= 1000.0 {
        let k10 = ((v / 100.0) + 0.5) as i64;
        let whole = k10 / 10;
        let frac = k10 % 10;
        if frac == 0 {
            str(whole, "k")
        } else {
            str(whole, ".", frac, "k")
        }
    } else {
        str((v + 0.5) as i64)
    }
}

fn meter_fmt_2dec(v: f32, pre: const u8[:], suf: const u8[:]) -> u8[>..] {
    let scaled = ((v * 100.0) + 0.5) as i64;
    let whole = scaled / 100;
    let frac = scaled % 100;
    if frac < 10 {
        str(pre, whole, ".0", frac, suf)
    } else {
        str(pre, whole, ".", frac, suf)
    }
}

fn meter_fmt_1dec(v: f32, pre: const u8[:], suf: const u8[:]) -> u8[>..] {
    let scaled = ((v * 10.0) + 0.5) as i64;
    let whole = scaled / 10;
    let frac = scaled % 10;
    str(pre, whole, ".", frac, suf)
}

fn meter_fmt_comma(n: i64) -> u8[>..] {
    if n >= 1000 {
        let hi = n / 1000;
        let lo = n % 1000;
        if lo < 10 {
            str(hi, ",00", lo)
        } else if lo < 100 {
            str(hi, ",0", lo)
        } else {
            str(hi, ",", lo)
        }
    } else {
        str(n)
    }
}

fn meter_day_label(idx: i64, en: bool) -> u8[>..] {
    if idx == 20 {
        if en { str("Today") } else { str("今日") }
    } else {
        if en { str("Sep ", idx + 1) } else { str("9月", idx + 1, "日") }
    }
}

fn meter_add_top_rounded_bar(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    rad: f32,
    col: kgpui::Hsla,
) {
    let w = x1 - x0;
    let h = y1 - y0;
    if w <= 0.5 || h <= 0.5 { return; }
    var r = rad;
    if r > w * 0.48 { r = w * 0.48; }
    if r > h * 0.48 { r = h * 0.48; }
    pb.reset();
    pb.move_to(kui_ui::point(x0, y1));
    pb.line_to(kui_ui::point(x0, y0 + r));
    pb.quad_to(kui_ui::point(x0, y0), kui_ui::point(x0 + r, y0));
    pb.line_to(kui_ui::point(x1 - r, y0));
    pb.quad_to(kui_ui::point(x1, y0), kui_ui::point(x1, y0 + r));
    pb.line_to(kui_ui::point(x1, y1));
    pb.close();
    pb.fill_into(dl, col);
}

fn meter_brand_badge(ui: kui_ui::Ui&, idx: i64, ink: kgpui::Hsla) -> kui_ui::El {
    if idx == 0 {
        kui::brand_mark_el(ui, kui::BrandMark.GitHub, 12.0, ink)
    } else if idx == 1 {
        kui::brand_mark_el(ui, kui::BrandMark.Slack, 12.0, ink)
    } else if idx == 2 {
        kui::brand_mark_el(ui, kui::BrandMark.Notion, 12.0, ink)
    } else if idx == 3 {
        kui::brand_mark_el(ui, kui::BrandMark.Figma, 12.0, ink)
    } else {
        kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(ink.opacity(0.45))
    }
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let dark = p.dark;
    let en = !ui.chinese;
    let base = kui_ui::eid_hash(st.id_str);
    let live_id = kui_ui::eid_child(base, "live-toggle");
    let burst_id = kui_ui::eid_child(base, "burst-btn");
    let clear_id = kui_ui::eid_child(base, "clear-pin");

    if ui.was_clicked(live_id) { st.live = !st.live; }
    if ui.was_clicked(burst_id) {
        st.burst_calls = st.burst_calls + 320;
        if st.burst_calls > 4800 { st.burst_calls = 0; }
    }
    if ui.was_clicked(clear_id) { st.pinned_day = -1; }

    // Exact 21-day API calls counts (Sep 1 .. Today) from metering_chart.rs.
    let base_counts: f32[21] = [
        1870.0, 2290.0, 2860.0, 2410.0, 3120.0, 1640.0, 1490.0,
        2980.0, 3340.0, 3680.0, 3420.0, 3890.0, 2150.0, 1920.0,
        3510.0, 3960.0, 4180.0, 3740.0, 4090.0, 2680.0, 3240.0,
    ];

    // Live breathing pulse on Today's bar and Live dot.
    let clk_id = kui_ui::eid_child(base, "pulse-clk");
    var pulse_wave: f32 = 1.0;
    var sheen_pos: f32 = -1.0;
    {
        let clk_s .= ui.state_of(clk_id);
        if !clk_s.initialized {
            clk_s.initialized = true;
            clk_s.clock = kui_ui::phase_clock_new();
            clk_s.clock.restart(ui.reduced_motion);
        }
        if st.live && !ui.reduced_motion {
            let t_live = clk_s.clock.age(ui.reduced_motion);
            pulse_wave = 0.5 + 0.5 * sin(t_live * 2.6);
            let frac = (t_live / 2.4) - floor(t_live / 2.4);
            sheen_pos = meter_clamp(frac * 1.6 - 0.3, 0.0, 1.0);
            ui.needs_redraw = true;
        }
    }

    // Detect hovered / clicked day across the 21 interactive bar slots.
    var hovered_day: i64 = -1;
    var di: i64 = 0;
    while di < 21 {
        let slot_id = kui_ui::eid_child(base, str("day-", di));
        if ui.was_clicked(slot_id) {
            if st.pinned_day == di { st.pinned_day = -1; } else { st.pinned_day = di; }
        }
        if ui.is_hovered(slot_id) {
            hovered_day = di;
        }
        di += 1;
    }

    let active_day: i64 = if hovered_day >= 0 { hovered_day } else { st.pinned_day };
    let burst_f: f32 = st.burst_calls as f32;

    // Effective counts and nice axis ceiling.
    var counts: f32[21] = [0.0; 21];
    var max_v: f32 = 0.0;
    di = 0;
    while di < 21 {
        var v = base_counts[di];
        if di == 20 { v = v + burst_f; }
        counts[di] = v;
        if v > max_v { max_v = v; }
        di += 1;
    }
    let target_ceil = meter_nice_ceiling(max_v);

    // Smoothly spring ceiling & totals.
    let ceil_id = kui_ui::eid_child(base, "ceil-spring");
    var anim_ceil: f32 = target_ceil;
    {
        let ceil_s .= ui.state_of(ceil_id);
        if !ceil_s.initialized {
            ceil_s.initialized = true;
            ceil_s.primary_slide = kui_ui::slide_new(target_ceil);
        }
        ceil_s.primary_slide.set(target_ceil, ui.reduced_motion);
        let c_v, c_act = ceil_s.primary_slide.value(ui.reduced_motion);
        anim_ceil = c_v;
        if c_act { ui.needs_redraw = true; }
    }

    let vol_target = 52.05 + burst_f * 0.00084;
    let evt_target = 62.46 + burst_f / 1000.0;
    let tot_id = kui_ui::eid_child(base, "tot-spring");
    var anim_vol: f32 = vol_target;
    var anim_evt: f32 = evt_target;
    {
        let tot_s .= ui.state_of(tot_id);
        if !tot_s.initialized {
            tot_s.initialized = true;
            tot_s.primary_slide = kui_ui::slide_new(vol_target);
            tot_s.secondary_slide = kui_ui::slide_new(evt_target);
        }
        tot_s.primary_slide.set(vol_target, ui.reduced_motion);
        tot_s.secondary_slide.set(evt_target, ui.reduced_motion);
        let av, vol_act = tot_s.primary_slide.value(ui.reduced_motion);
        let ae, evt_act = tot_s.secondary_slide.value(ui.reduced_motion);
        anim_vol = av;
        anim_evt = ae;
        if vol_act || evt_act { ui.needs_redraw = true; }
    }

    // Spring-morph bar heights & Dock-like proximity highlights.
    var bar_ratios: f32[21] = [0.0; 21];
    var bar_prox: f32[21] = [0.0; 21];
    di = 0;
    while di < 21 {
        let bid = kui_ui::eid_child(base, str("bs-", di));
        let tgt_r = meter_clamp(counts[di] / anim_ceil, 0.03, 1.0);
        let tgt_p: f32 = if active_day >= 0 {
            meter_dock_prox((di - active_day) as f32)
        } else {
            0.0
        };
        {
            let bs .= ui.state_of(bid);
            if !bs.initialized {
                bs.initialized = true;
                bs.primary_slide = kui_ui::slide_new(tgt_r);
                bs.hover_slide = kui_ui::slide_snappy(tgt_p);
            }
            bs.primary_slide.set(tgt_r, ui.reduced_motion);
            bs.hover_slide.set(tgt_p, ui.reduced_motion);
            let br_val, br_act = bs.primary_slide.value(ui.reduced_motion);
            let bp_val, bp_act = bs.hover_slide.value(ui.reduced_motion);
            bar_ratios[di] = br_val;
            bar_prox[di] = meter_clamp(bp_val, 0.0, 1.0);
            if br_act || bp_act { ui.needs_redraw = true; }
        }
        di += 1;
    }

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let grid_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.13) } else { kgpui::hsla(0.0, 0.0, 0.46, 0.22) };
    let accent = kui_ui::rgb(0x5e5cff);

    // Header row: title + Real-time pulsing pill | period caption + "+320 calls" button.
    let live_dot_col = if st.live {
        if dark { kui_ui::rgb(0x5fc88a) } else { kui_ui::rgb(0x1e8a4f) }
    } else {
        p.muted
    };
    let live_bg = if st.live {
        live_dot_col.opacity(if dark { 0.16 } else { 0.11 })
    } else {
        p.subtle
    };
    let live_txt = if st.live { kui::tr(ui, "Real-time", "实时") } else { kui::tr(ui, "Paused", "已暂停") };
    let live_pill = kui_ui::div(ui)
        .id_u64(live_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
        .flex_none().h(20.0).px_pad(7.0).rounded_full().bg(live_bg)
        .flex_row().items_center().gap(5.0)
        .child(
            kui_ui::div(ui).size(6.0).flex_none().rounded_full()
                .bg(live_dot_col.opacity(0.45 + 0.55 * pulse_wave))
        )
        .child(kui_ui::text_el(ui, live_txt).text_size(11.0).font_medium().whitespace_nowrap().text_color(live_dot_col));

    let burst_btn = kui_ui::div(ui)
        .id_u64(burst_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
        .flex_none().h(24.0).px_pad(9.0).rounded(6.0)
        .bg(accent.opacity(if dark { 0.18 } else { 0.10 }))
        .hover_bg(accent.opacity(if dark { 0.28 } else { 0.17 }))
        .border_1().border_color(accent.opacity(0.28))
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, kui::tr(ui, "+320 calls", "+320 调用")).text_size(11.0).font_semibold().whitespace_nowrap().text_color(if dark { kui_ui::rgb(0x9ca4ff) } else { accent }));

    let header = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "API calls", "API 调用量")).text_size(15.0).font_semibold().whitespace_nowrap().text_color(p.ink))
                .child(live_pill)
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Sep 1 – Sep 21", "9月1日 – 9月21日")).text_size(11.5).whitespace_nowrap().text_color(p.muted))
                .child(burst_btn)
        );

    // Rolling summary totals row.
    let totals_row = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().gap(20.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Total volume", "累计用量额")).text_size(12.0).whitespace_nowrap().text_color(p.muted))
                .child(kui_ui::text_el(ui, meter_fmt_2dec(anim_vol, "$", "k")).text_size(13.5).font_semibold().font_mono().whitespace_nowrap().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Total events", "累计事件数")).text_size(12.0).whitespace_nowrap().text_color(p.muted))
                .child(kui_ui::text_el(ui, meter_fmt_1dec(anim_evt, "", "k")).text_size(13.5).font_semibold().font_mono().whitespace_nowrap().text_color(p.ink))
        );

    // Compute per-tool whole percentages (summing strictly to 100%) for inspected day (defaults to Today).
    let show_day = if active_day >= 0 { active_day } else { 20 };
    let show_val = counts[show_day];
    let d_f: f32 = show_day as f32;
    let w0 = 0.32 + 0.06 * sin(d_f * 0.7);
    let w1 = 0.27 + 0.04 * cos(d_f * 1.1);
    let w2 = 0.15 + 0.03 * sin(d_f * 0.5);
    let w3: f32 = 0.10;
    let w_other_raw = 1.0 - (w0 + w1 + w2 + w3);
    let w4 = if w_other_raw > 0.05 { w_other_raw } else { 0.05 };
    let w_sum = w0 + w1 + w2 + w3 + w4;
    let raw_p: f32[5] = [
        (w0 / w_sum) * 100.0,
        (w1 / w_sum) * 100.0,
        (w2 / w_sum) * 100.0,
        (w3 / w_sum) * 100.0,
        (w4 / w_sum) * 100.0,
    ];
    var pcts: i64[5] = [0; 5];
    var rems: f32[5] = [0.0; 5];
    var sum_fl: i64 = 0;
    var k: i64 = 0;
    while k < 5 {
        let fl = floor(raw_p[k]) as i64;
        pcts[k] = fl;
        rems[k] = raw_p[k] - (fl as f32);
        sum_fl += fl;
        k += 1;
    }
    var deficit = 100 - sum_fl;
    while deficit > 0 {
        var best_k: i64 = 0;
        var best_r: f32 = -1.0;
        k = 0;
        while k < 5 {
            if rems[k] > best_r { best_r = rems[k]; best_k = k; }
            k += 1;
        }
        pcts[best_k] = pcts[best_k] + 1;
        rems[best_k] = -2.0;
        deficit -= 1;
    }

    let tool_names: const u8[:][5] = [
        "GitHub", "Slack", "Notion", "Figma", if en { "Other" } else { "其他" },
    ];
    let day_title = meter_day_label(show_day, en);
    let calls_str = meter_fmt_comma((show_val + 0.5) as i64);
    let calls_unit = kui::tr(ui, " calls", " 次调用");

    // Vector GPU Bar Plot (responsive width up to 492px).
    let plot_w: f32 = meter_clamp(ui.viewport_w - 84.0, 340.0, 492.0);
    let plot_h: f32 = 172.0;
    let pad_l: f32 = 34.0;
    let pad_r: f32 = 8.0;
    let pad_t: f32 = 12.0;
    let pad_b: f32 = 22.0;
    let chart_w = plot_w - pad_l - pad_r;
    let chart_h = plot_h - pad_t - pad_b;
    let base_y = pad_t + chart_h;
    let slot_w = chart_w / 21.0;

    var dl = kui_ui::DrawList {};
    var pb = kui_ui::PathBuilder {};

    // 4 horizontal dashed gridlines (0, 1/3, 2/3, 1.0 of ceiling).
    var gi: i64 = 0;
    while gi <= 3 {
        let frac = (gi as f32) / 3.0;
        let gy = base_y - frac * chart_h;
        if gi == 0 {
            pb.reset();
            pb.move_to(kui_ui::point(pad_l, gy));
            pb.line_to(kui_ui::point(plot_w - pad_r, gy));
            pb.stroke_into(dl, 1.0, grid_c, false);
        } else {
            var dx = pad_l;
            while dx < plot_w - pad_r - 2.0 {
                let x_end = if dx + 4.0 < plot_w - pad_r { dx + 4.0 } else { plot_w - pad_r };
                pb.reset();
                pb.move_to(kui_ui::point(dx, gy));
                pb.line_to(kui_ui::point(x_end, gy));
                pb.stroke_into(dl, 1.0, grid_c, false);
                dx += 8.0;
            }
        }
        gi += 1;
    }

    // Draw 21 blue-to-lilac gradient bars + live accented Today bar.
    let has_spot = active_day >= 0;
    di = 0;
    while di < 21 {
        let is_today = di == 20;
        let is_exact = active_day == di;
        let prox = bar_prox[di];
        let bw = slot_w * (0.64 + 0.14 * prox);
        let cx = pad_l + ((di as f32) + 0.5) * slot_w;
        let x0 = cx - bw * 0.5;
        let x1 = cx + bw * 0.5;
        let bh = bar_ratios[di] * chart_h;
        let y0 = base_y - bh;

        var base_col = if is_today && st.live { accent } else { meter_ramp((di as f32) / 20.0) };
        if is_exact {
            base_col = kui_ui::mix_color(base_col, if dark { kui_ui::rgb(0xffffff) } else { accent }, 0.18);
        }
        let dim_a: f32 = if has_spot { 0.34 + 0.66 * prox } else { 1.0 };

        let bot_col = base_col.opacity((if dark { 0.70 } else { 0.78 }) * dim_a);
        let top_col = kui_ui::mix_color(base_col, kui_ui::rgb(0xffffff), if dark { 0.16 } else { 0.22 })
            .opacity((if dark { 0.94 } else { 0.96 }) * dim_a);
        meter_add_top_rounded_bar(pb, dl, x0, y0, x1, base_y, 3.5, bot_col);
        if bh > 12.0 {
            meter_add_top_rounded_bar(pb, dl, x0, y0, x1, y0 + bh * 0.56, 3.5, top_col);
        }

        if is_today && st.live && bh > 18.0 {
            let sy = base_y - sheen_pos * (bh - 10.0) - 8.0;
            if sy > y0 + 2.0 && sy + 8.0 < base_y {
                pb.reset();
                pb.add_rect(x0 + 1.0, sy, bw - 2.0, 7.0);
                pb.fill_into(dl, kgpui::hsla(0.0, 0.0, 1.0, 0.22 * dim_a));
            }
            pb.reset();
            pb.add_circle(cx, y0 - 5.5, 2.5, 14);
            pb.fill_into(dl, accent.opacity(0.50 + 0.50 * pulse_wave));
        }

        if is_exact {
            pb.reset();
            pb.move_to(kui_ui::point(x0 + 1.5, y0 - 2.5));
            pb.line_to(kui_ui::point(x1 - 1.5, y0 - 2.5));
            pb.stroke_into(dl, 2.2, accent, true);
        }
        di += 1;
    }

    var plot_box = kui_ui::div(ui)
        .w(plot_w).h(plot_h).relative()
        .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices));

    // Y-axis tick labels.
    gi = 0;
    while gi <= 3 {
        let frac = (gi as f32) / 3.0;
        let gy = base_y - frac * chart_h - 6.0;
        let lbl = meter_fmt_axis(anim_ceil * frac);
        plot_box = plot_box.child(
            kui_ui::div(ui).absolute().left(0.0).top(gy).w(30.0).flex_row().justify_end()
                .child(kui_ui::text_el(ui, lbl).text_size(10.0).font_mono().whitespace_nowrap().text_color(p.muted))
        );
        gi += 1;
    }

    // X-axis tick labels (Sep 1, Sep 6, Sep 11, Sep 16, Today).
    let x_ticks: i64[5] = [0, 5, 10, 15, 20];
    var ti: i64 = 0;
    while ti < 5 {
        let idx = x_ticks[ti];
        let cx = pad_l + ((idx as f32) + 0.5) * slot_w;
        let lx = meter_clamp(cx - 22.0, pad_l - 4.0, plot_w - 44.0);
        let d_lbl = meter_day_label(idx, en);
        let is_today_lbl = idx == 20;
        plot_box = plot_box.child(
            kui_ui::div(ui).absolute().left(lx).top(base_y + 5.0).w(44.0).flex_row().justify_center()
                .child(
                    kui_ui::text_el(ui, d_lbl)
                        .text_size(10.0).font_medium().whitespace_nowrap()
                        .text_color(if is_today_lbl && st.live { accent } else { p.muted })
                )
        );
        ti += 1;
    }

    // 21 interactive hover/click hit slots over the bars.
    di = 0;
    while di < 21 {
        let slot_id = kui_ui::eid_child(base, str("day-", di));
        let sx = pad_l + (di as f32) * slot_w;
        plot_box = plot_box.child(
            kui_ui::div(ui)
                .id_u64(slot_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .absolute().left(sx).top(pad_t).w(slot_w).h(chart_h)
        );
        di += 1;
    }

    // Floating inverted-contrast breakdown tooltip popover over active bar (matching metering_chart.rs).
    if active_day >= 0 && active_day < 21 {
        let cx = pad_l + ((active_day as f32) + 0.5) * slot_w;
        let tip_w: f32 = 204.0;
        let tip_x = if cx > plot_w * 0.52 {
            max(pad_l, cx - tip_w - 10.0)
        } else {
            min(plot_w - tip_w - 4.0, cx + 10.0)
        };
        let chip_bg = if dark { kui_ui::rgb(0xf4f4f6) } else { kui_ui::rgb(0x18181b) };
        let chip_ink = if dark { kui_ui::rgb(0x18181b) } else { kui_ui::rgb(0xffffff) };
        let chip_mut = if dark { kgpui::hsla(0.0, 0.0, 0.12, 0.65) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.65) };
        let chip_track = if dark { kgpui::hsla(0.0, 0.0, 0.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.14) };

        var tip = kui_ui::div(ui)
            .absolute().left(tip_x).top(6.0).w(tip_w).p(9.0).rounded(9.0)
            .bg(chip_bg).shadow_lg().flex_col().gap(4.0)
            .child(
                kui_ui::div(ui).w_full().pb(3.0).flex_row().items_center().justify_between().gap(6.0)
                    .child(kui_ui::text_el(ui, day_title).text_size(11.5).font_semibold().whitespace_nowrap().text_color(chip_ink))
                    .child(kui_ui::text_el(ui, str(calls_str, calls_unit)).text_size(11.0).font_mono().font_semibold().whitespace_nowrap().text_color(chip_ink))
            );
        k = 0;
        while k < 5 {
            let pct_f = (pcts[k] as f32) / 100.0;
            tip = tip.child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
                    .child(meter_brand_badge(ui, k, chip_ink))
                    .child(kui_ui::div(ui).w(44.0).flex_none().child(kui_ui::text_el(ui, tool_names[k]).text_size(10.5).whitespace_nowrap().text_color(chip_mut)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).h(4.0).rounded_full().bg(chip_track).overflow_hidden()
                            .child(kui_ui::div(ui).w_pct(pct_f).h_full().rounded_full().bg(meter_ramp((k as f32) / 4.0)))
                    )
                    .child(kui_ui::div(ui).w(28.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, str(pcts[k], "%")).text_size(10.5).font_mono().font_semibold().whitespace_nowrap().text_color(chip_ink)))
            );
            k += 1;
        }
        plot_box = plot_box.child(tip);
    }

    let state_tag = if st.pinned_day == show_day {
        kui::tr(ui, "Pinned", "已固定")
    } else if hovered_day == show_day {
        kui::tr(ui, "Inspecting", "查看中")
    } else {
        kui::tr(ui, "Latest", "最新")
    };

    var tool_chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(6.0);
    k = 0;
    while k < 5 {
        tool_chips = tool_chips.child(
            kui_ui::div(ui)
                .flex_none().h(24.0).px_pad(8.0).rounded(6.0)
                .bg(p.subtle).border_1().border_color(p.line)
                .flex_row().items_center().gap(5.0)
                .child(meter_brand_badge(ui, k, p.ink))
                .child(kui_ui::text_el(ui, tool_names[k]).text_size(11.0).font_medium().whitespace_nowrap().text_color(p.ink))
                .child(kui_ui::text_el(ui, str(pcts[k], "%")).text_size(11.0).font_mono().font_semibold().whitespace_nowrap().text_color(p.muted))
        );
        k += 1;
    }

    var tray_top = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0)
                .child(kui_ui::text_el(ui, day_title).text_size(12.0).font_semibold().whitespace_nowrap().text_color(p.ink))
                .child(
                    kui_ui::div(ui).flex_none().px_pad(6.0).py_pad(2.0).rounded(4.0)
                        .bg(if st.pinned_day == show_day { accent.opacity(0.14) } else { p.subtle })
                        .child(
                            kui_ui::text_el(ui, state_tag).text_size(10.0).font_medium().whitespace_nowrap()
                                .text_color(if st.pinned_day == show_day { accent } else { p.muted })
                        )
                )
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, str(calls_str, calls_unit)).text_size(12.0).font_mono().font_semibold().whitespace_nowrap().text_color(p.ink))
        );

    if st.pinned_day >= 0 {
        tray_top = tray_top.child(
            kui_ui::div(ui)
                .id_u64(clear_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .flex_none().px_pad(6.0).py_pad(2.0).rounded(4.0).bg(p.subtle).hover_bg(p.hover)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Clear pin", "取消固定")).text_size(10.5).font_medium().whitespace_nowrap().text_color(p.muted))
        );
    }

    let breakdown_tray = kui_ui::div(ui)
        .w_full().pt(10.0).border_t_1().border_color(p.line)
        .flex_col().gap(7.0)
        .child(tray_top)
        .child(tool_chips);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(524.0).p(16.0).flex_col().gap(11.0)
        .rounded(10.0).bg(card_bg).border_1().border_color(card_border).shadow_sm()
        .child(header)
        .child(totals_row)
        .child(plot_box)
        .child(breakdown_tray)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:metering-chart");
    let bid = kui_ui::eid_child(sid, "burst");
    var pin_v: i64 = -1;
    var live_v = true;
    {
        let r .= ui.state_of(sid);
        if !r.initialized { r.initialized = true; r.int_val = -1; r.bool_val = true; }
        pin_v = r.int_val;
        live_v = r.bool_val;
    }
    var burst_v: i64 = 0;
    {
        burst_v = ui.state_of(bid).int_val;
    }
    var st = State {
        id_str: "metering-chart",
        pinned_day: pin_v,
        burst_calls: burst_v,
        live: live_v,
    };
    let el = st.render(ui);
    {
        let r2 .= ui.state_of(sid);
        r2.int_val = st.pinned_day;
        r2.bool_val = st.live;
    }
    ui.state_of(bid).int_val = st.burst_calls;
    el
}
