// RaceBarChart — Playable, scrubbable bar chart race with dynamic 1-2-5 axis ticks, group legend, and row inspection.
// Source-to-source pure-K port of KUI registry/src/components/race_bar_chart.rs & extra_story/charts.rs.

namespace kui_race_bar_chart;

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
import primitives.pro_icons;

let SERIES_HEX: u32[4] = [0x55adff, 0x9c37be, 0xe66e00, 0x00a861];
let ROW_H: f32 = 34.0;
let BAR_H: f32 = 22.0;
let ROWS_TOP: f32 = 24.0;

// Exact upstream RACE_TABLE: 10 products x 12 months cumulative revenue (USD).
let RACE_VALS: f32[120] = [
    // 0: chair (furniture)
    14000.0, 30000.0, 52000.0, 86000.0, 138000.0, 208000.0, 296000.0, 400000.0, 520000.0, 658000.0, 814000.0, 992000.0,
    // 1: throw (textiles)
    92000.0, 170000.0, 222000.0, 256000.0, 280000.0, 296000.0, 310000.0, 326000.0, 352000.0, 400000.0, 480000.0, 598000.0,
    // 2: lamp (lighting)
    66000.0, 128000.0, 186000.0, 240000.0, 291000.0, 339000.0, 385000.0, 435000.0, 492000.0, 560000.0, 638000.0, 728000.0,
    // 3: carafe (tableware)
    10000.0, 22000.0, 40000.0, 70000.0, 122000.0, 206000.0, 304000.0, 394000.0, 448000.0, 474000.0, 492000.0, 522000.0,
    // 4: cups (tableware)
    44000.0, 86000.0, 130000.0, 171000.0, 213000.0, 253000.0, 291000.0, 331000.0, 373000.0, 418000.0, 470000.0, 540000.0,
    // 5: bowls (tableware)
    27000.0, 53000.0, 81000.0, 110000.0, 137000.0, 165000.0, 191000.0, 218000.0, 247000.0, 277000.0, 313000.0, 360000.0,
    // 6: ceramic (lighting)
    18000.0, 38000.0, 59000.0, 79000.0, 101000.0, 122000.0, 144000.0, 168000.0, 194000.0, 222000.0, 253000.0, 287000.0,
    // 7: sideboard (furniture)
    75000.0, 138000.0, 195000.0, 246000.0, 291000.0, 330000.0, 366000.0, 399000.0, 438000.0, 483000.0, 534000.0, 588000.0,
    // 8: pillow (textiles)
    10000.0, 21000.0, 34000.0, 50000.0, 67000.0, 85000.0, 104000.0, 121000.0, 137000.0, 153000.0, 171000.0, 194000.0,
    // 9: rug (textiles)
    40000.0, 74000.0, 102000.0, 122000.0, 137000.0, 148000.0, 157000.0, 168000.0, 186000.0, 216000.0, 256000.0, 306000.0,
];
// Group index per product: 0=furniture, 1=lighting, 2=textiles, 3=tableware
let RACE_GROUP: i64[10] = [0, 2, 1, 3, 3, 3, 1, 0, 2, 2];

struct RaceEntry {
    id: const u8[:],
    label: const u8[:],
    group_idx: i64,
    value: f32,
}

struct RaceBarChart {
    id_str: const u8[:],
    label: const u8[:],
    meta: const u8[:] = "",
    prefix: const u8[:] = "$",
    highlight_idx: i64 = 0,
    bars: i64 = 8,
    position: f32 = 11.0,
    playing: bool = false,
    selected_idx: i64 = -1,
    last_time: f32 = 0.0,
}

fn new(id: const u8[:], label: const u8[:], meta: const u8[:] = "") -> RaceBarChart {
    RaceBarChart {
        id_str: id,
        label: label,
        meta: meta,
        prefix: "$",
        highlight_idx: 0,
        bars: 8,
        position: 11.0,
        playing: false,
        selected_idx: -1,
        last_time: 0.0,
    }
}

fn compact_money(value: f32, prefix: const u8[:]) -> u8[>..] {
    let v = if is_finite(value) && value >= 0.0 { value } else { 0.0 };
    if v >= 1000000.0 {
        let m100 = round((v / 1000000.0) * 100.0) as i64;
        let whole = m100 / 100;
        let frac = m100 % 100;
        if frac == 0 { return str(prefix, whole, "M"); }
        if frac % 10 == 0 { return str(prefix, whole, ".", frac / 10, "M"); }
        if frac < 10 { return str(prefix, whole, ".0", frac, "M"); }
        return str(prefix, whole, ".", frac, "M");
    }
    if v >= 1000.0 {
        return str(prefix, round(v / 1000.0) as i64, "K");
    }
    str(prefix, round(v) as i64)
}

fn nice_step(raw: f32) -> f32 {
    if !is_finite(raw) || raw <= 0.0 { return 1.0; }
    let exp: f32 = floor(log10(raw));
    let ten: f32 = 10.0;
    let base = pow(ten, exp);
    let scaled = raw / base;
    let mult: f32 = if scaled <= 1.0 { 1.0 } else if scaled <= 2.0 { 2.0 } else if scaled <= 5.0 { 5.0 } else { 10.0 };
    mult * base
}

fn render_race(
    rc: RaceBarChart&,
    ui: kui_ui::Ui&,
    entries_in: const RaceEntry[:],
    month_labels: const (const u8[:])[:],
    group_labels: const (const u8[:])[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(rc.id_str);
    let play_id = kui_ui::eid_child(base, "play");
    let track_id = kui_ui::eid_child(base, "track");
    let frame_count = max(1, month_labels.len);
    let max_pos: f32 = (frame_count - 1);

    // Play/Pause/Replay button
    if ui.was_clicked(play_id) {
        if !rc.playing && rc.position >= max_pos - 0.01 {
            rc.position = 0.0;
        }
        rc.playing = !rc.playing;
        rc.last_time = kui_ui::now_secs() as f32;
    }

    // Scrubbing timeline click/drag
    let tb = ui.bounds_of(track_id);
    if tb.size.width > 10.0 && (ui.was_clicked(track_id) || (ui.is_pressed(track_id) && ui.mouse_down_left)) {
        let frac = kui_ui::clamp01((ui.mouse_pos.x - tb.origin.x) / tb.size.width);
        rc.position = frac * max_pos;
        rc.playing = false;
    }
    for mi in 0..frame_count {
        let mid = kui_ui::eid_index(kui_ui::eid_child(base, "m"), mi);
        if ui.was_clicked(mid) {
            rc.position = mi;
            rc.playing = false;
        }
    }

    // Advance playback clock (1.4s per frame, matching upstream frame_duration)
    let now_f = kui_ui::now_secs() as f32;
    if rc.playing && !rm && frame_count > 1 {
        let dt = kui_ui::clampf(now_f - rc.last_time, 0.0, 0.25);
        rc.position = min(max_pos, rc.position + dt / 1.4);
        if rc.position >= max_pos {
            rc.playing = false;
        } else {
            ui.request_animation_frame();
        }
    }
    rc.last_time = now_f;
    rc.position = kui_ui::clampf(rc.position, 0.0, max_pos);

    let f0 = min(frame_count - 1, max(0, floor(rc.position) as i64));
    let f1 = min(frame_count - 1, f0 + 1);
    let frac_t = kui_ui::clamp01(rc.position - f0);
    let cur_month_idx = min(frame_count - 1, max(0, round(rc.position) as i64));

    // Interpolate values for each product at rc.position
    let n = entries_in.len;
    var vals: f32[>..] = [];
    var order: i64[>..] = [];
    var total: f32 = 0.0;
    for i in 0..n {
        let a = RACE_VALS[i * 12 + f0];
        let b = RACE_VALS[i * 12 + f1];
        let v = max(0.0, a + (b - a) * frac_t);
        vals.push(v);
        order.push(i);
        total += v;
    }
    // Sort descending by value
    for a in 0..n {
        for b in (a + 1)..n {
            if vals[order[b]] > vals[order[a]] {
                let tmp = order[a];
                order[a] = order[b];
                order[b] = tmp;
            }
        }
    }

    var axis_max: f32 = 1.0;
    for v in vals { if v > axis_max { axis_max = v; } }
    let cut = min(rc.bars, n);

    let chart_w: f32 = 620.0;
    let label_w: f32 = 108.0;
    let bar_left: f32 = label_w + 12.0;
    let tail_w: f32 = 62.0;
    let plot_w = max(80.0, chart_w - bar_left - tail_w);
    let chart_h = ROWS_TOP + cut * ROW_H + 6.0;
    let step = nice_step(axis_max / 4.0);

    // Precompute group tones once
    var group_colors: kgpui::Hsla[>..] = [];
    for gi in 0..4 {
        let raw = kui_ui::rgb(SERIES_HEX[gi]);
        let col = if dark { raw.blend(kgpui::hsla(0.0, 0.0, 1.0, 0.16)) } else { raw };
        group_colors.push(col);
    }

    // Build chart stage with axis line, vertical ticks, bars, and hover/click inspection
    var hovered_row: i64 = -1;
    for rank in 0..cut {
        let item_idx = order[rank];
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "row"), item_idx);
        if ui.is_hovered(rid) { hovered_row = item_idx; }
        if ui.was_clicked(rid) {
            rc.selected_idx = if rc.selected_idx == item_idx { -1 } else { item_idx };
        }
    }
    let inspect_idx = if hovered_row >= 0 { hovered_row } else { rc.selected_idx };

    var chart = kui_ui::div(ui)
        .relative()
        .w(chart_w)
        .h(chart_h)
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(bar_left)
                .top(ROWS_TOP)
                .w(1.0)
                .h(cut * ROW_H)
                .bg(p.faint),
        );

    // Vertical gridlines & nice 1-2-5 tick labels
    for ti in 1..10 {
        let tick = step * ti;
        if tick >= axis_max * 0.98 { break; }
        let x = bar_left + (tick / axis_max) * plot_w;
        if x < bar_left + plot_w - 16.0 {
            chart = chart
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(x)
                        .top(ROWS_TOP)
                        .w(1.0)
                        .h(cut * ROW_H)
                        .bg(p.line),
                )
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(max(bar_left, x - 28.0))
                        .top(2.0)
                        .w(56.0)
                        .flex_row()
                        .justify_center()
                        .child(
                            kui_ui::text_el(ui, compact_money(tick, rc.prefix))
                                .text_size(11.0)
                                .font_mono()
                                .text_color(p.faint)
                                .whitespace_nowrap(),
                        ),
                );
        }
    }

    // Bars (top `cut` ranked rows)
    for rank in 0..cut {
        let idx = order[rank];
        let ent = entries_in[idx];
        let v = vals[idx];
        let is_sel = inspect_idx == idx;
        let dim = inspect_idx >= 0 && !is_sel;
        let is_hi = idx == rc.highlight_idx;
        let bar_tone = group_colors[ent.group_idx % 4];
        let alpha_mix: f32 = if is_sel {
            if dark { 0.68 } else { 0.60 }
        } else if dark {
            0.50
        } else {
            0.40
        };
        let wash = p.panel.blend(bar_tone.opacity(alpha_mix));
        let bar_px = max(3.0, (v / axis_max) * plot_w);
        let row_y = ROWS_TOP + rank * ROW_H;
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "row"), idx);

        let bar_el = kui_ui::div(ui)
            .absolute()
            .left(bar_left)
            .top(6.0)
            .w(bar_px)
            .h(BAR_H)
            .rounded_tr(4.0)
            .rounded_br(4.0)
            .bg(wash)
            .opacity(if dim { 0.50 } else { 1.0 })
            .overflow_hidden()
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .right(0.0)
                    .top(0.0)
                    .bottom(0.0)
                    .w(3.0)
                    .bg(bar_tone),
            );

        chart = chart.child(
            kui_ui::div(ui)
                .id_u64(rid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .absolute()
                .left(0.0)
                .top(row_y)
                .w(chart_w)
                .h(ROW_H)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(0.0)
                        .top(0.0)
                        .w(label_w)
                        .h(ROW_H)
                        .flex_row()
                        .items_center()
                        .justify_end()
                        .child(
                            kui_ui::text_el(ui, ent.label)
                                .text_size(12.5)
                                .font_weight(if is_hi || is_sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(if is_hi || is_sel { p.ink } else { p.secondary })
                                .whitespace_nowrap(),
                        ),
                )
                .child(bar_el)
                .child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(bar_left + bar_px + 8.0)
                        .top(0.0)
                        .h(ROW_H)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, compact_money(v, rc.prefix))
                                .text_size(12.5)
                                .font_mono()
                                .font_weight(if is_hi || is_sel { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                .text_color(if is_hi || is_sel { p.ink } else { p.ink.opacity(0.90) })
                                .whitespace_nowrap(),
                        ),
                ),
        );
    }

    // Floating inspection card when a bar is hovered/clicked
    if inspect_idx >= 0 && inspect_idx < n {
        var place: i64 = 1;
        for r_i in 0..n {
            if order[r_i] == inspect_idx { place = r_i + 1; break; }
        }
        let tip_y = max(ROWS_TOP, min(chart_h - 80.0, ROWS_TOP + (place - 1) * ROW_H));
        chart = chart.child(
            kui_ui::div(ui)
                .absolute()
                .left(bar_left + 14.0)
                .top(tip_y)
                .w(176.0)
                .px_pad(12.0)
                .py_pad(9.0)
                .rounded(rad)
                .bg(p.tray)
                .border_1()
                .border_color(p.line)
                .shadow_lg()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, entries_in[inspect_idx].label).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                .child(kui_ui::text_el(ui, compact_money(vals[inspect_idx], rc.prefix)).text_size(16.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Rank ", "排名 "), place, " / ", n)).text_size(11.5).text_color(p.faint).whitespace_nowrap()),
        );
    }

    // Legend row for 4 groups
    var legend = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(14.0);
    var gi: i64 = 0;
    while gi < group_labels.len {
        let tone = group_colors[gi % 4];
        legend = legend.child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .size(10.0)
                        .rounded_tr(3.0)
                        .rounded_br(3.0)
                        .bg(p.panel.blend(tone.opacity(if dark { 0.50 } else { 0.40 })))
                        .overflow_hidden()
                        .flex_none()
                        .child(kui_ui::div(ui).absolute().right(0.0).top(0.0).bottom(0.0).w(2.0).bg(tone)),
                )
                .child(kui_ui::text_el(ui, group_labels[gi]).text_size(12.0).text_color(p.secondary).whitespace_nowrap()),
        );
        gi += 1;
    }

    // Play/Pause/Replay button + scrubbing timeline bar
    let end_idx = frame_count - 1;
    let progress_frac = if end_idx > 0 { rc.position / end_idx } else { 0.0 };
    let play_icon = if rc.playing {
        kui::ProIcon.Pause
    } else if cur_month_idx >= end_idx {
        kui::ProIcon.Undo
    } else {
        kui::ProIcon.Play
    };
    let play_lbl = if rc.playing {
        kui::tr(ui, "Pause", "暂停")
    } else if cur_month_idx >= end_idx {
        kui::tr(ui, "Replay", "重新播放")
    } else {
        kui::tr(ui, "Play", "播放")
    };

    var scrubber = kui_ui::div(ui)
        .id_u64(track_id)
        .role(kgpui::Role.Slider)
        .aria_label(kui::tr(ui, "Timeline", "时间线"))
        .tab_index(0)
        .relative()
        .w_full()
        .h(28.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .right(0.0)
                .top(12.0)
                .h(4.0)
                .rounded(2.0)
                .bg(p.hover)
                .child(
                    kui_ui::div(ui)
                        .h_full()
                        .w_pct(progress_frac)
                        .rounded(2.0)
                        .bg(p.panel.blend(p.ink.opacity(0.55))),
                ),
        );

    // Month tick dots along timeline
    var m_row = kui_ui::div(ui).w_full().flex_row().items_center().justify_between();
    for mi in 0..frame_count {
        let mid = kui_ui::eid_index(kui_ui::eid_child(base, "m"), mi);
        let is_cur = mi == cur_month_idx;
        let show_lbl = mi == 0 || mi == end_idx || mi == 3 || mi == 6 || mi == 9;
        m_row = m_row.child(
            kui_ui::div(ui)
                .id_u64(mid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .px_pad(3.0)
                .py_pad(2.0)
                .rounded(4.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, if show_lbl { month_labels[mi] } else { "·" })
                        .text_size(11.0)
                        .text_color(if is_cur { p.ink } else { p.faint })
                        .whitespace_nowrap(),
                ),
        );
    }

    let controls = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .id_u64(play_id)
                .role(kgpui::Role.Button)
                .aria_label(play_lbl)
                .tab_index(0)
                .flex_none()
                .size(36.0)
                .rounded_full()
                .bg(p.panel)
                .hover_bg(p.tray)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, play_icon, 15.0, p.ink)),
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(scrubber)
                .child(m_row),
        );

    var header = kui_ui::div(ui)
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, rc.label).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if rc.meta.len > 0 {
        header = header.child(kui_ui::text_el(ui, rc.meta).text_size(13.0).text_color(p.faint).whitespace_nowrap());
    }

    let period_head = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::text_el(ui, month_labels[cur_month_idx])
                .text_size(26.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, str(kui::tr(ui, "Total ", "总计 "), compact_money(total, rc.prefix)))
                .text_size(13.0)
                .font_mono()
                .text_color(p.faint)
                .whitespace_nowrap(),
        );

    kui_ui::div(ui)
        .w_full()
        .max_w(chart_w + 48.0)
        .p(22.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(16.0)
        .child(header)
        .child(period_head)
        .child(
            kui_ui::div(ui)
                .w_full()
                .overflow_x_scroll()
                .child(chart),
        )
        .child(legend)
        .child(controls)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:race-bar-chart");
    var rc = new(
        "race-bar-chart-demo",
        kui::tr(ui, "Revenue by product", "产品收入"),
        kui::tr(ui, "Year to date, 2025", "2025 年至今"),
    );
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            rc.position = r.float_val;
            rc.last_time = r.float_val2;
            rc.playing = r.bool_val;
            rc.selected_idx = r.int_val;
        }
    }

    let entries: RaceEntry[10] = [
        RaceEntry { id: "chair", label: kui::tr(ui, "Oak lounge chair", "橡木休闲椅"), group_idx: RACE_GROUP[0], value: 0.0 },
        RaceEntry { id: "throw", label: kui::tr(ui, "Linen throw", "亚麻毯"), group_idx: RACE_GROUP[1], value: 0.0 },
        RaceEntry { id: "lamp", label: kui::tr(ui, "Mushroom lamp", "蘑菇台灯"), group_idx: RACE_GROUP[2], value: 0.0 },
        RaceEntry { id: "carafe", label: kui::tr(ui, "Glass carafe", "玻璃水瓶"), group_idx: RACE_GROUP[3], value: 0.0 },
        RaceEntry { id: "cups", label: kui::tr(ui, "Stoneware cups", "陶土杯"), group_idx: RACE_GROUP[4], value: 0.0 },
        RaceEntry { id: "bowls", label: kui::tr(ui, "Stacked bowls", "叠放碗"), group_idx: RACE_GROUP[5], value: 0.0 },
        RaceEntry { id: "ceramic", label: kui::tr(ui, "Ceramic lamp", "陶瓷台灯"), group_idx: RACE_GROUP[6], value: 0.0 },
        RaceEntry { id: "sideboard", label: kui::tr(ui, "Walnut sideboard", "胡桃木边柜"), group_idx: RACE_GROUP[7], value: 0.0 },
        RaceEntry { id: "pillow", label: kui::tr(ui, "Striped pillow", "条纹抱枕"), group_idx: RACE_GROUP[8], value: 0.0 },
        RaceEntry { id: "rug", label: kui::tr(ui, "Wool rug", "羊毛地毯"), group_idx: RACE_GROUP[9], value: 0.0 },
    ];
    let months: (const u8[:])[12] = [
        kui::tr(ui, "January", "一月"),
        kui::tr(ui, "February", "二月"),
        kui::tr(ui, "March", "三月"),
        kui::tr(ui, "April", "四月"),
        kui::tr(ui, "May", "五月"),
        kui::tr(ui, "June", "六月"),
        kui::tr(ui, "July", "七月"),
        kui::tr(ui, "August", "八月"),
        kui::tr(ui, "September", "九月"),
        kui::tr(ui, "October", "十月"),
        kui::tr(ui, "November", "十一月"),
        kui::tr(ui, "December", "十二月"),
    ];
    let groups: (const u8[:])[4] = [
        kui::tr(ui, "Furniture", "家具"),
        kui::tr(ui, "Lighting", "灯具"),
        kui::tr(ui, "Textiles", "纺织品"),
        kui::tr(ui, "Tableware", "餐具"),
    ];

    let el = render_race(rc, ui, entries, months, groups);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.float_val = rc.position;
        r.float_val2 = rc.last_time;
        r.bool_val = rc.playing;
        r.int_val = rc.selected_idx;
    }
    el
}
