// DataTable — Spreadsheet-grade data table with cell-range selection, in-place editing,
// tag picker popover, TSV copy/paste, undo/redo history, row checkboxes, and column sorting.
// Source-to-source pure-K port of KUI registry/src/components/data_table.rs.

namespace kui_data_table;

import std;
import math;
import kgpui;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

let TITLE_BADGE_SVG: const u8[:] = "<rect x=\"2\" y=\"2\" width=\"16\" height=\"16\" rx=\"4.5\" fill=\"#0060e2\"/><path d=\"M6 7.5h8M6 10h8M6 12.5h5\" stroke=\"#ffffff\" stroke-width=\"1.4\" stroke-linecap=\"round\" fill=\"none\"/>";
let UNDO_SVG: const u8[:] = "<path d=\"M5.5 3.5 2.5 6.5l3 3M2.5 6.5h7a3.5 3.5 0 0 1 0 7H7\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let REDO_SVG: const u8[:] = "<path d=\"m10.5 3.5 3 3-3 3M13.5 6.5h-7a3.5 3.5 0 0 0 0 7H9\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let MINUS_TINY_SVG: const u8[:] = "<path d=\"M4 8h8\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" fill=\"none\"/>";
let COL_TEXT_SVG: const u8[:] = "<path d=\"M3 4h10M3 7h10M3 10h10M3 13h6\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\" fill=\"none\"/>";
let COL_TAG_SVG: const u8[:] = "<path d=\"M3 3h4v4H3zM9 3h4v4H9zM3 9h4v4H3zM9 9h4v4H9z\" stroke=\"currentColor\" stroke-width=\"1.25\" stroke-linejoin=\"round\" fill=\"none\"/>";
let COL_LINK_SVG: const u8[:] = "<path d=\"M6.5 9.5l3-3M7.25 4.75l1-1a2.5 2.5 0 0 1 3.5 3.5l-1 1M8.75 11.25l-1 1a2.5 2.5 0 0 1-3.5-3.5l1-1\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\" fill=\"none\"/>";
let COL_CALENDAR_SVG: const u8[:] = "<path d=\"M3 4.5h10v9H3zM3 7.5h10M6 2.5v3M10 2.5v3\" stroke=\"currentColor\" stroke-width=\"1.25\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let COL_NUMBER_SVG: const u8[:] = "<path d=\"M5.5 2.8 4.3 13.2M11.7 2.8l-1.2 10.4M2.8 6.2h10.4M2.3 9.8h10.4\" stroke=\"currentColor\" stroke-width=\"1.25\" stroke-linecap=\"round\" fill=\"none\"/>";
let SORT_DOWN_SVG: const u8[:] = "<path d=\"M8 3.5v9M5 9.5l3 3 3-3\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let SORT_UP_SVG: const u8[:] = "<path d=\"M8 12.5v-9M5 6.5l3-3 3 3\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let PLUS_ROW_SVG: const u8[:] = "<path d=\"M8 3.5v9M3.5 8h9\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" fill=\"none\"/>";
let FRAMER_INNER_SVG: const u8[:] = "<path d=\"M4 0h16v8h-8zM4 8h8l8 8H4zM4 16h8v8z\" fill=\"currentColor\"/>";
let LOOM_LOGO_SVG: const u8[:] = "<path d=\"M24 10.665h-7.018l6.078-3.509-1.335-2.312-6.078 3.509 3.508-6.077L16.843.94l-3.508 6.077V0h-2.67v7.018L7.156.94 4.844 2.275l3.509 6.077-6.078-3.508L.94 7.156l6.078 3.509H0v2.67h7.017L.94 16.844l1.335 2.313 6.077-3.508-3.509 6.077 2.312 1.335 3.509-6.078V24h2.67v-7.017l3.508 6.077 2.312-1.335-3.509-6.078 6.078 3.509 1.335-2.313-6.077-3.508h7.017v-2.67H24zm-12 4.966a3.645 3.645 0 1 1 0-7.29 3.645 3.645 0 0 1 0 7.29z\" fill=\"#625DF5\"/>";

let MAX_UNDO_STEPS: i64 = 16;
let MAX_ROWS: i64 = 24;
let MAX_COLS: i64 = 6;

/// Cell value presentation and editing behavior for a `DataColumn`.
enum DataColumnType {
    Title,
    Tag,
    Link,
    Number,
    Text,
}

/// Semantic badge color tone for `DataColumnType.Tag` values.
enum DataTagTone {
    Blue,
    Violet,
    Pink,
    Green,
    Amber,
    Gray,
}

fn tag_tone_bg(tone: DataTagTone, dark: bool) -> kgpui::Hsla {
    match tone {
        Blue => if dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.16) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.08) },
        Violet => if dark { kgpui::hsla(268.0 / 360.0, 0.78, 0.74, 0.18) } else { kgpui::hsla(272.0 / 360.0, 0.85, 0.63, 0.10) },
        Pink => if dark { kgpui::hsla(327.0 / 360.0, 0.81, 0.68, 0.16) } else { kgpui::hsla(327.0 / 360.0, 0.84, 0.59, 0.09) },
        Green => if dark { kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.15) } else { kgpui::hsla(145.0 / 360.0, 0.49, 0.58, 0.11) },
        Amber => if dark { kgpui::hsla(46.0 / 360.0, 0.75, 0.60, 0.15) } else { kgpui::hsla(45.0 / 360.0, 1.0, 0.45, 0.12) },
        Gray => if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.05) },
    }
}

fn tag_tone_fg(tone: DataTagTone, dark: bool) -> kgpui::Hsla {
    match tone {
        Blue => if dark { kui_ui::rgb(0x8bcbfe) } else { kui_ui::rgb(0x0190fe) },
        Violet => if dark { kui_ui::rgb(0xb98af0) } else { kui_ui::rgb(0x8a35d6) },
        Pink => if dark { kui_ui::rgb(0xf06db5) } else { kui_ui::rgb(0xc21f78) },
        Green => if dark { kui_ui::rgb(0x7dcf9f) } else { kui_ui::rgb(0x1e8a4f) },
        Amber => if dark { kui_ui::rgb(0xe6c24d) } else { kui_ui::rgb(0x8f6c00) },
        Gray => if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.62) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.61) },
    }
}

/// Leading header glyph displayed beside a `DataColumn` label.
enum DataColumnIcon {
    None,
    Text,
    Tag,
    Link,
    Calendar,
    Number,
}

/// Optional leading brand or app mark rendered in `DataColumnType.Title` cells.
enum DataRowLogo {
    None,
    Figma,
    Linear,
    Vercel,
    Framer,
    Loom,
}

/// Active sort order on a `DataTable` column.
enum SortDirection {
    None,
    Asc,
    Desc,
}

/// Zero-based `(row, col)` coordinate in the visible grid of `DataTable`.
struct DataCellPos {
    row: i64 = 0,
    col: i64 = 0,
}

/// Column definition for `DataTable`.
struct DataColumn {
    key: u8[..32] = [],
    label: u8[..48] = [],
    icon: DataColumnIcon = DataColumnIcon.Text,
    width: f32 = 148.0,
    col_type: DataColumnType = DataColumnType.Text,
    editable: bool = true,
    option_count: i64 = 0,
    options: u8[..32][8] = [[]; 8],
}

/// Single record row inside `DataTable`.
struct DataRow {
    id: u8[..32] = [],
    logo: DataRowLogo = DataRowLogo.None,
    checked: bool = false,
    cells: u8[..64][6] = [[]; 6],
}

/// Typed interaction and mutation events emitted by `DataTable`.
enum DataTableEvent {
    None,
    RowsChanged,
    CellEdited,
    SelectionChanged,
    RangeChanged,
    SortChanged,
    Copied,
    Pasted,
}

struct TableSnapshot {
    row_count: i64 = 0,
    rows: DataRow[24] = [DataRow { .. }; 24],
}

enum MoveAfterCommit {
    Stay,
    Down,
    NextCol,
}

fn set_u8_32(dst: u8[..32]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 32);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_48(dst: u8[..48]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 48);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_64(dst: u8[..64]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 64);
    for i in 0..n { dst.push(src[i]); }
}

fn set_u8_96(dst: u8[..96]&, src: const u8[:]) {
    dst.resize(0);
    let n = min(src.len, 96);
    for i in 0..n { dst.push(src[i]); }
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

fn cmp_ci(a: const u8[:], b: const u8[:]) -> i64 {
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

fn is_trimmed_empty(s: const u8[:]) -> bool {
    for i in 0..s.len {
        if s[i] != ' ' && s[i] != '\t' && s[i] != '\n' { return false; }
    }
    true
}

fn tag_tone_for_label(lbl: const u8[:]) -> DataTagTone {
    if bytes_eq(lbl, "Design") { return DataTagTone.Violet; }
    if bytes_eq(lbl, "Issue tracking") { return DataTagTone.Blue; }
    if bytes_eq(lbl, "Hosting") { return DataTagTone.Gray; }
    if bytes_eq(lbl, "Website") { return DataTagTone.Pink; }
    if bytes_eq(lbl, "Video") { return DataTagTone.Green; }
    if bytes_eq(lbl, "Analytics") { return DataTagTone.Amber; }
    DataTagTone.Gray
}

struct NumParse {
    ok: bool = false,
    val: f64 = 0.0,
}

fn parse_numeric(raw: const u8[:]) -> NumParse {
    var i: i64 = 0;
    while i < raw.len && (raw[i] == ' ' || raw[i] == '$' || raw[i] == ',') { i += 1; }
    if i >= raw.len { return NumParse { ok: false, val: 0.0 }; }
    var neg = false;
    if raw[i] == '-' { neg = true; i += 1; }
    var int_p: f64 = 0.0;
    var frac_p: f64 = 0.0;
    var frac_d: f64 = 1.0;
    var in_frac = false;
    var digits: i64 = 0;
    while i < raw.len {
        let c = raw[i];
        if c == ',' || c == ' ' || c == '%' { i += 1; continue; }
        if c == '.' && !in_frac { in_frac = true; i += 1; continue; }
        if c >= '0' && c <= '9' {
            if in_frac {
                frac_p = frac_p * 10.0 + (c - '0');
                frac_d *= 10.0;
            } else {
                int_p = int_p * 10.0 + (c - '0');
            }
            digits += 1;
            i += 1;
        } else {
            return NumParse { ok: false, val: 0.0 };
        }
    }
    if digits == 0 { return NumParse { ok: false, val: 0.0 }; }
    var v = int_p + frac_p / frac_d;
    if neg { v = -v; }
    NumParse { ok: true, val: v }
}

root struct DataTable {
    initialized: bool = false,
    id_str: u8[..64] = [],
    title: u8[..64] = [],
    columns: DataColumn[>..] = [],
    rows: DataRow[>..] = [],
    editable: bool = true,
    loading: bool = false,
    empty: bool = false,
    has_sel: bool = false,
    anchor_cell: DataCellPos = DataCellPos { .. },
    active_cell: DataCellPos = DataCellPos { .. },
    dragging_cells: bool = false,
    editing_active: bool = false,
    editing_cell: DataCellPos = DataCellPos { .. },
    tag_picker_open: bool = false,
    tag_picker_cell: DataCellPos = DataCellPos { .. },
    tag_picker_hi: i64 = 0,
    sort_col: i64 = -1,
    sort_dir: SortDirection = SortDirection.None,
    undo_stack: TableSnapshot[>..] = [],
    redo_stack: TableSnapshot[>..] = [],
    next_row_seq: i64 = 6,
    cell_editor: kui::Editor = kui::Editor { .. },
    toast_msg: u8[..96] = [],
    toast_at: f64 = -10.0,
    last_event: DataTableEvent = DataTableEvent.None,
}

fn seed_design_stack(st: DataTable&) {
    st.columns.resize(0);
    var c0 = DataColumn { .. };
    set_u8_32(c0.key, "tool");
    set_u8_48(c0.label, "Tool");
    c0.icon = DataColumnIcon.Text;
    c0.width = 186.0;
    c0.col_type = DataColumnType.Title;
    st.columns.push(c0);

    var c1 = DataColumn { .. };
    set_u8_32(c1.key, "category");
    set_u8_48(c1.label, "Category");
    c1.icon = DataColumnIcon.Tag;
    c1.width = 160.0;
    c1.col_type = DataColumnType.Tag;
    c1.option_count = 6;
    set_u8_32(c1.options[0], "Design");
    set_u8_32(c1.options[1], "Issue tracking");
    set_u8_32(c1.options[2], "Hosting");
    set_u8_32(c1.options[3], "Website");
    set_u8_32(c1.options[4], "Video");
    set_u8_32(c1.options[5], "Analytics");
    st.columns.push(c1);

    var c2 = DataColumn { .. };
    set_u8_32(c2.key, "website");
    set_u8_48(c2.label, "Website");
    c2.icon = DataColumnIcon.Link;
    c2.width = 142.0;
    c2.col_type = DataColumnType.Link;
    st.columns.push(c2);

    var c3 = DataColumn { .. };
    set_u8_32(c3.key, "renews");
    set_u8_48(c3.label, "Renews");
    c3.icon = DataColumnIcon.Calendar;
    c3.width = 128.0;
    c3.col_type = DataColumnType.Text;
    st.columns.push(c3);

    st.rows.resize(0);
    var r0 = DataRow { .. };
    set_u8_32(r0.id, "figma");
    r0.logo = DataRowLogo.Figma;
    set_u8_64(r0.cells[0], "Figma");
    set_u8_64(r0.cells[1], "Design");
    set_u8_64(r0.cells[2], "figma.com");
    set_u8_64(r0.cells[3], "Mar 12, 2026");
    st.rows.push(r0);

    var r1 = DataRow { .. };
    set_u8_32(r1.id, "linear");
    r1.logo = DataRowLogo.Linear;
    set_u8_64(r1.cells[0], "Linear");
    set_u8_64(r1.cells[1], "Issue tracking");
    set_u8_64(r1.cells[2], "linear.app");
    set_u8_64(r1.cells[3], "Jan 4, 2026");
    st.rows.push(r1);

    var r2 = DataRow { .. };
    set_u8_32(r2.id, "vercel");
    r2.logo = DataRowLogo.Vercel;
    set_u8_64(r2.cells[0], "Vercel");
    set_u8_64(r2.cells[1], "Hosting");
    set_u8_64(r2.cells[2], "vercel.com");
    set_u8_64(r2.cells[3], "Aug 21, 2026");
    st.rows.push(r2);

    var r3 = DataRow { .. };
    set_u8_32(r3.id, "framer");
    r3.logo = DataRowLogo.Framer;
    set_u8_64(r3.cells[0], "Framer");
    set_u8_64(r3.cells[1], "Website");
    set_u8_64(r3.cells[2], "framer.com");
    set_u8_64(r3.cells[3], "May 2, 2026");
    st.rows.push(r3);

    var r4 = DataRow { .. };
    set_u8_32(r4.id, "loom");
    r4.logo = DataRowLogo.Loom;
    set_u8_64(r4.cells[0], "Loom");
    set_u8_64(r4.cells[1], "Video");
    set_u8_64(r4.cells[2], "loom.com");
    set_u8_64(r4.cells[3], "Nov 18, 2026");
    st.rows.push(r4);
}

fn init_data_table(st: DataTable&, id: const u8[:]) {
    if st.initialized { return; }
    st.initialized = true;
    set_u8_64(st.id_str, id);
    set_u8_64(st.title, "Design Stack");
    st.editable = true;
    st.loading = false;
    st.empty = false;
    st.has_sel = false;
    st.dragging_cells = false;
    st.editing_active = false;
    st.tag_picker_open = false;
    st.tag_picker_hi = 0;
    st.sort_col = -1;
    st.sort_dir = SortDirection.None;
    st.undo_stack.resize(0);
    st.redo_stack.resize(0);
    st.next_row_seq = 6;
    st.cell_editor = kui::editor_new(str(id, "-cell-ed"), kui::InputMode.InlineSingle, "");
    st.toast_msg.resize(0);
    st.toast_at = -10.0;
    st.last_event = DataTableEvent.None;
    seed_design_stack(st);
}

fn make_snapshot(st: const DataTable&) -> TableSnapshot {
    var snap = TableSnapshot { .. };
    let n = min(st.rows.len, MAX_ROWS);
    snap.row_count = n;
    for i in 0..n { snap.rows[i] = st.rows[i]; }
    snap
}

fn apply_snapshot(st: DataTable&, snap: const TableSnapshot&) {
    st.rows.resize(0);
    for i in 0..snap.row_count { st.rows.push(snap.rows[i]); }
    st.editing_active = false;
    st.tag_picker_open = false;
    if st.rows.len == 0 {
        st.has_sel = false;
    } else if st.has_sel {
        let mr = st.rows.len - 1;
        if st.anchor_cell.row > mr { st.anchor_cell.row = mr; }
        if st.active_cell.row > mr { st.active_cell.row = mr; }
    }
    st.last_event = DataTableEvent.RowsChanged;
}

fn push_undo(st: DataTable&) {
    if st.undo_stack.len >= MAX_UNDO_STEPS {
        for i in 0..(st.undo_stack.len - 1) {
            st.undo_stack[i] = st.undo_stack[i + 1];
        }
        st.undo_stack.resize(st.undo_stack.len - 1);
    }
    st.undo_stack.push(make_snapshot(st));
    st.redo_stack.resize(0);
}

fn do_undo(st: DataTable&) {
    if !st.editable || st.undo_stack.len == 0 { return; }
    st.redo_stack.push(make_snapshot(st));
    let prev = st.undo_stack[st.undo_stack.len - 1];
    st.undo_stack.resize(st.undo_stack.len - 1);
    apply_snapshot(st, prev);
}

fn do_redo(st: DataTable&) {
    if !st.editable || st.redo_stack.len == 0 { return; }
    st.undo_stack.push(make_snapshot(st));
    let nxt = st.redo_stack[st.redo_stack.len - 1];
    st.redo_stack.resize(st.redo_stack.len - 1);
    apply_snapshot(st, nxt);
}

fn compute_visible_order(st: const DataTable&, out: i64[24]&) -> i64 {
    let n = min(st.rows.len, MAX_ROWS);
    for i in 0..n { out[i] = i; }
    if st.sort_col < 0 || st.sort_col >= st.columns.len || st.sort_dir == SortDirection.None {
        return n;
    }
    let sc = st.sort_col;
    let desc = st.sort_dir == SortDirection.Desc;
    let numeric = st.columns[sc].col_type == DataColumnType.Number;
    // Insertion sort (stable)
    for i in 1..n {
        let key_idx = out[i];
        var j = i - 1;
        while j >= 0 {
            let a_idx = out[j];
            var cmp: i64 = 0;
            if numeric {
                let pa = parse_numeric(st.rows[a_idx].cells[sc]);
                let pb = parse_numeric(st.rows[key_idx].cells[sc]);
                if pa.ok && pb.ok {
                    if pa.val < pb.val { cmp = -1; } else if pa.val > pb.val { cmp = 1; } else { cmp = 0; }
                } else {
                    cmp = cmp_ci(st.rows[a_idx].cells[sc], st.rows[key_idx].cells[sc]);
                }
            } else {
                cmp = cmp_ci(st.rows[a_idx].cells[sc], st.rows[key_idx].cells[sc]);
            }
            if desc { cmp = -cmp; }
            if cmp > 0 {
                out[j + 1] = out[j];
                j -= 1;
            } else {
                break;
            }
        }
        out[j + 1] = key_idx;
    }
    n
}

fn start_edit_cell(st: DataTable&, ui: kui_ui::Ui&, vis_order: const i64[24]&, vis_n: i64, pos: DataCellPos, prefer_picker: bool) {
    if !st.editable || pos.row < 0 || pos.row >= vis_n || pos.col < 0 || pos.col >= st.columns.len { return; }
    let col = st.columns[pos.col];
    if !col.editable { return; }
    let br = vis_order[pos.row];
    st.has_sel = true;
    st.anchor_cell = pos;
    st.active_cell = pos;
    if prefer_picker && col.col_type == DataColumnType.Tag && col.option_count > 0 {
        var hi: i64 = 0;
        for oi in 0..col.option_count {
            if bytes_eq(col.options[oi], st.rows[br].cells[pos.col]) { hi = oi; break; }
        }
        st.editing_active = false;
        st.tag_picker_open = true;
        st.tag_picker_cell = pos;
        st.tag_picker_hi = hi;
        return;
    }
    st.tag_picker_open = false;
    st.editing_active = true;
    st.editing_cell = pos;
    st.cell_editor.set_text(st.rows[br].cells[pos.col]);
    ui.set_focus(st.cell_editor.id);
}

fn commit_inline_edit(st: DataTable&, vis_order: const i64[24]&, vis_n: i64, mv: MoveAfterCommit) {
    if !st.editing_active { return; }
    let pos = st.editing_cell;
    st.editing_active = false;
    if pos.row >= 0 && pos.row < vis_n && pos.col >= 0 && pos.col < st.columns.len {
        let br = vis_order[pos.row];
        let new_val = st.cell_editor.text_value();
        if !bytes_eq(st.rows[br].cells[pos.col], new_val) {
            push_undo(st);
            set_u8_64(st.rows[br].cells[pos.col], new_val);
            st.last_event = DataTableEvent.CellEdited;
        }
    }
    if mv == MoveAfterCommit.Down && vis_n > 0 {
        let nr = min(vis_n - 1, pos.row + 1);
        st.anchor_cell = DataCellPos { row: nr, col: pos.col };
        st.active_cell = st.anchor_cell;
    } else if mv == MoveAfterCommit.NextCol && st.columns.len > 0 && vis_n > 0 {
        let flat = (pos.row * st.columns.len + pos.col + 1) % (vis_n * st.columns.len);
        st.anchor_cell = DataCellPos { row: flat / st.columns.len, col: flat % st.columns.len };
        st.active_cell = st.anchor_cell;
    }
}

fn copy_selection_tsv(st: DataTable&, ui: kui_ui::Ui&, vis_order: const i64[24]&, vis_n: i64, now: f64) {
    if !st.has_sel || vis_n == 0 || st.columns.len == 0 { return; }
    let r0 = min(st.anchor_cell.row, st.active_cell.row);
    let r1 = min(vis_n - 1, max(st.anchor_cell.row, st.active_cell.row));
    let c0 = min(st.anchor_cell.col, st.active_cell.col);
    let c1 = min(st.columns.len - 1, max(st.anchor_cell.col, st.active_cell.col));
    var tsv: u8[..512] = [];
    for r in r0..(r1 + 1) {
        if r > r0 && tsv.len < 512 { tsv.push('\n'); }
        let br = vis_order[r];
        for c in c0..(c1 + 1) {
            if c > c0 && tsv.len < 512 { tsv.push('\t'); }
            let cell = st.rows[br].cells[c];
            for k in 0..cell.len {
                if tsv.len < 512 { tsv.push(cell[k]); }
            }
        }
    }
    kui::clipboard_write(ui, tsv);
    let cnt = (r1 - r0 + 1) * (c1 - c0 + 1);
    if cnt == 1 {
        set_u8_96(st.toast_msg, kui::tr(ui, "Copied cell", "已复制单元格"));
    } else {
        set_u8_96(st.toast_msg, str(cnt, " ", kui::tr(ui, "cells copied", "个单元格已复制")));
    }
    st.toast_at = now;
    st.last_event = DataTableEvent.Copied;
}

fn render_row_logo(ui: kui_ui::Ui&, logo: DataRowLogo, p: kui::ProPalette) -> kui_ui::El {
    let fg = if p.dark { kui_ui::rgb(0xf4f4f6) } else { kui_ui::rgb(0x111113) };
    let tbdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    match logo {
        Figma => kui::pro_app_tile(ui, "figma", 20.0),
        Linear => kui::pro_app_tile(ui, "linear", 20.0),
        Vercel => kui::pro_app_tile(ui, "vercel", 20.0),
        Framer => kui_ui::div(ui)
            .size(20.0)
            .flex_none()
            .rounded(5.0)
            .bg(p.logo_tile)
            .border_1()
            .border_color(tbdr)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::svg_el(ui, FRAMER_INNER_SVG, 12.5, 24.0, fg)),
        Loom => kui_ui::div(ui)
            .size(20.0)
            .flex_none()
            .rounded(5.0)
            .bg(p.logo_tile)
            .border_1()
            .border_color(tbdr)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::svg_el(ui, LOOM_LOGO_SVG, 13.0, 24.0, kui_ui::rgb(0x625df5))),
        None => kui_ui::div(ui)
            .size(20.0)
            .flex_none()
            .rounded(5.0)
            .bg(p.chip),
    }
}

fn render_col_icon(ui: kui_ui::Ui&, icon: DataColumnIcon, color: kgpui::Hsla) -> kui_ui::El {
    match icon {
        None => kui_ui::div(ui),
        Text => kui_ui::svg_el(ui, COL_TEXT_SVG, 13.5, 16.0, color),
        Tag => kui_ui::svg_el(ui, COL_TAG_SVG, 13.5, 16.0, color),
        Link => kui_ui::svg_el(ui, COL_LINK_SVG, 13.5, 16.0, color),
        Calendar => kui_ui::svg_el(ui, COL_CALENDAR_SVG, 13.5, 16.0, color),
        Number => kui_ui::svg_el(ui, COL_NUMBER_SVG, 13.5, 16.0, color),
    }
}

fn render_checkbox(ui: kui_ui::Ui&, eid: u64, aria: const u8[:], checked: bool, indet: bool, p: kui::ProPalette) -> kui_ui::El {
    let active_col = if p.dark { kui_ui::rgb(0x3b9eff) } else { kui_ui::rgb(0x0060e2) };
    let filled = checked || indet;
    var box = kui_ui::div(ui)
        .size(14.0)
        .flex_none()
        .rounded(4.0)
        .bg(if filled { active_col } else { kgpui::transparent_black() })
        .border_1()
        .border_color(if filled { active_col } else { p.line_strong })
        .flex_row()
        .items_center()
        .justify_center();
    if indet {
        box = box.child(kui_ui::svg_el(ui, MINUS_TINY_SVG, 10.5, 16.0, kgpui::white()));
    } else if checked {
        box = box.child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, kgpui::white()));
    }
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.CheckBox)
        .aria_label(aria)
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(box)
}

fn render(st: DataTable&, ui: kui_ui::Ui&) -> kui_ui::El {
    init_data_table(st, "data-table");
    let p = kui::pro_palette();
    let dark = p.dark;
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash(st.id_str);

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kgpui::white() };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let row_line = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let row_hover = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.016) };
    let wash = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.05) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.03) };
    let sel_fill = if dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.14) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.055) };
    let accent = if dark { kui_ui::rgb(0x4fb0fe) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.82) };
    let icon_color = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.50) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.45) };
    let underline_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.22) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) };

    if !ui.mouse_down_left && st.dragging_cells {
        st.dragging_cells = false;
    }

    var vis_order: i64[24] = [0; 24];
    let vis_n = compute_visible_order(st, vis_order);

    // Keyboard navigation when not inline-editing
    if !st.editing_active && vis_n > 0 && st.columns.len > 0 {
        if st.tag_picker_open {
            let opt_n = st.columns[st.tag_picker_cell.col].option_count;
            if ui.key_pressed_named("Escape") {
                st.tag_picker_open = false;
            } else if ui.key_pressed_named("ArrowUp") && opt_n > 0 {
                st.tag_picker_hi = (st.tag_picker_hi + opt_n - 1) % opt_n;
            } else if ui.key_pressed_named("ArrowDown") && opt_n > 0 {
                st.tag_picker_hi = (st.tag_picker_hi + 1) % opt_n;
            } else if ui.key_pressed_named("Enter") && opt_n > 0 {
                let br = vis_order[st.tag_picker_cell.row];
                let opt_val = st.columns[st.tag_picker_cell.col].options[st.tag_picker_hi];
                if !bytes_eq(st.rows[br].cells[st.tag_picker_cell.col], opt_val) {
                    push_undo(st);
                    set_u8_64(st.rows[br].cells[st.tag_picker_cell.col], opt_val);
                    st.last_event = DataTableEvent.CellEdited;
                }
                st.tag_picker_open = false;
            }
        } else if st.has_sel {
            let cur = st.active_cell;
            if ui.key_pressed_named("ArrowUp") {
                let nr = max(0, cur.row - 1);
                st.anchor_cell = DataCellPos { row: nr, col: cur.col };
                st.active_cell = st.anchor_cell;
            } else if ui.key_pressed_named("ArrowDown") {
                let nr = min(vis_n - 1, cur.row + 1);
                st.anchor_cell = DataCellPos { row: nr, col: cur.col };
                st.active_cell = st.anchor_cell;
            } else if ui.key_pressed_named("ArrowLeft") {
                let nc = max(0, cur.col - 1);
                st.anchor_cell = DataCellPos { row: cur.row, col: nc };
                st.active_cell = st.anchor_cell;
            } else if ui.key_pressed_named("ArrowRight") {
                let nc = min(st.columns.len - 1, cur.col + 1);
                st.anchor_cell = DataCellPos { row: cur.row, col: nc };
                st.active_cell = st.anchor_cell;
            } else if ui.key_pressed_named("Enter") {
                start_edit_cell(st, ui, vis_order, vis_n, cur, true);
            } else if ui.key_pressed_named("Escape") {
                if st.anchor_cell.row != st.active_cell.row || st.anchor_cell.col != st.active_cell.col {
                    st.anchor_cell = st.active_cell;
                } else {
                    st.has_sel = false;
                }
            }
        }
    }

    // Header bar with title badge + Copy + Undo + Redo
    let can_undo = st.editable && st.undo_stack.len > 0;
    let can_redo = st.editable && st.redo_stack.len > 0;
    let undo_id = kui_ui::eid_index(base, 1);
    let redo_id = kui_ui::eid_index(base, 2);
    let copy_sel_id = kui_ui::eid_index(base, 3);
    if can_undo && ui.was_clicked(undo_id) { do_undo(st); }
    if can_redo && ui.was_clicked(redo_id) { do_redo(st); }
    if st.has_sel && ui.was_clicked(copy_sel_id) { copy_selection_tsv(st, ui, vis_order, vis_n, now); }

    var header_actions = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
    if st.has_sel {
        header_actions = header_actions.child(
            kui_ui::div(ui)
                .id_u64(copy_sel_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Copy TSV", "复制 TSV"))
                .tab_index(0)
                .h(26.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(wash)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Copy, 12.5, icon_color))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Copy TSV", "复制 TSV")).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
        );
    }
    header_actions = header_actions
        .child(
            kui_ui::div(ui)
                .id_u64(undo_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Undo (Cmd+Z)", "撤销 (Cmd+Z)"))
                .tab_index(if can_undo { 0 } else { -1 })
                .size(28.0)
                .rounded(6.0)
                .hover_bg(if can_undo { wash } else { kgpui::transparent_black() })
                .opacity(if can_undo { 1.0 } else { 0.38 })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, UNDO_SVG, 15.0, 16.0, icon_color))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(redo_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Redo (Cmd+Shift+Z)", "重做 (Cmd+Shift+Z)"))
                .tab_index(if can_redo { 0 } else { -1 })
                .size(28.0)
                .rounded(6.0)
                .hover_bg(if can_redo { wash } else { kgpui::transparent_black() })
                .opacity(if can_redo { 1.0 } else { 0.38 })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, REDO_SVG, 15.0, 16.0, icon_color))
        );

    let header_bar = kui_ui::div(ui)
        .w_full()
        .min_h(52.0)
        .pl(16.0)
        .pr(12.0)
        .py_pad(10.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::svg_el(ui, TITLE_BADGE_SVG, 18.0, 20.0, kui_ui::rgb(0x0060e2)))
                .child(kui_ui::text_el(ui, st.title).text_size(15.0).font_medium().text_color(p.strong).whitespace_nowrap())
        )
        .child(header_actions);

    if st.empty || st.rows.len == 0 {
        let empty_add_btn, empty_add_hit = kui::pro_btn(
            ui,
            str(st.id_str, "-empty-add"),
            kui::tr(ui, "Add row", "添加行"),
            kui::ProBtnStyle.Primary,
            28.0,
        );
        if empty_add_hit {
            st.empty = false;
            push_undo(st);
            var nr = DataRow { .. };
            set_u8_32(nr.id, str("row-", st.next_row_seq));
            st.next_row_seq += 1;
            set_u8_64(nr.cells[1], "Design");
            st.rows.push(nr);
            st.last_event = DataTableEvent.RowsChanged;
        }
        return kui_ui::div(ui)
            .w_full()
            .max_w(720.0)
            .rounded(10.0)
            .bg(card_bg)
            .border_1()
            .border_color(card_border)
            .overflow_hidden()
            .flex_col()
            .child(header_bar)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .border_t_1()
                    .border_color(row_line)
                    .p(20.0)
                    .flex_col()
                    .items_center()
                    .gap(10.0)
                    .child(kui::pro_empty_state(
                        ui,
                        kui::ProIcon.Database,
                        kui::tr(ui, "No records yet", "暂无数据行"),
                        kui::tr(ui, "Add a row or paste cells from a spreadsheet to get started.", "添加新行或直接从电子表格粘贴数据以开始编辑。"),
                    ))
                    .child(empty_add_btn)
            );
    }

    // Count checked rows
    var checked_cnt: i64 = 0;
    for i in 0..st.rows.len { if st.rows[i].checked { checked_cnt += 1; } }
    let all_checked = checked_cnt == st.rows.len && st.rows.len > 0;
    let some_checked = checked_cnt > 0 && !all_checked;

    let chk_all_id = kui_ui::eid_index(base, 10);
    if ui.was_clicked(chk_all_id) {
        let target = !all_checked;
        for i in 0..st.rows.len { st.rows[i].checked = target; }
        st.last_event = DataTableEvent.SelectionChanged;
    }

    // Table header row
    var thead_row = kui_ui::div(ui)
        .w_full()
        .h(36.0)
        .border_t_1()
        .border_color(row_line)
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .w(40.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_checkbox(ui, chk_all_id, kui::tr(ui, "Select all rows", "全选所有行"), all_checked, some_checked, p))
        );

    for ci in 0..st.columns.len {
        let col = st.columns[ci];
        let th_id = kui_ui::eid_index(base, 20 + ci);
        if ui.was_clicked(th_id) {
            st.editing_active = false;
            st.tag_picker_open = false;
            if st.sort_col == ci {
                if st.sort_dir == SortDirection.Asc { st.sort_dir = SortDirection.Desc; }
                else { st.sort_col = -1; st.sort_dir = SortDirection.None; }
            } else {
                st.sort_col = ci;
                st.sort_dir = SortDirection.Asc;
            }
            st.last_event = DataTableEvent.SortChanged;
        }
        let is_sorted = st.sort_col == ci && st.sort_dir != SortDirection.None;
        let col_active = st.has_sel && st.active_cell.col == ci;
        let lbl_fg = if col_active || is_sorted { p.ink } else { p.text };

        var btn_inner = kui_ui::div(ui)
            .id_u64(th_id)
            .role(kgpui::Role.Button)
            .aria_label(str(kui::tr(ui, "Sort by", "排序按"), " ", col.label))
            .tab_index(0)
            .w_full()
            .h(28.0)
            .px_pad(6.0)
            .rounded(6.0)
            .bg(if is_sorted { wash } else { kgpui::transparent_black() })
            .hover_bg(wash)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(render_col_icon(ui, col.icon, icon_color))
            .child(kui_ui::text_el(ui, col.label).text_size(12.0).font_medium().text_color(lbl_fg).whitespace_nowrap());

        if is_sorted {
            let ssvg = if st.sort_dir == SortDirection.Asc { SORT_UP_SVG } else { SORT_DOWN_SVG };
            btn_inner = btn_inner.child(kui_ui::div(ui).flex_1()).child(kui_ui::svg_el(ui, ssvg, 12.0, 16.0, accent));
        }

        thead_row = thead_row.child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(96.0)
                .h_full()
                .px_pad(6.0)
                .flex_row()
                .items_center()
                .child(btn_inner)
        );
    }

    // Selection bounds
    let r_min = if st.has_sel { min(st.anchor_cell.row, st.active_cell.row) } else { -1 };
    let r_max = if st.has_sel { max(st.anchor_cell.row, st.active_cell.row) } else { -1 };
    let c_min = if st.has_sel { min(st.anchor_cell.col, st.active_cell.col) } else { -1 };
    let c_max = if st.has_sel { max(st.anchor_cell.col, st.active_cell.col) } else { -1 };
    let multi_range = st.has_sel && (r_min != r_max || c_min != c_max);

    // Table body rows
    var tbody = kui_ui::div(ui).w_full().flex_col();
    for vr in 0..vis_n {
        let br = vis_order[vr];
        let is_chk = st.rows[br].checked;
        let rchk_id = kui_ui::eid_index(base, 50 + vr);
        if ui.was_clicked(rchk_id) {
            st.rows[br].checked = !st.rows[br].checked;
            st.last_event = DataTableEvent.SelectionChanged;
        }

        var tr_el = kui_ui::div(ui)
            .w_full()
            .h(40.0)
            .border_t_1()
            .border_color(row_line)
            .bg(if is_chk { sel_fill } else { kgpui::transparent_black() })
            .hover_bg(if is_chk { sel_fill } else { row_hover })
            .flex_row()
            .items_center()
            .child(
                kui_ui::div(ui)
                    .w(40.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(render_checkbox(ui, rchk_id, str(kui::tr(ui, "Select row", "选择行"), " ", vr + 1), is_chk, false, p))
            );

        for ci in 0..st.columns.len {
            let col = st.columns[ci];
            let pos = DataCellPos { row: vr, col: ci };
            let is_active = st.has_sel && st.active_cell.row == vr && st.active_cell.col == ci;
            let in_range = st.has_sel && vr >= r_min && vr <= r_max && ci >= c_min && ci <= c_max;
            let is_editing = st.editing_active && st.editing_cell.row == vr && st.editing_cell.col == ci;
            let td_id = kui_ui::eid_index(base, 200 + vr * 10 + ci);

            if !is_editing {
                if ui.double_clicked_eid == td_id {
                    st.dragging_cells = false;
                    start_edit_cell(st, ui, vis_order, vis_n, pos, true);
                } else if ui.was_clicked(td_id) {
                    if st.editing_active { commit_inline_edit(st, vis_order, vis_n, MoveAfterCommit.Stay); }
                    st.tag_picker_open = false;
                    st.has_sel = true;
                    st.anchor_cell = pos;
                    st.active_cell = pos;
                    st.last_event = DataTableEvent.RangeChanged;
                } else if ui.pressed_eid == td_id && ui.mouse_down_left && !st.dragging_cells {
                    st.dragging_cells = true;
                    st.has_sel = true;
                    st.anchor_cell = pos;
                    st.active_cell = pos;
                } else if st.dragging_cells && ui.is_hovered(td_id) {
                    st.active_cell = pos;
                }
            }

            let raw_val = st.rows[br].cells[ci];
            var td = kui_ui::div(ui)
                .id_u64(td_id)
                .flex_1()
                .min_w(96.0)
                .h_full()
                .px_pad(12.0)
                .relative()
                .flex_row()
                .items_center()
                .overflow_hidden()
                .cursor_pointer();
            if in_range && multi_range && !is_chk {
                td = td.bg(sel_fill);
            } else if is_editing {
                td = td.bg(card_bg);
            }

            if is_editing {
                let ev = st.cell_editor.handle_input(ui);
                if ev == kui::EditEvent.Submitted {
                    commit_inline_edit(st, vis_order, vis_n, MoveAfterCommit.Down);
                } else if ev == kui::EditEvent.Cancelled {
                    st.editing_active = false;
                }
                td = td.child(
                    kui_ui::div(ui)
                        .id_u64(st.cell_editor.id)
                        .flex_1()
                        .min_w(0.0)
                        .h(22.0)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, st.cell_editor.value).text_size(13.0).text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::div(ui).w(1.5).h(14.0).ml(1.0).bg(accent))
                );
            } else {
                match col.col_type {
                    Title => {
                        let empty_v = is_trimmed_empty(raw_val);
                        var name_txt = kui_ui::text_el(ui, if empty_v { kui::tr(ui, "Untitled", "未命名") } else { raw_val })
                            .text_size(13.0)
                            .text_color(if empty_v { p.faint } else { p.ink })
                            .whitespace_nowrap();
                        if !empty_v { name_txt = name_txt.font_medium(); }
                        td = td.child(
                            kui_ui::div(ui)
                                .w_full()
                                .min_w(0.0)
                                .flex_row()
                                .items_center()
                                .gap(8.0)
                                .child(render_row_logo(ui, st.rows[br].logo, p))
                                .child(name_txt)
                        );
                    },
                    Tag => {
                        if is_trimmed_empty(raw_val) {
                            td = td.child(kui_ui::text_el(ui, "—").text_size(12.5).text_color(p.faint));
                        } else {
                            let tone = tag_tone_for_label(raw_val);
                            td = td.child(
                                kui_ui::div(ui)
                                    .h(20.0)
                                    .px_pad(6.0)
                                    .flex_none()
                                    .rounded(5.0)
                                    .bg(tag_tone_bg(tone, dark))
                                    .flex_row()
                                    .items_center()
                                    .child(kui_ui::text_el(ui, raw_val).text_size(12.0).font_medium().text_color(tag_tone_fg(tone, dark)).whitespace_nowrap())
                            );
                        }
                    },
                    Link => {
                        td = td.child(
                            kui_ui::div(ui)
                                .border_b_1()
                                .border_color(underline_c)
                                .child(kui_ui::text_el(ui, raw_val).text_size(13.0).text_color(p.text).whitespace_nowrap())
                        );
                    },
                    Number => {
                        td = td.child(kui_ui::text_el(ui, raw_val).text_size(13.0).font_mono().text_color(p.text).whitespace_nowrap());
                    },
                    Text => {
                        td = td.child(kui_ui::text_el(ui, raw_val).text_size(13.0).text_color(p.text).whitespace_nowrap());
                    },
                }
            }

            if is_active {
                td = td.border_1().border_color(accent);
            }
            tr_el = tr_el.child(td);
        }
        tbody = tbody.child(tr_el);
    }

    // Tag picker inline drawer when open
    var picker_el = kui_ui::div(ui);
    if st.tag_picker_open && st.tag_picker_cell.col < st.columns.len && st.tag_picker_cell.row < vis_n {
        let pcol = st.columns[st.tag_picker_cell.col];
        let pbr = vis_order[st.tag_picker_cell.row];
        let cur_v = st.rows[pbr].cells[st.tag_picker_cell.col];
        var opt_row = kui_ui::div(ui)
            .w_full()
            .px_pad(14.0)
            .py_pad(8.0)
            .border_t_1()
            .border_color(row_line)
            .bg(p.subtle)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Choose category:", "选择分类:")).text_size(11.5).font_medium().text_color(p.muted));

        for oi in 0..pcol.option_count {
            let opt = pcol.options[oi];
            let sel = bytes_eq(opt, cur_v);
            let oid = kui_ui::eid_index(base, 500 + oi);
            if ui.was_clicked(oid) {
                if !sel {
                    push_undo(st);
                    set_u8_64(st.rows[pbr].cells[st.tag_picker_cell.col], opt);
                    st.last_event = DataTableEvent.CellEdited;
                }
                st.tag_picker_open = false;
            }
            let tone = tag_tone_for_label(opt);
            var chip = kui_ui::div(ui)
                .id_u64(oid)
                .role(kgpui::Role.MenuItem)
                .aria_label(opt)
                .tab_index(0)
                .h(24.0)
                .px_pad(7.0)
                .flex_none()
                .rounded(5.0)
                .bg(tag_tone_bg(tone, dark))
                .border_1()
                .border_color(if sel { accent } else { kgpui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui_ui::text_el(ui, opt).text_size(11.5).font_medium().text_color(tag_tone_fg(tone, dark)).whitespace_nowrap());
            if sel { chip = chip.child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, accent)); }
            opt_row = opt_row.child(chip);
        }
        picker_el = opt_row;
    }

    // Bulk selection bar when rows are checked
    var bulk_bar = kui_ui::div(ui);
    if checked_cnt > 0 {
        let danger_fg = if dark { kui_ui::rgb(0xff6b5f) } else { kui_ui::rgb(0xf04438) };
        let danger_wash = danger_fg.opacity(if dark { 0.14 } else { 0.08 });
        let clr_id = kui_ui::eid_index(base, 600);
        let del_id = kui_ui::eid_index(base, 601);
        if ui.was_clicked(clr_id) {
            for i in 0..st.rows.len { st.rows[i].checked = false; }
            st.last_event = DataTableEvent.SelectionChanged;
        }
        if st.editable && ui.was_clicked(del_id) {
            push_undo(st);
            var keep: i64 = 0;
            for i in 0..st.rows.len {
                if !st.rows[i].checked {
                    if keep != i { st.rows[keep] = st.rows[i]; }
                    keep += 1;
                }
            }
            st.rows.resize(keep);
            st.editing_active = false;
            st.tag_picker_open = false;
            if st.rows.len == 0 { st.has_sel = false; }
            st.last_event = DataTableEvent.RowsChanged;
        }
        bulk_bar = kui_ui::div(ui)
            .w_full()
            .px_pad(14.0)
            .py_pad(7.0)
            .border_t_1()
            .border_color(row_line)
            .bg(sel_fill)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::div(ui).size(6.0).rounded_full().bg(accent))
                    .child(kui_ui::text_el(ui, str(checked_cnt, " ", kui::tr(ui, "selected", "项已选"))).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(clr_id)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Clear selection", "清除勾选"))
                            .tab_index(0)
                            .h(26.0)
                            .px_pad(9.0)
                            .rounded(6.0)
                            .hover_bg(wash)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Clear", "取消选择")).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(del_id)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Delete selected rows", "删除已选行"))
                            .tab_index(0)
                            .h(26.0)
                            .px_pad(9.0)
                            .rounded(6.0)
                            .bg(danger_wash)
                            .border_1()
                            .border_color(danger_fg.opacity(0.28))
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Delete", "删除")).text_size(12.0).font_medium().text_color(danger_fg).whitespace_nowrap())
                    )
            );
    }

    // Footer bar: + Add row & selection summary
    let add_row_id = kui_ui::eid_index(base, 610);
    if st.editable && ui.was_clicked(add_row_id) && st.rows.len < MAX_ROWS {
        push_undo(st);
        st.sort_col = -1;
        st.sort_dir = SortDirection.None;
        var nr = DataRow { .. };
        set_u8_32(nr.id, str("row-", st.next_row_seq));
        st.next_row_seq += 1;
        set_u8_64(nr.cells[1], "Design");
        st.rows.push(nr);
        st.last_event = DataTableEvent.RowsChanged;
    }

    let sel_cnt = if st.has_sel { (r_max - r_min + 1) * (c_max - c_min + 1) } else { 0 };
    let summary_txt: u8[>..] = if sel_cnt > 1 {
        str(sel_cnt, " ", kui::tr(ui, "cells selected", "个单元格已选中"))
    } else if st.editable {
        kui::tr(ui, "Double-click a cell to edit", "双击单元格即可编辑")
    } else {
        str(st.rows.len, " ", kui::tr(ui, "rows", "行"))
    };

    let footer_bar = kui_ui::div(ui)
        .w_full()
        .min_h(44.0)
        .pl(8.0)
        .pr(16.0)
        .py_pad(8.0)
        .border_t_1()
        .border_color(row_line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .id_u64(add_row_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Add row", "添加行"))
                .tab_index(0)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .flex_none()
                .rounded(6.0)
                .hover_bg(wash)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::svg_el(ui, PLUS_ROW_SVG, 15.0, 16.0, icon_color))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add row", "添加行")).text_size(12.5).font_medium().text_color(p.text).whitespace_nowrap())
        )
        .child(kui_ui::text_el(ui, summary_txt).text_size(12.0).text_color(p.muted).whitespace_nowrap());

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(720.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(header_bar)
        .child(thead_row)
        .child(tbody)
        .child(picker_el)
        .child(bulk_bar)
        .child(footer_bar);

    var root_box = kui_ui::div(ui)
        .w_full()
        .relative()
        .flex_col()
        .gap(8.0)
        .child(card);

    if st.toast_msg.len > 0 && (now - st.toast_at) < 2.2 {
        ui.request_animation_frame();
        root_box = root_box.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_center()
                .child(kui::pro_toast_banner(ui, st.toast_msg, p.blue))
        );
    }
    root_box
}

var g_demo: DataTable = DataTable { .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    init_data_table(g_demo, "story-data-table");
    render(g_demo, ui)
}
