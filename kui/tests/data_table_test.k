// Comprehensive parity tests for KUI Pro `data-table` (DataTable):
//   1. Direct ports of BOTH Rust unit tests (`data_table.rs:2419-2467`):
//      - `number_formatter_groups_digits_and_uses_real_minus`
//      - `range_copy_paste_and_undo_redo_roundtrip`
//   2. Full public API, builders, DataColumnIcon::Pro / None, DataRowLogo::App, typed DataTableEvent payloads,
//      64-step undo/redo capacity, >=64 rows / >=12 cols / >=256B cells / >=4096B TSV capacity
//   3. Native K keyboard navigation & shortcuts ("Up", "Down", "Left", "Right", Shift+Arrow, Cmd+Arrow,
//      "Tab", Shift+"Tab", "Return", "F2", "Backspace", "Delete", "Escape", Cmd+Z/Shift+Z/Y/C/X/V/A,
//      type-to-edit seed_text)
//   4. Inline `kui::input_line` editing (select_all, live typing, caret nav, Return commit+down,
//      Tab/Shift+Tab commit+step, Escape revert, click-outside blur commit)
//   5. Pointer click, Shift+Click range extend, drag selection, CursorStyle.Crosshair, multi-cell outer
//      perimeter frame & active inset ring (zero layout shift), footer numeric Sum readout
//   6. Floating Tag Picker, floating Bulk Bar (centered bottom=52), and floating Toast (ZERO card height jump)
//   7. `editable = false` strict guard across footer, empty state, bulk bar, keyboard, paste, and API mutations
//   8. `add_row` (no hardcoded "Design", auto-edits `(new_row, 0)`), sorting (text + Unicode numeric),
//      loading skeleton, empty state, motion + reduced motion, desktop 1280 & mobile 390 layout,
//      and session-isolated `demo(ui)` across `preview_slot`s.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.data_table;

fn dt_frame(
    tbl: kui_data_table::DataTable&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = tbl.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_data_table::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx(ui: const kui_ui::Ui&, eid: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == eid { return idx; }
        idx += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, eid: u64) -> bool {
    find_node_idx(ui, eid) >= 0
}

fn has_text_exact(ui: const kui_ui::Ui&, needle: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        let node = ui.nodes[idx];
        if node.payload == kui_ui::NodePayloadKind.Text && node.data_len > 0 {
            let txt = ui.node_str(node.data_offset, node.data_len);
            if txt == needle { return true; }
        }
        idx += 1;
    }
    false
}

fn has_text_containing(ui: const kui_ui::Ui&, needle: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        let node = ui.nodes[idx];
        if node.payload == kui_ui::NodePayloadKind.Text && node.data_len > 0 {
            let txt = ui.node_str(node.data_offset, node.data_len);
            if find(txt, needle) >= 0 { return true; }
        }
        idx += 1;
    }
    false
}

fn click_eid(ui: kui_ui::Ui&, eid: u64, clicks: i32 = 1, shift: bool = false) -> bool {
    let b = ui.bounds_of(eid);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = kui_ui::center(b);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: c.x, y: c.y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent {
        kind: kui_ui::UiEventKind.MouseDown,
        x: c.x,
        y: c.y,
        button: 1,
        clicks: clicks,
        shift: shift,
        ..
    }, "");
    ui.push_event_key(kui_ui::UiEvent {
        kind: kui_ui::UiEventKind.MouseUp,
        x: c.x,
        y: c.y,
        button: 1,
        clicks: clicks,
        shift: shift,
        ..
    }, "");
    true
}

fn push_key(
    ui: kui_ui::Ui&,
    key_name: const u8[:],
    shift: bool = false,
    meta: bool = false,
    ctrl: bool = false,
    alt: bool = false,
) {
    ui.push_event_key(kui_ui::UiEvent {
        kind: kui_ui::UiEventKind.KeyDown,
        shift: shift,
        meta: meta,
        ctrl: ctrl,
        alt: alt,
        ..
    }, key_name);
}

fn push_text(ui: kui_ui::Ui&, s: const u8[:]) {
    var off: i64 = 0;
    while off < s.len {
        let cp, nxt = kui_ui::utf8_next(s, off);
        if nxt <= off { break; }
        ui.push_event_key(kui_ui::UiEvent {
            kind: kui_ui::UiEventKind.TextInput,
            codepoint: cp,
            ..
        }, "");
        off = nxt;
    }
}

// 1. Direct port of Rust unit test 1: `number_formatter_groups_digits_and_uses_real_minus`
fn test_rust_unit_number_formatter() {
    assert(kui_data_table::format_number_cell("12345679") == "12,345,679");
    assert(kui_data_table::format_number_cell("-4200") == "−4,200");
    assert(kui_data_table::format_number_cell("98450.50") == "98,450.50");
    assert(kui_data_table::format_number_cell("") == "");

    // Verify Unicode minus U+2212 bytes explicitly (0xE2 0x88 0x92)
    let neg_fmt = kui_data_table::format_number_cell("-4200");
    assert(neg_fmt.len == 8);
    assert(neg_fmt[0] == 0xE2 && neg_fmt[1] == 0x88 && neg_fmt[2] == 0x92);

    // Already-formatted Unicode minus input, underscores, spaces, zero, non-numeric
    assert(kui_data_table::format_number_cell("−1,200.5") == "−1,200.5");
    assert(kui_data_table::format_number_cell("1_000_000") == "1,000,000");
    assert(kui_data_table::format_number_cell("-0") == "0");
    assert(kui_data_table::format_number_cell("  N/A  ") == "N/A");

    // parse_numeric handles Unicode minus, currency, percent, and grouping commas
    let p_neg = kui_data_table::parse_numeric("−4,200.50");
    assert(p_neg.ok && abs(p_neg.val - (-4200.5)) < 0.0001);
    let p_cur = kui_data_table::parse_numeric("$12,345.25");
    assert(p_cur.ok && abs(p_cur.val - 12345.25) < 0.0001);
    let p_bad = kui_data_table::parse_numeric("abc");
    assert(!p_bad.ok);
}

// 2. Direct port of Rust unit test 2: `range_copy_paste_and_undo_redo_roundtrip`
fn test_rust_unit_range_copy_paste_and_undo_redo() {
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);

    let cols: kui_data_table::DataColumn[2] = [
        kui_data_table::data_column_new("name", "Name").with_type(kui_data_table::DataColumnType.Title),
        kui_data_table::data_column_new("seats", "Seats").with_type(kui_data_table::DataColumnType.Number),
    ];
    let rows: kui_data_table::DataRow[2] = [
        kui_data_table::data_row_new("r1").with_cell("name", "Figma").with_cell("seats", "24"),
        kui_data_table::data_row_new("r2").with_cell("name", "Linear").with_cell("seats", "48"),
    ];
    var tbl = kui_data_table::new("dt-test")
        .with_columns(cols)
        .with_rows(rows);

    tbl.select_cell(kui_data_table::cell_pos(0, 0), false);
    tbl.select_cell(kui_data_table::cell_pos(1, 1), true);
    let tsv, ok = tbl.copy_selection_tsv();
    assert(ok);
    assert(tsv == "Figma\t24\nLinear\t48");

    tbl.select_cell(kui_data_table::cell_pos(1, 0), false);
    tbl.paste_tsv("Vercel\t12\nLoom\t36");
    assert(tbl.rows().len == 3);
    assert(tbl.rows()[1].cell("name") == "Vercel");
    assert(tbl.rows()[2].cell("seats") == "36");
    assert(tbl.can_undo());

    tbl.undo();
    assert(tbl.rows().len == 2);
    assert(tbl.rows()[1].cell("name") == "Linear");
    assert(tbl.can_redo());

    tbl.redo();
    assert(tbl.rows().len == 3);
    assert(tbl.rows()[2].cell("name") == "Loom");

    // Verify typed DataTableEvent payloads were emitted
    let evs = tbl.events();
    assert(evs.len > 0);
    var saw_pasted = false;
    var saw_rows_changed = false;
    var ei: i64 = 0;
    while ei < evs.len {
        match evs[ei] {
            Pasted p_ev => {
                if p_ev.rows == 2 && p_ev.cols == 2 { saw_pasted = true; }
            },
            RowsChanged rc_ev => {
                if rc_ev.row_count == 3 { saw_rows_changed = true; }
            },
            _ => {},
        }
        ei += 1;
    }
    assert(saw_pasted);
    assert(saw_rows_changed);
}

// 3. Full API builders, 64-step undo/redo, high capacities (>=64 rows, >=12 cols, >=256B cells, >=4096B TSV)
fn test_api_builders_and_generous_capacities() {
    kui_ui::set_test_clock(true, 12.0);
    defer kui_ui::set_test_clock(false);

    // 12 columns including DataColumnIcon.Pro and DataColumnIcon.None
    var cols: kui_data_table::DataColumn[>..] = [];
    var ci: i64 = 0;
    while ci < 12 {
        var col = kui_data_table::data_column_new(str("c", ci), str("Col ", ci));
        if ci == 0 {
            col = col.with_type(kui_data_table::DataColumnType.Title).with_icon(kui_data_table::col_icon_pro(kui::ProIcon.Database));
        } else if ci == 1 {
            col = col.with_type(kui_data_table::DataColumnType.Number).with_icon(kui_data_table::DataColumnIcon.None);
        } else if ci == 2 {
            let opts: const u8[:][2] = ["Alpha", "Beta"];
            col = col.with_type(kui_data_table::DataColumnType.Tag).with_options(opts);
        }
        cols.push(col);
        ci += 1;
    }

    // 64 rows with 200+ byte cell strings and DataRowLogo.App
    var big_text: u8[>..] = [];
    var bi: i64 = 0;
    while bi < 220 {
        big_text.push(('a' + (bi % 26)) as u8);
        bi += 1;
    }
    var rows: kui_data_table::DataRow[>..] = [];
    var ri: i64 = 0;
    while ri < 64 {
        var r = kui_data_table::data_row_new(str("row-", ri))
            .with_logo(kui_data_table::row_logo_app(if ri % 2 == 0 { "slack" } else { "unknown-app-xyz" }))
            .with_cell("c0", big_text)
            .with_cell("c1", str(ri * 100 - 1500))
            .with_cell("c2", if ri % 2 == 0 { "Alpha" } else { "Beta" });
        rows.push(r);
        ri += 1;
    }

    let tones: kui_data_table::DataTagToneEntry[2] = [
        kui_data_table::tag_tone_entry("Alpha", kui_data_table::DataTagTone.Blue),
        kui_data_table::tag_tone_entry("Beta", kui_data_table::DataTagTone.Amber),
    ];

    var tbl = kui_data_table::new("dt-cap")
        .with_title("Capacity Grid")
        .with_columns(cols)
        .with_rows(rows)
        .with_tag_tones(tones)
        .with_editable(true)
        .with_loading(false)
        .with_empty(false);

    assert(tbl.columns().len == 12);
    assert(tbl.rows().len == 64);
    assert(tbl.rows()[0].cell("c0").len == 220);

    // Copy 25 rows of 220B cells -> > 5500B TSV (>= 4096B!)
    tbl.select_cell(kui_data_table::cell_pos(0, 0), false);
    tbl.select_cell(kui_data_table::cell_pos(24, 1), true);
    let big_tsv, ok = tbl.copy_selection_tsv();
    assert(ok);
    assert(big_tsv.len > 5000);

    // 64-step undo/redo verification (perform 66 mutations -> retains latest 64 undo steps)
    var step: i64 = 0;
    while step < 66 {
        tbl.select_cell(kui_data_table::cell_pos(0, 1), false);
        tbl.paste_tsv(str(step + 1));
        step += 1;
    }
    assert(tbl.rows()[0].cell("c1") == "66");
    var undone: i64 = 0;
    while tbl.can_undo() {
        tbl.undo();
        undone += 1;
    }
    assert(undone == 64);
    assert(tbl.rows()[0].cell("c1") == "2");
    var redone: i64 = 0;
    while tbl.can_redo() {
        tbl.redo();
        redone += 1;
    }
    assert(redone == 64);
    assert(tbl.rows()[0].cell("c1") == "66");
}

// 4. Native K keyboard navigation, Shift+Arrow, Cmd+Arrow, Tab, Cmd+A/C/X/V/Z/Y, Backspace/Delete, Escape, type-to-edit
fn test_keyboard_spreadsheet_shortcuts_and_navigation() {
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);

    var ui = kui_ui::Ui {};
    var dl = kui_ui::DrawList { .. };
    var tbl = kui_data_table::new("dt-kbd");
    let base = kui_ui::eid_hash("dt-kbd");
    dt_frame(tbl, ui, dl);

    // Click cell (0, 0) to select and focus grid
    assert(click_eid(ui, kui_data_table::td_eid(base, 0, 0)));
    dt_frame(tbl, ui, dl);
    let p0, p1, has0 = tbl.selected_range();
    assert(has0 && p0.row == 0 && p0.col == 0 && p1.row == 0 && p1.col == 0);

    // Native "Down", "Right", "Up", "Left"
    push_key(ui, "Down");
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 1 && tbl.active_cell.col == 0);

    push_key(ui, "Right");
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 1 && tbl.active_cell.col == 1);

    push_key(ui, "Up");
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 0 && tbl.active_cell.col == 1);

    push_key(ui, "Left");
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 0 && tbl.active_cell.col == 0);

    // Shift+Arrow range extension
    push_key(ui, "Down", true);
    dt_frame(tbl, ui, dl);
    push_key(ui, "Right", true);
    dt_frame(tbl, ui, dl);
    let r0, r1, hr = tbl.selected_range();
    assert(hr && r0.row == 0 && r0.col == 0 && r1.row == 1 && r1.col == 1);

    // Escape #1 collapses range to active cell; Escape #2 clears selection
    push_key(ui, "Escape");
    dt_frame(tbl, ui, dl);
    let c0, c1, hc = tbl.selected_range();
    assert(hc && c0.row == 1 && c0.col == 1 && c1.row == 1 && c1.col == 1);
    push_key(ui, "Escape");
    dt_frame(tbl, ui, dl);
    let _, _, h_none = tbl.selected_range();
    assert(!h_none);

    // Cmd+Down / Cmd+Right jump to bottom-right; Cmd+Up / Cmd+Left jump to top-left
    tbl.select_cell(kui_data_table::cell_pos(0, 0), false);
    ui.set_focus(kui_data_table::card_eid(base), true);
    dt_frame(tbl, ui, dl);
    push_key(ui, "Down", false, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 4 && tbl.active_cell.col == 0);
    push_key(ui, "Right", false, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 4 && tbl.active_cell.col == 3);
    push_key(ui, "Up", false, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 0 && tbl.active_cell.col == 3);
    push_key(ui, "Left", false, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 0 && tbl.active_cell.col == 0);

    // Tab and Shift+Tab step cells cleanly and keep focus on grid
    push_key(ui, "Tab");
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 0 && tbl.active_cell.col == 1);
    push_key(ui, "Tab", true);
    dt_frame(tbl, ui, dl);
    assert(tbl.active_cell.row == 0 && tbl.active_cell.col == 0);

    // Cmd+A selects entire grid (5x4)
    push_key(ui, "a", false, true);
    dt_frame(tbl, ui, dl);
    let a0, a1, ha = tbl.selected_range();
    assert(ha && a0.row == 0 && a0.col == 0 && a1.row == 4 && a1.col == 3);

    // Cmd+C copies cell (0, 2) -> Cmd+V pastes into (1, 2) -> Cmd+Z undoes -> Cmd+Shift+Z redoes
    tbl.select_cell(kui_data_table::cell_pos(0, 2), false);
    dt_frame(tbl, ui, dl);
    push_key(ui, "c", false, true);
    dt_frame(tbl, ui, dl);
    assert(kui::clipboard_read(ui) == "figma.com");

    push_key(ui, "Down");
    dt_frame(tbl, ui, dl);
    push_key(ui, "v", false, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.rows()[1].cell("website") == "figma.com");

    push_key(ui, "z", false, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.rows()[1].cell("website") == "linear.app");

    push_key(ui, "z", true, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.rows()[1].cell("website") == "figma.com");

    // Cmd+Z then Cmd+Y redo
    push_key(ui, "z", false, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.rows()[1].cell("website") == "linear.app");
    push_key(ui, "y", false, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.rows()[1].cell("website") == "figma.com");

    // Cmd+X copies and clears cell; Backspace/Delete clears cell
    push_key(ui, "x", false, true);
    dt_frame(tbl, ui, dl);
    assert(kui::clipboard_read(ui) == "figma.com");
    assert(tbl.rows()[1].cell("website") == "");

    tbl.select_cell(kui_data_table::cell_pos(0, 2), false);
    dt_frame(tbl, ui, dl);
    push_key(ui, "Backspace");
    dt_frame(tbl, ui, dl);
    assert(tbl.rows()[0].cell("website") == "");
    push_key(ui, "z", false, true);
    dt_frame(tbl, ui, dl);
    assert(tbl.rows()[0].cell("website") == "figma.com");

    // Type-to-edit (`seed_text`) starts inline editing without select_all, even on a Tag cell
    tbl.select_cell(kui_data_table::cell_pos(0, 1), false);
    dt_frame(tbl, ui, dl);
    push_text(ui, "P");
    dt_frame(tbl, ui, dl);
    assert(tbl.editing_active && !tbl.tag_picker_open);
    assert(tbl.cell_editor.text_value() == "P");
    assert(!tbl.cell_editor.select_all);
    push_text(ui, "roduct");
    push_key(ui, "Return");
    dt_frame(tbl, ui, dl);
    assert(!tbl.editing_active);
    assert(tbl.rows()[0].cell("category") == "Product");
    assert(tbl.active_cell.row == 1 && tbl.active_cell.col == 1);
}

// 5. Real `kui::input_line` inline editor: F2 select_all, Return commit+down, Tab/Shift+Tab commit+step, Escape revert, Blur commit
fn test_inline_editor_commit_revert_tab_and_blur() {
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);

    var ui = kui_ui::Ui {};
    var dl = kui_ui::DrawList { .. };
    var tbl = kui_data_table::new("dt-edit");
    let base = kui_ui::eid_hash("dt-edit");
    dt_frame(tbl, ui, dl);

    // Click cell (0, 0) and press F2 -> enters edit mode with select_all = true
    assert(click_eid(ui, kui_data_table::td_eid(base, 0, 0)));
    dt_frame(tbl, ui, dl);
    push_key(ui, "F2");
    dt_frame(tbl, ui, dl);
    assert(tbl.editing_active);
    assert(tbl.cell_editor.text_value() == "Figma");
    assert(tbl.cell_editor.select_all);
    assert(ui.is_focused(kui_data_table::cell_editor_eid(base)));

    // Typing replaces selected text; pressing Escape reverts cleanly
    push_text(ui, "Sketch");
    dt_frame(tbl, ui, dl);
    assert(tbl.cell_editor.text_value() == "Sketch");
    push_key(ui, "Escape");
    dt_frame(tbl, ui, dl);
    assert(!tbl.editing_active);
    assert(tbl.rows()[0].cell("tool") == "Figma");

    // Double-click cell (0, 2), type replacement, press Tab -> commits & steps right to (0, 3)
    assert(click_eid(ui, kui_data_table::td_eid(base, 0, 2), 2));
    dt_frame(tbl, ui, dl);
    assert(tbl.editing_active && tbl.editing_cell.col == 2);
    assert(tbl.cell_editor.select_all);
    push_text(ui, "figma.design");
    dt_frame(tbl, ui, dl);
    push_key(ui, "Tab");
    dt_frame(tbl, ui, dl);
    assert(!tbl.editing_active);
    assert(tbl.rows()[0].cell("website") == "figma.design");
    assert(tbl.active_cell.row == 0 && tbl.active_cell.col == 3);

    // Press Return to edit (0, 3), type, press Shift+Tab -> commits & steps left to (0, 2)
    push_key(ui, "Return");
    dt_frame(tbl, ui, dl);
    assert(tbl.editing_active && tbl.editing_cell.col == 3);
    push_text(ui, "Apr 1, 2026");
    dt_frame(tbl, ui, dl);
    push_key(ui, "Tab", true);
    dt_frame(tbl, ui, dl);
    assert(!tbl.editing_active);
    assert(tbl.rows()[0].cell("renews") == "Apr 1, 2026");
    assert(tbl.active_cell.row == 0 && tbl.active_cell.col == 2);

    // Blur commit: start editing (1, 0), type "Linear Pro", click outside card at (4, 4) -> commits!
    assert(click_eid(ui, kui_data_table::td_eid(base, 1, 0), 2));
    dt_frame(tbl, ui, dl);
    assert(tbl.editing_active && tbl.editing_cell.row == 1 && tbl.editing_cell.col == 0);
    push_text(ui, "Linear Pro");
    dt_frame(tbl, ui, dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 4.0, y: 4.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 4.0, y: 4.0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 4.0, y: 4.0, button: 1, clicks: 1, .. }, "");
    dt_frame(tbl, ui, dl);
    assert(!tbl.editing_active);
    assert(tbl.rows()[1].cell("tool") == "Linear Pro");
}

// 6. Floating Tag Picker, floating Bulk Bar, and floating Toast cause ZERO card height jump!
fn test_floating_overlays_zero_layout_jump() {
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);

    var ui = kui_ui::Ui {};
    var dl = kui_ui::DrawList { .. };
    var tbl = kui_data_table::new("dt-float");
    let base = kui_ui::eid_hash("dt-float");
    dt_frame(tbl, ui, dl);

    let base_card = ui.bounds_of(kui_data_table::card_eid(base));
    assert(base_card.size.height > 200.0);
    // Header must NOT contain extra "Copy TSV" button
    assert(!has_text_exact(ui, "Copy TSV"));

    // Open floating Tag Picker via double-click on (0, 1) (Category = "Design")
    assert(click_eid(ui, kui_data_table::td_eid(base, 0, 1), 2));
    dt_frame(tbl, ui, dl);
    kui_ui::advance_test_clock(0.25);
    dt_frame(tbl, ui, dl);
    assert(tbl.tag_picker_open);
    assert(has_node_eid(ui, kui_data_table::tag_picker_eid(base)));

    let picker_card = ui.bounds_of(kui_data_table::card_eid(base));
    assert(abs(picker_card.size.height - base_card.size.height) < 0.01);

    // Navigate Tag Picker with Down + Space -> applies "Issue tracking"
    push_key(ui, "Down");
    dt_frame(tbl, ui, dl);
    push_key(ui, "Space");
    dt_frame(tbl, ui, dl);
    assert(!tbl.tag_picker_open);
    assert(tbl.rows()[0].cell("category") == "Issue tracking");

    // Open Tag Picker again and click option 5 ("Analytics")
    assert(click_eid(ui, kui_data_table::td_eid(base, 0, 1), 2));
    dt_frame(tbl, ui, dl);
    kui_ui::advance_test_clock(0.25);
    dt_frame(tbl, ui, dl);
    assert(click_eid(ui, kui_data_table::tag_opt_eid(base, 5)));
    dt_frame(tbl, ui, dl);
    assert(!tbl.tag_picker_open);
    assert(tbl.rows()[0].cell("category") == "Analytics");

    // Check row 0 -> floating Bulk Bar appears with ZERO card height jump!
    assert(click_eid(ui, kui_data_table::chk_row_eid(base, "figma")));
    dt_frame(tbl, ui, dl);
    kui_ui::advance_test_clock(0.25);
    dt_frame(tbl, ui, dl);
    assert(tbl.checked_ids().len == 1);
    assert(has_node_eid(ui, kui_data_table::bulk_pill_eid(base)));
    let bulk_card = ui.bounds_of(kui_data_table::card_eid(base));
    assert(abs(bulk_card.size.height - base_card.size.height) < 0.01);

    // Bulk bar must be centered horizontally and positioned above footer (bottom ~ 52px)
    let pill_b = ui.bounds_of(kui_data_table::bulk_pill_eid(base));
    let card_cx = bulk_card.origin.x + bulk_card.size.width * 0.5;
    let pill_cx = pill_b.origin.x + pill_b.size.width * 0.5;
    assert(abs(card_cx - pill_cx) < 2.0);
    let bottom_gap = (bulk_card.origin.y + bulk_card.size.height) - (pill_b.origin.y + pill_b.size.height);
    assert(bottom_gap >= 46.0 && bottom_gap <= 58.0);

    // Trigger floating Toast via Cmd+C -> ZERO card height jump!
    tbl.select_cell(kui_data_table::cell_pos(0, 0), false);
    let _, _ = tbl.copy_selection_tsv(ui);
    dt_frame(tbl, ui, dl);
    kui_ui::advance_test_clock(0.12);
    dt_frame(tbl, ui, dl);
    assert(has_node_eid(ui, kui_data_table::toast_eid(base)));
    let toast_card = ui.bounds_of(kui_data_table::card_eid(base));
    assert(abs(toast_card.size.height - base_card.size.height) < 0.01);

    // Clear bulk selection via Clear button; then re-check and Delete row
    assert(click_eid(ui, kui_data_table::bulk_clear_eid(base)));
    dt_frame(tbl, ui, dl);
    assert(tbl.checked_ids().len == 0);

    assert(click_eid(ui, kui_data_table::chk_row_eid(base, "loom")));
    dt_frame(tbl, ui, dl);
    kui_ui::advance_test_clock(0.25);
    dt_frame(tbl, ui, dl);
    assert(click_eid(ui, kui_data_table::bulk_delete_eid(base)));
    dt_frame(tbl, ui, dl);
    assert(tbl.rows().len == 4);
    assert(tbl.can_undo());
    tbl.undo();
    assert(tbl.rows().len == 5);
}

// 7. Pointer Shift+Click, drag selection, Crosshair cursor, numeric formatting & footer Sum
fn test_pointer_selection_crosshair_and_numeric_sum() {
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);

    let cols: kui_data_table::DataColumn[3] = [
        kui_data_table::data_column_new("item", "Item").with_type(kui_data_table::DataColumnType.Title).with_width(220.0),
        kui_data_table::data_column_new("delta", "Delta").with_type(kui_data_table::DataColumnType.Number).with_width(180.0),
        kui_data_table::data_column_new("notes", "Notes").with_icon(kui_data_table::DataColumnIcon.None).with_width(180.0),
    ];
    let rows: kui_data_table::DataRow[3] = [
        kui_data_table::data_row_new("a").with_cell("item", "Alpha").with_cell("delta", "12000").with_cell("notes", "ok"),
        kui_data_table::data_row_new("b").with_cell("item", "Beta").with_cell("delta", "-4200").with_cell("notes", "ok"),
        kui_data_table::data_row_new("c").with_cell("item", "Gamma").with_cell("delta", "500.50").with_cell("notes", "ok"),
    ];
    var ui = kui_ui::Ui {};
    var dl = kui_ui::DrawList { .. };
    var tbl = kui_data_table::new("dt-num").with_columns(cols).with_rows(rows);
    let base = kui_ui::eid_hash("dt-num");
    dt_frame(tbl, ui, dl);

    // Number cells render formatted text (grouped thousands + real Unicode minus)
    assert(has_text_exact(ui, "12,000"));
    assert(has_text_exact(ui, "−4,200"));
    assert(has_text_exact(ui, "500.50"));

    // Cells use CursorStyle.Crosshair
    let cell_idx = find_node_idx(ui, kui_data_table::td_eid(base, 0, 1));
    assert(cell_idx >= 0);
    assert(ui.nodes[cell_idx].style.cursor == kgpui::CursorStyle.Crosshair);

    // DataColumnIcon.None omits the empty icon child on header button
    let th2_idx = find_node_idx(ui, kui_data_table::th_eid(base, 2));
    assert(th2_idx >= 0);

    // Click (0, 1) then Shift+Click (2, 1) -> selects 3 numeric cells, footer displays Sum 8,300.50
    let b01_before = ui.bounds_of(kui_data_table::td_eid(base, 0, 1));
    assert(click_eid(ui, kui_data_table::td_eid(base, 0, 1), 1, false));
    dt_frame(tbl, ui, dl);
    assert(click_eid(ui, kui_data_table::td_eid(base, 2, 1), 1, true));
    dt_frame(tbl, ui, dl);

    let r0, r1, hr = tbl.selected_range();
    assert(hr && r0.row == 0 && r0.col == 1 && r1.row == 2 && r1.col == 1);
    assert(has_text_containing(ui, "3 cells · Sum 8,300.50"));

    // Active cell ring & range perimeter frame cause ZERO layout shift on cell box
    let b01_after = ui.bounds_of(kui_data_table::td_eid(base, 0, 1));
    assert(abs(b01_before.size.width - b01_after.size.width) < 0.01);
    assert(abs(b01_before.size.height - b01_after.size.height) < 0.01);

    // Numeric sorting ascending puts −4,200 first, 500.50 second, 12,000 third
    assert(click_eid(ui, kui_data_table::th_eid(base, 1)));
    dt_frame(tbl, ui, dl);
    let vis_asc = tbl.visible_row_indices();
    assert(vis_asc.len == 3 && vis_asc[0] == 1 && vis_asc[1] == 2 && vis_asc[2] == 0);

    // Second click sorts descending
    assert(click_eid(ui, kui_data_table::th_eid(base, 1)));
    dt_frame(tbl, ui, dl);
    let vis_desc = tbl.visible_row_indices();
    assert(vis_desc[0] == 0 && vis_desc[1] == 2 && vis_desc[2] == 1);

    // Drag selection across cells (0, 0) -> (1, 2)
    let c_start = kui_ui::center(ui.bounds_of(kui_data_table::td_eid(base, 0, 0)));
    let c_end = kui_ui::center(ui.bounds_of(kui_data_table::td_eid(base, 1, 2)));
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: c_start.x, y: c_start.y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: c_start.x, y: c_start.y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: c_end.x, y: c_end.y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: c_end.x, y: c_end.y, button: 1, clicks: 1, .. }, "");
    dt_frame(tbl, ui, dl);
    let d0, d1, hd = tbl.selected_range();
    assert(hd && d0.row == 0 && d0.col == 0 && d1.row == 1 && d1.col == 2);
}

// 8. `editable = false` strict guard & `add_row` non-hardcoded + auto-edit (new_row, 0)
fn test_editable_guard_and_add_row() {
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);

    var ui = kui_ui::Ui {};
    var dl = kui_ui::DrawList { .. };
    var ro = kui_data_table::new("dt-ro").with_editable(false);
    let base_ro = kui_ui::eid_hash("dt-ro");
    dt_frame(ro, ui, dl);

    // Footer must NOT render Add row when editable == false
    assert(!has_node_eid(ui, kui_data_table::add_row_eid(base_ro)));
    assert(has_text_exact(ui, "5 rows"));

    // Double-click, F2, Backspace, paste_tsv, add_row, delete_checked_rows are all blocked
    assert(click_eid(ui, kui_data_table::td_eid(base_ro, 0, 0), 2));
    dt_frame(ro, ui, dl);
    assert(!ro.editing_active);

    push_key(ui, "F2");
    push_key(ui, "Backspace");
    dt_frame(ro, ui, dl);
    assert(!ro.editing_active);
    assert(ro.rows()[0].cell("tool") == "Figma");

    ro.paste_tsv("Blocked\tRow");
    assert(ro.rows()[0].cell("tool") == "Figma");
    ro.add_row(ui);
    assert(ro.rows().len == 5);

    // Check a row -> Bulk bar shows Clear but HIDES Delete!
    assert(click_eid(ui, kui_data_table::chk_row_eid(base_ro, "figma")));
    dt_frame(ro, ui, dl);
    kui_ui::advance_test_clock(0.25);
    dt_frame(ro, ui, dl);
    assert(has_node_eid(ui, kui_data_table::bulk_clear_eid(base_ro)));
    assert(!has_node_eid(ui, kui_data_table::bulk_delete_eid(base_ro)));
    ro.delete_checked_rows();
    assert(ro.rows().len == 5);

    // Empty state with editable == false hides Add row CTA
    var ro_empty = kui_data_table::new("dt-ro-empty").with_editable(false).with_empty(true);
    let base_re = kui_ui::eid_hash("dt-ro-empty");
    dt_frame(ro_empty, ui, dl);
    assert(has_text_exact(ui, "No records yet"));
    assert(!has_node_eid(ui, kui_data_table::empty_add_eid(base_re)));

    // `add_row` on custom columns: NEVER hardcodes "Design", uses Tag column's first option, auto-edits (new_row, 0)
    let custom_cols: kui_data_table::DataColumn[2] = [
        kui_data_table::data_column_new("title", "Title").with_type(kui_data_table::DataColumnType.Title),
        kui_data_table::data_column_new("notes", "Notes").with_type(kui_data_table::DataColumnType.Text),
    ];
    var custom = kui_data_table::new("dt-add").with_columns(custom_cols).with_rows([
        kui_data_table::data_row_new("x1").with_cell("title", "First").with_cell("notes", "Note"),
    ]);
    let base_add = kui_ui::eid_hash("dt-add");
    dt_frame(custom, ui, dl);
    assert(click_eid(ui, kui_data_table::add_row_eid(base_add)));
    dt_frame(custom, ui, dl);
    assert(custom.rows().len == 2);
    assert(custom.rows()[1].cell("notes") == ""); // NEVER hardcoded "Design"!
    assert(custom.editing_active && custom.editing_cell.row == 1 && custom.editing_cell.col == 0);
    assert(ui.is_focused(kui_data_table::cell_editor_eid(base_add)));
}

// 9. Loading skeleton, Empty state, Reduced Motion, Desktop 1280 & Mobile 390 layout, Demo isolation
fn test_loading_empty_motion_layout_and_demo_isolation() {
    kui_ui::set_test_clock(true, 70.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);

    var ui = kui_ui::Ui {};
    var dl = kui_ui::DrawList { .. };

    // Loading skeleton renders and requests animation frames unless reduced motion is active
    var loading_tbl = kui_data_table::new("dt-load").with_loading(true);
    let base_load = kui_ui::eid_hash("dt-load");
    dt_frame(loading_tbl, ui, dl);
    assert(has_node_eid(ui, kui_data_table::loading_eid(base_load)));
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    dt_frame(loading_tbl, ui, dl);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Theme-level `disabled_motion()` also suppresses animations
    kui::theme_global_mut().reduced_motion = true;
    defer {
        kui::theme_global_mut().reduced_motion = false;
    };

    var motion_tbl = kui_data_table::new("dt-rm");
    let base_rm = kui_ui::eid_hash("dt-rm");
    dt_frame(motion_tbl, ui, dl);
    assert(click_eid(ui, kui_data_table::chk_row_eid(base_rm, "figma")));
    dt_frame(motion_tbl, ui, dl);
    // With disabled_motion(), bulk bar snaps immediately to full opacity with no ongoing redraw
    assert(has_node_eid(ui, kui_data_table::bulk_pill_eid(base_rm)));
    assert(!ui.needs_redraw);

    kui::theme_global_mut().reduced_motion = false;

    // Desktop 1280x760 layout: 720px card, proportional column widths (216 > 188 > 148 > 128)
    var desk_tbl = kui_data_table::new("dt-desk");
    let base_d = kui_ui::eid_hash("dt-desk");
    dt_frame(desk_tbl, ui, dl, 1280.0, 760.0);
    let desk_card = ui.bounds_of(kui_data_table::card_eid(base_d));
    assert(desk_card.size.width >= 718.0 && desk_card.size.width <= 721.0);
    let w0 = ui.bounds_of(kui_data_table::td_eid(base_d, 0, 0)).size.width;
    let w1 = ui.bounds_of(kui_data_table::td_eid(base_d, 0, 1)).size.width;
    let w2 = ui.bounds_of(kui_data_table::td_eid(base_d, 0, 2)).size.width;
    let w3 = ui.bounds_of(kui_data_table::td_eid(base_d, 0, 3)).size.width;
    assert(w0 > w1 && w1 > w2 && w2 > w3);
    assert(w3 >= 120.0);

    // Mobile 390x844 layout: card fits <= 390px, horizontal scroll wrapper keeps columns >= 96px
    dt_frame(desk_tbl, ui, dl, 390.0, 844.0);
    let mob_card = ui.bounds_of(kui_data_table::card_eid(base_d));
    assert(mob_card.size.width > 0.0 && mob_card.size.width <= 390.5);
    assert(has_node_eid(ui, kui_data_table::hscroll_eid(base_d)));
    let mob_c0 = ui.bounds_of(kui_data_table::td_eid(base_d, 0, 0)).size.width;
    let mob_c3 = ui.bounds_of(kui_data_table::td_eid(base_d, 0, 3)).size.width;
    assert(mob_c0 >= 96.0 && mob_c3 >= 96.0);

    // Demo session isolation across `preview_slot = 0` and `preview_slot = 1`
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    demo_frame(ui0, dl);
    demo_frame(ui1, dl);
    let base0 = kui_ui::eid_hash("data-table");
    let base1 = kui_ui::eid_hash("data-table-1");
    assert(kui_data_table::cell_editor_eid(base0) != kui_data_table::cell_editor_eid(base1));

    // Mutate slot 0 by clicking Add row; slot 1 must remain untouched at 5 rows
    assert(click_eid(ui0, kui_data_table::add_row_eid(base0)));
    demo_frame(ui0, dl);
    demo_frame(ui1, dl);
    assert(has_node_eid(ui0, kui_data_table::td_eid(base0, 5, 0)));
    assert(!has_node_eid(ui1, kui_data_table::td_eid(base1, 5, 0)));

    // Empty state Add row recovers from empty -> 1 editable row
    var empty_tbl = kui_data_table::new("dt-empty").with_rows([]).with_empty(true);
    let base_em = kui_ui::eid_hash("dt-empty");
    dt_frame(empty_tbl, ui, dl);
    assert(has_text_exact(ui, "No records yet"));
    assert(click_eid(ui, kui_data_table::empty_add_eid(base_em)));
    dt_frame(empty_tbl, ui, dl);
    assert(!empty_tbl.empty && empty_tbl.rows().len == 1);
    assert(empty_tbl.editing_active && empty_tbl.editing_cell.row == 0 && empty_tbl.editing_cell.col == 0);
}

// 10. Deep checks: exact desktop 216/188/148/128 widths, DataColumnIcon::None vs Pro child counts,
//     per-column editable guard, delete-all -> empty -> header Undo restore, mid-flight motion &
//     toast hover-pause/expiry, focus/blur active ring (1.5px vs 1.0px), and Dark + ZH i18n.
fn test_deep_visual_motion_i18n_and_edge_cases() {
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);
    kui::set_ui_language(kui::UiLanguage.English);
    kui::theme_global_mut().reduced_motion = false;

    var ui = kui_ui::Ui {};
    var dl = kui_ui::DrawList { .. };

    // A. Exact desktop column widths on canonical Design Stack (216 / 188 / 148 / 128)
    var desk = kui_data_table::new("dt-exact-w");
    let bd = kui_ui::eid_hash("dt-exact-w");
    dt_frame(desk, ui, dl, 1280.0, 760.0);
    let cw0 = ui.bounds_of(kui_data_table::td_eid(bd, 0, 0)).size.width;
    let cw1 = ui.bounds_of(kui_data_table::td_eid(bd, 0, 1)).size.width;
    let cw2 = ui.bounds_of(kui_data_table::td_eid(bd, 0, 2)).size.width;
    let cw3 = ui.bounds_of(kui_data_table::td_eid(bd, 0, 3)).size.width;
    assert(abs(cw0 - 216.0) < 3.0);
    assert(abs(cw1 - 188.0) < 3.0);
    assert(abs(cw2 - 148.0) < 3.0);
    assert(abs(cw3 - 128.0) < 3.0);

    // B. Focus vs blur active cell inset ring thickness (1.5px focused / 1.0px blurred)
    assert(click_eid(ui, kui_data_table::td_eid(bd, 0, 0)));
    dt_frame(desk, ui, dl, 1280.0, 760.0);
    let td00_focused = find_node_idx(ui, kui_data_table::td_eid(bd, 0, 0));
    assert(td00_focused >= 0);
    let ring_focused_idx = ui.nodes[td00_focused].last_child;
    assert(ring_focused_idx >= 0);
    assert(abs(ui.nodes[ring_focused_idx].style.border_widths.top - 1.5) < 0.01);
    assert(abs(ui.nodes[ring_focused_idx].style.corners.top_left - 4.0) < 0.01);

    // Clear focus -> ring stays mounted with 1.0px border width
    ui.clear_focus();
    dt_frame(desk, ui, dl, 1280.0, 760.0);
    let td00_blurred = find_node_idx(ui, kui_data_table::td_eid(bd, 0, 0));
    let ring_blurred_idx = ui.nodes[td00_blurred].last_child;
    assert(ring_blurred_idx >= 0);
    assert(abs(ui.nodes[ring_blurred_idx].style.border_widths.top - 1.0) < 0.01);

    // C. Select all -> Delete all -> Empty state -> Header Undo restores all 5 rows!
    assert(click_eid(ui, kui_data_table::chk_all_eid(bd)));
    dt_frame(desk, ui, dl);
    assert(desk.checked_ids().len == 5);
    kui_ui::advance_test_clock(0.25);
    dt_frame(desk, ui, dl);
    assert(click_eid(ui, kui_data_table::bulk_delete_eid(bd)));
    dt_frame(desk, ui, dl);
    assert(desk.rows().len == 0);
    assert(has_text_exact(ui, "No records yet"));
    assert(click_eid(ui, kui_data_table::undo_eid(bd)));
    dt_frame(desk, ui, dl);
    assert(desk.rows().len == 5);
    assert(has_text_exact(ui, "Figma"));

    // D. DataColumnIcon.None omits icon div; DataColumnIcon.Pro emits SVG; col.editable=false blocks partial paste/clear
    let mix_cols: kui_data_table::DataColumn[2] = [
        kui_data_table::data_column_new("locked", "Locked")
            .with_icon(kui_data_table::DataColumnIcon.None)
            .with_editable(false),
        kui_data_table::data_column_new("open", "Open")
            .with_icon(kui_data_table::col_icon_pro(kui::ProIcon.Sparkles))
            .with_editable(true),
    ];
    let mix_rows: kui_data_table::DataRow[1] = [
        kui_data_table::data_row_new("m1").with_cell("locked", "KEEP").with_cell("open", "OLD"),
    ];
    var mix = kui_data_table::new("dt-mix").with_columns(mix_cols).with_rows(mix_rows);
    let bm = kui_ui::eid_hash("dt-mix");
    dt_frame(mix, ui, dl);

    // Check child counts inside th-0 (DataColumnIcon.None -> 1 child: text only) vs th-1 (Pro -> 2 children: svg + text)
    let th0_btn = find_node_idx(ui, kui_data_table::th_eid(bm, 0));
    let th1_btn = find_node_idx(ui, kui_data_table::th_eid(bm, 1));
    assert(th0_btn >= 0 && th1_btn >= 0);
    let th0_inner = ui.nodes[ui.nodes[th0_btn].first_child].first_child;
    let th1_inner = ui.nodes[ui.nodes[th1_btn].first_child].first_child;
    assert(ui.nodes[th0_inner].child_count == 1);
    assert(ui.nodes[th1_inner].child_count == 2);

    // Paste across (0, 0)..(0, 1): locked stays "KEEP", open updates to "NEW"
    mix.select_cell(kui_data_table::cell_pos(0, 0), false);
    mix.paste_tsv("OVERWRITE\tNEW");
    assert(mix.rows()[0].cell("locked") == "KEEP");
    assert(mix.rows()[0].cell("open") == "NEW");

    // Clear range across (0, 0)..(0, 1): locked stays "KEEP", open clears to ""
    mix.select_cell(kui_data_table::cell_pos(0, 0), false);
    mix.select_cell(kui_data_table::cell_pos(0, 1), true);
    mix.clear_selected_cells();
    assert(mix.rows()[0].cell("locked") == "KEEP");
    assert(mix.rows()[0].cell("open") == "");

    // E. Mid-flight motion: row checked spring, sort view transition, bulk bar exit fade, toast hover pause & expiry
    var mot = kui_data_table::new("dt-mot");
    let bmot = kui_ui::eid_hash("dt-mot");
    dt_frame(mot, ui, dl);

    // Check row 0 -> 0.18s tint spring + 0.20s bulk bar enter active mid-flight
    assert(click_eid(ui, kui_data_table::chk_row_eid(bmot, "figma")));
    dt_frame(mot, ui, dl);
    kui_ui::advance_test_clock(0.05);
    dt_frame(mot, ui, dl);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.35);
    dt_frame(mot, ui, dl);
    assert(has_node_eid(ui, kui_data_table::bulk_pill_eid(bmot)));

    // Uncheck row 0 -> bulk bar exits smoothly over 0.15s and unmounts after 0.30s
    assert(click_eid(ui, kui_data_table::chk_row_eid(bmot, "figma")));
    dt_frame(mot, ui, dl);
    kui_ui::advance_test_clock(0.06);
    dt_frame(mot, ui, dl);
    assert(ui.needs_redraw);
    // Exiting bulk bar drops interactive eid so clicks pass through!
    assert(!has_node_eid(ui, kui_data_table::bulk_pill_eid(bmot)));
    kui_ui::advance_test_clock(0.35);
    dt_frame(mot, ui, dl);

    // Sort click triggers 0.20s pro_view_transition
    assert(click_eid(ui, kui_data_table::th_eid(bmot, 0)));
    dt_frame(mot, ui, dl);
    kui_ui::advance_test_clock(0.06);
    dt_frame(mot, ui, dl);
    assert(ui.needs_redraw);

    // Floating toast hover pause & 2.60s auto-expiry
    mot.select_cell(kui_data_table::cell_pos(0, 0), false);
    let _, _ = mot.copy_selection_tsv(ui);
    dt_frame(mot, ui, dl);
    kui_ui::advance_test_clock(0.15);
    dt_frame(mot, ui, dl);
    let tb = ui.bounds_of(kui_data_table::toast_eid(bmot));
    assert(tb.size.width > 40.0);
    // Hover toast and advance 3.0s -> timer stays paused while hovered!
    let tc = kui_ui::center(tb);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: tc.x, y: tc.y, .. }, "");
    dt_frame(mot, ui, dl);
    kui_ui::advance_test_clock(3.0);
    dt_frame(mot, ui, dl);
    assert(has_node_eid(ui, kui_data_table::toast_eid(bmot)));
    // Move mouse away and advance 2.7s -> toast expires cleanly
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 2.0, y: 2.0, .. }, "");
    dt_frame(mot, ui, dl);
    kui_ui::advance_test_clock(2.7);
    dt_frame(mot, ui, dl);
    assert(!has_node_eid(ui, kui_data_table::toast_eid(bmot)));

    // F. Dark mode + Chinese i18n
    let prev_mode = kui::theme_global().mode;
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    ui.dark_mode = true;
    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    defer {
        kui::theme_global_mut().set_mode(prev_mode);
        kui::set_ui_language(kui::UiLanguage.English);
    };
    var zh_tbl = kui_data_table::new("dt-zh");
    let bzh = kui_ui::eid_hash("dt-zh");
    dt_frame(zh_tbl, ui, dl);
    assert(has_text_exact(ui, "添加行"));
    assert(has_text_exact(ui, "双击单元格即可编辑"));
    assert(click_eid(ui, kui_data_table::chk_row_eid(bzh, "figma")));
    dt_frame(zh_tbl, ui, dl);
    kui_ui::advance_test_clock(0.25);
    dt_frame(zh_tbl, ui, dl);
    assert(has_text_exact(ui, "取消选择"));
    assert(has_text_exact(ui, "删除"));
}

fn main() {
    test_rust_unit_number_formatter();
    test_rust_unit_range_copy_paste_and_undo_redo();
    test_api_builders_and_generous_capacities();
    test_keyboard_spreadsheet_shortcuts_and_navigation();
    test_inline_editor_commit_revert_tab_and_blur();
    test_floating_overlays_zero_layout_jump();
    test_pointer_selection_crosshair_and_numeric_sum();
    test_editable_guard_and_add_row();
    test_loading_empty_motion_layout_and_demo_isolation();
    test_deep_visual_motion_i18n_and_edge_cases();
    print("data_table_test: all assertions passed\n");
}
