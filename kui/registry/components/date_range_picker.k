// DateRangePicker — Dual-month date range picker with bilingual presets, range highlight band, and Apply/Cancel.
// Source-to-source pure-K port of KUI `registry/src/components/date_range_picker.rs`,
// `primitives/form_dates.rs`, and `family_story/forms.rs`.

namespace kui_date_range_picker;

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

fn format_span(a: kui::CivilDate, b: kui::CivilDate, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if zh {
        format(out, a.year, "年", a.month, "月", a.day, "日");
        if kui::date_eq(a, b) { return out; }
        out.append(" – ");
        if a.year != b.year {
            format(out, b.year, "年", b.month, "月", b.day, "日");
        } else if a.month != b.month {
            format(out, b.month, "月", b.day, "日");
        } else {
            format(out, b.day, "日");
        }
        return out;
    }
    let m_abbr: const u8[:][12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    let ma = m_abbr[max(0, min(11, a.month - 1))];
    let mb = m_abbr[max(0, min(11, b.month - 1))];
    if kui::date_eq(a, b) {
        format(out, ma, " ", a.day, ", ", a.year);
    } else if a.year != b.year {
        format(out, ma, " ", a.day, ", ", a.year, " – ", mb, " ", b.day, ", ", b.year);
    } else if a.month != b.month {
        format(out, ma, " ", a.day, " – ", mb, " ", b.day, ", ", b.year);
    } else {
        format(out, ma, " ", a.day, " – ", b.day, ", ", b.year);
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

struct PresetDef {
    label: const u8[:],
    start: kui::CivilDate,
    end: kui::CivilDate,
}

fn render_month_pane(
    ui: kui_ui::Ui&,
    base: u64,
    month: kui::CivilDate,
    pane_idx: i64,
    compact: bool,
    today: kui::CivilDate,
    max_date: kui::CivilDate,
    cursor: i64,
    span_start: kui::CivilDate,
    span_end: kui::CivilDate,
    prev_id: u64,
    next_id: u64,
    prev_disabled: bool,
    next_disabled: bool,
    grid_w: f32,
) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let cell: f32 = floor(grid_w / 7.0);

    var head = kui_ui::div(ui)
        .relative()
        .w(cell * 7.0)
        .h(32.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, format_month_heading(month, zh)).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());

    if pane_idx == 0 {
        var pb = kui_ui::div(ui)
            .id_u64(prev_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Previous month", "上个月"))
            .tab_index(if prev_disabled { -1 } else { 0 })
            .absolute()
            .left(0.0)
            .top(0.0)
            .size(32.0)
            .rounded(r)
            .flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, "‹").text_size(17.0).text_color(p.secondary));
        if prev_disabled { pb = pb.opacity(0.36); } else { pb = pb.hover_bg(p.hover).cursor_pointer(); }
        head = head.child(pb);
    }
    if pane_idx == 1 || compact {
        var nb = kui_ui::div(ui)
            .id_u64(next_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Next month", "下个月"))
            .tab_index(if next_disabled { -1 } else { 0 })
            .absolute()
            .right(0.0)
            .top(0.0)
            .size(32.0)
            .rounded(r)
            .flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, "›").text_size(17.0).text_color(p.secondary));
        if next_disabled { nb = nb.opacity(0.36); } else { nb = nb.hover_bg(p.hover).cursor_pointer(); }
        head = head.child(nb);
    }

    let wdays_en: const u8[:][7] = ["Su", "Mo", "Tu", "We", "Th", "Fr", "Sa"];
    let wdays_zh: const u8[:][7] = ["日", "一", "二", "三", "四", "五", "六"];
    var wrow = kui_ui::div(ui).w(cell * 7.0).h(26.0).flex_row().items_center();
    for wi in 0..7 {
        let lbl = if zh { wdays_zh[wi] } else { wdays_en[wi] };
        wrow = wrow.child(
            kui_ui::div(ui).w(cell).flex_none().flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, lbl).text_size(12.0).text_color(p.faint))
        );
    }

    let first_of_month = kui::CivilDate { year: month.year, month: month.month, day: 1 };
    let first_wd = kui::weekday_sun0(first_of_month);
    let grid_start = add_days(first_of_month, -first_wd);
    let s_lo = civil_serial(span_start);
    let s_hi = civil_serial(span_end);
    let m_first_s = civil_serial(first_of_month);
    let m_last_s = m_first_s + kui::days_in_month(month.year, month.month) - 1;

    var grid = kui_ui::div(ui).w(cell * 7.0).flex_col();
    for wk in 0..6 {
        let wk_start_s = civil_serial(add_days(grid_start, (wk * 7) as i32));
        var row_el = kui_ui::div(ui).relative().w(cell * 7.0).h(cell).flex_row();

        // Range band across days in this month that fall inside [s_lo, s_hi]
        let band_lo = max(s_lo, max(wk_start_s, m_first_s));
        let band_hi = min(s_hi, min(wk_start_s + 6, m_last_s));
        if band_hi >= band_lo {
            let x_px: f32 = (band_lo - wk_start_s) * cell;
            let bw_px: f32 = (band_hi - band_lo + 1) * cell;
            row_el = row_el.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(x_px)
                    .top(4.0)
                    .w(bw_px)
                    .h(cell - 8.0)
                    .rounded(r)
                    .bg(p.hover)
            );
        }

        for dow in 0..7 {
            let idx = wk * 7 + dow;
            let d = add_days(grid_start, idx as i32);
            if d.month != month.month {
                row_el = row_el.child(kui_ui::div(ui).w(cell).h(cell).flex_none());
                continue;
            }
            let ds = civil_serial(d);
            let allowed = kui::date_cmp(d, max_date) <= 0;
            let is_end = ds == s_lo || ds == s_hi;
            let is_today = kui::date_eq(d, today);
            let cid = kui_ui::eid_index(kui_ui::eid_child(base, if pane_idx == 0 { "p0" } else { "p1" }), idx);

            var d_txt = kui_ui::text_el(ui, str(d.day)).text_size(13.0).text_color(if is_end { p.inverse } else { p.ink });
            if is_end || is_today { d_txt = d_txt.font_medium(); }

            var cell_el = kui_ui::div(ui)
                .id_u64(cid)
                .role(kgpui::Role.GridCell).aria_label(format_span(d, d, zh))
                .selected(is_end)
                .relative()
                .w(cell)
                .h(cell)
                .flex_none()
                .rounded(r)
                .bg(if is_end { p.bright } else { kgpui::transparent_black() })
                .flex_row().items_center().justify_center()
                .child(d_txt);

            if !is_end && ds == cursor && ui.is_focus_visible(kui_ui::eid_child(base, "grid")) {
                cell_el = cell_el.border_1().border_color(p.faint);
            }
            if !allowed { cell_el = cell_el.opacity(0.36); }
            else if !is_end { cell_el = cell_el.hover_bg(p.hover).cursor_pointer(); }
            else { cell_el = cell_el.cursor_pointer(); }

            if is_today {
                cell_el = cell_el.child(
                    kui_ui::div(ui).absolute().bottom(3.0).size(4.0).rounded_full()
                        .bg(if is_end { p.inverse } else { p.ink })
                );
            }
            row_el = row_el.child(cell_el);
        }
        grid = grid.child(row_el);
    }

    kui_ui::div(ui)
        .w(cell * 7.0)
        .flex_none()
        .flex_col()
        .child(head)
        .child(wrow)
        .child(grid)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let today = civil_from_serial(time_ns() / 86400000000000);
    let base = kui_ui::eid_hash("kui-date-range-picker");
    let st_val_id = kui_ui::eid_child(base, "val");
    let st_draft_id = kui_ui::eid_child(base, "draft");
    let trig_id = kui_ui::eid_child(base, "trigger");
    let prev_id = kui_ui::eid_child(base, "prev");
    let next_id = kui_ui::eid_child(base, "next");
    let cancel_id = kui_ui::eid_child(base, "cancel");
    let apply_id = kui_ui::eid_child(base, "apply");

    let compact = ui.viewport_w < 728.0;

    // Load committed value (start/end) & open flag, plus draft (start/end), anchor & view month
    var val_s: i64 = civil_serial(add_days(today, -6));
    var val_e: i64 = civil_serial(today);
    var open = false;
    var view_ym: i32 = if compact { today.year * 12 + today.month } else { today.year * 12 + today.month - 1 };

    var draft_s: i64 = val_s;
    var draft_e: i64 = val_e;
    var has_anchor = false;
    var anchor_s: i64 = val_s;

    {
        let st .= ui.state_of(st_val_id);
        if !st.initialized {
            st.initialized = true;
            st.int_val = val_s;
            st.float_val = val_e - val_s;
            st.bool_val = false;
            st.float_val2 = view_ym;
        }
        val_s = st.int_val;
        val_e = val_s + (round(st.float_val) as i64);
        open = st.bool_val;
        view_ym = round(st.float_val2) as i32;
    }
    {
        let st .= ui.state_of(st_draft_id);
        if !st.initialized {
            st.initialized = true;
            st.int_val = val_s;
            st.float_val = val_e - val_s;
            st.bool_val = false;
            st.float_val2 = 0.0;
        }
        draft_s = st.int_val;
        draft_e = draft_s + (round(st.float_val) as i64);
        has_anchor = st.bool_val;
        anchor_s = draft_s + (round(st.float_val2) as i64);
    }

    let first_of_mo = kui::CivilDate { year: today.year, month: today.month, day: 1 };
    let prev_mo_start = add_months(first_of_mo, -1);
    let q_mo: i32 = ((today.month - 1) / 3) * 3 + 1;
    let presets: PresetDef[8] = [
        PresetDef { label: kui::tr(ui, "Today", "今天"), start: today, end: today },
        PresetDef { label: kui::tr(ui, "Yesterday", "昨天"), start: add_days(today, -1), end: add_days(today, -1) },
        PresetDef { label: kui::tr(ui, "Last 7 days", "近 7 天"), start: add_days(today, -6), end: today },
        PresetDef { label: kui::tr(ui, "Last 30 days", "近 30 天"), start: add_days(today, -29), end: today },
        PresetDef { label: kui::tr(ui, "This month", "本月"), start: first_of_mo, end: today },
        PresetDef { label: kui::tr(ui, "Last month", "上月"), start: prev_mo_start, end: add_days(first_of_mo, -1) },
        PresetDef { label: kui::tr(ui, "This quarter", "本季度"), start: kui::CivilDate { year: today.year, month: q_mo, day: 1 }, end: today },
        PresetDef { label: kui::tr(ui, "Year to date", "本年"), start: kui::CivilDate { year: today.year, month: 1, day: 1 }, end: today },
    ];

    let grid_id = kui_ui::eid_child(base, "grid");
    let was_open = open;
    var cursor = if open { ui.state_of(grid_id).int_val } else { val_e };
    if open && ui.mouse_down_left && !ui.bounds_of(base).contains(ui.mouse_pos) {
        open = false;
        has_anchor = false;
    }
    if ui.was_clicked(trig_id) || (!open && ui.is_focused(trig_id) && ui.key_pressed_named("Down")) {
        open = !open;
        if open {
            // DateControl::show positions the committed end in the last visible pane.
            cursor = val_e;
            let end = civil_from_serial(cursor);
            view_ym = end.year * 12 + end.month - (if compact { 0 } else { 1 });
            ui.set_focus(grid_id, ui.focus_visible || ui.key_pressed_named("Down"));
            draft_s = val_s;
            draft_e = val_e;
            has_anchor = false;
        }
    }
    if open && ui.key_pressed_named("Escape") {
        open = false;
        has_anchor = false;
    }

    let vy = (view_ym - 1) / 12;
    let vm = view_ym - vy * 12;
    let left_month = kui::CivilDate { year: vy, month: max(1, min(12, vm)), day: 1 };
    let right_month = add_months(left_month, 1);

    let outer_ym = if compact { view_ym } else { view_ym + 1 };
    let max_ym = today.year * 12 + today.month;
    let next_disabled = outer_ym >= max_ym;

    if open {
        if ui.was_clicked(prev_id) { view_ym -= 1; }
        if !next_disabled && ui.was_clicked(next_id) { view_ym += 1; }

        var pick = false;
        if ui.was_clicked(prev_id) || (!next_disabled && ui.was_clicked(next_id)) {
            cursor = civil_serial(add_months(left_month, if ui.was_clicked(prev_id) { -1 } else { 1 }));
        }
        if was_open && ui.is_focused(grid_id) {
            let next, moved = kui::date_cursor_key(ui, civil_from_serial(cursor));
            if moved {
                cursor = min(civil_serial(today), civil_serial(next));
                let d = civil_from_serial(cursor);
                let ym = d.year * 12 + d.month;
                if compact || ym < view_ym { view_ym = ym; }
                else if ym > view_ym + 1 { view_ym = ym - 1; }
                ui.set_focus(grid_id, true);
            }
            pick = kui::date_activate(ui);
        }
        if has_anchor {
            draft_s = min(anchor_s, cursor);
            draft_e = max(anchor_s, cursor);
        }

        // Preset clicks
        for pi in 0..8 {
            let pid = kui_ui::eid_index(kui_ui::eid_child(base, "preset"), pi);
            if ui.was_clicked(pid) {
                draft_s = civil_serial(presets[pi].start);
                draft_e = civil_serial(presets[pi].end);
                has_anchor = false;
                cursor = draft_e;
                let end_d = presets[pi].end;
                view_ym = if compact { end_d.year * 12 + end_d.month } else { end_d.year * 12 + end_d.month - 1 };
            }
        }

        // Day cell clicks in pane 0 (and pane 1 when wide)
        let panes_n: i64 = if compact { 1 } else { 2 };
        for pane_i in 0..panes_n {
            let mo = if pane_i == 0 { left_month } else { right_month };
            let f1 = kui::CivilDate { year: mo.year, month: mo.month, day: 1 };
            let g0 = add_days(f1, -kui::weekday_sun0(f1));
            for idx in 0..42 {
                let d = add_days(g0, idx as i32);
                if d.month != mo.month { continue; }
                if kui::date_cmp(d, today) > 0 { continue; }
                let cid = kui_ui::eid_index(kui_ui::eid_child(base, if pane_i == 0 { "p0" } else { "p1" }), idx);
                if ui.was_clicked(cid) {
                    cursor = civil_serial(d);
                    ui.set_focus(grid_id, false);
                    pick = true;
                }
            }
        }
        if pick {
            if !has_anchor { anchor_s = cursor; }
            draft_s = min(anchor_s, cursor);
            draft_e = max(anchor_s, cursor);
            has_anchor = !has_anchor;
        }

        if ui.was_clicked(cancel_id) {
            draft_s = val_s;
            draft_e = val_e;
            has_anchor = false;
            open = false;
        }
        if ui.was_clicked(apply_id) {
            val_s = draft_s;
            val_e = draft_e;
            has_anchor = false;
            open = false;
        }
    }

    // Recompute displayed months after potential preset/nav click
    let vy2 = (view_ym - 1) / 12;
    let vm2 = view_ym - vy2 * 12;
    let disp_left = kui::CivilDate { year: vy2, month: max(1, min(12, vm2)), day: 1 };
    let disp_right = add_months(disp_left, 1);
    let next_dis2 = (if compact { view_ym } else { view_ym + 1 }) >= max_ym;

    if was_open && !open && !ui.mouse_down_left { ui.set_focus(trig_id, kui::date_activate(ui) || ui.key_pressed_named("Escape")); }
    ui.state_of(grid_id).int_val = cursor;
    // Persist state
    {
        let st .= ui.state_of(st_val_id);
        st.int_val = val_s;
        st.float_val = val_e - val_s;
        st.bool_val = open;
        st.float_val2 = view_ym;
    }
    {
        let st .= ui.state_of(st_draft_id);
        st.int_val = draft_s;
        st.float_val = draft_e - draft_s;
        st.bool_val = has_anchor;
        st.float_val2 = anchor_s - draft_s;
    }

    let val_a = civil_from_serial(val_s);
    let val_b = civil_from_serial(val_e);
    let draft_a = civil_from_serial(draft_s);
    let draft_b = civil_from_serial(draft_e);

    let title = format_span(val_a, val_b, zh);
    let closed_w = min(max(1.0, ui.viewport_w - 16.0), max(220.0, ceil(kui::label_advance(title, 14.0)) + 82.0));
    let trigger = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(title)
        .expanded(open)
        .tab_index(0)
        .w(closed_w).h(44.0)
        .px_pad(12.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(if open { p.focus } else { p.line })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(9.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 16.0, p.faint))
        .child(kui_ui::text_el(ui, title).flex_1().min_w_0().truncate().text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui::glyph_icon(ui, if open { kui::Glyph.Up } else { kui::Glyph.Down }, 14.0, p.faint));

    var root = kui_ui::div(ui)
        .id_u64(base)
        .flex_col()
        .items_center()
        .gap(8.0);
    if !open { root = root.child(trigger); }

    if open {
        let pop_w: f32 = if compact { min(352.0, ui.viewport_w - 16.0) } else { 712.0 };
        var preset_box = if compact {
            kui_ui::div(ui).id_u64(kui_ui::eid_child(base, "presets")).w_full().h(32.0)
                .flex_none().flex_row().overflow_x_scroll().gap(4.0)
        } else {
            kui_ui::div(ui).w(128.0).flex_none().flex_col().gap(2.0)
        };
        for pi in 0..8 {
            let pid = kui_ui::eid_index(kui_ui::eid_child(base, "preset"), pi);
            let is_match = civil_serial(presets[pi].start) == draft_s && civil_serial(presets[pi].end) == draft_e;
            var pb = kui_ui::div(ui)
                .id_u64(pid)
                .role(kgpui::Role.Button)
                .aria_label(presets[pi].label)
                .tab_index(0)
                .h(32.0).flex_none()
                .px_pad(9.0)
                .rounded(r)
                .bg(if is_match { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, presets[pi].label).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());
            if !compact { pb = pb.w_full(); }
            preset_box = preset_box.child(pb);
        }

        let grid_w: f32 = if compact { min(294.0, pop_w - 24.0) } else { 252.0 };
        var months_row = kui_ui::div(ui).id_u64(grid_id).role(kgpui::Role.Grid).tab_index(0)
            .flex_row()
            .items_start()
            .gap(24.0).justify_center()
            .child(render_month_pane(ui, base, disp_left, 0, compact, today, today, cursor, draft_a, draft_b, prev_id, next_id, false, next_dis2, grid_w));
        if !compact {
            months_row = months_row.child(render_month_pane(ui, base, disp_right, 1, false, today, today, cursor, draft_a, draft_b, prev_id, next_id, false, next_dis2, grid_w));
        }

        var mid = if compact {
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
        } else {
            kui_ui::div(ui).flex_row().items_start().gap(8.0)
        };
        mid = mid.child(preset_box).child(months_row);

        let n_days = draft_e - draft_s + 1;
        let range_text = format_span(draft_a, draft_b, zh);
        let cancel = kui::tr(ui, "Cancel", "取消");
        let apply = kui::tr(ui, "Apply", "应用");
        let action_w = ceil(kui::label_advance(cancel, 14.0)) + ceil(kui::label_advance(apply, 14.0)) + 44.0;
        let inset: f32 = if compact { 8.0 } else { 10.0 };
        let stack = ceil(kui::label_advance(range_text, 14.0)) + 8.0 + action_w > pop_w - 2.0 * inset - 2.0;
        var summary = kui_ui::div(ui).min_w_0().flex_col()
            .child(kui_ui::text_el(ui, range_text).text_size(14.0).line_height(20.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(kui_ui::text_el(ui, str(n_days, " ", kui::tr(ui, "days", "天"))).text_size(12.0).line_height(17.0).text_color(p.faint));
        if !stack { summary = summary.flex_1(); }

        let actions = kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(cancel_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Cancel", "取消"))
                    .tab_index(0)
                    .h(32.0).px_pad(9.0).rounded(r)
                    .hover_bg(p.hover).cursor_pointer().flex_none().flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, cancel).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(apply_id)
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Apply", "应用"))
                    .tab_index(0)
                    .h(32.0).px_pad(9.0).rounded(r).bg(p.bright)
                    .cursor_pointer().flex_none().flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, apply).text_size(14.0).font_medium().text_color(p.inverse).whitespace_nowrap())
            );

        var footer = kui_ui::div(ui).w_full();
        if stack { footer = footer.flex_col().gap(6.0); }
        else { footer = footer.flex_row().items_center().justify_between().gap(8.0); }
        let panel = kui_ui::div(ui).w(pop_w).p(inset).rounded(r).bg(p.panel)
            .border_1().border_color(p.line).shadow_lg().flex_col().gap(8.0)
            .child(mid).child(footer.child(summary).child(actions));

        root = root.child(panel);
    }

    root
}
