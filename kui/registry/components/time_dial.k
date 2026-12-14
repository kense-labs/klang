// TimeDial — Choose one moment across time zones with a 24-hour rotary dial, working-hours band, and overlap search.
// Source-to-source pure-K port of KUI `registry/src/components/time_dial.rs` & `extra_story/time_dial.rs`.

namespace kui_time_dial;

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

let DAY: i64 = 1440;
let QUARTER: i64 = 15;
let INITIAL_UTC: i64 = 1260;

enum TimeDialCycle {
    Twelve,
    TwentyFour,
}

struct TimeDialCity {
    id: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
    code: const u8[:],
    offset_minutes: i64,
}

fn mod_day(m: i64) -> i64 {
    ((m % DAY) + DAY) % DAY
}

fn div_day(m: i64) -> i64 {
    if m >= 0 { m / DAY } else { (m - DAY + 1) / DAY }
}

fn is_working(m: i64) -> bool {
    let loc = mod_day(m);
    loc >= 540 && loc < 1080
}

fn is_daylight(m: i64) -> bool {
    let loc = mod_day(m);
    loc >= 360 && loc < 1080
}

fn marker_radius(city_idx: i64, home_idx: i64) -> f32 {
    if city_idx == home_idx { return 106.0; }
    let rank: i64 = city_idx - (if city_idx > home_idx { 1 } else { 0 });
    88.0 - 11.0 * rank
}

fn working_count(utc: i64, offsets: const i64[:]) -> i64 {
    var n: i64 = 0;
    for off in offsets {
        if is_working(utc + off) { n += 1; }
    }
    n
}

fn nearest_overlap(utc: i64, home_offset: i64, offsets: const i64[:]) -> i64 {
    let start = div_day(utc + home_offset) * DAY - home_offset;
    var best = utc;
    var best_cnt: i64 = -1;
    var best_dist: i64 = 999999;
    for tick in 0..96 {
        let m = start + tick * 15;
        let cnt = working_count(m, offsets);
        let dist = abs(m - utc);
        if cnt > best_cnt || (cnt == best_cnt && dist < best_dist) {
            best = m;
            best_cnt = cnt;
            best_dist = dist;
        }
    }
    best
}

fn format_clock(minute: i64, cycle: TimeDialCycle) -> u8[>..] {
    var out: u8[>..] = [];
    let loc = mod_day(minute);
    let h = loc / 60;
    let m = loc % 60;
    if cycle == TimeDialCycle.TwentyFour {
        if h < 10 { out.push('0'); }
        format(out, h, ":");
        if m < 10 { out.push('0'); }
        format(out, m);
    } else {
        let h12 = ((h + 11) % 12) + 1;
        format(out, h12, ":");
        if m < 10 { out.push('0'); }
        format(out, m, if h < 12 { " AM" } else { " PM" });
    }
    out
}

fn format_utc_offset(off: i64) -> u8[>..] {
    var out: u8[>..] = [];
    out.append("UTC");
    if off >= 0 { out.push('+'); } else { out.push('-'); }
    let mag = abs(off);
    let hrs = mag / 60;
    let mins = mag % 60;
    format(out, hrs);
    if mins != 0 {
        out.push(':');
        if mins < 10 { out.push('0'); }
        format(out, mins);
    }
    out
}

fn format_diff(delta: i64, zh: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if delta == 0 {
        out.append(if zh { "同时区" } else { "Same time" });
        return out;
    }
    let hrs = abs(delta) / 60;
    if delta > 0 {
        format(out, "+", hrs, if zh { " 小时" } else { "h" });
    } else {
        format(out, "-", hrs, if zh { " 小时" } else { "h" });
    }
    out
}

fn week_label(base_wd: i64, local_min: i64, zh: bool) -> const u8[:] {
    let shift = div_day(local_min);
    let wd = (((base_wd + shift) % 7) + 7) % 7;
    if zh {
        let wz: const u8[:][7] = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"];
        return wz[wd];
    }
    let we: const u8[:][7] = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
    we[wd]
}

// Convert minute-of-day (0=midnight top? Upstream: 0=bottom 12 AM, 720=top Noon!)
// Upstream cursor_minutes: angle = (minute / 1440) * TAU + PI/2 so 0=bottom(12 AM), 360=left(6 AM), 720=top(Noon), 1080=right(6 PM)
fn dial_pt(cx: f32, cy: f32, scale: f32, minute: f32, rad: f32) -> kgpui::Point {
    let ang = (minute / 1440.0) * TAU + (PI as f32) * 0.5;
    kgpui::Point { x: cx + cos(ang) * rad * scale, y: cy + sin(ang) * rad * scale }
}

fn build_dial_canvas(
    ui: kui_ui::Ui&,
    side: f32,
    local_precise: f32,
    hand_rad: f32,
    panel_col: kgpui::Hsla,
    line_col: kgpui::Hsla,
    track_col: kgpui::Hsla,
    success_col: kgpui::Hsla,
    secondary_col: kgpui::Hsla,
    ink_col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = side * 0.5;
    let cy = side * 0.5;
    let sc = side / 300.0;

    // Outer face disk & border (r=146)
    pb.reset();
    pb.add_circle(cx, cy, 146.0 * sc, 56);
    pb.fill_into(dl, panel_col);
    pb.stroke_into(dl, 1.1 * sc, line_col, true);

    // Working hours sector (9:00..18:00 -> 540..1080, inner r=60, outer r=145)
    let segs: i64 = 24;
    let a_start: f32 = (540.0 / 1440.0) * TAU + (PI as f32) * 0.5;
    let a_end: f32 = (1080.0 / 1440.0) * TAU + (PI as f32) * 0.5;
    pb.reset();
    for i in 0..segs + 1 {
        let a = a_start + (a_end - a_start) * ((i as f32) / segs);
        let pt = kgpui::Point { x: cx + cos(a) * 145.0 * sc, y: cy + sin(a) * 145.0 * sc };
        if i == 0 { pb.move_to(pt); } else { pb.line_to(pt); }
    }
    var rev = segs;
    while rev >= 0 {
        let a = a_start + (a_end - a_start) * ((rev as f32) / segs);
        pb.line_to(kgpui::Point { x: cx + cos(a) * 60.0 * sc, y: cy + sin(a) * 60.0 * sc });
        rev -= 1;
    }
    pb.close();
    pb.fill_into(dl, success_col.opacity(0.09));
    pb.stroke_into(dl, 0.85 * sc, success_col.opacity(0.24), true);

    // Primary home orbit ring (r=106)
    pb.reset();
    pb.add_circle(cx, cy, 106.0 * sc, 48);
    pb.stroke_into(dl, 1.0 * sc, line_col, true);

    // 3 dashed concentric rings for non-home cities (r = 88, 77, 66)
    for ri in 0..3 {
        let rr: f32 = 88.0 - 11.0 * ri;
        let dots: i64 = 48;
        pb.reset();
        for di in 0..dots {
            let m0: f32 = ((di as f32) / dots) * 1440.0;
            let m1: f32 = m0 + 7.5;
            pb.move_to(dial_pt(cx, cy, sc, m0, rr));
            pb.line_to(dial_pt(cx, cy, sc, m1, rr));
        }
        pb.stroke_into(dl, 0.9 * sc, track_col.opacity(0.75), false);
    }

    // Center hub circle (r=56)
    pb.reset();
    pb.add_circle(cx, cy, 56.0 * sc, 36);
    pb.fill_into(dl, panel_col);
    pb.stroke_into(dl, 0.75 * sc, line_col, true);

    // 24 hour ticks around rim
    for hr in 0..24 {
        let m: f32 = hr * 60.0;
        let major = (hr % 6) == 0;
        pb.reset();
        pb.move_to(dial_pt(cx, cy, sc, m, 141.0));
        pb.line_to(dial_pt(cx, cy, sc, m, if major { 133.0 } else { 137.0 }));
        pb.stroke_into(dl, if major { 1.15 * sc } else { 0.9 * sc }, if major { secondary_col } else { track_col.opacity(0.55) }, true);
    }

    // Active home radial hand from hub (56) to home orbit (hand_rad)
    pb.reset();
    pb.move_to(dial_pt(cx, cy, sc, local_precise, 56.0));
    pb.line_to(dial_pt(cx, cy, sc, local_precise, hand_rad));
    pb.stroke_into(dl, 1.45 * sc, ink_col, true);

    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let base_p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;

    // Exact upstream dark/light TimeDial palette overrides
    let panel_col = kui_ui::rgb(if dark { 0x1f1f1f } else { 0xffffff });
    let line_col = kui_ui::rgb(if dark { 0x2b2b2b } else { 0xe9e9e9 });
    let success_col = kui_ui::rgb(if dark { 0x55d69f } else { 0x00774d });
    let track_col = kui_ui::rgb(if dark { 0x484848 } else { 0xc4c4c4 });
    let sel_row_bg = kui_ui::rgb(if dark { 0x242424 } else { 0xf8f8f8 });

    let cities: TimeDialCity[4] = [
        TimeDialCity { id: "nyc", name_en: "New York", name_zh: "纽约", code: "NYC", offset_minutes: -240 },
        TimeDialCity { id: "sf", name_en: "San Francisco", name_zh: "旧金山", code: "SF", offset_minutes: -420 },
        TimeDialCity { id: "lon", name_en: "London", name_zh: "伦敦", code: "LON", offset_minutes: 60 },
        TimeDialCity { id: "tyo", name_en: "Tokyo", name_zh: "东京", code: "TYO", offset_minutes: 540 },
    ];
    let offsets: i64[4] = [-240, -420, 60, 540];

    let base = kui_ui::eid_hash("kui-time-dial");
    let st_id = kui_ui::eid_child(base, "state");
    let stage_id = kui_ui::eid_child(base, "stage");
    let overlap_id = kui_ui::eid_child(base, "overlap");
    let reset_id = kui_ui::eid_child(base, "reset");

    var utc: i64 = INITIAL_UTC;
    var home_idx: i64 = 0;
    {
        let st .= ui.state_of(st_id);
        if !st.initialized {
            st.initialized = true;
            st.int_val = INITIAL_UTC;
            st.float_val = 0.0;
            st.primary_slide = kui_ui::slide_new(INITIAL_UTC);
        }
        utc = st.int_val;
        home_idx = max(0, min(3, round(st.float_val) as i64));
    }

    // City row clicks select home city
    for ci in 0..4 {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "city"), ci);
        if ui.was_clicked(cid) { home_idx = ci; }
    }

    let best_utc = nearest_overlap(utc, cities[home_idx].offset_minutes, offsets);
    let can_reset = utc != INITIAL_UTC || home_idx != 0;

    if ui.was_clicked(overlap_id) && best_utc != utc {
        utc = best_utc;
    }
    if ui.was_clicked(reset_id) && can_reset {
        utc = INITIAL_UTC;
        home_idx = 0;
    }

    // Interactive rotary pointer scrub on dial stage
    let sb = ui.bounds_of(stage_id);
    let dragging = ui.mouse_down_left && ui.dragging_eid == stage_id;
    if (dragging || ui.was_clicked(stage_id)) && sb.size.width > 40.0 {
        let dx = ui.mouse_pos.x - (sb.origin.x + sb.size.width * 0.5);
        let dy = ui.mouse_pos.y - (sb.origin.y + sb.size.height * 0.5);
        let dist = sqrt(dx * dx + dy * dy);
        if dist > sb.size.width * 0.17 {
            let ang = atan2(dy, dx) - (PI as f32) * 0.5;
            let raw_loc = (((ang / TAU) * 1440.0) % 1440.0 + 1440.0) % 1440.0;
            let snapped_loc = round(raw_loc / 15.0) as i64 * 15;
            let cur_loc = utc + cities[home_idx].offset_minutes;
            let cur_day_base = div_day(cur_loc) * DAY;
            utc = cur_day_base + snapped_loc - cities[home_idx].offset_minutes;
        }
    }

    // Keyboard quarter-hour / hour steps when dial stage is focused
    if ui.is_focused(stage_id) {
        if ui.key_pressed_named("Right") || ui.key_pressed_named("Up") { utc += QUARTER; }
        else if ui.key_pressed_named("Left") || ui.key_pressed_named("Down") { utc -= QUARTER; }
        else if ui.key_pressed_named("PageUp") { utc += 60; }
        else if ui.key_pressed_named("PageDown") { utc -= 60; }
    }

    // Spring-smoothed UTC visual angle & per-city radii/selection
    var visual_utc: f32 = utc;
    var need_anim = false;
    {
        let st .= ui.state_of(st_id);
        st.int_val = utc;
        st.float_val = home_idx;
        if dragging {
            st.primary_slide.reset(utc);
        } else {
            st.primary_slide.duration(utc, 0.34, rm);
        }
        let uv, ua = st.primary_slide.value(rm);
        visual_utc = uv;
        if ua { need_anim = true; }
    }

    var city_rads: f32[4] = [106.0, 88.0, 77.0, 66.0];
    var city_sels: f32[4] = [1.0, 0.0, 0.0, 0.0];
    for ci in 0..4 {
        let cm_id = kui_ui::eid_index(kui_ui::eid_child(base, "cm"), ci);
        let tr = marker_radius(ci, home_idx);
        let ts: f32 = if ci == home_idx { 1.0 } else { 0.0 };
        let cm .= ui.state_of(cm_id);
        if !cm.initialized {
            cm.initialized = true;
            cm.primary_slide = kui_ui::slide_new(tr);
            cm.secondary_slide = kui_ui::slide_new(ts);
        }
        cm.primary_slide.duration(tr, 0.38, rm);
        cm.secondary_slide.duration(ts, 0.31, rm);
        let rv, ra = cm.primary_slide.value(rm);
        let sv, sa = cm.secondary_slide.value(rm);
        city_rads[ci] = rv;
        city_sels[ci] = kui_ui::clamp01(sv);
        if ra || sa { need_anim = true; }
    }
    if need_anim { ui.request_animation_frame(); }

    let wide = ui.viewport_w >= 640.0;
    let side: f32 = 256.0;
    let sc = side / 300.0;
    let cx = side * 0.5;
    let cy = side * 0.5;

    let home = cities[home_idx];
    let local_min = utc + home.offset_minutes;
    let local_precise: f32 = (((visual_utc + home.offset_minutes) % 1440.0) + 1440.0) % 1440.0;

    let dial_canvas = build_dial_canvas(
        ui, side, local_precise, city_rads[home_idx],
        panel_col, line_col, track_col, success_col, base_p.secondary, base_p.ink,
    );

    var dial_stage = kui_ui::div(ui)
        .id_u64(stage_id)
        .role(kgpui::Role.Slider)
        .aria_label(kui::tr(ui, "Call time", "会议时间"))
        .tab_index(0)
        .relative()
        .size(side)
        .flex_none()
        .rounded_full()
        .cursor_grab()
        .focus_ring(base_p.focus)
        .child(dial_canvas);

    // Cardinal numerals (12 AM / 午夜, 6 AM / 早 6 点, Noon / 正午, 6 PM / 晚 6 点)
    let num_mins: f32[4] = [0.0, 360.0, 720.0, 1080.0];
    let num_rads: f32[4] = [127.0, 124.0, 127.0, 124.0];
    let num_txts: const u8[:][4] = [
        kui::tr(ui, "12 AM", "午夜"),
        kui::tr(ui, "6 AM", "早 6 点"),
        kui::tr(ui, "Noon", "正午"),
        kui::tr(ui, "6 PM", "晚 6 点"),
    ];
    for ni in 0..4 {
        let pt = dial_pt(cx, cy, sc, num_mins[ni], num_rads[ni]);
        let lbl = num_txts[ni];
        let lw: f32 = lbl.len * 5.2 + 8.0;
        dial_stage = dial_stage.child(
            kui_ui::div(ui)
                .absolute()
                .left(pt.x - lw * 0.5)
                .top(pt.y - 6.0)
                .w(lw)
                .flex_row().justify_center()
                .child(kui_ui::text_el(ui, lbl).text_size(9.0).text_color(base_p.faint).whitespace_nowrap())
        );
    }

    // City dots on concentric tracks (draw non-home first, home last on top)
    for pass in 0..2 {
        for ci in 0..4 {
            let is_h = ci == home_idx;
            if (pass == 0 && is_h) || (pass == 1 && !is_h) { continue; }
            let c_min = utc + cities[ci].offset_minutes;
            let phase: f32 = (((visual_utc + cities[ci].offset_minutes) % 1440.0) + 1440.0) % 1440.0;
            let rad = city_rads[ci];
            let sel = city_sels[ci];
            let at = dial_pt(cx, cy, sc, phase, rad);
            let dot_sz: f32 = (10.0 + sel * 22.0) * sc;
            let on = is_working(c_min);
            let day_on = is_daylight(c_min);
            let base_fill = if on { success_col } else { panel_col };
            let fill = base_fill.blend(base_p.ink.opacity(sel));
            let bdr = if on { success_col } else { base_p.secondary };

            var dot = kui_ui::div(ui)
                .absolute()
                .left(at.x - dot_sz * 0.5)
                .top(at.y - dot_sz * 0.5)
                .size(dot_sz)
                .rounded_full()
                .bg(fill)
                .border_1()
                .border_color(bdr.opacity(1.0 - sel))
                .flex_row()
                .items_center()
                .justify_center();
            if sel > 0.3 {
                dot = dot.child(kui::glyph_icon(ui, if day_on { kui::Glyph.Sun } else { kui::Glyph.Moon }, 12.0, panel_col));
            }
            dial_stage = dial_stage.child(dot);

            if sel < 0.7 {
                let lat = dial_pt(cx, cy, sc, phase, rad - 13.0);
                dial_stage = dial_stage.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(lat.x - 14.0)
                        .top(lat.y - 6.0)
                        .w(28.0)
                        .flex_row().justify_center()
                        .child(kui_ui::text_el(ui, cities[ci].code).text_size(8.5).font_mono().text_color(base_p.secondary).whitespace_nowrap())
                );
            }
        }
    }

    // Center hub readout (home city name, clock, weekday)
    let center_w = side * 0.42;
    let home_name = if zh { home.name_zh } else { home.name_en };
    dial_stage = dial_stage.child(
        kui_ui::div(ui)
            .absolute()
            .left((side - center_w) * 0.5)
            .top(side * 0.355)
            .w(center_w)
            .flex_col()
            .items_center()
            .gap(1.0)
            .child(kui_ui::text_el(ui, home_name).text_size(11.0).text_color(base_p.secondary).truncate())
            .child(kui_ui::text_el(ui, format_clock(local_min, TimeDialCycle.Twelve)).text_size(18.0).font_medium().font_mono().text_color(base_p.ink).whitespace_nowrap())
            .child(kui_ui::text_el(ui, week_label(1, local_min, zh)).text_size(10.0).text_color(base_p.faint).whitespace_nowrap())
    );

    // 4-city interactive office list
    var list = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .flex_col()
        .gap(4.0)
        .role(kgpui::Role.List)
        .aria_label(kui::tr(ui, "Cities", "城市"));

    for ci in 0..4 {
        let c = cities[ci];
        let is_h = ci == home_idx;
        let c_min = utc + c.offset_minutes;
        let on = is_working(c_min);
        let day_on = is_daylight(c_min);
        let delta = c.offset_minutes - home.offset_minutes;
        let d_day = div_day(c_min) - div_day(local_min);
        let off_str = format_utc_offset(c.offset_minutes);
        let rel_str = if is_h { str(kui::tr(ui, "Home", "主城市")) } else { str(format_diff(delta, zh)) };
        let note = if is_h { str(rel_str, " · ", off_str) } else { str(off_str, " · ", rel_str) };
        let cname = if zh { c.name_zh } else { c.name_en };
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "city"), ci);

        var row_el = kui_ui::div(ui)
            .id_u64(cid)
            .role(kgpui::Role.Button)
            .aria_label(cname)
            .selected(is_h)
            .tab_index(0)
            .w_full()
            .px_pad(12.0)
            .py_pad(10.0)
            .rounded(r)
            .bg(if is_h { sel_row_bg } else { kgpui::transparent_black() })
            .border_1()
            .border_color(if is_h { line_col } else { kgpui::transparent_black() })
            .hover_bg(base_p.hover)
            .cursor_pointer()
            .focus_ring(base_p.focus)
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(kui_ui::div(ui).size(8.0).flex_none().rounded_full().bg(if on { success_col } else { track_col }))
            .child(kui::glyph_icon(ui, if day_on { kui::Glyph.Sun } else { kui::Glyph.Moon }, 14.0, if is_h { base_p.ink } else { base_p.secondary }))
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(1.0)
                    .child(kui_ui::text_el(ui, cname).text_size(14.0).font_medium().text_color(base_p.ink).truncate())
                    .child(kui_ui::text_el(ui, note).text_size(11.5).text_color(base_p.secondary).truncate())
            );

        if d_day != 0 {
            let d_lbl = if zh {
                if d_day > 0 { str("+", d_day, " 天") } else { str(d_day, " 天") }
            } else if d_day == 1 {
                str("+1 day")
            } else if d_day == -1 {
                str("-1 day")
            } else if d_day > 0 {
                str("+", d_day, " days")
            } else {
                str(d_day, " days")
            };
            row_el = row_el.child(
                kui_ui::div(ui)
                    .flex_none()
                    .px_pad(6.0)
                    .h(20.0)
                    .rounded(4.0)
                    .bg(base_p.hover)
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, d_lbl).text_size(11.0).text_color(base_p.secondary).whitespace_nowrap())
            );
        }

        row_el = row_el.child(
            kui_ui::text_el(ui, format_clock(c_min, TimeDialCycle.Twelve))
                .text_size(14.0)
                .font_medium()
                .font_mono()
                .text_color(base_p.ink)
                .whitespace_nowrap()
                .flex_none()
        );
        list = list.child(row_el);
    }

    var body = if wide {
        kui_ui::div(ui).w_full().flex_row().items_center().gap(28.0)
    } else {
        kui_ui::div(ui).w_full().flex_col().items_center().gap(20.0)
    };
    body = body.child(dial_stage).child(list);

    // Footer summary + Find overlap + Reset actions
    let at_work = working_count(utc, offsets);
    let summary = if zh {
        str("4 个办公室中有 ", at_work, " 个在工作时段")
    } else {
        str(at_work, " of 4 offices at work")
    };

    let ov_enabled = best_utc != utc;
    var ov_btn = kui_ui::div(ui)
        .id_u64(overlap_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Find overlap", "寻找重叠时段"))
        .tab_index(if ov_enabled { 0 } else { -1 })
        .h(36.0)
        .px_pad(12.0)
        .rounded(r)
        .border_1()
        .border_color(base_p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(kui::glyph_icon(ui, kui::Glyph.Clock, 15.0, base_p.ink))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Find overlap", "寻找重叠时段")).text_size(13.0).font_medium().text_color(base_p.ink).whitespace_nowrap());
    if ov_enabled { ov_btn = ov_btn.hover_bg(base_p.hover).cursor_pointer(); } else { ov_btn = ov_btn.opacity(0.42); }

    var rst_btn = kui_ui::div(ui)
        .id_u64(reset_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Reset", "重置"))
        .tab_index(if can_reset { 0 } else { -1 })
        .h(36.0)
        .px_pad(12.0)
        .rounded(r)
        .border_1()
        .border_color(base_p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(kui::glyph_icon(ui, kui::Glyph.Undo, 15.0, base_p.ink))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置")).text_size(13.0).font_medium().text_color(base_p.ink).whitespace_nowrap());
    if can_reset { rst_btn = rst_btn.hover_bg(base_p.hover).cursor_pointer(); } else { rst_btn = rst_btn.opacity(0.42); }

    let footer = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(kui_ui::text_el(ui, summary).text_size(13.0).text_color(base_p.secondary))
        .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(ov_btn).child(rst_btn));

    let root_w: f32 = min(720.0, max(320.0, ui.viewport_w - 48.0));
    kui_ui::div(ui)
        .id_u64(base)
        .w(root_w)
        .flex_col()
        .gap(22.0)
        .child(body)
        .child(footer)
}
