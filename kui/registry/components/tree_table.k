// TreeTable — Hierarchical table with stable row identity, ancestor guides, tri-state selection, sorting, and lazy loading.
// Source-to-source pure-K translation of KUI registry/src/components/tree_table.rs and apps/story/src/extra_story/inputs.rs.

namespace kui_tree_table;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum TreeTableEvent {
    None,
    LoadRequested,
    Activated,
    SelectionChanged,
    ExpandedChanged,
    SortChanged,
}

struct TreeTableRow {
    id: const u8[:],
    name_en: const u8[:],
    name_zh: const u8[:],
    cell0: const u8[:],
    cell1: const u8[:],
    parent_idx: i64 = -1, // -1 for root rows
    depth: i64 = 0,
    lazy: bool = false,
    has_children: bool = false,
}

struct Visible {
    row_idx: i64 = 0,
    depth: i64 = 0,
}

struct TreeTable {
    id_str: const u8[:],
    rows: TreeTableRow[..20] = [],
    expanded: bool[20],
    selected: bool[20],
    loading: bool[20],
    load_started: f64[20],
    failed: bool[20],
    fail_once: bool = true,
    focused_idx: i64 = -1,
    sort_col: i64 = -1, // -1 none, 0..2
    sort_asc: bool = true,
    selectable: bool = true,
}

fn parse_money_num(s: const u8[:]) -> f64, bool {
    var i: i64 = 0;
    if i < s.len && s[i] == '$' { i += 1; }
    var v: f64 = 0.0;
    var digits: i64 = 0;
    while i < s.len {
        let ch = s[i];
        if ch == ',' { i += 1; continue; }
        if ch < '0' || ch > '9' { return 0.0, false; }
        v = v * 10.0 + (ch - '0');
        digits += 1;
        i += 1;
    }
    return v, digits > 0;
}

fn cmp_str_ci(a: const u8[:], b: const u8[:]) -> i64 {
    let n = min(a.len, b.len);
    for i in 0..n {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca < cb { return -1; }
        if ca > cb { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    0
}

fn row_cell_val(row: TreeTableRow, col: i64, ui: const kui_ui::Ui&) -> const u8[:] {
    if col == 0 { return kui::tr(ui, row.name_en, row.name_zh); }
    if col == 1 { return row.cell0; }
    row.cell1
}

fn cmp_rows(a: TreeTableRow, b: TreeTableRow, col: i64, asc: bool, ui: const kui_ui::Ui&) -> i64 {
    let sa = row_cell_val(a, col, ui);
    let sb = row_cell_val(b, col, ui);
    let na, oka = parse_money_num(sa);
    let nb, okb = parse_money_num(sb);
    let c: i64 = if oka && okb {
        if na < nb { -1 } else if na > nb { 1 } else { 0 }
    } else {
        cmp_str_ci(sa, sb)
    };
    if asc { c } else { -c }
}

fn is_leaf(tt: const TreeTable&, idx: i64) -> bool {
    for i in 0..tt.rows.len {
        if tt.rows[i].parent_idx == idx { return false; }
    }
    true
}

// Compute (all_checked, mixed) for a row's leaf descendants
fn check_state(tt: const TreeTable&, idx: i64) -> bool, bool {
    var total: i64 = 0;
    var checked: i64 = 0;
    if tt.is_leaf(idx) {
        return tt.selected[idx], false;
    }
    for i in 0..tt.rows.len {
        if tt.rows[i].parent_idx == idx {
            total += 1;
            if tt.selected[i] { checked += 1; }
        }
    }
    return (total > 0 && checked == total), (checked > 0 && checked < total);
}

fn toggle_select(tt: TreeTable&, idx: i64) {
    if !tt.selectable || idx < 0 || idx >= tt.rows.len { return; }
    if tt.is_leaf(idx) {
        tt.selected[idx] = !tt.selected[idx];
    } else {
        let all, _ = tt.check_state(idx);
        let next = !all;
        for i in 0..tt.rows.len {
            if tt.rows[i].parent_idx == idx {
                tt.selected[i] = next;
            }
        }
        tt.selected[idx] = next;
    }
}

fn toggle_select_all(tt: TreeTable&) {
    if !tt.selectable { return; }
    var all_sel = true;
    var leaf_count: i64 = 0;
    for i in 0..tt.rows.len {
        if tt.is_leaf(i) {
            leaf_count += 1;
            if !tt.selected[i] { all_sel = false; }
        }
    }
    let target = !(leaf_count > 0 && all_sel);
    for i in 0..tt.rows.len {
        tt.selected[i] = target;
    }
}

fn toggle_expand_all(tt: TreeTable&) {
    var all_open = true;
    for i in 0..tt.rows.len {
        if tt.rows[i].has_children && !tt.expanded[i] {
            all_open = false;
            break;
        }
    }
    let next = !all_open;
    for i in 0..tt.rows.len {
        if tt.rows[i].has_children {
            tt.expanded[i] = next;
        }
    }
}

fn toggle_row(tt: TreeTable&, idx: i64, now: f64) {
    if idx < 0 || idx >= tt.rows.len { return; }
    let row = tt.rows[idx];
    if row.lazy && tt.is_leaf(idx) {
        if tt.loading[idx] { return; }
        tt.failed[idx] = false;
        tt.loading[idx] = true;
        tt.load_started[idx] = now;
        tt.expanded[idx] = true;
    } else if row.has_children {
        tt.expanded[idx] = !tt.expanded[idx];
    }
}

fn sort_group(tt: const TreeTable&, indices: i64[..20]&, ui: const kui_ui::Ui&) {
    if tt.sort_col < 0 || indices.len < 2 { return; }
    for i in 1..indices.len {
        let key = indices[i];
        var j = i - 1;
        while j >= 0 && cmp_rows(tt.rows[indices[j]], tt.rows[key], tt.sort_col, tt.sort_asc, ui) > 0 {
            indices[j + 1] = indices[j];
            j -= 1;
        }
        indices[j + 1] = key;
    }
}

fn flatten_visible(tt: const TreeTable&, ui: const kui_ui::Ui&) -> Visible[..24] {
    var roots: i64[..20] = [];
    for i in 0..tt.rows.len {
        if tt.rows[i].parent_idx < 0 { roots.push(i); }
    }
    tt.sort_group(roots, ui);

    var out: Visible[..24] = [];
    for r_pos in 0..roots.len {
        let ri = roots[r_pos];
        out.push(Visible { row_idx: ri, depth: 0 });
        if tt.expanded[ri] {
            var kids: i64[..20] = [];
            for j in 0..tt.rows.len {
                if tt.rows[j].parent_idx == ri { kids.push(j); }
            }
            tt.sort_group(kids, ui);
            for k_pos in 0..kids.len {
                out.push(Visible { row_idx: kids[k_pos], depth: 1 });
            }
        }
    }
    out
}

fn checkbox_el(ui: kui_ui::Ui&, checked: bool, mixed: bool, p: kui::Paint) -> kui_ui::El {
    let active = checked || mixed;
    var box = kui_ui::div(ui)
        .size(16.0)
        .rounded(4.0)
        .border_1()
        .border_color(if active { p.bright } else { p.faint })
        .bg(if active { p.bright } else { p.panel })
        .flex_row()
        .items_center()
        .justify_center();
    if mixed {
        box = box.child(kui_ui::div(ui).w(8.0).h(1.8).rounded_full().bg(p.inverse));
    } else if checked {
        box = box.child(kui::glyph_icon(ui, kui::Glyph.Check, 11.0, p.inverse));
    }
    box
}

fn render(tt: TreeTable&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(tt.id_str);
    let sel_all_id = kui_ui::eid_child(base, "tree-select-all");
    let exp_all_id = kui_ui::eid_child(base, "tree-expand-all");

    // Advance simulated lazy loading (300ms matching upstream TreeExample)
    for i in 0..tt.rows.len {
        if tt.loading[i] {
            let elapsed = now - tt.load_started[i];
            if elapsed >= 0.30 {
                tt.loading[i] = false;
                if tt.fail_once {
                    tt.fail_once = false;
                    tt.failed[i] = true;
                } else {
                    tt.failed[i] = false;
                    tt.rows[i].lazy = false;
                    tt.rows[i].has_children = true;
                    if tt.rows.len < 20 {
                        let inherited = tt.selected[i];
                        let child_idx = tt.rows.len;
                        tt.rows.push(TreeTableRow {
                            id: "campaign",
                            name_en: "Campaign analytics",
                            name_zh: "活动分析",
                            cell0: "7",
                            cell1: "$600",
                            parent_idx: i,
                            depth: 1,
                            lazy: false,
                            has_children: false,
                        });
                        tt.selected[child_idx] = inherited;
                    }
                }
            } else {
                ui.request_animation_frame();
            }
        }
    }

    // Header actions
    if ui.was_clicked(sel_all_id) { tt.toggle_select_all(); }
    if ui.was_clicked(exp_all_id) { tt.toggle_expand_all(); }
    for col in 0..3 {
        let sid = kui_ui::eid_index(kui_ui::eid_child(base, "tree-sort"), col);
        if ui.was_clicked(sid) {
            if tt.sort_col == col {
                if tt.sort_asc { tt.sort_asc = false; }
                else { tt.sort_col = -1; }
            } else {
                tt.sort_col = col;
                tt.sort_asc = true;
            }
        }
    }

    let visible = tt.flatten_visible(ui);

    // Row click / checkbox / retry handlers
    for vi in 0..visible.len {
        let idx = visible[vi].row_idx;
        let chk_id = kui_ui::eid_index(kui_ui::eid_child(base, "tree-check"), idx);
        let retry_id = kui_ui::eid_index(kui_ui::eid_child(base, "tree-retry"), idx);
        let row_id = kui_ui::eid_index(kui_ui::eid_child(base, "tree-row"), idx);
        if ui.was_clicked(chk_id) {
            tt.toggle_select(idx);
        } else if ui.was_clicked(retry_id) {
            tt.toggle_row(idx, now);
            ui.request_animation_frame();
        } else if ui.was_clicked(row_id) {
            tt.focused_idx = idx;
            tt.toggle_row(idx, now);
        }
    }

    let visible2 = tt.flatten_visible(ui);

    // Compute header select-all tri-state
    var total_leaves: i64 = 0;
    var checked_leaves: i64 = 0;
    for i in 0..tt.rows.len {
        if tt.is_leaf(i) {
            total_leaves += 1;
            if tt.selected[i] { checked_leaves += 1; }
        }
    }
    let all_checked = total_leaves > 0 && checked_leaves == total_leaves;
    let all_mixed = checked_leaves > 0 && checked_leaves < total_leaves;

    var all_open = true;
    for i in 0..tt.rows.len {
        if tt.rows[i].has_children && !tt.expanded[i] { all_open = false; break; }
    }

    let col_names: const u8[:][3] = [
        kui::tr(ui, "Name", "名称"),
        kui::tr(ui, "Resources", "资源"),
        kui::tr(ui, "Monthly", "每月"),
    ];

    var header = kui_ui::div(ui)
        .w_full()
        .h(40.0)
        .border_b_1()
        .border_color(p.line)
        .bg(p.tray.opacity(0.45))
        .flex_row()
        .items_center();

    if tt.selectable {
        header = header.child(
            kui_ui::div(ui)
                .id_u64(sel_all_id)
                .role(kgpui::Role.CheckBox)
                .aria_label(kui::tr(ui, "Select all rows", "选择全部行"))
                .checked(all_checked)
                .tab_index(0)
                .w(44.0)
                .h_full()
                .pl(6.0)
                .flex_none()
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(checkbox_el(ui, all_checked, all_mixed, p))
        );
    }

    for col in 0..3 {
        let sid = kui_ui::eid_index(kui_ui::eid_child(base, "tree-sort"), col);
        let arrow = if tt.sort_col == col { if tt.sort_asc { " ↑" } else { " ↓" } } else { "" };
        let hdr_txt: u8[>..] = str(col_names[col], arrow);
        var cell = kui_ui::div(ui)
            .h_full()
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .gap(4.0);
        if col == 0 {
            cell = cell.flex_1().min_w(180.0).pl(6.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(exp_all_id)
                        .role(kgpui::Role.Button)
                        .aria_label(if all_open { kui::tr(ui, "Collapse all", "全部收起") } else { kui::tr(ui, "Expand all", "全部展开") })
                        .tab_index(0)
                        .size(26.0)
                        .rounded(6.0)
                        .flex_none()
                        .hover_bg(p.tray)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::glyph_icon(ui, if all_open { kui::Glyph.Down } else { kui::Glyph.Arrow }, 13.0, p.secondary))
                );
        } else {
            cell = cell.w(110.0).flex_none().justify_end();
        }
        cell = cell.child(
            kui_ui::div(ui)
                .id_u64(sid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .h(28.0)
                .px_pad(6.0)
                .rounded(6.0)
                .hover_bg(p.tray)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, hdr_txt)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(if tt.sort_col == col { p.ink } else { p.secondary })
                        .whitespace_nowrap()
                )
        );
        header = header.child(cell);
    }

    var body = kui_ui::div(ui)
        .w_full()
        .max_h(360.0)
        .overflow_y_scroll()
        .flex_col();

    if visible2.len == 0 {
        body = body.child(
            kui_ui::div(ui)
                .p(16.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Nothing to show", "暂无内容")).text_size(13.0).text_color(p.faint))
        );
    } else {
        for vi in 0..visible2.len {
            let idx = visible2[vi].row_idx;
            let depth = visible2[vi].depth;
            let row = tt.rows[idx];
            let is_parent = row.has_children || row.lazy;
            let is_open = tt.expanded[idx];
            let is_loading = tt.loading[idx];
            let is_failed = tt.failed[idx];
            let checked, mixed = tt.check_state(idx);
            let row_name = kui::tr(ui, row.name_en, row.name_zh);
            let chk_id = kui_ui::eid_index(kui_ui::eid_child(base, "tree-check"), idx);
            let retry_id = kui_ui::eid_index(kui_ui::eid_child(base, "tree-retry"), idx);
            let row_id = kui_ui::eid_index(kui_ui::eid_child(base, "tree-row"), idx);

            let row_bg = if tt.focused_idx == idx {
                p.panel.blend(p.bright.opacity(0.14))
            } else if checked {
                p.panel.blend(p.bright.opacity(0.08))
            } else {
                p.panel
            };

            var line = kui_ui::div(ui)
                .id_u64(row_id)
                .role(kgpui::Role.ListBoxOption)
                .aria_label(row_name)
                .selected(checked)
                .expanded(is_open)
                .w_full()
                .h(42.0)
                .border_b_1()
                .border_color(p.line)
                .bg(row_bg)
                .hover_bg(if checked { p.panel.blend(p.bright.opacity(0.14)) } else { p.tray })
                .cursor_pointer()
                .flex_row()
                .items_center();

            if tt.selectable {
                line = line.child(
                    kui_ui::div(ui)
                        .id_u64(chk_id)
                        .role(kgpui::Role.CheckBox)
                        .aria_label(str(kui::tr(ui, "Select", "选择"), " ", row_name))
                        .checked(checked)
                        .tab_index(0)
                        .w(44.0)
                        .h_full()
                        .pl(6.0)
                        .flex_none()
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(checkbox_el(ui, checked, mixed, p))
                );
            }

            // Tree column with ancestor guide line & chevron/spinner/alert indicator
            var tree_cell = kui_ui::div(ui)
                .relative()
                .flex_1()
                .min_w(180.0)
                .h_full()
                .pl(8.0 + depth * 22.0)
                .pr(10.0)
                .gap(6.0)
                .flex_row()
                .items_center();

            if depth > 0 {
                tree_cell = tree_cell.child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(0.0)
                        .bottom(0.0)
                        .left(18.0)
                        .w(1.0)
                        .bg(p.line)
                );
            }

            let indicator = if is_loading {
                kui::glyph_spinner(ui, 15.0, ((now * 1.4) as f32), p.secondary)
            } else if is_failed {
                kui::glyph_icon(ui, kui::Glyph.Alert, 14.0, p.danger)
            } else if is_parent {
                kui::glyph_icon(ui, if is_open { kui::Glyph.Down } else { kui::Glyph.Arrow }, 13.0, if is_open { p.ink } else { p.faint })
            } else {
                kui_ui::div(ui).size(14.0).flex_none()
            };

            var name_el = kui_ui::text_el(ui, row_name)
                .text_size(13.5)
                .text_color(p.ink)
                .truncate();
            if is_parent { name_el = name_el.font_medium(); }

            tree_cell = tree_cell
                .child(
                    kui_ui::div(ui)
                        .size(22.0)
                        .flex_none()
                        .rounded(6.0)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(indicator)
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .child(name_el)
                );

            if is_failed {
                let retry_lbl = kui::tr(ui, "Retry", "重试");
                tree_cell = tree_cell.child(
                    kui_ui::div(ui)
                        .id_u64(retry_id)
                        .role(kgpui::Role.Button)
                        .aria_label(retry_lbl)
                        .tab_index(0)
                        .flex_none()
                        .h(24.0)
                        .px_pad(9.0)
                        .rounded_full()
                        .bg(p.panel)
                        .border_1()
                        .border_color(p.danger.opacity(0.42))
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, retry_lbl).text_size(11.5).font_medium().text_color(p.danger).whitespace_nowrap())
                );
            }

            line = line
                .child(tree_cell)
                .child(
                    kui_ui::div(ui)
                        .w(110.0)
                        .flex_none()
                        .px_pad(10.0)
                        .flex_row()
                        .justify_end()
                        .child(kui_ui::text_el(ui, row.cell0).text_size(13.0).font_mono().text_color(p.secondary).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .w(110.0)
                        .flex_none()
                        .px_pad(10.0)
                        .flex_row()
                        .justify_end()
                        .child(kui_ui::text_el(ui, row.cell1).text_size(13.0).font_mono().text_color(p.secondary).whitespace_nowrap())
                );

            body = body.child(line);
        }
    }

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Resources", "资源"))
        .w_full()
        .max_w(640.0)
        .rounded(r)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(body)
}

var g_tt: TreeTable = TreeTable {
    id_str: "tree-table",
    expanded: [false; 20],
    selected: [false; 20],
    loading: [false; 20],
    load_started: [0.0; 20],
    failed: [false; 20],
    ..
};
var g_init: bool = false;

fn seed_demo_tree(tt: TreeTable&) {
    tt.rows.resize(0);
    tt.rows.push(TreeTableRow { id: "platform", name_en: "Platform", name_zh: "平台", cell0: "48", cell1: "$4,450", parent_idx: -1, depth: 0, lazy: false, has_children: true });
    tt.rows.push(TreeTableRow { id: "api", name_en: "API", name_zh: "API", cell0: "16", cell1: "$2,150", parent_idx: 0, depth: 1, lazy: false, has_children: false });
    tt.rows.push(TreeTableRow { id: "auth", name_en: "Authentication", name_zh: "身份验证", cell0: "8", cell1: "$1,180", parent_idx: 0, depth: 1, lazy: false, has_children: false });
    tt.rows.push(TreeTableRow { id: "database", name_en: "Database", name_zh: "数据库", cell0: "6", cell1: "$420", parent_idx: 0, depth: 1, lazy: false, has_children: false });
    tt.rows.push(TreeTableRow { id: "storage", name_en: "Storage", name_zh: "存储", cell0: "4", cell1: "$210", parent_idx: 0, depth: 1, lazy: false, has_children: false });
    tt.rows.push(TreeTableRow { id: "metrics", name_en: "Metrics", name_zh: "指标", cell0: "3", cell1: "$180", parent_idx: 0, depth: 1, lazy: false, has_children: false });
    tt.rows.push(TreeTableRow { id: "preview", name_en: "Preview", name_zh: "预览", cell0: "2", cell1: "$120", parent_idx: 0, depth: 1, lazy: false, has_children: false });
    tt.rows.push(TreeTableRow { id: "search", name_en: "Search", name_zh: "搜索", cell0: "2", cell1: "$110", parent_idx: 0, depth: 1, lazy: false, has_children: false });
    tt.rows.push(TreeTableRow { id: "cache", name_en: "Cache", name_zh: "缓存", cell0: "2", cell1: "$80", parent_idx: 0, depth: 1, lazy: false, has_children: false });
    tt.rows.push(TreeTableRow { id: "growth", name_en: "Growth", name_zh: "增长", cell0: "7", cell1: "$600", parent_idx: -1, depth: 0, lazy: true, has_children: true });
    tt.rows.push(TreeTableRow { id: "design", name_en: "Design", name_zh: "设计", cell0: "4", cell1: "$320", parent_idx: -1, depth: 0, lazy: false, has_children: false });
    tt.expanded[0] = true;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_init {
        g_init = true;
        seed_demo_tree(g_tt);
    }
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(g_tt.render(ui))
}
