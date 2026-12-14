// BarChart — Interactive vertical bar chart with header RangeBar, gridlines, and pointer inspection.
// Source-to-source pure-K port of KUI registry/src/components/bar_chart.rs & family_story/insights.rs.

namespace kui_bar_chart;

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
import primitives.presentation;
import primitives.plot;
import primitives.form_dates;

let MINUTES_WEEK: f32[7] = [46.0, 58.0, 24.0, 41.0, 86.0, 67.0, 18.0];
let MINUTES_MONTH: f32[30] = [
    42.0, 38.0, 30.0, 22.0, 38.0, 33.0, 52.0, 34.0, 29.0, 34.0,
    31.0, 12.0, 36.0, 118.0, 44.0, 48.0, 44.0, 38.0, 36.0, 27.0,
    64.0, 49.0, 31.0, 46.0, 58.0, 24.0, 41.0, 86.0, 67.0, 18.0,
];

struct BarChart {
    id_str: const u8[:],
    title: const u8[:],
    width: f32 = 460.0,
    height: f32 = 190.0,
}

fn new(id: const u8[:], title: const u8[:]) -> BarChart {
    BarChart { id_str: id, title: title, width: 460.0, height: 190.0 }
}

fn date_add_days(d_in: kui::CivilDate, delta: i32) -> kui::CivilDate {
    var d = d_in;
    var rem = delta;
    while rem > 0 {
        let dim = kui::days_in_month(d.year, d.month);
        if d.day < dim {
            d.day += 1;
        } else if d.month < 12 {
            d.month += 1;
            d.day = 1;
        } else {
            d.year += 1;
            d.month = 1;
            d.day = 1;
        }
        rem -= 1;
    }
    while rem < 0 {
        if d.day > 1 {
            d.day -= 1;
        } else if d.month > 1 {
            d.month -= 1;
            d.day = kui::days_in_month(d.year, d.month);
        } else {
            d.year -= 1;
            d.month = 12;
            d.day = 31;
        }
        rem += 1;
    }
    d
}

fn month_abbr(m: i32) -> const u8[:] {
    match m {
        1 => "Jan", 2 => "Feb", 3 => "Mar", 4 => "Apr",
        5 => "May", 6 => "Jun", 7 => "Jul", 8 => "Aug",
        9 => "Sep", 10 => "Oct", 11 => "Nov", _ => "Dec",
    }
}

fn format_date_label(ui: const kui_ui::Ui&, d: kui::CivilDate) -> u8[>..] {
    if ui.chinese {
        return str(d.month, "月", d.day, "日");
    }
    str(month_abbr(d.month), " ", d.day)
}

fn nice_ceil_bar(raw: f32) -> f32 {
    if raw <= 20.0 { return 20.0; }
    if raw <= 50.0 { return 50.0; }
    if raw <= 100.0 { return 100.0; }
    if raw <= 120.0 { return 120.0; }
    if raw <= 150.0 { return 150.0; }
    ceil(raw / 50.0) * 50.0
}

fn render_with_range(
    c: BarChart,
    ui: kui_ui::Ui&,
    values: const f32[:],
    dates: const kui::CivilDate[:],
    range_labels: const (const u8[:])[:],
    selected_range: i64,
) -> kui_ui::El, i64 {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let accent = kui::theme_global().tokens.colors.accent;
    let base = kui_ui::eid_hash(c.id_str);
    let canvas_id = kui_ui::eid_child(base, "canvas");

    var next_range = selected_range;
    for i in 0..range_labels.len {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "rng"), i);
        if ui.was_clicked(rid) {
            next_range = i;
        }
    }

    var pinned_idx: i64 = -1;
    var hovered_idx: i64 = -1;
    {
        let sr .= ui.state_of(canvas_id);
        if !sr.initialized {
            sr.initialized = true;
            sr.int_val = -1;
            sr.primary_slide.reset(0.0);
            sr.secondary_slide.reset(0.0);
        }
        pinned_idx = sr.int_val;
    }

    let pad_l: f32 = 8.0;
    let pad_r: f32 = 8.0;
    let pad_t: f32 = 12.0;
    let pad_b: f32 = 8.0;
    let pw = max(20.0, c.width - pad_l - pad_r);
    let ph = max(20.0, c.height - pad_t - pad_b);

    let n = values.len;
    if n > 0 {
        let cb = ui.bounds_of(canvas_id);
        if cb.size.width > 10.0 && cb.size.height > 10.0 {
            let lx = ui.mouse_pos.x - cb.origin.x;
            let ly = ui.mouse_pos.y - cb.origin.y;
            let inside = lx >= 0.0 && lx <= cb.size.width && ly >= 0.0 && ly <= cb.size.height;
            if inside && (ui.is_hovered(canvas_id) || ui.was_clicked(canvas_id)) {
                let frac = kui_ui::clamp01((lx - pad_l) / pw);
                let hit = min(n - 1, max(0, floor(frac * (n as f32)) as i64));
                if ui.was_clicked(canvas_id) {
                    pinned_idx = if pinned_idx == hit { -1 } else { hit };
                } else {
                    hovered_idx = hit;
                }
            }
        }
    }
    if pinned_idx >= n { pinned_idx = -1; }
    let inspect_idx = if hovered_idx >= 0 { hovered_idx } else { pinned_idx };

    var focus_pos: f32 = if inspect_idx >= 0 { inspect_idx as f32 } else { 0.0 };
    var focus_vis: f32 = if inspect_idx >= 0 { 1.0 } else { 0.0 };
    var p_anim = false;
    {
        let sr .= ui.state_of(canvas_id);
        sr.int_val = pinned_idx;
        if inspect_idx >= 0 {
            sr.primary_slide.duration(inspect_idx as f32, 0.22, rm);
        }
        sr.secondary_slide.duration(if inspect_idx >= 0 { 1.0 } else { 0.0 }, 0.18, rm);
        let pv, pa = sr.primary_slide.value(rm);
        let vv, va = sr.secondary_slide.value(rm);
        focus_pos = pv;
        focus_vis = kui_ui::clamp01(vv);
        p_anim = pa || va;
    }
    if p_anim { ui.request_animation_frame(); }

    var max_raw: f32 = 1.0;
    var sum_v: f32 = 0.0;
    for v in values {
        if v > max_raw { max_raw = v; }
        sum_v += v;
    }
    let y_max = nice_ceil_bar(max_raw);
    let mean_v = if n > 0 { sum_v / (n as f32) } else { 0.0 };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if n > 0 {
        for g in 0..4 {
            let gy = pad_t + ph * ((g as f32) / 3.0);
            pb.reset();
            pb.move_to(kui_ui::point(pad_l, gy));
            pb.line_to(kui_ui::point(pad_l + pw, gy));
            pb.stroke_into(dl, 1.0, p.line, false);
        }

        let step = pw / (n as f32);
        let bw = max(4.0, step * 0.64);
        if focus_vis > 0.02 {
            let hx = pad_l + focus_pos * step + step * 0.08;
            pb.reset();
            pb.add_rounded_rect(hx, pad_t, max(4.0, step * 0.84), ph, 4.0, 4.0);
            pb.fill_into(dl, p.hover.opacity(0.65 * focus_vis));
        }

        for i in 0..n {
            let dist = abs((i as f32) - focus_pos);
            let sel_boost: f32 = if focus_vis > 0.02 { max(0.0, 1.0 - dist) * focus_vis } else { 0.0 };
            let bh = max(3.0, (values[i] / y_max) * ph);
            let x = pad_l + (i as f32) * step + (step - bw) * 0.5;
            let y = pad_t + ph - bh;
            let col = if focus_vis > 0.02 {
                accent.opacity(0.36 + 0.64 * sel_boost)
            } else {
                accent
            };
            let rad = min(4.0, bw * 0.35);
            pb.reset();
            pb.add_rounded_rect(x, y, bw, bh, rad, rad);
            pb.fill_into(dl, col);
        }
    }

    let canvas = kui_ui::canvas_el(ui, c.width, c.height, dl.vertices)
        .id_u64(canvas_id)
        .role(kgpui::Role.Button)
        .aria_label(c.title)
        .tab_index(0)
        .cursor_pointer();

    let readout: u8[>..] = if inspect_idx >= 0 && inspect_idx < n {
        let lbl = if inspect_idx < dates.len { format_date_label(ui, dates[inspect_idx]) } else { str("#", inspect_idx + 1) };
        str(lbl, " · ", round(values[inspect_idx]) as i64, " ", kui::tr(ui, "min", "分钟"))
    } else {
        str(
            kui::tr(ui, "Total ", "合计 "),
            round(sum_v) as i64,
            " · ",
            kui::tr(ui, "Avg ", "均值 "),
            round(mean_v) as i64,
            " ",
            kui::tr(ui, "min/day", "分钟/天"),
        )
    };

    var range_bar = kui_ui::div(ui)
        .role(kgpui::Role.RadioGroup)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .p(3.0)
        .rounded(r)
        .bg(p.tray);
    for i in 0..range_labels.len {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "rng"), i);
        let act = i == next_range;
        range_bar = range_bar.child(
            kui_ui::div(ui)
                .id_u64(rid)
                .role(kgpui::Role.RadioButton)
                .tab_index(0)
                .flex_none()
                .h(26.0)
                .px_pad(10.0)
                .rounded(max(4.0, r - 2.0))
                .bg(if act { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if act { p.panel } else { p.hover })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, range_labels[i])
                        .text_size(12.0)
                        .font_medium()
                        .text_color(if act { p.ink } else { p.secondary })
                        .whitespace_nowrap(),
                ),
        );
    }

    // Y-axis tick column alongside canvas
    var y_col = kui_ui::div(ui)
        .flex_none()
        .w(32.0)
        .h(c.height)
        .py_pad(4.0)
        .flex_col()
        .justify_between()
        .items_end();
    for g in 0..4 {
        let tick = round(y_max * ((3 - g) as f32) / 3.0) as i64;
        y_col = y_col.child(
            kui_ui::text_el(ui, str(tick))
                .text_size(10.5)
                .font_mono()
                .text_color(p.faint)
                .whitespace_nowrap(),
        );
    }

    // X-axis tick row (show all 7 for Week, or 5 evenly spaced ticks for Month)
    var x_row = kui_ui::div(ui)
        .w_full()
        .pl(40.0)
        .pr(8.0)
        .flex_row()
        .items_center()
        .justify_between();
    if n > 0 && dates.len == n {
        if n <= 7 {
            for i in 0..n {
                let lbl = format_date_label(ui, dates[i]);
                let hi = inspect_idx == i;
                x_row = x_row.child(
                    kui_ui::text_el(ui, lbl)
                        .text_size(10.5)
                        .text_color(if hi { p.ink } else { p.faint })
                        .whitespace_nowrap(),
                );
            }
        } else {
            let ticks: i64[5] = [0, n / 4, n / 2, (n * 3) / 4, n - 1];
            for ti in 0..5 {
                let idx = ticks[ti];
                let lbl = format_date_label(ui, dates[idx]);
                x_row = x_row.child(
                    kui_ui::text_el(ui, lbl)
                        .text_size(10.5)
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                );
            }
        }
    }

    var header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, c.title)
                        .text_size(14.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, readout)
                        .text_size(12.0)
                        .font_mono()
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                ),
        );
    if range_labels.len > 0 {
        header = header.child(range_bar);
    }

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(c.width + 72.0)
        .p(16.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(10.0)
        .child(header)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(y_col)
                .child(canvas),
        )
        .child(x_row);

    return card, next_range;
}

fn render(c: BarChart, ui: kui_ui::Ui&, samples: const kui::Sample[:]) -> kui_ui::El {
    kui::render_plot(ui, c.id_str, kui::PlotKind.Bar, c.title, samples, c.width, c.height)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:bar-chart");
    var period: i64 = 0;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            period = max(0, min(1, r.int_val));
        }
    }
    let last = kui::CivilDate { year: 2026, month: 9, day: 21 };
    var vals: f32[>..] = [];
    var dates: kui::CivilDate[>..] = [];
    if period == 0 {
        let n = MINUTES_WEEK.len;
        for i in 0..n {
            vals.push(MINUTES_WEEK[i]);
            dates.push(date_add_days(last, ((i + 1) - n) as i32));
        }
    } else {
        let n = MINUTES_MONTH.len;
        for i in 0..n {
            vals.push(MINUTES_MONTH[i]);
            dates.push(date_add_days(last, ((i + 1) - n) as i32));
        }
    }
    let labels: (const u8[:])[2] = [kui::tr(ui, "Week", "周"), kui::tr(ui, "Month", "月")];
    let bc = new("bar-chart-demo", kui::tr(ui, "Active minutes", "活跃分钟数"));
    let el, next_p = render_with_range(bc, ui, vals, dates, labels, period);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = next_p;
    }
    el
}
