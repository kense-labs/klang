// DatePicker — Civil date field with calendar popover, min/max bounds, Clear action, and bilingual formatting.
// Source-to-source pure-K port of KUI `registry/src/components/date_picker.rs`,
// `primitives/form_dates.rs`, and `family_story/forms.rs`.

namespace kui_date_picker;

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
import primitives.pro_icons;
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

struct DatePicker {
    id_str: const u8[:],
    label: const u8[:],
    description: const u8[:] = "",
    today: kui::CivilDate = kui::CivilDate { year: 2026, month: 10, day: 14 },
    view: kui::CivilDate = kui::CivilDate { year: 2026, month: 10, day: 1 },
    selected: kui::CivilDate = kui::CivilDate { year: 2026, month: 10, day: 17 },
    has_value: bool = true,
    has_min: bool = false,
    min_date: kui::CivilDate = kui::CivilDate { year: 1970, month: 1, day: 1 },
    open: bool = false,
}

fn new(id: const u8[:], label: const u8[:], today: kui::CivilDate) -> DatePicker {
    DatePicker {
        id_str: id,
        label: label,
        description: "",
        today: today,
        view: kui::CivilDate { year: today.year, month: today.month, day: 1 },
        selected: today,
        has_value: false,
        has_min: false,
        min_date: kui::CivilDate { year: 1970, month: 1, day: 1 },
        open: false,
    }
}

fn render(dp: DatePicker&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(dp.id_str);
    let trig_id = kui_ui::eid_child(base, "trigger");
    let prev_id = kui_ui::eid_child(base, "prev");
    let next_id = kui_ui::eid_child(base, "next");
    let today_id = kui_ui::eid_child(base, "today");
    let clear_id = kui_ui::eid_child(base, "clear");
    let anim_id = kui_ui::eid_child(base, "anim");

    let grid_id = kui_ui::eid_child(base, "grid");
    let was_open = dp.open;
    var active = if dp.has_value { dp.selected } else { dp.today };
    if was_open && ui.state_of(grid_id).initialized { active = civil_from_serial(ui.state_of(grid_id).int_val); }
    var changed = false;

    if dp.open && ui.mouse_down_left && !ui.bounds_of(base).contains(ui.mouse_pos) {
        dp.open = false;
    }
    if ui.was_clicked(trig_id) || (!dp.open && ui.is_focused(trig_id) && ui.key_pressed_named("Down")) {
        dp.open = !dp.open;
    }
    if dp.open && ui.key_pressed_named("Escape") {
        dp.open = false;
    }

    if dp.open && !was_open {
        if dp.has_min && kui::date_cmp(active, dp.min_date) < 0 { active = dp.min_date; }
        dp.view = active;
        ui.set_focus(grid_id, ui.focus_visible || ui.key_pressed_named("Down"));
    } else if dp.open && ui.is_focused(grid_id) {
        let next, moved = kui::date_cursor_key(ui, active);
        if moved {
            active = if dp.has_min && kui::date_cmp(next, dp.min_date) < 0 { dp.min_date } else { next };
            dp.view = active;
            ui.set_focus(grid_id, true);
        } else if kui::date_activate(ui) {
            changed = !dp.has_value || !kui::date_eq(dp.selected, active);
            dp.selected = active;
            dp.has_value = true;
            dp.open = false;
        }
    }
    let prev_disabled = dp.has_min && (dp.view.year * 12 + dp.view.month) <= (dp.min_date.year * 12 + dp.min_date.month);
    if dp.open {
        if !prev_disabled && ui.was_clicked(prev_id) {
            dp.view = add_months(dp.view, -1);
        }
        if ui.was_clicked(next_id) {
            dp.view = add_months(dp.view, 1);
        }
        if ui.was_clicked(prev_id) || ui.was_clicked(next_id) {
            active = dp.view;
            if dp.has_min && kui::date_cmp(active, dp.min_date) < 0 { active = dp.min_date; }
        }
        if ui.was_clicked(today_id) {
            dp.selected = dp.today;
            dp.has_value = true;
            dp.view = kui::CivilDate { year: dp.today.year, month: dp.today.month, day: 1 };
            dp.open = false;
            changed = true;
        }
        if ui.was_clicked(clear_id) {
            if dp.has_value {
                dp.has_value = false;
                changed = true;
            }
            dp.open = false;
        }
    }

    let first_of_month = kui::CivilDate { year: dp.view.year, month: dp.view.month, day: 1 };
    let first_wd = kui::weekday_sun0(first_of_month);
    let grid_start = add_days(first_of_month, -first_wd);

    if dp.open {
        for idx in 0..42 {
            let d = add_days(grid_start, idx as i32);
            let allowed = !dp.has_min || kui::date_cmp(d, dp.min_date) >= 0;
            let cid = kui_ui::eid_index(kui_ui::eid_child(base, "day"), idx);
            if allowed && ui.was_clicked(cid) {
                dp.selected = d;
                dp.has_value = true;
                dp.view = kui::CivilDate { year: d.year, month: d.month, day: 1 };
                dp.open = false;
                changed = true;
            }
        }
    }

    if was_open && !dp.open && !ui.mouse_down_left { ui.set_focus(trig_id, kui::date_activate(ui) || ui.key_pressed_named("Escape")); }
    ui.state_of(grid_id).initialized = true;
    ui.state_of(grid_id).int_val = civil_serial(active);
    var reveal: f32 = if dp.open { 1.0 } else { 0.0 };
    var need_anim = false;
    {
        let st .= ui.state_of(anim_id);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_snappy(reveal);
        }
        st.primary_slide.duration(if dp.open { 1.0 } else { 0.0 }, if dp.open { 0.24 } else { 0.14 }, rm);
        let rv, ra = st.primary_slide.value(rm);
        reveal = kui_ui::clamp01(rv);
        if ra { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    let w_px: f32 = min(340.0, max(1.0, ui.viewport_w - (if ui.viewport_w < 532.0 { 34.0 } else { 16.0 })));
    var title_buf: u8[>..] = [];
    if dp.has_value {
        title_buf = format_civil(dp.selected, zh);
    } else {
        title_buf.append(kui::tr(ui, "Select date", "选择日期"));
    }

    let trigger = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(dp.label)
        .expanded(dp.open)
        .tab_index(0)
        .w_full()
        .h(44.0)
        .px_pad(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(if ui.is_hovered(trig_id) { p.faint } else { p.line })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(9.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 16.0, p.faint))
        .child(
            kui_ui::text_el(ui, title_buf)
                .text_size(14.0)
                .font_medium()
                .text_color(if dp.has_value { p.ink } else { p.faint })
                .flex_1()
                .min_w(0.0)
                .truncate()
        )
        .child(kui::glyph_icon(ui, if dp.open { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.faint));

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w(w_px)
        .flex_col()
        .gap(8.0);

    if dp.label.len > 0 {
        root = root.child(
            kui_ui::text_el(ui, dp.label)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        );
    }
    root = root.child(trigger);

    if dp.open || reveal > 0.02 {
        let pop_w: f32 = if ui.viewport_w <= 360.0 { w_px } else { 320.0 };
        let inset: f32 = if ui.viewport_w <= 360.0 { 12.0 } else { 16.0 };
        let gap_px: f32 = 4.0;
        let cell: f32 = (pop_w - 2.0 * inset - 2.0 - gap_px * 6.0) / 7.0;

        var prev_btn = kui_ui::div(ui)
            .id_u64(prev_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Previous month", "上个月"))
            .tab_index(if prev_disabled { -1 } else { 0 })
            .size(30.0)
            .flex_none()
            .rounded(r)
            .flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, "‹").text_size(17.0).text_color(p.secondary));
        if prev_disabled { prev_btn = prev_btn.opacity(0.36); } else { prev_btn = prev_btn.hover_bg(p.hover).cursor_pointer(); }

        let next_btn = kui_ui::div(ui)
            .id_u64(next_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Next month", "下个月"))
            .tab_index(0)
            .size(30.0)
            .flex_none()
            .rounded(r)
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, "›").text_size(17.0).text_color(p.secondary));

        let today_btn = kui_ui::div(ui)
            .id_u64(today_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Today", "今天"))
            .tab_index(0)
            .h(26.0)
            .px_pad(8.0)
            .flex_none()
            .rounded(r)
            .border_1()
            .border_color(p.line)
            .bg(p.panel)
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Today", "今天")).text_size(12.0).text_color(p.ink).whitespace_nowrap());

        let head = kui_ui::div(ui)
            .w_full()
            .h(32.0)
            .flex_row()
            .items_center()
            .justify_between()
            .child(kui_ui::text_el(ui, format_month_heading(dp.view, zh)).text_size(15.0).font_medium().text_color(p.ink))
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(2.0).flex_none()
                    .child(today_btn).child(prev_btn).child(next_btn)
            );

        let wdays_en: const u8[:][7] = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"];
        let wdays_zh: const u8[:][7] = ["日", "一", "二", "三", "四", "五", "六"];
        var wrow = kui_ui::div(ui).w_full().h(22.0).mt(8.0).mb(4.0).flex_row().gap(gap_px);
        for wi in 0..7 {
            let lbl = if zh { wdays_zh[wi] } else { wdays_en[wi] };
            wrow = wrow.child(
                kui_ui::div(ui).w(cell).flex_none().flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, lbl).text_size(12.0).text_color(p.faint))
            );
        }

        var grid = kui_ui::div(ui).id_u64(grid_id).role(kgpui::Role.Grid).tab_index(0).w_full().flex_col().gap(gap_px);
        for wk in 0..6 {
            var row_el = kui_ui::div(ui).w_full().h(cell).flex_row().gap(gap_px);
            for dow in 0..7 {
                let idx = wk * 7 + dow;
                let d = add_days(grid_start, idx as i32);
                let allowed = !dp.has_min || kui::date_cmp(d, dp.min_date) >= 0;
                let in_month = d.month == dp.view.month;
                let is_sel = dp.has_value && kui::date_eq(d, dp.selected);
                let is_today = kui::date_eq(d, dp.today);
                let cid = kui_ui::eid_index(kui_ui::eid_child(base, "day"), idx);
                let txt_col = if is_sel { p.inverse } else if !in_month { p.faint } else { p.ink };

                var cell_el = kui_ui::div(ui)
                    .id_u64(cid)
                    .role(kgpui::Role.GridCell).aria_label(format_civil(d, zh))
                    .selected(is_sel)
                    .relative()
                    .w(cell)
                    .h(cell)
                    .flex_none()
                    .rounded(r)
                    .bg(if is_sel { p.bright } else { kgpui::transparent_black() })
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, str(d.day)).text_size(13.0).text_color(txt_col));

                if !is_sel && kui::date_eq(d, active) && ui.is_focus_visible(grid_id) {
                    cell_el = cell_el.border_1().border_color(p.faint);
                }
                if !allowed { cell_el = cell_el.opacity(0.36); }
                else if !is_sel { cell_el = cell_el.hover_bg(p.hover).cursor_pointer(); }
                else { cell_el = cell_el.cursor_pointer(); }

                if is_today {
                    cell_el = cell_el.child(
                        kui_ui::div(ui).absolute().bottom(3.0).size(4.0).rounded_full()
                            .bg(if is_sel { p.inverse } else { p.ink })
                    );
                }
                row_el = row_el.child(cell_el);
            }
            grid = grid.child(row_el);
        }

        var status_str: u8[>..] = [];
        if dp.has_value {
            status_str.append(kui::tr(ui, "Selected ", "已选择 "));
            status_str.append(format_civil(dp.selected, zh));
        } else {
            status_str.append(kui::tr(ui, "Choose a day", "选择一天"));
        }

        let footer = kui_ui::div(ui)
            .w_full()
            .mt(6.0)
            .pt(10.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(clear_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Clear", "清除"))
                    .tab_index(0)
                    .h(26.0)
                    .px_pad(8.0)
                    .rounded(r)
                    .border_1()
                    .border_color(p.line)
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .flex_none()
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Clear", "清除")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
            )
            .child(kui_ui::text_el(ui, status_str).text_size(12.0).text_color(p.secondary).truncate());

        let popover = kui_ui::div(ui)
            .w(pop_w)
            .p(inset)
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .opacity(reveal)
            .flex_col()
            .child(head)
            .child(wrow)
            .child(grid)
            .child(footer);
        root = root.child(popover);
    } else if dp.description.len > 0 {
        root = root.child(
            kui_ui::text_el(ui, dp.description)
                .text_size(12.0).line_height(17.0)
                .text_color(p.faint)
        );
    }

    return root, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:date-picker:state");
    let today = civil_from_serial(time_ns() / 86400000000000);
    let default_d = add_days(today, 3);

    var dp = new("kui-date-picker-demo", kui::tr(ui, "Launch date", "发布日期"), today);
    dp.description = kui::tr(ui, "Pick the date for the review handoff.", "选择评审交接的日期。");
    dp.has_min = true;
    dp.min_date = today;

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = civil_serial(default_d);
            st.bool_val = false;
            st.float_val = default_d.year * 12 + default_d.month;
            st.float_val2 = 1.0; // has_value
        }
        dp.selected = civil_from_serial(st.int_val);
        dp.open = st.bool_val;
        dp.has_value = st.float_val2 > 0.5;
        let ym = round(st.float_val) as i32;
        let yr = (ym - 1) / 12;
        let mo = ym - yr * 12;
        dp.view = kui::CivilDate { year: yr, month: max(1, min(12, mo)), day: 1 };
    }

    let el, _ = dp.render(ui);

    {
        let st .= ui.state_of(sid);
        st.int_val = civil_serial(dp.selected);
        st.bool_val = dp.open;
        st.float_val = dp.view.year * 12 + dp.view.month;
        st.float_val2 = if dp.has_value { 1.0 } else { 0.0 };
    }

    el
}
