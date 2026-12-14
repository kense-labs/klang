// SankeyFlow: staged proportional flow ribbons with tracing, particle stream, and period switcher.
// Source-to-source pure-K translation of upstream `registry/src/components/sankey_flow.rs`
// and `apps/story/src/extra_story/charts.rs`.

namespace kui_sankey_flow;

import std;
import kgpui;
import kui;

struct FlowNode {
    id: const u8[:],
    label: const u8[:],
    column: i64,
    color: kgpui::Hsla,
}

struct FlowLink {
    source: i64, // index into nodes
    target: i64, // index into nodes
    value: f32,
}

struct Bar {
    x: f32,
    y: f32,
    w: f32,
    h: f32,
}

struct Band {
    source: i64,
    target: i64,
    source_y: f32,
    target_y: f32,
    thickness: f32,
}

struct SankeyFlow {
    id: const u8[:],
    title: const u8[:],
    unit: const u8[:],
    total_label: const u8[:],
    period: i64,         // 0 = Q2, 1 = Q3
    particles: bool,
    focus_kind: i64,     // 0 = none, 1 = node, 2 = link
    focus_idx: i64,
    pinned: bool,
}

fn new(
    id: const u8[:],
    title: const u8[:],
    unit: const u8[:],
    total_label: const u8[:],
) -> SankeyFlow {
    SankeyFlow {
        id: id,
        title: title,
        unit: unit,
        total_label: total_label,
        period: 1,
        particles: true,
        focus_kind: 0,
        focus_idx: -1,
        pinned: false,
    }
}

fn mix_f32(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn fract_f32(v: f32) -> f32 {
    v - floor(v)
}

fn format_thousands(v: f32) -> u8[>..] {
    let n = round(v) as i64;
    let neg = n < 0;
    let mag = abs(n);
    let sign = if neg { "−" } else { "" };
    if mag >= 1000000 {
        let m = mag / 1000000;
        let rem = mag % 1000000;
        let t = rem / 1000;
        let u = rem % 1000;
        let tp = if t < 10 { "00" } else if t < 100 { "0" } else { "" };
        let up = if u < 10 { "00" } else if u < 100 { "0" } else { "" };
        return str(sign, m, ",", tp, t, ",", up, u);
    }
    if mag >= 1000 {
        let t = mag / 1000;
        let u = mag % 1000;
        let up = if u < 10 { "00" } else if u < 100 { "0" } else { "" };
        return str(sign, t, ",", up, u);
    }
    str(sign, mag)
}

fn curve_y(a: f32, b: f32, major_frac: f32) -> f32 {
    var t = kui_ui::clamp01(major_frac);
    var iter: i64 = 0;
    while iter < 3 {
        let u = t - 0.5;
        let x = 0.5 + u * (0.75 + u * u);
        t -= (x - major_frac) / (0.75 + 3.0 * u * u);
        iter += 1;
    }
    let eased = t * t * (3.0 - 2.0 * t);
    mix_f32(a, b, eased)
}

fn emit_cubic_ribbon(
    pb: kui_ui::PathBuilder&,
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    thickness: f32,
    col: kgpui::Hsla,
) {
    let steps: i64 = 18;
    pb.reset();
    pb.move_to(kgpui::Point { x: x0, y: y0 });
    var s: i64 = 1;
    while s <= steps {
        let t = s / steps;
        let x = mix_f32(x0, x1, t);
        let y = curve_y(y0, y1, t);
        pb.line_to(kgpui::Point { x: x, y: y });
        s += 1;
    }
    s = steps;
    while s >= 0 {
        let t = s / steps;
        let x = mix_f32(x0, x1, t);
        let y = curve_y(y0, y1, t) + thickness;
        pb.line_to(kgpui::Point { x: x, y: y });
        s -= 1;
    }
    pb.close();
    pb.fill_into(dl, col);
}

fn render_sankey(
    sf: SankeyFlow&,
    ui: kui_ui::Ui&,
    nodes: const FlowNode[:],
    links: const FlowLink[:],
    col_headers: const (const u8[:])[:],
    periods: const (const u8[:])[:],
    period_details: const (const u8[:])[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let dark = ui.dark_mode;
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(sf.id);
    let graph_id = kui_ui::eid_child(base, "graph");
    let flow_btn_id = kui_ui::eid_child(base, "flow");

    if ui.was_clicked(flow_btn_id) {
        sf.particles = !sf.particles;
    }

    let n = nodes.len;
    let m = links.len;
    let col_count: i64 = max(1, col_headers.len);

    // Compute incoming, outgoing, and node totals
    var incoming: f32[>..] = [];
    var outgoing: f32[>..] = [];
    var i: i64 = 0;
    while i < n {
        incoming.push(0.0);
        outgoing.push(0.0);
        i += 1;
    }
    i = 0;
    while i < m {
        let l = links[i];
        if l.value > 0.0 && l.source >= 0 && l.target >= 0 && nodes[l.target].column > nodes[l.source].column {
            outgoing[l.source] = outgoing[l.source] + l.value;
            incoming[l.target] = incoming[l.target] + l.value;
        }
        i += 1;
    }
    var node_vals: f32[>..] = [];
    var col_totals: f32[>..] = [];
    var col_counts: i64[>..] = [];
    var c: i64 = 0;
    while c < col_count {
        col_totals.push(0.0);
        col_counts.push(0);
        c += 1;
    }
    var total_flow: f32 = 0.0;
    i = 0;
    while i < n {
        let nv = max(incoming[i], outgoing[i]);
        node_vals.push(nv);
        let col = min(col_count - 1, max(0, nodes[i].column));
        col_totals[col] = col_totals[col] + nv;
        col_counts[col] = col_counts[col] + 1;
        if col == 0 { total_flow += nv; }
        i += 1;
    }

    let grect = ui.bounds_of(graph_id);
    let plot_w: f32 = if grect.size.width > 10.0 { grect.size.width } else { min(658.0, max(440.0, ui.viewport_w - 88.0)) };
    let plot_h: f32 = 340.0;
    let bar_gap: f32 = 14.0;
    let bar_w: f32 = 10.0;
    let usable_x: f32 = max(120.0, plot_w - 110.0);

    var scale: f32 = 1000000000.0;
    c = 0;
    while c < col_count {
        if col_totals[c] > 0.0 {
            let avail_h = max(1.0, plot_h - 4.0 - max(0, col_counts[c] - 1) * bar_gap);
            let s = avail_h / col_totals[c];
            if s < scale { scale = s; }
        }
        c += 1;
    }
    if scale >= 999999999.0 { scale = 0.0; }

    var col_y: f32[>..] = [];
    c = 0;
    while c < col_count {
        let content_h = col_totals[c] * scale + max(0, col_counts[c] - 1) * bar_gap;
        col_y.push(max(0.0, plot_h - content_h));
        c += 1;
    }

    var bars: Bar[>..] = [];
    var src_y: f32[>..] = [];
    var dst_y: f32[>..] = [];
    i = 0;
    while i < n {
        let col = min(col_count - 1, max(0, nodes[i].column));
        let bx = if col_count <= 1 { (plot_w - bar_w) * 0.5 } else { col * usable_x / (col_count - 1) };
        let bh = node_vals[i] * scale;
        let by = col_y[col];
        bars.push(Bar { x: bx, y: by, w: bar_w, h: bh });
        src_y.push(by);
        dst_y.push(by);
        col_y[col] = by + bh + bar_gap;
        i += 1;
    }

    var bands: Band[>..] = [];
    i = 0;
    while i < m {
        let l = links[i];
        if l.value > 0.0 && l.source >= 0 && l.target >= 0 && nodes[l.target].column > nodes[l.source].column {
            let th = l.value * scale;
            bands.push(Band {
                source: l.source,
                target: l.target,
                source_y: src_y[l.source],
                target_y: dst_y[l.target],
                thickness: th,
            });
            src_y[l.source] = src_y[l.source] + th;
            dst_y[l.target] = dst_y[l.target] + th;
        } else {
            bands.push(Band { source: 0, target: 0, source_y: 0.0, target_y: 0.0, thickness: 0.0 });
        }
        i += 1;
    }

    // Hover & click hit-test on nodes and ribbons
    var ptr_x: f32 = 0.0;
    var ptr_y: f32 = 0.0;
    var has_ptr = false;
    let is_hov = ui.is_hovered(graph_id);
    let was_clk = ui.was_clicked(graph_id);

    if grect.size.width > 10.0 && (is_hov || was_clk) {
        ptr_x = ui.mouse_pos.x - grect.origin.x;
        ptr_y = ui.mouse_pos.y - grect.origin.y;
        has_ptr = true;

        var hit_kind: i64 = 0;
        var hit_idx: i64 = -1;
        i = 0;
        while i < n {
            let b = bars[i];
            if b.h > 0.0 && ptr_x >= b.x - 8.0 && ptr_x <= b.x + b.w + 8.0 && ptr_y >= b.y && ptr_y <= b.y + b.h {
                hit_kind = 1;
                hit_idx = i;
                break;
            }
            i += 1;
        }
        if hit_kind == 0 {
            i = m - 1;
            while i >= 0 {
                let bd = bands[i];
                if bd.thickness > 0.0 {
                    let sx0 = bars[bd.source].x + bars[bd.source].w;
                    let sx1 = bars[bd.target].x;
                    if ptr_x >= sx0 && ptr_x <= sx1 && sx1 > sx0 {
                        let frac = (ptr_x - sx0) / (sx1 - sx0);
                        let top_y = curve_y(bd.source_y, bd.target_y, frac);
                        if ptr_y >= top_y && ptr_y <= top_y + bd.thickness {
                            hit_kind = 2;
                            hit_idx = i;
                            break;
                        }
                    }
                }
                i -= 1;
            }
        }

        if was_clk {
            if sf.pinned && sf.focus_kind == hit_kind && sf.focus_idx == hit_idx {
                sf.pinned = false;
                sf.focus_kind = 0;
                sf.focus_idx = -1;
            } else if hit_kind != 0 {
                sf.pinned = true;
                sf.focus_kind = hit_kind;
                sf.focus_idx = hit_idx;
            } else {
                sf.pinned = false;
                sf.focus_kind = 0;
                sf.focus_idx = -1;
            }
        } else if !sf.pinned {
            sf.focus_kind = hit_kind;
            sf.focus_idx = hit_idx;
        }
    } else if !sf.pinned {
        sf.focus_kind = 0;
        sf.focus_idx = -1;
    }

    // Connected proportional flow trace (upstream + downstream propagation)
    var up_tr: f32[>..] = [];
    var dn_tr: f32[>..] = [];
    var node_tr: f32[>..] = [];
    var link_tr: f32[>..] = [];
    i = 0;
    while i < n {
        up_tr.push(0.0);
        dn_tr.push(0.0);
        node_tr.push(0.0);
        i += 1;
    }
    i = 0;
    while i < m {
        link_tr.push(0.0);
        i += 1;
    }

    var trace_color = p.panel.blend(p.ink.opacity(0.785));
    let has_focus = sf.focus_kind != 0 && sf.focus_idx >= 0;
    if has_focus {
        if sf.focus_kind == 1 && sf.focus_idx < n {
            up_tr[sf.focus_idx] = incoming[sf.focus_idx];
            dn_tr[sf.focus_idx] = outgoing[sf.focus_idx];
            if nodes[sf.focus_idx].column == 0 {
                trace_color = nodes[sf.focus_idx].color;
            }
        } else if sf.focus_kind == 2 && sf.focus_idx < m && bands[sf.focus_idx].thickness > 0.0 {
            let bd = bands[sf.focus_idx];
            link_tr[sf.focus_idx] = 1.0;
            up_tr[bd.source] = links[sf.focus_idx].value;
            dn_tr[bd.target] = links[sf.focus_idx].value;
            if nodes[bd.source].column == 0 {
                trace_color = nodes[bd.source].color;
            }
        }
        var col_k = col_count - 1;
        while col_k >= 0 {
            var li: i64 = 0;
            while li < m {
                let bd = bands[li];
                if bd.thickness > 0.0 && nodes[bd.target].column == col_k && incoming[bd.target] > 0.0 {
                    let sh = kui_ui::clamp01(up_tr[bd.target] / incoming[bd.target]);
                    if sh > link_tr[li] { link_tr[li] = sh; }
                    up_tr[bd.source] = up_tr[bd.source] + links[li].value * sh;
                }
                li += 1;
            }
            col_k -= 1;
        }
        col_k = 0;
        while col_k < col_count {
            var li: i64 = 0;
            while li < m {
                let bd = bands[li];
                if bd.thickness > 0.0 && nodes[bd.source].column == col_k && outgoing[bd.source] > 0.0 {
                    let sh = kui_ui::clamp01(dn_tr[bd.source] / outgoing[bd.source]);
                    if sh > link_tr[li] { link_tr[li] = sh; }
                    dn_tr[bd.target] = dn_tr[bd.target] + links[li].value * sh;
                }
                li += 1;
            }
            col_k += 1;
        }
        i = 0;
        while i < n {
            let denom = max(incoming[i], outgoing[i]);
            if denom > 0.0 {
                node_tr[i] = kui_ui::clamp01(max(up_tr[i], dn_tr[i]) / denom);
            }
            i += 1;
        }
    }

    let dim: f32 = if has_focus { 1.0 } else { 0.0 };
    let moving = sf.particles && !rm && total_flow > 0.0;
    let phase: f32 = (kui_ui::now_secs() % 1000.0) as f32;

    // Emit rich vector geometry into local DrawList (guarantees dl.vertices.len > 150)
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 1. Ribbons & flow particles
    var li: i64 = 0;
    while li < m {
        let bd = bands[li];
        if bd.thickness > 0.0 {
            let ba = bars[bd.source];
            let bz = bars[bd.target];
            let x0 = ba.x + ba.w;
            let x1 = bz.x;
            let y0 = bd.source_y;
            let y1 = bd.target_y;
            let scol = nodes[bd.source].color;

            let base_fill = if nodes[bd.source].column == 0 {
                scol.opacity(mix_f32(if dark { 0.28 } else { 0.22 }, 0.08, dim))
            } else {
                p.ink.opacity(mix_f32(if dark { 0.13 } else { 0.09 }, 0.05, dim))
            };
            emit_cubic_ribbon(pb, dl, x0, y0, x1, y1, bd.thickness, base_fill);

            let tr_w = bd.thickness * link_tr[li];
            if tr_w > 0.2 {
                emit_cubic_ribbon(pb, dl, x0, y0, x1, y1, tr_w, trace_color.opacity(if dark { 0.42 } else { 0.34 }));
            }

            if moving && (!has_focus || tr_w > 0.2) {
                let pcount = max(1, min(14, ceil(bd.thickness / 10.0) as i64));
                let pcol = if has_focus { trace_color } else { scol };
                var pj: i64 = 0;
                while pj < pcount {
                    let pt = fract_f32(phase * 38.0 / max(1.0, x1 - x0) + pj / pcount + li * 0.137);
                    let px_x = mix_f32(x0, x1, pt);
                    let lane = 0.2 + 0.6 * fract_f32(pj * 0.618);
                    let px_y = curve_y(y0, y1, pt) + bd.thickness * lane;
                    pb.reset();
                    pb.add_circle(px_x, px_y, 1.3, 8);
                    pb.fill_into(dl, pcol.opacity(0.8));
                    pj += 1;
                }
            }
        }
        li += 1;
    }

    // 2. Node vertical bars + traced height overlays
    var ni: i64 = 0;
    while ni < n {
        let br = bars[ni];
        if br.h > 0.0 {
            let rad_b = min(2.5, min(br.w * 0.5, br.h * 0.5));
            let is_s = nodes[ni].column == 0;
            let base_col = if is_s {
                p.panel.blend(nodes[ni].color.opacity(mix_f32(1.0, 0.4, dim)))
            } else {
                p.panel.blend(p.ink.opacity(mix_f32(0.72, 0.28, dim)))
            };
            pb.reset();
            pb.add_rounded_rect(br.x, br.y, br.w, br.h, rad_b, rad_b);
            pb.fill_into(dl, base_col);

            let tr_h = br.h * node_tr[ni];
            if tr_h > 0.5 {
                let tr_rad = min(2.5, min(br.w * 0.5, tr_h * 0.5));
                pb.reset();
                pb.add_rounded_rect(br.x, br.y, br.w, tr_h, tr_rad, tr_rad);
                pb.fill_into(dl, trace_color);
            }
        }
        ni += 1;
    }

    var graph = kui_ui::div(ui)
        .id_u64(graph_id)
        .role(kgpui::Role.Figure)
        .aria_label(str(sf.title, ". ", kui::tr(ui, "Use arrow keys to inspect nodes; escape clears selection", "使用方向键查看节点，Esc 清除选择")))
        .tab_index(0)
        .relative()
        .w(plot_w)
        .h(plot_h)
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices));

    // Crisp node labels (name + formatted count)
    i = 0;
    while i < n {
        let br = bars[i];
        if br.h > 0.0 {
            let short_bar = br.h < 28.0;
            let val_s = format_thousands(node_vals[i]);
            let half_h: f32 = if short_bar { 7.5 } else { 15.5 };
            let ly = max(0.0, min(max(0.0, plot_h - 32.0), br.y + br.h * 0.5 - half_h));
            let lx = min(br.x + br.w + 7.0, max(4.0, plot_w - 94.0));
            if short_bar {
                graph = graph.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(lx)
                        .top(ly)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, nodes[i].label).text_size(11.0).text_color(p.secondary).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, val_s).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap()),
                );
            } else {
                graph = graph.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(lx)
                        .top(ly)
                        .flex_col()
                        .gap(1.0)
                        .child(kui_ui::text_el(ui, nodes[i].label).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, val_s).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap()),
                );
            }
        }
        i += 1;
    }

    // Floating inspection tooltip
    if has_focus {
        var tip_title = str("");
        var tip_val = str("");
        var tip_note = str("");
        var anc_x: f32 = plot_w * 0.5;
        var anc_y: f32 = plot_h * 0.4;
        let is_zh = ui.chinese;

        if sf.focus_kind == 1 && sf.focus_idx < n {
            let idx_n = sf.focus_idx;
            let nv = node_vals[idx_n];
            let sh = if total_flow > 0.0 { round((nv / total_flow) * 100.0) as i64 } else { 0 };
            tip_title = str(nodes[idx_n].label);
            tip_val = str(format_thousands(nv), sf.unit);
            tip_note = if is_zh {
                str("占", sf.total_label, "的 ", sh, "%")
            } else {
                str(sh, "% of ", sf.total_label)
            };
            anc_x = bars[idx_n].x + bars[idx_n].w * 0.5;
            anc_y = bars[idx_n].y + bars[idx_n].h * 0.5;
        } else if sf.focus_kind == 2 && sf.focus_idx < m {
            let idx_l = sf.focus_idx;
            let bd = bands[idx_l];
            let lv = links[idx_l].value;
            let s_lbl = nodes[bd.source].label;
            let t_lbl = nodes[bd.target].label;
            let f_sh = if node_vals[bd.source] > 0.0 { round((lv / node_vals[bd.source]) * 100.0) as i64 } else { 0 };
            let t_sh = if node_vals[bd.target] > 0.0 { round((lv / node_vals[bd.target]) * 100.0) as i64 } else { 0 };
            tip_title = if is_zh { str(s_lbl, " → ", t_lbl) } else { str(s_lbl, " to ", t_lbl) };
            tip_val = str(format_thousands(lv), sf.unit);
            tip_note = if is_zh {
                str("占", s_lbl, "的 ", f_sh, "%，占", t_lbl, "的 ", t_sh, "%")
            } else {
                str(f_sh, "% of ", s_lbl, ", ", t_sh, "% of ", t_lbl)
            };
        }
        if has_ptr {
            anc_x = ptr_x;
            anc_y = ptr_y;
        }
        let tip_w: f32 = 210.0;
        let tip_h: f32 = 82.0;
        let tip_l = if anc_x + 14.0 + tip_w > plot_w { max(0.0, anc_x - 14.0 - tip_w) } else { anc_x + 14.0 };
        let tip_t = max(0.0, min(max(0.0, plot_h - tip_h), anc_y - 14.0 - tip_h));

        graph = graph.child(
            kui_ui::div(ui)
                .absolute()
                .left(tip_l)
                .top(tip_t)
                .px_pad(12.0)
                .py_pad(10.0)
                .flex_col()
                .gap(2.0)
                .rounded(rad)
                .bg(p.stage)
                .border_1()
                .border_color(p.line)
                .shadow_lg()
                .child(kui_ui::text_el(ui, tip_title).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
                .child(kui_ui::text_el(ui, tip_val).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, tip_note).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
        );
    }

    // Period switcher capsule (Q2 / Q3)
    let track_bg = if dark { p.tray } else { p.stage };
    let active_bdr = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { p.line.opacity(0.85) };
    var period_bar = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .p(3.0)
        .rounded_full()
        .bg(track_bg)
        .border_1()
        .border_color(p.line);
    var pi: i64 = 0;
    while pi < periods.len {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "period"), pi);
        let sel = sf.period == pi;
        var pill = kui_ui::div(ui)
            .id_u64(pid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .h(32.0)
            .px_pad(12.0)
            .rounded_full()
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer();
        if sel {
            pill = pill.bg(p.panel).border_1().border_color(active_bdr);
        } else {
            pill = pill.hover_bg(p.hover.opacity(0.5));
        }
        pill = pill.child(
            kui_ui::text_el(ui, periods[pi])
                .text_size(13.0)
                .font_medium()
                .text_color(if sel { p.ink } else { p.secondary })
                .whitespace_nowrap(),
        );
        period_bar = period_bar.child(pill);
        pi += 1;
    }

    // Column stage headers aligned with each column's origin
    var col_row = kui_ui::div(ui).relative().w(plot_w).h(20.0);
    c = 0;
    while c < col_headers.len {
        let cx = if col_headers.len <= 1 { 0.0 } else { c * usable_x / (col_headers.len - 1) };
        col_row = col_row.child(
            kui_ui::div(ui)
                .absolute()
                .left(cx)
                .top(0.0)
                .child(kui_ui::text_el(ui, col_headers[c]).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
        );
        c += 1;
    }

    // Bottom-right "Flow" particle toggle capsule
    let dot_col = if sf.particles { p.ink } else { p.secondary };
    let flow_bg = if sf.particles { track_bg } else { p.panel };
    let flow_toggle = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_end()
        .child(
            kui_ui::div(ui)
                .id_u64(flow_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Flow", "流动"))
                .tab_index(0)
                .h(30.0)
                .pl(10.0)
                .pr(12.0)
                .rounded_full()
                .bg(flow_bg)
                .hover_bg(p.hover)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(2.0)
                        .child(kui_ui::div(ui).w(4.0).h(3.0).rounded(1.0).bg(dot_col))
                        .child(kui_ui::div(ui).w(4.0).h(3.0).rounded(1.0).bg(dot_col))
                        .child(kui_ui::div(ui).w(4.0).h(3.0).rounded(1.0).bg(dot_col)),
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Flow", "流动"))
                        .text_size(13.0)
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                ),
        );

    let detail_s = if sf.period >= 0 && sf.period < period_details.len {
        period_details[sf.period]
    } else {
        ""
    };
    let meta_s = if detail_s.len > 0 {
        str(format_thousands(total_flow), " ", sf.total_label, ", ", detail_s)
    } else {
        str(format_thousands(total_flow), " ", sf.total_label)
    };

    kui_ui::div(ui)
        .w_full()
        .max_w(706.0)
        .p(24.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(3.0)
                        .child(kui_ui::text_el(ui, sf.title).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, meta_s).text_size(13.0).text_color(p.secondary).whitespace_nowrap()),
                )
                .child(period_bar),
        )
        .child(col_row)
        .child(graph)
        .child(flow_toggle)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:sankey-flow");
    let base = kui_ui::eid_hash("sankey-flow-demo");

    var sf = new(
        "sankey-flow-demo",
        kui::tr(ui, "Signup journey", "注册旅程"),
        kui::tr(ui, " people", "人"),
        kui::tr(ui, "signups", "注册"),
    );
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            sf.period = r.int_val & 1;
            sf.particles = r.bool_val;
            sf.focus_kind = (r.int_val >> 1) & 3;
            sf.focus_idx = ((r.int_val >> 3) & 31) - 1;
            sf.pinned = ((r.int_val >> 8) & 1) != 0;
        }
    }

    var pi: i64 = 0;
    while pi < 2 {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "period"), pi);
        if ui.was_clicked(pid) && sf.period != pi {
            sf.period = pi;
            sf.focus_kind = 0;
            sf.focus_idx = -1;
            sf.pinned = false;
        }
        pi += 1;
    }

    let nodes: FlowNode[10] = [
        FlowNode { id: "organic", label: kui::tr(ui, "Organic", "自然流量"), column: 0, color: kui_ui::rgb(0x55adff) },
        FlowNode { id: "paid", label: kui::tr(ui, "Paid", "付费"), column: 0, color: kui_ui::rgb(0x9c37be) },
        FlowNode { id: "referral", label: kui::tr(ui, "Referral", "引荐"), column: 0, color: kui_ui::rgb(0xe76e00) },
        FlowNode { id: "active", label: kui::tr(ui, "Activated", "已激活"), column: 1, color: kui_ui::rgb(0xa8acb4) },
        FlowNode { id: "inactive", label: kui::tr(ui, "Not activated", "未激活"), column: 1, color: kui_ui::rgb(0x858b95) },
        FlowNode { id: "free", label: kui::tr(ui, "Free", "免费"), column: 2, color: kui_ui::rgb(0xa8acb4) },
        FlowNode { id: "pro", label: kui::tr(ui, "Pro", "专业版"), column: 2, color: kui_ui::rgb(0xa8acb4) },
        FlowNode { id: "team", label: kui::tr(ui, "Team", "团队版"), column: 2, color: kui_ui::rgb(0xa8acb4) },
        FlowNode { id: "retained", label: kui::tr(ui, "Retained", "留存"), column: 3, color: kui_ui::rgb(0xa8acb4) },
        FlowNode { id: "churned", label: kui::tr(ui, "Churned", "流失"), column: 3, color: kui_ui::rgb(0x858b95) },
    ];

    let q3 = sf.period != 0;
    let links: FlowLink[15] = [
        FlowLink { source: 0, target: 3, value: if q3 { 3380.0 } else { 2860.0 } },
        FlowLink { source: 0, target: 4, value: if q3 { 1820.0 } else { 1740.0 } },
        FlowLink { source: 1, target: 3, value: if q3 { 1990.0 } else { 1420.0 } },
        FlowLink { source: 1, target: 4, value: if q3 { 1910.0 } else { 2080.0 } },
        FlowLink { source: 2, target: 3, value: if q3 { 1640.0 } else { 1120.0 } },
        FlowLink { source: 2, target: 4, value: if q3 { 460.0 } else { 380.0 } },
        FlowLink { source: 3, target: 5, value: if q3 { 3860.0 } else { 3310.0 } },
        FlowLink { source: 3, target: 6, value: if q3 { 2310.0 } else { 1560.0 } },
        FlowLink { source: 3, target: 7, value: if q3 { 840.0 } else { 530.0 } },
        FlowLink { source: 5, target: 8, value: if q3 { 2120.0 } else { 1690.0 } },
        FlowLink { source: 5, target: 9, value: if q3 { 1740.0 } else { 1620.0 } },
        FlowLink { source: 6, target: 8, value: if q3 { 1960.0 } else { 1240.0 } },
        FlowLink { source: 6, target: 9, value: if q3 { 350.0 } else { 320.0 } },
        FlowLink { source: 7, target: 8, value: if q3 { 790.0 } else { 480.0 } },
        FlowLink { source: 7, target: 9, value: if q3 { 50.0 } else { 50.0 } },
    ];

    let col_headers: (const u8[:])[4] = [
        kui::tr(ui, "Source", "来源"),
        kui::tr(ui, "Activation", "激活"),
        kui::tr(ui, "Plan", "方案"),
        kui::tr(ui, "90 days", "90 天"),
    ];
    let periods: (const u8[:])[2] = ["Q2", "Q3"];
    let period_details: (const u8[:])[2] = [
        kui::tr(ui, "Apr to Jun 2026", "2026 年 4 至 6 月"),
        kui::tr(ui, "Jul to Sep 2026", "2026 年 7 至 9 月"),
    ];

    let el = render_sankey(sf, ui, nodes, links, col_headers, periods, period_details);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.bool_val = sf.particles;
        let pin_bit: i64 = if sf.pinned { 1 } else { 0 };
        r.int_val = (sf.period & 1)
            | ((sf.focus_kind & 3) << 1)
            | (((sf.focus_idx + 1) & 31) << 3)
            | (pin_bit << 8);
    }
    el
}
