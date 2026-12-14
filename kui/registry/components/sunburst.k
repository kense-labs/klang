// Sunburst: hierarchical radial chart with drilldown, breadcrumbs, side legend, and tooltips.
// Source-to-source pure-K translation of upstream `registry/src/components/sunburst.rs`
// and `apps/story/src/extra_story/charts.rs`.

namespace kui_sunburst;

import std;
import kgpui;
import kui;

const PI_F: f32 = 3.141592653589793;
const TAU_F: f32 = 6.283185307179586;

struct SunburstNode {
    id: const u8[:],
    label: const u8[:],
    value: f32,
    color: kgpui::Hsla,
    parent: i64, // -1 for root
    depth: i64,
}

struct ArcItem {
    node_idx: i64,
    ring_level: i64,
    value: f32,
    share: f32,
    start_a: f32,
    end_a: f32,
    inner_r: f32,
    outer_r: f32,
    color: kgpui::Hsla,
}

struct Sunburst {
    id: const u8[:],
    title: const u8[:],
    subtitle: const u8[:],
    prefix: const u8[:],
    suffix: const u8[:],
    decimals: i64,
    max_depth: i64,
    focus_node: i64,  // index into nodes array (0 = root)
    active_node: i64, // hovered node index (-1 = none)
    period: i64,      // 0 = Aug, 1 = Sep
}

fn new(id: const u8[:], title: const u8[:]) -> Sunburst {
    Sunburst {
        id: id,
        title: title,
        subtitle: "",
        prefix: "$",
        suffix: "K",
        decimals: 1,
        max_depth: 3,
        focus_node: 0,
        active_node: -1,
        period: 1,
    }
}

fn format_value(prefix: const u8[:], value: f32, suffix: const u8[:], decimals: i64) -> u8[>..] {
    if decimals <= 0 {
        return str(prefix, round(value) as i64, suffix);
    }
    let scaled = round(value * 10.0) as i64;
    let whole = scaled / 10;
    let frac = abs(scaled % 10);
    str(prefix, whole, ".", frac, suffix)
}

fn compute_totals(nodes: const SunburstNode[:]) -> f32[>..] {
    let n = nodes.len;
    var totals: f32[>..] = [];
    var has_child: i64[>..] = [];
    var i: i64 = 0;
    while i < n {
        totals.push(0.0);
        has_child.push(0);
        i += 1;
    }
    i = 0;
    while i < n {
        if nodes[i].parent >= 0 {
            has_child[nodes[i].parent] = 1;
        }
        i += 1;
    }
    i = n - 1;
    while i >= 0 {
        if has_child[i] == 0 {
            totals[i] = max(0.0, nodes[i].value);
        }
        let par = nodes[i].parent;
        if par >= 0 {
            totals[par] = totals[par] + totals[i];
        }
        i -= 1;
    }
    totals
}

fn subtree_depth(nodes: const SunburstNode[:], root_idx: i64) -> i64 {
    let n = nodes.len;
    let root_d = nodes[root_idx].depth;
    var max_d: i64 = 0;
    var i: i64 = 0;
    while i < n {
        var cur = i;
        var is_desc = false;
        while cur >= 0 {
            if cur == root_idx {
                is_desc = true;
                break;
            }
            cur = nodes[cur].parent;
        }
        if is_desc {
            let rel = nodes[i].depth - root_d;
            if rel > max_d { max_d = rel; }
        }
        i += 1;
    }
    max_d
}

recursive fn partition_subtree(
    nodes: const SunburstNode[:],
    totals: const f32[:],
    node_idx: i64,
    rel_depth: i64,
    max_d: i64,
    start_a: f32,
    end_a: f32,
    out: ArcItem[>..]& ,
) {
    if rel_depth >= max_d { return; }
    let par_total = totals[node_idx];
    if par_total <= 0.0 { return; }
    let ring = (1.0 - 0.36) / max(1, max_d);
    var ang = start_a;
    var i: i64 = 0;
    while i < nodes.len {
        if nodes[i].parent == node_idx {
            let v = totals[i];
            if v > 0.0 {
                let share = v / par_total;
                let next_a = ang + (end_a - start_a) * share;
                out.push(ArcItem {
                    node_idx: i,
                    ring_level: rel_depth,
                    value: v,
                    share: share,
                    start_a: ang,
                    end_a: next_a,
                    inner_r: 0.36 + rel_depth * ring,
                    outer_r: 0.36 + (rel_depth + 1) * ring,
                    color: nodes[i].color,
                });
                partition_subtree(nodes, totals, i, rel_depth + 1, max_d, ang, next_a, out);
                ang = next_a;
            }
        }
        i += 1;
    }
}

fn render_sunburst(
    sb: Sunburst&,
    ui: kui_ui::Ui&,
    nodes: const SunburstNode[:],
    period_labels: const (const u8[:])[:],
) -> kui_ui::El {
    let p = kui::paint_get();
    let rad = kui::surface_radius();
    let dark = ui.dark_mode;
    let base = kui_ui::eid_hash(sb.id);
    let graph_id = kui_ui::eid_child(base, "graph");
    let center_id = kui_ui::eid_child(base, "center");

    if sb.focus_node < 0 || sb.focus_node >= nodes.len {
        sb.focus_node = 0;
    }

    let totals = compute_totals(nodes);
    let focus_root = sb.focus_node;
    let total = totals[focus_root];
    let depth_avail = max(1, min(sb.max_depth, subtree_depth(nodes, focus_root)));

    var arcs: ArcItem[>..] = [];
    partition_subtree(nodes, totals, focus_root, 0, depth_avail, -PI_F * 0.5, TAU_F - PI_F * 0.5, arcs);

    var focus_children: i64[>..] = [];
    var i: i64 = 0;
    while i < nodes.len {
        if nodes[i].parent == focus_root {
            focus_children.push(i);
        }
        i += 1;
    }

    // Build breadcrumb chain root -> ... -> focus_root
    var rev_crumbs: i64[>..] = [];
    var cur = focus_root;
    while cur >= 0 {
        rev_crumbs.push(cur);
        cur = nodes[cur].parent;
    }
    var crumbs: i64[>..] = [];
    i = rev_crumbs.len - 1;
    while i >= 0 {
        crumbs.push(rev_crumbs[i]);
        i -= 1;
    }

    // Breadcrumb clicks
    i = 0;
    while i < crumbs.len {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "crumb"), i);
        if ui.was_clicked(cid) {
            sb.focus_node = crumbs[i];
            sb.active_node = -1;
        }
        i += 1;
    }

    // Legend row clicks
    i = 0;
    while i < focus_children.len {
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leg"), i);
        if ui.was_clicked(lid) {
            let target_idx = focus_children[i];
            if subtree_depth(nodes, target_idx) > 0 {
                sb.focus_node = target_idx;
                sb.active_node = -1;
            } else {
                sb.active_node = target_idx;
            }
        }
        i += 1;
    }

    // Center back click
    if ui.was_clicked(center_id) && nodes[focus_root].parent >= 0 {
        sb.focus_node = nodes[focus_root].parent;
        sb.active_node = -1;
    }

    // Ring pointer hit testing
    let grect = ui.bounds_of(graph_id);
    var ptr_x: f32 = 0.0;
    var ptr_y: f32 = 0.0;
    var has_ptr = false;
    var picked_arc: i64 = -1;
    if grect.size.width > 10.0 && grect.size.height > 10.0 && (ui.is_hovered(graph_id) || ui.was_clicked(graph_id)) {
        ptr_x = ui.mouse_pos.x - grect.origin.x;
        ptr_y = ui.mouse_pos.y - grect.origin.y;
        has_ptr = true;
        let radius = min(grect.size.width, grect.size.height) * 0.5;
        let dx = ptr_x - grect.size.width * 0.5;
        let dy = ptr_y - grect.size.height * 0.5;
        let r_norm = sqrt(dx * dx + dy * dy) / max(1.0, radius);
        var ang = atan2(dy, dx);
        if ang < -PI_F * 0.5 { ang += TAU_F; }
        var ai: i64 = 0;
        while ai < arcs.len {
            let a = arcs[ai];
            if r_norm >= a.inner_r && r_norm <= a.outer_r && ang >= a.start_a && ang <= a.end_a {
                picked_arc = ai;
                break;
            }
            ai += 1;
        }
        if picked_arc >= 0 {
            sb.active_node = arcs[picked_arc].node_idx;
            if ui.was_clicked(graph_id) {
                let target_idx = arcs[picked_arc].node_idx;
                if subtree_depth(nodes, target_idx) > 0 {
                    sb.focus_node = target_idx;
                    sb.active_node = -1;
                }
            }
        } else {
            sb.active_node = -1;
            if ui.was_clicked(graph_id) && r_norm < 0.34 && nodes[focus_root].parent >= 0 {
                sb.focus_node = nodes[focus_root].parent;
                sb.active_node = -1;
            }
        }
    } else {
        var leg_hov: i64 = -1;
        i = 0;
        while i < focus_children.len {
            let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leg"), i);
            if ui.is_hovered(lid) {
                leg_hov = focus_children[i];
                break;
            }
            i += 1;
        }
        sb.active_node = leg_hov;
    }

    let side_by_side = ui.viewport_w >= 540.0;
    let ring_size: f32 = if side_by_side { 260.0 } else { 236.0 };

    // Build annular wedge geometry in local (0..ring_size) coordinates
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let radius = ring_size * 0.5 - 2.0;
    let cx = ring_size * 0.5;
    let cy = ring_size * 0.5;

    var ai: i64 = 0;
    while ai < arcs.len {
        let item = arcs[ai];
        let sweep = item.end_a - item.start_a;
        let dr = item.outer_r - item.inner_r;
        if sweep >= 0.002 && dr >= 0.002 {
            let a_gap = min(1.2 / max(1.0, radius), sweep * 0.16);
            let r_gap = min(0.8 / max(1.0, radius), dr * 0.12);
            let a0 = item.start_a + a_gap;
            let a1 = item.end_a - a_gap;
            let r_in = (item.inner_r + r_gap) * radius;
            let r_out = (item.outer_r - r_gap) * radius;
            let steps = max(4, min(48, ceil((a1 - a0) * radius / 6.0) as i64));

            pb.reset();
            pb.move_to(kgpui::Point { x: cx + cos(a0) * r_out, y: cy + sin(a0) * r_out });
            var s: i64 = 1;
            while s <= steps {
                let ang = a0 + (a1 - a0) * s / steps;
                pb.line_to(kgpui::Point { x: cx + cos(ang) * r_out, y: cy + sin(ang) * r_out });
                s += 1;
            }
            s = steps;
            while s >= 0 {
                let ang = a0 + (a1 - a0) * s / steps;
                pb.line_to(kgpui::Point { x: cx + cos(ang) * r_in, y: cy + sin(ang) * r_in });
                s -= 1;
            }
            pb.close();

            let is_act = sb.active_node == item.node_idx;
            let base_op: f32 = max(0.42, min(0.92, (if dark { 0.86 } else { 0.78 }) - 0.13 * item.ring_level));
            let op: f32 = if is_act { 0.96 } else { base_op };
            let s_col = if dark { item.color.blend(kgpui::hsla(0.0, 0.0, 1.0, 0.12)) } else { item.color };
            var fill_col = p.panel.blend(s_col.opacity(op));
            if sb.active_node >= 0 && !is_act {
                fill_col = fill_col.opacity(0.42);
            }
            pb.fill_into(dl, fill_col);
        }
        ai += 1;
    }

    let center_box = kui_ui::div(ui)
        .id_u64(center_id)
        .role(kgpui::Role.Button)
        .aria_label(nodes[focus_root].label)
        .tab_index(0)
        .absolute()
        .left(ring_size * 0.22)
        .top(ring_size * 0.22)
        .w(ring_size * 0.56)
        .h(ring_size * 0.56)
        .rounded_full()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(2.0)
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, nodes[focus_root].label)
                .text_size(12.0)
                .text_color(p.secondary)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, format_value(sb.prefix, total, sb.suffix, sb.decimals))
                .text_size(20.0)
                .font_weight(kui_ui::FontWeight.SemiBold)
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, str(focus_children.len, " ", kui::tr(ui, "groups", "组")))
                .text_size(11.0)
                .text_color(p.faint)
                .whitespace_nowrap(),
        );

    var graph = kui_ui::div(ui)
        .id_u64(graph_id)
        .role(kgpui::Role.Figure)
        .aria_label(str(sb.title, ". ", kui::tr(ui, "Use arrow keys to inspect, enter to zoom and escape to go back", "使用方向键查看，回车进入，Esc 返回")))
        .tab_index(0)
        .relative()
        .flex_none()
        .w(ring_size)
        .h(ring_size)
        .cursor_pointer()
        .child(kui_ui::canvas_el(ui, ring_size, ring_size, dl.vertices))
        .child(center_box);

    // Floating tooltip when hovering a slice
    if picked_arc >= 0 && has_ptr {
        let sel = arcs[picked_arc];
        let tip_w: f32 = 152.0;
        let tip_h: f32 = 64.0;
        let tip_l = if ptr_x + 14.0 + tip_w > ring_size { max(0.0, ptr_x - 14.0 - tip_w) } else { ptr_x + 14.0 };
        let tip_t = if ptr_y - 14.0 - tip_h < 0.0 { min(ring_size - tip_h, ptr_y + 14.0) } else { ptr_y - 14.0 - tip_h };
        let pct10 = round(sel.share * 1000.0) as i64;
        graph = graph.child(
            kui_ui::div(ui)
                .absolute()
                .left(tip_l)
                .top(max(0.0, tip_t))
                .min_w(148.0)
                .px_pad(12.0)
                .py_pad(9.0)
                .flex_col()
                .gap(2.0)
                .rounded(rad)
                .bg(p.panel)
                .border_1()
                .border_color(p.line)
                .shadow_lg()
                .child(kui_ui::text_el(ui, nodes[sel.node_idx].label).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(12.0)
                        .child(
                            kui_ui::text_el(ui, format_value(sb.prefix, sel.value, sb.suffix, sb.decimals))
                                .text_size(14.0)
                                .font_medium()
                                .text_color(p.ink)
                                .whitespace_nowrap(),
                        )
                        .child(
                            kui_ui::text_el(ui, str(pct10 / 10, ".", pct10 % 10, "%"))
                                .text_size(12.0)
                                .text_color(p.faint)
                                .whitespace_nowrap(),
                        ),
                ),
        );
    }

    // Right-hand interactive legend
    var legend = kui_ui::div(ui).flex_col().gap(2.0);
    if side_by_side {
        legend = legend.flex_1().min_w(0.0);
    } else {
        legend = legend.w_full();
    }

    var hot_child: i64 = -1;
    if sb.active_node >= 0 {
        var walk = sb.active_node;
        while walk >= 0 {
            if nodes[walk].parent == focus_root {
                hot_child = walk;
                break;
            }
            walk = nodes[walk].parent;
        }
    }

    i = 0;
    while i < focus_children.len {
        let ch_idx = focus_children[i];
        let ch = nodes[ch_idx];
        let lid = kui_ui::eid_index(kui_ui::eid_child(base, "leg"), i);
        let ch_tot = totals[ch_idx];
        let sh10 = if total > 0.0 { round((ch_tot / total) * 1000.0) as i64 } else { 0 };
        let is_hot = hot_child == ch_idx;

        var row_el = kui_ui::div(ui)
            .id_u64(lid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .w_full()
            .h(34.0)
            .px_pad(10.0)
            .rounded(rad)
            .flex_row()
            .items_center()
            .gap(10.0)
            .cursor_pointer();
        if is_hot {
            row_el = row_el.bg(p.ink.opacity(0.05));
        } else {
            row_el = row_el.hover_bg(p.ink.opacity(0.04));
        }
        row_el = row_el
            .child(kui_ui::div(ui).size(8.0).flex_none().rounded_full().bg(ch.color))
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .overflow_hidden()
                    .child(
                        kui_ui::text_el(ui, ch.label)
                            .text_size(13.0)
                            .text_color(if is_hot { p.ink } else { p.secondary })
                            .whitespace_nowrap(),
                    ),
            )
            .child(
                kui_ui::text_el(ui, format_value(sb.prefix, ch_tot, sb.suffix, sb.decimals))
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            )
            .child(
                kui_ui::div(ui)
                    .w(44.0)
                    .flex_none()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::text_el(ui, str(sh10 / 10, ".", sh10 % 10, "%"))
                            .text_size(12.0)
                            .text_color(p.faint)
                            .whitespace_nowrap(),
                    ),
            );
        legend = legend.child(row_el);
        i += 1;
    }

    // Period switcher pill (Aug / Sep)
    var period_bar = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(3.0)
        .p(3.0)
        .rounded(rad)
        .bg(p.stage);
    var pi: i64 = 0;
    while pi < period_labels.len {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "period"), pi);
        let sel = sb.period == pi;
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
        if sel { pill = pill.bg(p.hover); } else { pill = pill.hover_bg(p.hover.opacity(0.6)); }
        pill = pill.child(
            kui_ui::text_el(ui, period_labels[pi])
                .text_size(12.0)
                .font_medium()
                .text_color(if sel { p.ink } else { p.secondary })
                .whitespace_nowrap(),
        );
        period_bar = period_bar.child(pill);
        pi += 1;
    }

    // Breadcrumb trail
    var crumb_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(4.0);
    i = 0;
    while i < crumbs.len {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "crumb"), i);
        let is_cur = i + 1 == crumbs.len;
        if i > 0 {
            crumb_row = crumb_row.child(kui_ui::text_el(ui, "/").text_size(12.0).text_color(p.faint));
        }
        var c_txt = kui_ui::text_el(ui, nodes[crumbs[i]].label)
            .text_size(12.0)
            .text_color(if is_cur { p.ink } else { p.secondary })
            .whitespace_nowrap();
        if is_cur { c_txt = c_txt.font_medium(); }
        crumb_row = crumb_row.child(
            kui_ui::div(ui)
                .id_u64(cid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .h(26.0)
                .px_pad(6.0)
                .rounded(rad)
                .hover_bg(p.ink.opacity(0.05))
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(c_txt),
        );
        i += 1;
    }

    // Bottom info line
    let info_line = if sb.active_node >= 0 && sb.active_node < nodes.len {
        let av = totals[sb.active_node];
        let sh10 = if total > 0.0 { round((av / total) * 1000.0) as i64 } else { 0 };
        str(nodes[sb.active_node].label, " · ", format_value(sb.prefix, av, sb.suffix, sb.decimals), " · ", sh10 / 10, ".", sh10 % 10, "%")
    } else {
        str(kui::tr(ui, "Select a segment to inspect", "选择扇区查看数据"))
    };

    var body = kui_ui::div(ui).w_full();
    if side_by_side {
        body = body.flex_row().items_center().gap(24.0);
    } else {
        body = body.flex_col().items_center().gap(18.0);
    }
    body = body.child(graph).child(legend);

    kui_ui::div(ui)
        .w_full()
        .max_w(640.0)
        .p(24.0)
        .rounded(rad)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, sb.title).text_size(16.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, sb.subtitle).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
                )
                .child(period_bar),
        )
        .child(crumb_row)
        .child(body)
        .child(kui_ui::text_el(ui, info_line).text_size(12.0).text_color(p.faint).whitespace_nowrap())
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:sunburst");
    let base = kui_ui::eid_hash("sunburst-demo");

    var sb = new("sunburst-demo", kui::tr(ui, "Cloud spend", "云服务开销"));
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            sb.period = r.int_val & 1;
            sb.focus_node = (r.int_val >> 1) & 63;
            sb.active_node = ((r.int_val >> 7) & 63) - 1;
        }
    }

    var pi: i64 = 0;
    while pi < 2 {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "period"), pi);
        if ui.was_clicked(pid) {
            sb.period = pi;
        }
        pi += 1;
    }

    sb.subtitle = if sb.period == 0 {
        kui::tr(ui, "August 2026", "2026 年 8 月")
    } else {
        kui::tr(ui, "September 2026", "2026 年 9 月")
    };

    let period_labels: (const u8[:])[2] = [
        kui::tr(ui, "Aug", "八月"),
        kui::tr(ui, "Sep", "九月"),
    ];

    let grp_ids: (const u8[:])[5] = ["platform", "data", "ml", "product", "security"];
    let grp_labels: (const u8[:])[5] = [
        kui::tr(ui, "Platform", "平台"),
        kui::tr(ui, "Data", "数据"),
        kui::tr(ui, "ML", "机器学习"),
        kui::tr(ui, "Product", "产品"),
        kui::tr(ui, "Security", "安全"),
    ];
    let grp_colors: kgpui::Hsla[5] = [
        kui_ui::rgb(0x217aca),
        kui_ui::rgb(0x7936aa),
        kui_ui::rgb(0xe99800),
        kui_ui::rgb(0x109d88),
        kui_ui::rgb(0x9b9b9b),
    ];
    let grp_totals: f32[5] = [49.8, 50.1, 61.8, 17.6, 8.9];

    let br_ids: (const u8[:])[3] = ["compute", "storage", "network"];
    let br_labels: (const u8[:])[3] = [
        kui::tr(ui, "Compute", "计算"),
        kui::tr(ui, "Storage", "存储"),
        kui::tr(ui, "Network", "网络"),
    ];
    let br_shares: f32[3] = [0.52, 0.31, 0.17];

    let lbl_primary = kui::tr(ui, "Primary", "主要");
    let lbl_backup = kui::tr(ui, "Backup", "备份");

    var nodes: SunburstNode[>..] = [];
    nodes.push(SunburstNode {
        id: "all",
        label: kui::tr(ui, "All teams", "所有团队"),
        value: 0.0,
        color: grp_colors[0],
        parent: -1,
        depth: 0,
    });

    var i: i64 = 0;
    while i < 5 {
        let g_idx = nodes.len;
        nodes.push(SunburstNode {
            id: grp_ids[i],
            label: grp_labels[i],
            value: 0.0,
            color: grp_colors[i],
            parent: 0,
            depth: 1,
        });
        var j: i64 = 0;
        while j < 3 {
            let scale: f32 = if sb.period == 0 { 0.8 + (i + j) * 0.026 } else { 1.0 };
            let br_val = grp_totals[i] * br_shares[j] * scale;
            let b_idx = nodes.len;
            nodes.push(SunburstNode {
                id: br_ids[j],
                label: br_labels[j],
                value: 0.0,
                color: grp_colors[i],
                parent: g_idx,
                depth: 2,
            });
            nodes.push(SunburstNode {
                id: "primary",
                label: lbl_primary,
                value: br_val * 0.65,
                color: grp_colors[i],
                parent: b_idx,
                depth: 3,
            });
            nodes.push(SunburstNode {
                id: "backup",
                label: lbl_backup,
                value: br_val * 0.35,
                color: grp_colors[i],
                parent: b_idx,
                depth: 3,
            });
            j += 1;
        }
        i += 1;
    }

    let el = render_sunburst(sb, ui, nodes, period_labels);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = (sb.period & 1)
            | ((sb.focus_node & 63) << 1)
            | (((sb.active_node + 1) & 63) << 7);
    }
    el
}
