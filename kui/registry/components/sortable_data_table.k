// SortableTable — Stable text or numeric sorting with row identities preserved,
// multi-row selection checkboxes, and sort direction indicator.
// Pure-K port of KUI registry/src/components/sortable_data_table.rs + family_story/navigation.rs.

namespace kui_sortable_data_table;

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

struct TableColumn {
    name_en: const u8[:],
    name_zh: const u8[:],
    numeric: bool = false,
}

struct TableSorted {
    column: i64 = -1,
    descending: bool = false,
}

struct TableSelection {
    selected_mask: i64 = 0,
}

struct TableRow {
    cells_en: const u8[:][5],
    cells_zh: const u8[:][5],
    score_num: f64 = 0.0,
}

struct SortableTable {
    id_str: const u8[:],
    title_en: const u8[:],
    title_zh: const u8[:],
    columns: TableColumn[5],
    rows: TableRow[5],
    order: i64[5],
    selected: bool[5],
    sort_col: i64 = -1,
    sort_desc: bool = false,
}

fn new(id: const u8[:] = "sortable-data-table") -> SortableTable {
    // Exact upstream family_story/navigation.rs dataset: "Project health" / "项目健康度"
    SortableTable {
        id_str: id,
        title_en: "Project health",
        title_zh: "项目健康度",
        columns: [
            TableColumn { name_en: "Project", name_zh: "项目", numeric: false },
            TableColumn { name_en: "Owner", name_zh: "负责人", numeric: false },
            TableColumn { name_en: "Status", name_zh: "状态", numeric: false },
            TableColumn { name_en: "Due", name_zh: "截止日期", numeric: false },
            TableColumn { name_en: "Score", name_zh: "评分", numeric: true },
        ],
        rows: [
            TableRow {
                cells_en: ["Docs refresh", "Marcus Johnson", "Done", "Sep 18", "97"],
                cells_zh: ["文档更新", "Marcus Johnson", "已完成", "Sep 18", "97"],
                score_num: 97.0,
            },
            TableRow {
                cells_en: ["Aurora redesign", "Emma Collins", "In review", "Oct 2", "92"],
                cells_zh: ["极光改版", "Emma Collins", "审核中", "Oct 2", "92"],
                score_num: 92.0,
            },
            TableRow {
                cells_en: ["Billing migration", "Noah Williams", "On track", "Oct 14", "86"],
                cells_zh: ["账单迁移", "Noah Williams", "进度正常", "Oct 14", "86"],
                score_num: 86.0,
            },
            TableRow {
                cells_en: ["Mobile onboarding", "Ari Singh", "On track", "Nov 6", "78"],
                cells_zh: ["移动端入门", "Ari Singh", "进度正常", "Nov 6", "78"],
                score_num: 78.0,
            },
            TableRow {
                cells_en: ["Cinder analytics", "Hadi Park", "At risk", "Sep 28", "64"],
                cells_zh: ["分析面板", "Hadi Park", "有风险", "Sep 28", "64"],
                score_num: 64.0,
            },
        ],
        order: [0, 1, 2, 3, 4],
        selected: [false, false, false, false, false],
        sort_col: -1,
        sort_desc: false,
    }
}

fn cmp_str(a: const u8[:], b: const u8[:]) -> i64 {
    let n = min(a.len, b.len);
    for i in 0..n {
        if a[i] != b[i] {
            return if a[i] < b[i] { -1 } else { 1 };
        }
    }
    if a.len < b.len { -1 } else if a.len > b.len { 1 } else { 0 }
}

fn sort_rows(st: SortableTable&, col: i64, descending: bool, chinese: bool) {
    if col < 0 || col >= 5 { return; }
    let numeric = st.columns[col].numeric;
    // Stable insertion sort preserving row identity order on ties
    for i in 1..5 {
        let key = st.order[i];
        var j: i64 = i - 1;
        while j >= 0 {
            let lhs_idx = st.order[j];
            var cmp: i64 = 0;
            if numeric {
                let x = st.rows[lhs_idx].score_num;
                let y = st.rows[key].score_num;
                cmp = if x < y { -1 } else if x > y { 1 } else { 0 };
            } else {
                let lhs = if chinese { st.rows[lhs_idx].cells_zh[col] } else { st.rows[lhs_idx].cells_en[col] };
                let rhs = if chinese { st.rows[key].cells_zh[col] } else { st.rows[key].cells_en[col] };
                cmp = cmp_str(lhs, rhs);
            }
            let out_of_order = if descending { cmp < 0 } else { cmp > 0 };
            if !out_of_order { break; }
            st.order[j + 1] = st.order[j];
            j -= 1;
        }
        st.order[j + 1] = key;
    }
    st.sort_col = col;
    st.sort_desc = descending;
}

fn render_check(ui: kui_ui::Ui&, eid: u64, name: const u8[:], checked: bool, p: kui::Paint, r: f32) -> kui_ui::El {
    var box_el = kui_ui::div(ui)
        .size(15.0)
        .rounded(min(r, 4.0))
        .border_1()
        .border_color(if checked { p.bright } else { p.line })
        .bg(if checked { p.bright } else { p.panel })
        .flex_row()
        .items_center()
        .justify_center();
    if checked {
        box_el = box_el.child(kui::glyph_icon(ui, kui::Glyph.Check, 11.0, p.inverse));
    }
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.CheckBox)
        .aria_label(name)
        .tab_index(0)
        .size(32.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(box_el)
}

fn render(st: SortableTable&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let fit_w: f32 = min(680.0, max(360.0, ui.viewport_w - 40.0));

    var sel_count: i64 = 0;
    for i in 0..5 {
        if st.selected[i] { sel_count += 1; }
    }
    let all_checked = sel_count == 5;

    let all_id = kui_ui::eid_child(base, "all");
    if ui.was_clicked(all_id) {
        let next = !all_checked;
        for i in 0..5 { st.selected[i] = next; }
    }

    for c in 0..5 {
        let hid = kui_ui::eid_index(kui_ui::eid_child(base, "heading"), c);
        if ui.was_clicked(hid) {
            let desc = st.sort_col == c && !st.sort_desc;
            sort_rows(st, c, desc, ui.chinese);
        }
    }

    for i in 0..5 {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "select"), i);
        if ui.was_clicked(cid) {
            st.selected[i] = !st.selected[i];
        }
    }

    // Recompute all_checked after clicks
    sel_count = 0;
    for i in 0..5 {
        if st.selected[i] { sel_count += 1; }
    }
    let all_now = sel_count == 5;

    var head = kui_ui::div(ui)
        .w_full()
        .h(36.0)
        .bg(p.stage)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(render_check(ui, all_id, kui::tr(ui, "Select all rows", "选择所有行"), all_now, p, r));

    for c in 0..5 {
        let hid = kui_ui::eid_index(kui_ui::eid_child(base, "heading"), c);
        let cname = kui::tr(ui, st.columns[c].name_en, st.columns[c].name_zh);
        let active = st.sort_col == c;
        var hbtn = kui_ui::div(ui)
            .id_u64(hid)
            .role(kgpui::Role.Button)
            .aria_label(cname)
            .tab_index(0)
            .flex_1()
            .min_w(0.0)
            .h_full()
            .px_pad(8.0)
            .flex_row()
            .items_center()
            .justify_start()
            .gap(4.0)
            .cursor_pointer()
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .child(
                kui_ui::text_el(ui, cname)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(if active { p.ink } else { p.secondary })
                    .truncate()
            );
        if active {
            hbtn = hbtn.child(
                kui_ui::div(ui)
                    .flex_none()
                    .child(kui::glyph_icon(
                        ui,
                        if st.sort_desc { kui::Glyph.Down } else { kui::Glyph.Up },
                        12.0,
                        p.faint
                    ))
            );
        }
        head = head.child(hbtn);
    }

    var table = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .child(head);

    for at in 0..5 {
        let ridx = st.order[at];
        let is_sel = st.selected[ridx];
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "select"), ridx);
        var line = kui_ui::div(ui)
            .w_full()
            .h(40.0)
            .bg(if is_sel { p.stage } else { p.panel })
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .child(render_check(ui, cid, kui::tr(ui, "Select row", "选择行"), is_sel, p, r));

        for c in 0..5 {
            let cell_txt = kui::tr(ui, st.rows[ridx].cells_en[c], st.rows[ridx].cells_zh[c]);
            line = line.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .px_pad(8.0)
                    .child(
                        kui_ui::text_el(ui, cell_txt)
                            .text_size(12.5)
                            .text_color(p.ink)
                            .truncate()
                    )
            );
        }
        table = table.child(line);
    }

    kui_ui::div(ui)
        .id_u64(base)
        .w(fit_w)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(12.0)
                .py_pad(10.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, st.title_en, st.title_zh))
                        .text_size(15.0)
                        .font_medium()
                        .text_color(p.ink)
                )
        )
        .child(table)
}

var g_st: SortableTable = SortableTable {
    id_str: "demo-sortable-data-table",
    title_en: "",
    title_zh: "",
    columns: [
        TableColumn { name_en: "", name_zh: "", numeric: false },
        TableColumn { name_en: "", name_zh: "", numeric: false },
        TableColumn { name_en: "", name_zh: "", numeric: false },
        TableColumn { name_en: "", name_zh: "", numeric: false },
        TableColumn { name_en: "", name_zh: "", numeric: false },
    ],
    rows: [
        TableRow { cells_en: ["", "", "", "", ""], cells_zh: ["", "", "", "", ""], score_num: 0.0 },
        TableRow { cells_en: ["", "", "", "", ""], cells_zh: ["", "", "", "", ""], score_num: 0.0 },
        TableRow { cells_en: ["", "", "", "", ""], cells_zh: ["", "", "", "", ""], score_num: 0.0 },
        TableRow { cells_en: ["", "", "", "", ""], cells_zh: ["", "", "", "", ""], score_num: 0.0 },
        TableRow { cells_en: ["", "", "", "", ""], cells_zh: ["", "", "", "", ""], score_num: 0.0 },
    ],
    order: [0, 1, 2, 3, 4],
    selected: [false, false, false, false, false],
    sort_col: -1,
    sort_desc: false,
};
var g_st_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_st_init {
        g_st = new("demo-sortable-data-table");
        g_st_init = true;
    }
    render(g_st, ui)
}
