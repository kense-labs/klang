// MetricTicker — Host-driven live metrics strip with clipped rolling digits,
// directional polarity, hover/click inspection popover with animated reveal sparkline,
// and Pause/Resume live stream toggle.
// Source-to-source pure-K port of KUI registry/src/components/metric_ticker.rs
// and apps/story/src/extra_story/charts.rs.

namespace kui_metric_ticker;

import std;
import math;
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

enum TickerDelta {
    Percent,
    Absolute,
}

enum TickerGood {
    Up,
    Down,
}

struct TickerMetric {
    id: const u8[:],
    label: const u8[:],
    value: f64,
    prev_value: f64,
    prefix: const u8[:],
    suffix: const u8[:],
    decimals: i64,
    delta: TickerDelta,
    good: TickerGood,
    caption: const u8[:],
}

struct State {
    id_str: const u8[:],
    selected: i64 = -1,       // -1 = none, 0..4
    pinned: bool = false,
    paused: bool = false,
    inline_deltas: bool = false,
    step: i64 = 0,
    last_step_secs: f64 = -1.0,
    panel_x: kui_ui::Slide = kui_ui::Slide {},
    panel_reveal: kui_ui::Slide = kui_ui::Slide {},
    roll_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

fn new(id: const u8[:] = "metric-ticker") -> State {
    State {
        id_str: id,
        selected: -1,
        pinned: false,
        paused: false,
        inline_deltas: false,
        step: 0,
        last_step_secs: -1.0,
        panel_x: kui_ui::slide_new(0.0),
        panel_reveal: kui_ui::slide_new(0.0),
        roll_clock: kui_ui::phase_clock_new(),
    }
}

fn metric_value_at(idx: i64, step: i64) -> f64 {
    let wave = sin((step as f64) * 0.71);
    if idx == 0 { return 84210.0 + wave * 1250.0; }
    if idx == 1 { return 1284.0 + wave * 180.0; }
    if idx == 2 { return 18.4 + wave * 0.32; }
    if idx == 3 { return 182.0 + wave * 12.0; }
    0.6 + wave * 0.08
}

fn ticker_metric_for(ui: const kui_ui::Ui&, idx: i64, step: i64) -> TickerMetric {
    let cur = metric_value_at(idx, step);
    let prev = if step > 0 { metric_value_at(idx, step - 1) } else { metric_value_at(idx, 0) };
    if idx == 0 {
        return TickerMetric {
            id: "revenue",
            label: kui::tr(ui, "Monthly recurring revenue", "月度经常性收入"),
            value: cur,
            prev_value: prev,
            prefix: "$",
            suffix: "",
            decimals: 0,
            delta: TickerDelta.Percent,
            good: TickerGood.Up,
            caption: kui::tr(ui, "Last 30 days", "最近 30 天"),
        };
    }
    if idx == 1 {
        return TickerMetric {
            id: "active",
            label: kui::tr(ui, "Active now", "当前活跃"),
            value: cur,
            prev_value: prev,
            prefix: "",
            suffix: "",
            decimals: 0,
            delta: TickerDelta.Percent,
            good: TickerGood.Up,
            caption: kui::tr(ui, "Active sessions", "活跃会话"),
        };
    }
    if idx == 2 {
        return TickerMetric {
            id: "conversion",
            label: kui::tr(ui, "Trial conversion", "试用转化率"),
            value: cur,
            prev_value: prev,
            prefix: "",
            suffix: "%",
            decimals: 1,
            delta: TickerDelta.Absolute,
            good: TickerGood.Up,
            caption: kui::tr(ui, "Recent trials", "近期试用"),
        };
    }
    if idx == 3 {
        return TickerMetric {
            id: "latency",
            label: kui::tr(ui, "API latency", "接口延迟"),
            value: cur,
            prev_value: prev,
            prefix: "",
            suffix: " ms",
            decimals: 0,
            delta: TickerDelta.Absolute,
            good: TickerGood.Down,
            caption: kui::tr(ui, "95th percentile", "第 95 百分位"),
        };
    }
    TickerMetric {
        id: "error",
        label: kui::tr(ui, "Error rate", "错误率"),
        value: cur,
        prev_value: prev,
        prefix: "",
        suffix: "%",
        decimals: 2,
        delta: TickerDelta.Absolute,
        good: TickerGood.Down,
        caption: kui::tr(ui, "Failed requests", "失败的请求"),
    }
}

fn format_grouped_core(val: f64, decimals: i64) -> u8[>..] {
    var out: u8[>..] = [];
    let a = abs(val);
    var scale: f64 = 1.0;
    for _ in 0..decimals { scale *= 10.0; }
    let scaled = round(a * scale) as i64;
    var pow10: i64 = 1;
    for _ in 0..decimals { pow10 *= 10; }
    let whole = scaled / pow10;
    let frac = scaled % pow10;

    var wbuf: u8[>..] = [];
    format(wbuf, whole);
    for i in 0..wbuf.len {
        if i > 0 && ((wbuf.len - i) % 3) == 0 { out.push(','); }
        out.push(wbuf[i]);
    }
    if decimals > 0 {
        out.push('.');
        var fbuf: u8[>..] = [];
        format(fbuf, frac);
        var zpad = decimals - fbuf.len;
        while zpad > 0 {
            out.push('0');
            zpad -= 1;
        }
        out.append(fbuf);
    }
    out
}

fn format_fixed1(v: f64) -> u8[>..] {
    var out: u8[>..] = [];
    if v < 0.0 { out.push('-'); }
    let n = round(abs(v) * 10.0) as i64;
    format(out, n / 10, ".", n % 10);
    out
}

fn render_clipped_roll(
    ui: kui_ui::Ui&,
    m: TickerMetric,
    font_size: f32,
    line_h: f32,
    roll_t: f32,
    animating: bool,
    p: kui::Paint,
) -> kui_ui::El {
    let cur_core = format_grouped_core(m.value, m.decimals);
    let prev_core = format_grouped_core(m.prev_value, m.decimals);
    let dir: f32 = if m.value >= m.prev_value { 1.0 } else { -1.0 };

    var row = kui_ui::div(ui)
        .h(line_h)
        .overflow_hidden()
        .flex_row()
        .items_center();

    if m.prefix.len > 0 {
        row = row.child(
            kui_ui::text_el(ui, m.prefix)
                .flex_none()
                .text_size(font_size)
                .line_height(line_h)
                .font_semibold()
                .whitespace_nowrap()
                .text_color(p.ink),
        );
    }
    if m.value < 0.0 {
        row = row.child(
            kui_ui::text_el(ui, "−")
                .flex_none()
                .text_size(font_size)
                .line_height(line_h)
                .font_semibold()
                .whitespace_nowrap()
                .text_color(p.ink),
        );
    }

    if !animating || cur_core == prev_core {
        row = row.child(
            kui_ui::text_el(ui, cur_core)
                .flex_none()
                .text_size(font_size)
                .line_height(line_h)
                .font_semibold()
                .whitespace_nowrap()
                .text_color(p.ink),
        );
    } else {
        // Per-character rolling slots when ticking between live frames
        let slots = max(cur_core.len, prev_core.len);
        let prev_pad = slots - prev_core.len;
        let next_pad = slots - cur_core.len;
        let digit_w = ceil(font_size * 0.62);
        let punct_w = ceil(font_size * 0.32);

        for si in 0..slots {
            let p_ch: u8 = if si < prev_pad { ' ' } else { prev_core[si - prev_pad] };
            let n_ch: u8 = if si < next_pad { ' ' } else { cur_core[si - next_pad] };
            let wp: f32 = if p_ch == ' ' { 0.0 } else if p_ch == ',' || p_ch == '.' { punct_w } else { digit_w };
            let wn: f32 = if n_ch == ' ' { 0.0 } else if n_ch == ',' || n_ch == '.' { punct_w } else { digit_w };

            if p_ch == n_ch {
                if n_ch == ' ' { continue; }
                var ch_s: u8[1] = [n_ch];
                row = row.child(
                    kui_ui::div(ui)
                        .flex_none()
                        .w(wn)
                        .h(line_h)
                        .overflow_hidden()
                        .child(
                            kui_ui::text_el(ui, ch_s)
                                .text_size(font_size)
                                .line_height(line_h)
                                .font_semibold()
                                .text_color(p.ink),
                        ),
                );
            } else {
                let cw = max(0.5, wp + (wn - wp) * roll_t);
                var slot = kui_ui::div(ui)
                    .relative()
                    .flex_none()
                    .w(cw)
                    .h(line_h)
                    .overflow_hidden();
                if p_ch != ' ' {
                    var ps: u8[1] = [p_ch];
                    slot = slot.child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(0.0)
                            .top(-dir * line_h * roll_t)
                            .w(wp)
                            .h(line_h)
                            .opacity(kui_ui::clamp01(1.0 - roll_t * 1.15))
                            .child(
                                kui_ui::text_el(ui, ps)
                                    .text_size(font_size)
                                    .line_height(line_h)
                                    .font_semibold()
                                    .text_color(p.ink),
                            ),
                    );
                }
                if n_ch != ' ' {
                    var ns: u8[1] = [n_ch];
                    slot = slot.child(
                        kui_ui::div(ui)
                            .absolute()
                            .left(0.0)
                            .top(dir * line_h * (1.0 - roll_t))
                            .w(wn)
                            .h(line_h)
                            .opacity(kui_ui::clamp01(roll_t))
                            .child(
                                kui_ui::text_el(ui, ns)
                                    .text_size(font_size)
                                    .line_height(line_h)
                                    .font_semibold()
                                    .text_color(p.ink),
                            ),
                    );
                }
                row = row.child(slot);
            }
        }
    }

    if m.suffix.len > 0 {
        row = row.child(
            kui_ui::text_el(ui, m.suffix)
                .flex_none()
                .text_size(font_size)
                .line_height(line_h)
                .font_medium()
                .whitespace_nowrap()
                .text_color(p.secondary),
        );
    }

    row
}

fn render_sparkline_canvas(
    ui: kui_ui::Ui&,
    values: const f64[:],
    w_px: f32,
    h_px: f32,
    reveal: f32,
    stroke_col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let n = values.len;
    if n < 2 { return kui_ui::canvas_el(ui, w_px, h_px, dl.vertices); }

    var lo = values[0];
    var hi = values[0];
    for v in values {
        if v < lo { lo = v; }
        if v > hi { hi = v; }
    }
    let spread = max(0.00001, hi - lo);
    let dx = w_px / ((n - 1) as f32);

    var pts: kgpui::Point[>..] = [];
    for i in 0..n {
        let px_x = (i as f32) * dx;
        let px_y = h_px - (((values[i] - lo) / spread) as f32) * (h_px - 6.0) - 3.0;
        pts.push(kgpui::Point { x: px_x, y: px_y });
    }

    let prog = ((n - 1) as f32) * kui_ui::clamp01(reveal);
    let limit = min(n - 1, floor(prog) as i64);
    var vis: kgpui::Point[>..] = [];
    for i in 0..(limit + 1) { vis.push(pts[i]); }
    if limit + 1 < n {
        let a = pts[limit];
        let b = pts[limit + 1];
        let ft = prog - (limit as f32);
        vis.push(kgpui::Point { x: a.x + (b.x - a.x) * ft, y: a.y + (b.y - a.y) * ft });
    }

    if vis.len >= 2 {
        // Soft area wash under curve
        pb.reset();
        pb.move_to(kgpui::Point { x: vis[0].x, y: h_px });
        for q in vis { pb.line_to(q); }
        pb.line_to(kgpui::Point { x: vis[vis.len - 1].x, y: h_px });
        pb.close();
        pb.fill_into(dl, stroke_col.opacity(0.12));

        // Crisp stroke curve
        pb.reset();
        pb.move_to(vis[0]);
        for i in 1..vis.len { pb.line_to(vis[i]); }
        pb.stroke_into(dl, 1.75, stroke_col, true);

        // Terminal live dot
        let tip = vis[vis.len - 1];
        pb.reset();
        pb.add_circle(tip.x, tip.y, 2.5, 14);
        pb.fill_into(dl, stroke_col);
    }

    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let pause_eid = kui_ui::eid_child(base, "ticker-pause");
    let strip_eid = kui_ui::eid_child(base, "metric-ticker");

    if ui.was_clicked(pause_eid) {
        st.paused = !st.paused;
        if !st.paused {
            st.last_step_secs = kui_ui::now_secs();
            ui.request_animation_frame();
        }
    }

    // Host-driven 1.5s live update tick matching charts.rs (250ms * 6 = 1.5s)
    let now = kui_ui::now_secs();
    if st.last_step_secs < 0.0 {
        st.last_step_secs = now;
    }
    if !st.paused && !ui.reduced_motion {
        if now - st.last_step_secs >= 1.5 {
            st.step += 1;
            st.last_step_secs = now;
            st.roll_clock.restart(ui.reduced_motion);
        }
        ui.request_animation_frame();
    }

    // Keyboard navigation when focused / open
    if ui.key_pressed_named("escape") {
        st.pinned = false;
        st.selected = -1;
    } else if ui.key_pressed_named("right") && st.selected >= 0 {
        st.selected = (st.selected + 1) % 5;
    } else if ui.key_pressed_named("left") && st.selected >= 0 {
        st.selected = (st.selected + 4) % 5;
    }

    // Hover & click handling on the 5 metric cells
    var any_cell_hovered = false;
    var hovered_idx: i64 = -1;
    for i in 0..5 {
        let cell_eid = kui_ui::eid_index(kui_ui::eid_child(base, "ticker-metric"), i);
        if ui.is_hovered(cell_eid) {
            any_cell_hovered = true;
            hovered_idx = i;
        }
        if ui.was_clicked(cell_eid) {
            if st.pinned && st.selected == i {
                st.pinned = false;
                st.selected = -1;
            } else {
                let was_open = st.selected >= 0;
                st.pinned = true;
                st.selected = i;
                if !was_open {
                    st.panel_reveal.reset(0.0);
                    st.panel_reveal.duration(1.0, 0.42, ui.reduced_motion);
                }
                ui.request_animation_frame();
            }
        }
    }
    if any_cell_hovered && !st.pinned && hovered_idx >= 0 && st.selected != hovered_idx {
        let was_open = st.selected >= 0;
        st.selected = hovered_idx;
        if !was_open {
            st.panel_reveal.reset(0.0);
            st.panel_reveal.duration(1.0, 0.42, ui.reduced_motion);
        }
        ui.request_animation_frame();
    }
    if !any_cell_hovered && !ui.is_hovered(strip_eid) && !st.pinned && st.selected >= 0 {
        st.selected = -1;
    }

    let roll_elapsed, roll_act = st.roll_clock.time(0.24, ui.reduced_motion);
    let roll_t = if roll_act { kui_ui::ease(kui_ui::clamp01(roll_elapsed / 0.24)) } else { 1.0 };
    if roll_act { ui.request_animation_frame(); }

    let total_w = min(740.0, max(320.0, ui.viewport_w - 40.0));
    let desktop = total_w >= 540.0;
    let col_est = if desktop { total_w / 5.0 } else { total_w * 0.5 };
    let tight = col_est < 132.0;
    let font_size: f32 = if tight { 15.5 } else { 18.0 };
    let line_h: f32 = if tight { 21.0 } else { 24.0 };
    let cell_px: f32 = if tight { 10.0 } else { 14.0 };
    let label_size: f32 = if tight { 11.0 } else { 12.0 };

    // Header: "Product health" + Pause/Resume button (exact charts.rs header)
    let pause_lbl = if st.paused {
        kui::tr(ui, "Resume stream", "继续数据")
    } else {
        kui::tr(ui, "Pause stream", "暂停数据")
    };
    let header = kui_ui::div(ui)
        .w(total_w)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Product health", "产品概况"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(pause_eid)
                .role(kgpui::Role.Button)
                .aria_label(pause_lbl)
                .tab_index(0)
                .flex_none()
                .h(34.0)
                .px_pad(12.0)
                .rounded(radius)
                .bg(p.panel)
                .hover_bg(p.hover)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .child(kui::glyph_icon(
                    ui,
                    if st.paused { kui::Glyph.Play } else { kui::Glyph.Pause },
                    13.0,
                    p.secondary,
                ))
                .child(
                    kui_ui::text_el(ui, pause_lbl)
                        .text_size(13.0)
                        .font_medium()
                        .whitespace_nowrap()
                        .text_color(p.ink),
                ),
        );

    // Metric cells strip
    var cells_row = kui_ui::div(ui)
        .w_full()
        .flex_row();
    if !desktop { cells_row = cells_row.flex_wrap(); }

    for i in 0..5 {
        let m = ticker_metric_for(ui, i, st.step);
        let cell_eid = kui_ui::eid_index(kui_ui::eid_child(base, "ticker-metric"), i);
        let is_sel = st.selected == i;
        let counter_el = render_clipped_roll(ui, m, font_size, line_h, roll_t, roll_act, p);

        var cell = kui_ui::div(ui)
            .id_u64(cell_eid)
            .role(kgpui::Role.Button)
            .aria_label(m.label)
            .expanded(is_sel)
            .tab_index(0)
            .relative()
            .px_pad(cell_px)
            .pt(10.0)
            .pb(11.0)
            .flex_col()
            .justify_between()
            .gap(6.0)
            .overflow_hidden()
            .cursor_pointer()
            .bg(if is_sel { p.tray } else { kgpui::transparent_black() })
            .hover_bg(p.tray);

        if desktop {
            cell = cell.flex_1().min_w_0();
        } else if i == 4 {
            cell = cell.w_full().min_w_0();
        } else {
            cell = cell.w_pct(0.5).min_w_0();
        }
        if !desktop && (i / 2) < 2 {
            cell = cell.border_b_1().border_color(p.line);
        }
        if !desktop && (i % 2) == 0 && i < 4 {
            cell = cell.border_r_1().border_color(p.line);
        }

        cell = cell
            .child(
                kui_ui::text_el(ui, m.label)
                    .text_size(label_size)
                    .line_height(16.0)
                    .text_color(p.faint)
                    .truncate(),
            )
            .child(counter_el);

        if desktop && i < 4 {
            cell = cell.child(
                kui_ui::div(ui)
                    .absolute()
                    .right(0.0)
                    .top(12.0)
                    .bottom(12.0)
                    .w(1.0)
                    .bg(p.line),
            );
        }
        cells_row = cells_row.child(cell);
    }

    let strip = kui_ui::div(ui)
        .id_u64(strip_eid)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Product health", "产品概况"))
        .w(total_w)
        .rounded(radius)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .overflow_hidden()
        .child(cells_row);

    var shell = kui_ui::div(ui)
        .flex_col()
        .items_center()
        .gap(12.0)
        .child(header)
        .child(strip);

    // Expandable history detail panel positioned under the inspected metric
    let panel_w: f32 = 248.0;
    let desired_x: f32 = if st.selected >= 0 {
        let slot_x = if desktop {
            (st.selected as f32) * (total_w / 5.0)
        } else {
            ((st.selected % 2) as f32) * (total_w * 0.5)
        };
        kui_ui::clampf(slot_x, 0.0, max(0.0, total_w - panel_w))
    } else {
        0.0
    };
    st.panel_x.duration(desired_x, 0.42, ui.reduced_motion);
    let px_off, px_act = st.panel_x.value(ui.reduced_motion);
    let reveal_raw, rev_act = st.panel_reveal.value(ui.reduced_motion);
    let reveal = kui_ui::clamp01(reveal_raw);
    if px_act || rev_act { ui.request_animation_frame(); }

    if st.selected >= 0 && st.selected < 5 {
        let sel_m = ticker_metric_for(ui, st.selected, st.step);
        // Build 14-point recent history window ending at st.step
        var hist: f64[>..] = [];
        let base_step = st.step - 13;
        for k in 0..14 {
            hist.push(metric_value_at(st.selected, base_step + k));
        }
        var lo = hist[0];
        var hi = hist[0];
        for v in hist {
            if v < lo { lo = v; }
            if v > hi { hi = v; }
        }
        let trend_lbl = if hist[hist.len - 1] >= hist[0] {
            kui::tr(ui, "Trending up", "趋势上升")
        } else {
            kui::tr(ui, "Trending down", "趋势下降")
        };
        let low_str = str(kui::tr(ui, "Low", "最低"), " ", format_fixed1(lo));
        let high_str = str(kui::tr(ui, "High", "最高"), " ", format_fixed1(hi));
        let open_ease = kui_ui::ease(reveal);

        let detail = kui_ui::div(ui)
            .w(panel_w)
            .px_pad(14.0)
            .py_pad(12.0)
            .gap(8.0)
            .flex_col()
            .rounded(radius)
            .bg(p.tray)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .opacity(0.01 + 0.99 * open_ease)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, sel_m.caption).text_size(12.0).text_color(p.faint))
                    .child(kui_ui::text_el(ui, trend_lbl).text_size(12.0).text_color(p.secondary)),
            )
            .child(
                kui_ui::text_el(ui, sel_m.label)
                    .text_size(13.5)
                    .font_medium()
                    .text_color(p.ink),
            )
            .child(render_sparkline_canvas(ui, hist, panel_w - 28.0, 56.0, reveal, p.bright))
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(kui_ui::text_el(ui, low_str).text_size(11.5).text_color(p.faint))
                    .child(kui_ui::text_el(ui, high_str).text_size(11.5).text_color(p.faint)),
            );

        shell = shell.child(
            kui_ui::div(ui)
                .w(total_w)
                .pl(px_off)
                .flex_row()
                .child(detail),
        );
    }

    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:metric_ticker");
    let sid_t = kui_ui::eid_hash("demo:metric_ticker:time");
    var st = new("metric-ticker");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.selected = (r.int_val & 15) - 1;
            st.pinned = ((r.int_val >> 4) & 1) != 0;
            st.paused = ((r.int_val >> 5) & 1) != 0;
            st.step = (r.int_val >> 6);
            st.panel_x = r.primary_slide;
            st.panel_reveal = r.secondary_slide;
            st.roll_clock = r.clock;
        }
    }
    {
        let rt .= ui.state_of(sid_t);
        if rt.initialized {
            st.last_step_secs = rt.clock.start_secs;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = ((st.selected + 1) & 15)
            | (if st.pinned { 1 << 4 } else { 0 })
            | (if st.paused { 1 << 5 } else { 0 })
            | (st.step << 6);
        r.primary_slide = st.panel_x;
        r.secondary_slide = st.panel_reveal;
        r.clock = st.roll_clock;
    }
    {
        let rt .= ui.state_of(sid_t);
        rt.initialized = true;
        rt.clock.start_secs = st.last_step_secs;
    }
    el
}
