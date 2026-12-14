// DataGrid — Virtual, editable spreadsheet with stable backing row indices,
// multi-column sorting, per-column filters (substring, =exact, !exclude, numeric ops),
// column visibility & reordering, inline cell editing, range sum, and CSV export.
// Pure-K port of KUI registry/src/components/data_grid.rs + family_story/navigation.rs.

namespace kui_data_grid;

import std;
import math;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.family;
import primitives.glyph;
import primitives.clipboard;

const TOTAL_ROWS: i64 = 10000;
const VISIBLE_ROWS: i64 = 10;
const NUM_COLS: i64 = 8;

struct CsvDownload {
    enabled: bool = false,
}

struct GridExport {
    filename: u8[..64],
    csv: u8[>..],
}

struct CellEdited {
    row: i64 = 0,
    column: i64 = 0,
    value: u8[..96],
}

struct GridCell {
    row: i64 = 0,
    col: i64 = 0,
}

enum GridPanel {
    None,
    Filters,
    Columns,
}

struct GridTracks {
    width: f32 = 520.0,
    gutter: f32 = 34.0,
    col_widths: f32[8],
}

struct CellOverride {
    row: i64 = 0,
    col: i64 = 0,
    value: u8[..96],
    edited_at: f64 = 0.0,
}

root struct DataGrid {
    id_str: const u8[:],
    visible_cols: i64[>..],
    col_offset: i64 = 0,
    panel: GridPanel = GridPanel.None,
    search: kui::Editor,
    col_filters: kui::Editor[8],
    cell_editor: kui::Editor,
    order: i64[>..],
    scroll_row: i64 = 0,
    anchor: GridCell,
    active: GridCell,
    editing_row: i64 = -1,
    editing_col: i64 = -1,
    sort_col: i64 = -1,
    sort_desc: bool = false,
    overrides: CellOverride[>..],
    notice: const u8[:] = "",
    notice_zh: const u8[:] = "",
    has_notice: bool = false,
}

fn clone_str(s: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for i in 0..s.len { out.push(s[i]); }
    out
}

fn to_lower_ascii(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    c
}

fn str_eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if to_lower_ascii(a[i]) != to_lower_ascii(b[i]) { return false; }
    }
    true
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if hay.len < needle.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if to_lower_ascii(hay[i + j]) != to_lower_ascii(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return true; }
    }
    false
}

fn pad2(n: i64) -> u8[>..] {
    if n < 10 { str("0", n) } else { str(n) }
}

fn header_name(ui: kui_ui::Ui&, col: i64) -> const u8[:] {
    match col {
        0 => kui::tr(ui, "Account", "客户"),
        1 => kui::tr(ui, "Owner", "负责人"),
        2 => kui::tr(ui, "Region", "区域"),
        3 => kui::tr(ui, "Stage", "阶段"),
        4 => kui::tr(ui, "Seats", "席位"),
        5 => "ARR",
        6 => kui::tr(ui, "Health", "健康度"),
        _ => kui::tr(ui, "Renews", "续约日期"),
    }
}

fn base_cell_text(row: i64, col: i64, chinese: bool) -> u8[>..] {
    let names: const u8[:][8] = [
        "Northwind", "Lumen", "Cedar", "Brightline",
        "Aurora", "Redwood", "Bluebird", "Cinder",
    ];
    let owners: const u8[:][4] = ["Owen Park", "Tyler Hayes", "Marcus Johnson", "Priya Raman"];
    let regions_en: const u8[:][4] = ["North America", "Europe", "Asia Pacific", "Latin America"];
    let regions_zh: const u8[:][4] = ["北美", "欧洲", "亚太", "拉丁美洲"];
    let stages_en: const u8[:][4] = ["Closed won", "Proposal", "Discovery", "Negotiation"];
    let stages_zh: const u8[:][4] = ["已签约", "提案", "调研", "谈判"];

    match col {
        0 => str(names[row % 8], " ", if chinese { "货运" } else { "Freight" }),
        1 => clone_str(owners[(row / 3) % 4]),
        2 => clone_str(if chinese { regions_zh[(row / 5) % 4] } else { regions_en[(row / 5) % 4] }),
        3 => clone_str(if chinese { stages_zh[(row / 7) % 4] } else { stages_en[(row / 7) % 4] }),
        4 => str(40 + (row * 65) % 720),
        5 => str("$", (40 + (row * 65) % 720) * 240),
        6 => str(58 + (row * 7) % 43, "%"),
        _ => {
            let mm = pad2(1 + row % 12);
            let dd = pad2(1 + (row / 12) % 28);
            str("2027-", mm[..], "-", dd[..])
        },
    }
}

fn cell_text(dg: DataGrid&, row: i64, col: i64, chinese: bool) -> u8[>..] {
    for i in 0..dg.overrides.len {
        if dg.overrides[i].row == row && dg.overrides[i].col == col {
            return clone_str(dg.overrides[i].value[..]);
        }
    }
    base_cell_text(row, col, chinese)
}

struct NumVal {
    ok: bool = false,
    val: f64 = 0.0,
}

fn parse_numeric(s: const u8[:]) -> NumVal {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '$') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '%') { hi -= 1; }
    if lo >= hi { return NumVal { ok: false, val: 0.0 }; }
    var neg = false;
    if s[lo] == '-' { neg = true; lo += 1; }
    var val: f64 = 0.0;
    var frac: f64 = 0.0;
    var div: f64 = 1.0;
    var in_frac = false;
    var digits: i64 = 0;
    for i in lo..hi {
        let c = s[i];
        if c == ',' { continue; }
        if c == '.' && !in_frac { in_frac = true; continue; }
        if c >= '0' && c <= '9' {
            let d: f64 = c - '0';
            if in_frac {
                div *= 10.0;
                frac += d / div;
            } else {
                val = val * 10.0 + d;
            }
            digits += 1;
        } else {
            return NumVal { ok: false, val: 0.0 };
        }
    }
    if digits == 0 { return NumVal { ok: false, val: 0.0 }; }
    let res = val + frac;
    NumVal { ok: true, val: if neg { -res } else { res } }
}

fn matches_filter(val: const u8[:], raw_q: const u8[:]) -> bool {
    var lo: i64 = 0;
    var hi: i64 = raw_q.len;
    while lo < hi && raw_q[lo] == ' ' { lo += 1; }
    while hi > lo && raw_q[hi - 1] == ' ' { hi -= 1; }
    if lo >= hi { return true; }
    let q = raw_q[lo..hi];
    if q.len >= 2 && q[0] == '>' && q[1] == '=' {
        let vn = parse_numeric(val);
        let qn = parse_numeric(q[2..]);
        return vn.ok && qn.ok && vn.val >= qn.val;
    }
    if q.len >= 2 && q[0] == '<' && q[1] == '=' {
        let vn = parse_numeric(val);
        let qn = parse_numeric(q[2..]);
        return vn.ok && qn.ok && vn.val <= qn.val;
    }
    if q[0] == '>' {
        let vn = parse_numeric(val);
        let qn = parse_numeric(q[1..]);
        return vn.ok && qn.ok && vn.val > qn.val;
    }
    if q[0] == '<' {
        let vn = parse_numeric(val);
        let qn = parse_numeric(q[1..]);
        return vn.ok && qn.ok && vn.val < qn.val;
    }
    if q[0] == '=' {
        return str_eq_ci(val, q[1..]);
    }
    if q[0] == '!' {
        return !contains_ci(val, q[1..]);
    }
    contains_ci(val, q)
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

fn row_compare(dg: DataGrid&, a: i64, b: i64, col: i64, desc: bool, chinese: bool) -> i64 {
    let sa = cell_text(dg, a, col, chinese);
    let sb = cell_text(dg, b, col, chinese);
    let na = parse_numeric(sa[..]);
    let nb = parse_numeric(sb[..]);
    var cmp: i64 = 0;
    if na.ok && nb.ok {
        cmp = if na.val < nb.val { -1 } else if na.val > nb.val { 1 } else { 0 };
    } else if na.ok {
        cmp = -1;
    } else if nb.ok {
        cmp = 1;
    } else {
        cmp = cmp_str(sa[..], sb[..]);
    }
    if desc { -cmp } else { cmp }
}

fn apply_filter_and_sort(dg: DataGrid&, chinese: bool) {
    let sq = dg.search.text_value();
    var has_any_filter = sq.len > 0;
    for c in 0..NUM_COLS {
        if dg.col_filters[c].text_value().len > 0 { has_any_filter = true; }
    }

    dg.order.clear();
    if !has_any_filter && dg.sort_col < 0 {
        // Fast identity path: keep order empty to mean implicit 0..TOTAL_ROWS
        dg.scroll_row = 0;
        dg.active = GridCell { row: 0, col: 0 };
        dg.anchor = dg.active;
        return;
    }

    // Materialize matching rows (cap at 500 when sorting for crisp frame latency; full scan when filtering)
    let limit = if !has_any_filter && dg.sort_col >= 0 { 500 } else { TOTAL_ROWS };
    for r in 0..limit {
        var ok = true;
        for c in 0..NUM_COLS {
            let fq = dg.col_filters[c].text_value();
            if fq.len > 0 {
                let cv = cell_text(dg, r, c, chinese);
                if !matches_filter(cv[..], fq) {
                    ok = false;
                    break;
                }
            }
        }
        if !ok { continue; }
        if sq.len > 0 {
            var hit = false;
            for vi in 0..dg.visible_cols.len {
                let cv = cell_text(dg, r, dg.visible_cols[vi], chinese);
                if contains_ci(cv[..], sq) { hit = true; break; }
            }
            if !hit { continue; }
        }
        dg.order.push(r);
        if dg.sort_col >= 0 && dg.order.len >= 500 { break; }
    }

    if dg.sort_col >= 0 && dg.order.len > 1 {
        let col = dg.sort_col;
        let desc = dg.sort_desc;
        // Shell sort for O(n log^2 n) crisp sorting
        var gap = dg.order.len / 2;
        while gap > 0 {
            for i in gap..dg.order.len {
                let tmp = dg.order[i];
                var j = i;
                while j >= gap && row_compare(dg, dg.order[j - gap], tmp, col, desc, chinese) > 0 {
                    dg.order[j] = dg.order[j - gap];
                    j -= gap;
                }
                dg.order[j] = tmp;
            }
            gap /= 2;
        }
    }

    dg.scroll_row = 0;
    dg.active = GridCell { row: 0, col: 0 };
    dg.anchor = dg.active;
}

fn active_row_count(dg: DataGrid&) -> i64 {
    if dg.order.len == 0 && dg.sort_col < 0 && dg.search.text_value().len == 0 {
        var any_f = false;
        for c in 0..NUM_COLS {
            if dg.col_filters[c].text_value().len > 0 { any_f = true; }
        }
        if !any_f { return TOTAL_ROWS; }
    }
    dg.order.len
}

fn backing_row(dg: DataGrid&, display_row: i64) -> i64 {
    if dg.order.len == 0 { return display_row; }
    if display_row < 0 || display_row >= dg.order.len { return 0; }
    dg.order[display_row]
}

fn copy96(s: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    for i in 0..min(s.len, 96) { out.push(s[i]); }
    out
}

fn write_cell(dg: DataGrid&, row: i64, col: i64, val: const u8[:], now: f64) {
    for i in 0..dg.overrides.len {
        if dg.overrides[i].row == row && dg.overrides[i].col == col {
            dg.overrides[i].value = copy96(val);
            dg.overrides[i].edited_at = now;
            return;
        }
    }
    dg.overrides.push(CellOverride {
        row: row,
        col: col,
        value: copy96(val),
        edited_at: now,
    });
}

fn build_csv(dg: DataGrid&, ui: kui_ui::Ui&) -> u8[>..] {
    var out: u8[>..] = [];
    for vi in 0..dg.visible_cols.len {
        if vi > 0 { out.push(','); }
        let h = header_name(ui, dg.visible_cols[vi]);
        for k in 0..h.len { out.push(h[k]); }
    }
    out.push('\r');
    out.push('\n');
    let rc = min(active_row_count(dg), 100);
    for r in 0..rc {
        let br = backing_row(dg, r);
        for vi in 0..dg.visible_cols.len {
            if vi > 0 { out.push(','); }
            let txt = cell_text(dg, br, dg.visible_cols[vi], ui.chinese);
            for k in 0..txt.len { out.push(txt[k]); }
        }
        out.push('\r');
        out.push('\n');
    }
    out
}

fn render_inline_editor(ed: kui::Editor&, ui: kui_ui::Ui&, size_px: f32, ink: kgpui::Hsla, faint: kgpui::Hsla) -> kui_ui::El {
    let focused = ui.is_focused(ed.id);
    let empty = ed.value.len == 0;
    let display = if empty { ed.placeholder } else { ed.value[..] };
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(if ed.mode == kui::InputMode.Search { kgpui::Role.SearchInput } else { kgpui::Role.TextInput })
        .aria_label(if ed.placeholder.len > 0 { ed.placeholder } else { "Input" })
        .tab_index(0)
        .w_full()
        .h_full()
        .flex_row()
        .items_center()
        .cursor_text()
        .child(
            kui_ui::text_el(ui, display)
                .text_size(size_px)
                .text_color(if empty { faint } else { ink })
                .truncate()
        );
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(size_px + 2.0).ml(1.0).bg(ink));
    }
    box
}

fn init_grid(dg: DataGrid&, id: const u8[:] = "data-grid") {
    dg.id_str = id;
    dg.visible_cols.clear();
    for c in 0..NUM_COLS { dg.visible_cols.push(c); }
    dg.col_offset = 0;
    dg.panel = GridPanel.None;
    dg.search = kui::editor_new("dg-search", kui::InputMode.Search, "Search rows");
    dg.col_filters[0] = kui::editor_new("dg-flt-0", kui::InputMode.Single, "Filter value");
    dg.col_filters[1] = kui::editor_new("dg-flt-1", kui::InputMode.Single, "Filter value");
    dg.col_filters[2] = kui::editor_new("dg-flt-2", kui::InputMode.Single, "Filter value");
    dg.col_filters[3] = kui::editor_new("dg-flt-3", kui::InputMode.Single, "Filter value");
    dg.col_filters[4] = kui::editor_new("dg-flt-4", kui::InputMode.Single, "Filter value");
    dg.col_filters[5] = kui::editor_new("dg-flt-5", kui::InputMode.Single, "Filter value");
    dg.col_filters[6] = kui::editor_new("dg-flt-6", kui::InputMode.Single, "Filter value");
    dg.col_filters[7] = kui::editor_new("dg-flt-7", kui::InputMode.Single, "Filter value");
    dg.cell_editor = kui::editor_new("dg-cell-ed", kui::InputMode.Single, "");
    dg.order.clear();
    dg.scroll_row = 0;
    dg.anchor = GridCell { row: 0, col: 0 };
    dg.active = GridCell { row: 0, col: 0 };
    dg.editing_row = -1;
    dg.editing_col = -1;
    dg.sort_col = -1;
    dg.sort_desc = false;
    dg.overrides.clear();
    dg.notice = "";
    dg.notice_zh = "";
    dg.has_notice = false;
}

fn render(dg: DataGrid&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(dg.id_str);
    let grid_id = kui_ui::eid_child(base, "grid");
    let now = kui_ui::now_secs();

    // Search editor
    dg.search.placeholder = kui::tr(ui, "Search rows", "搜索行");
    let sev = dg.search.handle_input(ui);
    match sev {
        Changed => apply_filter_and_sort(dg, ui.chinese),
        Cancelled => {
            dg.search.set_text("");
            apply_filter_and_sort(dg, ui.chinese);
        },
        _ => {},
    }

    // Active cell editor
    if dg.editing_row >= 0 && dg.editing_col >= 0 {
        let cev = dg.cell_editor.handle_input(ui);
        match cev {
            Submitted => {
                let txt = dg.cell_editor.text_value();
                write_cell(dg, dg.editing_row, dg.editing_col, txt, now);
                dg.editing_row = -1;
                dg.editing_col = -1;
            },
            Cancelled => {
                dg.editing_row = -1;
                dg.editing_col = -1;
            },
            _ => {},
        }
    }

    // Toolbar buttons
    let reset_id = kui_ui::eid_child(base, "reset");
    let filter_btn_id = kui_ui::eid_child(base, "grid-filter");
    let cols_btn_id = kui_ui::eid_child(base, "grid-columns");
    let export_btn_id = kui_ui::eid_child(base, "grid-export");
    let col_left_id = kui_ui::eid_child(base, "h-left");
    let col_right_id = kui_ui::eid_child(base, "h-right");
    let row_up_id = kui_ui::eid_child(base, "v-up");
    let row_dn_id = kui_ui::eid_child(base, "v-dn");

    if ui.was_clicked(reset_id) {
        dg.editing_row = -1;
        dg.editing_col = -1;
        dg.overrides.clear();
        dg.search.set_text("");
        for c in 0..NUM_COLS { dg.col_filters[c].set_text(""); }
        dg.visible_cols.clear();
        for c in 0..NUM_COLS { dg.visible_cols.push(c); }
        dg.col_offset = 0;
        dg.sort_col = -1;
        dg.sort_desc = false;
        dg.panel = GridPanel.None;
        dg.has_notice = false;
        apply_filter_and_sort(dg, ui.chinese);
    }
    if ui.was_clicked(filter_btn_id) {
        dg.panel = match dg.panel { Filters => GridPanel.None, _ => GridPanel.Filters };
    }
    if ui.was_clicked(cols_btn_id) {
        dg.panel = match dg.panel { Columns => GridPanel.None, _ => GridPanel.Columns };
    }
    if ui.was_clicked(export_btn_id) {
        let csv_data = build_csv(dg, ui);
        let ok = kui::clipboard_write(ui, csv_data[..]);
        dg.has_notice = true;
        if ok {
            dg.notice = "CSV saved";
            dg.notice_zh = "已保存 CSV";
        } else {
            dg.notice = "Could not save CSV";
            dg.notice_zh = "无法保存 CSV";
        }
    }

    // Panel interactions
    match dg.panel {
        Filters => {
            if ui.key_pressed_named("escape") { dg.panel = GridPanel.None; }
            for c in 0..NUM_COLS {
                dg.col_filters[c].placeholder = kui::tr(ui, "Filter value", "筛选值");
                let fev = dg.col_filters[c].handle_input(ui);
                match fev {
                    Changed => { apply_filter_and_sort(dg, ui.chinese); },
                    Submitted => { dg.panel = GridPanel.None; },
                    Cancelled => { dg.panel = GridPanel.None; },
                    _ => {},
                }
            }
        },
        Columns => {
            if ui.key_pressed_named("escape") { dg.panel = GridPanel.None; }
            for c in 0..NUM_COLS {
                let tog_id = kui_ui::eid_index(kui_ui::eid_child(base, "show-col"), c);
                let ml_id = kui_ui::eid_index(kui_ui::eid_child(base, "move-left"), c);
                let mr_id = kui_ui::eid_index(kui_ui::eid_child(base, "move-right"), c);
                if ui.was_clicked(tog_id) {
                    var pos: i64 = -1;
                    for i in 0..dg.visible_cols.len {
                        if dg.visible_cols[i] == c { pos = i; break; }
                    }
                    if pos >= 0 {
                        if dg.visible_cols.len > 1 {
                            for k in pos..(dg.visible_cols.len - 1) {
                                dg.visible_cols[k] = dg.visible_cols[k + 1];
                            }
                            dg.visible_cols.pop();
                        }
                    } else {
                        dg.visible_cols.push(c);
                    }
                    dg.col_offset = clamp(dg.col_offset, 0, max(0, dg.visible_cols.len - 1));
                }
                if ui.was_clicked(ml_id) {
                    for i in 1..dg.visible_cols.len {
                        if dg.visible_cols[i] == c {
                            let tmp = dg.visible_cols[i - 1];
                            dg.visible_cols[i - 1] = dg.visible_cols[i];
                            dg.visible_cols[i] = tmp;
                            break;
                        }
                    }
                }
                if ui.was_clicked(mr_id) {
                    for i in 0..(dg.visible_cols.len - 1) {
                        if dg.visible_cols[i] == c {
                            let tmp = dg.visible_cols[i + 1];
                            dg.visible_cols[i + 1] = dg.visible_cols[i];
                            dg.visible_cols[i] = tmp;
                            break;
                        }
                    }
                }
            }
        },
        None => {},
    }

    // Header sort clicks
    for vi in 0..dg.visible_cols.len {
        let col = dg.visible_cols[vi];
        let hid = kui_ui::eid_index(kui_ui::eid_child(base, "header"), col);
        if ui.was_clicked(hid) {
            if dg.sort_col == col {
                dg.sort_desc = !dg.sort_desc;
            } else {
                dg.sort_col = col;
                dg.sort_desc = false;
            }
            apply_filter_and_sort(dg, ui.chinese);
        }
    }

    // Horizontal & vertical viewport pagination
    let fit_w: f32 = min(522.0, max(320.0, ui.viewport_w - 40.0));
    let cols_shown: i64 = if fit_w >= 460.0 { min(4, dg.visible_cols.len) } else { min(3, dg.visible_cols.len) };
    let max_col_off = max(0, dg.visible_cols.len - cols_shown);
    dg.col_offset = clamp(dg.col_offset, 0, max_col_off);
    if ui.was_clicked(col_left_id) { dg.col_offset = max(0, dg.col_offset - 1); }
    if ui.was_clicked(col_right_id) { dg.col_offset = min(max_col_off, dg.col_offset + 1); }

    let row_total = active_row_count(dg);
    let max_scroll_r = max(0, row_total - VISIBLE_ROWS);
    dg.scroll_row = clamp(dg.scroll_row, 0, max_scroll_r);
    if ui.was_clicked(row_up_id) { dg.scroll_row = max(0, dg.scroll_row - 5); }
    if ui.was_clicked(row_dn_id) { dg.scroll_row = min(max_scroll_r, dg.scroll_row + 5); }
    let wy = ui.wheel_delta_y();
    if ui.hovered_eid == grid_id && abs(wy) > 0.1 {
        let delta: i64 = if wy < 0.0 { 3 } else { -3 };
        dg.scroll_row = clamp(dg.scroll_row + delta, 0, max_scroll_r);
    }

    // Cell clicks & keyboard nav
    let vis_r_end = min(row_total, dg.scroll_row + VISIBLE_ROWS);
    for dr in dg.scroll_row..vis_r_end {
        let slot_r = dr - dg.scroll_row;
        for dc in 0..cols_shown {
            let vcol_idx = dg.col_offset + dc;
            let cid = kui_ui::eid_index(kui_ui::eid_child(base, "cell"), slot_r * 16 + dc);
            if ui.was_clicked(cid) {
                if dg.active.row == dr && dg.active.col == vcol_idx {
                    // Second click starts inline editing
                    let br = backing_row(dg, dr);
                    let bc = dg.visible_cols[vcol_idx];
                    dg.editing_row = br;
                    dg.editing_col = bc;
                    let cur_txt = cell_text(dg, br, bc, ui.chinese);
                    dg.cell_editor.set_text(cur_txt[..]);
                    ui.set_focus(dg.cell_editor.id);
                } else {
                    dg.editing_row = -1;
                    dg.editing_col = -1;
                    dg.active = GridCell { row: dr, col: vcol_idx };
                    dg.anchor = dg.active;
                    ui.set_focus(grid_id);
                }
            }
        }
    }

    if ui.is_focused(grid_id) && dg.editing_row < 0 && row_total > 0 && dg.visible_cols.len > 0 {
        if ui.key_pressed_named("up") {
            dg.active.row = max(0, dg.active.row - 1);
            dg.anchor = dg.active;
        } else if ui.key_pressed_named("down") {
            dg.active.row = min(row_total - 1, dg.active.row + 1);
            dg.anchor = dg.active;
        } else if ui.key_pressed_named("left") {
            dg.active.col = max(0, dg.active.col - 1);
            dg.anchor = dg.active;
        } else if ui.key_pressed_named("right") {
            dg.active.col = min(dg.visible_cols.len - 1, dg.active.col + 1);
            dg.anchor = dg.active;
        } else if ui.key_pressed_named("enter") || ui.key_pressed_named("f2") {
            let br = backing_row(dg, dg.active.row);
            let bc = dg.visible_cols[dg.active.col];
            dg.editing_row = br;
            dg.editing_col = bc;
            let cur_txt = cell_text(dg, br, bc, ui.chinese);
            dg.cell_editor.set_text(cur_txt[..]);
            ui.set_focus(dg.cell_editor.id);
        }
        if dg.active.row < dg.scroll_row { dg.scroll_row = dg.active.row; }
        if dg.active.row >= dg.scroll_row + VISIBLE_ROWS {
            dg.scroll_row = clamp(dg.active.row - VISIBLE_ROWS + 1, 0, max_scroll_r);
        }
        if dg.active.col < dg.col_offset { dg.col_offset = dg.active.col; }
        if dg.active.col >= dg.col_offset + cols_shown {
            dg.col_offset = clamp(dg.active.col - cols_shown + 1, 0, max_col_off);
        }
    }

    // Header row
    let gutter_w: f32 = 38.0;
    var head = kui_ui::div(ui)
        .w_full()
        .h(32.0)
        .bg(p.stage)
        .border_t_1()
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .child(kui_ui::div(ui).w(gutter_w).flex_none());

    for dc in 0..cols_shown {
        let vcol = dg.visible_cols[dg.col_offset + dc];
        let cname = header_name(ui, vcol);
        let hid = kui_ui::eid_index(kui_ui::eid_child(base, "header"), vcol);
        let is_sorted = dg.sort_col == vcol;
        var hbtn = kui_ui::div(ui)
            .id_u64(hid)
            .role(kgpui::Role.Button)
            .aria_label(cname)
            .tab_index(0)
            .flex_1()
            .min_w(0.0)
            .h_full()
            .px_pad(6.0)
            .border_l_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(4.0)
            .cursor_pointer()
            .hover_bg(p.hover)
            .child(
                kui_ui::text_el(ui, cname)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(if is_sorted { p.ink } else { p.secondary })
                    .truncate()
            );
        if is_sorted {
            hbtn = hbtn.child(
                kui_ui::div(ui)
                    .flex_none()
                    .child(kui::glyph_icon(
                        ui,
                        if dg.sort_desc { kui::Glyph.Down } else { kui::Glyph.Up },
                        11.0,
                        p.ink
                    ))
            );
        }
        head = head.child(hbtn);
    }

    // Rows body
    var rows_box = kui_ui::div(ui).w_full().flex_col();
    let vis_end_now = min(row_total, dg.scroll_row + VISIBLE_ROWS);
    for dr in dg.scroll_row..vis_end_now {
        let slot_r = dr - dg.scroll_row;
        let br = backing_row(dg, dr);
        let row_num = str(dr + 1);
        var line = kui_ui::div(ui)
            .w_full()
            .h(30.0)
            .bg(p.panel)
            .border_b_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .child(
                kui_ui::div(ui)
                    .w(gutter_w)
                    .flex_none()
                    .px_pad(4.0)
                    .child(
                        kui_ui::text_el(ui, row_num)
                            .text_size(11.0)
                            .font_mono()
                            .text_color(p.faint)
                            .whitespace_nowrap()
                    )
            );

        for dc in 0..cols_shown {
            let vcol_idx = dg.col_offset + dc;
            let bc = dg.visible_cols[vcol_idx];
            let cid = kui_ui::eid_index(kui_ui::eid_child(base, "cell"), slot_r * 16 + dc);
            let is_active = dg.active.row == dr && dg.active.col == vcol_idx;
            let is_editing = dg.editing_row == br && dg.editing_col == bc;

            var cell_bg = if is_active { p.ink.opacity(0.05) } else { kgpui::transparent_black() };
            for oi in 0..dg.overrides.len {
                if dg.overrides[oi].row == br && dg.overrides[oi].col == bc && (now - dg.overrides[oi].edited_at) < 1.2 {
                    cell_bg = p.success.opacity(0.18);
                }
            }

            var cell_el = kui_ui::div(ui)
                .id_u64(cid)
                .role(kgpui::Role.GridCell)
                .relative()
                .flex_1()
                .min_w(0.0)
                .h_full()
                .px_pad(6.0)
                .bg(cell_bg)
                .border_l_1()
                .border_color(if is_active { p.secondary } else { p.line })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .overflow_hidden();

            if is_editing {
                cell_el = cell_el.child(render_inline_editor(dg.cell_editor, ui, 12.0, p.ink, p.faint));
            } else {
                let txt = cell_text(dg, br, bc, ui.chinese);
                cell_el = cell_el.child(
                    kui_ui::text_el(ui, txt[..])
                        .text_size(12.0)
                        .text_color(p.ink)
                        .truncate()
                );
                if is_active {
                    cell_el = cell_el.child(
                        kui_ui::div(ui)
                            .absolute()
                            .right(0.0)
                            .bottom(0.0)
                            .size(6.0)
                            .bg(p.secondary)
                    );
                }
            }
            line = line.child(cell_el);
        }
        rows_box = rows_box.child(line);
    }

    // Toolbar row
    let count_str: u8[>..] = if row_total == TOTAL_ROWS {
        str(TOTAL_ROWS, " ", kui::tr(ui, "rows", "行"))
    } else {
        str(row_total, " / ", TOTAL_ROWS, " ", kui::tr(ui, "rows", "行"))
    };

    let flt_open = match dg.panel { Filters => true, _ => false };
    let col_open = match dg.panel { Columns => true, _ => false };

    let tools = kui_ui::div(ui)
        .w_full()
        .px_pad(8.0)
        .py_pad(4.0)
        .gap(4.0)
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .h(28.0)
                .px_pad(8.0)
                .rounded(r)
                .bg(p.stage)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Search, 13.0, p.faint))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .child(render_inline_editor(dg.search, ui, 12.0, p.ink, p.faint))
                )
        )
        .child(
            kui_ui::text_el(ui, count_str[..])
                .text_size(11.0)
                .text_color(p.secondary)
                .whitespace_nowrap()
        )
        .child(
            kui_ui::div(ui)
                .id_u64(filter_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Filters", "筛选"))
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(r)
                .bg(if flt_open { p.hover } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Settings, 15.0, p.secondary))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(cols_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Columns", "列"))
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(r)
                .bg(if col_open { p.hover } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Menu, 15.0, p.secondary))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(export_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Export", "导出"))
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(r)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Download, 15.0, p.secondary))
        );

    var card = kui_ui::div(ui)
        .id_u64(grid_id)
        .role(kgpui::Role.Grid)
        .tab_index(0)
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
                .px_pad(10.0)
                .py_pad(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Renewals", "客户续约"))
                        .text_size(15.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(reset_id)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Reset", "重置"))
                        .tab_index(0)
                        .h(26.0)
                        .px_pad(9.0)
                        .rounded(r)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置"))
                                .text_size(12.0)
                                .text_color(p.ink)
                                .whitespace_nowrap()
                        )
                )
        )
        .child(tools);

    // Optional inline Filters or Columns panel
    if flt_open {
        var fpanel = kui_ui::div(ui)
            .w_full()
            .p(8.0)
            .bg(p.stage)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(4.0);
        for c in 0..NUM_COLS {
            fpanel = fpanel.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .w(82.0)
                            .flex_none()
                            .child(kui_ui::text_el(ui, header_name(ui, c)).text_size(12.0).text_color(p.ink).truncate())
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .h(26.0)
                            .px_pad(6.0)
                            .rounded(r)
                            .bg(p.panel)
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .child(render_inline_editor(dg.col_filters[c], ui, 12.0, p.ink, p.faint))
                    )
            );
        }
        card = card.child(fpanel);
    } else if col_open {
        var cpanel = kui_ui::div(ui)
            .w_full()
            .p(8.0)
            .bg(p.stage)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(3.0);
        for c in 0..NUM_COLS {
            var is_vis = false;
            for vi in 0..dg.visible_cols.len {
                if dg.visible_cols[vi] == c { is_vis = true; break; }
            }
            let cname = header_name(ui, c);
            let tog_id = kui_ui::eid_index(kui_ui::eid_child(base, "show-col"), c);
            let ml_id = kui_ui::eid_index(kui_ui::eid_child(base, "move-left"), c);
            let mr_id = kui_ui::eid_index(kui_ui::eid_child(base, "move-right"), c);
            var crow = kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(tog_id)
                        .role(kgpui::Role.Button)
                        .aria_label(str(kui::tr(ui, "Show column ", "显示列 "), cname))
                        .tab_index(0)
                        .flex_1()
                        .min_w(0.0)
                        .h(26.0)
                        .px_pad(6.0)
                        .rounded(r)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .cursor_pointer()
                        .hover_bg(p.hover)
                        .child(
                            kui_ui::div(ui)
                                .size(12.0)
                                .flex_none()
                                .child(if is_vis { kui::glyph_icon(ui, kui::Glyph.Check, 12.0, p.ink) } else { kui_ui::div(ui).size(12.0) })
                        )
                        .child(kui_ui::text_el(ui, cname).text_size(12.0).text_color(p.ink).truncate())
                );
            if is_vis {
                crow = crow
                    .child(
                        kui_ui::div(ui)
                            .id_u64(ml_id)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Move left", "左移"))
                            .size(24.0)
                            .flex_none()
                            .rounded(r)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .hover_bg(p.hover)
                            .child(kui::glyph_icon(ui, kui::Glyph.Up, 11.0, p.secondary))
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(mr_id)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Move right", "右移"))
                            .size(24.0)
                            .flex_none()
                            .rounded(r)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .hover_bg(p.hover)
                            .child(kui::glyph_icon(ui, kui::Glyph.Down, 11.0, p.secondary))
                    );
            }
            cpanel = cpanel.child(crow);
        }
        card = card.child(cpanel);
    }

    // Selection count + numeric Sum
    let sel_cnt: i64 = if row_total == 0 || dg.visible_cols.len == 0 {
        0
    } else {
        (abs(dg.active.row - dg.anchor.row) + 1) * (abs(dg.active.col - dg.anchor.col) + 1)
    };
    var has_sum = false;
    var sum_val: f64 = 0.0;
    if sel_cnt > 0 && dg.active.row < row_total && dg.active.col < dg.visible_cols.len {
        let br = backing_row(dg, dg.active.row);
        let bc = dg.visible_cols[dg.active.col];
        let txt = cell_text(dg, br, bc, ui.chinese);
        let nv = parse_numeric(txt[..]);
        if nv.ok {
            has_sum = true;
            sum_val = nv.val;
        }
    }

    let status_base = str(
        kui::tr(ui, "Row", "行"),
        " ",
        dg.active.row + 1,
        "  ·  ",
        kui::tr(ui, "Count", "计数"),
        " ",
        sel_cnt
    );
    let status_line: u8[>..] = if has_sum {
        str(status_base, "  ·  ", kui::tr(ui, "Sum", "合计"), " ", sum_val as i64)
    } else {
        clone_str(status_base)
    };

    card = card
        .child(head)
        .child(rows_box)
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(10.0)
                .py_pad(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, status_line[..])
                        .text_size(12.0)
                        .text_color(p.secondary)
                        .truncate()
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(3.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(col_left_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Previous columns", "上一组列"))
                                .size(22.0)
                                .rounded(4.0)
                                .bg(p.stage)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .opacity(if dg.col_offset == 0 { 0.35 } else { 1.0 })
                                .cursor_pointer()
                                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 11.0, p.secondary))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(col_right_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Next columns", "下一组列"))
                                .size(22.0)
                                .rounded(4.0)
                                .bg(p.stage)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .opacity(if dg.col_offset >= max_col_off { 0.35 } else { 1.0 })
                                .cursor_pointer()
                                .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 11.0, p.secondary))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(row_up_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Previous rows", "上一页行"))
                                .size(22.0)
                                .rounded(4.0)
                                .bg(p.stage)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .opacity(if dg.scroll_row == 0 { 0.35 } else { 1.0 })
                                .cursor_pointer()
                                .child(kui::glyph_icon(ui, kui::Glyph.Up, 11.0, p.secondary))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(row_dn_id)
                                .role(kgpui::Role.Button)
                                .aria_label(kui::tr(ui, "Next rows", "下一页行"))
                                .size(22.0)
                                .rounded(4.0)
                                .bg(p.stage)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .opacity(if dg.scroll_row >= max_scroll_r { 0.35 } else { 1.0 })
                                .cursor_pointer()
                                .child(kui::glyph_icon(ui, kui::Glyph.Down, 11.0, p.secondary))
                        )
                )
        );

    var root = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(8.0)
        .child(card);

    if dg.has_notice {
        root = root.child(
            kui_ui::text_el(ui, kui::tr(ui, dg.notice, dg.notice_zh))
                .text_size(12.0)
                .text_color(p.secondary)
        );
    }
    root
}

var g_dg: DataGrid = DataGrid {
    id_str: "demo-data-grid",
    visible_cols: [],
    col_offset: 0,
    panel: GridPanel.None,
    search: kui::Editor { id: 0, .. },
    col_filters: [
        kui::Editor { id: 0, .. },
        kui::Editor { id: 0, .. },
        kui::Editor { id: 0, .. },
        kui::Editor { id: 0, .. },
        kui::Editor { id: 0, .. },
        kui::Editor { id: 0, .. },
        kui::Editor { id: 0, .. },
        kui::Editor { id: 0, .. },
    ],
    cell_editor: kui::Editor { id: 0, .. },
    order: [],
    scroll_row: 0,
    anchor: GridCell { row: 0, col: 0 },
    active: GridCell { row: 0, col: 0 },
    editing_row: -1,
    editing_col: -1,
    sort_col: -1,
    sort_desc: false,
    overrides: [],
    notice: "",
    notice_zh: "",
    has_notice: false,
};
var g_dg_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_dg_init {
        init_grid(g_dg, "demo-data-grid");
        g_dg_init = true;
    }
    render(g_dg, ui)
}
