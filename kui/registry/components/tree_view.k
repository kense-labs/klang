// TreeView — Single-select tree with visible-order keyboard navigation,
// smooth selection marker, chevron indicator, and branch expand/collapse.
// Pure-K port of KUI registry/src/components/tree_view.rs + family_story/navigation.rs.

namespace kui_tree_view;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct TreeNode {
    id: u8[..32],
    name: u8[..48],
    parent_idx: i64 = -1,
    depth: i64 = 0,
    is_branch: bool = false,
}

struct TreeSelected {
    id: u8[..32],
}

struct RowEntrance {
    alpha: f32 = 1.0,
    offset: f32 = 0.0,
    starts_at: f64 = 0.0,
}

struct Entry {
    node_idx: i64 = 0,
    id: u8[..32],
    name: u8[..48],
    depth: i64 = 0,
    branch: bool = false,
    parent_idx: i64 = -1,
}

root struct TreeView {
    id_str: const u8[:],
    nodes: TreeNode[>..],
    expanded: bool[>..],
    chevrons: f32[>..],
    entrances: RowEntrance[>..],
    selected: i64 = -1,
    marker_y: f32 = 0.0,
    has_marker: bool = false,
    opened: i64 = -1,
    settled_once: bool = false,
    last_time: f64 = 0.0,
    notice: u8[..48],
}

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn copy32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    for i in 0..min(s.len, 32) { out.push(s[i]); }
    out
}

fn copy48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    for i in 0..min(s.len, 48) { out.push(s[i]); }
    out
}

fn tree_node_new(id: const u8[:], name: const u8[:], parent_idx: i64, depth: i64, is_branch: bool) -> TreeNode {
    TreeNode {
        id: copy32(id),
        name: copy48(name),
        parent_idx: parent_idx,
        depth: depth,
        is_branch: is_branch,
    }
}

fn init_tree(tv: TreeView&, id: const u8[:] = "tree") {
    tv.id_str = id;
    tv.nodes.clear();
    tv.expanded.clear();
    tv.chevrons.clear();
    tv.entrances.clear();
    tv.selected = -1;
    tv.marker_y = 0.0;
    tv.has_marker = false;
    tv.opened = -1;
    tv.settled_once = false;
    tv.last_time = 0.0;
    tv.notice.clear();

    // Exact upstream family_story/navigation.rs tree:
    // src -> (components -> (button.rs, style.rs), app.rs), README.md
    tv.nodes.push(tree_node_new("src", "src", -1, 0, true));
    tv.nodes.push(tree_node_new("components", "components", 0, 1, true));
    tv.nodes.push(tree_node_new("button", "button.rs", 1, 2, false));
    tv.nodes.push(tree_node_new("style", "style.rs", 1, 2, false));
    tv.nodes.push(tree_node_new("app", "app.rs", 0, 1, false));
    tv.nodes.push(tree_node_new("readme", "README.md", -1, 0, false));

    for i in 0..tv.nodes.len {
        let open = i == 0 || i == 1;
        tv.expanded.push(open);
        tv.chevrons.push(if open { 1.0 } else { 0.0 });
        tv.entrances.push(RowEntrance { alpha: 1.0, offset: 0.0, starts_at: 0.0 });
    }
}

fn is_visible(tv: TreeView&, idx: i64) -> bool {
    var cur = tv.nodes[idx].parent_idx;
    while cur >= 0 {
        if !tv.expanded[cur] { return false; }
        cur = tv.nodes[cur].parent_idx;
    }
    true
}

fn visible_entries(tv: TreeView&) -> Entry[>..] {
    var out: Entry[>..] = [];
    for i in 0..tv.nodes.len {
        if !is_visible(tv, i) { continue; }
        out.push(Entry {
            node_idx: i,
            id: copy32(tv.nodes[i].id[..]),
            name: copy48(tv.nodes[i].name[..]),
            depth: tv.nodes[i].depth,
            branch: tv.nodes[i].is_branch,
            parent_idx: tv.nodes[i].parent_idx,
        });
    }
    out
}

fn toggle(tv: TreeView&, idx: i64, now: f64) {
    if idx < 0 || idx >= tv.nodes.len || !tv.nodes[idx].is_branch { return; }
    if tv.expanded[idx] {
        tv.expanded[idx] = false;
    } else {
        tv.expanded[idx] = true;
        tv.opened = idx;
        var rank: i64 = 0;
        for i in 0..tv.nodes.len {
            if tv.nodes[i].parent_idx == idx {
                tv.entrances[i].alpha = 0.0;
                tv.entrances[i].offset = -6.0;
                tv.entrances[i].starts_at = now + (rank * 0.035);
                rank += 1;
            }
        }
    }
}

fn select_node(tv: TreeView&, idx: i64) {
    if idx < 0 || idx >= tv.nodes.len { return; }
    if tv.selected != idx {
        tv.selected = idx;
        tv.notice = copy48(tv.nodes[idx].id[..]);
    }
}

fn handle_keys(tv: TreeView&, ui: kui_ui::Ui&, root_id: u64, now: f64) {
    if !ui.is_focused(root_id) { return; }
    let vis = visible_entries(tv);
    if vis.len == 0 { return; }

    var cur_vis: i64 = 0;
    for i in 0..vis.len {
        if vis[i].node_idx == tv.selected {
            cur_vis = i;
            break;
        }
    }
    let cur_node = vis[cur_vis].node_idx;
    var next_vis: i64 = -1;

    if ui.key_pressed_named("up") {
        next_vis = max(0, cur_vis - 1);
    } else if ui.key_pressed_named("down") {
        next_vis = min(vis.len - 1, cur_vis + 1);
    } else if ui.key_pressed_named("home") {
        next_vis = 0;
    } else if ui.key_pressed_named("end") {
        next_vis = vis.len - 1;
    } else if ui.key_pressed_named("left") {
        if tv.nodes[cur_node].is_branch && tv.expanded[cur_node] {
            tv.expanded[cur_node] = false;
            next_vis = cur_vis;
        } else {
            let p_idx = tv.nodes[cur_node].parent_idx;
            next_vis = cur_vis;
            for i in 0..vis.len {
                if vis[i].node_idx == p_idx {
                    next_vis = i;
                    break;
                }
            }
        }
    } else if ui.key_pressed_named("right") {
        if tv.nodes[cur_node].is_branch && !tv.expanded[cur_node] {
            toggle(tv, cur_node, now);
            next_vis = cur_vis;
        } else if tv.nodes[cur_node].is_branch && cur_vis + 1 < vis.len {
            next_vis = cur_vis + 1;
        }
    } else if ui.key_pressed_named("enter") || ui.key_pressed_named("space") {
        if tv.nodes[cur_node].is_branch {
            toggle(tv, cur_node, now);
        }
        next_vis = cur_vis;
    }

    if next_vis >= 0 {
        let vis2 = visible_entries(tv);
        if next_vis < vis2.len {
            select_node(tv, vis2[next_vis].node_idx);
        }
    }
}

fn render(tv: TreeView&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let still = kui::disabled_motion();
    let base = kui_ui::eid_hash(tv.id_str);
    let root_id = kui_ui::eid_child(base, "tree");
    let now = kui_ui::now_secs();
    let dt: f32 = if tv.last_time > 0.0 {
        clamp((now - tv.last_time) as f32, 0.0, 0.05)
    } else {
        0.016
    };
    tv.last_time = now;

    // Handle row clicks
    let vis_pre = visible_entries(tv);
    for vi in 0..vis_pre.len {
        let nidx = vis_pre[vi].node_idx;
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "node"), nidx);
        if ui.was_clicked(rid) {
            ui.set_focus(root_id);
            if tv.nodes[nidx].is_branch {
                toggle(tv, nidx, now);
            }
            select_node(tv, nidx);
        }
    }

    // Handle keyboard navigation
    handle_keys(tv, ui, root_id, now);

    let vis = visible_entries(tv);
    let initial = !tv.settled_once;
    tv.settled_once = true;

    // Find selected visible row for marker highlight
    var sel_vis_idx: i64 = -1;
    for vi in 0..vis.len {
        if vis[vi].node_idx == tv.selected {
            sel_vis_idx = vi;
            break;
        }
    }

    let fit_w: f32 = min(390.0, max(240.0, ui.viewport_w - 40.0));
    var panel = kui_ui::div(ui)
        .id_u64(root_id)
        .role(kgpui::Role.Tree)
        .aria_label(kui::tr(ui, "File tree", "文件树"))
        .tab_index(0)
        .relative()
        .w(fit_w)
        .p(8.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .flex_col()
        .focus_ring(p.focus);

    if sel_vis_idx >= 0 {
        let target_y: f32 = sel_vis_idx * 36.0;
        if !tv.has_marker || still || initial {
            tv.marker_y = target_y;
            tv.has_marker = true;
        } else {
            let step = clamp(dt / 0.12, 0.0, 1.0);
            tv.marker_y = tv.marker_y + (target_y - tv.marker_y) * step;
        }
        panel = panel.child(
            kui_ui::div(ui)
                .absolute()
                .left(8.0)
                .right(8.0)
                .top(8.0 + tv.marker_y)
                .h(36.0)
                .rounded(r)
                .bg(p.hover)
        );
    }

    for vi in 0..vis.len {
        let entry = vis[vi];
        let nidx = entry.node_idx;
        let open = tv.expanded[nidx];
        let branch = entry.branch;

        let target_chev: f32 = if open { 1.0 } else { 0.0 };
        if still || initial {
            tv.chevrons[nidx] = target_chev;
        } else {
            let step = clamp(dt / 0.14, 0.0, 1.0);
            tv.chevrons[nidx] = tv.chevrons[nidx] + (target_chev - tv.chevrons[nidx]) * step;
        }

        if still || initial || now >= tv.entrances[nidx].starts_at {
            if still || initial {
                tv.entrances[nidx].alpha = 1.0;
                tv.entrances[nidx].offset = 0.0;
            } else {
                let sa = clamp(dt / 0.12, 0.0, 1.0);
                let so = clamp(dt / 0.22, 0.0, 1.0);
                tv.entrances[nidx].alpha = clamp(tv.entrances[nidx].alpha + (1.0 - tv.entrances[nidx].alpha) * sa, 0.0, 1.0);
                tv.entrances[nidx].offset = tv.entrances[nidx].offset + (0.0 - tv.entrances[nidx].offset) * so;
            }
        }

        let opacity = tv.entrances[nidx].alpha;
        let rid = kui_ui::eid_index(kui_ui::eid_child(base, "node"), nidx);
        let indent_px: f32 = 8.0 + entry.depth * 16.0;

        var row_btn = kui_ui::div(ui)
            .id_u64(rid)
            .role(kgpui::Role.TreeItem)
            .aria_label(entry.name[..])
            .w_full()
            .h(36.0)
            .pl(indent_px)
            .pr(10.0)
            .rounded(r)
            .flex_row()
            .items_center()
            .gap(6.0)
            .cursor_pointer()
            .opacity(opacity);

        if branch {
            row_btn = row_btn.child(
                kui_ui::div(ui)
                    .w(12.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::glyph_icon(
                        ui,
                        if open { kui::Glyph.Down } else { kui::Glyph.Arrow },
                        12.0,
                        p.faint
                    ))
            );
        } else {
            row_btn = row_btn.child(kui_ui::div(ui).w(12.0).flex_none());
        }

        row_btn = row_btn
            .child(
                kui_ui::div(ui)
                    .w(16.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::glyph_icon(
                        ui,
                        if branch { kui::Glyph.Folder } else { kui::Glyph.FileText },
                        16.0,
                        p.secondary
                    ))
            )
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .child(
                        kui_ui::text_el(ui, entry.name[..])
                            .text_size(13.0)
                            .text_color(p.ink)
                            .truncate()
                    )
            );

        panel = panel.child(row_btn);
    }

    var root = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(panel);

    if tv.notice.len > 0 {
        root = root.child(
            kui_ui::text_el(ui, tv.notice[..])
                .text_size(12.0)
                .text_color(p.secondary)
        );
    }
    root
}

var g_tv: TreeView = TreeView {
    id_str: "demo-tree-view",
    nodes: [],
    expanded: [],
    chevrons: [],
    entrances: [],
    selected: -1,
    marker_y: 0.0,
    has_marker: false,
    opened: -1,
    settled_once: false,
    last_time: 0.0,
    notice: [],
};
var g_tv_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_tv_init {
        init_tree(g_tv, "demo-tree-view");
        g_tv_init = true;
    }
    render(g_tv, ui)
}
