// DailyActivity — Annual contribution calendar heatmap with weekday alignment, year switcher, and day inspection.
// Source-to-source pure-K port of KUI registry/src/components/activity_heatmap.rs & family_story/insights.rs.

namespace kui_activity_heatmap;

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

// Exact upstream daily contribution counts for 2025, 2024, and 2023 (chart_data.rs ACTIVITY).
let ACTIVITY_2025: u8[365] = [
    0, 8, 8, 2, 0, 3, 3, 6, 0, 4, 0, 0, 3, 3, 4, 7, 2, 0, 0, 4, 4, 5, 5, 7, 2, 0, 4, 0, 0, 0,
    5, 0, 0, 2, 3, 8, 7, 5, 0, 0, 4, 9, 7, 4, 4, 0, 0, 4, 3, 9, 5, 4, 2, 0, 0, 5, 4, 7, 2, 0,
    0, 3, 7, 10, 13, 8, 5, 0, 15, 9, 16, 3, 3, 3, 4, 9, 8, 5, 2, 0, 0, 0, 5, 8, 7, 7, 2, 0, 0,
    5, 7, 9, 2, 2, 0, 0, 6, 4, 3, 5, 0, 3, 0, 0, 4, 3, 3, 2, 0, 0, 8, 5, 4, 2, 6, 7, 0, 7, 4,
    6, 2, 7, 0, 0, 3, 0, 0, 4, 2, 0, 5, 7, 8, 0, 3, 5, 0, 0, 2, 3, 8, 2, 2, 0, 0, 8, 4, 4, 2,
    2, 0, 0, 3, 0, 0, 0, 8, 0, 0, 0, 5, 4, 4, 7, 3, 0, 13, 15, 9, 8, 4, 0, 0, 11, 7, 0, 2, 2,
    0, 0, 0, 3, 4, 8, 6, 0, 0, 4, 5, 7, 6, 3, 0, 0, 0, 0, 8, 0, 2, 0, 0, 0, 3, 4, 4, 2, 0, 2,
    2, 5, 3, 2, 7, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 3, 3, 0, 3, 0, 4, 8, 3,
    8, 2, 2, 0, 0, 5, 0, 3, 0, 4, 0, 0, 2, 0, 7, 2, 2, 0, 0, 2, 8, 6, 0, 3, 0, 0, 4, 8, 13, 6,
    10, 6, 13, 4, 10, 9, 3, 6, 10, 3, 4, 5, 13, 2, 5, 0, 0, 3, 3, 4, 6, 7, 0, 0, 3, 8, 8, 2, 4,
    0, 5, 6, 4, 3, 0, 4, 0, 0, 3, 3, 3, 2, 6, 6, 0, 3, 3, 3, 3, 7, 2, 4, 5, 0, 3, 3, 0, 0, 0,
    3, 0, 3, 2, 6, 0, 0, 8, 7, 3, 5, 6, 0, 0, 8, 7, 7, 6, 4, 0, 0, 0, 3, 8, 4, 6, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0,
];

let ACTIVITY_2024: u8[366] = [
    0, 6, 0, 6, 2, 0, 0, 3, 4, 4, 8, 8, 0, 0, 3, 8, 3, 0, 5, 0, 0, 6, 5, 7, 0, 0, 0, 0, 8, 0,
    0, 2, 2, 0, 0, 0, 6, 6, 0, 2, 8, 0, 0, 0, 3, 4, 2, 0, 0, 2, 5, 4, 2, 3, 4, 0, 5, 0, 7, 2,
    6, 0, 3, 5, 6, 10, 5, 6, 0, 6, 3, 0, 9, 4, 9, 6, 0, 13, 4, 8, 0, 3, 0, 0, 5, 0, 5, 5, 3, 0,
    0, 2, 5, 4, 0, 5, 0, 0, 2, 3, 3, 2, 3, 0, 0, 2, 0, 5, 8, 2, 0, 0, 4, 0, 0, 8, 7, 0, 0, 2,
    3, 0, 6, 3, 0, 0, 3, 8, 4, 0, 0, 0, 0, 2, 0, 5, 0, 5, 0, 0, 5, 7, 5, 2, 3, 0, 0, 0, 7, 3,
    2, 2, 0, 0, 6, 3, 7, 6, 5, 0, 0, 14, 12, 5, 4, 7, 0, 9, 12, 17, 4, 15, 4, 4, 12, 9, 5, 3,
    3, 4, 3, 0, 3, 0, 6, 6, 2, 0, 0, 3, 6, 5, 4, 6, 0, 0, 7, 0, 3, 3, 6, 2, 0, 5, 6, 3, 5, 2,
    0, 2, 3, 3, 7, 4, 0, 0, 4, 2, 3, 4, 5, 3, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 3, 0, 0, 0,
    2, 0, 4, 2, 2, 0, 0, 2, 3, 0, 7, 8, 0, 6, 7, 0, 5, 6, 2, 0, 0, 0, 5, 8, 2, 0, 0, 0, 4, 0,
    3, 5, 9, 13, 5, 6, 6, 15, 7, 12, 0, 5, 14, 4, 7, 3, 10, 0, 0, 5, 3, 0, 3, 2, 0, 0, 2, 3, 5,
    2, 0, 0, 0, 3, 8, 5, 5, 7, 0, 0, 0, 3, 8, 3, 3, 0, 0, 4, 6, 5, 4, 8, 2, 0, 2, 6, 7, 0, 3,
    0, 0, 2, 6, 9, 7, 4, 0, 0, 0, 0, 4, 3, 2, 0, 0, 2, 8, 4, 6, 3, 0, 0, 6, 3, 3, 5, 2, 5, 0,
    0, 0, 0, 0, 0, 2, 0, 0, 0,
];

let ACTIVITY_2023: u8[365] = [
    0, 8, 5, 3, 5, 4, 2, 0, 4, 4, 5, 0, 2, 2, 0, 2, 7, 4, 8, 3, 0, 0, 0, 3, 6, 3, 5, 0, 0, 6,
    8, 0, 7, 0, 0, 4, 6, 3, 3, 3, 5, 0, 3, 4, 8, 5, 4, 6, 3, 6, 0, 4, 3, 3, 5, 0, 0, 2, 8, 3,
    4, 3, 7, 9, 12, 15, 11, 3, 13, 3, 0, 7, 15, 5, 15, 14, 0, 9, 2, 0, 3, 4, 6, 0, 0, 3, 3, 0,
    4, 0, 0, 0, 3, 3, 6, 7, 3, 0, 0, 7, 3, 6, 5, 2, 0, 0, 4, 3, 6, 0, 6, 6, 0, 3, 3, 4, 2, 4,
    0, 0, 7, 6, 6, 6, 0, 0, 4, 2, 3, 3, 2, 5, 0, 0, 3, 3, 5, 2, 4, 0, 0, 8, 8, 0, 7, 2, 0, 0,
    4, 8, 3, 7, 7, 0, 0, 6, 5, 15, 5, 13, 0, 3, 10, 5, 5, 8, 10, 15, 0, 3, 6, 12, 5, 6, 0, 0,
    2, 5, 4, 6, 0, 0, 0, 0, 8, 3, 0, 8, 0, 0, 8, 4, 3, 2, 6, 0, 0, 2, 3, 3, 7, 7, 0, 4, 7, 0,
    0, 2, 8, 0, 0, 8, 3, 0, 4, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 9, 4, 2,
    2, 2, 0, 6, 3, 6, 2, 2, 0, 0, 6, 7, 3, 6, 6, 0, 0, 2, 0, 5, 5, 2, 0, 0, 2, 3, 4, 6, 2, 0,
    0, 6, 7, 16, 4, 10, 0, 4, 11, 7, 11, 3, 14, 10, 0, 3, 14, 4, 7, 2, 0, 0, 5, 3, 7, 2, 4, 2,
    0, 3, 3, 3, 2, 2, 4, 0, 0, 3, 5, 4, 0, 0, 0, 2, 4, 7, 2, 7, 0, 7, 2, 6, 8, 2, 0, 5, 0, 6,
    3, 3, 4, 7, 0, 3, 4, 8, 6, 4, 2, 0, 0, 6, 5, 6, 4, 7, 2, 0, 2, 0, 3, 6, 3, 0, 3, 7, 3, 0,
    3, 7, 0, 4, 2, 0, 0, 0, 0, 0, 0,
];

struct DailyActivity {
    id_str: const u8[:],
    title: const u8[:],
    first_weekday: i64 = 0,
    width: f32 = 604.0,
    height: f32 = 86.0,
}

fn new(id: const u8[:], title: const u8[:]) -> DailyActivity {
    DailyActivity { id_str: id, title: title, first_weekday: 0, width: 604.0, height: 86.0 }
}

fn set_first_weekday(c: DailyActivity&, weekday: i64) {
    c.first_weekday = ((weekday % 7) + 7) % 7;
}

fn day_of_year_date(year: i32, day_idx: i64) -> kui::CivilDate {
    var m: i32 = 1;
    var rem: i32 = day_idx as i32;
    while m < 12 {
        let dim = kui::days_in_month(year, m);
        if rem < dim { break; }
        rem -= dim;
        m += 1;
    }
    kui::CivilDate { year: year, month: m, day: rem + 1 }
}

fn format_grouped_i64(v: i64) -> u8[>..] {
    var out: u8[>..] = [];
    let s = str(v);
    for i in 0..s.len {
        if i > 0 && ((s.len - i) % 3) == 0 { out.push(','); }
        out.push(s[i]);
    }
    out
}

fn render_calendar(
    c: DailyActivity,
    ui: kui_ui::Ui&,
    year: i32,
    counts: const u8[:],
    year_labels: const (const u8[:])[:],
    selected_year: i64,
) -> kui_ui::El, i64 {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let accent = kui::theme_global().tokens.colors.accent;
    let base = kui_ui::eid_hash(c.id_str);
    let canvas_id = kui_ui::eid_child(base, "canvas");

    var next_year = selected_year;
    for i in 0..year_labels.len {
        let yid = kui_ui::eid_index(kui_ui::eid_child(base, "yr"), i);
        if ui.was_clicked(yid) {
            next_year = i;
        }
    }

    var pinned_idx: i64 = -1;
    var hovered_idx: i64 = -1;
    {
        let sr .= ui.state_of(canvas_id);
        if !sr.initialized {
            sr.initialized = true;
            sr.int_val = -1;
        }
        pinned_idx = sr.int_val;
    }

    let n = counts.len;
    let total_slots = n + c.first_weekday;
    let cols = max(1, (total_slots + 6) / 7);
    let cell: f32 = 9.0;
    let gap: f32 = 2.4;
    let step = cell + gap;
    let grid_w = (cols as f32) * step - gap;
    let grid_h = 7.0 * step - gap;

    if n > 0 {
        let cb = ui.bounds_of(canvas_id);
        if cb.size.width > 10.0 && cb.size.height > 10.0 {
            let lx = ui.mouse_pos.x - cb.origin.x;
            let ly = ui.mouse_pos.y - cb.origin.y;
            if lx >= 0.0 && lx <= grid_w && ly >= 0.0 && ly <= grid_h && (ui.is_hovered(canvas_id) || ui.was_clicked(canvas_id)) {
                let col = floor(lx / step) as i64;
                let row = floor(ly / step) as i64;
                let slot = col * 7 + row;
                let idx = slot - c.first_weekday;
                if idx >= 0 && idx < n {
                    if ui.was_clicked(canvas_id) {
                        pinned_idx = if pinned_idx == idx { -1 } else { idx };
                    } else {
                        hovered_idx = idx;
                    }
                }
            }
        }
    }
    if pinned_idx >= n { pinned_idx = -1; }
    let inspect_idx = if hovered_idx >= 0 { hovered_idx } else { pinned_idx };
    {
        let sr .= ui.state_of(canvas_id);
        sr.int_val = pinned_idx;
    }

    var max_v: f32 = 1.0;
    var total_sum: i64 = 0;
    for v in counts {
        let fv = v as f32;
        if fv > max_v { max_v = fv; }
        total_sum += v as i64;
    }

    let levels: f32[5] = [0.0, 0.24, 0.48, 0.72, 1.0];
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for i in 0..n {
        let slot = i + c.first_weekday;
        let col = slot / 7;
        let row = slot % 7;
        let cx = (col as f32) * step;
        let cy = (row as f32) * step;
        let raw = counts[i] as f32;
        var lvl: i64 = 0;
        if raw > 0.0 {
            let ratio = raw / max_v;
            if ratio <= 0.25 { lvl = 1; }
            else if ratio <= 0.50 { lvl = 2; }
            else if ratio <= 0.75 { lvl = 3; }
            else { lvl = 4; }
        }
        let base_c = if lvl == 0 {
            p.stage
        } else {
            p.stage.blend(accent.opacity(levels[lvl]))
        };
        let is_hi = inspect_idx == i;
        pb.reset();
        pb.add_rounded_rect(cx, cy, cell, cell, 2.0, 2.0);
        pb.fill_into(dl, if is_hi { p.bright } else { base_c });
    }

    let canvas = kui_ui::canvas_el(ui, grid_w, grid_h, dl.vertices)
        .id_u64(canvas_id)
        .role(kgpui::Role.Button)
        .aria_label(c.title)
        .tab_index(0)
        .cursor_pointer();

    let readout: u8[>..] = if inspect_idx >= 0 && inspect_idx < n {
        let dt = day_of_year_date(year, inspect_idx);
        let iso = kui::format_iso_date(dt);
        str(iso, " · ", counts[inspect_idx] as i64, " ", kui::tr(ui, "contributions", "次贡献"))
    } else {
        str(format_grouped_i64(total_sum), " ", kui::tr(ui, "contributions in ", "次贡献 · "), year)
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
    for i in 0..year_labels.len {
        let yid = kui_ui::eid_index(kui_ui::eid_child(base, "yr"), i);
        let act = i == next_year;
        range_bar = range_bar.child(
            kui_ui::div(ui)
                .id_u64(yid)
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
                    kui_ui::text_el(ui, year_labels[i])
                        .text_size(12.0)
                        .font_medium()
                        .font_mono()
                        .text_color(if act { p.ink } else { p.secondary })
                        .whitespace_nowrap(),
                ),
        );
    }

    let months_en: (const u8[:])[12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    let months_zh: (const u8[:])[12] = ["1月", "2月", "3月", "4月", "5月", "6月", "7月", "8月", "9月", "10月", "11月", "12月"];
    var month_row = kui_ui::div(ui)
        .w(grid_w)
        .ml(28.0)
        .flex_row()
        .items_center()
        .justify_between();
    for m in 0..12 {
        month_row = month_row.child(
            kui_ui::text_el(ui, if ui.chinese { months_zh[m] } else { months_en[m] })
                .text_size(10.0)
                .text_color(p.faint)
                .whitespace_nowrap(),
        );
    }

    let wd_col = kui_ui::div(ui)
        .flex_none()
        .w(24.0)
        .h(grid_h)
        .flex_col()
        .justify_between()
        .items_end()
        .py_pad(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Mon", "一")).text_size(9.5).text_color(p.faint).whitespace_nowrap())
        .child(kui_ui::text_el(ui, kui::tr(ui, "Wed", "三")).text_size(9.5).text_color(p.faint).whitespace_nowrap())
        .child(kui_ui::text_el(ui, kui::tr(ui, "Fri", "五")).text_size(9.5).text_color(p.faint).whitespace_nowrap());

    var legend = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .justify_end()
        .gap(4.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Less", "少")).text_size(10.5).text_color(p.faint).whitespace_nowrap());
    for l in 0..5 {
        let swatch = if l == 0 { p.stage } else { p.stage.blend(accent.opacity(levels[l])) };
        legend = legend.child(kui_ui::div(ui).size(9.0).rounded(2.0).bg(swatch).flex_none());
    }
    legend = legend.child(kui_ui::text_el(ui, kui::tr(ui, "More", "多")).text_size(10.5).text_color(p.faint).whitespace_nowrap());

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(grid_w + 76.0)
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
                )
                .child(range_bar),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .overflow_x_scroll()
                .flex_col()
                .gap(4.0)
                .child(month_row)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(wd_col)
                        .child(canvas),
                ),
        )
        .child(legend);

    return card, next_year;
}

fn render(c: DailyActivity, ui: kui_ui::Ui&, samples: const kui::Sample[:]) -> kui_ui::El {
    kui::render_plot(ui, c.id_str, kui::PlotKind.Calendar, c.title, samples, c.width, c.height)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:activity-heatmap");
    var period: i64 = 0;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            period = max(0, min(2, r.int_val));
        }
    }
    let year: i32 = 2025 - (period as i32);
    let jan1 = kui::CivilDate { year: year, month: 1, day: 1 };
    var act = new("activity-heatmap-demo", kui::tr(ui, "Contributions", "贡献记录"));
    act.set_first_weekday(kui::weekday_sun0(jan1) as i64);
    let years: (const u8[:])[3] = ["2025", "2024", "2023"];

    var el = kui_ui::div(ui);
    var next_p = period;
    if period == 0 {
        let e, np = render_calendar(act, ui, year, ACTIVITY_2025, years, period);
        el = e; next_p = np;
    } else if period == 1 {
        let e, np = render_calendar(act, ui, year, ACTIVITY_2024, years, period);
        el = e; next_p = np;
    } else {
        let e, np = render_calendar(act, ui, year, ACTIVITY_2023, years, period);
        el = e; next_p = np;
    }
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = next_p;
    }
    el
}
