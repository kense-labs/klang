// TrendChart — Synchronized AI spend trend showcase (Line / Area / Bar, 7D / 30D, floating tooltips + 3 linked sparklines).
// Source-to-source port of upstream KUI registry/src/components/trend_chart.rs.

namespace kui_trend_chart;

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
import components.pro_chrome;

enum TrendVariant {
    Line,
    Area,
    Bar,
    Sparkline,
}

enum TrendAxisMode {
    Both,
    XOnly,
    None,
}

struct State {
    id_str: const u8[:],
    variant: i64 = 1, // 0=Line, 1=Area, 2=Bar
    period: i64 = 0,  // 0=7D, 1=30D
    compare: bool = true,
    active_idx: i64 = -1,
}

fn new(id: const u8[:] = "trend-chart") -> State {
    State { id_str: id, variant: 1, period: 0, compare: true, active_idx: -1 }
}

fn tr_clamp(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { lo } else if v > hi { hi } else { v }
}

fn tr_fmt_dec(v: f32, dec: i64, pre: const u8[:], suf: const u8[:]) -> u8[>..] {
    let av = if v < 0.0 { -v } else { v };
    let sgn: const u8[:] = if v < 0.0 { "−" } else { "" };
    if dec == 0 {
        return str(sgn, pre, round(av) as i64, suf);
    } else if dec == 1 {
        let t = round(av * 10.0) as i64;
        return str(sgn, pre, t / 10, ".", t % 10, suf);
    }
    let c = round(av * 100.0) as i64;
    let w = c / 100;
    let f = c % 100;
    if f < 10 {
        str(sgn, pre, w, ".0", f, suf)
    } else {
        str(sgn, pre, w, ".", f, suf)
    }
}

fn tr_fmt_usd_int(v: f32) -> u8[>..] {
    let iv = max(0, round(v) as i64);
    if iv >= 1000 {
        let hi = iv / 1000;
        let lo = iv % 1000;
        if lo < 10 { str("$", hi, ",00", lo) } else if lo < 100 { str("$", hi, ",0", lo) } else { str("$", hi, ",", lo) }
    } else {
        str("$", iv)
    }
}

fn tr_date_label(is_30: bool, idx: i64, full: bool) -> u8[>..] {
    if is_30 {
        let day = (idx + 1) * 2;
        if full { str("Feb ", day, ", 2026") } else { str("Feb ", day) }
    } else {
        let short_d: const u8[:][7] = ["Mar 3", "Mar 4", "Mar 5", "Mar 6", "Mar 7", "Mar 8", "Mar 9"];
        let full_d: const u8[:][7] = [
            "Tue, Mar 3", "Wed, Mar 4", "Thu, Mar 5", "Fri, Mar 6", "Sat, Mar 7", "Sun, Mar 8", "Mon, Mar 9",
        ];
        let clamped = if idx < 0 { 0 } else if idx > 6 { 6 } else { idx };
        if full { str(full_d[clamped]) } else { str(short_d[clamped]) }
    }
}

fn draw_dashed_line(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    xs: const f32[:],
    ys: const f32[:],
    col: kgpui::Hsla,
) {
    if xs.len < 2 { return; }
    let dash: f32 = 5.0;
    let gap: f32 = 4.0;
    var drawing = true;
    var rem = dash;
    var i: i64 = 0;
    while i < xs.len - 1 {
        var x0 = xs[i];
        var y0 = ys[i];
        let x1 = xs[i + 1];
        let y1 = ys[i + 1];
        let dx = x1 - x0;
        let dy = y1 - y0;
        var dist = sqrt(dx * dx + dy * dy);
        if dist >= 0.1 {
            let ux = dx / dist;
            let uy = dy / dist;
            while dist > 0.1 {
                let step = min(dist, rem);
                let nx = x0 + ux * step;
                let ny = y0 + uy * step;
                if drawing {
                    pb.reset();
                    pb.move_to(kui_ui::point(x0, y0));
                    pb.line_to(kui_ui::point(nx, ny));
                    pb.stroke_into(dl, 1.5, col, false);
                }
                x0 = nx; y0 = ny;
                dist -= step;
                rem -= step;
                if rem <= 0.1 {
                    drawing = !drawing;
                    rem = if drawing { dash } else { gap };
                }
            }
        }
        i += 1;
    }
}

fn render_spark_card(
    ui: kui_ui::Ui&,
    pp: kui::ProPalette,
    title: const u8[:],
    headline: const u8[:],
    tag_val: const u8[:],
    vals: const f32[:],
    col: kgpui::Hsla,
    active_idx: i64,
    sw: f32,
    zero_anchor: bool,
) -> kui_ui::El {
    let sh: f32 = 40.0;
    var lo: f32 = if zero_anchor { 0.0 } else { vals[0] };
    var hi: f32 = vals[0];
    var i: i64 = 0;
    while i < vals.len {
        if vals[i] < lo { lo = vals[i]; }
        if vals[i] > hi { hi = vals[i]; }
        i += 1;
    }
    if !zero_anchor {
        let pad_span = max(0.3, (hi - lo) * 0.16);
        lo -= pad_span;
        hi += pad_span;
    }
    let span = max(0.5, hi - lo);

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let n = vals.len;
    let denom = max(1.0, (n - 1) as f32);

    // Area wash
    pb.move_to(kui_ui::point(2.0, sh - 2.0));
    i = 0;
    while i < n {
        let x = 2.0 + ((i as f32) / denom) * (sw - 4.0);
        let y = 4.0 + (1.0 - (vals[i] - lo) / span) * (sh - 8.0);
        pb.line_to(kui_ui::point(x, y));
        i += 1;
    }
    pb.line_to(kui_ui::point(sw - 2.0, sh - 2.0));
    pb.close();
    pb.fill_into(dl, col.opacity(0.14));

    // Sparkline stroke
    pb.reset();
    i = 0;
    while i < n {
        let x = 2.0 + ((i as f32) / denom) * (sw - 4.0);
        let y = 4.0 + (1.0 - (vals[i] - lo) / span) * (sh - 8.0);
        if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
        i += 1;
    }
    pb.stroke_into(dl, 1.8, col, true);

    var spark_box = kui_ui::div(ui).relative().w(sw).h(sh);

    // Synchronized scrub crosshair + dot + compact floating mini-tag (matching trend_chart.rs).
    if active_idx >= 0 && active_idx < n {
        let ax = 2.0 + ((active_idx as f32) / denom) * (sw - 4.0);
        let ay = 4.0 + (1.0 - (vals[active_idx] - lo) / span) * (sh - 8.0);
        pb.reset(); pb.move_to(kui_ui::point(ax, 2.0)); pb.line_to(kui_ui::point(ax, sh - 2.0)); pb.stroke_into(dl, 1.0, pp.line_strong, false);
        pb.reset(); pb.add_circle(ax, ay, 4.2, 12); pb.fill_into(dl, pp.card);
        pb.reset(); pb.add_circle(ax, ay, 2.8, 12); pb.fill_into(dl, col);

        spark_box = spark_box.child(kui_ui::canvas_el(ui, sw, sh, dl.vertices));
        let tag_w: f32 = 52.0;
        let tag_x = tr_clamp(ax - tag_w * 0.5, 0.0, max(0.0, sw - tag_w));
        spark_box = spark_box.child(
            kui_ui::div(ui)
                .absolute().left(tag_x).top(-4.0).px_pad(5.0).py_pad(1.0).rounded(5.0)
                .bg(pp.card).border_1().border_color(pp.line_strong).shadow_sm()
                .child(kui_ui::text_el(ui, tag_val).text_size(9.5).font_mono().font_semibold().whitespace_nowrap().text_color(pp.ink))
        );
    } else {
        spark_box = spark_box.child(kui_ui::canvas_el(ui, sw, sh, dl.vertices));
    }

    kui_ui::div(ui)
        .flex_1().min_w(136.0).px_pad(12.0).pt(11.0).pb(10.0).rounded(10.0)
        .bg(pp.card).border_1().border_color(pp.line).shadow_sm()
        .flex_col().gap(4.0)
        .child(kui_ui::text_el(ui, title).text_size(11.5).whitespace_nowrap().text_color(pp.muted))
        .child(kui_ui::text_el(ui, headline).text_size(15.0).font_semibold().font_mono().whitespace_nowrap().text_color(pp.ink))
        .child(kui_ui::div(ui).pt(4.0).child(spark_box))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let pp = kui::pro_palette();
    let en = !ui.chinese;
    let base = kui_ui::eid_hash(st.id_str);

    // Controls: Line / Area / Bar, 7D / 30D, Compare.
    var vi: i64 = 0;
    while vi < 3 {
        let vid = kui_ui::eid_index(base, 10 + vi);
        if ui.was_clicked(vid) { st.variant = vi; }
        vi += 1;
    }
    let p7_id = kui_ui::eid_child(base, "p7");
    let p30_id = kui_ui::eid_child(base, "p30");
    let cmp_id = kui_ui::eid_child(base, "cmp");
    if ui.was_clicked(p7_id) { st.period = 0; st.active_idx = -1; }
    if ui.was_clicked(p30_id) { st.period = 1; st.active_idx = -1; }
    if ui.was_clicked(cmp_id) { st.compare = !st.compare; }

    let variant = ((st.variant % 3) + 3) % 3;
    let is_30 = st.period == 1;
    let n_pts: i64 = if is_30 { 14 } else { 7 };

    // Exact showcase datasets from trend_chart.rs.
    var cur_s: f32[>..] = [];
    var prev_s: f32[>..] = [];
    var tok_s: f32[>..] = [];
    var req_s: f32[>..] = [];
    var cpr_s: f32[>..] = [];
    if is_30 {
        let sc: f32[14] = [690.0, 740.0, 680.0, 810.0, 845.0, 790.0, 880.0, 835.0, 910.0, 940.0, 895.0, 975.0, 1020.0, 1060.0];
        let sp: f32[14] = [580.0, 610.0, 595.0, 640.0, 675.0, 660.0, 705.0, 690.0, 735.0, 760.0, 745.0, 790.0, 815.0, 840.0];
        let tk: f32[14] = [64.0, 70.0, 66.0, 74.0, 78.0, 72.0, 81.0, 77.0, 84.0, 88.0, 82.0, 91.0, 95.0, 99.0];
        let rq: f32[14] = [36.0, 39.0, 37.0, 42.0, 44.0, 41.0, 46.0, 43.0, 48.0, 50.0, 47.0, 52.0, 54.0, 56.0];
        let cp: f32[14] = [19.1, 18.9, 18.4, 19.3, 19.2, 19.0, 18.8, 19.4, 18.7, 18.6, 18.9, 18.5, 18.4, 18.3];
        var i: i64 = 0;
        while i < 14 { cur_s.push(sc[i]); prev_s.push(sp[i]); tok_s.push(tk[i]); req_s.push(rq[i]); cpr_s.push(cp[i]); i += 1; }
    } else {
        let sc: f32[7] = [435.0, 412.0, 365.0, 428.0, 392.0, 354.0, 475.0];
        let sp: f32[7] = [378.0, 356.0, 342.0, 368.0, 349.0, 331.0, 394.0];
        let tk: f32[7] = [40.3, 38.1, 33.9, 39.4, 36.2, 32.8, 44.0];
        let rq: f32[7] = [20.2, 21.4, 18.6, 22.1, 19.8, 18.9, 23.6];
        let cp: f32[7] = [21.58, 19.25, 19.62, 19.36, 19.79, 18.73, 20.12];
        var i: i64 = 0;
        while i < 7 { cur_s.push(sc[i]); prev_s.push(sp[i]); tok_s.push(tk[i]); req_s.push(rq[i]); cpr_s.push(cp[i]); i += 1; }
    }

    // Check clicks/hover on day scrub columns.
    var hov: i64 = -1;
    var i: i64 = 0;
    while i < n_pts {
        let did = kui_ui::eid_index(base, 60 + i);
        if ui.was_clicked(did) { st.active_idx = if st.active_idx == i { -1 } else { i }; }
        if ui.is_hovered(did) { hov = i; }
        i += 1;
    }
    let inspect = if hov >= 0 { hov } else if st.active_idx >= 0 && st.active_idx < n_pts { st.active_idx } else { -1 };

    // Compute Y ceiling.
    var max_v: f32 = 1.0;
    i = 0;
    while i < n_pts {
        if cur_s[i] > max_v { max_v = cur_s[i]; }
        if st.compare && prev_s[i] > max_v { max_v = prev_s[i]; }
        i += 1;
    }
    let y_max = ceil(max_v / 100.0) * 100.0;

    // Exact upstream showcase headlines & deltas (lines 1623–1670 of trend_chart.rs).
    var spend_headline: u8[>..] = str("");
    var spend_delta: f32 = if is_30 { 21.8 } else { 16.5 };
    var spend_caption: u8[>..] = str(kui::tr(ui, "AI spend", "AI 支出"));
    if inspect >= 0 && inspect < n_pts {
        let sc_v = cur_s[inspect];
        let sp_v = prev_s[inspect];
        spend_headline = tr_fmt_dec(sc_v / 1000.0, 2, "$", "k");
        spend_delta = if sp_v > 0.001 { ((sc_v - sp_v) / sp_v) * 100.0 } else { 0.0 };
        spend_caption = str(kui::tr(ui, "AI spend", "AI 支出"), " · ", tr_date_label(is_30, inspect, true));
    } else {
        spend_headline = if is_30 { str("$11.4k") } else { str("$2.7k") };
    }

    let tok_headline: u8[>..] = if inspect >= 0 {
        tr_fmt_dec(tok_s[inspect], 1, "", "M")
    } else if is_30 {
        str("1.08B")
    } else {
        str("257.7M")
    };
    let req_headline: u8[>..] = if inspect >= 0 {
        tr_fmt_dec(req_s[inspect], 1, "", "k")
    } else if is_30 {
        str("612.4k")
    } else {
        str("144.6k")
    };
    let cpr_headline: u8[>..] = if inspect >= 0 {
        tr_fmt_dec(cpr_s[inspect], 2, "$", "")
    } else if is_30 {
        str("$18.65")
    } else {
        str("$18.60")
    };

    let plot_w: f32 = tr_clamp(ui.viewport_w - 130.0, 320.0, 504.0);
    let plot_h: f32 = 152.0;
    let pad_t: f32 = 10.0;
    let pad_b: f32 = 6.0;
    let inner_h = plot_h - pad_t - pad_b;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Horizontal gridlines.
    var g: i64 = 0;
    while g < 3 {
        let gy = pad_t + inner_h * ((g as f32) / 2.0);
        pb.reset();
        pb.move_to(kui_ui::point(0.0, gy));
        pb.line_to(kui_ui::point(plot_w, gy));
        pb.stroke_into(dl, 1.0, pp.line.opacity(0.75), false);
        g += 1;
    }

    var inspect_x: f32 = 0.0;
    if variant == 2 {
        // Grouped Bar mode.
        let slot_w = plot_w / (n_pts as f32);
        let grp_w = slot_w * 0.68;
        let bar_w = if st.compare { grp_w * 0.46 } else { grp_w };
        i = 0;
        while i < n_pts {
            let gx = (i as f32) * slot_w + (slot_w - grp_w) * 0.5;
            if i == inspect { inspect_x = (i as f32 + 0.5) * slot_w; }
            let dim: f32 = if inspect >= 0 && inspect != i { 0.42 } else { 1.0 };
            if st.compare {
                let bh_p = max(2.0, (prev_s[i] / y_max) * inner_h);
                pb.reset();
                pb.add_rect(gx, pad_t + inner_h - bh_p, bar_w, bh_p);
                pb.fill_into(dl, pp.muted.opacity(0.32 * dim));
            }
            let bh_c = max(2.0, (cur_s[i] / y_max) * inner_h);
            let cx_b = if st.compare { gx + bar_w + 2.0 } else { gx };
            pb.reset();
            pb.add_rect(cx_b, pad_t + inner_h - bh_c, bar_w, bh_c);
            pb.fill_into(dl, pp.blue.opacity(dim));
            i += 1;
        }
    } else {
        // Line (0) or Area (1) mode.
        var xs: f32[>..] = [];
        var ys_c: f32[>..] = [];
        var ys_p: f32[>..] = [];
        let denom = max(1.0, (n_pts - 1) as f32);
        i = 0;
        while i < n_pts {
            let x = ((i as f32) / denom) * plot_w;
            xs.push(x);
            ys_c.push(pad_t + (1.0 - cur_s[i] / y_max) * inner_h);
            ys_p.push(pad_t + (1.0 - prev_s[i] / y_max) * inner_h);
            i += 1;
        }

        if variant == 1 {
            pb.reset();
            pb.move_to(kui_ui::point(0.0, pad_t + inner_h));
            i = 0;
            while i < n_pts { pb.line_to(kui_ui::point(xs[i], ys_c[i])); i += 1; }
            pb.line_to(kui_ui::point(plot_w, pad_t + inner_h));
            pb.close();
            pb.fill_into(dl, pp.blue.opacity(0.15));
        }

        if st.compare {
            draw_dashed_line(pb, dl, xs, ys_p, pp.muted.opacity(0.65));
        }

        pb.reset();
        i = 0;
        while i < n_pts {
            if i == 0 { pb.move_to(kui_ui::point(xs[i], ys_c[i])); } else { pb.line_to(kui_ui::point(xs[i], ys_c[i])); }
            i += 1;
        }
        pb.stroke_into(dl, 2.2, pp.blue, true);

        if inspect >= 0 && inspect < n_pts {
            inspect_x = xs[inspect];
            pb.reset();
            pb.move_to(kui_ui::point(inspect_x, pad_t));
            pb.line_to(kui_ui::point(inspect_x, pad_t + inner_h));
            pb.stroke_into(dl, 1.2, pp.line_strong, false);
            if st.compare {
                pb.reset(); pb.add_circle(inspect_x, ys_p[inspect], 4.5, 12); pb.fill_into(dl, pp.card);
                pb.reset(); pb.add_circle(inspect_x, ys_p[inspect], 3.0, 12); pb.fill_into(dl, pp.muted);
            }
            pb.reset(); pb.add_circle(inspect_x, ys_c[inspect], 5.5, 14); pb.fill_into(dl, pp.card);
            pb.reset(); pb.add_circle(inspect_x, ys_c[inspect], 3.8, 14); pb.fill_into(dl, pp.blue);
        }
    }

    // Interactive scrub slices + floating multi-series popover on main chart.
    var plot_box = kui_ui::div(ui)
        .relative().w(plot_w).h(plot_h)
        .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices));
    let slice_w = plot_w / (n_pts as f32);
    i = 0;
    while i < n_pts {
        plot_box = plot_box.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 60 + i)).role(kgpui::Role.Button)
                .absolute().left((i as f32) * slice_w).top(0.0).w(slice_w).h(plot_h).cursor_pointer()
        );
        i += 1;
    }

    if inspect >= 0 && inspect < n_pts {
        let tip_w: f32 = 166.0;
        let tip_x = if inspect_x > plot_w * 0.52 {
            max(4.0, inspect_x - tip_w - 12.0)
        } else {
            min(plot_w - tip_w - 4.0, inspect_x + 12.0)
        };
        var tip = kui_ui::div(ui)
            .absolute().left(tip_x).top(4.0).w(tip_w).px_pad(10.0).py_pad(7.0).rounded(10.0)
            .bg(pp.card).border_1().border_color(pp.line_strong).shadow_lg()
            .flex_col().gap(4.0)
            .child(kui_ui::text_el(ui, tr_date_label(is_30, inspect, true)).text_size(11.5).font_semibold().whitespace_nowrap().text_color(pp.ink))
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(5.0)
                            .child(kui_ui::div(ui).size(7.0).flex_none().rounded(2.0).bg(pp.blue))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "This period", "本周期")).text_size(11.0).whitespace_nowrap().text_color(pp.muted))
                    )
                    .child(kui_ui::text_el(ui, tr_fmt_usd_int(cur_s[inspect])).text_size(11.0).font_mono().font_semibold().whitespace_nowrap().text_color(pp.ink))
            );
        if st.compare {
            tip = tip.child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(5.0)
                            .child(kui_ui::div(ui).size(7.0).flex_none().rounded(2.0).bg(pp.muted.opacity(0.6)))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Last period", "上周期")).text_size(11.0).whitespace_nowrap().text_color(pp.muted))
                    )
                    .child(kui_ui::text_el(ui, tr_fmt_usd_int(prev_s[inspect])).text_size(11.0).font_mono().font_semibold().whitespace_nowrap().text_color(pp.ink))
            );
        }
        plot_box = plot_box.child(tip);
    }

    // X-axis ticks.
    let x_l = tr_date_label(is_30, 0, false);
    let x_m = tr_date_label(is_30, n_pts / 2, false);
    let x_r = tr_date_label(is_30, n_pts - 1, false);

    let main_plot = kui_ui::div(ui)
        .w_full().flex_row().items_start().gap(10.0)
        .child(
            kui_ui::div(ui).w(40.0).flex_none().h(plot_h).py_pad(4.0).flex_col().justify_between().items_end()
                .child(kui_ui::text_el(ui, tr_fmt_usd_int(y_max)).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                .child(kui_ui::text_el(ui, tr_fmt_usd_int(y_max * 0.5)).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                .child(kui_ui::text_el(ui, "$0").text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
        )
        .child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(plot_box)
                .child(
                    kui_ui::div(ui).w(plot_w).flex_row().justify_between()
                        .child(kui_ui::text_el(ui, x_l).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                        .child(kui_ui::text_el(ui, x_m).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                        .child(kui_ui::text_el(ui, x_r).text_size(10.5).font_mono().whitespace_nowrap().text_color(pp.faint))
                )
        );

    // Toolbar controls (`Line | Area | Bar`, `7D | 30D`, `Compare`).
    let v_lbls: const u8[:][3] = [
        if en { "Line" } else { "折线" },
        if en { "Area" } else { "面积" },
        if en { "Bar" } else { "柱状" },
    ];
    var v_sw = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0).p(2.0).rounded(7.0).bg(pp.subtle).border_1().border_color(pp.line);
    vi = 0;
    while vi < 3 {
        let act = variant == vi;
        v_sw = v_sw.child(
            kui_ui::div(ui).id_u64(kui_ui::eid_index(base, 10 + vi)).role(kgpui::Role.Tab)
                .flex_none().h(22.0).px_pad(8.0).rounded(5.5).cursor_pointer()
                .bg(if act { pp.card } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, v_lbls[vi]).text_size(11.5).font_medium().whitespace_nowrap().text_color(if act { pp.ink } else { pp.muted }))
        );
        vi += 1;
    }

    let p_sw = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0).p(2.0).rounded(7.0).bg(pp.subtle).border_1().border_color(pp.line)
        .child(
            kui_ui::div(ui).id_u64(p7_id).role(kgpui::Role.Tab).flex_none().h(22.0).px_pad(8.0).rounded(5.5).cursor_pointer()
                .bg(if !is_30 { pp.card } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, "7D").text_size(11.5).font_mono().font_medium().whitespace_nowrap().text_color(if !is_30 { pp.ink } else { pp.muted }))
        )
        .child(
            kui_ui::div(ui).id_u64(p30_id).role(kgpui::Role.Tab).flex_none().h(22.0).px_pad(8.0).rounded(5.5).cursor_pointer()
                .bg(if is_30 { pp.card } else { kgpui::transparent_black() })
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, "30D").text_size(11.5).font_mono().font_medium().whitespace_nowrap().text_color(if is_30 { pp.ink } else { pp.muted }))
        );

    let cmp_btn = kui_ui::div(ui)
        .id_u64(cmp_id).role(kgpui::Role.Button).flex_none().h(26.0).px_pad(8.0).rounded(7.0).cursor_pointer()
        .bg(if st.compare { pp.blue.opacity(0.14) } else { pp.subtle })
        .border_1().border_color(if st.compare { pp.blue.opacity(0.36) } else { pp.line })
        .flex_row().items_center().gap(5.0)
        .child(kui_ui::div(ui).w(8.0).h(2.0).flex_none().bg(if st.compare { pp.blue } else { pp.faint }))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Compare", "对比")).text_size(11.0).font_medium().whitespace_nowrap().text_color(if st.compare { pp.blue } else { pp.muted }));

    let delta_up = spend_delta >= 0.0;
    let d_bg = if delta_up { pp.green_soft } else { pp.red_soft };
    let d_fg = if delta_up { pp.green_ink } else { pp.red_ink };
    let d_pct10 = round(abs(spend_delta) * 10.0) as i64;
    let d_badge: u8[>..] = str(if delta_up { "+ " } else { "− " }, d_pct10 / 10, ".", d_pct10 % 10, "%");

    let header = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_start().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, spend_caption).text_size(12.5).font_medium().whitespace_nowrap().text_color(pp.muted))
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, spend_headline).text_size(24.0).font_semibold().font_mono().whitespace_nowrap().text_color(pp.ink))
                        .child(
                            kui_ui::div(ui).flex_none().h(20.0).px_pad(6.0).rounded(5.0).bg(d_bg)
                                .flex_row().items_center()
                                .child(kui_ui::text_el(ui, d_badge).text_size(11.5).font_mono().font_semibold().whitespace_nowrap().text_color(d_fg))
                        )
                )
        )
        .child(kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0).child(v_sw).child(p_sw).child(cmp_btn));

    let main_card = kui_ui::div(ui)
        .w_full().px_pad(16.0).pt(14.0).pb(12.0).rounded(10.0)
        .bg(pp.card).border_1().border_color(pp.line).shadow_sm()
        .flex_col().gap(14.0)
        .child(header)
        .child(main_plot);

    // 3 linked sparkline cards synchronized to `inspect` with responsive widths.
    let sw: f32 = tr_clamp((plot_w - 20.0) / 3.0, 118.0, 156.0);
    let spark_row = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().gap(12.0)
        .child(render_spark_card(
            ui, pp,
            kui::tr(ui, "Tokens", "Token 量"),
            tok_headline, tok_headline, tok_s, pp.purple, inspect, sw, true,
        ))
        .child(render_spark_card(
            ui, pp,
            kui::tr(ui, "Requests", "请求量"),
            req_headline, req_headline, req_s, pp.teal, inspect, sw, true,
        ))
        .child(render_spark_card(
            ui, pp,
            kui::tr(ui, "Cost per 1k requests", "每千次请求成本"),
            cpr_headline, cpr_headline, cpr_s, pp.amber, inspect, sw, false,
        ));

    kui_ui::div(ui)
        .id_u64(base)
        .w_full().max_w(580.0).flex_col().gap(12.0)
        .child(main_card)
        .child(spark_row)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:trend-chart");
    let sid_a = kui_ui::eid_hash("demo:trend-chart:act");
    var packed: i64 = 1;
    var cmp_v = true;
    var init_a = false;
    {
        let r .= ui.state_of(sid);
        if !r.initialized { r.initialized = true; r.int_val = 1; r.bool_val = true; init_a = true; }
        packed = r.int_val;
        cmp_v = r.bool_val;
    }
    var act_v: i64 = -1;
    {
        let ra .= ui.state_of(sid_a);
        if init_a { ra.int_val = -1; }
        act_v = ra.int_val;
    }
    var st = State {
        id_str: "trend-chart",
        variant: packed & 3,
        period: (packed >> 2) & 1,
        compare: cmp_v,
        active_idx: act_v,
    };
    let el = st.render(ui);
    {
        let r2 .= ui.state_of(sid);
        r2.int_val = ((st.period & 1) << 2) | (st.variant & 3);
        r2.bool_val = st.compare;
    }
    ui.state_of(sid_a).int_val = st.active_idx;
    el
}
