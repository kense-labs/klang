// Streamgraph — Layered organic stream ribbons on Byron-Wattenberg Wiggle baseline with interactive legend and crosshair tooltip.
// Source-to-source pure-K port of KUI registry/src/components/streamgraph.rs & extra_story/charts.rs.

namespace kui_streamgraph;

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

let GRID: i64 = 97;
let PAD_Y: f32 = 12.0;
let PLOT_H: f32 = 244.0;

enum StreamOffset {
    Wiggle,
    Silhouette,
    Zero,
}

struct StreamLayer {
    id: const u8[:],
    label: const u8[:],
    color: kgpui::Hsla,
}

struct Streamgraph {
    id_str: const u8[:],
    title: const u8[:],
    unit: const u8[:] = "",
    offset: StreamOffset = StreamOffset.Wiggle,
    hidden_mask: i64 = 0,
    pinned_pt: i64 = -1,
    pinned_layer: i64 = -1,
}

fn new(id: const u8[:], title: const u8[:], unit: const u8[:] = "") -> Streamgraph {
    Streamgraph {
        id_str: id,
        title: title,
        unit: unit,
        offset: StreamOffset.Wiggle,
        hidden_mask: 0,
        pinned_pt: -1,
        pinned_layer: -1,
    }
}

fn format_one_dec(v: f32) -> u8[>..] {
    let d10 = round(max(0.0, v) * 10.0) as i64;
    if d10 % 10 == 0 { return str(d10 / 10); }
    str(d10 / 10, ".", d10 % 10)
}

// Fritsch-Carlson monotone cubic resample onto GRID samples.
fn resample_layer(raw: const f32[:]) -> f32[>..] {
    var out: f32[>..] = [];
    if raw.len == 0 {
        for _ in 0..GRID { out.push(0.0); }
        return out;
    }
    if raw.len == 1 {
        for _ in 0..GRID { out.push(raw[0]); }
        return out;
    }
    let last = raw.len - 1;
    var slopes: f32[>..] = [];
    for i in 0..last { slopes.push(raw[i + 1] - raw[i]); }
    var tangents: f32[>..] = [];
    for _ in 0..raw.len { tangents.push(0.0); }
    for i in 1..last {
        let s0 = slopes[i - 1];
        let s1 = slopes[i];
        let sign0: f32 = if s0 > 0.0 { 1.0 } else if s0 < 0.0 { -1.0 } else { 0.0 };
        let sign1: f32 = if s1 > 0.0 { 1.0 } else if s1 < 0.0 { -1.0 } else { 0.0 };
        let combo = sign0 + sign1;
        if combo != 0.0 {
            tangents[i] = combo * min(abs(s0 + s1) * 0.25, min(abs(s0), abs(s1)));
        }
    }
    if last > 1 {
        tangents[0] = (3.0 * slopes[0] - tangents[1]) * 0.5;
        tangents[last] = (3.0 * slopes[last - 1] - tangents[last - 1]) * 0.5;
    } else {
        tangents[0] = slopes[0];
        tangents[1] = slopes[0];
    }

    for k in 0..GRID {
        let at = (k as f32) / (GRID - 1) * last;
        let seg = min(last - 1, floor(at) as i64);
        let t = at - seg;
        let t2 = t * t;
        let t3 = t2 * t;
        let a = raw[seg];
        let b = raw[seg + 1];
        let val = (2.0 * t3 - 3.0 * t2 + 1.0) * a
            + (t3 - 2.0 * t2 + t) * tangents[seg]
            + (-2.0 * t3 + 3.0 * t2) * b
            + (t3 - t2) * tangents[seg + 1];
        out.push(kui_ui::clampf(val, min(a, b), max(a, b)));
    }
    out
}

fn render_stream(
    sg: Streamgraph&,
    ui: kui_ui::Ui&,
    layers: const StreamLayer[:],
    vals_flat: const f32[:], // n_pts * n_layers
    n_pts: i64,
    month_labels: const (const u8[:])[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let base = kui_ui::eid_hash(sg.id_str);
    let plot_id = kui_ui::eid_child(base, "plot");
    let nl = layers.len;

    // Interactive legend: hover highlights layer, click toggles visibility
    var legend_hover: i64 = -1;
    for i in 0..nl {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leg"), i);
        if ui.is_hovered(lid) && (sg.hidden_mask & (1 << i)) == 0 {
            legend_hover = i;
        }
        if ui.was_clicked(lid) {
            let bit: i64 = 1 << i;
            let is_off = (sg.hidden_mask & bit) != 0;
            if is_off {
                sg.hidden_mask = sg.hidden_mask & (~bit);
            } else {
                var vis_cnt: i64 = 0;
                for j in 0..nl { if (sg.hidden_mask & (1 << j)) == 0 { vis_cnt += 1; } }
                if vis_cnt > 1 {
                    sg.hidden_mask = sg.hidden_mask | bit;
                }
            }
        }
    }

    // Stack order: center-out alternating for Wiggle/Silhouette (matching upstream `stack_order`)
    var stack: i64[>..] = [];
    if sg.offset == StreamOffset.Zero {
        for i in 0..nl { stack.push(i); }
    } else {
        // 4 layers -> [2, 0, 1, 3]
        var front: i64[>..] = [];
        var back: i64[>..] = [];
        for i in 0..nl {
            if i == 0 || (i % 2) == 1 { back.push(i); }
            else { front.push(i); }
        }
        var fi = front.len - 1;
        while fi >= 0 { stack.push(front[fi]); fi -= 1; }
        for b in back { stack.push(b); }
    }

    // Resample each layer onto GRID
    var resampled: f32[>..] = []; // nl * GRID
    for li in 0..nl {
        let visible = (sg.hidden_mask & (1 << li)) == 0;
        if visible {
            var raw: f32[>..] = [];
            for pt in 0..n_pts {
                raw.push(max(0.0, vals_flat[pt * nl + li]));
            }
            let curve = resample_layer(raw);
            for v in curve { resampled.push(v); }
        } else {
            for _ in 0..GRID { resampled.push(0.0); }
        }
    }

    // Byron-Wattenberg Wiggle baseline with least-squares drift removal
    var g: f32[>..] = [];
    var totals: f32[>..] = [];
    for j in 0..GRID {
        g.push(0.0);
        var s: f32 = 0.0;
        for li in 0..nl { s += resampled[li * GRID + j]; }
        totals.push(s);
    }
    if sg.offset == StreamOffset.Silhouette {
        for j in 0..GRID { g[j] = -totals[j] * 0.5; }
    } else if sg.offset == StreamOffset.Wiggle {
        for j in 1..GRID {
            var s1: f32 = 0.0;
            var s2: f32 = 0.0;
            var below: f32 = 0.0;
            for si in 0..stack.len {
                let li = stack[si];
                let cur = resampled[li * GRID + j];
                let prev = resampled[li * GRID + (j - 1)];
                let change = cur - prev;
                s1 += cur;
                s2 += (below + change * 0.5) * cur;
                below += change;
            }
            g[j] = g[j - 1] - (if s1 > 0.0001 { s2 / s1 } else { 0.0 });
        }
        // Subtract least-squares trend through center of stream
        let mx: f32 = (GRID - 1) * 0.5;
        var my: f32 = 0.0;
        for j in 0..GRID { my += g[j] + totals[j] * 0.5; }
        my /= GRID;
        var num: f32 = 0.0;
        var den: f32 = 0.0;
        for j in 0..GRID {
            let c = g[j] + totals[j] * 0.5;
            let dx = j - mx;
            num += dx * (c - my);
            den += dx * dx;
        }
        let slope = if den > 0.0001 { num / den } else { 0.0 };
        for j in 0..GRID {
            g[j] = g[j] - (my + slope * (j - mx));
        }
    }

    // Compute lower & upper envelopes per layer
    var lower: f32[>..] = [];
    var upper: f32[>..] = [];
    for _ in 0..(nl * GRID) { lower.push(0.0); upper.push(0.0); }
    var running: f32[>..] = [];
    for v in g { running.push(v); }
    for si in 0..stack.len {
        let li = stack[si];
        for j in 0..GRID {
            lower[li * GRID + j] = running[j];
            running[j] += resampled[li * GRID + j];
            upper[li * GRID + j] = running[j];
        }
    }

    var lo: f32 = 1e30;
    var hi: f32 = -1e30;
    for j in 0..GRID {
        if g[j] < lo { lo = g[j]; }
        if running[j] > hi { hi = running[j]; }
    }
    if hi - lo < 0.001 { lo = -1.0; hi = 1.0; }
    let span = hi - lo;

    let plot_w: f32 = 540.0;
    // Pointer hit test for point index & hovered layer
    var hover_pt: i64 = -1;
    var hover_layer: i64 = -1;
    let pb_bounds = ui.bounds_of(plot_id);
    if n_pts > 0 && pb_bounds.size.width > 10.0 && (ui.is_hovered(plot_id) || ui.was_clicked(plot_id)) {
        let lx = ui.mouse_pos.x - pb_bounds.origin.x;
        let ly = ui.mouse_pos.y - pb_bounds.origin.y;
        if lx >= 0.0 && lx <= plot_w && ly >= 0.0 && ly <= PLOT_H {
            let share = kui_ui::clamp01(lx / plot_w);
            let gj = min(GRID - 1, max(0, round(share * (GRID - 1)) as i64));
            let pt_i = min(n_pts - 1, max(0, round(share * (n_pts - 1)) as i64));
            for li in 0..nl {
                if (sg.hidden_mask & (1 << li)) != 0 { continue; }
                let top_y = PAD_Y + (1.0 - (upper[li * GRID + gj] - lo) / span) * (PLOT_H - PAD_Y * 2.0);
                let bot_y = PAD_Y + (1.0 - (lower[li * GRID + gj] - lo) / span) * (PLOT_H - PAD_Y * 2.0);
                if ly >= top_y - 1.5 && ly <= bot_y + 1.5 {
                    hover_layer = li;
                }
            }
            if ui.was_clicked(plot_id) {
                sg.pinned_pt = if sg.pinned_pt == pt_i { -1 } else { pt_i };
                sg.pinned_layer = if sg.pinned_pt >= 0 { hover_layer } else { -1 };
            } else {
                hover_pt = pt_i;
            }
        }
    }

    let reading_pt = if hover_pt >= 0 { hover_pt } else { sg.pinned_pt };
    let display_layer = if hover_layer >= 0 { hover_layer } else if legend_hover >= 0 { legend_hover } else { sg.pinned_layer };

    // Paint vector ribbons + 2px panel separation strokes + crosshair
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for si in 0..stack.len {
        let li = stack[si];
        if (sg.hidden_mask & (1 << li)) != 0 { continue; }
        let dim = display_layer >= 0 && display_layer != li;
        let alpha: f32 = if display_layer == li { 1.0 } else if dim { 0.28 } else { 0.84 };

        pb.reset();
        for j in 0..GRID {
            let x = (j as f32) / (GRID - 1) * plot_w;
            let y = PAD_Y + (1.0 - (upper[li * GRID + j] - lo) / span) * (PLOT_H - PAD_Y * 2.0);
            if j == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
        }
        var rj = GRID - 1;
        while rj >= 0 {
            let x = (rj as f32) / (GRID - 1) * plot_w;
            let y = PAD_Y + (1.0 - (lower[li * GRID + rj] - lo) / span) * (PLOT_H - PAD_Y * 2.0);
            pb.line_to(kui_ui::point(x, y));
            rj -= 1;
        }
        pb.close();
        pb.fill_into(dl, layers[li].color.opacity(alpha));

        // 2px surface separation stroke along top & bottom edges
        pb.reset();
        for j in 0..GRID {
            let x = (j as f32) / (GRID - 1) * plot_w;
            let y = PAD_Y + (1.0 - (upper[li * GRID + j] - lo) / span) * (PLOT_H - PAD_Y * 2.0);
            if j == 0 { pb.move_to(kui_ui::point(x, y)); } else { pb.line_to(kui_ui::point(x, y)); }
        }
        pb.stroke_into(dl, 2.0, p.panel, false);
    }

    if reading_pt >= 0 && reading_pt < n_pts {
        let cx = if n_pts > 1 { (reading_pt as f32) / (n_pts - 1) * plot_w } else { plot_w * 0.5 };
        pb.reset();
        pb.move_to(kui_ui::point(cx, 0.0));
        pb.line_to(kui_ui::point(cx, PLOT_H));
        pb.stroke_into(dl, 1.1, p.ink.opacity(0.50), false);
    }

    var graph = kui_ui::div(ui)
        .id_u64(plot_id)
        .role(kgpui::Role.Figure)
        .aria_label(sg.title)
        .tab_index(0)
        .relative()
        .w(plot_w)
        .h(PLOT_H)
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, plot_w, PLOT_H, dl.vertices));

    // Direct layer labels at each layer's widest point
    for li in 0..nl {
        if (sg.hidden_mask & (1 << li)) != 0 { continue; }
        var best_j: i64 = 6;
        var best_w: f32 = -1.0;
        for j in 6..(GRID - 6) {
            let w_j = upper[li * GRID + j] - lower[li * GRID + j];
            if w_j > best_w { best_w = w_j; best_j = j; }
        }
        let thick_px = (best_w / span) * (PLOT_H - PAD_Y * 2.0);
        if thick_px >= 20.0 {
            let lx = (best_j as f32) / (GRID - 1) * plot_w;
            let mid_v = (upper[li * GRID + best_j] + lower[li * GRID + best_j]) * 0.5;
            let ly = PAD_Y + (1.0 - (mid_v - lo) / span) * (PLOT_H - PAD_Y * 2.0);
            let dim = display_layer >= 0 && display_layer != li;
            graph = graph.child(
                kui_ui::div(ui)
                    .absolute()
                    .left(max(6.0, min(plot_w - 86.0, lx - 40.0)))
                    .top(max(4.0, min(PLOT_H - 22.0, ly - 10.0)))
                    .px_pad(6.0)
                    .py_pad(1.0)
                    .rounded(4.0)
                    .bg(p.panel.opacity(0.74))
                    .opacity(if dim { 0.35 } else { 1.0 })
                    .child(kui_ui::text_el(ui, layers[li].label).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap()),
            );
        }
    }

    // Floating multi-layer inspection tooltip
    if reading_pt >= 0 && reading_pt < n_pts {
        let cx = if n_pts > 1 { (reading_pt as f32) / (n_pts - 1) * plot_w } else { plot_w * 0.5 };
        let tip_w: f32 = 178.0;
        let tip_left = if cx + 14.0 + tip_w <= plot_w { cx + 14.0 } else { max(4.0, cx - 14.0 - tip_w) };
        var tip = kui_ui::div(ui)
            .absolute()
            .left(tip_left)
            .top(18.0)
            .w(tip_w)
            .px_pad(12.0)
            .py_pad(9.0)
            .rounded(12.0)
            .bg(p.tray)
            .border_1()
            .border_color(p.line)
            .shadow_lg()
            .flex_col()
            .gap(4.0)
            .child(kui_ui::text_el(ui, str(kui::tr(ui, "Week ", "周 "), reading_pt + 1)).text_size(12.0).text_color(p.secondary).whitespace_nowrap());

        var ri = stack.len - 1;
        while ri >= 0 {
            let li = stack[ri];
            if (sg.hidden_mask & (1 << li)) == 0 {
                let v = vals_flat[reading_pt * nl + li];
                let dim = display_layer >= 0 && display_layer != li;
                tip = tip.child(
                    kui_ui::div(ui)
                        .w_full()
                        .opacity(if dim { 0.45 } else { 1.0 })
                        .flex_row()
                        .items_center()
                        .gap(7.0)
                        .child(kui_ui::div(ui).w(10.0).h(2.5).rounded(2.0).bg(layers[li].color).flex_none())
                        .child(kui_ui::text_el(ui, layers[li].label).flex_1().min_w(0.0).text_size(12.5).text_color(if display_layer == li { p.ink } else { p.secondary }).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, str(format_one_dec(v), " ", sg.unit)).flex_none().text_size(12.5).font_medium().font_mono().text_color(p.ink).whitespace_nowrap()),
                );
            }
            ri -= 1;
        }
        graph = graph.child(tip);
    }

    // Time axis labels (Mar, Apr, May, Jun)
    var axis_row = kui_ui::div(ui).w(plot_w).h(22.0).flex_row().items_center().justify_between().px_pad(4.0);
    for m in month_labels {
        axis_row = axis_row.child(kui_ui::text_el(ui, m).text_size(11.5).text_color(p.faint).whitespace_nowrap());
    }

    // Legend pills
    var legend = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
    for li in 0..nl {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leg"), li);
        let is_off = (sg.hidden_mask & (1 << li)) != 0;
        let focused = display_layer == li;
        let dim = display_layer >= 0 && !focused;
        legend = legend.child(
            kui_ui::div(ui)
                .id_u64(lid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_none()
                .h(30.0)
                .px_pad(9.0)
                .rounded(rad)
                .bg(if focused { p.ink.opacity(0.06) } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .opacity(if dim { 0.52 } else if is_off { 0.45 } else { 1.0 })
                .flex_row()
                .items_center()
                .gap(7.0)
                .cursor_pointer()
                .child(kui_ui::div(ui).size(if is_off { 6.0 } else { 10.0 }).rounded(3.0).bg(layers[li].color.opacity(if is_off { 0.35 } else { 1.0 })).flex_none())
                .child(kui_ui::text_el(ui, layers[li].label).text_size(13.0).text_color(if is_off { p.faint } else if focused { p.ink } else { p.secondary }).whitespace_nowrap()),
        );
    }

    let hint_str: u8[>..] = if reading_pt >= 0 && reading_pt < n_pts {
        var tot_pt: f32 = 0.0;
        for li in 0..nl {
            if (sg.hidden_mask & (1 << li)) == 0 { tot_pt += vals_flat[reading_pt * nl + li]; }
        }
        str(kui::tr(ui, "Week ", "周 "), reading_pt + 1, " · ", format_one_dec(tot_pt), " ", sg.unit)
    } else {
        str(kui::tr(ui, "Select a point to inspect", "选择数据点查看"))
    };

    kui_ui::div(ui)
        .w_full()
        .max_w(plot_w + 40.0)
        .p(18.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(14.0)
        .child(kui_ui::text_el(ui, sg.title).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(legend)
        .child(
            kui_ui::div(ui)
                .w_full()
                .overflow_x_scroll()
                .flex_col()
                .gap(4.0)
                .child(graph)
                .child(axis_row),
        )
        .child(kui_ui::text_el(ui, hint_str).text_size(12.0).text_color(p.faint).whitespace_nowrap())
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:streamgraph");
    var sg = new(
        "streamgraph-demo",
        kui::tr(ui, "Support tickets by topic", "各主题工单量"),
        kui::tr(ui, "tickets", "单"),
    );
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            sg.hidden_mask = r.int_val & 15;
            sg.pinned_pt = ((r.int_val >> 4) & 31) - 1;
            sg.pinned_layer = ((r.int_val >> 9) & 7) - 1;
        }
    }

    let layers: StreamLayer[4] = [
        StreamLayer { id: "bugs", label: kui::tr(ui, "Bugs", "缺陷"), color: kui_ui::rgb(0x55adff) },
        StreamLayer { id: "billing", label: kui::tr(ui, "Billing", "账单"), color: kui_ui::rgb(0x9c37be) },
        StreamLayer { id: "onboarding", label: kui::tr(ui, "Onboarding", "新手引导"), color: kui_ui::rgb(0xe66e00) },
        StreamLayer { id: "account", label: kui::tr(ui, "Account", "账户"), color: kui_ui::rgb(0x00a861) },
    ];
    let months: (const u8[:])[4] = [
        kui::tr(ui, "Mar", "3月"),
        kui::tr(ui, "Apr", "4月"),
        kui::tr(ui, "May", "5月"),
        kui::tr(ui, "Jun", "6月"),
    ];

    var vals: f32[>..] = [];
    for week in 0..12 {
        for layer in 0..4 {
            let ang = sin((week * 0.55 + layer * 1.2) as f32);
            let v: f32 = 14.0 + layer * 3.0 + ang * 7.0 + week * (layer + 1) * 0.25;
            vals.push(v);
        }
    }

    let el = render_stream(sg, ui, layers, vals, 12, months);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (sg.hidden_mask & 15) | (((sg.pinned_pt + 1) & 31) << 4) | (((sg.pinned_layer + 1) & 7) << 9);
    }
    el
}
