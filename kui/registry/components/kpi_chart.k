// KpiChart — Multi-series Revenue KPI card with dynamic scrub/solo headline delta, Line/Area toggle, & channel legend.
// Source-to-source port of upstream KUI registry/src/components/kpi_chart.rs.

namespace kui_kpi_chart;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.presentation;
import primitives.plot;
import components.pro_chrome;

enum KpiChartStyle {
    Line,
    Area,
}

struct KpiSeries {
    label_en: const u8[:],
    label_zh: const u8[:],
    hex: u32,
}

struct State {
    id_str: const u8[:],
    area_mode: bool = false,
    solo_ch: i64 = -1,     // -1 = all channels visible, 0..4 = soloed channel
    active_day: i64 = -1,  // -1 = week total, 0..6 = pinned day
}

fn new(id: const u8[:] = "kpi-chart") -> State {
    State { id_str: id, area_mode: false, solo_ch: -1, active_day: -1 }
}

fn kpi_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { lo } else if v > hi { hi } else { v }
}

fn fmt_k_usd(v: f32) -> u8[>..] {
    let av = if v < 0.0 { -v } else { v };
    var out: u8[>..] = [];
    if v < 0.0 { out.push('-'); }
    if av >= 1000.0 {
        let k10 = round(av / 100.0) as i64;
        if (k10 % 10) == 0 {
            format(out, "$", k10 / 10, "k");
        } else {
            format(out, "$", k10 / 10, ".", k10 % 10, "k");
        }
    } else {
        format(out, "$", round(av) as i64);
    }
    out
}

fn fmt_signed_k_usd(v: f32) -> u8[>..] {
    let av = if v < 0.0 { -v } else { v };
    let sign: const u8[:] = if v >= 0.0 { "+" } else { "−" };
    if av >= 1000.0 {
        let k10 = round(av / 100.0) as i64;
        if (k10 % 10) == 0 {
            str(sign, "$", k10 / 10, "k")
        } else {
            str(sign, "$", k10 / 10, ".", k10 % 10, "k")
        }
    } else {
        str(sign, "$", round(av) as i64)
    }
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let pp = kui::pro_palette();
    let r = kui::surface_radius();
    let en = !ui.chinese;
    let base = kui_ui::eid_hash(st.id_str);

    let line_id = kui_ui::eid_child(base, "line");
    let area_id = kui_ui::eid_child(base, "area");
    if ui.was_clicked(line_id) { st.area_mode = false; }
    if ui.was_clicked(area_id) { st.area_mode = true; }

    let series_meta: KpiSeries[5] = [
        KpiSeries { label_en: "Organic",  label_zh: "自然流量", hex: 0x4fb0fe },
        KpiSeries { label_en: "Paid ads", label_zh: "付费广告", hex: 0xee3e9e },
        KpiSeries { label_en: "Referral", label_zh: "引荐",     hex: 0xa651f0 },
        KpiSeries { label_en: "Direct",   label_zh: "直接访问", hex: 0x13b3a0 },
        KpiSeries { label_en: "Partners", label_zh: "合作伙伴", hex: 0xa3a3a3 },
    ];
    let days: const u8[:][7] = ["Mar 3", "Mar 4", "Mar 5", "Mar 6", "Mar 7", "Mar 8", "Mar 9"];
    let tip_days: const u8[:][7] = [
        "Mon, Mar 3", "Tue, Mar 4", "Wed, Mar 5", "Thu, Mar 6", "Fri, Mar 7", "Sat, Mar 8", "Sun, Mar 9",
    ];

    let s0: f32[7] = [4200.0, 4700.0, 3900.0, 4600.0, 5400.0, 5100.0, 5900.0];
    let s1: f32[7] = [3600.0, 3300.0, 4400.0, 4800.0, 4000.0, 4500.0, 4200.0];
    let s2: f32[7] = [1800.0, 2300.0, 2000.0, 1500.0, 2400.0, 2200.0, 2700.0];
    let s3: f32[7] = [1200.0, 1100.0, 1700.0, 2100.0, 1600.0, 1300.0, 1500.0];
    let s4: f32[7] = [ 800.0, 1100.0, 1000.0, 1100.0, 1300.0, 1700.0, 1400.0];

    // Legend hover & click-to-solo (matching upstream kpi_chart.rs).
    var hov_ch: i64 = -1;
    var c: i64 = 0;
    while c < 5 {
        let lid = kui_ui::eid_index(base, 20 + c);
        if ui.was_clicked(lid) {
            if st.solo_ch == c { st.solo_ch = -1; } else { st.solo_ch = c; }
        }
        if ui.is_hovered(lid) { hov_ch = c; }
        c += 1;
    }
    let focus_ch = if hov_ch >= 0 { hov_ch } else { st.solo_ch };

    // Day scrub columns (0..6).
    var hov_day: i64 = -1;
    var d: i64 = 0;
    while d < 7 {
        let did = kui_ui::eid_index(base, 50 + d);
        if ui.was_clicked(did) { st.active_day = if st.active_day == d { -1 } else { d }; }
        if ui.is_hovered(did) { hov_day = d; }
        d += 1;
    }
    let inspect_day = if hov_day >= 0 { hov_day } else { st.active_day };

    // Compute per-channel sums, day totals, and Y ceiling.
    var all_sum: f32 = 0.0;
    var focus_sum: f32 = 0.0;
    var day_sums: f32[7] = [0.0; 7];
    var max_v: f32 = 500.0;
    d = 0;
    while d < 7 {
        let row: f32[5] = [s0[d], s1[d], s2[d], s3[d], s4[d]];
        c = 0;
        while c < 5 {
            all_sum += row[c];
            if focus_ch < 0 || focus_ch == c {
                focus_sum += row[c];
                day_sums[d] = day_sums[d] + row[c];
            }
            if row[c] > max_v { max_v = row[c]; }
            c += 1;
        }
        d += 1;
    }

    // Dynamic headline, delta & context caption following scrub day or soloed channel.
    var headline_total: f32 = 96400.0;
    var delta_total: f32 = 7900.0;
    var ctx_note: u8[>..] = str(kui::tr(ui, "Top 5 channels", "前 5 大渠道"));

    if inspect_day >= 0 && inspect_day < 7 {
        headline_total = day_sums[inspect_day];
        if inspect_day > 0 {
            delta_total = day_sums[inspect_day] - day_sums[inspect_day - 1];
        } else {
            delta_total = day_sums[0] * 0.08;
        }
        if focus_ch >= 0 {
            let cname = if en { series_meta[focus_ch].label_en } else { series_meta[focus_ch].label_zh };
            ctx_note = str(tip_days[inspect_day], " · ", cname);
        } else {
            ctx_note = str(tip_days[inspect_day]);
        }
    } else if focus_ch >= 0 {
        let ratio = focus_sum / max(1.0, all_sum);
        headline_total = 96400.0 * ratio;
        delta_total = 7900.0 * ratio;
        let cname = if en { series_meta[focus_ch].label_en } else { series_meta[focus_ch].label_zh };
        let pct_i = (ratio * 100.0 + 0.5) as i64;
        ctx_note = str(cname, " · ", pct_i, "%");
    }

    let y_max = ceil(max_v / 1000.0) * 1000.0;
    let plot_w: f32 = kpi_clamp(ui.viewport_w - 130.0, 320.0, 520.0);
    let plot_h: f32 = 176.0;
    let pad_t: f32 = 12.0;
    let pad_b: f32 = 8.0;
    let inner_h = plot_h - pad_t - pad_b;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Horizontal gridlines.
    var g: i64 = 0;
    while g < 4 {
        let gy = pad_t + inner_h * ((g as f32) / 3.0);
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(plot_w, gy));
        pb.stroke_into(dl, 1.0, pp.line.opacity(0.75), false);
        g += 1;
    }

    // Draw all 5 smooth monotone cubic curves (dim non-focused to 0.22 like upstream!).
    let samples_n: i64 = 48;
    c = 0;
    while c < 5 {
        let col = kui_ui::rgb(series_meta[c].hex);
        let dim: f32 = if focus_ch >= 0 && focus_ch != c { 0.22 } else { 1.0 };
        let sw: f32 = if focus_ch == c { 2.8 } else { 2.0 };

        var pts_y: f32[49] = [0.0; 49];
        var k: i64 = 0;
        while k <= samples_n {
            let t = (k as f32) / (samples_n as f32);
            let v = if c == 0 {
                kui::smooth_at(s0, t)
            } else if c == 1 {
                kui::smooth_at(s1, t)
            } else if c == 2 {
                kui::smooth_at(s2, t)
            } else if c == 3 {
                kui::smooth_at(s3, t)
            } else {
                kui::smooth_at(s4, t)
            };
            pts_y[k] = pad_t + (1.0 - kui_ui::clamp01(v / y_max)) * inner_h;
            k += 1;
        }

        if st.area_mode {
            pb.reset();
            pb.move_to(kui_ui::point(0.0, pad_t + inner_h));
            k = 0;
            while k <= samples_n {
                let x = ((k as f32) / (samples_n as f32)) * plot_w;
                pb.line_to(kui_ui::point(x, pts_y[k]));
                k += 1;
            }
            pb.line_to(kui_ui::point(plot_w, pad_t + inner_h));
            pb.close();
            pb.fill_into(dl, col.opacity(0.11 * dim));
        }

        pb.reset();
        k = 0;
        while k <= samples_n {
            let x = ((k as f32) / (samples_n as f32)) * plot_w;
            if k == 0 { pb.move_to(kui_ui::point(x, pts_y[k])); } else { pb.line_to(kui_ui::point(x, pts_y[k])); }
            k += 1;
        }
        pb.stroke_into(dl, sw, col.opacity(dim), true);
        c += 1;
    }

    // Vertical crosshair & ringed dots on inspected day.
    if inspect_day >= 0 && inspect_day < 7 {
        let ix = ((inspect_day as f32) / 6.0) * plot_w;
        pb.reset();
        pb.move_to(kui_ui::point(ix, pad_t));
        pb.line_to(kui_ui::point(ix, pad_t + inner_h));
        pb.stroke_into(dl, 1.2, pp.line_strong, false);

        let dvals: f32[5] = [s0[inspect_day], s1[inspect_day], s2[inspect_day], s3[inspect_day], s4[inspect_day]];
        c = 0;
        while c < 5 {
            let dim: f32 = if focus_ch >= 0 && focus_ch != c { 0.25 } else { 1.0 };
            let iy = pad_t + (1.0 - kui_ui::clamp01(dvals[c] / y_max)) * inner_h;
            let col = kui_ui::rgb(series_meta[c].hex);
            pb.reset(); pb.add_circle(ix, iy, 5.0, 12); pb.fill_into(dl, pp.card.opacity(dim));
            pb.reset(); pb.add_circle(ix, iy, 3.5, 12); pb.fill_into(dl, col.opacity(dim));
            c += 1;
        }
    }

    // Interactive plot stage + floating day tooltip.
    var plot_stage = kui_ui::div(ui)
        .relative().w(plot_w).h(plot_h)
        .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices));

    let slice_w = plot_w / 7.0;
    d = 0;
    while d < 7 {
        plot_stage = plot_stage.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 50 + d)).role(kgpui::Role.Button)
                .absolute().left((d as f32) * slice_w).top(0.0).w(slice_w).h(plot_h).cursor_pointer()
        );
        d += 1;
    }

    if inspect_day >= 0 && inspect_day < 7 {
        let ix = ((inspect_day as f32) / 6.0) * plot_w;
        let tip_w: f32 = 160.0;
        let tip_x = if ix > plot_w * 0.55 { max(4.0, ix - tip_w - 12.0) } else { min(plot_w - tip_w - 4.0, ix + 12.0) };
        let dvals: f32[5] = [s0[inspect_day], s1[inspect_day], s2[inspect_day], s3[inspect_day], s4[inspect_day]];
        var tip = kui_ui::div(ui)
            .absolute().left(tip_x).top(8.0).w(tip_w).p(9.0).rounded(10.0)
            .bg(pp.card).border_1().border_color(pp.line_strong).shadow_lg()
            .flex_col().gap(3.0)
            .child(kui_ui::text_el(ui, tip_days[inspect_day]).text_size(11.5).font_semibold().whitespace_nowrap().text_color(pp.ink));
        c = 0;
        while c < 5 {
            let cname = if en { series_meta[c].label_en } else { series_meta[c].label_zh };
            let dim: f32 = if focus_ch >= 0 && focus_ch != c { 0.35 } else { 1.0 };
            tip = tip.child(
                kui_ui::div(ui).w_full().opacity(dim).flex_row().items_center().justify_between().gap(6.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(5.0)
                            .child(kui_ui::div(ui).size(7.0).flex_none().rounded(2.0).bg(kui_ui::rgb(series_meta[c].hex)))
                            .child(kui_ui::text_el(ui, cname).text_size(11.0).whitespace_nowrap().text_color(pp.muted))
                    )
                    .child(kui_ui::text_el(ui, fmt_k_usd(dvals[c])).text_size(11.0).font_mono().font_semibold().whitespace_nowrap().text_color(pp.ink))
            );
            c += 1;
        }
        plot_stage = plot_stage.child(tip);
    }

    let plot_band = kui_ui::div(ui)
        .w_full().flex_row().items_start().gap(10.0)
        .child(
            kui_ui::div(ui).w(38.0).flex_none().h(plot_h).py_pad(6.0).flex_col().justify_between().items_end()
                .child(kui_ui::text_el(ui, fmt_k_usd(y_max)).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                .child(kui_ui::text_el(ui, fmt_k_usd(y_max * 0.5)).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                .child(kui_ui::text_el(ui, "$0").text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
        )
        .child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(plot_stage)
                .child(
                    kui_ui::div(ui).w(plot_w).flex_row().justify_between()
                        .child(kui_ui::text_el(ui, days[0]).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                        .child(kui_ui::text_el(ui, days[3]).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                        .child(kui_ui::text_el(ui, days[6]).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                )
        );

    // Line / Area style toggle.
    let style_sw = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0).p(2.0).rounded(8.0).bg(pp.subtle).border_1().border_color(pp.line)
        .child(
            kui_ui::div(ui).id_u64(line_id).role(kgpui::Role.Tab).h(24.0).px_pad(10.0).rounded(6.0).cursor_pointer()
                .bg(if !st.area_mode { pp.card } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Line", "折线")).text_size(11.5).font_medium().whitespace_nowrap().text_color(if !st.area_mode { pp.ink } else { pp.muted }))
        )
        .child(
            kui_ui::div(ui).id_u64(area_id).role(kgpui::Role.Tab).h(24.0).px_pad(10.0).rounded(6.0).cursor_pointer()
                .bg(if st.area_mode { pp.card } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Area", "面积")).text_size(11.5).font_medium().whitespace_nowrap().text_color(if st.area_mode { pp.ink } else { pp.muted }))
        );

    let d_up = delta_total >= 0.0;
    let d_bg = if d_up { pp.green_soft } else { pp.red_soft };
    let d_fg = if d_up { pp.green_ink } else { pp.red_ink };

    let header = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_start().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Revenue", "营收")).text_size(13.0).font_medium().whitespace_nowrap().text_color(pp.muted))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, fmt_k_usd(headline_total)).text_size(24.0).font_semibold().font_mono().whitespace_nowrap().text_color(pp.ink))
                        .child(
                            kui_ui::div(ui).flex_none().px_pad(7.0).py_pad(2.0).rounded_full().bg(d_bg)
                                .child(kui_ui::text_el(ui, fmt_signed_k_usd(delta_total)).text_size(11.5).font_mono().font_semibold().whitespace_nowrap().text_color(d_fg))
                        )
                )
        )
        .child(style_sw);

    // Clickable soloing 5-channel legend.
    var ch_pills = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
    c = 0;
    while c < 5 {
        let is_solo = st.solo_ch == c;
        let dimmed = focus_ch >= 0 && focus_ch != c;
        let col = kui_ui::rgb(series_meta[c].hex);
        let cname = if en { series_meta[c].label_en } else { series_meta[c].label_zh };
        ch_pills = ch_pills.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 20 + c)).role(kgpui::Role.Button).tab_index(0)
                .flex_none().h(26.0).px_pad(8.0).rounded(7.0)
                .bg(if is_solo { col.opacity(0.14) } else { pp.subtle }).hover_bg(pp.hover)
                .border_1().border_color(if is_solo { col.opacity(0.45) } else { kgpui::transparent_black() })
                .cursor_pointer()
                .opacity(if dimmed { 0.42 } else { 1.0 })
                .flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(col))
                .child(kui_ui::text_el(ui, cname).text_size(11.5).font_medium().whitespace_nowrap().text_color(pp.ink))
        );
        c += 1;
    }

    let legend = kui_ui::div(ui).w_full().pt(6.0).border_t_1().border_color(pp.line)
        .flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(ch_pills)
        .child(kui_ui::text_el(ui, ctx_note).text_size(11.5).whitespace_nowrap().text_color(pp.faint));

    kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(620.0).p(20.0).flex_col().gap(14.0)
        .rounded(r).bg(pp.card).border_1().border_color(pp.line).shadow_sm()
        .child(header)
        .child(plot_band)
        .child(legend)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:kpi-chart");
    let sid_d = kui_ui::eid_hash("demo:kpi-chart:day");
    var area_v = false;
    var solo_v: i64 = -1;
    var init_d = false;
    {
        let r .= ui.state_of(sid);
        if !r.initialized { r.initialized = true; r.bool_val = false; r.int_val = -1; init_d = true; }
        area_v = r.bool_val;
        solo_v = r.int_val;
    }
    var day_v: i64 = -1;
    {
        let rd .= ui.state_of(sid_d);
        if init_d { rd.int_val = -1; }
        day_v = rd.int_val;
    }
    var st = State {
        id_str: "kpi-chart",
        area_mode: area_v,
        solo_ch: solo_v,
        active_day: day_v,
    };
    let el = st.render(ui);
    {
        let r2 .= ui.state_of(sid);
        r2.bool_val = st.area_mode;
        r2.int_val = st.solo_ch;
    }
    ui.state_of(sid_d).int_val = st.active_day;
    el
}
