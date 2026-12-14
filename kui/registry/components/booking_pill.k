// BookingPill — Reserve a table through one expanding, keyboard-accessible morphing pill control.
// Source-to-source pure-K port of KUI `registry/src/components/booking_pill.rs` & `extra_story/booking_pill.rs`.

namespace kui_booking_pill;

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
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.pro_icons;
import primitives.form_dates;

let STEP_SECONDS: f32 = 0.42;
let CELL: f32 = 52.0;

enum BookingStep {
    Start,
    Party,
    Date,
    Time,
    Review,
    Booked,
}

enum BookingHourCycle {
    Twelve,
    TwentyFour,
}

struct Booking {
    date: kui::CivilDate,
    minute_of_day: i32,
    party_size: i32,
}

fn step_to_i64(s: BookingStep) -> i64 {
    match s {
        Start => 0,
        Party => 1,
        Date => 2,
        Time => 3,
        Review => 4,
        Booked => 5,
    }
}

fn step_from_i64(v: i64) -> BookingStep {
    if v == 1 { return BookingStep.Party; }
    if v == 2 { return BookingStep.Date; }
    if v == 3 { return BookingStep.Time; }
    if v == 4 { return BookingStep.Review; }
    if v == 5 { return BookingStep.Booked; }
    BookingStep.Start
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

// Exact upstream Olea availability predicate from extra_story/booking_pill.rs:
// closed Mondays (weekday_sun0 == 1), busy 20:00..=21:00 (1200..=1260), large parties (>6) only <= 20:00.
fn slot_available(d: kui::CivilDate, minute: i32, party: i32) -> bool {
    let wd = kui::weekday_sun0(d);
    if wd == 1 { return false; }
    if minute >= 1200 && minute <= 1260 { return false; }
    if party > 6 && minute > 1200 { return false; }
    true
}

fn day_has_free(d: kui::CivilDate, party: i32) -> bool {
    for ti in 0..12 {
        let mins = 1020 + (ti as i32) * 30; // 17:00 .. 22:30
        if slot_available(d, mins, party) { return true; }
    }
    false
}

fn count_free_slots(d: kui::CivilDate, party: i32) -> i64 {
    var n: i64 = 0;
    for ti in 0..12 {
        let mins = 1020 + (ti as i32) * 30;
        if slot_available(d, mins, party) { n += 1; }
    }
    n
}

fn format_time(mins: i32, cycle: BookingHourCycle) -> u8[>..] {
    var out: u8[>..] = [];
    let h = mins / 60;
    let m = mins % 60;
    if cycle == BookingHourCycle.TwentyFour {
        if h < 10 { out.push('0'); }
        format(out, h, ":");
        if m < 10 { out.push('0'); }
        format(out, m);
    } else {
        let h12 = if (h % 12) == 0 { 12 } else { h % 12 };
        format(out, h12, ":");
        if m < 10 { out.push('0'); }
        format(out, m, if h < 12 { " AM" } else { " PM" });
    }
    out
}

fn format_full_date(d: kui::CivilDate, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    let wd = kui::weekday_sun0(d);
    if zh {
        let wzh: const u8[:][7] = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"];
        format(out, d.month, "月", d.day, "日 ", wzh[wd]);
    } else {
        let wen: const u8[:][7] = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        let men: const u8[:][12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        format(out, wen[wd], ", ", men[max(0, min(11, d.month - 1))], " ", d.day);
    }
    out
}

fn format_short_date(d: kui::CivilDate, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if zh {
        format(out, d.month, "月", d.day, "日");
    } else {
        let men: const u8[:][12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        format(out, men[max(0, min(11, d.month - 1))], " ", d.day);
    }
    out
}

fn format_guests(party: i32, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if zh {
        format(out, party, " 位");
    } else if party == 1 {
        format(out, "1 guest");
    } else {
        format(out, party, " guests");
    }
    out
}

fn round_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon_g: kui::Glyph,
    side: f32,
    primary: bool,
    disabled_flag: bool,
) -> kui_ui::El {
    let p = kui::paint_get();
    var el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(if disabled_flag { -1 } else { 0 })
        .size(side)
        .flex_none()
        .rounded_full()
        .flex_row()
        .items_center()
        .justify_center()
        .focus_ring(p.focus)
        .bg(if primary { p.bright } else { p.stage })
        .child(kui::glyph_icon(ui, icon_g, 16.0, if primary { p.inverse } else { p.ink }));
    if disabled_flag {
        el = el.opacity(0.38);
    } else if !primary {
        el = el.hover_bg(p.hover).cursor_pointer();
    } else {
        el = el.cursor_pointer();
    }
    el
}

fn ticket_perforation(ui: kui_ui::Ui&, w: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let c = kui_ui::to_rgba(col);
    var x: f32 = 10.0;
    let limit = w - 10.0;
    while x < limit {
        let x1 = min(limit, x + 3.0);
        dl.emit_tri(x, 0.0, x1, 0.0, x1, 1.0, c);
        dl.emit_tri(x, 0.0, x1, 1.0, x, 1.0, c);
        x += 5.0;
    }
    kui_ui::canvas_el(ui, w, 1.0, dl.vertices)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;

    let start_date = kui::CivilDate { year: 2026, month: 9, day: 21 }; // Monday; Tue 22 is first open day
    let venue = "Olea";
    let venue_detail = kui::tr(ui, "432 Octavia Street, San Francisco", "旧金山奥克塔维亚街 432 号");
    let start_label = kui::tr(ui, "Book a table", "预订餐桌");

    let base = kui_ui::eid_hash("kui-booking-pill");
    let st_flow = kui_ui::eid_child(base, "flow");
    let st_morph = kui_ui::eid_child(base, "morph");
    let st_strip = kui_ui::eid_child(base, "strip_anim");

    let start_id = kui_ui::eid_child(base, "start");
    let back_id = kui_ui::eid_child(base, "back");
    let fewer_id = kui_ui::eid_child(base, "fewer");
    let more_id = kui_ui::eid_child(base, "more");
    let next_date_id = kui_ui::eid_child(base, "next_date");
    let next_time_id = kui_ui::eid_child(base, "next_time");
    let review_id = kui_ui::eid_child(base, "review");
    let confirm_id = kui_ui::eid_child(base, "confirm");
    let done_id = kui_ui::eid_child(base, "done");
    let strip_id = kui_ui::eid_child(base, "strip");

    // State: int_val = step (0..5), float_val = party (1..12), float_val2 = day_idx (0..20), scroll_x = time_idx (0..11)
    var step = BookingStep.Start;
    var party: i32 = 2;
    var day_idx: i32 = 1; // Sep 22 (Tue, first available day)
    var time_idx: i32 = 5; // 19:30 (preferred)

    {
        let st .= ui.state_of(st_flow);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0;
            st.float_val = 2.0;
            st.float_val2 = 1.0;
            st.scroll_x = 5.0;
        }
        step = step_from_i64(st.int_val);
        party = max(1, min(12, round(st.float_val) as i32));
        day_idx = max(0, min(20, round(st.float_val2) as i32));
        time_idx = max(0, min(11, round(st.scroll_x) as i32));
    }

    // Handle interactions per step
    if step == BookingStep.Start {
        if ui.was_clicked(start_id) { step = BookingStep.Party; }
    } else if step == BookingStep.Party {
        if ui.was_clicked(back_id) || ui.key_pressed_named("Escape") {
            step = BookingStep.Start;
        } else if ui.was_clicked(fewer_id) && party > 1 {
            party -= 1;
        } else if ui.was_clicked(more_id) && party < 12 {
            party += 1;
        } else if ui.was_clicked(next_date_id) {
            step = BookingStep.Date;
        }
    } else if step == BookingStep.Date {
        if ui.was_clicked(back_id) || ui.key_pressed_named("Escape") {
            step = BookingStep.Party;
        } else if ui.was_clicked(next_time_id) && day_has_free(add_days(start_date, day_idx), party) {
            // Ensure selected time is available on chosen day
            let cur_d = add_days(start_date, day_idx);
            if !slot_available(cur_d, 1020 + time_idx * 30, party) {
                for ti in 0..12 {
                    if slot_available(cur_d, 1020 + (ti as i32) * 30, party) {
                        time_idx = ti as i32;
                        break;
                    }
                }
            }
            step = BookingStep.Time;
        } else {
            // Day clicks & keyboard Left/Right
            if ui.key_pressed_named("Left") && day_idx > 0 { day_idx -= 1; }
            else if ui.key_pressed_named("Right") && day_idx < 20 { day_idx += 1; }
            for di in 0..21 {
                let did = kui_ui::eid_index(kui_ui::eid_child(base, "day"), di);
                if ui.was_clicked(did) {
                    day_idx = di as i32;
                }
            }
        }
    } else if step == BookingStep.Time {
        let cur_d = add_days(start_date, day_idx);
        if ui.was_clicked(back_id) || ui.key_pressed_named("Escape") {
            step = BookingStep.Date;
        } else if ui.was_clicked(review_id) && slot_available(cur_d, 1020 + time_idx * 30, party) {
            step = BookingStep.Review;
        } else {
            for ti in 0..12 {
                let tid = kui_ui::eid_index(kui_ui::eid_child(base, "time"), ti);
                if ui.was_clicked(tid) && slot_available(cur_d, 1020 + (ti as i32) * 30, party) {
                    time_idx = ti as i32;
                }
            }
        }
    } else if step == BookingStep.Review {
        if ui.was_clicked(back_id) || ui.key_pressed_named("Escape") {
            step = BookingStep.Time;
        } else if ui.was_clicked(confirm_id) {
            step = BookingStep.Booked;
        }
    } else if step == BookingStep.Booked {
        if ui.was_clicked(done_id) || ui.key_pressed_named("Escape") {
            step = BookingStep.Start;
            party = 2;
            day_idx = 1;
            time_idx = 5;
        }
    }

    // Persist flow state
    {
        let st .= ui.state_of(st_flow);
        st.int_val = step_to_i64(step);
        st.float_val = party;
        st.float_val2 = day_idx;
        st.scroll_x = time_idx;
    }

    // Target morph width & radius per upstream render()
    let max_host_w: f32 = min(444.0, max(300.0, ui.viewport_w - 32.0));
    let target_w: f32 = min(max_host_w, match step {
        Start => 178.0,
        Party => 300.0,
        Date => 420.0,
        Time => 360.0,
        Review => 340.0,
        Booked => 340.0,
    });
    let target_r: f32 = match step {
        Start => 26.0,
        Party => 30.0,
        _ => r,
    };

    var disp_w: f32 = target_w;
    var disp_r: f32 = target_r;
    var strip_pos: f32 = day_idx;
    var need_anim = false;
    {
        let ms .= ui.state_of(st_morph);
        if !ms.initialized {
            ms.initialized = true;
            ms.primary_slide = kui_ui::slide_new(target_w);
            ms.secondary_slide = kui_ui::slide_new(target_r);
        }
        ms.primary_slide.duration(target_w, STEP_SECONDS, rm);
        ms.secondary_slide.duration(target_r, STEP_SECONDS, rm);
        let wv, wa = ms.primary_slide.value(rm);
        let rv, ra = ms.secondary_slide.value(rm);
        disp_w = max(140.0, wv);
        disp_r = max(4.0, rv);
        if wa || ra { need_anim = true; }
    }
    {
        let ss .= ui.state_of(st_strip);
        if !ss.initialized {
            ss.initialized = true;
            ss.primary_slide = kui_ui::slide_new(day_idx);
        }
        ss.primary_slide.duration(day_idx, 0.36, rm);
        let sv, sa = ss.primary_slide.value(rm);
        strip_pos = sv;
        if sa { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    let chosen_date = add_days(start_date, day_idx);
    let chosen_time_str = format_time(1020 + time_idx * 30, BookingHourCycle.Twelve);

    // Build active step face
    var face = kui_ui::div(ui).w_full();
    if step == BookingStep.Start {
        face = kui_ui::div(ui)
            .id_u64(start_id)
            .role(kgpui::Role.Button)
            .aria_label(start_label)
            .tab_index(0)
            .w_full()
            .h(52.0)
            .px_pad(20.0)
            .rounded(26.0)
            .bg(p.bright)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .gap(8.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 16.0, p.inverse))
            .child(kui_ui::text_el(ui, start_label).text_size(15.0).font_medium().text_color(p.inverse).whitespace_nowrap());
    } else if step == BookingStep.Party {
        let word = if party == 1 { kui::tr(ui, "guest", "位") } else { kui::tr(ui, "guests", "位") };
        face = kui_ui::div(ui)
            .w_full()
            .h(60.0)
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(round_btn(ui, back_id, kui::tr(ui, "Back", "返回"), kui::Glyph.Close, 36.0, false, false))
            .child(round_btn(ui, fewer_id, kui::tr(ui, "Fewer guests", "减少人数"), kui::Glyph.Minus, 36.0, false, party <= 1))
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .gap(5.0)
                    .child(kui_ui::text_el(ui, str(party)).text_size(22.0).font_medium().font_mono().text_color(p.ink))
                    .child(kui_ui::text_el(ui, word).text_size(14.0).text_color(p.secondary).whitespace_nowrap())
            )
            .child(round_btn(ui, more_id, kui::tr(ui, "More guests", "增加人数"), kui::Glyph.Plus, 36.0, false, party >= 12))
            .child(round_btn(ui, next_date_id, kui::tr(ui, "Next, choose a date", "下一步，选择日期"), kui::Glyph.Arrow, 44.0, true, false));
    } else if step == BookingStep.Date {
        let avail = day_has_free(chosen_date, party);
        let strip_w = disp_w - 16.0;
        let center_x = strip_w * 0.5;
        let wdays_en: const u8[:][7] = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        let wdays_zh: const u8[:][7] = ["日", "一", "二", "三", "四", "五", "六"];
        let men: const u8[:][12] = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

        var strip = kui_ui::div(ui)
            .id_u64(strip_id)
            .relative()
            .w(strip_w)
            .h(60.0)
            .overflow_hidden()
            .rounded(r);

        for di in 0..21 {
            let x = center_x + (di - strip_pos) * CELL;
            if x < -CELL || x > strip_w + CELL { continue; }
            let d = add_days(start_date, di as i32);
            let alpha = kui_ui::clamp01(min(x, strip_w - x) / max(1.0, strip_w * 0.14));
            let closeness = kui_ui::clamp01(1.0 - abs(di - strip_pos));
            let active = closeness > 0.5;
            let enabled = day_has_free(d, party);
            let did = kui_ui::eid_index(kui_ui::eid_child(base, "day"), di);

            let top_lbl = if zh {
                if d.day == 1 { str(d.month, "月") } else { str(wdays_zh[kui::weekday_sun0(d)]) }
            } else if d.day == 1 {
                str(men[max(0, min(11, d.month - 1))])
            } else {
                str(wdays_en[kui::weekday_sun0(d)])
            };

            let day_col = if active { p.inverse } else if enabled { p.ink } else { p.faint };
            let sub_col = if active { p.inverse.opacity(0.82) } else { p.faint };

            strip = strip.child(
                kui_ui::div(ui)
                    .id_u64(did)
                    .role(kgpui::Role.Button)
                    .aria_label(format_full_date(d, zh))
                    .absolute()
                    .left(x - CELL * 0.5)
                    .top(4.0)
                    .w(CELL)
                    .h(52.0)
                    .rounded(r)
                    .bg(p.bright.opacity(closeness))
                    .opacity(if enabled { alpha } else { alpha * 0.48 })
                    .cursor_pointer()
                    .flex_col()
                    .items_center()
                    .justify_center()
                    .gap(1.0)
                    .child(kui_ui::text_el(ui, top_lbl).text_size(11.5).text_color(sub_col).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, str(d.day)).text_size(16.0).font_medium().text_color(day_col).whitespace_nowrap())
            );
        }

        face = kui_ui::div(ui)
            .w_full()
            .p(8.0)
            .flex_col()
            .gap(4.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .h(44.0)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(round_btn(ui, back_id, kui::tr(ui, "Back to party size", "返回人数"), kui::Glyph.Up, 36.0, false, false))
                    .child(
                        kui_ui::text_el(ui, format_full_date(chosen_date, zh))
                            .text_size(15.5)
                            .font_medium()
                            .text_color(p.ink)
                            .flex_1()
                            .min_w(0.0)
                            .text_center()
                            .truncate()
                    )
                    .child(round_btn(ui, next_time_id, kui::tr(ui, "Next, choose a time", "下一步，选择时段"), kui::Glyph.Arrow, 44.0, true, !avail))
            )
            .child(strip);
    } else if step == BookingStep.Time {
        let free_n = count_free_slots(chosen_date, party);
        let status = if zh {
            str(format_guests(party, true), " · ", free_n, " 个可订时段")
        } else {
            str(format_guests(party, false), " · ", free_n, " free")
        };

        var grid = kui_ui::div(ui).w_full().flex_col().gap(6.0);
        for row_i in 0..3 {
            var r_el = kui_ui::div(ui).w_full().flex_row().gap(6.0);
            for col_i in 0..4 {
                let ti = row_i * 4 + col_i;
                let mins = 1020 + (ti as i32) * 30;
                let free = slot_available(chosen_date, mins, party);
                let active = free && time_idx == (ti as i32);
                let tid = kui_ui::eid_index(kui_ui::eid_child(base, "time"), ti);
                let tlbl = format_time(mins, BookingHourCycle.Twelve);

                var btn = kui_ui::div(ui)
                    .id_u64(tid)
                    .role(kgpui::Role.Button)
                    .aria_label(tlbl)
                    .selected(active)
                    .flex_1()
                    .min_w(0.0)
                    .h(38.0)
                    .rounded(r)
                    .border_1()
                    .border_color(if active { p.bright } else { p.line })
                    .bg(if active { p.bright } else { p.panel })
                    .flex_row().items_center().justify_center()
                    .child(
                        kui_ui::text_el(ui, tlbl)
                            .text_size(12.5)
                            .font_medium()
                            .text_color(if active { p.inverse } else if free { p.ink } else { p.faint })
                            .whitespace_nowrap()
                    );
                if !free { btn = btn.opacity(0.42); }
                else if !active { btn = btn.hover_bg(p.hover).cursor_pointer(); }
                else { btn = btn.cursor_pointer(); }
                r_el = r_el.child(btn);
            }
            grid = grid.child(r_el);
        }

        let rev_lbl = kui::tr(ui, "Review booking", "查看预订");
        face = kui_ui::div(ui)
            .w_full()
            .p(10.0)
            .flex_col()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .h(44.0)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(round_btn(ui, back_id, kui::tr(ui, "Back to dates", "返回日期"), kui::Glyph.Up, 36.0, false, false))
                    .child(
                        kui_ui::div(ui)
                            .flex_1().min_w(0.0).flex_col().items_center()
                            .child(kui_ui::text_el(ui, format_full_date(chosen_date, zh)).text_size(15.0).font_medium().text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, status).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
                    )
                    .child(kui_ui::div(ui).w(36.0).flex_none())
            )
            .child(grid)
            .child(
                kui_ui::div(ui)
                    .id_u64(review_id)
                    .role(kgpui::Role.Button)
                    .aria_label(rev_lbl)
                    .tab_index(0)
                    .w_full()
                    .h(42.0)
                    .rounded(21.0)
                    .bg(p.bright)
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, rev_lbl).text_size(14.0).font_medium().text_color(p.inverse).whitespace_nowrap())
            );
    } else if step == BookingStep.Review {
        let conf_lbl = kui::tr(ui, "Confirm booking", "确认预订");
        face = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .p(20.0)
                    .flex_col()
                    .gap(14.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, venue).text_size(20.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, venue_detail).text_size(13.5).text_color(p.secondary))
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .gap(10.0)
                            .child(
                                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Date", "日期")).text_size(12.0).text_color(p.faint))
                                    .child(kui_ui::text_el(ui, format_short_date(chosen_date, zh)).text_size(15.0).font_medium().text_color(p.ink).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Time", "时间")).text_size(12.0).text_color(p.faint))
                                    .child(kui_ui::text_el(ui, chosen_time_str).text_size(15.0).font_medium().text_color(p.ink).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui).flex_none().flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Guests", "人数")).text_size(12.0).text_color(p.faint))
                                    .child(kui_ui::text_el(ui, str(party)).text_size(15.0).font_medium().font_mono().text_color(p.ink))
                            )
                    )
            )
            .child(ticket_perforation(ui, disp_w, p.faint.opacity(0.52)))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .p(14.0)
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(round_btn(ui, back_id, kui::tr(ui, "Change time", "更改时段"), kui::Glyph.Up, 40.0, false, false))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(confirm_id)
                            .role(kgpui::Role.Button)
                            .aria_label(conf_lbl)
                            .tab_index(0)
                            .flex_1()
                            .min_w(0.0)
                            .h(42.0)
                            .rounded(21.0)
                            .bg(p.bright)
                            .cursor_pointer()
                            .focus_ring(p.focus)
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, conf_lbl).text_size(14.0).font_medium().text_color(p.inverse).whitespace_nowrap())
                    )
            );
    } else {
        let sum = str(format_short_date(chosen_date, zh), " · ", chosen_time_str, " · ", format_guests(party, zh));
        let done_lbl = kui::tr(ui, "Done", "完成");
        face = kui_ui::div(ui)
            .w_full()
            .p(16.0)
            .flex_col()
            .gap(14.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(12.0)
                    .child(
                        kui_ui::div(ui)
                            .size(44.0)
                            .flex_none()
                            .rounded_full()
                            .bg(p.success.opacity(0.14))
                            .flex_row().items_center().justify_center()
                            .child(kui::glyph_icon(ui, kui::Glyph.Check, 20.0, p.success))
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_1().min_w(0.0).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Booked", "已预订")).text_size(16.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, venue).text_size(14.0).text_color(p.secondary))
                            .child(kui_ui::text_el(ui, sum).text_size(13.0).text_color(p.secondary).truncate())
                    )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(done_id)
                    .role(kgpui::Role.Button)
                    .aria_label(done_lbl)
                    .tab_index(0)
                    .w_full()
                    .h(42.0)
                    .rounded(21.0)
                    .bg(p.bright)
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, done_lbl).text_size(14.0).font_medium().text_color(p.inverse).whitespace_nowrap())
            );
    }

    let pill = kui_ui::div(ui)
        .id_u64(base)
        .w(disp_w)
        .rounded(disp_r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .overflow_hidden()
        .child(face);

    kui_ui::div(ui)
        .w_full()
        .max_w(444.0)
        .min_h(320.0)
        .pb(16.0)
        .flex_col()
        .items_center()
        .justify_end()
        .child(pill)
}
