// DateReel — Select a civil date and time on momentum-driven cylindrical reels with quick picks and schedule confirmation.
// Source-to-source pure-K port of KUI `registry/src/components/date_reel.rs` & `extra_story/date_reel.rs`.

namespace kui_date_reel;

import std;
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

enum DateReelMode {
    DateTime,
    Date,
    Time,
}

enum MinuteStep {
    One,
    Five,
    Ten,
    Fifteen,
    Thirty,
}

enum HourCycle {
    Twelve,
    TwentyFour,
}

fn civil_serial(d: kui::CivilDate) -> i64 {
    let m: i64 = d.month;
    let y: i64 = d.year - (if m <= 2 { 1 } else { 0 });
    let era: i64 = if y >= 0 { y / 400 } else { (y - 399) / 400 };
    let yo: i64 = y - era * 400;
    let mp: i64 = if m > 2 { m - 3 } else { m + 9 };
    let doy: i64 = (153 * mp + 2) / 5 + d.day - 1;
    let doe: i64 = yo * 365 + yo / 4 - yo / 100 + doy;
    era * 146097 + doe - 719468
}

fn civil_from_serial(s: i64) -> kui::CivilDate {
    let z = s + 719468;
    let era: i64 = if z >= 0 { z / 146097 } else { (z - 146096) / 146097 };
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + (if m <= 2 { 1 } else { 0 });
    kui::CivilDate { year: y as i32, month: m as i32, day: day as i32 }
}

fn add_days(d: kui::CivilDate, n: i32) -> kui::CivilDate {
    civil_from_serial(civil_serial(d) + n)
}

fn format_day_lane(today: kui::CivilDate, offset_days: i32, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if offset_days == 0 {
        out.append(if zh { "今天" } else { "Today" });
        return out;
    }
    let d = add_days(today, offset_days);
    let wd = kui::weekday_sun0(d);
    if zh {
        let sw: const u8[:][7] = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"];
        format(out, sw[wd], " ", d.month, "月", d.day, "日");
    } else {
        let sw: const u8[:][7] = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        let mo: const u8[:][12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        format(out, sw[wd], ", ", mo[max(0, min(11, d.month - 1))], " ", d.day);
    }
    out
}

fn format_full_date(d: kui::CivilDate, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    let wd = kui::weekday_sun0(d);
    if zh {
        let wz: const u8[:][7] = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"];
        format(out, d.year, "年", d.month, "月", d.day, "日 ", wz[wd]);
    } else {
        let we: const u8[:][7] = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
        format(out, we[wd], ", ", kui::month_name(d.month, false), " ", d.day, ", ", d.year);
    }
    out
}

fn format_summary(today: kui::CivilDate, day_off: i32, hour12_idx: i32, min5_idx: i32, period_idx: i32, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    let d = add_days(today, day_off);
    let wd = kui::weekday_sun0(d);
    if zh {
        if day_off == -1 { out.append("昨天"); }
        else if day_off == 0 { out.append("今天"); }
        else if day_off == 1 { out.append("明天"); }
        else if day_off >= 2 && day_off <= 6 {
            let wz: const u8[:][7] = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"];
            out.append(wz[wd]);
        } else if day_off >= 7 && day_off <= 30 {
            format(out, day_off, " 天后");
        } else {
            format(out, d.year, "年", d.month, "月", d.day, "日");
        }
        out.append(" ");
        let h = if hour12_idx == 0 { 12 } else { hour12_idx };
        let m = min5_idx * 5;
        out.append(if period_idx == 0 { "上午" } else { "下午" });
        format(out, h, ":");
        if m < 10 { out.push('0'); }
        format(out, m);
    } else {
        if day_off == -1 { out.append("Yesterday"); }
        else if day_off == 0 { out.append("Today"); }
        else if day_off == 1 { out.append("Tomorrow"); }
        else if day_off >= 2 && day_off <= 6 {
            let we: const u8[:][7] = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
            out.append(we[wd]);
        } else if day_off >= 7 && day_off <= 30 {
            format(out, "In ", day_off, " days");
        } else {
            let mo: const u8[:][12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
            format(out, mo[max(0, min(11, d.month - 1))], " ", d.day, ", ", d.year);
        }
        out.append(" at ");
        let h = if hour12_idx == 0 { 12 } else { hour12_idx };
        let m = min5_idx * 5;
        format(out, h, ":");
        if m < 10 { out.push('0'); }
        format(out, m, if period_idx == 0 { " AM" } else { " PM" });
    }
    out
}

fn lane_entry_text(lane: i64, idx: i32, today: kui::CivilDate, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if lane == 0 {
        return format_day_lane(today, idx, zh);
    }
    if lane == 1 {
        let h = if idx == 0 { 12 } else { idx };
        format(out, h);
        return out;
    }
    if lane == 2 {
        let m = idx * 5;
        if m < 10 { out.push('0'); }
        format(out, m);
        return out;
    }
    if zh {
        out.append(if idx == 0 { "上午" } else { "下午" });
    } else {
        out.append(if idx == 0 { "AM" } else { "PM" });
    }
    out
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let accent = kui::theme_global().tokens.colors.accent;

    let today = kui::CivilDate { year: 2026, month: 10, day: 14 }; // Wednesday
    let next_monday: i32 = 5; // Wed Oct 14 + 5 = Mon Oct 19

    let base = kui_ui::eid_hash("kui-date-reel");
    let st_vals = kui_ui::eid_child(base, "vals");
    let st_conf = kui_ui::eid_child(base, "conf");
    let confirm_id = kui_ui::eid_child(base, "confirm");

    // 4 lanes: Day (0..60, non-wrap), Hour (0..11, wrap), Minute/5 (0..11, wrap), Period (0..1, non-wrap)
    // Default upstream value: Tomorrow at 9:00 AM -> day=1, hour=9, min5=0, period=0
    var vals: i32[4] = [1, 9, 0, 0];
    let maxs: i32[4] = [60, 11, 11, 1];
    let wraps: bool[4] = [false, true, true, false];

    {
        let st .= ui.state_of(st_vals);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 1;
            st.float_val = 9.0;
            st.float_val2 = 0.0;
            st.scroll_x = 0.0;
        }
        vals[0] = max(0, min(60, st.int_val as i32));
        vals[1] = max(0, min(11, round(st.float_val) as i32));
        vals[2] = max(0, min(11, round(st.float_val2) as i32));
        vals[3] = max(0, min(1, round(st.scroll_x) as i32));
    }

    // Confirm state: 0=Idle, 1=Pending, 2=Success
    var conf_state: i64 = 0;
    var need_anim = false;
    {
        let cs .= ui.state_of(st_conf);
        if !cs.initialized {
            cs.initialized = true;
            cs.int_val = 0;
        }
        conf_state = cs.int_val;
        if conf_state == 1 {
            let elapsed = cs.clock.age(rm);
            if elapsed >= 0.74 {
                conf_state = 2;
                cs.int_val = 2;
            } else {
                need_anim = true;
            }
        }
    }

    var changed = false;

    // Quick picks: This evening (Today 6:00 PM), Tomorrow (9:00 AM), Monday (9:00 AM)
    let qp_labels: const u8[:][3] = [
        kui::tr(ui, "This evening", "今晚"),
        kui::tr(ui, "Tomorrow", "明天"),
        kui::tr(ui, "Monday", "周一"),
    ];
    let qp_days: i32[3] = [0, 1, next_monday];
    let qp_hrs: i32[3] = [6, 9, 9];
    let qp_pers: i32[3] = [1, 0, 0];

    for qi in 0..3 {
        let qid = kui_ui::eid_index(kui_ui::eid_child(base, "qp"), qi);
        if ui.was_clicked(qid) {
            vals[0] = qp_days[qi];
            vals[1] = qp_hrs[qi];
            vals[2] = 0;
            vals[3] = qp_pers[qi];
            changed = true;
        }
    }

    // Per-lane wheel, click-on-row, and keyboard spin interaction
    for li in 0..4 {
        let lane_id = kui_ui::eid_index(kui_ui::eid_child(base, "lane"), li);
        var next_v = vals[li];
        var hit = false;

        if ui.is_hovered(lane_id) {
            let wy = ui.wheel_delta_y();
            if wy > 0.1 { next_v += 1; hit = true; }
            else if wy < -0.1 { next_v -= 1; hit = true; }
        }
        if ui.is_focused(lane_id) {
            if ui.key_pressed_named("Up") { next_v -= 1; hit = true; }
            else if ui.key_pressed_named("Down") { next_v += 1; hit = true; }
            else if ui.key_pressed_named("Home") { next_v = 0; hit = true; }
            else if ui.key_pressed_named("End") { next_v = maxs[li]; hit = true; }
        }
        // Clicking any of the 5 visible rows (-2..+2) jumps directly to that offset
        for ri in 0..5 {
            let offset: i32 = (ri as i32) - 2;
            let row_btn = kui_ui::eid_index(kui_ui::eid_index(kui_ui::eid_child(base, "lrow"), li), ri);
            if offset != 0 && ui.was_clicked(row_btn) {
                next_v = vals[li] + offset;
                hit = true;
            }
        }
        if hit {
            if wraps[li] {
                let cnt = maxs[li] + 1;
                next_v = ((next_v % cnt) + cnt) % cnt;
            } else {
                next_v = max(0, min(maxs[li], next_v));
            }
            if next_v != vals[li] {
                vals[li] = next_v;
                changed = true;
            }
        }
    }

    if changed && conf_state != 0 {
        conf_state = 0;
        let cs .= ui.state_of(st_conf);
        cs.int_val = 0;
    }

    if ui.was_clicked(confirm_id) && conf_state == 0 {
        conf_state = 1;
        let cs .= ui.state_of(st_conf);
        cs.int_val = 1;
        cs.clock.restart(rm);
        need_anim = true;
    }

    // Spring-smoothed cylindrical spin positions per lane
    var disp_pos: f32[4] = [0.0; 4];
    for li in 0..4 {
        let sid = kui_ui::eid_index(kui_ui::eid_child(base, "spin"), li);
        let target: f32 = vals[li];
        let sp .= ui.state_of(sid);
        if !sp.initialized {
            sp.initialized = true;
            sp.primary_slide = kui_ui::slide_snappy(target);
        }
        sp.primary_slide.duration(target, 0.28, rm);
        let pv, pa = sp.primary_slide.value(rm);
        disp_pos[li] = pv;
        if pa { need_anim = true; }
    }

    // Persist values
    {
        let st .= ui.state_of(st_vals);
        st.int_val = vals[0];
        st.float_val = vals[1];
        st.float_val2 = vals[2];
        st.scroll_x = vals[3];
    }

    if need_anim { ui.request_animation_frame(); }

    let card_w: f32 = min(520.0, max(320.0, ui.viewport_w - 32.0));
    let compact = card_w < 420.0;
    let row_h: f32 = if compact { 32.0 } else { 36.0 };
    let reel_h: f32 = row_h * 5.2;

    let lane_widths: f32[4] = if compact {
        [if zh { 132.0 } else { 118.0 }, 40.0, 40.0, 48.0]
    } else {
        [161.0, 52.0, 52.0, 59.0]
    };
    let lane_labels: const u8[:][4] = [
        kui::tr(ui, "Day", "日期"),
        kui::tr(ui, "Hour", "小时"),
        kui::tr(ui, "Minute", "分钟"),
        kui::tr(ui, "AM or PM", "上午或下午"),
    ];

    let lens_fill = p.panel.blend(p.ink.opacity(0.045));
    var reels = kui_ui::div(ui)
        .relative()
        .w_full()
        .h(reel_h)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .right(0.0)
                .top((reel_h - row_h) * 0.5)
                .h(row_h)
                .rounded(r)
                .bg(lens_fill)
                .border_1()
                .border_color(p.line)
        );

    for li in 0..4 {
        let lane_id = kui_ui::eid_index(kui_ui::eid_child(base, "lane"), li);
        let focused = ui.is_focused(lane_id);
        let active_col = if focused { accent } else { p.ink };
        let lw = lane_widths[li];
        let pos = disp_pos[li];
        let center_idx = round(pos) as i32;

        var col_el = kui_ui::div(ui)
            .id_u64(lane_id)
            .role(kgpui::Role.Slider)
            .aria_label(lane_labels[li])
            .tab_index(0)
            .relative()
            .w(lw)
            .h(reel_h)
            .flex_none()
            .rounded(r)
            .overflow_hidden()
            .cursor_pointer()
            .focus_ring(p.focus);

        // Render 5 cylindrical perspective rows (-2 .. +2)
        for ri in 0..5 {
            let off: i32 = (ri as i32) - 2;
            let raw = center_idx + off;
            if !wraps[li] && (raw < 0 || raw > maxs[li]) { continue; }
            let cnt = maxs[li] + 1;
            let idx_m = if wraps[li] { ((raw % cnt) + cnt) % cnt } else { raw };
            let delta = raw - pos;
            let angle = delta * 0.388;
            let cyl_y = reel_h * 0.5 + sin(angle) * (row_h * 2.55) - row_h * 0.5;
            let vis = kui_ui::clamp01(cos(angle));
            let is_center = abs(delta) < 0.45;
            let op: f32 = if is_center { 1.0 } else { 0.62 * vis * vis };
            let fsz: f32 = if is_center { if compact { 16.0 } else { 18.0 } } else { if compact { 13.5 } else { 15.0 } };

            let txt_str = lane_entry_text(li, idx_m, today, zh);
            let row_btn = kui_ui::eid_index(kui_ui::eid_index(kui_ui::eid_child(base, "lrow"), li), ri);

            var t_el = kui_ui::text_el(ui, txt_str)
                .text_size(fsz)
                .text_color(if is_center { active_col } else { p.ink.opacity(op) })
                .whitespace_nowrap();
            if is_center { t_el = t_el.font_medium(); }

            var cell = kui_ui::div(ui)
                .id_u64(row_btn)
                .absolute()
                .left(0.0)
                .top(cyl_y)
                .w(lw)
                .h(row_h)
                .px_pad(if li == 0 { 10.0 } else { 4.0 })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(t_el);
            if li == 0 { cell = cell.justify_end(); }
            col_el = col_el.child(cell);
        }

        reels = reels.child(col_el);
    }

    // Quick-pick chips + Schedule button footer
    var qp_row = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0);
    for qi in 0..3 {
        let qid = kui_ui::eid_index(kui_ui::eid_child(base, "qp"), qi);
        let is_match = vals[0] == qp_days[qi] && vals[1] == qp_hrs[qi] && vals[2] == 0 && vals[3] == qp_pers[qi];
        qp_row = qp_row.child(
            kui_ui::div(ui)
                .id_u64(qid)
                .role(kgpui::Role.Button)
                .aria_label(qp_labels[qi])
                .tab_index(0)
                .h(30.0)
                .px_pad(10.0)
                .flex_none()
                .rounded(r)
                .bg(if is_match { p.hover } else { p.panel })
                .border_1()
                .border_color(if is_match { p.faint } else { p.line })
                .hover_bg(p.hover)
                .cursor_pointer()
                .focus_ring(p.focus)
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, qp_labels[qi]).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    let btn_lbl = if conf_state == 1 {
        kui::tr(ui, "Scheduling", "正在安排")
    } else if conf_state == 2 {
        kui::tr(ui, "Scheduled", "已安排")
    } else {
        kui::tr(ui, "Schedule", "安排发送")
    };

    var conf_btn = kui_ui::div(ui)
        .id_u64(confirm_id)
        .role(kgpui::Role.Button)
        .aria_label(btn_lbl)
        .tab_index(0)
        .h(36.0)
        .px_pad(16.0)
        .flex_none()
        .rounded(r)
        .bg(if conf_state == 2 { p.success } else { p.bright })
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(6.0);
    if conf_state == 1 {
        conf_btn = conf_btn.child(kui::glyph_spinner(ui, 14.0, (kui_ui::now_secs() as f32) * 1.6, p.inverse));
    } else if conf_state == 2 {
        conf_btn = conf_btn.child(kui::glyph_icon(ui, kui::Glyph.Check, 14.0, kgpui::white()));
    }
    conf_btn = conf_btn.child(
        kui_ui::text_el(ui, btn_lbl)
            .text_size(13.5)
            .font_medium()
            .text_color(if conf_state == 2 { kgpui::white() } else { p.inverse })
            .whitespace_nowrap()
    );

    let footer = kui_ui::div(ui)
        .w_full()
        .pt(10.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(qp_row)
        .child(conf_btn);

    let chosen_d = add_days(today, vals[0]);
    let summary_txt = format_summary(today, vals[0], vals[1], vals[2], vals[3], zh);
    let full_txt = format_full_date(chosen_d, zh);

    kui_ui::div(ui)
        .id_u64(base)
        .w(card_w)
        .max_w(520.0)
        .p(20.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .px_pad(4.0)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Send later", "稍后发送")).text_size(14.0).text_color(p.secondary))
                .child(kui_ui::text_el(ui, summary_txt).text_size(22.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, full_txt).text_size(14.0).text_color(p.secondary))
        )
        .child(reels)
        .child(footer)
}
