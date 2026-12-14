// LineChart — Smooth monotone cubic Hermite line chart with comparison baseline, delta badge, and range selector.
// Source-to-source pure-K port of KUI registry/src/components/line_chart.rs & family_story/insights.rs.

namespace kui_line_chart;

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

// Exact upstream SIGNUPS (current, comparison) datasets from chart_data.rs.
let SIGNUPS_7_CUR: f32[7] = [268.0, 262.0, 260.0, 268.0, 154.0, 176.0, 248.0];
let SIGNUPS_7_CMP: f32[7] = [211.0, 230.0, 226.0, 232.0, 143.0, 147.0, 183.0];

let SIGNUPS_30_CUR: f32[30] = [
    128.0, 198.0, 192.0, 211.0, 206.0, 199.0, 130.0, 159.0, 254.0, 262.0,
    247.0, 260.0, 253.0, 169.0, 158.0, 231.0, 239.0, 437.0, 338.0, 240.0,
    139.0, 134.0, 250.0, 268.0, 262.0, 260.0, 268.0, 154.0, 176.0, 248.0,
];
let SIGNUPS_30_CMP: f32[30] = [
    121.0, 202.0, 198.0, 190.0, 182.0, 172.0, 121.0, 134.0, 218.0, 217.0,
    226.0, 223.0, 231.0, 146.0, 121.0, 184.0, 203.0, 200.0, 181.0, 187.0,
    118.0, 148.0, 235.0, 211.0, 230.0, 226.0, 232.0, 143.0, 147.0, 183.0,
];

let SIGNUPS_90_CUR: f32[90] = [
    184.0, 170.0, 168.0, 107.0, 105.0, 162.0, 168.0, 163.0, 205.0, 215.0,
    120.0, 123.0, 216.0, 200.0, 214.0, 171.0, 166.0, 106.0, 113.0, 179.0,
    178.0, 181.0, 177.0, 221.0, 127.0, 128.0, 204.0, 231.0, 208.0, 212.0,
    179.0, 114.0, 113.0, 191.0, 205.0, 190.0, 196.0, 205.0, 134.0, 138.0,
    218.0, 219.0, 233.0, 226.0, 244.0, 128.0, 118.0, 199.0, 217.0, 206.0,
    213.0, 203.0, 158.0, 160.0, 244.0, 231.0, 240.0, 236.0, 252.0, 163.0,
    128.0, 198.0, 192.0, 211.0, 206.0, 199.0, 130.0, 159.0, 254.0, 262.0,
    247.0, 260.0, 253.0, 169.0, 158.0, 231.0, 239.0, 437.0, 338.0, 240.0,
    139.0, 134.0, 250.0, 268.0, 262.0, 260.0, 268.0, 154.0, 176.0, 248.0,
];
let SIGNUPS_90_CMP: f32[90] = [
    179.0, 166.0, 161.0, 109.0, 109.0, 180.0, 168.0, 184.0, 207.0, 205.0,
    123.0, 119.0, 205.0, 202.0, 212.0, 171.0, 180.0, 113.0, 112.0, 179.0,
    178.0, 171.0, 189.0, 216.0, 123.0, 135.0, 209.0, 205.0, 220.0, 170.0,
    165.0, 107.0, 111.0, 169.0, 177.0, 183.0, 184.0, 217.0, 131.0, 134.0,
    197.0, 209.0, 219.0, 222.0, 196.0, 117.0, 119.0, 167.0, 195.0, 174.0,
    189.0, 190.0, 136.0, 135.0, 201.0, 224.0, 208.0, 204.0, 203.0, 121.0,
    121.0, 202.0, 198.0, 190.0, 182.0, 172.0, 121.0, 134.0, 218.0, 217.0,
    226.0, 223.0, 231.0, 146.0, 121.0, 184.0, 203.0, 200.0, 181.0, 187.0,
    118.0, 148.0, 235.0, 211.0, 230.0, 226.0, 232.0, 143.0, 147.0, 183.0,
];

struct LineChart {
    id_str: const u8[:],
    title: const u8[:],
    comparison_note: const u8[:] = "",
    show_comparison: bool = true,
    width: f32 = 470.0,
    height: f32 = 190.0,
}

fn new(id: const u8[:], title: const u8[:]) -> LineChart {
    LineChart { id_str: id, title: title, comparison_note: "", show_comparison: true, width: 470.0, height: 190.0 }
}

fn with_comparison_note(c: LineChart, note: const u8[:]) -> LineChart {
    LineChart { comparison_note: note, ..c }
}

fn date_sub_days(d_in: kui::CivilDate, days_back: i32) -> kui::CivilDate {
    var d = d_in;
    var rem = days_back;
    while rem > 0 {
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
        rem -= 1;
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

fn format_grouped(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    let rounded = round(v) as i64;
    if rounded < 0 { out.push('-'); }
    let mag: i64 = if rounded < 0 { -rounded } else { rounded };
    let digits = str(mag);
    for i in 0..digits.len {
        if i > 0 && ((digits.len - i) % 3) == 0 { out.push(','); }
        out.push(digits[i]);
    }
    out
}

fn format_pct_delta(cur: f32, cmp: f32) -> u8[>..] {
    let pct = if cmp > 0.001 { ((cur - cmp) / cmp) * 100.0 } else { 0.0 };
    let d10 = round(abs(pct) * 10.0) as i64;
    var out: u8[>..] = [];
    if pct >= 0.0 { out.push('+'); } else { out.push('-'); }
    format(out, d10 / 10, ".", d10 % 10, "%");
    out
}

fn nice_ceil_line(raw: f32) -> f32 {
    if raw <= 100.0 { return 100.0; }
    if raw <= 300.0 { return 300.0; }
    if raw <= 450.0 { return 450.0; }
    if raw <= 500.0 { return 500.0; }
    ceil(raw / 100.0) * 100.0
}

fn render_comparison_line(
    c: LineChart&,
    ui: kui_ui::Ui&,
    cur_vals: const f32[:],
    cmp_vals: const f32[:],
    range_labels: const (const u8[:])[:],
    selected_range: i64,
) -> kui_ui::El, i64 {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let accent = kui::theme_global().tokens.colors.accent;
    let base = kui_ui::eid_hash(c.id_str);
    let canvas_id = kui_ui::eid_child(base, "canvas");
    let cmp_toggle_id = kui_ui::eid_child(base, "cmp-tog");

    var next_range = selected_range;
    for i in 0..range_labels.len {
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "rng"), i);
        if ui.was_clicked(rid) {
            next_range = i;
        }
    }
    if ui.was_clicked(cmp_toggle_id) {
        c.show_comparison = !c.show_comparison;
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
    let n = cur_vals.len;

    if n > 0 {
        let cb = ui.bounds_of(canvas_id);
        if cb.size.width > 10.0 && cb.size.height > 10.0 {
            let lx = ui.mouse_pos.x - cb.origin.x;
            let ly = ui.mouse_pos.y - cb.origin.y;
            let inside = lx >= 0.0 && lx <= cb.size.width && ly >= 0.0 && ly <= cb.size.height;
            if inside && (ui.is_hovered(canvas_id) || ui.was_clicked(canvas_id)) {
                let frac = kui_ui::clamp01((lx - pad_l) / pw);
                let hit = min(n - 1, max(0, round(frac * ((n - 1) as f32)) as i64));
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
            sr.primary_slide.duration(inspect_idx as f32, 0.20, rm);
        }
        sr.secondary_slide.duration(if inspect_idx >= 0 { 1.0 } else { 0.0 }, 0.16, rm);
        let pv, pa = sr.primary_slide.value(rm);
        let vv, va = sr.secondary_slide.value(rm);
        focus_pos = pv;
        focus_vis = kui_ui::clamp01(vv);
        p_anim = pa || va;
    }
    if p_anim { ui.request_animation_frame(); }

    var max_raw: f32 = 1.0;
    var sum_cur: f32 = 0.0;
    var sum_cmp: f32 = 0.0;
    for i in 0..n {
        if cur_vals[i] > max_raw { max_raw = cur_vals[i]; }
        sum_cur += cur_vals[i];
        if i < cmp_vals.len {
            if cmp_vals[i] > max_raw { max_raw = cmp_vals[i]; }
            sum_cmp += cmp_vals[i];
        }
    }
    let y_max = nice_ceil_line(max_raw);
    let has_cmp = cmp_vals.len == n && n >= 2;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if n >= 2 {
        for g in 0..4 {
            let gy = pad_t + ph * ((g as f32) / 3.0);
            pb.reset();
            pb.move_to(kui_ui::point(pad_l, gy));
            pb.line_to(kui_ui::point(pad_l + pw, gy));
            pb.stroke_into(dl, 1.0, p.line, false);
        }

        let segs: i64 = 96;
        // Comparison baseline curve (dashed feel / muted tone)
        if has_cmp && c.show_comparison {
            pb.reset();
            for i in 0..segs + 1 {
                let t = (i as f32) / segs;
                let v = max(0.0, kui::smooth_at(cmp_vals, t));
                let x = pad_l + t * pw;
                let y = pad_t + ph - (v / y_max) * ph;
                if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
            }
            pb.stroke_into(dl, 1.6, p.faint.opacity(0.60), true);
        }

        // Primary area wash
        pb.reset();
        for i in 0..segs + 1 {
            let t = (i as f32) / segs;
            let v = max(0.0, kui::smooth_at(cur_vals, t));
            let x = pad_l + t * pw;
            let y = pad_t + ph - (v / y_max) * ph;
            if i == 0 {
                pb.move_to(kui_ui::point(x, pad_t + ph));
                pb.line_to(kui_ui::point(x, y));
            } else {
                pb.line_to(kui_ui::point(x, y));
            }
        }
        pb.line_to(kui_ui::point(pad_l + pw, pad_t + ph));
        pb.close();
        pb.fill_into(dl, accent.opacity(0.10));

        // Primary monotone cubic spline stroke
        pb.reset();
        for i in 0..segs + 1 {
            let t = (i as f32) / segs;
            let v = max(0.0, kui::smooth_at(cur_vals, t));
            let x = pad_l + t * pw;
            let y = pad_t + ph - (v / y_max) * ph;
            if i == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
        }
        pb.stroke_into(dl, 2.3, accent, true);

        // Gliding crosshair & dual focus markers
        if focus_vis > 0.02 {
            let ft = kui_ui::clamp01(focus_pos / max(1, n - 1));
            let fv = max(0.0, kui::smooth_at(cur_vals, ft));
            let fx = pad_l + ft * pw;
            let fy = pad_t + ph - (fv / y_max) * ph;
            pb.reset();
            pb.move_to(kui_ui::point(fx, pad_t));
            pb.line_to(kui_ui::point(fx, pad_t + ph));
            pb.stroke_into(dl, 1.1, p.faint.opacity(0.55 * focus_vis), false);

            if has_cmp && c.show_comparison {
                let cv = max(0.0, kui::smooth_at(cmp_vals, ft));
                let cy = pad_t + ph - (cv / y_max) * ph;
                pb.reset();
                pb.add_circle(fx, cy, 3.2 * focus_vis, 12);
                pb.fill_into(dl, p.faint.opacity(0.85 * focus_vis));
            }

            pb.reset();
            pb.add_circle(fx, fy, 6.5 * focus_vis, 16);
            pb.fill_into(dl, accent.opacity(0.24 * focus_vis));
            pb.reset();
            pb.add_circle(fx, fy, 3.8 * focus_vis, 14);
            pb.fill_into(dl, accent.opacity(focus_vis));
        }
    }

    let canvas = kui_ui::canvas_el(ui, c.width, c.height, dl.vertices)
        .id_u64(canvas_id)
        .role(kgpui::Role.Button)
        .aria_label(c.title)
        .tab_index(0)
        .cursor_pointer();

    let last_date = kui::CivilDate { year: 2026, month: 9, day: 21 };
    let disp_cur = if inspect_idx >= 0 && inspect_idx < n { cur_vals[inspect_idx] } else { sum_cur };
    let disp_cmp = if inspect_idx >= 0 && inspect_idx < cmp_vals.len { cmp_vals[inspect_idx] } else { sum_cmp };
    let delta_pos = disp_cur >= disp_cmp;
    let delta_col = if delta_pos { p.success } else { p.danger };
    let delta_bg = p.panel.blend(delta_col.opacity(0.14));

    let note_str: u8[>..] = if inspect_idx >= 0 && inspect_idx < n {
        let dt = date_sub_days(last_date, ((n - 1) - inspect_idx) as i32);
        let d_lbl = format_date_label(ui, dt);
        if has_cmp && c.show_comparison {
            str(d_lbl, " · ", kui::tr(ui, "prev ", "前期 "), round(disp_cmp) as i64)
        } else {
            str(d_lbl)
        }
    } else {
        str(c.comparison_note)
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
                .px_pad(9.0)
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

    var y_col = kui_ui::div(ui)
        .flex_none()
        .w(34.0)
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

    var x_row = kui_ui::div(ui)
        .w_full()
        .pl(42.0)
        .pr(8.0)
        .flex_row()
        .items_center()
        .justify_between();
    if n >= 2 {
        let ticks: i64[5] = [0, n / 4, n / 2, (n * 3) / 4, n - 1];
        for ti in 0..5 {
            let idx = ticks[ti];
            let dt = date_sub_days(last_date, ((n - 1) - idx) as i32);
            x_row = x_row.child(
                kui_ui::text_el(ui, format_date_label(ui, dt))
                    .text_size(10.5)
                    .text_color(p.faint)
                    .whitespace_nowrap(),
            );
        }
    }

    var metrics_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .flex_wrap()
        .child(
            kui_ui::text_el(ui, format_grouped(disp_cur))
                .text_size(22.0)
                .font_semibold()
                .font_mono()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );
    if has_cmp {
        metrics_row = metrics_row
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .px_pad(6.0)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(delta_bg)
                    .child(
                        kui_ui::text_el(ui, format_pct_delta(disp_cur, disp_cmp))
                            .text_size(11.5)
                            .font_medium()
                            .font_mono()
                            .text_color(delta_col)
                            .whitespace_nowrap(),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(cmp_toggle_id)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .flex_none()
                    .px_pad(7.0)
                    .py_pad(2.0)
                    .rounded(5.0)
                    .bg(if c.show_comparison { p.hover } else { kgpui::transparent_black() })
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui)
                            .w(10.0)
                            .h(2.0)
                            .rounded_full()
                            .bg(if c.show_comparison { p.secondary } else { p.line })
                            .flex_none(),
                    )
                    .child(
                        kui_ui::text_el(ui, note_str)
                            .text_size(11.5)
                            .text_color(if c.show_comparison { p.secondary } else { p.faint })
                            .whitespace_nowrap(),
                    ),
            );
    }

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(c.width + 74.0)
        .p(16.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::text_el(ui, c.title)
                        .text_size(14.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                )
                .child(range_bar),
        )
        .child(metrics_row)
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

fn render(c: LineChart, ui: kui_ui::Ui&, samples: const kui::Sample[:]) -> kui_ui::El {
    kui::render_plot(ui, c.id_str, kui::PlotKind.Line, c.title, samples, c.width, c.height)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:line-chart");
    var period: i64 = 1;
    var show_cmp: bool = true;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            period = max(0, min(2, r.int_val));
            show_cmp = !r.bool_val;
        }
    }
    let labels: (const u8[:])[3] = [
        kui::tr(ui, "7 days", "7 天"),
        kui::tr(ui, "30 days", "30 天"),
        kui::tr(ui, "90 days", "90 天"),
    ];
    let notes: (const u8[:])[3] = [
        kui::tr(ui, "vs previous 7 days", "较前 7 天"),
        kui::tr(ui, "vs previous 30 days", "较前 30 天"),
        kui::tr(ui, "vs previous 90 days", "较前 90 天"),
    ];
    var lc = new("line-chart-demo", kui::tr(ui, "Trial signups", "试用注册"))
        .with_comparison_note(notes[period]);
    lc.show_comparison = show_cmp;

    var el = kui_ui::div(ui);
    var next_p = period;
    if period == 0 {
        let e, np = render_comparison_line(lc, ui, SIGNUPS_7_CUR, SIGNUPS_7_CMP, labels, period);
        el = e; next_p = np;
    } else if period == 1 {
        let e, np = render_comparison_line(lc, ui, SIGNUPS_30_CUR, SIGNUPS_30_CMP, labels, period);
        el = e; next_p = np;
    } else {
        let e, np = render_comparison_line(lc, ui, SIGNUPS_90_CUR, SIGNUPS_90_CMP, labels, period);
        el = e; next_p = np;
    }
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = next_p;
        r.bool_val = !lc.show_comparison;
    }
    el
}
