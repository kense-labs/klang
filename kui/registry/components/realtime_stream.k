// RealtimeStream: host-driven live series that freezes on hover/pause with anomaly spikes & crosshair.
// Source-to-source pure-K translation of upstream `registry/src/components/realtime_stream.rs`
// and `apps/story/src/extra_story/charts.rs`.

namespace kui_realtime_stream;

import std;
import kgpui;
import kui;

const GRAPH_HEIGHT: f32 = 200.0;
const PLOT_TOP: f32 = 14.0;
const PLOT_BOTTOM: f32 = 24.0;
const AXIS_GUTTER: f32 = 48.0;

struct StreamReading {
    tick: i64,
    value: f32,
    anomaly: const u8[:],
}

struct RealtimeStream {
    id: const u8[:],
    title: const u8[:],
    subtitle: const u8[:],
    unit: const u8[:],
    series_color: kgpui::Hsla,
    window_ms: i64,
    interval_ms: i64,
    pinned: bool,
    frozen_tick: i64,
    selected: i64,   // -1 = none
}

fn new(
    id: const u8[:],
    title: const u8[:],
    subtitle: const u8[:],
    unit: const u8[:],
    series_color: kgpui::Hsla,
) -> RealtimeStream {
    RealtimeStream {
        id: id,
        title: title,
        subtitle: subtitle,
        unit: unit,
        series_color: series_color,
        window_ms: 30000,
        interval_ms: 500,
        pinned: false,
        frozen_tick: 60,
        selected: -1,
    }
}

fn format_grouped_int(value: i64) -> u8[>..] {
    let neg = value < 0;
    let mag = abs(value);
    let sign = if neg { "−" } else { "" };
    if mag >= 1000000 {
        let m = mag / 1000000;
        let rem = mag % 1000000;
        let t = rem / 1000;
        let u = rem % 1000;
        let tpad = if t < 10 { "00" } else if t < 100 { "0" } else { "" };
        let upad = if u < 10 { "00" } else if u < 100 { "0" } else { "" };
        return str(sign, m, ",", tpad, t, ",", upad, u);
    }
    if mag >= 1000 {
        let t = mag / 1000;
        let u = mag % 1000;
        let upad = if u < 10 { "00" } else if u < 100 { "0" } else { "" };
        return str(sign, t, ",", upad, u);
    }
    str(sign, mag)
}

fn format_one_dec(v: f32) -> u8[>..] {
    let scaled = round(v * 10.0) as i64;
    let sign = if scaled < 0 { "−" } else { "" };
    let mag = abs(scaled);
    str(sign, mag / 10, ".", mag % 10)
}

fn format_mm_ss(secs_total: i64) -> u8[>..] {
    let s = max(0, secs_total);
    let mins = (s / 60) % 60;
    let secs = s % 60;
    let mp = if mins < 10 { "0" } else { "" };
    let sp = if secs < 10 { "0" } else { "" };
    str(mp, mins, ":", sp, secs)
}

fn sample_for_tick(tick: i64, spike_label: const u8[:]) -> StreamReading {
    let x: f32 = tick;
    let base: f32 = 125.0 + sin((x * 0.054) as f32) * 29.0 + sin((x * 1.49) as f32) * 5.0;
    let phase = tick % 53;
    let spike: f32 = if phase == 16 {
        120.0
    } else if phase == 17 {
        270.0
    } else if phase == 18 {
        65.0
    } else {
        0.0
    };
    let anom: const u8[:] = if phase == 17 { spike_label } else { "" };
    StreamReading {
        tick: tick,
        value: base + spike,
        anomaly: anom,
    }
}

fn render_stream(rs: RealtimeStream&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let dark = ui.dark_mode;
    let base = kui_ui::eid_hash(rs.id);
    let graph_id = kui_ui::eid_child(base, "graph");
    let status_id = kui_ui::eid_child(base, "status");

    let now_s = kui_ui::now_secs();
    let live_tick = floor(60.0 + now_s * 2.0) as i64;
    let hovering = ui.is_hovered(graph_id);

    if ui.was_clicked(status_id) {
        if !rs.pinned {
            rs.pinned = true;
            rs.frozen_tick = live_tick;
        } else {
            rs.pinned = false;
            rs.selected = -1;
        }
    }

    let is_frozen = rs.pinned || hovering;
    let end_tick = if is_frozen {
        rs.frozen_tick
    } else {
        rs.frozen_tick = live_tick;
        live_tick
    };

    // Build 61 readings ending at end_tick (last 30s at 500ms step)
    let count: i64 = 61;
    let spike_lbl = kui::tr(ui, "Spike", "峰值");
    var data: StreamReading[>..] = [];
    var i: i64 = 0;
    while i < count {
        data.push(sample_for_tick(end_tick - (count - 1) + i, spike_lbl));
        i += 1;
    }

    // Hover inspection along plot
    let grect = ui.bounds_of(graph_id);
    let gw: f32 = if grect.size.width > 10.0 { grect.size.width } else { min(512.0, max(320.0, ui.viewport_w - 88.0)) };
    let pw = max(1.0, gw - AXIS_GUTTER);

    if hovering && grect.size.width > 10.0 {
        let frac = kui_ui::clamp01((ui.mouse_pos.x - grect.origin.x) / pw);
        let idx = max(0, min(count - 1, round(frac * (count - 1)) as i64));
        rs.selected = idx;
    } else if !rs.pinned {
        rs.selected = -1;
    }

    // Compute rounded Y domain
    var vmin: f32 = 0.0;
    var vmax: f32 = -1000000000.0;
    i = 0;
    while i < count {
        let v = data[i].value;
        if v < vmin { vmin = v; }
        if v > vmax { vmax = v; }
        i += 1;
    }
    let raw_span = max(max(0.001, vmax - vmin), 0.1 * abs(vmax));
    let exp_y: f32 = floor(log10(raw_span / 3.0));
    let ten: f32 = 10.0;
    let step_y = pow(ten, exp_y);
    var y_min = floor((vmin - 0.08 * raw_span) / step_y) * step_y;
    let y_max = ceil((vmax + 0.08 * raw_span) / step_y) * step_y;
    if vmin >= 0.0 && y_min < 0.0 { y_min = 0.0; }
    let y_span = max(1.0, y_max - y_min);

    let plot_h = GRAPH_HEIGHT - PLOT_TOP - PLOT_BOTTOM;
    let base_y = GRAPH_HEIGHT - PLOT_BOTTOM;
    let s_col = rs.series_color;

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 3 horizontal gridlines
    var g: i64 = 0;
    while g <= 2 {
        let gy = PLOT_TOP + plot_h * (1.0 - g / 2.0);
        pb.reset();
        pb.move_to(kgpui::Point { x: 0.0, y: gy });
        pb.line_to(kgpui::Point { x: pw, y: gy });
        pb.stroke_into(dl, 1.0, p.line, false);
        g += 1;
    }

    // Translucent area wash
    pb.reset();
    pb.move_to(kgpui::Point { x: 0.0, y: base_y });
    i = 0;
    while i < count {
        let sx = min(pw, pw * i / max(1, count - 1));
        let sy = PLOT_TOP + (1.0 - (data[i].value - y_min) / y_span) * plot_h;
        pb.line_to(kgpui::Point { x: sx, y: sy });
        i += 1;
    }
    pb.line_to(kgpui::Point { x: pw, y: base_y });
    pb.close();
    pb.fill_into(dl, s_col.opacity(if dark { 0.16 } else { 0.11 }));

    // Soft glow under stroke
    pb.reset();
    i = 0;
    while i < count {
        let sx = min(pw, pw * i / max(1, count - 1));
        let sy = PLOT_TOP + (1.0 - (data[i].value - y_min) / y_span) * plot_h;
        if i == 0 { pb.move_to(kgpui::Point { x: sx, y: sy }); } else { pb.line_to(kgpui::Point { x: sx, y: sy }); }
        i += 1;
    }
    pb.stroke_into(dl, 4.5, s_col.opacity(if dark { 0.16 } else { 0.10 }), true);

    // Main series stroke
    pb.reset();
    i = 0;
    while i < count {
        let sx = min(pw, pw * i / max(1, count - 1));
        let sy = PLOT_TOP + (1.0 - (data[i].value - y_min) / y_span) * plot_h;
        if i == 0 { pb.move_to(kgpui::Point { x: sx, y: sy }); } else { pb.line_to(kgpui::Point { x: sx, y: sy }); }
        i += 1;
    }
    pb.stroke_into(dl, 2.0, s_col, true);

    // Anomaly spike dots
    i = 0;
    while i < count {
        if data[i].anomaly.len > 0 {
            let sx = min(pw, pw * i / max(1, count - 1));
            let sy = PLOT_TOP + (1.0 - (data[i].value - y_min) / y_span) * plot_h;
            pb.reset();
            pb.add_circle(sx, sy, 3.2, 12);
            pb.fill_into(dl, p.danger);
        }
        i += 1;
    }

    // Live pulsing tip dot when running
    if rs.selected < 0 && !is_frozen {
        let tip_y = PLOT_TOP + (1.0 - (data[count - 1].value - y_min) / y_span) * plot_h;
        pb.reset();
        pb.add_circle(pw, tip_y, 5.5, 16);
        pb.fill_into(dl, s_col.opacity(0.22));
        pb.reset();
        pb.add_circle(pw, tip_y, 3.0, 14);
        pb.fill_into(dl, s_col);
    }

    // Active crosshair & ringed marker
    if rs.selected >= 0 && rs.selected < count {
        let ax = pw * rs.selected / max(1, count - 1);
        let ay = PLOT_TOP + (1.0 - (data[rs.selected].value - y_min) / y_span) * plot_h;
        pb.reset();
        pb.move_to(kgpui::Point { x: ax, y: PLOT_TOP });
        pb.line_to(kgpui::Point { x: ax, y: base_y });
        pb.stroke_into(dl, 1.0, p.ink.opacity(0.5), false);

        pb.reset();
        pb.add_circle(ax, ay, 6.0, 16);
        pb.fill_into(dl, p.panel);
        pb.reset();
        pb.add_circle(ax, ay, 4.0, 14);
        pb.fill_into(dl, s_col);
    }

    var graph = kui_ui::div(ui)
        .id_u64(graph_id)
        .role(kgpui::Role.Figure)
        .aria_label(str(rs.title, ". ", kui::tr(ui, "Hover to pause. Use left and right to inspect readings", "悬停暂停，使用左右方向键查看数据")))
        .tab_index(0)
        .relative()
        .w(gw)
        .h(GRAPH_HEIGHT)
        .overflow_hidden()
        .child(kui_ui::canvas_el(ui, gw, GRAPH_HEIGHT, dl.vertices));

    // Right-hand Y-axis tick labels
    g = 0;
    while g <= 2 {
        let tv = y_min + y_span * g / 2.0;
        let gy = PLOT_TOP + plot_h * (1.0 - g / 2.0) - 6.0;
        graph = graph.child(
            kui_ui::div(ui)
                .absolute()
                .left(pw + 8.0)
                .top(gy)
                .child(kui_ui::text_el(ui, str(round(tv) as i64)).text_size(10.0).text_color(p.secondary).whitespace_nowrap()),
        );
        g += 1;
    }

    // Anomaly spike labels above spikes
    var last_tag_r: f32 = -12.0;
    i = 0;
    while i < count {
        if data[i].anomaly.len > 0 {
            let sx = pw * i / max(1, count - 1);
            let sy = PLOT_TOP + (1.0 - (data[i].value - y_min) / y_span) * plot_h;
            let tw: f32 = 36.0;
            let tx = max(0.0, min(max(0.0, pw - tw), sx - tw * 0.5));
            if tx >= last_tag_r + 8.0 {
                graph = graph.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(tx)
                        .top(max(0.0, sy - 18.0))
                        .child(kui_ui::text_el(ui, data[i].anomaly).text_size(10.0).font_medium().text_color(p.danger).whitespace_nowrap()),
                );
                last_tag_r = tx + tw;
            }
        }
        i += 1;
    }

    // 4 relative time X-axis labels (−30s, −20s, −10s, now)
    let x_labels: (const u8[:])[4] = [
        "−30s",
        "−20s",
        "−10s",
        kui::tr(ui, "now", "现在"),
    ];
    var xi: i64 = 0;
    while xi < 4 {
        let anchor = xi / 3.0;
        let est_w: f32 = 30.0;
        let lx = anchor * max(0.0, pw - est_w);
        graph = graph.child(
            kui_ui::div(ui)
                .absolute()
                .left(lx)
                .top(GRAPH_HEIGHT - PLOT_BOTTOM + 4.0)
                .child(kui_ui::text_el(ui, x_labels[xi]).text_size(10.0).text_color(p.secondary).whitespace_nowrap()),
        );
        xi += 1;
    }

    // Hover tooltip
    if rs.selected >= 0 && rs.selected < count {
        let pt = data[rs.selected];
        let ax = pw * rs.selected / max(1, count - 1);
        let ay = PLOT_TOP + (1.0 - (pt.value - y_min) / y_span) * plot_h;
        let tip_w: f32 = 112.0;
        let tip_l = if ax + 14.0 + tip_w > pw { max(0.0, ax - 14.0 - tip_w) } else { ax + 14.0 };
        let tip_t = if ay < 56.0 { ay + 14.0 } else { max(0.0, ay - 56.0) };
        graph = graph.child(
            kui_ui::div(ui)
                .absolute()
                .left(tip_l)
                .top(tip_t)
                .px_pad(12.0)
                .py_pad(8.0)
                .flex_col()
                .gap(2.0)
                .rounded(rad)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .shadow_lg()
                .child(kui_ui::text_el(ui, str(format_one_dec(pt.value), rs.unit)).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, format_mm_ss(pt.tick / 2)).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
        );
    }

    // Large numeric readout + Live / Paused toggle pill
    let cur_idx = if rs.selected >= 0 && rs.selected < count { rs.selected } else { count - 1 };
    let cur_val = data[cur_idx].value;
    let status_lbl = if is_frozen {
        kui::tr(ui, "Paused", "已暂停")
    } else {
        kui::tr(ui, "Live", "实时")
    };

    var status_icon = kui_ui::div(ui).w(8.0).h(8.0).flex_none();
    if is_frozen {
        status_icon = status_icon
            .flex_row()
            .items_center()
            .justify_between()
            .child(kui_ui::div(ui).w(3.0).h(8.0).bg(p.secondary))
            .child(kui_ui::div(ui).w(3.0).h(8.0).bg(p.secondary));
    } else {
        status_icon = status_icon.rounded_full().bg(s_col);
    }

    let status_btn = kui_ui::div(ui)
        .id_u64(status_id)
        .role(kgpui::Role.Button)
        .aria_label(status_lbl)
        .tab_index(0)
        .flex_none()
        .h(32.0)
        .pl(10.0)
        .pr(12.0)
        .rounded(rad)
        .border_1()
        .border_color(p.line)
        .hover_bg(p.tray)
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(status_icon)
        .child(kui_ui::text_el(ui, status_lbl).text_size(13.0).text_color(p.secondary).whitespace_nowrap());

    kui_ui::div(ui)
        .w_full()
        .max_w(560.0)
        .p(24.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, rs.title).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, rs.subtitle).text_size(12.0).text_color(p.secondary).whitespace_nowrap()),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_end()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(ui, format_grouped_int(round(cur_val) as i64))
                                .text_size(40.0)
                                .font_weight(kui_ui::FontWeight.SemiBold)
                                .text_color(p.ink)
                                .whitespace_nowrap(),
                        )
                        .child(
                            kui_ui::div(ui)
                                .pb(6.0)
                                .child(kui_ui::text_el(ui, rs.unit).text_size(14.0).text_color(p.secondary).whitespace_nowrap()),
                        ),
                )
                .child(status_btn),
        )
        .child(graph)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:realtime-stream");
    var rs = new(
        "realtime-stream-demo",
        kui::tr(ui, "Checkout API", "结账 API"),
        kui::tr(ui, "p95 latency · last 30s", "p95 延迟 · 近 30 秒"),
        " ms",
        kui_ui::rgb(0x3296d1),
    );
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            rs.pinned = r.bool_val;
            rs.frozen_tick = r.int_val & 1048575;
            rs.selected = ((r.int_val >> 20) & 127) - 1;
        }
    }

    let el = render_stream(rs, ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.bool_val = rs.pinned;
        r.int_val = (rs.frozen_tick & 1048575) | (((rs.selected + 1) & 127) << 20);
    }
    el
}
