// BrushChart: a time-series overview with a draggable selection window, presets, and event markers.
// Source-to-source pure-K translation of upstream `registry/src/components/brush_chart.rs`
// and `apps/story/src/extra_story/charts.rs`.

namespace kui_brush_chart;

import std;
import kgpui;
import kui;

struct BrushPoint {
    day: i64,
    value: f32,
    event: const u8[:],
}

struct BrushPreset {
    label: const u8[:],
    points: i64, // <= 0 means All
}

struct BrushChart {
    id: const u8[:],
    title: const u8[:],
    start: i64,
    end: i64,
    selected: i64,   // -1 = none
    drag_mode: i64,  // 0 = none, 1 = start, 2 = end, 3 = window, 4 = new
    grab_t: f32,
    orig_start: i64,
    orig_end: i64,
}

const MIN_SPAN: i64 = 7;

fn new(id: const u8[:], title: const u8[:], count: i64) -> BrushChart {
    let last = max(0, count - 1);
    let st = max(0, last - 14);
    BrushChart {
        id: id,
        title: title,
        start: st,
        end: last,
        selected: -1,
        drag_mode: 0,
        grab_t: 0.0,
        orig_start: st,
        orig_end: last,
    }
}

fn clamp_window(start_in: i64, end_in: i64, count: i64) -> i64, i64 {
    let last = max(0, count - 1);
    var e = min(max(0, end_in), last);
    var s = min(max(0, start_in), e);
    if last >= MIN_SPAN - 1 && e - s < MIN_SPAN - 1 {
        let floor_span = MIN_SPAN - 1;
        s = max(0, (s + e) / 2 - floor_span / 2);
        e = min(last, s + floor_span);
        s = max(0, e - floor_span);
    }
    return s, e;
}

fn format_one_dec(v: f32) -> u8[>..] {
    let scaled = round(v * 10.0) as i64;
    let whole = scaled / 10;
    let frac = abs(scaled % 10);
    str(whole, ".", frac)
}

fn moving_average(points: const BrushPoint[:], i: i64, start: i64, end: i64) -> f32 {
    let first = max(start, i - 3);
    let last = min(end, i + 3);
    var sum: f32 = 0.0;
    var cnt: i64 = 0;
    var k = first;
    while k <= last {
        sum += points[k].value;
        cnt += 1;
        k += 1;
    }
    if cnt > 0 { sum / cnt } else { 0.0 }
}

fn render_brush(
    bc: BrushChart&,
    ui: kui_ui::Ui&,
    points: const BrushPoint[:],
    presets: const BrushPreset[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let base = kui_ui::eid_hash(bc.id);
    let plot_id = kui_ui::eid_child(base, "plot");
    let strip_id = kui_ui::eid_child(base, "strip");
    let left_h_id = kui_ui::eid_child(base, "hl");
    let right_h_id = kui_ui::eid_child(base, "hr");

    let n = points.len;
    let last = max(0, n - 1);

    // Preset clicks
    var pi: i64 = 0;
    while pi < presets.len {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "preset"), pi);
        if ui.was_clicked(pid) {
            let ps = if presets[pi].points <= 0 {
                0
            } else {
                max(0, last - max(0, presets[pi].points - 1))
            };
            let ns, ne = clamp_window(ps, last, n);
            bc.start = ns;
            bc.end = ne;
            if bc.selected < bc.start || bc.selected > bc.end {
                bc.selected = -1;
            }
        }
        pi += 1;
    }

    // Overview strip interaction: press / drag / release
    let srect = ui.bounds_of(strip_id);
    let sw = max(1.0, srect.size.width);
    if n >= 2 && srect.size.width > 1.0 {
        let t_now = kui_ui::clamp01((ui.mouse_pos.x - srect.origin.x) / sw);
        if ui.is_pressed(strip_id) && bc.drag_mode == 0 {
            let l_frac = bc.start / last;
            let r_frac = bc.end / last;
            let hit = 14.0 / sw;
            if abs(t_now - l_frac) <= hit {
                bc.drag_mode = 1;
            } else if abs(t_now - r_frac) <= hit {
                bc.drag_mode = 2;
            } else if t_now >= l_frac && t_now <= r_frac {
                bc.drag_mode = 3;
            } else {
                bc.drag_mode = 4;
                let idx = round(t_now * last) as i64;
                let ns, ne = clamp_window(idx, idx, n);
                bc.start = ns;
                bc.end = ne;
            }
            bc.grab_t = t_now;
            bc.orig_start = bc.start;
            bc.orig_end = bc.end;
        }
        if !ui.mouse_down_left {
            bc.drag_mode = 0;
        } else if bc.drag_mode != 0 {
            let idx = round(t_now * last) as i64;
            if bc.drag_mode == 1 {
                let cap = max(0, bc.end - (MIN_SPAN - 1));
                let ns, ne = clamp_window(min(idx, cap), bc.end, n);
                bc.start = ns;
                bc.end = ne;
            } else if bc.drag_mode == 2 {
                let fl = min(last, bc.start + MIN_SPAN - 1);
                let ns, ne = clamp_window(bc.start, max(idx, fl), n);
                bc.start = ns;
                bc.end = ne;
            } else if bc.drag_mode == 3 {
                let span_w = bc.orig_end - bc.orig_start;
                let delta = round((t_now - bc.grab_t) * last) as i64;
                let ns = min(max(0, bc.orig_start + delta), max(0, last - span_w));
                bc.start = ns;
                bc.end = ns + span_w;
            } else if bc.drag_mode == 4 {
                let anchor = round(bc.grab_t * last) as i64;
                var a = min(anchor, idx);
                var b = max(anchor, idx);
                if last >= MIN_SPAN - 1 && b - a < MIN_SPAN - 1 {
                    if idx >= anchor {
                        b = min(last, a + MIN_SPAN - 1);
                        a = max(0, b - (MIN_SPAN - 1));
                    } else {
                        a = max(0, b - (MIN_SPAN - 1));
                        b = min(last, a + MIN_SPAN - 1);
                    }
                }
                bc.start = a;
                bc.end = b;
            }
            if bc.selected < bc.start || bc.selected > bc.end {
                bc.selected = -1;
            }
        }
    }

    let c_start, c_end = clamp_window(bc.start, bc.end, n);
    bc.start = c_start;
    bc.end = c_end;
    let start = bc.start;
    let end = bc.end;

    // Focus plot hover / click inspection
    let prect = ui.bounds_of(plot_id);
    let plot_w: f32 = if prect.size.width > 10.0 { prect.size.width } else { min(526.0, max(320.0, ui.viewport_w - 88.0)) };
    if n >= 2 && (ui.is_hovered(plot_id) || ui.was_clicked(plot_id)) && prect.size.width > 10.0 {
        let frac = kui_ui::clamp01((ui.mouse_pos.x - prect.origin.x) / max(1.0, prect.size.width));
        let hit_i = start + (round(frac * (end - start)) as i64);
        bc.selected = min(end, max(start, hit_i));
    }

    // Y range across visible window
    var low: f32 = 0.0;
    var high: f32 = 1.0;
    if n > 0 {
        var k = start;
        while k <= end {
            let v = points[k].value;
            if v < low { low = v; }
            if v > high { high = v; }
            k += 1;
        }
    }
    let span = max(1.0, high - low);

    let plot_h: f32 = 240.0;
    let y_top: f32 = 28.0;
    let y_bot: f32 = plot_h - 20.0;
    let y_h = max(1.0, y_bot - y_top);

    // Build focus plot vector geometry
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let vis_count = end - start + 1;

    if n >= 2 && vis_count >= 2 {
        // 4 horizontal gridlines
        var g: i64 = 0;
        while g <= 3 {
            let gy = y_top + (1.0 - g / 3.0) * y_h;
            pb.reset();
            pb.move_to(kgpui::Point { x: 0.0, y: gy });
            pb.line_to(kgpui::Point { x: plot_w, y: gy });
            pb.stroke_into(dl, 1.0, p.line, false);
            g += 1;
        }

        let mix_w = kui_ui::clamp01((vis_count / plot_w) - 1.0);
        // Area fill
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: y_bot });
        var j: i64 = 0;
        while j < vis_count {
            let idx = start + j;
            let dv = points[idx].value * (1.0 - mix_w) + moving_average(points, idx, start, end) * mix_w;
            let px_x = plot_w * j / max(1, vis_count - 1);
            let px_y = y_top + (1.0 - (dv - low) / span) * y_h;
            pb.line_to(kgpui::Point { x: px_x, y: px_y });
            j += 1;
        }
        pb.line_to(kgpui::Point { x: plot_w, y: y_bot });
        pb.close();
        pb.fill_into(dl, p.bright.opacity(0.10));

        // Raw series stroke
        pb.reset();
        j = 0;
        while j < vis_count {
            let idx = start + j;
            let px_x = plot_w * j / max(1, vis_count - 1);
            let px_y = y_top + (1.0 - (points[idx].value - low) / span) * y_h;
            if j == 0 { pb.move_to(kgpui::Point { x: px_x, y: px_y }); } else { pb.line_to(kgpui::Point { x: px_x, y: px_y }); }
            j += 1;
        }
        pb.stroke_into(dl, 1.5, p.bright.opacity(1.0 - mix_w * 0.7), true);

        if mix_w > 0.01 {
            pb.reset();
            j = 0;
            while j < vis_count {
                let idx = start + j;
                let sm = moving_average(points, idx, start, end);
                let px_x = plot_w * j / max(1, vis_count - 1);
                let px_y = y_top + (1.0 - (sm - low) / span) * y_h;
                if j == 0 { pb.move_to(kgpui::Point { x: px_x, y: px_y }); } else { pb.line_to(kgpui::Point { x: px_x, y: px_y }); }
                j += 1;
            }
            pb.stroke_into(dl, 2.0, p.bright.opacity(mix_w), true);
        }

        // Event marker dots
        j = 0;
        while j < vis_count {
            let idx = start + j;
            if points[idx].event.len > 0 {
                let px_x = plot_w * j / max(1, vis_count - 1);
                let px_y = y_top + (1.0 - (points[idx].value - low) / span) * y_h;
                pb.reset();
                pb.add_circle(px_x, px_y, 3.2, 12);
                pb.fill_into(dl, p.success);
            }
            j += 1;
        }

        // Active crosshair & ringed marker
        if bc.selected >= start && bc.selected <= end {
            let ai = bc.selected - start;
            let ax = plot_w * ai / max(1, vis_count - 1);
            let ay = y_top + (1.0 - (points[bc.selected].value - low) / span) * y_h;
            pb.reset();
            pb.move_to(kgpui::Point { x: ax, y: 4.0 });
            pb.line_to(kgpui::Point { x: ax, y: y_bot });
            pb.stroke_into(dl, 1.0, p.ink.opacity(0.45), false);

            pb.reset();
            pb.add_circle(ax, ay, 5.0, 16);
            pb.fill_into(dl, p.panel);
            pb.reset();
            pb.add_circle(ax, ay, 3.2, 14);
            pb.fill_into(dl, p.bright);
        }
    }

    var plot = kui_ui::div(ui)
        .id_u64(plot_id)
        .role(kgpui::Role.Figure)
        .aria_label(str(bc.title, ". ", kui::tr(ui, "Use arrow keys to inspect values", "使用方向键查看数据")))
        .tab_index(0)
        .relative()
        .w(plot_w)
        .h(plot_h)
        .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices));

    // Y-axis tick labels, event labels, and X-axis date labels
    if n >= 2 {
        var g: i64 = 0;
        while g <= 3 {
            let val = low + span * g / 3.0;
            let gy = y_top + (1.0 - g / 3.0) * y_h - 8.0;
            plot = plot.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(8.0)
                    .top(gy)
                    .child(kui_ui::text_el(ui, str(round(val) as i64)).text_size(10.0).text_color(p.secondary).whitespace_nowrap()),
            );
            g += 1;
        }

        var last_lbl_r: f32 = -12.0;
        var ei = start;
        while ei <= end {
            if points[ei].event.len > 0 {
                let ex = if end > start { plot_w * (ei - start) / (end - start) } else { 0.0 };
                let est_w: f32 = points[ei].event.len * 6.5 + 8.0;
                let lx = max(0.0, min(max(0.0, plot_w - est_w), ex - est_w * 0.5));
                if lx >= last_lbl_r + 8.0 {
                    plot = plot.child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(lx)
                            .top(2.0)
                            .child(
                                kui_ui::text_el(ui, points[ei].event)
                                    .text_size(11.0)
                                    .font_medium()
                                    .text_color(p.secondary)
                                    .whitespace_nowrap(),
                            ),
                    );
                    last_lbl_r = lx + est_w;
                }
            }
            ei += 1;
        }

        let day_prefix = kui::tr(ui, "Day ", "日期 ");
        let ticks: i64 = if plot_w < 360.0 { 2 } else { 4 };
        var ti: i64 = 0;
        while ti <= ticks {
            let idx = start + (end - start) * ti / ticks;
            let tx = plot_w * ti / ticks;
            let est_w: f32 = 44.0;
            let left_x = max(0.0, min(max(0.0, plot_w - est_w), tx - est_w * 0.5));
            plot = plot.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(left_x)
                    .top(plot_h - 15.0)
                    .child(kui_ui::text_el(ui, str(day_prefix, points[idx].day)).text_size(10.0).text_color(p.secondary).whitespace_nowrap()),
            );
            ti += 1;
        }
    } else {
        plot = plot.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "No data yet", "暂无数据")).text_size(13.0).text_color(p.faint)),
        );
    }

    // Floating inspection tooltip
    let day_lbl_pfx = kui::tr(ui, "Day ", "日期 ");
    if bc.selected >= start && bc.selected <= end && n >= 2 {
        let sp = points[bc.selected];
        let ax = if end > start { plot_w * (bc.selected - start) / (end - start) } else { 0.0 };
        let ay = y_top + (1.0 - (sp.value - low) / span) * y_h;
        let tip_w: f32 = 136.0;
        let tip_l = if ax + 14.0 + tip_w > plot_w { max(0.0, ax - 14.0 - tip_w) } else { ax + 14.0 };
        let tip_t = max(8.0, min(148.0, ay + 10.0));
        var tip = kui_ui::div(ui)
            .absolute()
            .left(tip_l)
            .top(tip_t)
            .min_w(132.0)
            .px_pad(12.0)
            .py_pad(9.0)
            .flex_col()
            .gap(2.0)
            .rounded(rad)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .child(kui_ui::text_el(ui, str(day_lbl_pfx, sp.day)).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
            .child(kui_ui::text_el(ui, str(round(sp.value) as i64)).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap());
        if sp.event.len > 0 {
            tip = tip.child(
                kui_ui::div(ui)
                    .mt(3.0)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.success).flex_none())
                    .child(kui_ui::text_el(ui, sp.event).text_size(12.0).text_color(p.ink).whitespace_nowrap()),
            );
        }
        plot = plot.child(tip);
    }

    // Context overview strip (52px tall)
    let strip_h: f32 = 52.0;
    let strip_w: f32 = plot_w;
    var all_low: f32 = 1000000000.0;
    var all_high: f32 = -1000000000.0;
    var ai: i64 = 0;
    while ai < n {
        let v = points[ai].value;
        if v < all_low { all_low = v; }
        if v > all_high { all_high = v; }
        ai += 1;
    }
    let all_span = max(1.0, all_high - all_low);
    let l_frac = if last > 0 { start / last } else { 0.0 };
    let r_frac = if last > 0 { end / last } else { 1.0 };
    let left_x = l_frac * strip_w;
    let right_x = r_frac * strip_w;

    var sdl = kui_ui::DrawList { .. };
    if n >= 2 {
        pb.reset();
        var i: i64 = 0;
        while i < n {
            let x = strip_w * i / max(1, n - 1);
            let y = 4.0 + (1.0 - (points[i].value - all_low) / all_span) * (strip_h - 8.0);
            if i == 0 { pb.move_to(kgpui::Point { x: x, y: y }); } else { pb.line_to(kgpui::Point { x: x, y: y }); }
            i += 1;
        }
        pb.stroke_into(sdl, 1.1, p.secondary, true);

        i = 0;
        while i < n {
            if points[i].event.len > 0 {
                let x = strip_w * i / max(1, n - 1);
                pb.reset();
                pb.add_rect(x - 1.0, 3.0, 2.0, 7.0);
                pb.fill_into(sdl, p.success);
            }
            i += 1;
        }

        if left_x > 0.5 {
            pb.reset();
            pb.add_rect(0.0, 0.0, left_x, strip_h);
            pb.fill_into(sdl, p.panel.opacity(0.65));
        }
        if strip_w - right_x > 0.5 {
            pb.reset();
            pb.add_rect(right_x, 0.0, strip_w - right_x, strip_h);
            pb.fill_into(sdl, p.panel.opacity(0.65));
        }
    }

    let lh_hov = ui.is_hovered(left_h_id) || bc.drag_mode == 1;
    let rh_hov = ui.is_hovered(right_h_id) || bc.drag_mode == 2;

    let strip = kui_ui::div(ui)
        .id_u64(strip_id)
        .role(kgpui::Role.Slider)
        .aria_label(kui::tr(ui, "Selected range", "所选范围"))
        .tab_index(0)
        .relative()
        .w(strip_w)
        .h(strip_h)
        .rounded(rad)
        .overflow_hidden()
        .bg(p.ink.opacity(0.025))
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, strip_w, strip_h, sdl.vertices))
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .bottom(0.0)
                .left(left_x)
                .w(max(2.0, right_x - left_x))
                .border_1()
                .border_color(p.bright.opacity(0.45))
                .rounded(rad),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(left_h_id)
                .role(kgpui::Role.Slider)
                .aria_label(kui::tr(ui, "Start", "起点"))
                .absolute()
                .top(4.0)
                .left(max(0.0, left_x - 10.0))
                .w(20.0)
                .h(44.0)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w(6.0)
                        .h(if lh_hov { 25.0 } else { 22.0 })
                        .rounded(3.0)
                        .bg(p.panel)
                        .border_1()
                        .border_color(p.ink.opacity(0.28)),
                ),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(right_h_id)
                .role(kgpui::Role.Slider)
                .aria_label(kui::tr(ui, "End", "终点"))
                .absolute()
                .top(4.0)
                .left(max(0.0, min(max(0.0, strip_w - 20.0), right_x - 10.0)))
                .w(20.0)
                .h(44.0)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w(6.0)
                        .h(if rh_hov { 25.0 } else { 22.0 })
                        .rounded(3.0)
                        .bg(p.panel)
                        .border_1()
                        .border_color(p.ink.opacity(0.28)),
                ),
        );

    // Header row: title + preset bar
    var preset_bar = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(3.0)
        .p(3.0)
        .rounded(rad)
        .bg(p.stage);
    var p_idx: i64 = 0;
    while p_idx < presets.len {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "preset"), p_idx);
        let p_start = if presets[p_idx].points <= 0 {
            0
        } else {
            max(0, last - max(0, presets[p_idx].points - 1))
        };
        let sel = start == p_start && end == last;
        var pill = kui_ui::div(ui)
            .id_u64(pid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .h(28.0)
            .px_pad(10.0)
            .rounded(rad)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer();
        if sel {
            pill = pill.bg(p.hover);
        } else {
            pill = pill.hover_bg(p.hover.opacity(0.6));
        }
        pill = pill.child(
            kui_ui::text_el(ui, presets[p_idx].label)
                .text_size(12.0)
                .font_medium()
                .text_color(if sel { p.ink } else { p.secondary })
                .whitespace_nowrap(),
        );
        preset_bar = preset_bar.child(pill);
        p_idx += 1;
    }

    var header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(kui_ui::text_el(ui, bc.title).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if presets.len > 0 {
        header = header.child(preset_bar);
    }

    let range_lbl = if n > 0 {
        str(day_lbl_pfx, points[start].day, " – ", day_lbl_pfx, points[end].day)
    } else {
        str("")
    };

    let read_lbl = if bc.selected >= 0 && bc.selected < n {
        let sp = points[bc.selected];
        if sp.event.len > 0 {
            str(day_lbl_pfx, sp.day, "  ", format_one_dec(sp.value), " · ", sp.event)
        } else {
            str(day_lbl_pfx, sp.day, "  ", format_one_dec(sp.value))
        }
    } else {
        str(kui::tr(ui, "Select a point", "选择一个数据点"))
    };

    kui_ui::div(ui)
        .relative()
        .w_full()
        .max_w(560.0)
        .p(16.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(10.0)
        .child(header)
        .child(kui_ui::text_el(ui, range_lbl).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        .child(plot)
        .child(kui_ui::text_el(ui, read_lbl).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        .child(strip)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:brush-chart");
    let sid_drag = kui_ui::eid_child(sid, "drag");
    let total_pts: i64 = 90;

    var bc = new("brush-chart-demo", kui::tr(ui, "Daily activity", "每日活动"), total_pts);
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let v = r.int_val;
            bc.start = v & 127;
            bc.end = (v >> 7) & 127;
            bc.selected = ((v >> 14) & 127) - 1;
            bc.drag_mode = (v >> 21) & 7;
        }
    }
    {
        let r2 .= ui.state_of(sid_drag);
        if r2.initialized {
            bc.grab_t = r2.float_val;
            bc.orig_start = r2.int_val & 127;
            bc.orig_end = (r2.int_val >> 7) & 127;
        }
    }

    // Exact 90-day upstream story dataset from apps/story/src/extra_story/charts.rs
    let day_prefix = kui::tr(ui, "Day ", "日期 ");
    let ev_release = kui::tr(ui, "Release", "发布");
    let ev_campaign = kui::tr(ui, "Campaign", "推广");
    let ev_upgrade = kui::tr(ui, "Upgrade", "升级");

    var points: BrushPoint[>..] = [];
    var i: i64 = 0;
    while i < total_pts {
        let day = i + 1;
        let val: f32 = 80.0 + day * 0.8 + sin((day * 0.19) as f32) * 15.0 + sin((day * 0.57) as f32) * 4.0;
        let ev: const u8[:] = if day == 61 {
            ev_release
        } else if day == 72 {
            ev_campaign
        } else if day == 83 {
            ev_upgrade
        } else {
            ""
        };
        points.push(BrushPoint {
            day: day,
            value: val,
            event: ev,
        });
        i += 1;
    }

    let presets: BrushPreset[3] = [
        BrushPreset { label: kui::tr(ui, "30 days", "30天"), points: 30 },
        BrushPreset { label: kui::tr(ui, "60 days", "60天"), points: 60 },
        BrushPreset { label: kui::tr(ui, "All", "全部"), points: 0 },
    ];

    let el = render_brush(bc, ui, points, presets);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (bc.start & 127)
            | ((bc.end & 127) << 7)
            | (((bc.selected + 1) & 127) << 14)
            | ((bc.drag_mode & 7) << 21);
    }
    {
        let r2 .= ui.state_of(sid_drag);
        r2.initialized = true;
        r2.float_val = bc.grab_t;
        r2.int_val = (bc.orig_start & 127) | ((bc.orig_end & 127) << 7);
    }
    el
}
