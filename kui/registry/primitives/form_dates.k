// CivilDate ISO calendar math, leap years, weekday lookup, DateSpan, and Calendar rendering.
// Exact 1:1 port of KUI registry/src/primitives/form_dates.rs.

namespace kui;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import .family;
import .glyph;
import .control;

struct CivilDate {
    year: i32 = 2026,
    month: i32 = 11,
    day: i32 = 1,
}

struct DateSpan {
    start: CivilDate,
    end: CivilDate,
    has_end: bool = false,
}

fn is_leap_year(y: i32) -> bool {
    (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0)
}

fn days_in_month(y: i32, m: i32) -> i32 {
    if m == 2 { return if is_leap_year(y) { 29 } else { 28 }; }
    if m == 4 || m == 6 || m == 9 || m == 11 { return 30; }
    31
}

// Sakamoto algorithm: 0 = Sunday .. 6 = Saturday.
fn weekday_sun0(d: CivilDate) -> i32 {
    let t: i32[12] = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4];
    var y = d.year;
    if d.month < 3 { y -= 1; }
    let m_idx = max(0, min(11, d.month - 1));
    (y + y / 4 - y / 100 + y / 400 + t[m_idx] + d.day) % 7
}

fn date_cmp(a: CivilDate, b: CivilDate) -> i32 {
    if a.year != b.year { return if a.year < b.year { -1 } else { 1 }; }
    if a.month != b.month { return if a.month < b.month { -1 } else { 1 }; }
    if a.day != b.day { return if a.day < b.day { -1 } else { 1 }; }
    0
}

fn date_eq(a: CivilDate, b: CivilDate) -> bool { date_cmp(a, b) == 0 }

fn civil_serial(d: CivilDate) -> i64 {
    let m: i64 = d.month;
    let y: i64 = d.year - (if m <= 2 { 1 } else { 0 });
    let era: i64 = if y >= 0 { y / 400 } else { (y - 399) / 400 };
    let yo: i64 = y - era * 400;
    let mp: i64 = if m > 2 { m - 3 } else { m + 9 };
    let doy: i64 = (153 * mp + 2) / 5 + d.day - 1;
    let doe: i64 = yo * 365 + yo / 4 - yo / 100 + doy;
    era * 146097 + doe - 719468
}

fn civil_from_serial(s: i64) -> CivilDate {
    let z = s + 719468;
    let era: i64 = if z >= 0 { z / 146097 } else { (z - 146096) / 146097 };
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + (if m <= 2 { 1 } else { 0 });
    CivilDate { year: y as i32, month: m as i32, day: day as i32 }
}

fn add_days(d: CivilDate, n: i32) -> CivilDate {
    civil_from_serial(civil_serial(d) + n)
}

fn add_months(d: CivilDate, n: i32) -> CivilDate {
    let total = d.year * 12 + (d.month - 1) + n;
    let yr: i32 = if total >= 0 { total / 12 } else { (total - 11) / 12 };
    let mo: i32 = total - yr * 12 + 1;
    let max_d = days_in_month(yr, mo);
    CivilDate { year: yr, month: mo, day: min(d.day, max_d) }
}

// DateControl::key moves the grid cursor. Only activation changes the value.
fn date_cursor_key(ui: const kui_ui::Ui&, cur: CivilDate) -> CivilDate, bool {
    if ui.key_pressed_named("Left") { return add_days(cur, -1), true; }
    if ui.key_pressed_named("Right") { return add_days(cur, 1), true; }
    if ui.key_pressed_named("Up") { return add_days(cur, -7), true; }
    if ui.key_pressed_named("Down") { return add_days(cur, 7), true; }
    if ui.key_pressed_named("Home") { return add_days(cur, -weekday_sun0(cur)), true; }
    if ui.key_pressed_named("End") { return add_days(cur, 6 - weekday_sun0(cur)), true; }
    if ui.key_pressed_named("PageUp") { return add_months(cur, -1), true; }
    if ui.key_pressed_named("PageDown") { return add_months(cur, 1), true; }
    return cur, false;
}

fn date_activate(ui: const kui_ui::Ui&) -> bool {
    ui.key_pressed_named("Return") || ui.key_pressed_named("Enter") || ui.key_pressed_named("Space")
}

fn prev_month(d: CivilDate) -> CivilDate {
    if d.month <= 1 { return CivilDate { year: d.year - 1, month: 12, day: 1 }; }
    CivilDate { year: d.year, month: d.month - 1, day: 1 }
}

fn next_month(d: CivilDate) -> CivilDate {
    if d.month >= 12 { return CivilDate { year: d.year + 1, month: 1, day: 1 }; }
    CivilDate { year: d.year, month: d.month + 1, day: 1 }
}

fn month_name(m: i32, zh: bool) -> const u8[:] {
    if zh {
        return match m {
            1 => "1月", 2 => "2月", 3 => "3月", 4 => "4月",
            5 => "5月", 6 => "6月", 7 => "7月", 8 => "8月",
            9 => "9月", 10 => "10月", 11 => "11月", _ => "12月",
        };
    }
    match m {
        1 => "January", 2 => "February", 3 => "March", 4 => "April",
        5 => "May", 6 => "June", 7 => "July", 8 => "August",
        9 => "September", 10 => "October", 11 => "November", _ => "December",
    }
}

fn format_iso_date(d: CivilDate) -> u8[>..] {
    var out: u8[>..] = [];
    format(out, d.year, "-");
    if d.month < 10 { out.push('0'); }
    format(out, d.month, "-");
    if d.day < 10 { out.push('0'); }
    format(out, d.day);
    return out;
}

// Render a full interactive KUI Calendar grid (month header, weekday strip, 7-column day cells).
fn render_calendar_grid(
    ui: kui_ui::Ui&,
    id_prefix: const u8[:],
    view_month: CivilDate&,
    selected: CivilDate&,
) -> kui_ui::El, bool {
    let p = paint_get();
    let r = surface_radius();
    let zh = ui.chinese || g_language == UiLanguage.Chinese;
    let base_id = kui_ui::eid_hash(id_prefix);
    let prev_id = kui_ui::eid_child(base_id, "prev");
    let next_id = kui_ui::eid_child(base_id, "next");

    if ui.was_clicked(prev_id) { view_month = prev_month(view_month); }
    if ui.was_clicked(next_id) { view_month = next_month(view_month); }

    var changed = false;
    let header_title = if zh {
        str(view_month.year, "年 ", month_name(view_month.month, true))
    } else {
        str(month_name(view_month.month, false), " ", view_month.year)
    };

    let header = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .justify_between()
        .w_full()
        .child(
            kui_ui::div(ui)
                .id_u64(prev_id)
                .role(kgpui::Role.Button)
                .aria_label(tr(ui, "Previous month", "上个月"))
                .tab_index(0)
                .size(28.0)
                .flex_row().items_center().justify_center()
                .rounded(r)
                .hover_bg(p.hover)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "‹").text_size(16.0).text_color(p.ink))
        )
        .child(kui_ui::text_el(ui, header_title).text_size(14.0).font_medium().text_color(p.ink))
        .child(
            kui_ui::div(ui)
                .id_u64(next_id)
                .role(kgpui::Role.Button)
                .aria_label(tr(ui, "Next month", "下个月"))
                .tab_index(0)
                .size(28.0)
                .flex_row().items_center().justify_center()
                .rounded(r)
                .hover_bg(p.hover)
                .cursor_pointer()
                .child(kui_ui::text_el(ui, "›").text_size(16.0).text_color(p.ink))
        );

    let wdays_en: const u8[:][7] = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"];
    let wdays_zh: const u8[:][7] = ["日", "一", "二", "三", "四", "五", "六"];
    var wrow = kui_ui::div(ui).flex_row().gap(2.0);
    for wd in 0..7 {
        let lbl = if zh { wdays_zh[wd] } else { wdays_en[wd] };
        wrow = wrow.child(
            kui_ui::div(ui)
                .w(32.0).h(24.0)
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, lbl).text_size(11.0).text_color(p.faint))
        );
    }

    let first_wd = weekday_sun0(CivilDate { year: view_month.year, month: view_month.month, day: 1 });
    let total_days = days_in_month(view_month.year, view_month.month);

    var grid = kui_ui::div(ui).flex_col().gap(2.0);
    var day_num: i32 = 1 - first_wd;
    for _ in 0..6 {
        if day_num > total_days { break; }
        var row = kui_ui::div(ui).flex_row().gap(2.0);
        for _ in 0..7 {
            if day_num < 1 || day_num > total_days {
                row = row.child(kui_ui::div(ui).w(32.0).h(32.0));
            } else {
                let d = CivilDate { year: view_month.year, month: view_month.month, day: day_num };
                let cell_id = kui_ui::eid_index(base_id, (day_num as i64) + 100);
                let is_sel = date_eq(d, selected);
                if ui.was_clicked(cell_id) {
                    selected = d;
                    changed = true;
                }
                row = row.child(
                    kui_ui::div(ui)
                        .id_u64(cell_id)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .w(32.0).h(32.0)
                        .flex_row().items_center().justify_center()
                        .rounded(r)
                        .bg(if is_sel { p.bright } else { kgpui::transparent_black() })
                        .when(!is_sel) { it.hover_bg(p.hover) }
                        .cursor_pointer()
                        .focus_ring(p.focus)
                        .child(
                            kui_ui::text_el(ui, str(day_num))
                                .text_size(13.0)
                                .font_medium()
                                .text_color(if is_sel { p.inverse } else { p.ink })
                        )
                );
            }
            day_num += 1;
        }
        grid = grid.child(row);
    }

    let panel = kui_ui::div(ui)
        .flex_col()
        .gap(8.0)
        .p(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .child(header)
        .child(wrow)
        .child(grid);
    return panel, changed;
}
