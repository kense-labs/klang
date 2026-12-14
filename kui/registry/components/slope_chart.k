// SlopeChart — Paired two-period slope comparison with anti-collision label spreading, rank moves, and gliding tooltip.
// Source-to-source pure-K port of KUI registry/src/components/slope_chart.rs & extra_story/charts.rs.

namespace kui_slope_chart;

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
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;

let HIGHLIGHT_HEX: u32 = 0x55adff;
let LABEL_GAP: f32 = 22.0;
let PAD_Y: f32 = 16.0;

struct SlopeSeries {
    id: const u8[:],
    label: const u8[:],
    before: f32,
    after: f32,
}

fn series_new(id: const u8[:], label: const u8[:], before: f32, after: f32) -> SlopeSeries {
    SlopeSeries {
        id: id,
        label: label,
        before: if is_finite(before) { before } else { 0.0 },
        after: if is_finite(after) { after } else { 0.0 },
    }
}

struct SlopeChart {
    id_str: const u8[:],
    label: const u8[:],
    meta: const u8[:] = "",
    start_label: const u8[:] = "Before",
    end_label: const u8[:] = "After",
    highlight_id: const u8[:] = "",
    ranks: bool = true,
    value_prefix: const u8[:] = "",
    value_suffix: const u8[:] = "",
    row_height: f32 = 46.0,
    active: i64 = -1,
}

fn new(id: const u8[:], label: const u8[:]) -> SlopeChart {
    SlopeChart {
        id_str: id,
        label: label,
        meta: "",
        start_label: "Before",
        end_label: "After",
        highlight_id: "",
        ranks: true,
        value_prefix: "",
        value_suffix: "",
        row_height: 46.0,
        active: -1,
    }
}

fn rank_of_before(series: const SlopeSeries[:], idx: i64) -> i64 {
    let own = series[idx].before;
    var r: i64 = 1;
    for s in series {
        if s.before > own { r += 1; }
    }
    r
}

fn rank_of_after(series: const SlopeSeries[:], idx: i64) -> i64 {
    let own = series[idx].after;
    var r: i64 = 1;
    for s in series {
        if s.after > own { r += 1; }
    }
    r
}

fn format_one_dec(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let d10 = round(abs(v) * 10.0) as i64;
    if d10 % 10 == 0 {
        format(out, d10 / 10);
    } else {
        format(out, d10 / 10, ".", d10 % 10);
    }
    out
}

fn value_text(v: f32, prefix: const u8[:], suffix: const u8[:]) -> u8[>..] {
    str(prefix, format_one_dec(v), suffix)
}

fn change_text(diff: f32, prefix: const u8[:], suffix: const u8[:]) -> u8[>..] {
    let sign = if diff >= 0.0 { "+" } else { "−" };
    str(sign, prefix, format_one_dec(abs(diff)), suffix)
}

// Push vertically overlapping labels apart symmetrically while staying inside [10, height - 10].
fn spread_labels(wanted: const f32[:], height: f32) -> f32[>..] {
    let n = wanted.len;
    var pos: f32[>..] = [];
    var order: i64[>..] = [];
    for i in 0..n {
        pos.push(wanted[i]);
        order.push(i);
    }
    // Sort indices by wanted Y ascending
    for a in 0..n {
        for b in (a + 1)..n {
            if wanted[order[b]] < wanted[order[a]] {
                let tmp = order[a];
                order[a] = order[b];
                order[b] = tmp;
            }
        }
    }
    let low: f32 = 10.0;
    let high: f32 = max(low, height - 10.0);
    for _ in 0..12 {
        for k in 0..n {
            let idx = order[k];
            if pos[idx] < low { pos[idx] = low; }
            if pos[idx] > high { pos[idx] = high; }
        }
        for k in 1..n {
            let prev = order[k - 1];
            let curr = order[k];
            let overlap = (pos[prev] + LABEL_GAP) - pos[curr];
            if overlap > 0.0 {
                pos[prev] -= overlap * 0.5;
                pos[curr] += overlap * 0.5;
            }
        }
    }
    for k in 0..n {
        let idx = order[k];
        if pos[idx] < low { pos[idx] = low; }
        if pos[idx] > high { pos[idx] = high; }
    }
    pos
}

fn render_slope(sc: SlopeChart&, ui: kui_ui::Ui&, series: const SlopeSeries[:]) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let base = kui_ui::eid_hash(sc.id_str);
    let plot_id = kui_ui::eid_child(base, "plot");

    let n = series.len;
    let width: f32 = 580.0;
    let left_g: f32 = 166.0;
    let right_g: f32 = if sc.ranks { 98.0 } else { 64.0 };
    let x0 = left_g;
    let x1 = max(left_g + 80.0, width - right_g);
    let plot_h = max(204.0, n * sc.row_height);

    var lo: f32 = 1e30;
    var hi: f32 = -1e30;
    for s in series {
        if s.before < lo { lo = s.before; }
        if s.after < lo { lo = s.after; }
        if s.before > hi { hi = s.before; }
        if s.after > hi { hi = s.after; }
    }
    if n == 0 || hi - lo < 0.0001 {
        lo = 0.0;
        hi = 5.0;
    }
    let span = hi - lo;

    var y_before: f32[>..] = [];
    var y_after: f32[>..] = [];
    for s in series {
        let yb = PAD_Y + (1.0 - (s.before - lo) / span) * (plot_h - PAD_Y * 2.0);
        let ya = PAD_Y + (1.0 - (s.after - lo) / span) * (plot_h - PAD_Y * 2.0);
        y_before.push(yb);
        y_after.push(ya);
    }
    let l0 = spread_labels(y_before, plot_h);
    let l1 = spread_labels(y_after, plot_h);

    // Click or hover detection on row labels & plot canvas
    var hovered: i64 = -1;
    for i in 0..n {
        let lid_l = kui_ui::eid_index(kui_ui::eid_child(base, "lbl-l"), i);
        let lid_r = kui_ui::eid_index(kui_ui::eid_child(base, "lbl-r"), i);
        if ui.is_hovered(lid_l) || ui.is_hovered(lid_r) { hovered = i; }
        if ui.was_clicked(lid_l) || ui.was_clicked(lid_r) {
            sc.active = if sc.active == i { -1 } else { i };
        }
    }

    let pb_bounds = ui.bounds_of(plot_id);
    if n > 0 && pb_bounds.size.width > 10.0 && pb_bounds.size.height > 10.0 && (ui.is_hovered(plot_id) || ui.was_clicked(plot_id)) {
        let lx = ui.mouse_pos.x - pb_bounds.origin.x;
        let ly = ui.mouse_pos.y - pb_bounds.origin.y;
        if lx >= 0.0 && lx <= width && ly >= -4.0 && ly <= plot_h + 4.0 {
            let t = kui_ui::clamp01((lx - x0) / max(1.0, x1 - x0));
            var best_i: i64 = -1;
            var best_d: f32 = 24.0;
            for i in 0..n {
                let on_line = abs(y_before[i] + (y_after[i] - y_before[i]) * t - ly);
                let on_lbl: f32 = if lx < x0 {
                    abs(l0[i] - ly)
                } else if lx > x1 {
                    abs(l1[i] - ly)
                } else {
                    1e9
                };
                let d = min(on_line, on_lbl);
                if d < best_d {
                    best_d = d;
                    best_i = i;
                }
            }
            if best_i >= 0 {
                if ui.was_clicked(plot_id) {
                    sc.active = if sc.active == best_i { -1 } else { best_i };
                } else if hovered < 0 {
                    hovered = best_i;
                }
            }
        }
    }
    let inspect_idx = if hovered >= 0 { hovered } else { sc.active };

    // Build GPU vector geometry: vertical axes, leader hairlines, slope lines, haloed dots
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let hi_col = kui_ui::rgb(HIGHLIGHT_HEX);

    // 1px vertical axes at x0 and x1
    pb.reset();
    pb.move_to(kui_ui::point(x0, 0.0));
    pb.line_to(kui_ui::point(x0, plot_h));
    pb.stroke_into(dl, 1.0, p.line, false);

    pb.reset();
    pb.move_to(kui_ui::point(x1, 0.0));
    pb.line_to(kui_ui::point(x1, plot_h));
    pb.stroke_into(dl, 1.0, p.line, false);

    for i in 0..n {
        let is_accent = sc.highlight_id.len > 0 && series[i].id == sc.highlight_id;
        let is_focus = inspect_idx == i;
        let dim = inspect_idx >= 0 && !is_focus;
        let op: f32 = if dim { 0.14 } else { 1.0 };
        let ink = if is_accent {
            hi_col
        } else if is_focus {
            p.ink
        } else {
            p.ink.opacity(0.36)
        };

        // Leader hairlines when spread label shifted away from dot
        if abs(l0[i] - y_before[i]) >= 0.75 {
            pb.reset();
            pb.move_to(kui_ui::point(x0 - 6.0, l0[i]));
            pb.line_to(kui_ui::point(x0 - 1.0, y_before[i]));
            pb.stroke_into(dl, 1.0, p.line.opacity(op), false);
        }
        if abs(l1[i] - y_after[i]) >= 0.75 {
            pb.reset();
            pb.move_to(kui_ui::point(x1 + 1.0, y_after[i]));
            pb.line_to(kui_ui::point(x1 + 6.0, l1[i]));
            pb.stroke_into(dl, 1.0, p.line.opacity(op), false);
        }

        // Slope line
        pb.reset();
        pb.move_to(kui_ui::point(x0, y_before[i]));
        pb.line_to(kui_ui::point(x1, y_after[i]));
        pb.stroke_into(dl, if is_focus || is_accent { 2.4 } else { 2.0 }, ink.opacity(op), true);

        // Start & end dots with 2px panel halo
        pb.reset();
        pb.add_circle(x0, y_before[i], 6.0, 14);
        pb.fill_into(dl, p.panel);
        pb.reset();
        pb.add_circle(x0, y_before[i], 4.0, 14);
        pb.fill_into(dl, ink.opacity(op));

        pb.reset();
        pb.add_circle(x1, y_after[i], 6.0, 14);
        pb.fill_into(dl, p.panel);
        pb.reset();
        pb.add_circle(x1, y_after[i], 4.0, 14);
        pb.fill_into(dl, ink.opacity(op));
    }

    var plot = kui_ui::div(ui)
        .id_u64(plot_id)
        .relative()
        .w(width)
        .h(plot_h)
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, width, plot_h, dl.vertices));

    // Left and right spread labels
    for i in 0..n {
        let is_accent = sc.highlight_id.len > 0 && series[i].id == sc.highlight_id;
        let is_focus = inspect_idx == i;
        let dim = inspect_idx >= 0 && !is_focus;
        let op: f32 = if dim { 0.30 } else { 1.0 };
        let name_col = if is_focus || is_accent { p.ink } else { p.secondary };

        let lid_l = kui_ui::eid_index(kui_ui::eid_child(base, "lbl-l"), i);
        plot = plot.child(
            kui_ui::div(ui)
                .id_u64(lid_l)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .absolute()
                .left(0.0)
                .top(max(0.0, l0[i] - 10.0))
                .w(max(20.0, x0 - 12.0))
                .h(20.0)
                .opacity(op)
                .flex_row()
                .items_center()
                .justify_end()
                .gap(8.0)
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, series[i].label)
                        .text_size(13.0)
                        .text_color(name_col)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, value_text(series[i].before, sc.value_prefix, sc.value_suffix))
                        .flex_none()
                        .text_size(13.0)
                        .font_mono()
                        .font_weight(if is_accent { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                ),
        );

        let r0 = rank_of_before(series, i);
        let r1 = rank_of_after(series, i);
        let move_places = r0 - r1;
        let rank_txt: u8[>..] = if move_places > 0 {
            str("↑", move_places)
        } else if move_places < 0 {
            str("↓", -move_places)
        } else {
            str("=")
        };
        let rank_col = if move_places > 0 { p.secondary } else { p.faint };

        let lid_r = kui_ui::eid_index(kui_ui::eid_child(base, "lbl-r"), i);
        var right_el = kui_ui::div(ui)
            .id_u64(lid_r)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .absolute()
            .left(x1 + 12.0)
            .top(max(0.0, l1[i] - 10.0))
            .h(20.0)
            .opacity(op)
            .flex_row()
            .items_center()
            .gap(8.0)
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, value_text(series[i].after, sc.value_prefix, sc.value_suffix))
                    .flex_none()
                    .text_size(13.0)
                    .font_mono()
                    .font_weight(if is_accent { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            );
        if sc.ranks {
            right_el = right_el.child(
                kui_ui::text_el(ui, rank_txt)
                    .flex_none()
                    .text_size(12.0)
                    .font_mono()
                    .text_color(rank_col)
                    .whitespace_nowrap(),
            );
        }
        plot = plot.child(right_el);
    }

    // Floating inspection tooltip
    if inspect_idx >= 0 && inspect_idx < n {
        let s = series[inspect_idx];
        let r0 = rank_of_before(series, inspect_idx);
        let r1 = rank_of_after(series, inspect_idx);
        let r_line: u8[>..] = if r0 == r1 {
            str(kui::tr(ui, "same rank", "排名不变"))
        } else if r1 < r0 {
            str(kui::tr(ui, "up ", "上升 "), r0 - r1, kui::tr(ui, " to rank ", " 位至第 "), r1)
        } else {
            str(kui::tr(ui, "down ", "下降 "), r1 - r0, kui::tr(ui, " to rank ", " 位至第 "), r1)
        };
        let mid_y = (y_before[inspect_idx] + y_after[inspect_idx]) * 0.5;
        let tip_w: f32 = 186.0;
        let tip_h: f32 = 96.0;
        let tip_left = max(0.0, min(width - tip_w, (x0 + x1) * 0.5 - tip_w * 0.5));
        let tip_top = if mid_y - tip_h - 14.0 >= 0.0 {
            mid_y - tip_h - 14.0
        } else {
            min(plot_h - tip_h, mid_y + 14.0)
        };
        plot = plot.child(
            kui_ui::div(ui)
                .absolute()
                .left(tip_left)
                .top(max(0.0, tip_top))
                .w(tip_w)
                .px_pad(12.0)
                .py_pad(9.0)
                .rounded(12.0)
                .bg(p.tray)
                .border_1()
                .border_color(p.line)
                .shadow_lg()
                .flex_col()
                .gap(3.0)
                .child(kui_ui::text_el(ui, s.label).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).w_full().flex_row().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, sc.start_label).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, value_text(s.before, sc.value_prefix, sc.value_suffix)).text_size(12.5).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, sc.end_label).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, value_text(s.after, sc.value_prefix, sc.value_suffix)).text_size(12.5).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
                )
                .child(
                    kui_ui::text_el(ui, str(change_text(s.after - s.before, sc.value_prefix, sc.value_suffix), ", ", r_line))
                        .text_size(11.5)
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                ),
        );
    }

    // Column heading row (Q1 / Q2) aligned over x0 and x1
    let col_hdr = kui_ui::div(ui)
        .relative()
        .w(width)
        .h(26.0)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(max(0.0, x0 - 40.0))
                .top(2.0)
                .w(80.0)
                .flex_row()
                .justify_center()
                .child(kui_ui::text_el(ui, sc.start_label).text_size(13.0).text_color(p.faint).whitespace_nowrap()),
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(max(0.0, x1 - 40.0))
                .top(2.0)
                .w(80.0)
                .flex_row()
                .justify_center()
                .child(kui_ui::text_el(ui, sc.end_label).text_size(13.0).text_color(p.faint).whitespace_nowrap()),
        );

    var header = kui_ui::div(ui)
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, sc.label).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if sc.meta.len > 0 {
        header = header.child(kui_ui::text_el(ui, sc.meta).text_size(13.0).text_color(p.faint).whitespace_nowrap());
    }

    kui_ui::div(ui)
        .w_full()
        .max_w(width + 48.0)
        .p(22.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(16.0)
        .child(header)
        .child(
            kui_ui::div(ui)
                .w_full()
                .overflow_x_scroll()
                .flex_col()
                .child(col_hdr)
                .child(plot),
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:slope-chart");
    var active: i64 = -1;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            active = r.int_val;
        }
    }

    let series: SlopeSeries[4] = [
        series_new("email", kui::tr(ui, "Email", "邮件"), 3.1, 4.6),
        series_new("search", kui::tr(ui, "Organic search", "自然搜索"), 3.4, 3.6),
        series_new("social", kui::tr(ui, "Paid social", "付费社交"), 1.9, 1.3),
        series_new("referral", kui::tr(ui, "Referral", "引荐流量"), 2.2, 3.9),
    ];

    var sc = new("slope-chart-demo", kui::tr(ui, "Conversion by channel", "各渠道转化率"));
    sc.meta = kui::tr(ui, "Q1 to Q2, 2025", "2025 年第一至第二季度");
    sc.start_label = kui::tr(ui, "Q1", "一季度");
    sc.end_label = kui::tr(ui, "Q2", "二季度");
    sc.value_suffix = "%";
    sc.highlight_id = "email";
    sc.active = active;

    let el = render_slope(sc, ui, series);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = sc.active;
    }
    el
}
