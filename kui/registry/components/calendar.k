// Calendar — Proleptic Gregorian calendar grid with animated month switching and keyboard navigation.
// Source-to-source pure-K port of KUI `registry/src/components/calendar.rs`,
// `primitives/form_dates.rs`, and `family_story/forms.rs`.

namespace kui_calendar;

import std;
import os;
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
import primitives.glyph;
import primitives.form_dates;

fn civil_serial(d: kui::CivilDate) -> i64 { kui::civil_serial(d) }
fn civil_from_serial(s: i64) -> kui::CivilDate { kui::civil_from_serial(s) }
fn add_days(d: kui::CivilDate, n: i32) -> kui::CivilDate { kui::add_days(d, n) }
fn add_months(d: kui::CivilDate, n: i32) -> kui::CivilDate { kui::add_months(d, n) }

fn format_civil(d: kui::CivilDate, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if zh {
        format(out, d.year, "年", d.month, "月", d.day, "日");
    } else {
        let m_abbr: const u8[:][12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        let mi = max(0, min(11, d.month - 1));
        format(out, m_abbr[mi], " ", d.day, ", ", d.year);
    }
    out
}

fn format_month_heading(m: kui::CivilDate, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if zh {
        format(out, m.year, "年", m.month, "月");
    } else {
        format(out, kui::month_name(m.month, false), " ", m.year);
    }
    out
}

struct Calendar {
    id_str: const u8[:],
    label: const u8[:],
    today: kui::CivilDate = kui::CivilDate { year: 2026, month: 10, day: 14 },
    view: kui::CivilDate = kui::CivilDate { year: 2026, month: 10, day: 1 },
    selected: kui::CivilDate = kui::CivilDate { year: 2026, month: 10, day: 17 },
    has_selected: bool = true,
    has_min: bool = false,
    min_date: kui::CivilDate = kui::CivilDate { year: 1970, month: 1, day: 1 },
    has_max: bool = false,
    max_date: kui::CivilDate = kui::CivilDate { year: 9999, month: 12, day: 31 },
}

fn new(id: const u8[:], label: const u8[:], today: kui::CivilDate) -> Calendar {
    Calendar {
        id_str: id,
        label: label,
        today: today,
        view: kui::CivilDate { year: today.year, month: today.month, day: 1 },
        selected: today,
        has_selected: false,
        has_min: false,
        min_date: kui::CivilDate { year: 1970, month: 1, day: 1 },
        has_max: false,
        max_date: kui::CivilDate { year: 9999, month: 12, day: 31 },
    }
}

fn is_allowed(c: const Calendar&, d: kui::CivilDate) -> bool {
    if c.has_min && kui::date_cmp(d, c.min_date) < 0 { return false; }
    if c.has_max && kui::date_cmp(d, c.max_date) > 0 { return false; }
    true
}

fn render(c: Calendar&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(c.id_str);
    let prev_id = kui_ui::eid_child(base, "prev");
    let next_id = kui_ui::eid_child(base, "next");
    let today_id = kui_ui::eid_child(base, "today");
    let grid_id = kui_ui::eid_child(base, "grid");
    let anim_id = kui_ui::eid_child(base, "anim");

    var changed = false;

    let prev_disabled = c.has_min && (c.view.year * 12 + c.view.month) <= (c.min_date.year * 12 + c.min_date.month);
    let next_disabled = c.has_max && (c.view.year * 12 + c.view.month) >= (c.max_date.year * 12 + c.max_date.month);

    if !prev_disabled && ui.was_clicked(prev_id) { c.view = add_months(c.view, -1); }
    if !next_disabled && ui.was_clicked(next_id) { c.view = add_months(c.view, 1); }
    if ui.was_clicked(today_id) && is_allowed(c, c.today) {
        c.selected = c.today;
        c.has_selected = true;
        c.view = kui::CivilDate { year: c.today.year, month: c.today.month, day: 1 };
        changed = true;
    }

    var active = if c.has_selected { c.selected } else { c.today };
    if ui.state_of(grid_id).initialized { active = civil_from_serial(ui.state_of(grid_id).int_val); }
    if ui.was_clicked(prev_id) || ui.was_clicked(next_id) { active = c.view; }
    if ui.is_focused(grid_id) {
        let next, moved = kui::date_cursor_key(ui, active);
        if moved {
            active = next;
            if c.has_min && kui::date_cmp(active, c.min_date) < 0 { active = c.min_date; }
            if c.has_max && kui::date_cmp(active, c.max_date) > 0 { active = c.max_date; }
            c.view = active;
            ui.set_focus(grid_id, true);
        } else if kui::date_activate(ui) && is_allowed(c, active) {
            changed = !c.has_selected || !kui::date_eq(c.selected, active);
            c.selected = active;
            c.has_selected = true;
        }
    }

    let first_of_month = kui::CivilDate { year: c.view.year, month: c.view.month, day: 1 };
    let first_wd = kui::weekday_sun0(first_of_month);
    let grid_start = add_days(first_of_month, -first_wd);

    for idx in 0..42 {
        let d = add_days(grid_start, idx as i32);
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "cell"), idx);
        if is_allowed(c, d) && ui.was_clicked(cid) {
            ui.set_focus(grid_id, false);
            active = d;
            c.selected = d;
            c.has_selected = true;
            c.view = kui::CivilDate { year: d.year, month: d.month, day: 1 };
            changed = true;
        }
    }

    if changed { active = c.selected; }
    ui.state_of(grid_id).initialized = true;
    ui.state_of(grid_id).int_val = civil_serial(active);
    let target_m: f32 = c.view.year * 12 + c.view.month;
    var offset: f32 = 0.0;
    var need_anim = false;
    {
        let st .= ui.state_of(anim_id);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_snappy(target_m);
        }
        let cur_m, _ = st.primary_slide.value(rm);
        if abs(target_m - cur_m) > 2.0 {
            let dir: f32 = if target_m > cur_m { 1.0 } else { -1.0 };
            st.primary_slide.reset(target_m - dir);
        }
        st.primary_slide.duration(target_m, 0.36, rm);
        let mv, ma = st.primary_slide.value(rm);
        offset = kui_ui::clampf(target_m - mv, -1.0, 1.0);
        if ma { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    let width: f32 = min(328.0, max(268.0, ui.viewport_w - 32.0));
    let inner_w: f32 = width - 26.0;
    let gap_px: f32 = 4.0;
    let cell: f32 = floor((inner_w - gap_px * 6.0) / 7.0);

    var prev_btn = kui_ui::div(ui)
        .id_u64(prev_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Previous month", "上个月"))
        .tab_index(if prev_disabled { -1 } else { 0 })
        .size(32.0)
        .flex_none()
        .rounded(r)
        .flex_row()
        .items_center()
        .justify_center()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, "‹").text_size(18.0).text_color(p.secondary));
    if prev_disabled { prev_btn = prev_btn.opacity(0.36); } else { prev_btn = prev_btn.hover_bg(p.hover).cursor_pointer(); }

    var next_btn = kui_ui::div(ui)
        .id_u64(next_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Next month", "下个月"))
        .tab_index(if next_disabled { -1 } else { 0 })
        .size(32.0)
        .flex_none()
        .rounded(r)
        .flex_row()
        .items_center()
        .justify_center()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, "›").text_size(18.0).text_color(p.secondary));
    if next_disabled { next_btn = next_btn.opacity(0.36); } else { next_btn = next_btn.hover_bg(p.hover).cursor_pointer(); }

    let today_btn = kui_ui::div(ui)
        .id_u64(today_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Today", "今天"))
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .flex_none()
        .rounded(r)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Today", "今天")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let head = kui_ui::div(ui)
        .w_full()
        .h(34.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(kui_ui::text_el(ui, format_month_heading(c.view, zh)).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(2.0)
                .flex_none()
                .child(today_btn)
                .child(prev_btn)
                .child(next_btn)
        );

    let wdays_en: const u8[:][7] = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"];
    let wdays_zh: const u8[:][7] = ["日", "一", "二", "三", "四", "五", "六"];
    var wrow = kui_ui::div(ui)
        .w_full()
        .h(24.0)
        .mt(10.0)
        .mb(4.0)
        .flex_row()
        .items_center()
        .gap(gap_px);
    for wi in 0..7 {
        let lbl = if zh { wdays_zh[wi] } else { wdays_en[wi] };
        wrow = wrow.child(
            kui_ui::div(ui)
                .w(cell)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, lbl).text_size(12.0).text_color(p.faint))
        );
    }

    var grid = kui_ui::div(ui)
        .id_u64(grid_id)
        .role(kgpui::Role.Grid)
        .aria_label(c.label)
        .tab_index(0)
        .relative()
        .left(offset * 18.0)
        .opacity(1.0 - abs(offset) * 0.4)
        .w_full()
        .flex_col()
        .gap(gap_px);

    for wk in 0..6 {
        var row_el = kui_ui::div(ui).w_full().h(cell).flex_row().gap(gap_px);
        for dow in 0..7 {
            let idx = wk * 7 + dow;
            let d = add_days(grid_start, idx as i32);
            let cid = kui_ui::eid_index(kui_ui::eid_child(base, "cell"), idx);
            let enabled = is_allowed(c, d);
            let in_month = d.month == c.view.month;
            let is_sel = c.has_selected && kui::date_eq(d, c.selected);
            let is_today = kui::date_eq(d, c.today);
            let txt_col = if is_sel { p.inverse } else if !in_month { p.faint } else { p.ink };

            var day_txt = kui_ui::text_el(ui, str(d.day)).text_size(13.0).text_color(txt_col);
            if is_sel || is_today { day_txt = day_txt.font_medium(); }

            var cell_el = kui_ui::div(ui)
                .id_u64(cid)
                .role(kgpui::Role.GridCell)
                .aria_label(format_civil(d, zh))
                .selected(is_sel)
                .relative()
                .w(cell)
                .h(cell)
                .flex_none()
                .rounded(r)
                .flex_row()
                .items_center()
                .justify_center()
                .bg(if is_sel { p.bright } else { kgpui::transparent_black() })
                .child(day_txt);

            if !is_sel && kui::date_eq(d, active) && ui.is_focus_visible(grid_id) {
                cell_el = cell_el.border_1().border_color(p.faint);
            }
            if !enabled { cell_el = cell_el.opacity(0.36); }
            else if !is_sel { cell_el = cell_el.hover_bg(p.hover).cursor_pointer(); }
            else { cell_el = cell_el.cursor_pointer(); }

            if is_today {
                cell_el = cell_el.child(
                    kui_ui::div(ui)
                        .absolute()
                        .bottom(4.0)
                        .size(4.0)
                        .rounded_full()
                        .bg(if is_sel { p.inverse } else { p.ink })
                );
            }
            row_el = row_el.child(cell_el);
        }
        grid = grid.child(row_el);
    }

    let panel = kui_ui::div(ui)
        .id_u64(base)
        .w(width)
        .p(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .child(head)
        .child(wrow)
        .child(grid);

    return panel, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:calendar:state");
    let today = civil_from_serial(time_ns() / 86400000000000);
    let default_sel = add_days(today, 3);
    var cal = new("kui-calendar-demo", kui::tr(ui, "Review calendar", "评审日历"), today);
    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = civil_serial(default_sel);
            st.float_val = default_sel.year * 12 + default_sel.month;
            st.bool_val = true;
        }
        cal.selected = civil_from_serial(st.int_val);
        cal.has_selected = st.bool_val;
        let ym = round(st.float_val) as i32;
        let yr = (ym - 1) / 12;
        let mo = ym - yr * 12;
        cal.view = kui::CivilDate { year: yr, month: max(1, min(12, mo)), day: 1 };
    }

    let el, _ = cal.render(ui);

    {
        let st .= ui.state_of(sid);
        st.int_val = civil_serial(cal.selected);
        st.bool_val = cal.has_selected;
        st.float_val = cal.view.year * 12 + cal.view.month;
    }

    el
}
