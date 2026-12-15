// DataTable — Spreadsheet-grade data table with cell-range selection, in-place editing,
// floating tag picker & bulk action overlays, TSV copy/paste, 64-step undo/redo history,
// row checkboxes with animated check draw, and column sorting with view transitions.
// 1:1 source-level, visual, layout, motion, and keyboard/spreadsheet parity port of upstream KUI:
//   - registry/src/components/data_table.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_data_table;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.svg;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.brand_mark;
import primitives.clipboard;
import primitives.control;
import primitives.editor;
import primitives.family;
import primitives.kense_mark;
import primitives.pro_icons;
import primitives.ops_surface;
import components.pro_chrome;

// --- Capacity Constants ---

const MAX_UNDO_STEPS: i64 = 64;
const MAX_ROWS: i64 = 64;
const MAX_COLS: i64 = 12;
const MAX_CELL_BYTES: i64 = 256;
const MAX_TSV_BYTES: i64 = 4096;
const MAX_OPTIONS: i64 = 16;
const MAX_TAG_TONES: i64 = 32;
const MAX_EVENTS: i64 = 8;

// --- SVG Artwork Constants (1:1 with data_table.rs) ---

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

let PREVIEW_DEMO_KEYS: const u8[:][16] = [
    "demo:data_table:0",
    "demo:data_table:1",
    "demo:data_table:2",
    "demo:data_table:3",
    "demo:data_table:4",
    "demo:data_table:5",
    "demo:data_table:6",
    "demo:data_table:7",
    "demo:data_table:8",
    "demo:data_table:9",
    "demo:data_table:10",
    "demo:data_table:11",
    "demo:data_table:12",
    "demo:data_table:13",
    "demo:data_table:14",
    "demo:data_table:15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in data_table.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { base }
fn loading_eid(base: u64) -> u64 { eid_key(base, "loading") }
fn hscroll_eid(base: u64) -> u64 { eid_key(base, "hscroll") }
fn undo_eid(base: u64) -> u64 { eid_key(base, "undo-btn") }
fn redo_eid(base: u64) -> u64 { eid_key(base, "redo-btn") }
fn chk_all_eid(base: u64) -> u64 { eid_key(base, "chk-all") }
fn th_eid(base: u64, col_idx: i64) -> u64 { eid_key(base, str("th-", col_idx)) }
fn tr_eid(base: u64, row_id: const u8[:]) -> u64 { eid_key(base, str("tr-", row_id)) }
fn tr_chk_sp_eid(base: u64, row_id: const u8[:]) -> u64 { eid_key(base, str("tr-chk-sp-", row_id)) }
fn chk_row_eid(base: u64, row_id: const u8[:]) -> u64 { eid_key(base, str("chk-", row_id)) }
fn td_eid(base: u64, vis_r: i64, col_idx: i64) -> u64 { eid_key(base, str("td-", vis_r, "-", col_idx)) }
fn sort_vtx_eid(base: u64) -> u64 { eid_key(base, "sort-vtx") }
fn cell_editor_eid(base: u64) -> u64 { eid_key(base, "cell-ed") }
fn tag_picker_eid(base: u64) -> u64 { eid_key(base, "tag-picker") }
fn tag_picker_pres_eid(base: u64) -> u64 { eid_key(base, "tag-picker-pres") }
fn tag_opt_eid(base: u64, opt_i: i64) -> u64 { eid_key(base, str("tag-opt-", opt_i)) }
fn tag_chk_eid(base: u64, opt_i: i64) -> u64 { eid_key(base, str("tag-chk-", opt_i)) }
fn bulk_pop_eid(base: u64) -> u64 { eid_key(base, "bulk-pop") }
fn bulk_pill_eid(base: u64) -> u64 { eid_key(base, "bulk-pill") }
fn bulk_cnt_lbl_eid(base: u64) -> u64 { eid_key(base, "bulk-cnt-lbl") }
fn bulk_clear_eid(base: u64) -> u64 { eid_key(base, "bulk-clear") }
fn bulk_delete_eid(base: u64) -> u64 { eid_key(base, "bulk-delete") }
fn add_row_eid(base: u64) -> u64 { eid_key(base, "add-row") }
fn empty_add_eid(base: u64) -> u64 { eid_key(base, "empty-add") }
fn summary_lbl_eid(base: u64) -> u64 { eid_key(base, "summary-lbl") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "toast") }

// --- UTF-8 Safe Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = utf8_clip(src, 32);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(src, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf256(src: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(src, 256);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf4096(src: const u8[:]) -> u8[..4096] {
    var out: u8[..4096] = [];
    let n = utf8_clip(src, 4096);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    var idx: i64 = 0;
    while idx < a.len {
        if a[idx] != b[idx] { return false; }
        idx += 1;
    }
    true
}

fn cmp_ci(a: const u8[:], b: const u8[:]) -> i64 {
    let n = min(a.len, b.len);
    var idx: i64 = 0;
    while idx < n {
        var ca = a[idx];
        var cb = b[idx];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca < cb { return -1; }
        if ca > cb { return 1; }
        idx += 1;
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    0
}

fn is_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn is_trimmed_empty(src: const u8[:]) -> bool {
    trim_ws(src).len == 0
}

fn push_utf8_cp_dyn(dst: u8[>..]&, cp: u32) {
    if cp < 0x80 {
        dst.push(cp as u8);
    } else if cp < 0x800 {
        dst.push((0xC0 | (cp >> 6)) as u8);
        dst.push((0x80 | (cp & 0x3F)) as u8);
    } else if cp < 0x10000 {
        dst.push((0xE0 | (cp >> 12)) as u8);
        dst.push((0x80 | ((cp >> 6) & 0x3F)) as u8);
        dst.push((0x80 | (cp & 0x3F)) as u8);
    } else if cp <= 0x10FFFF {
        dst.push((0xF0 | (cp >> 18)) as u8);
        dst.push((0x80 | ((cp >> 12) & 0x3F)) as u8);
        dst.push((0x80 | ((cp >> 6) & 0x3F)) as u8);
        dst.push((0x80 | (cp & 0x3F)) as u8);
    }
}

fn push_unicode_minus(dst: u8[>..]&) {
    // U+2212 MINUS SIGN: UTF-8 0xE2 0x88 0x92 ("−")
    dst.push(0xE2);
    dst.push(0x88);
    dst.push(0x92);
}

fn is_unicode_minus_at(src: const u8[:], idx: i64) -> bool {
    idx + 2 < src.len && src[idx] == 0xE2 && src[idx + 1] == 0x88 && src[idx + 2] == 0x92
}

// --- Numeric Parsing & Formatting (1:1 with data_table.rs) ---

struct NumParse {
    ok: bool = false,
    val: f64 = 0.0,
    frac_len: i64 = 0,
}

fn parse_cleaned_number(cleaned: const u8[:]) -> NumParse {
    if cleaned.len == 0 { return NumParse { ok: false, val: 0.0, frac_len: 0 }; }
    var idx: i64 = 0;
    var neg = false;
    if cleaned[idx] == '-' {
        neg = true;
        idx += 1;
    } else if cleaned[idx] == '+' {
        idx += 1;
    }
    var int_p: f64 = 0.0;
    var frac_p: f64 = 0.0;
    var frac_d: f64 = 1.0;
    var in_frac = false;
    var frac_cnt: i64 = 0;
    var digits: i64 = 0;
    while idx < cleaned.len {
        let ch = cleaned[idx];
        if ch == '.' {
            if in_frac { return NumParse { ok: false, val: 0.0, frac_len: 0 }; }
            in_frac = true;
            idx += 1;
            continue;
        }
        if ch >= '0' && ch <= '9' {
            let d = (ch - '0') as f64;
            if in_frac {
                frac_p = frac_p * 10.0 + d;
                frac_d *= 10.0;
                frac_cnt += 1;
            } else {
                int_p = int_p * 10.0 + d;
            }
            digits += 1;
            idx += 1;
        } else {
            return NumParse { ok: false, val: 0.0, frac_len: 0 };
        }
    }
    if digits == 0 { return NumParse { ok: false, val: 0.0, frac_len: 0 }; }
    var v = int_p + frac_p / frac_d;
    if neg { v = -v; }
    if !is_finite(v as f32) { return NumParse { ok: false, val: 0.0, frac_len: 0 }; }
    NumParse { ok: true, val: v, frac_len: frac_cnt }
}

// Parse a numeric cell for sorting and range sums. Handles Unicode minus `−`, commas, `$`, `%`, and spaces.
fn parse_numeric(raw: const u8[:]) -> NumParse {
    let trimmed = trim_ws(raw);
    if trimmed.len == 0 { return NumParse { ok: false, val: 0.0, frac_len: 0 }; }
    var cleaned: u8[>..] = [];
    var idx: i64 = 0;
    while idx < trimmed.len {
        if is_unicode_minus_at(trimmed, idx) {
            cleaned.push('-');
            idx += 3;
            continue;
        }
        let ch = trimmed[idx];
        if ch == ',' || ch == '$' || ch == '%' || ch == ' ' || ch == '_' {
            idx += 1;
            continue;
        }
        cleaned.push(ch);
        idx += 1;
    }
    parse_cleaned_number(cleaned)
}

fn pow10_i64(n: i64) -> i64 {
    var out: i64 = 1;
    var k: i64 = 0;
    while k < n {
        out *= 10;
        k += 1;
    }
    out
}

// Format a numeric string with grouped thousands and a real Unicode minus sign (`−4,200`).
// Exact 1:1 port of `data_table.rs::format_number_cell`.
fn format_number_cell(raw: const u8[:]) -> u8[>..] {
    let trimmed = trim_ws(raw);
    var out: u8[>..] = [];
    if trimmed.len == 0 { return out; }

    var normalized: u8[>..] = [];
    var idx: i64 = 0;
    while idx < trimmed.len {
        if is_unicode_minus_at(trimmed, idx) {
            normalized.push('-');
            idx += 3;
            continue;
        }
        let ch = trimmed[idx];
        if ch == ',' || ch == '_' || ch == ' ' {
            idx += 1;
            continue;
        }
        normalized.push(ch);
        idx += 1;
    }

    let parsed = parse_cleaned_number(normalized);
    if !parsed.ok {
        out.append(trimmed);
        return out;
    }

    let val = parsed.val;
    let neg = val < 0.0;
    let abs_val = if neg { -val } else { val };
    let frac_digits = min(6, parsed.frac_len);

    var int_i: i64 = 0;
    var frac_i: i64 = 0;
    if frac_digits > 0 {
        let p10 = pow10_i64(frac_digits);
        let int_f = floor(abs_val);
        let frac_f = abs_val - int_f;
        int_i = int_f as! i64;
        frac_i = floor(frac_f * p10 + 0.5) as! i64;
        if frac_i >= p10 {
            frac_i -= p10;
            int_i += 1;
        }
    } else {
        int_i = floor(abs_val + 0.5) as! i64;
    }

    // Render integer digits into reversed buffer
    var rev: u8[..32] = [];
    if int_i == 0 {
        rev.push('0');
    } else {
        var tmp = int_i;
        while tmp > 0 {
            rev.push(('0' + (tmp % 10)) as u8);
            tmp /= 10;
        }
    }

    let is_zero_all = int_i == 0 && frac_i == 0;
    if neg && !is_zero_all {
        push_unicode_minus(out);
    }

    let n_int = rev.len;
    var k: i64 = 0;
    while k < n_int {
        if k > 0 && ((n_int - k) % 3) == 0 {
            out.push(',');
        }
        out.push(rev[n_int - 1 - k]);
        k += 1;
    }

    if frac_digits > 0 {
        out.push('.');
        var f_rev: u8[..8] = [];
        var f_tmp = frac_i;
        var fk: i64 = 0;
        while fk < frac_digits {
            f_rev.push(('0' + (f_tmp % 10)) as u8);
            f_tmp /= 10;
            fk += 1;
        }
        var fi: i64 = frac_digits - 1;
        while fi >= 0 {
            out.push(f_rev[fi]);
            fi -= 1;
        }
    }
    out
}

fn format_sum_cell(sum_val: f64) -> u8[>..] {
    let neg = sum_val < 0.0;
    let abs_v = if neg { -sum_val } else { sum_val };
    let cents = floor(abs_v * 100.0 + 0.5) as! i64;
    let whole = cents / 100;
    let rem = cents % 100;
    var raw: u8[>..] = [];
    if neg && cents > 0 { raw.push('-'); }
    raw.append(str(whole));
    if rem != 0 {
        raw.push('.');
        raw.push(('0' + (rem / 10)) as u8);
        raw.push(('0' + (rem % 10)) as u8);
    }
    format_number_cell(raw)
}

// --- Public Data Model Types (1:1 with data_table.rs) ---

// Cell value presentation and editing behavior for a `DataColumn`.
enum DataColumnType {
    Title,
    Tag,
    Link,
    Number,
    Text,
}

// Semantic badge color tone for `DataColumnType.Tag` values.
enum DataTagTone {
    Blue,
    Violet,
    Pink,
    Green,
    Amber,
    Gray,
}

fn tag_tone_colors(tone: DataTagTone, dark: bool) -> kgpui::Hsla, kgpui::Hsla {
    match tone {
        Blue => if dark {
            return kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.16), kui_ui::rgb(0x8bcbfe);
        } else {
            return kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.08), kui_ui::rgb(0x0190fe);
        },
        Violet => if dark {
            return kgpui::hsla(268.0 / 360.0, 0.78, 0.74, 0.18), kui_ui::rgb(0xb98af0);
        } else {
            return kgpui::hsla(272.0 / 360.0, 0.85, 0.63, 0.10), kui_ui::rgb(0x8a35d6);
        },
        Pink => if dark {
            return kgpui::hsla(327.0 / 360.0, 0.81, 0.68, 0.16), kui_ui::rgb(0xf06db5);
        } else {
            return kgpui::hsla(327.0 / 360.0, 0.84, 0.59, 0.09), kui_ui::rgb(0xc21f78);
        },
        Green => if dark {
            return kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.15), kui_ui::rgb(0x7dcf9f);
        } else {
            return kgpui::hsla(145.0 / 360.0, 0.49, 0.58, 0.11), kui_ui::rgb(0x1e8a4f);
        },
        Amber => if dark {
            return kgpui::hsla(46.0 / 360.0, 0.75, 0.60, 0.15), kui_ui::rgb(0xe6c24d);
        } else {
            return kgpui::hsla(45.0 / 360.0, 1.0, 0.45, 0.12), kui_ui::rgb(0x8f6c00);
        },
        Gray => if dark {
            return kgpui::hsla(0.0, 0.0, 1.0, 0.08), kgpui::hsla(0.0, 0.0, 1.0, 0.62);
        } else {
            return kgpui::hsla(0.0, 0.0, 0.0, 0.05), kgpui::hsla(0.0, 0.0, 0.0, 0.61);
        },
    }
}

// Leading header glyph displayed beside a `DataColumn` label.
enum DataColumnIcon {
    None,
    Text,
    Tag,
    Link,
    Calendar,
    Number,
    Pro { icon: kui::ProIcon },
}

fn col_icon_pro(icon: kui::ProIcon) -> DataColumnIcon {
    DataColumnIcon.Pro { icon: icon }
}

// Optional leading brand or app mark rendered in `DataColumnType.Title` cells.
enum DataRowLogo {
    None,
    Figma,
    Linear,
    Vercel,
    Framer,
    Loom,
    App { name: u8[..48] },
}

fn row_logo_app(name: const u8[:]) -> DataRowLogo {
    DataRowLogo.App { name: buf48(name) }
}

// Active sort order on a `DataTable` column.
enum SortDirection {
    Asc,
    Desc,
}

// Zero-based `(row, col)` coordinate in the visible grid of `DataTable`.
struct DataCellPos {
    row: i64 = 0,
    col: i64 = 0,
}

fn cell_pos(row: i64, col: i64) -> DataCellPos {
    DataCellPos { row: row, col: col }
}

fn cell_pos_eq(a: DataCellPos, b: DataCellPos) -> bool {
    a.row == b.row && a.col == b.col
}

// Column definition for `DataTable`.
struct DataColumn {
    key: u8[..32] = [],
    label: u8[..48] = [],
    icon: DataColumnIcon = DataColumnIcon.Text,
    has_width: bool = false,
    width: f32 = 0.0,
    col_type: DataColumnType = DataColumnType.Text,
    editable: bool = true,
    options: u8[..48][..16] = [],
}

fn data_column_new(key: const u8[:], label: const u8[:]) -> DataColumn {
    DataColumn {
        key: buf32(key),
        label: buf48(label),
        icon: DataColumnIcon.Text,
        has_width: false,
        width: 0.0,
        col_type: DataColumnType.Text,
        editable: true,
        options: [],
    }
}

fn with_type(col: DataColumn, col_type: DataColumnType) -> DataColumn {
    var out = col;
    out.col_type = col_type;
    out.icon = match col_type {
        Title => DataColumnIcon.Text,
        Text => DataColumnIcon.Text,
        Tag => DataColumnIcon.Tag,
        Link => DataColumnIcon.Link,
        Number => DataColumnIcon.Number,
    };
    out
}

fn with_icon(col: DataColumn, icon: DataColumnIcon) -> DataColumn {
    var out = col;
    out.icon = icon;
    out
}

fn with_width(col: DataColumn, width: f32) -> DataColumn {
    var out = col;
    out.has_width = true;
    out.width = max(72.0, width);
    out
}

fn with_editable(col: DataColumn, editable: bool) -> DataColumn {
    var out = col;
    out.editable = editable;
    out
}

fn with_options(col: DataColumn, options: const u8[:][:]) -> DataColumn {
    var out = col;
    out.options.resize(0);
    var idx: i64 = 0;
    while idx < options.len && idx < MAX_OPTIONS {
        out.options.push(buf48(options[idx]));
        idx += 1;
    }
    out
}

// Single key -> value cell entry stored in `DataRow`.
struct DataCellEntry {
    key: u8[..32] = [],
    value: u8[..256] = [],
}

// Single record row inside `DataTable`.
struct DataRow {
    id: u8[..48] = [],
    logo: DataRowLogo = DataRowLogo.None,
    checked: bool = false,
    cells: DataCellEntry[..12] = [],
}

fn data_row_new(id: const u8[:]) -> DataRow {
    DataRow {
        id: buf48(id),
        logo: DataRowLogo.None,
        checked: false,
        cells: [],
    }
}

fn with_logo(row: DataRow, logo: DataRowLogo) -> DataRow {
    var out = row;
    out.logo = logo;
    out
}

fn set_cell(row: DataRow&, key: const u8[:], value: const u8[:]) {
    var idx: i64 = 0;
    while idx < row.cells.len {
        if bytes_eq(row.cells[idx].key, key) {
            row.cells[idx].value = buf256(value);
            return;
        }
        idx += 1;
    }
    if row.cells.len < MAX_COLS {
        row.cells.push(DataCellEntry {
            key: buf32(key),
            value: buf256(value),
        });
    }
}

fn with_cell(row: DataRow, key: const u8[:], value: const u8[:]) -> DataRow {
    var out = row;
    out.set_cell(key, value);
    out
}

fn cell(row: const DataRow&, key: const u8[:]) -> const u8[:] {
    var idx: i64 = 0;
    while idx < row.cells.len {
        if bytes_eq(row.cells[idx].key, key) {
            return row.cells[idx].value;
        }
        idx += 1;
    }
    ""
}

// Tag tone mapping entry (`label -> DataTagTone`).
struct DataTagToneEntry {
    label: u8[..48] = [],
    tone: DataTagTone = DataTagTone.Gray,
}

fn tag_tone_entry(label: const u8[:], tone: DataTagTone) -> DataTagToneEntry {
    DataTagToneEntry {
        label: buf48(label),
        tone: tone,
    }
}

fn lookup_tag_tone(tones: const DataTagToneEntry[:], label: const u8[:]) -> DataTagTone {
    var idx: i64 = 0;
    while idx < tones.len {
        if bytes_eq(tones[idx].label, label) {
            return tones[idx].tone;
        }
        idx += 1;
    }
    DataTagTone.Gray
}

// Typed interaction and mutation events emitted by `DataTable` (1:1 with data_table.rs).
enum DataTableEvent {
    RowsChanged {
        row_count: i64,
    },
    CellEdited {
        row_id: u8[..48],
        column_key: u8[..32],
        value: u8[..256],
    },
    SelectionChanged {
        ids: u8[..48][..64],
    },
    RangeChanged {
        anchor: DataCellPos,
        active: DataCellPos,
    },
    SortChanged {
        has_sort: bool,
        column_key: u8[..32],
        direction: SortDirection,
    },
    Copied {
        rows: i64,
        cols: i64,
    },
    Pasted {
        rows: i64,
        cols: i64,
    },
}

enum MoveAfterCommit {
    Stay,
    Down,
    NextCol,
    PrevCol,
}

// --- Heap-Backed 64-Step Undo/Redo Arena (keeps DataTable stack footprint compact) ---

struct UndoCellRec {
    key: u8[..32] = [],
    value: u8[..256] = [],
}

struct UndoRowRec {
    id: u8[..48] = [],
    logo: DataRowLogo = DataRowLogo.None,
    checked: bool = false,
    cell_start: i64 = 0,
    cell_count: i64 = 0,
}

struct UndoSnapRec {
    owner: u64 = 0,
    is_redo: bool = false,
    alive: bool = true,
    row_start: i64 = 0,
    row_count: i64 = 0,
}

root struct UndoArena {
    next_owner: u64 = 1,
    dead_snaps: i64 = 0,
    snaps: UndoSnapRec[>..] = [],
    rows: UndoRowRec[>..] = [],
    cells: UndoCellRec[>..] = [],
}

var g_undo: UndoArena = UndoArena {};

fn alloc_undo_owner() -> u64 {
    let owner_id = g_undo.next_owner;
    g_undo.next_owner += 1;
    owner_id
}

fn undo_compact() {
    var new_snaps: UndoSnapRec[>..] = [];
    var new_rows: UndoRowRec[>..] = [];
    var new_cells: UndoCellRec[>..] = [];
    var si: i64 = 0;
    while si < g_undo.snaps.len {
        let sn = g_undo.snaps[si];
        if sn.alive {
            let r_start = new_rows.len;
            var ri: i64 = 0;
            while ri < sn.row_count {
                let rr = g_undo.rows[sn.row_start + ri];
                let c_start = new_cells.len;
                var ci: i64 = 0;
                while ci < rr.cell_count {
                    new_cells.push(g_undo.cells[rr.cell_start + ci]);
                    ci += 1;
                }
                new_rows.push(UndoRowRec {
                    id: rr.id,
                    logo: rr.logo,
                    checked: rr.checked,
                    cell_start: c_start,
                    cell_count: rr.cell_count,
                });
                ri += 1;
            }
            new_snaps.push(UndoSnapRec {
                owner: sn.owner,
                is_redo: sn.is_redo,
                alive: true,
                row_start: r_start,
                row_count: sn.row_count,
            });
        }
        si += 1;
    }
    g_undo.snaps.resize(0);
    var ns: i64 = 0;
    while ns < new_snaps.len {
        g_undo.snaps.push(new_snaps[ns]);
        ns += 1;
    }
    g_undo.rows.resize(0);
    var nr: i64 = 0;
    while nr < new_rows.len {
        g_undo.rows.push(new_rows[nr]);
        nr += 1;
    }
    g_undo.cells.resize(0);
    var nc: i64 = 0;
    while nc < new_cells.len {
        g_undo.cells.push(new_cells[nc]);
        nc += 1;
    }
    g_undo.dead_snaps = 0;
}

fn undo_maybe_compact() {
    if g_undo.dead_snaps >= 96 {
        undo_compact();
    }
}

fn undo_clear_owner(owner: u64) {
    if owner == 0 { return; }
    var si: i64 = 0;
    while si < g_undo.snaps.len {
        if g_undo.snaps[si].alive && g_undo.snaps[si].owner == owner {
            g_undo.snaps[si].alive = false;
            g_undo.dead_snaps += 1;
        }
        si += 1;
    }
    undo_maybe_compact();
}

fn undo_clear_redo(owner: u64) {
    if owner == 0 { return; }
    var si: i64 = 0;
    while si < g_undo.snaps.len {
        if g_undo.snaps[si].alive && g_undo.snaps[si].owner == owner && g_undo.snaps[si].is_redo {
            g_undo.snaps[si].alive = false;
            g_undo.dead_snaps += 1;
        }
        si += 1;
    }
    undo_maybe_compact();
}

fn undo_count(owner: u64, is_redo: bool) -> i64 {
    if owner == 0 { return 0; }
    var cnt: i64 = 0;
    var si: i64 = 0;
    while si < g_undo.snaps.len {
        let sn = g_undo.snaps[si];
        if sn.alive && sn.owner == owner && sn.is_redo == is_redo {
            cnt += 1;
        }
        si += 1;
    }
    cnt
}

fn undo_evict_oldest(owner: u64, is_redo: bool) {
    var si: i64 = 0;
    while si < g_undo.snaps.len {
        let sn = g_undo.snaps[si];
        if sn.alive && sn.owner == owner && sn.is_redo == is_redo {
            g_undo.snaps[si].alive = false;
            g_undo.dead_snaps += 1;
            return;
        }
        si += 1;
    }
}

fn undo_push_snap(owner: u64, is_redo: bool, rows: const DataRow[:]) {
    if owner == 0 { return; }
    if undo_count(owner, is_redo) >= MAX_UNDO_STEPS {
        undo_evict_oldest(owner, is_redo);
    }
    let r_start = g_undo.rows.len;
    var ri: i64 = 0;
    while ri < rows.len {
        let row = rows[ri];
        let c_start = g_undo.cells.len;
        var ci: i64 = 0;
        while ci < row.cells.len {
            g_undo.cells.push(UndoCellRec {
                key: row.cells[ci].key,
                value: row.cells[ci].value,
            });
            ci += 1;
        }
        g_undo.rows.push(UndoRowRec {
            id: row.id,
            logo: row.logo,
            checked: row.checked,
            cell_start: c_start,
            cell_count: row.cells.len,
        });
        ri += 1;
    }
    g_undo.snaps.push(UndoSnapRec {
        owner: owner,
        is_redo: is_redo,
        alive: true,
        row_start: r_start,
        row_count: rows.len,
    });
    undo_maybe_compact();
}

fn undo_pop_snap(owner: u64, is_redo: bool, dst_rows: DataRow[..64]&) -> bool {
    if owner == 0 { return false; }
    var si: i64 = g_undo.snaps.len - 1;
    while si >= 0 {
        let sn = g_undo.snaps[si];
        if sn.alive && sn.owner == owner && sn.is_redo == is_redo {
            dst_rows.resize(0);
            var ri: i64 = 0;
            while ri < sn.row_count && dst_rows.len < MAX_ROWS {
                let rr = g_undo.rows[sn.row_start + ri];
                var row = DataRow {
                    id: rr.id,
                    logo: rr.logo,
                    checked: rr.checked,
                    cells: [],
                };
                var ci: i64 = 0;
                while ci < rr.cell_count && row.cells.len < MAX_COLS {
                    let rc = g_undo.cells[rr.cell_start + ci];
                    row.cells.push(DataCellEntry {
                        key: rc.key,
                        value: rc.value,
                    });
                    ci += 1;
                }
                dst_rows.push(row);
                ri += 1;
            }
            g_undo.snaps[si].alive = false;
            g_undo.dead_snaps += 1;
            undo_maybe_compact();
            return true;
        }
        si -= 1;
    }
    false
}

// --- Main DataTable Struct ---

struct DataTable {
    initialized: bool = false,
    id_buf: u8[..64] = [],
    title: u8[..64] = [],
    columns: DataColumn[..12] = [],
    rows: DataRow[..64] = [],
    tag_tones: DataTagToneEntry[..32] = [],
    editable: bool = true,
    loading: bool = false,
    empty: bool = false,
    has_sel: bool = false,
    anchor_cell: DataCellPos = DataCellPos {},
    active_cell: DataCellPos = DataCellPos {},
    dragging_cells: bool = false,
    editing_active: bool = false,
    editing_cell: DataCellPos = DataCellPos {},
    tag_picker_open: bool = false,
    tag_picker_cell: DataCellPos = DataCellPos {},
    tag_picker_hi: i64 = 0,
    has_last_tag_picker: bool = false,
    last_tag_picker_cell: DataCellPos = DataCellPos {},
    last_tag_picker_hi: i64 = 0,
    last_checked_cnt: i64 = 1,
    has_sort: bool = false,
    sort_col: i64 = 0,
    sort_dir: SortDirection = SortDirection.Asc,
    undo_owner: u64 = 0,
    internal_clipboard: u8[..4096] = [],
    next_row_seq: i64 = 6,
    cell_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineSingle, .. },
    editor_was_focused: bool = false,
    grid_was_focused: bool = false,
    skeleton_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    skeleton_init: bool = false,
    has_toast: bool = false,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: DataTableEvent[..8] = [],
}

type State = DataTable;

fn id_str(st: const DataTable&) -> const u8[:] {
    if st.id_buf.len > 0 { return st.id_buf; }
    "data-table"
}

fn emit_event(st: DataTable&, ev: DataTableEvent) {
    if st.event_log.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < st.event_log.len {
            st.event_log[idx - 1] = st.event_log[idx];
            idx += 1;
        }
        st.event_log[st.event_log.len - 1] = ev;
        return;
    }
    st.event_log.push(ev);
}

fn events(st: const DataTable&) -> const DataTableEvent[:] {
    st.event_log
}

fn clear_events(st: DataTable&) {
    st.event_log.resize(0);
}

fn show_toast(st: DataTable&, msg: const u8[:]) {
    st.has_toast = true;
    st.toast_msg = buf96(msg);
    st.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn set_tag_tone_in(tones: DataTagToneEntry[..32]&, label: const u8[:], tone: DataTagTone) {
    var idx: i64 = 0;
    while idx < tones.len {
        if bytes_eq(tones[idx].label, label) {
            tones[idx].tone = tone;
            return;
        }
        idx += 1;
    }
    if tones.len < MAX_TAG_TONES {
        tones.push(tag_tone_entry(label, tone));
    }
}

fn seed_design_stack(st: DataTable&) {
    st.columns.resize(0);
    st.columns.push(
        data_column_new("tool", "Tool")
            .with_type(DataColumnType.Title)
            .with_width(216.0)
    );
    let cat_opts: const u8[:][6] = [
        "Design",
        "Issue tracking",
        "Hosting",
        "Website",
        "Video",
        "Analytics",
    ];
    st.columns.push(
        data_column_new("category", "Category")
            .with_type(DataColumnType.Tag)
            .with_width(188.0)
            .with_options(cat_opts)
    );
    st.columns.push(
        data_column_new("website", "Website")
            .with_type(DataColumnType.Link)
            .with_width(148.0)
    );
    st.columns.push(
        data_column_new("renews", "Renews")
            .with_type(DataColumnType.Text)
            .with_icon(DataColumnIcon.Calendar)
            .with_width(128.0)
    );

    st.rows.resize(0);
    st.rows.push(
        data_row_new("figma")
            .with_logo(DataRowLogo.Figma)
            .with_cell("tool", "Figma")
            .with_cell("category", "Design")
            .with_cell("website", "figma.com")
            .with_cell("renews", "Mar 12, 2026")
    );
    st.rows.push(
        data_row_new("linear")
            .with_logo(DataRowLogo.Linear)
            .with_cell("tool", "Linear")
            .with_cell("category", "Issue tracking")
            .with_cell("website", "linear.app")
            .with_cell("renews", "Jan 4, 2026")
    );
    st.rows.push(
        data_row_new("vercel")
            .with_logo(DataRowLogo.Vercel)
            .with_cell("tool", "Vercel")
            .with_cell("category", "Hosting")
            .with_cell("website", "vercel.com")
            .with_cell("renews", "Aug 21, 2026")
    );
    st.rows.push(
        data_row_new("framer")
            .with_logo(DataRowLogo.Framer)
            .with_cell("tool", "Framer")
            .with_cell("category", "Website")
            .with_cell("website", "framer.com")
            .with_cell("renews", "May 2, 2026")
    );
    st.rows.push(
        data_row_new("loom")
            .with_logo(DataRowLogo.Loom)
            .with_cell("tool", "Loom")
            .with_cell("category", "Video")
            .with_cell("website", "loom.com")
            .with_cell("renews", "Nov 18, 2026")
    );

    st.tag_tones.resize(0);
    set_tag_tone_in(st.tag_tones, "Design", DataTagTone.Violet);
    set_tag_tone_in(st.tag_tones, "Issue tracking", DataTagTone.Blue);
    set_tag_tone_in(st.tag_tones, "Hosting", DataTagTone.Gray);
    set_tag_tone_in(st.tag_tones, "Website", DataTagTone.Pink);
    set_tag_tone_in(st.tag_tones, "Video", DataTagTone.Green);
    set_tag_tone_in(st.tag_tones, "Analytics", DataTagTone.Amber);
}

fn init_data_table(st: DataTable&, id: const u8[:]) {
    if st.undo_owner != 0 {
        undo_clear_owner(st.undo_owner);
    }
    let id_b = buf64(if id.len > 0 { id } else { "data-table" });
    let base = kui_ui::eid_hash(id_b);
    st.initialized = true;
    st.id_buf = id_b;
    st.title = buf64("Design Stack");
    st.editable = true;
    st.loading = false;
    st.empty = false;
    st.has_sel = false;
    st.anchor_cell = DataCellPos {};
    st.active_cell = DataCellPos {};
    st.dragging_cells = false;
    st.editing_active = false;
    st.editing_cell = DataCellPos {};
    st.tag_picker_open = false;
    st.tag_picker_cell = DataCellPos {};
    st.tag_picker_hi = 0;
    st.has_last_tag_picker = false;
    st.last_tag_picker_cell = DataCellPos {};
    st.last_tag_picker_hi = 0;
    st.last_checked_cnt = 1;
    st.has_sort = false;
    st.sort_col = 0;
    st.sort_dir = SortDirection.Asc;
    st.undo_owner = alloc_undo_owner();
    st.internal_clipboard.resize(0);
    st.next_row_seq = 6;
    st.cell_editor = kui::Editor {
        id: cell_editor_eid(base),
        mode: kui::InputMode.InlineSingle,
        ..
    };
    st.editor_was_focused = false;
    st.grid_was_focused = false;
    st.skeleton_clock = kui_ui::PhaseClock {};
    st.skeleton_init = false;
    st.has_toast = false;
    st.toast_msg.resize(0);
    st.toast_timer = kui::ProToastTimer {};
    st.event_log.resize(0);
    seed_design_stack(st);
}

fn ensure_init(st: DataTable&) {
    if !st.initialized {
        let name: const u8[:] = if st.id_buf.len > 0 { st.id_buf } else { "data-table" };
        init_data_table(st, name);
    } else if st.undo_owner == 0 {
        st.undo_owner = alloc_undo_owner();
    }
}

// Construct a `DataTable` preloaded with the canonical "Design Stack" workspace dataset.
fn new(id: const u8[:] = "data-table") -> DataTable {
    var out = DataTable {};
    init_data_table(out, id);
    out
}

// Set the card heading and accessible grid title.
fn with_title(st: DataTable, title: const u8[:]) -> DataTable {
    var out = st;
    out.title = buf64(title);
    out
}

// Replace the table column definitions.
fn with_columns(st: DataTable, cols: const DataColumn[:]) -> DataTable {
    var out = st;
    out.columns.resize(0);
    var idx: i64 = 0;
    while idx < cols.len && idx < MAX_COLS {
        out.columns.push(cols[idx]);
        idx += 1;
    }
    out.has_sel = false;
    out.has_sort = false;
    out.editing_active = false;
    out.tag_picker_open = false;
    out
}

// Replace the initial backing rows.
fn with_rows(st: DataTable, new_rows: const DataRow[:]) -> DataTable {
    var out = st;
    out.rows.resize(0);
    var idx: i64 = 0;
    while idx < new_rows.len && idx < MAX_ROWS {
        var r = new_rows[idx];
        r.checked = false;
        out.rows.push(r);
        idx += 1;
    }
    out.next_row_seq = out.rows.len + 1;
    out.has_sel = false;
    out.editing_active = false;
    out.tag_picker_open = false;
    out.undo_owner = alloc_undo_owner();
    out
}

// Map tag labels to semantic `DataTagTone` colors.
fn with_tag_tones(st: DataTable, tones: const DataTagToneEntry[:]) -> DataTable {
    var out = st;
    var idx: i64 = 0;
    while idx < tones.len {
        set_tag_tone_in(out.tag_tones, tones[idx].label, tones[idx].tone);
        idx += 1;
    }
    out
}

// Map a single tag label to a semantic `DataTagTone`.
fn with_tag_tone(st: DataTable, label: const u8[:], tone: DataTagTone) -> DataTable {
    var out = st;
    set_tag_tone_in(out.tag_tones, label, tone);
    out
}

// Enable or disable in-place editing, pasting, clearing, and row addition/deletion.
fn with_editable(st: DataTable, editable: bool) -> DataTable {
    var out = st;
    out.editable = editable;
    out
}

// Render synchronized skeleton placeholders while data loads.
fn with_loading(st: DataTable, loading: bool) -> DataTable {
    var out = st;
    out.loading = loading;
    out
}

// Force the empty-table state.
fn with_empty(st: DataTable, empty: bool) -> DataTable {
    var out = st;
    out.empty = empty;
    out
}

// --- Public Getters & State Queries ---

fn rows(st: const DataTable&) -> const DataRow[:] {
    st.rows
}

fn columns(st: const DataTable&) -> const DataColumn[:] {
    st.columns
}

fn checked_count(st: const DataTable&) -> i64 {
    var cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < st.rows.len {
        if st.rows[idx].checked { cnt += 1; }
        idx += 1;
    }
    cnt
}

fn checked_ids(st: const DataTable&) -> u8[..48][>..] {
    var out: u8[..48][>..] = [];
    var idx: i64 = 0;
    while idx < st.rows.len {
        if st.rows[idx].checked {
            out.push(st.rows[idx].id);
        }
        idx += 1;
    }
    out
}

fn checked_ids_bounded(st: const DataTable&) -> u8[..48][..64] {
    var out: u8[..48][..64] = [];
    var idx: i64 = 0;
    while idx < st.rows.len && out.len < MAX_ROWS {
        if st.rows[idx].checked {
            out.push(st.rows[idx].id);
        }
        idx += 1;
    }
    out
}

// Return normalized `(top_left, bottom_right, has_selection)` bounds.
fn selected_range(st: const DataTable&) -> DataCellPos, DataCellPos, bool {
    if !st.has_sel {
        return DataCellPos {}, DataCellPos {}, false;
    }
    let a = st.anchor_cell;
    let b = st.active_cell;
    return DataCellPos { row: min(a.row, b.row), col: min(a.col, b.col) },
           DataCellPos { row: max(a.row, b.row), col: max(a.col, b.col) },
           true;
}

fn can_undo(st: const DataTable&) -> bool {
    undo_count(st.undo_owner, false) > 0
}

fn can_redo(st: const DataTable&) -> bool {
    undo_count(st.undo_owner, true) > 0
}

fn visible_row_indices(st: const DataTable&) -> i64[>..] {
    var order: i64[>..] = [];
    var ri: i64 = 0;
    while ri < st.rows.len {
        order.push(ri);
        ri += 1;
    }
    if !st.has_sort || st.sort_col < 0 || st.sort_col >= st.columns.len {
        return order;
    }
    let col = st.columns[st.sort_col];
    let desc = st.sort_dir == SortDirection.Desc;
    let numeric = col.col_type == DataColumnType.Number;

    // Stable insertion sort matching Rust slice::sort_by
    var i: i64 = 1;
    while i < order.len {
        let key_idx = order[i];
        let vb = st.rows[key_idx].cell(col.key);
        var j: i64 = i - 1;
        while j >= 0 {
            let a_idx = order[j];
            let va = st.rows[a_idx].cell(col.key);
            var cmp: i64 = 0;
            if numeric {
                let pa = parse_numeric(va);
                let pb = parse_numeric(vb);
                if pa.ok && pb.ok {
                    if pa.val < pb.val { cmp = -1; }
                    else if pa.val > pb.val { cmp = 1; }
                    else { cmp = 0; }
                } else {
                    cmp = cmp_ci(va, vb);
                }
            } else {
                cmp = cmp_ci(va, vb);
            }
            if desc { cmp = -cmp; }
            if cmp > 0 {
                order[j + 1] = order[j];
                j -= 1;
            } else {
                break;
            }
        }
        order[j + 1] = key_idx;
        i += 1;
    }
    order
}

// --- Core Mutations: Undo/Redo, Selection, Editing, TSV Copy/Paste, Sort, Rows ---

fn clamp_selection(st: DataTable&) {
    if st.rows.len == 0 || st.columns.len == 0 {
        st.has_sel = false;
        return;
    }
    if !st.has_sel { return; }
    let max_r = st.rows.len - 1;
    let max_c = st.columns.len - 1;
    st.anchor_cell.row = min(max_r, max(0, st.anchor_cell.row));
    st.anchor_cell.col = min(max_c, max(0, st.anchor_cell.col));
    st.active_cell.row = min(max_r, max(0, st.active_cell.row));
    st.active_cell.col = min(max_c, max(0, st.active_cell.col));
}

fn push_undo(st: DataTable&) {
    ensure_init(st);
    undo_push_snap(st.undo_owner, false, st.rows);
    undo_clear_redo(st.undo_owner);
}

fn undo(st: DataTable&) {
    if !st.editable { return; }
    ensure_init(st);
    if !can_undo(st) { return; }
    var prev_rows: DataRow[..64] = [];
    if !undo_pop_snap(st.undo_owner, false, prev_rows) { return; }
    undo_push_snap(st.undo_owner, true, st.rows);
    st.rows = prev_rows;
    st.editing_active = false;
    st.tag_picker_open = false;
    clamp_selection(st);
    emit_event(st, DataTableEvent.RowsChanged { row_count: st.rows.len });
}

fn redo(st: DataTable&) {
    if !st.editable { return; }
    ensure_init(st);
    if !can_redo(st) { return; }
    var next_rows: DataRow[..64] = [];
    if !undo_pop_snap(st.undo_owner, true, next_rows) { return; }
    undo_push_snap(st.undo_owner, false, st.rows);
    st.rows = next_rows;
    st.editing_active = false;
    st.tag_picker_open = false;
    clamp_selection(st);
    emit_event(st, DataTableEvent.RowsChanged { row_count: st.rows.len });
}

fn select_cell(st: DataTable&, pos: DataCellPos, extend: bool = false) {
    if st.rows.len == 0 || st.columns.len == 0 { return; }
    let clamped = DataCellPos {
        row: min(st.rows.len - 1, max(0, pos.row)),
        col: min(st.columns.len - 1, max(0, pos.col)),
    };
    let anchor = if extend && st.has_sel { st.anchor_cell } else { clamped };
    st.has_sel = true;
    st.anchor_cell = anchor;
    st.active_cell = clamped;
    emit_event(st, DataTableEvent.RangeChanged { anchor: anchor, active: clamped });
}

fn step_tab(st: DataTable&, backward: bool) {
    if st.rows.len == 0 || st.columns.len == 0 { return; }
    let cols = st.columns.len;
    let rows_n = st.rows.len;
    let cur = if st.has_sel { st.active_cell } else { DataCellPos { row: 0, col: 0 } };
    let flat = cur.row * cols + cur.col;
    let total = rows_n * cols;
    let next_flat = if backward {
        if flat == 0 { total - 1 } else { flat - 1 }
    } else {
        (flat + 1) % total
    };
    select_cell(st, DataCellPos { row: next_flat / cols, col: next_flat % cols }, false);
}

fn start_edit_cell_impl(
    st: DataTable&,
    ui: kui_ui::Ui&,
    vis: const i64[:],
    pos: DataCellPos,
    seed_text: const u8[:],
    has_seed: bool,
    prefer_picker: bool,
) {
    if !st.editable { return; }
    if pos.row < 0 || pos.row >= vis.len || pos.col < 0 || pos.col >= st.columns.len { return; }
    let col = st.columns[pos.col];
    if !col.editable { return; }
    let backing_row = vis[pos.row];
    let base = kui_ui::eid_hash(id_str(st));

    st.has_sel = true;
    st.anchor_cell = pos;
    st.active_cell = pos;

    if prefer_picker && !has_seed && col.col_type == DataColumnType.Tag && col.options.len > 0 {
        let cur = st.rows[backing_row].cell(col.key);
        var hi_idx: i64 = 0;
        var oi: i64 = 0;
        while oi < col.options.len {
            if bytes_eq(col.options[oi], cur) {
                hi_idx = oi;
                break;
            }
            oi += 1;
        }
        st.editing_active = false;
        st.tag_picker_open = true;
        st.tag_picker_cell = pos;
        st.tag_picker_hi = hi_idx;
        st.has_last_tag_picker = true;
        st.last_tag_picker_cell = pos;
        st.last_tag_picker_hi = hi_idx;
        ui.set_focus(card_eid(base), false);
        return;
    }

    st.tag_picker_open = false;
    st.editing_active = true;
    st.editing_cell = pos;
    st.cell_editor.id = cell_editor_eid(base);
    if has_seed {
        st.cell_editor.set_text(seed_text);
        st.cell_editor.select_all = false;
    } else {
        st.cell_editor.set_text(st.rows[backing_row].cell(col.key));
        st.cell_editor.select_all = true;
    }
    ui.set_focus(st.cell_editor.id, false);
}

fn commit_inline_edit(
    st: DataTable&,
    ui: kui_ui::Ui&,
    vis: const i64[:],
    mv: MoveAfterCommit,
) {
    if !st.editing_active { return; }
    let pos = st.editing_cell;
    st.editing_active = false;
    let base = kui_ui::eid_hash(id_str(st));

    if pos.row >= 0 && pos.row < vis.len && pos.col >= 0 && pos.col < st.columns.len {
        let col = st.columns[pos.col];
        if col.editable {
            let backing_row = vis[pos.row];
            let new_val = st.cell_editor.text_value();
            let old_val = st.rows[backing_row].cell(col.key);
            if !bytes_eq(old_val, new_val) {
                push_undo(st);
                let rid = st.rows[backing_row].id;
                st.rows[backing_row].set_cell(col.key, new_val);
                emit_event(st, DataTableEvent.CellEdited {
                    row_id: rid,
                    column_key: col.key,
                    value: buf256(new_val),
                });
                emit_event(st, DataTableEvent.RowsChanged { row_count: st.rows.len });
            }
        }
    }

    match mv {
        Stay => {},
        Down => {
            ui.set_focus(card_eid(base), true);
            if st.rows.len > 0 {
                let next_r = min(st.rows.len - 1, pos.row + 1);
                select_cell(st, DataCellPos { row: next_r, col: pos.col }, false);
            }
        },
        NextCol => {
            ui.set_focus(card_eid(base), true);
            step_tab(st, false);
        },
        PrevCol => {
            ui.set_focus(card_eid(base), true);
            step_tab(st, true);
        },
    }
}

fn cancel_inline_edit(st: DataTable&, ui: kui_ui::Ui&) {
    let base = kui_ui::eid_hash(id_str(st));
    st.editing_active = false;
    st.tag_picker_open = false;
    ui.set_focus(card_eid(base), true);
}

fn apply_tag_option(
    st: DataTable&,
    ui: kui_ui::Ui&,
    vis: const i64[:],
    pos: DataCellPos,
    opt: const u8[:],
) {
    let base = kui_ui::eid_hash(id_str(st));
    st.tag_picker_open = false;
    if st.editable && pos.row >= 0 && pos.row < vis.len && pos.col >= 0 && pos.col < st.columns.len {
        let col = st.columns[pos.col];
        if col.editable {
            let backing_row = vis[pos.row];
            if !bytes_eq(st.rows[backing_row].cell(col.key), opt) {
                push_undo(st);
                let rid = st.rows[backing_row].id;
                st.rows[backing_row].set_cell(col.key, opt);
                emit_event(st, DataTableEvent.CellEdited {
                    row_id: rid,
                    column_key: col.key,
                    value: buf256(opt),
                });
                emit_event(st, DataTableEvent.RowsChanged { row_count: st.rows.len });
            }
        }
    }
    ui.set_focus(card_eid(base), false);
}

fn copy_selection_tsv_core(st: DataTable&, zh: bool) -> u8[>..], bool {
    var out: u8[>..] = [];
    let p0, p1, has_r = selected_range(st);
    if !has_r { return out, false; }
    let vis = visible_row_indices(st);
    if vis.len == 0 || st.columns.len == 0 { return out, false; }

    let r0 = min(vis.len - 1, max(0, p0.row));
    let r1 = min(vis.len - 1, max(0, p1.row));
    let c0 = min(st.columns.len - 1, max(0, p0.col));
    let c1 = min(st.columns.len - 1, max(0, p1.col));

    var r = r0;
    while r <= r1 {
        if r > r0 { out.push('\n'); }
        let backing = vis[r];
        var c = c0;
        while c <= c1 {
            if c > c0 { out.push('\t'); }
            let val = st.rows[backing].cell(st.columns[c].key);
            out.append(val);
            c += 1;
        }
        r += 1;
    }

    let r_cnt = r1 - r0 + 1;
    let c_cnt = c1 - c0 + 1;
    st.internal_clipboard = buf4096(out);
    let total_cells = r_cnt * c_cnt;
    if total_cells == 1 {
        show_toast(st, if zh { "已复制单元格" } else { "Copied cell" });
    } else {
        show_toast(st, str(total_cells, " ", if zh { "个单元格已复制" } else { "cells copied" }));
    }
    emit_event(st, DataTableEvent.Copied { rows: r_cnt, cols: c_cnt });
    return out, true;
}

// Copy the currently selected cell or rectangular range as TSV (headless).
fn copy_selection_tsv(st: DataTable&) -> u8[>..], bool {
    copy_selection_tsv_core(st, kui::ui_language() == kui::UiLanguage.Chinese)
}

// Copy the currently selected cell or rectangular range as TSV and write to system clipboard.
fn copy_selection_tsv(st: DataTable&, ui: kui_ui::Ui&) -> u8[>..], bool {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let tsv, ok = copy_selection_tsv_core(st, zh);
    if ok {
        let _ = kui::clipboard_write(ui, tsv);
    }
    return tsv, ok;
}

// Clear all editable cells inside the active selection range.
fn clear_selected_cells(st: DataTable&) {
    if !st.editable { return; }
    let p0, p1, has_r = selected_range(st);
    if !has_r { return; }
    let vis = visible_row_indices(st);
    var changed = false;
    var r = p0.row;
    while r <= p1.row {
        if r >= 0 && r < vis.len {
            let backing = vis[r];
            var c = p0.col;
            while c <= p1.col {
                if c >= 0 && c < st.columns.len {
                    let col = st.columns[c];
                    if col.editable && st.rows[backing].cell(col.key).len > 0 {
                        if !changed {
                            push_undo(st);
                            changed = true;
                        }
                        st.rows[backing].set_cell(col.key, "");
                    }
                }
                c += 1;
            }
        }
        r += 1;
    }
    if changed {
        emit_event(st, DataTableEvent.RowsChanged { row_count: st.rows.len });
    }
}

fn paste_tsv_core(st: DataTable&, raw: const u8[:], zh: bool) {
    if !st.editable || st.columns.len == 0 || raw.len == 0 { return; }
    var end = raw.len;
    if end > 0 && raw[end - 1] == '\n' { end -= 1; }
    if end > 0 && raw[end - 1] == '\r' { end -= 1; }
    if end == 0 { return; }
    let trimmed = raw[0..end];

    let p0, _, has_r = selected_range(st);
    let start = if has_r { p0 } else { DataCellPos { row: 0, col: 0 } };

    push_undo(st);
    st.empty = false;
    var vis = visible_row_indices(st);
    var max_cols: i64 = 0;
    var line_count: i64 = 0;

    var pos: i64 = 0;
    while pos <= trimmed.len {
        var line_end = pos;
        while line_end < trimmed.len && trimmed[line_end] != '\n' {
            line_end += 1;
        }
        var clean_end = line_end;
        if clean_end > pos && trimmed[clean_end - 1] == '\r' {
            clean_end -= 1;
        }
        let line = trimmed[pos..clean_end];

        let target_vis_row = start.row + line_count;
        var backing_row: i64 = -1;
        if target_vis_row < vis.len {
            backing_row = vis[target_vis_row];
        } else if st.rows.len < MAX_ROWS {
            let rid = str("row-", st.next_row_seq);
            st.next_row_seq += 1;
            st.rows.push(data_row_new(rid));
            backing_row = st.rows.len - 1;
            vis.push(backing_row);
        }

        // Split line on '\t'
        var dc: i64 = 0;
        var fpos: i64 = 0;
        while fpos <= line.len {
            var fend = fpos;
            while fend < line.len && line[fend] != '\t' {
                fend += 1;
            }
            let val = line[fpos..fend];
            if backing_row >= 0 {
                let target_col = start.col + dc;
                if target_col < st.columns.len && st.columns[target_col].editable {
                    st.rows[backing_row].set_cell(st.columns[target_col].key, val);
                }
            }
            dc += 1;
            if fend == line.len { break; }
            fpos = fend + 1;
        }
        if dc > max_cols { max_cols = dc; }
        line_count += 1;

        if line_end == trimmed.len { break; }
        pos = line_end + 1;
    }

    if line_count == 0 { return; }
    let eff_cols = max(1, max_cols);
    let end_r = if st.rows.len > 0 { min(st.rows.len - 1, start.row + max(0, line_count - 1)) } else { 0 };
    let end_c = min(st.columns.len - 1, start.col + max(0, eff_cols - 1));
    st.has_sel = st.rows.len > 0;
    st.anchor_cell = start;
    st.active_cell = DataCellPos { row: end_r, col: end_c };

    let pasted_cells = line_count * eff_cols;
    show_toast(st, str(pasted_cells, " ", if zh { "个单元格已粘贴" } else { "cells pasted" }));
    emit_event(st, DataTableEvent.Pasted { rows: line_count, cols: eff_cols });
    emit_event(st, DataTableEvent.RowsChanged { row_count: st.rows.len });
}

// Paste tab-separated lines starting at the top-left of the current selection (headless).
fn paste_tsv(st: DataTable&, raw: const u8[:]) {
    paste_tsv_core(st, raw, kui::ui_language() == kui::UiLanguage.Chinese);
}

// Paste tab-separated lines starting at the top-left of the current selection (UI-localized).
fn paste_tsv(st: DataTable&, raw: const u8[:], ui: kui_ui::Ui&) {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    paste_tsv_core(st, raw, zh);
}

fn paste_from_clipboard(st: DataTable&, ui: kui_ui::Ui&) {
    if !st.editable { return; }
    let sys_clip = kui::clipboard_read(ui);
    var text: u8[>..] = [];
    if sys_clip.len > 0 {
        text.append(sys_clip);
    } else if st.internal_clipboard.len > 0 {
        text.append(st.internal_clipboard);
    }
    if text.len > 0 {
        paste_tsv(st, text, ui);
    }
}

fn toggle_header_check(st: DataTable&) {
    if st.rows.len == 0 { return; }
    let all_chk = checked_count(st) == st.rows.len;
    let next_val = !all_chk;
    var idx: i64 = 0;
    while idx < st.rows.len {
        st.rows[idx].checked = next_val;
        idx += 1;
    }
    emit_event(st, DataTableEvent.SelectionChanged { ids: checked_ids_bounded(st) });
}

fn toggle_row_check(st: DataTable&, row_id: const u8[:]) {
    var idx: i64 = 0;
    while idx < st.rows.len {
        if bytes_eq(st.rows[idx].id, row_id) {
            st.rows[idx].checked = !st.rows[idx].checked;
            emit_event(st, DataTableEvent.SelectionChanged { ids: checked_ids_bounded(st) });
            return;
        }
        idx += 1;
    }
}

fn clear_checked_rows(st: DataTable&) {
    var idx: i64 = 0;
    while idx < st.rows.len {
        st.rows[idx].checked = false;
        idx += 1;
    }
    emit_event(st, DataTableEvent.SelectionChanged { ids: [] });
}

fn toggle_sort(st: DataTable&, col_idx: i64) {
    if col_idx < 0 || col_idx >= st.columns.len { return; }
    st.editing_active = false;
    st.tag_picker_open = false;
    if st.has_sort && st.sort_col == col_idx {
        if st.sort_dir == SortDirection.Asc {
            st.sort_dir = SortDirection.Desc;
        } else {
            st.has_sort = false;
        }
    } else {
        st.has_sort = true;
        st.sort_col = col_idx;
        st.sort_dir = SortDirection.Asc;
    }
    if st.has_sort {
        emit_event(st, DataTableEvent.SortChanged {
            has_sort: true,
            column_key: st.columns[st.sort_col].key,
            direction: st.sort_dir,
        });
    } else {
        emit_event(st, DataTableEvent.SortChanged {
            has_sort: false,
            column_key: [],
            direction: SortDirection.Asc,
        });
    }
}

fn add_row_core(st: DataTable&) -> i64 {
    if !st.editable || st.rows.len >= MAX_ROWS { return -1; }
    push_undo(st);
    st.has_sort = false;
    st.empty = false;
    let rid = str("row-", st.next_row_seq);
    st.next_row_seq += 1;
    var row = data_row_new(rid);
    // Match Rust data_table.rs:1131-1137 — seed Tag columns with their first configured option (never hardcoded).
    var ci: i64 = 0;
    while ci < st.columns.len {
        let col = st.columns[ci];
        if col.col_type == DataColumnType.Tag && col.options.len > 0 {
            row.set_cell(col.key, col.options[0]);
        }
        ci += 1;
    }
    st.rows.push(row);
    let new_idx = st.rows.len - 1;
    emit_event(st, DataTableEvent.RowsChanged { row_count: st.rows.len });
    new_idx
}

fn add_row(st: DataTable&, ui: kui_ui::Ui&) {
    let new_idx = add_row_core(st);
    if new_idx < 0 { return; }
    if st.columns.len > 0 {
        let vis = visible_row_indices(st);
        start_edit_cell_impl(st, ui, vis, DataCellPos { row: new_idx, col: 0 }, "", false, false);
    }
}

fn delete_checked_rows(st: DataTable&) {
    if !st.editable || checked_count(st) == 0 { return; }
    push_undo(st);
    var keep: i64 = 0;
    var idx: i64 = 0;
    while idx < st.rows.len {
        if !st.rows[idx].checked {
            if keep != idx {
                st.rows[keep] = st.rows[idx];
            }
            keep += 1;
        }
        idx += 1;
    }
    st.rows.resize(keep);
    st.editing_active = false;
    st.tag_picker_open = false;
    clamp_selection(st);
    emit_event(st, DataTableEvent.SelectionChanged { ids: [] });
    emit_event(st, DataTableEvent.RowsChanged { row_count: st.rows.len });
}

fn summary_text(st: const DataTable&, ui: const kui_ui::Ui&) -> u8[>..] {
    let p0, p1, has_r = selected_range(st);
    if has_r {
        let count = (p1.row - p0.row + 1) * (p1.col - p0.col + 1);
        if count > 1 {
            let vis = visible_row_indices(st);
            var num_sum: f64 = 0.0;
            var num_cnt: i64 = 0;
            var r = p0.row;
            while r <= p1.row {
                if r >= 0 && r < vis.len {
                    let b = vis[r];
                    var c = p0.col;
                    while c <= p1.col {
                        if c >= 0 && c < st.columns.len {
                            let col = st.columns[c];
                            if col.col_type == DataColumnType.Number {
                                let parsed = parse_numeric(st.rows[b].cell(col.key));
                                if parsed.ok {
                                    num_sum += parsed.val;
                                    num_cnt += 1;
                                }
                            }
                        }
                        c += 1;
                    }
                }
                r += 1;
            }
            if num_cnt > 0 {
                let fmt_sum = format_sum_cell(num_sum);
                var out: u8[>..] = [];
                out.append(str(
                    count,
                    " ",
                    kui::tr(ui, "cells", "单元格"),
                    " · ",
                    kui::tr(ui, "Sum", "合计"),
                    " ",
                ));
                out.append(fmt_sum);
                return out;
            }
            var sel_out: u8[>..] = [];
            sel_out.append(str(count, " ", kui::tr(ui, "cells selected", "个单元格已选中")));
            return sel_out;
        }
    }
    var res: u8[>..] = [];
    if st.editable {
        res.append(kui::tr(ui, "Double-click a cell to edit", "双击单元格即可编辑"));
    } else {
        res.append(str(st.rows.len, " ", kui::tr(ui, "rows", "行")));
    }
    res
}

// --- Styling, Shadow & Tactile Motion Helpers ---

fn flex_basis_px(el: kui_ui::El, val: f32) -> kui_ui::El {
    el.ui.nodes[el.idx].style.flex_basis = kui_ui::SizeSpec.Px { val: val };
    el
}

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn tactile_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
) -> kui_ui::El {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let hov = kui::pro_snappy(ui, kui_ui::eid_child(eid, "hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, kui_ui::eid_child(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_spring_f32(ui, kui_ui::eid_child(eid, "sel"), if selected { 1.0 } else { 0.0 }, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .relative()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    let dip: f32 = if rm { 0.0 } else { 0.5 * down };
    btn.child(
        kui_ui::div(ui)
            .relative()
            .top(dip)
            .w_full()
            .flex_row()
            .items_center()
            .child(content)
    )
}

// --- Visual Sub-Builders (extracted with `while` + dynamic slices for libtcc -O2 safety) ---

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
            .child(kui_ui::svg_el(ui, FRAMER_INNER_SVG, 13.0, 24.0, fg)),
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
            .child(kui_ui::svg_el(ui, LOOM_LOGO_SVG, 13.5, 24.0, kui_ui::rgb(0x625df5))),
        App app_logo => {
            let _, has_bm = kui::infer_app_brand(app_logo.name);
            if kui::pro_app_artwork(app_logo.name).len > 0 || has_bm {
                return kui::pro_app_tile(ui, app_logo.name, 20.0);
            }
            kui_ui::div(ui)
                .size(20.0)
                .flex_none()
                .rounded(5.0)
                .bg(p.chip)
                .border_1()
                .border_color(tbdr)
        },
        None => kui_ui::div(ui)
            .size(20.0)
            .flex_none()
            .rounded(5.0)
            .bg(p.chip),
    }
}

fn col_icon_present(icon: DataColumnIcon) -> bool {
    match icon {
        None => false,
        _ => true,
    }
}

fn render_col_icon(ui: kui_ui::Ui&, icon: DataColumnIcon, color: kgpui::Hsla) -> kui_ui::El {
    match icon {
        None => kui_ui::div(ui),
        Text => kui_ui::svg_el(ui, COL_TEXT_SVG, 14.0, 16.0, color),
        Tag => kui_ui::svg_el(ui, COL_TAG_SVG, 14.0, 16.0, color),
        Link => kui_ui::svg_el(ui, COL_LINK_SVG, 14.0, 16.0, color),
        Calendar => kui_ui::svg_el(ui, COL_CALENDAR_SVG, 14.0, 16.0, color),
        Number => kui_ui::svg_el(ui, COL_NUMBER_SVG, 14.0, 16.0, color),
        Pro ic => kui::pro_icon(ui, ic.icon, 14.0, color),
    }
}

fn render_checkbox(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    checked: bool,
    indeterminate: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let active_col = if p.dark { kui_ui::rgb(0x3b9eff) } else { kui_ui::rgb(0x0060e2) };
    let box_eid = kui_ui::eid_child(eid, "box");
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let prs = ui.control_pressed(eid);
    var inner = kui_ui::div(ui)
        .relative()
        .size(14.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_check_draw(ui, box_eid, checked, 14.0, true, active_col));

    if indeterminate {
        inner = inner.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .rounded(4.0)
                .bg(active_col)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, MINUS_TINY_SVG, 11.0, 16.0, kgpui::white()))
        );
    }

    let chk_el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.CheckBox)
        .aria_label(aria)
        .checked(checked)
        .tab_index(0)
        .relative()
        .top(if prs && !rm { 0.75 } else { 0.0 })
        .size(28.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(inner);
    ui.nodes[chk_el.idx].style.stop_propagation = true;
    chk_el
}

fn build_loading_skeleton(
    ui: kui_ui::Ui&,
    base: u64,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    row_line: kgpui::Hsla,
    phase: f32,
) -> kui_ui::El {
    var skel = kui_ui::div(ui)
        .id_u64(loading_eid(base))
        .w_full()
        .max_w(720.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(52.0)
                .px_pad(16.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui::pro_skeleton_bar_shimmer(ui, 136.0, 16.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 56.0, 22.0, 6.0, phase))
        );

    var r: i64 = 0;
    while r < 5 {
        let name_w = 120.0 + ((r % 3) as f32) * 22.0;
        skel = skel.child(
            kui_ui::div(ui)
                .w_full()
                .h(40.0)
                .px_pad(16.0)
                .border_t_1()
                .border_color(row_line)
                .flex_row()
                .items_center()
                .gap(18.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 14.0, 14.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, name_w, 13.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 78.0, 20.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 13.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 84.0, 13.0, 4.0, phase))
        );
        r += 1;
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(skel)
}

fn build_header_bar(
    ui: kui_ui::Ui&,
    base: u64,
    title: const u8[:],
    can_undo_btn: bool,
    can_redo_btn: bool,
    wash: kgpui::Hsla,
    icon_color: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let undo_btn = if can_undo_btn {
        tactile_btn(
            ui,
            undo_eid(base),
            kui::tr(ui, "Undo (Cmd+Z)", "撤销 (Cmd+Z)"),
            6.0,
            kgpui::transparent_black(),
            wash,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            kui_ui::div(ui)
                .size(28.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, UNDO_SVG, 16.0, 16.0, icon_color)),
            p,
        ).flex_none()
    } else {
        kui_ui::div(ui)
            .id_u64(undo_eid(base))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Undo (Cmd+Z)", "撤销 (Cmd+Z)"))
            .tab_index(-1)
            .disabled(true)
            .size(28.0)
            .flex_none()
            .rounded(6.0)
            .flex_row()
            .items_center()
            .justify_center()
            .opacity(0.38)
            .child(kui_ui::svg_el(ui, UNDO_SVG, 16.0, 16.0, icon_color))
    };

    let redo_btn = if can_redo_btn {
        tactile_btn(
            ui,
            redo_eid(base),
            kui::tr(ui, "Redo (Cmd+Shift+Z)", "重做 (Cmd+Shift+Z)"),
            6.0,
            kgpui::transparent_black(),
            wash,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            kui_ui::div(ui)
                .size(28.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, REDO_SVG, 16.0, 16.0, icon_color)),
            p,
        ).flex_none()
    } else {
        kui_ui::div(ui)
            .id_u64(redo_eid(base))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Redo (Cmd+Shift+Z)", "重做 (Cmd+Shift+Z)"))
            .tab_index(-1)
            .disabled(true)
            .size(28.0)
            .flex_none()
            .rounded(6.0)
            .flex_row()
            .items_center()
            .justify_center()
            .opacity(0.38)
            .child(kui_ui::svg_el(ui, REDO_SVG, 16.0, 16.0, icon_color))
    };

    kui_ui::div(ui)
        .w_full()
        .min_h(52.0)
        .pl(16.0)
        .pr(12.0)
        .py_pad(12.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::svg_el(ui, TITLE_BADGE_SVG, 18.0, 20.0, kui_ui::rgb(0x0060e2)))
                .child(
                    kui_ui::text_el(ui, title)
                        .text_size(15.0)
                        .line_height(24.0)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate()
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(undo_btn)
                .child(redo_btn)
        )
}

fn build_thead_row(
    ui: kui_ui::Ui&,
    base: u64,
    cols: const DataColumn[:],
    has_sel: bool,
    active_col: i64,
    has_sort: bool,
    sort_col: i64,
    sort_dir: SortDirection,
    all_checked: bool,
    some_checked: bool,
    wash: kgpui::Hsla,
    accent: kgpui::Hsla,
    icon_color: kgpui::Hsla,
    row_line: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var thead = kui_ui::div(ui)
        .w_full()
        .min_w(600.0)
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
                .child(render_checkbox(
                    ui,
                    chk_all_eid(base),
                    kui::tr(ui, "Select all rows", "全选所有行"),
                    all_checked,
                    some_checked,
                    p,
                ))
        );

    var ci: i64 = 0;
    while ci < cols.len {
        let col = cols[ci];
        let is_sorted = has_sort && sort_col == ci;
        let col_active = has_sel && active_col == ci;
        let label_fg = if col_active || is_sorted { p.ink } else { p.text };

        var btn_content = kui_ui::div(ui)
            .w_full()
            .h(28.0)
            .px_pad(6.0)
            .flex_row()
            .items_center()
            .gap(6.0);

        if col_icon_present(col.icon) {
            btn_content = btn_content.child(render_col_icon(ui, col.icon, icon_color));
        }

        btn_content = btn_content.child(
            kui_ui::text_el(ui, col.label)
                .flex_1()
                .min_w_0()
                .text_size(12.0)
                .line_height(16.0)
                .font_medium()
                .text_color(label_fg)
                .truncate()
        );

        if is_sorted {
            let ssvg = if sort_dir == SortDirection.Asc { SORT_UP_SVG } else { SORT_DOWN_SVG };
            btn_content = btn_content.child(
                kui_ui::svg_el(ui, ssvg, 12.0, 16.0, accent)
            );
        }

        let sort_btn = tactile_btn(
            ui,
            th_eid(base, ci),
            str(kui::tr(ui, "Sort by", "排序按"), " ", col.label),
            6.0,
            if is_sorted { wash.opacity(0.6) } else { kgpui::transparent_black() },
            wash,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            is_sorted,
            btn_content,
            p,
        ).w_full();

        var th_cell = kui_ui::div(ui)
            .h_full()
            .px_pad(6.0)
            .min_w(96.0)
            .flex_1()
            .flex_row()
            .items_center()
            .child(sort_btn);
        if col.has_width {
            th_cell = flex_basis_px(th_cell, col.width);
        }
        thead = thead.child(th_cell);
        ci += 1;
    }
    thead
}

fn build_row_cells(
    ui: kui_ui::Ui&,
    base: u64,
    vr: i64,
    row: const DataRow&,
    cols: const DataColumn[:],
    tones: const DataTagToneEntry[:],
    has_sel: bool,
    r_min: i64,
    r_max: i64,
    c_min: i64,
    c_max: i64,
    multi_range: bool,
    active_cell: DataCellPos,
    editing_active: bool,
    editing_cell: DataCellPos,
    cell_editor: const kui::Editor&,
    focus_within: bool,
    is_row_checked: bool,
    card_bg: kgpui::Hsla,
    sel_fill: kgpui::Hsla,
    accent: kgpui::Hsla,
    underline_c: kgpui::Hsla,
    dark: bool,
    p: kui::ProPalette,
    tr_in: kui_ui::El,
) -> kui_ui::El {
    var tr_el = tr_in;
    var ci: i64 = 0;
    while ci < cols.len {
        let col = cols[ci];
        let is_active = has_sel && active_cell.row == vr && active_cell.col == ci;
        let in_range = has_sel && vr >= r_min && vr <= r_max && ci >= c_min && ci <= c_max;
        let is_editing = editing_active && editing_cell.row == vr && editing_cell.col == ci;
        let raw_val = row.cell(col.key);

        let top_edge = multi_range && in_range && vr == r_min;
        let bot_edge = multi_range && in_range && vr == r_max;
        let left_edge = multi_range && in_range && ci == c_min;
        let right_edge = multi_range && in_range && ci == c_max;

        var td = kui_ui::div(ui)
            .id_u64(td_eid(base, vr, ci))
            .h_full()
            .min_w(96.0)
            .flex_1()
            .px_pad(12.0)
            .relative()
            .flex_row()
            .items_center()
            .overflow_hidden()
            .cursor(kgpui::CursorStyle.Crosshair);

        if col.has_width {
            td = flex_basis_px(td, col.width);
        }
        if in_range && multi_range && !is_row_checked {
            td = td.bg(sel_fill);
        }
        if is_editing {
            td = td.bg(card_bg);
        }

        if is_editing {
            let ed_sel = accent.opacity(if dark { 0.28 } else { 0.20 });
            let ed_line = kui::input_line(
                ui,
                cell_editor,
                kui::tr(ui, "Edit cell", "编辑单元格"),
                13.0,
                22.0,
                p.ink,
                p.faint,
                ed_sel,
            );
            td = td.child(
                kui_ui::div(ui)
                    .w_full()
                    .h(22.0)
                    .flex_row()
                    .items_center()
                    .child(ed_line)
            );
        } else {
            match col.col_type {
                Title => {
                    let is_empty = is_trimmed_empty(raw_val);
                    var name_txt = kui_ui::text_el(
                        ui,
                        if is_empty { kui::tr(ui, "Untitled", "未命名") } else { raw_val },
                    )
                        .flex_1()
                        .min_w_0()
                        .text_size(13.0)
                        .text_color(if is_empty { p.faint } else { p.ink })
                        .truncate();
                    if !is_empty { name_txt = name_txt.font_medium(); }
                    td = td.child(
                        kui_ui::div(ui)
                            .w_full()
                            .min_w_0()
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(render_row_logo(ui, row.logo, p))
                            .child(name_txt)
                    );
                },
                Tag => {
                    if is_trimmed_empty(raw_val) {
                        td = td.child(
                            kui_ui::text_el(ui, "—")
                                .text_size(12.5)
                                .text_color(p.faint)
                        );
                    } else {
                        let tone = lookup_tag_tone(tones, raw_val);
                        let tbg, tfg = tag_tone_colors(tone, dark);
                        td = td.child(
                            kui_ui::div(ui)
                                .h(20.0)
                                .px_pad(6.0)
                                .flex_none()
                                .rounded(5.0)
                                .bg(tbg)
                                .flex_row()
                                .items_center()
                                .overflow_hidden()
                                .child(
                                    kui_ui::text_el(ui, raw_val)
                                        .text_size(12.0)
                                        .line_height(20.0)
                                        .font_medium()
                                        .text_color(tfg)
                                        .truncate()
                                )
                        );
                    }
                },
                Link => {
                    td = td.child(
                        kui_ui::div(ui)
                            .min_w_0()
                            .border_b_1()
                            .border_color(underline_c)
                            .overflow_hidden()
                            .child(
                                kui_ui::text_el(ui, raw_val)
                                    .text_size(13.0)
                                    .line_height(18.0)
                                    .text_color(p.text)
                                    .truncate()
                            )
                    );
                },
                Number => {
                    let formatted = format_number_cell(raw_val);
                    td = td.child(
                        kui_ui::text_el(ui, formatted)
                            .w_full()
                            .min_w_0()
                            .text_size(13.0)
                            .text_color(p.text)
                            .truncate()
                    );
                },
                Text => {
                    td = td.child(
                        kui_ui::text_el(ui, raw_val)
                            .w_full()
                            .min_w_0()
                            .text_size(13.0)
                            .text_color(p.text)
                            .truncate()
                    );
                },
            }
        }

        // Multi-cell range 1.5px outer accent perimeter frame (absolute, zero layout shift)
        if multi_range && in_range {
            let frame_c = accent.opacity(if focus_within { 0.85 } else { 0.45 });
            if top_edge {
                td = td.child(
                    kui_ui::div(ui).absolute().top(0.0).left(0.0).right(0.0).h(1.5).bg(frame_c)
                );
            }
            if bot_edge {
                td = td.child(
                    kui_ui::div(ui).absolute().bottom(0.0).left(0.0).right(0.0).h(1.5).bg(frame_c)
                );
            }
            if left_edge {
                td = td.child(
                    kui_ui::div(ui).absolute().top(0.0).bottom(0.0).left(0.0).w(1.5).bg(frame_c)
                );
            }
            if right_edge {
                td = td.child(
                    kui_ui::div(ui).absolute().top(0.0).bottom(0.0).right(0.0).w(1.5).bg(frame_c)
                );
            }
        }

        // Active cell inset rounded(4) ring (1.5px focused / 1.0px blurred, zero layout shift)
        if is_active {
            let ring_c = if focus_within || is_editing { accent } else { accent.opacity(0.45) };
            let ring_w: f32 = if focus_within || is_editing { 1.5 } else { 1.0 };
            td = td.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(1.0)
                    .right(1.0)
                    .bottom(1.0)
                    .left(1.0)
                    .rounded(4.0)
                    .border(ring_w)
                    .border_color(ring_c)
            );
        }

        tr_el = tr_el.child(td);
        ci += 1;
    }
    tr_el
}

fn build_tbody(
    ui: kui_ui::Ui&,
    base: u64,
    all_rows: const DataRow[:],
    vis: const i64[:],
    cols: const DataColumn[:],
    tones: const DataTagToneEntry[:],
    has_sel: bool,
    r_min: i64,
    r_max: i64,
    c_min: i64,
    c_max: i64,
    multi_range: bool,
    active_cell: DataCellPos,
    editing_active: bool,
    editing_cell: DataCellPos,
    cell_editor: const kui::Editor&,
    focus_within: bool,
    card_bg: kgpui::Hsla,
    row_line: kgpui::Hsla,
    row_hover: kgpui::Hsla,
    sel_fill: kgpui::Hsla,
    accent: kgpui::Hsla,
    underline_c: kgpui::Hsla,
    dark: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var tbody = kui_ui::div(ui)
        .w_full()
        .min_w(600.0)
        .flex_col();

    var vr: i64 = 0;
    while vr < vis.len {
        let br = vis[vr];
        let row = all_rows[br];
        let is_chk = row.checked;
        let chk_amt = kui::pro_spring_f32(
            ui,
            tr_chk_sp_eid(base, row.id),
            if is_chk { 1.0 } else { 0.0 },
            0.18,
        );
        let row_bg = if chk_amt > 0.01 {
            sel_fill.opacity(chk_amt)
        } else {
            kgpui::transparent_black()
        };

        var tr_el = kui_ui::div(ui)
            .id_u64(tr_eid(base, row.id))
            .w_full()
            .h(40.0)
            .border_t_1()
            .border_color(row_line)
            .bg(row_bg)
            .flex_row()
            .items_center();

        if !is_chk {
            tr_el = tr_el.hover_bg(row_hover);
        }

        tr_el = tr_el.child(
            kui_ui::div(ui)
                .w(40.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_checkbox(
                    ui,
                    chk_row_eid(base, row.id),
                    str(kui::tr(ui, "Select row", "选择行"), " ", vr + 1),
                    is_chk,
                    false,
                    p,
                ))
        );

        tr_el = build_row_cells(
            ui,
            base,
            vr,
            row,
            cols,
            tones,
            has_sel,
            r_min,
            r_max,
            c_min,
            c_max,
            multi_range,
            active_cell,
            editing_active,
            editing_cell,
            cell_editor,
            focus_within,
            is_chk,
            card_bg,
            sel_fill,
            accent,
            underline_c,
            dark,
            p,
            tr_el,
        );

        tbody = tbody.child(tr_el);
        vr += 1;
    }
    tbody
}

fn build_tag_picker_overlay(
    ui: kui_ui::Ui&,
    base: u64,
    cols: const DataColumn[:],
    all_rows: const DataRow[:],
    vis: const i64[:],
    tones: const DataTagToneEntry[:],
    pos: DataCellPos,
    hi_idx: i64,
    pop_amt: f32,
    interactive: bool,
    card_w: f32,
    card_bg: kgpui::Hsla,
    accent: kgpui::Hsla,
    dark: bool,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    if pos.col < 0 || pos.col >= cols.len || pos.row < 0 || pos.row >= vis.len {
        return kui_ui::div(ui), false;
    }
    let col = cols[pos.col];
    if col.options.len == 0 {
        return kui_ui::div(ui), false;
    }
    let backing_r = vis[pos.row];
    let current_val = all_rows[backing_r].cell(col.key);

    let max_body_y: f32 = max(40.0, vis.len * 40.0 - 16.0);
    let pop_top: f32 = 52.0 + 36.0 + min((pos.row + 1) * 40.0, max_body_y);
    var pop_left: f32 = 40.0;
    var ci: i64 = 0;
    while ci < pos.col {
        pop_left += if cols[ci].has_width { cols[ci].width } else { 140.0 };
        ci += 1;
    }
    let max_left = if card_w > 180.0 { min(520.0, card_w - 172.0) } else { 520.0 };
    pop_left = max(8.0, min(pop_left, max_left));
    let dy = 5.0 * (1.0 - pop_amt);

    var menu = kui_ui::div(ui)
        .overlay()
        .absolute()
        .z_index(24)
        .top(pop_top + dy)
        .left(pop_left)
        .opacity(pop_amt)
        .min_w(164.0)
        .p(4.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(2.0);
    if interactive {
        menu = menu.id_u64(tag_picker_eid(base));
        ui.nodes[menu.idx].style.stop_propagation = true;
    }

    var oi: i64 = 0;
    while oi < col.options.len {
        let opt = col.options[oi];
        let selected = bytes_eq(opt, current_val);
        let highlighted = oi == hi_idx;
        let tone = lookup_tag_tone(tones, opt);
        let tbg, tfg = tag_tone_colors(tone, dark);

        var opt_row = kui_ui::div(ui)
            .role(kgpui::Role.MenuItem)
            .aria_label(opt)
            .h(32.0)
            .px_pad(6.0)
            .rounded(6.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(12.0)
            .bg(if highlighted { p.chip } else { kgpui::transparent_black() })
            .hover_bg(p.chip)
            .cursor_pointer()
            .child(
                kui_ui::div(ui)
                    .h(20.0)
                    .px_pad(6.0)
                    .flex_none()
                    .rounded(5.0)
                    .bg(tbg)
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, opt)
                            .text_size(12.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(tfg)
                            .whitespace_nowrap()
                    )
            )
            .child(kui::pro_check_draw(ui, tag_chk_eid(base, oi), selected, 13.0, false, accent));

        if interactive {
            opt_row = opt_row.id_u64(tag_opt_eid(base, oi)).tab_index(0);
        }

        menu = menu.child(opt_row);
        oi += 1;
    }

    return menu, true;
}

fn build_bulk_overlay(
    ui: kui_ui::Ui&,
    base: u64,
    display_cnt: i64,
    editable: bool,
    bulk_amt: f32,
    interactive: bool,
    card_bg: kgpui::Hsla,
    row_line: kgpui::Hsla,
    wash: kgpui::Hsla,
    accent: kgpui::Hsla,
    dark: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let danger_fg = if dark { kui_ui::rgb(0xff6b5f) } else { kui_ui::rgb(0xf04438) };
    let danger_wash = danger_fg.with_alpha(if dark { 0.14 } else { 0.08 });

    let clear_inner = kui_ui::div(ui)
        .h(26.0)
        .px_pad(9.0)
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Clear", "取消选择"))
                .text_size(12.5)
                .font_medium()
                .text_color(p.text)
                .whitespace_nowrap()
        );
    let clear_btn = if interactive {
        tactile_btn(
            ui,
            bulk_clear_eid(base),
            kui::tr(ui, "Clear selection", "清除勾选"),
            6.0,
            kgpui::transparent_black(),
            wash,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            clear_inner,
            p,
        ).flex_none()
    } else {
        clear_inner.flex_none().rounded(6.0)
    };

    let sel_lbl = str(display_cnt, " ", kui::tr(ui, "selected", "项已选"));

    var pill = kui_ui::div(ui)
        .h(36.0)
        .pl(12.0)
        .pr(6.0)
        .rounded(9.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(accent))
        .child(
            kui_ui::div(ui)
                .mr(4.0)
                .flex_none()
                .child(kui::pro_swap_label(ui, bulk_cnt_lbl_eid(base), sel_lbl, 12.5, p.ink, true))
        )
        .child(kui_ui::div(ui).w(1.0).h(14.0).flex_none().bg(row_line))
        .child(clear_btn);
    if interactive {
        pill = pill.id_u64(bulk_pill_eid(base));
        ui.nodes[pill.idx].style.stop_propagation = true;
    }

    if editable {
        let del_inner = kui_ui::div(ui)
            .h(26.0)
            .px_pad(9.0)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Delete", "删除"))
                    .text_size(12.5)
                    .font_medium()
                    .text_color(danger_fg)
                    .whitespace_nowrap()
            );
        let del_btn = if interactive {
            tactile_btn(
                ui,
                bulk_delete_eid(base),
                kui::tr(ui, "Delete selected rows", "删除已选行"),
                6.0,
                danger_wash.opacity(0.55),
                danger_wash,
                danger_fg.with_alpha(0.24),
                danger_fg.with_alpha(0.42),
                false,
                del_inner,
                p,
            ).flex_none()
        } else {
            del_inner.flex_none().rounded(6.0).bg(danger_wash.opacity(0.55)).border_1().border_color(danger_fg.with_alpha(0.24))
        };
        pill = pill.child(del_btn);
    }

    // Floating centered overlay at bottom=52px with 5px vertical settle (ZERO layout jump)
    let dy = 5.0 * (1.0 - bulk_amt);
    kui_ui::div(ui)
        .overlay()
        .absolute()
        .z_index(22)
        .bottom(52.0 - dy)
        .left(0.0)
        .right(0.0)
        .opacity(bulk_amt)
        .flex_row()
        .justify_center()
        .child(pill)
}

// --- Hit-Testing & Focus Classification Helpers ---

fn pt_in_eid(ui: kui_ui::Ui&, eid: u64, pt: kgpui::Point) -> bool {
    if eid == 0 { return false; }
    let b = ui.bounds_of(eid);
    if b.size.width <= 0.0 || b.size.height <= 0.0 { return false; }
    kui_ui::contains(b, pt)
}

fn hit_any_checkbox(ui: kui_ui::Ui&, base: u64, all_rows: const DataRow[:], vis: const i64[:], pt: kgpui::Point) -> bool {
    if pt_in_eid(ui, chk_all_eid(base), pt) { return true; }
    var vr: i64 = 0;
    while vr < vis.len {
        let br = vis[vr];
        if pt_in_eid(ui, chk_row_eid(base, all_rows[br].id), pt) { return true; }
        vr += 1;
    }
    false
}

fn hit_cell_at(
    ui: kui_ui::Ui&,
    base: u64,
    vis_n: i64,
    col_n: i64,
    pt: kgpui::Point,
) -> DataCellPos, bool {
    let hs = ui.bounds_of(hscroll_eid(base));
    if hs.size.width > 0.0 && hs.size.height > 0.0 && !kui_ui::contains(hs, pt) {
        return DataCellPos {}, false;
    }
    var vr: i64 = 0;
    while vr < vis_n {
        var ci: i64 = 0;
        while ci < col_n {
            if pt_in_eid(ui, td_eid(base, vr, ci), pt) {
                return DataCellPos { row: vr, col: ci }, true;
            }
            ci += 1;
        }
        vr += 1;
    }
    return DataCellPos {}, false;
}

fn find_cell_by_eid(base: u64, vis_n: i64, col_n: i64, target_eid: u64) -> DataCellPos, bool {
    if target_eid == 0 { return DataCellPos {}, false; }
    var vr: i64 = 0;
    while vr < vis_n {
        var ci: i64 = 0;
        while ci < col_n {
            if td_eid(base, vr, ci) == target_eid {
                return DataCellPos { row: vr, col: ci }, true;
            }
            ci += 1;
        }
        vr += 1;
    }
    return DataCellPos {}, false;
}

fn is_control_eid_focused(
    ui: const kui_ui::Ui&,
    base: u64,
    all_rows: const DataRow[:],
    col_n: i64,
) -> bool {
    let f = ui.focused_eid;
    if f == 0 { return false; }
    if f == undo_eid(base) || f == redo_eid(base) || f == chk_all_eid(base)
        || f == add_row_eid(base) || f == empty_add_eid(base)
        || f == bulk_clear_eid(base) || f == bulk_delete_eid(base)
    {
        return true;
    }
    var ci: i64 = 0;
    while ci < col_n {
        if f == th_eid(base, ci) { return true; }
        ci += 1;
    }
    var ri: i64 = 0;
    while ri < all_rows.len {
        if f == chk_row_eid(base, all_rows[ri].id) { return true; }
        ri += 1;
    }
    var oi: i64 = 0;
    while oi < MAX_OPTIONS {
        if f == tag_opt_eid(base, oi) { return true; }
        oi += 1;
    }
    false
}

fn is_table_focus_within(
    st: const DataTable&,
    ui: const kui_ui::Ui&,
    base: u64,
    vis_n: i64,
) -> bool {
    let f = ui.focused_eid;
    if f == 0 { return false; }
    if f == card_eid(base) || f == st.cell_editor.id || f == tag_picker_eid(base) || f == bulk_pill_eid(base) {
        return true;
    }
    if is_control_eid_focused(ui, base, st.rows, st.columns.len) {
        return true;
    }
    let _, is_td = find_cell_by_eid(base, vis_n, st.columns.len, f);
    is_td
}

// --- Main Render Function ---

fn render(st: DataTable&, ui: kui_ui::Ui&) -> kui_ui::El {
    ensure_init(st);
    let p = kui::pro_palette();
    let dark = p.dark;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(id_str(st));
    st.cell_editor.id = cell_editor_eid(base);

    let card_bg = if dark { kui_ui::rgb(0x1c1c1e) } else { kgpui::white() };
    let card_border = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
    let row_line = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let row_hover = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.016) };
    let wash = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.05) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.03) };
    let sel_fill = if dark { kgpui::hsla(218.0 / 360.0, 1.0, 0.65, 0.14) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.055) };
    let accent = if dark { kui_ui::rgb(0x4fb0fe) } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.82) };
    let icon_color = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.50) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.45) };
    let underline_c = if dark { kgpui::hsla(0.0, 0.0, 1.0, 0.22) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) };

    // 1. Loading skeleton state (synchronized shimmer, respects reduced motion)
    if st.loading {
        if !st.skeleton_init {
            st.skeleton_init = true;
            st.skeleton_clock.restart(rm);
        }
        let phase: f32 = if rm {
            0.25
        } else {
            ui.request_animation_frame();
            let raw_t = st.skeleton_clock.age(false) / 1.4;
            raw_t - floor(raw_t)
        };
        return build_loading_skeleton(ui, base, card_bg, card_border, row_line, phase);
    }

    // 2. Pre-render Header Undo/Redo clicks (active even in empty state so deleted rows can be undone)
    var consumed_pointer = false;
    var consumed_keyboard = false;
    if st.editable && can_undo(st) && ui.was_clicked(undo_eid(base)) {
        undo(st);
        consumed_pointer = true;
    } else if st.editable && can_redo(st) && ui.was_clicked(redo_eid(base)) {
        redo(st);
        consumed_pointer = true;
    }

    // 3. Empty state pre-render Add Row click (strictly guarded by `st.editable`)
    if st.empty || st.rows.len == 0 {
        if st.editable && ui.was_clicked(empty_add_eid(base)) {
            st.empty = false;
            add_row(st, ui);
            consumed_pointer = true;
            consumed_keyboard = true;
        } else if st.editable && (ui.is_focused(card_eid(base)) || ui.focused_eid == 0) {
            // Allow Cmd/Ctrl+V paste directly into an empty editable table
            var ei: i64 = 0;
            while ei < ui.events.len {
                let ev = ui.events[ei];
                if ev.kind == kui_ui::UiEventKind.KeyDown && (ev.meta || ev.ctrl) {
                    let kn = ui.event_key_name(ev);
                    if kn == "v" || kn == "V" {
                        paste_from_clipboard(st, ui);
                        consumed_keyboard = true;
                        break;
                    } else if kn == "z" || kn == "Z" {
                        if ev.shift { redo(st); } else { undo(st); }
                        consumed_keyboard = true;
                        break;
                    }
                }
                ei += 1;
            }
        }
    }

    // 4. Non-empty pre-render interaction pass (inline editor, overlays, buttons, pointer drag, keyboard)
    if !st.empty && st.rows.len > 0 {
        var vis = visible_row_indices(st);
        let was_editing = st.editing_active;
        let was_tag_picker = st.tag_picker_open;
        let was_editor_focused = st.editor_was_focused;
        let was_grid_focused = st.grid_was_focused;

        // 4a. Inline cell editor input, Tab commit+step, Return commit+down, Escape cancel, Blur commit
        if was_editing {
            var has_tab = false;
            var tab_shift = false;
            var ei: i64 = 0;
            while ei < ui.events.len {
                let ev = ui.events[ei];
                if ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev) == "Tab" {
                    has_tab = true;
                    tab_shift = ev.shift;
                    break;
                }
                ei += 1;
            }
            if has_tab && (was_editor_focused || ui.is_focused(st.cell_editor.id)) {
                commit_inline_edit(
                    st,
                    ui,
                    vis,
                    if tab_shift { MoveAfterCommit.PrevCol } else { MoveAfterCommit.NextCol },
                );
                consumed_keyboard = true;
            } else if ui.is_focused(st.cell_editor.id) {
                let ed_ev = kui::edit_input(st.cell_editor, ui);
                if ed_ev == kui::EditEvent.Submitted {
                    commit_inline_edit(st, ui, vis, MoveAfterCommit.Down);
                    consumed_keyboard = true;
                } else if ed_ev == kui::EditEvent.Cancelled {
                    cancel_inline_edit(st, ui);
                    consumed_keyboard = true;
                } else {
                    consumed_keyboard = true;
                }
            } else {
                // Focus moved away (click outside cell / blur): commit edit cleanly
                commit_inline_edit(st, ui, vis, MoveAfterCommit.Stay);
            }
            vis = visible_row_indices(st);
        }

        // 4b. Floating Tag Picker option click
        if !consumed_pointer && was_tag_picker && st.tag_picker_cell.col >= 0 && st.tag_picker_cell.col < st.columns.len {
            let pcol = st.columns[st.tag_picker_cell.col];
            var oi: i64 = 0;
            while oi < pcol.options.len {
                if ui.was_clicked(tag_opt_eid(base, oi)) {
                    apply_tag_option(st, ui, vis, st.tag_picker_cell, pcol.options[oi]);
                    consumed_pointer = true;
                    break;
                }
                oi += 1;
            }
        }

        // 4c. Floating Bulk bar buttons (Delete guarded by `st.editable`)
        if !consumed_pointer && checked_count(st) > 0 {
            if ui.was_clicked(bulk_clear_eid(base)) {
                clear_checked_rows(st);
                consumed_pointer = true;
            } else if st.editable && ui.was_clicked(bulk_delete_eid(base)) {
                delete_checked_rows(st);
                consumed_pointer = true;
            }
        }

        // 4d. Header & Row checkbox clicks
        if !consumed_pointer && ui.was_clicked(chk_all_eid(base)) {
            toggle_header_check(st);
            consumed_pointer = true;
        }
        if !consumed_pointer {
            var vr: i64 = 0;
            while vr < vis.len {
                let br = vis[vr];
                if br < st.rows.len && ui.was_clicked(chk_row_eid(base, st.rows[br].id)) {
                    toggle_row_check(st, st.rows[br].id);
                    consumed_pointer = true;
                    break;
                }
                vr += 1;
            }
        }

        // 4e. Column header sort clicks
        if !consumed_pointer {
            var ci: i64 = 0;
            while ci < st.columns.len {
                if ui.was_clicked(th_eid(base, ci)) {
                    toggle_sort(st, ci);
                    consumed_pointer = true;
                    break;
                }
                ci += 1;
            }
        }

        // 4f. Footer Add row click (strictly guarded by `st.editable`)
        if !consumed_pointer && st.editable && ui.was_clicked(add_row_eid(base)) {
            add_row(st, ui);
            consumed_pointer = true;
            consumed_keyboard = true;
        }

        vis = visible_row_indices(st);

        // 4g. Pointer selection, Shift+Click range extend, drag selection, double-click edit, outside-click dismiss
        if !consumed_pointer && vis.len > 0 && st.columns.len > 0 {
            var started_edit_on_down = false;
            var ei: i64 = 0;
            while ei < ui.events.len {
                let ev = ui.events[ei];
                if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
                    let pt = kgpui::Point { x: ev.x, y: ev.y };
                    let in_tp = st.tag_picker_open && pt_in_eid(ui, tag_picker_eid(base), pt);
                    let in_bulk = checked_count(st) > 0 && pt_in_eid(ui, bulk_pill_eid(base), pt);
                    let in_ed = st.editing_active && pt_in_eid(ui, st.cell_editor.id, pt);
                    let in_chk = hit_any_checkbox(ui, base, st.rows, vis, pt);
                    if !in_tp && !in_bulk && !in_ed && !in_chk {
                        let hit_pos, did_hit = hit_cell_at(ui, base, vis.len, st.columns.len, pt);
                        if did_hit {
                            if st.editing_active && !cell_pos_eq(st.editing_cell, hit_pos) {
                                commit_inline_edit(st, ui, vis, MoveAfterCommit.Stay);
                                vis = visible_row_indices(st);
                            }
                            st.tag_picker_open = false;
                            ui.set_focus(card_eid(base), false);
                            if ev.clicks >= 2 {
                                st.dragging_cells = false;
                                start_edit_cell_impl(st, ui, vis, hit_pos, "", false, true);
                                started_edit_on_down = true;
                                consumed_keyboard = true;
                            } else {
                                st.dragging_cells = true;
                                select_cell(st, hit_pos, ev.shift);
                            }
                        } else {
                            if st.editing_active {
                                commit_inline_edit(st, ui, vis, MoveAfterCommit.Stay);
                                vis = visible_row_indices(st);
                            }
                            if st.tag_picker_open {
                                st.tag_picker_open = false;
                            }
                        }
                    }
                } else if ev.kind == kui_ui::UiEventKind.MouseMove {
                    if st.dragging_cells {
                        let pt = kgpui::Point { x: ev.x, y: ev.y };
                        let mv_pos, mv_hit = hit_cell_at(ui, base, vis.len, st.columns.len, pt);
                        if mv_hit && (!st.has_sel || !cell_pos_eq(st.active_cell, mv_pos)) {
                            select_cell(st, mv_pos, true);
                        }
                    }
                } else if ev.kind == kui_ui::UiEventKind.MouseUp && ev.button == 1 {
                    if st.dragging_cells {
                        st.dragging_cells = false;
                    }
                }
                ei += 1;
            }
            if !ui.mouse_down_left && st.dragging_cells {
                st.dragging_cells = false;
            }
            // Fallback double-click via `ui.double_clicked_eid` if MouseDown had clicks == 1
            if !started_edit_on_down && ui.double_clicked_eid != 0 {
                let dc_pos, dc_hit = find_cell_by_eid(base, vis.len, st.columns.len, ui.double_clicked_eid);
                if dc_hit && !st.editing_active && !st.tag_picker_open {
                    st.dragging_cells = false;
                    start_edit_cell_impl(st, ui, vis, dc_pos, "", false, true);
                    consumed_keyboard = true;
                }
            }
        }

        // 4h. Grid & Tag-Picker Keyboard Navigation + Shortcuts + Type-to-Edit (native K key names!)
        if !consumed_keyboard && !st.editing_active {
            let ctrl_focused = is_control_eid_focused(ui, base, st.rows, st.columns.len);
            let _, td_focused = find_cell_by_eid(base, vis.len, st.columns.len, ui.focused_eid);
            let grid_can_handle = ui.is_focused(card_eid(base))
                || td_focused
                || was_grid_focused
                || st.tag_picker_open
                || (ui.focused_eid == 0 && st.has_sel);

            if grid_can_handle {
                var seed_buf: u8[>..] = [];
                var any_cmd_key = false;
                var any_alt_key = false;
                var skip_text_input = was_tag_picker;
                var ei: i64 = 0;
                while ei < ui.events.len {
                    let ev = ui.events[ei];
                    if ev.kind == kui_ui::UiEventKind.KeyDown {
                        let kn = ui.event_key_name(ev);
                        let cmd = ev.meta || ev.ctrl;
                        let shift = ev.shift;
                        if cmd { any_cmd_key = true; }
                        if ev.alt { any_alt_key = true; }

                        if st.tag_picker_open {
                            let opt_n = if st.tag_picker_cell.col >= 0 && st.tag_picker_cell.col < st.columns.len {
                                st.columns[st.tag_picker_cell.col].options.len
                            } else {
                                0
                            };
                            if kn == "Escape" {
                                st.tag_picker_open = false;
                                ui.set_focus(card_eid(base), true);
                            } else if kn == "Up" && opt_n > 0 {
                                st.tag_picker_hi = if st.tag_picker_hi <= 0 { opt_n - 1 } else { st.tag_picker_hi - 1 };
                                st.last_tag_picker_hi = st.tag_picker_hi;
                            } else if kn == "Down" && opt_n > 0 {
                                st.tag_picker_hi = (st.tag_picker_hi + 1) % opt_n;
                                st.last_tag_picker_hi = st.tag_picker_hi;
                            } else if (kn == "Return" || kn == "Space" || kn == " ") && opt_n > 0 {
                                let opt_val = st.columns[st.tag_picker_cell.col].options[st.tag_picker_hi];
                                apply_tag_option(st, ui, vis, st.tag_picker_cell, opt_val);
                                skip_text_input = true;
                            }
                            ei += 1;
                            continue;
                        }

                        // Clipboard & Undo/Redo & Select-All shortcuts
                        var handled_cmd = false;
                        if cmd {
                            if kn == "z" || kn == "Z" {
                                if shift { redo(st); } else { undo(st); }
                                handled_cmd = true;
                            } else if kn == "y" || kn == "Y" {
                                redo(st);
                                handled_cmd = true;
                            } else if kn == "c" || kn == "C" {
                                let _, _ = copy_selection_tsv(st, ui);
                                handled_cmd = true;
                            } else if kn == "x" || kn == "X" {
                                let _, copied_ok = copy_selection_tsv(st, ui);
                                if copied_ok {
                                    clear_selected_cells(st);
                                }
                                handled_cmd = true;
                            } else if kn == "v" || kn == "V" {
                                paste_from_clipboard(st, ui);
                                handled_cmd = true;
                            } else if kn == "a" || kn == "A" {
                                if st.rows.len > 0 && st.columns.len > 0 {
                                    let a = DataCellPos { row: 0, col: 0 };
                                    let b = DataCellPos { row: st.rows.len - 1, col: st.columns.len - 1 };
                                    st.has_sel = true;
                                    st.anchor_cell = a;
                                    st.active_cell = b;
                                    emit_event(st, DataTableEvent.RangeChanged { anchor: a, active: b });
                                }
                                handled_cmd = true;
                            }
                        }
                        if handled_cmd {
                            vis = visible_row_indices(st);
                            skip_text_input = true;
                            ei += 1;
                            continue;
                        }

                        if st.rows.len > 0 && st.columns.len > 0 {
                            let max_r = st.rows.len - 1;
                            let max_c = st.columns.len - 1;
                            let cur = if st.has_sel { st.active_cell } else { DataCellPos { row: 0, col: 0 } };
                            if kn == "Up" {
                                let r = if cmd { 0 } else { max(0, cur.row - 1) };
                                select_cell(st, DataCellPos { row: r, col: cur.col }, shift);
                                ui.set_focus(card_eid(base), true);
                            } else if kn == "Down" {
                                let r = if cmd { max_r } else { min(max_r, cur.row + 1) };
                                select_cell(st, DataCellPos { row: r, col: cur.col }, shift);
                                ui.set_focus(card_eid(base), true);
                            } else if kn == "Left" {
                                let c = if cmd { 0 } else { max(0, cur.col - 1) };
                                select_cell(st, DataCellPos { row: cur.row, col: c }, shift);
                                ui.set_focus(card_eid(base), true);
                            } else if kn == "Right" {
                                let c = if cmd { max_c } else { min(max_c, cur.col + 1) };
                                select_cell(st, DataCellPos { row: cur.row, col: c }, shift);
                                ui.set_focus(card_eid(base), true);
                            } else if kn == "Tab" {
                                if was_grid_focused || ui.is_focused(card_eid(base)) || td_focused {
                                    step_tab(st, shift);
                                    ui.set_focus(card_eid(base), true);
                                    skip_text_input = true;
                                }
                            } else if (kn == "Return" || kn == "F2" || kn == "f2") && (!ctrl_focused || was_grid_focused) {
                                start_edit_cell_impl(st, ui, vis, cur, "", false, true);
                                skip_text_input = true;
                            } else if kn == "Backspace" || kn == "Delete" {
                                clear_selected_cells(st);
                                skip_text_input = true;
                            } else if kn == "Escape" {
                                if st.has_sel {
                                    if !cell_pos_eq(st.anchor_cell, st.active_cell) {
                                        st.anchor_cell = st.active_cell;
                                    } else {
                                        st.has_sel = false;
                                    }
                                }
                                skip_text_input = true;
                            }
                        }
                    } else if ev.kind == kui_ui::UiEventKind.TextInput {
                        if !skip_text_input && !st.tag_picker_open && !st.editing_active && !ctrl_focused && !any_cmd_key && !any_alt_key && !ev.meta && !ev.ctrl && !ev.alt {
                            if ev.codepoint >= 32 {
                                push_utf8_cp_dyn(seed_buf, ev.codepoint);
                            } else {
                                let raw = ui.event_key_name(ev);
                                var off: i64 = 0;
                                while off < raw.len {
                                    let cp_v, nxt = kui_ui::utf8_next(raw, off);
                                    if nxt <= off { break; }
                                    off = nxt;
                                    if cp_v >= 32 {
                                        push_utf8_cp_dyn(seed_buf, cp_v);
                                    }
                                }
                            }
                        }
                    }
                    ei += 1;
                }

                // Type-to-edit (`seed_text`) on active cell
                if seed_buf.len > 0 && !st.editing_active && !st.tag_picker_open && st.editable && vis.len > 0 && st.columns.len > 0 {
                    let cur = if st.has_sel { st.active_cell } else { DataCellPos { row: 0, col: 0 } };
                    start_edit_cell_impl(st, ui, vis, cur, seed_buf, true, false);
                }
            }
        }
    }

    // 5. Build Header Bar (Undo + Redo ONLY — no extra Copy TSV button!)
    let can_undo_btn = st.editable && can_undo(st);
    let can_redo_btn = st.editable && can_redo(st);
    let header_bar = build_header_bar(ui, base, st.title, can_undo_btn, can_redo_btn, wash, icon_color, p);

    // 6. Render Empty State (if empty or 0 rows after mutations)
    if st.empty || st.rows.len == 0 {
        st.editor_was_focused = false;
        st.grid_was_focused = ui.is_focused(card_eid(base));

        var empty_wrap = kui_ui::div(ui)
            .w_full()
            .border_t_1()
            .border_color(row_line)
            .py_pad(48.0)
            .px_pad(24.0)
            .flex_col()
            .items_center()
            .justify_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .size(40.0)
                    .flex_none()
                    .rounded(10.0)
                    .bg(p.chip)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Database, 18.0, p.muted))
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "No records yet", "暂无数据行"))
                    .text_size(14.0)
                    .font_medium()
                    .text_color(p.ink)
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Add a row or paste cells from a spreadsheet to get started.", "添加新行或直接从电子表格粘贴数据以开始编辑。"))
                    .max_w(320.0)
                    .text_size(13.0)
                    .line_height(19.0)
                    .text_color(p.muted)
                    .text_center()
            );

        if st.editable {
            let empty_add_btn, _ = kui::pro_btn(
                ui,
                str(id_str(st), "-empty-add"),
                kui::tr(ui, "Add row", "添加行"),
                kui::ProBtnStyle.Secondary,
                28.0,
            );
            empty_wrap = empty_wrap.child(
                kui_ui::div(ui)
                    .pt(4.0)
                    .child(empty_add_btn.id_u64(empty_add_eid(base)))
            );
        }

        let empty_card = kui_ui::div(ui)
            .id_u64(card_eid(base))
            .role(kgpui::Role.Grid)
            .aria_label(st.title)
            .tab_index(0)
            .w_full()
            .max_w(720.0)
            .relative()
            .rounded(10.0)
            .bg(card_bg)
            .border_1()
            .border_color(card_border)
            .shadow(pro_card_shadow_token(dark))
            .overflow_hidden()
            .flex_col()
            .child(header_bar)
            .child(empty_wrap);

        return kui_ui::div(ui)
            .w_full()
            .flex_col()
            .items_center()
            .child(empty_card);
    }

    // 7. Compute fresh visible order, selection bounds, and focus state
    let vis = visible_row_indices(st);
    let p0, p1, has_r = selected_range(st);
    let r_min = if has_r { p0.row } else { -1 };
    let r_max = if has_r { p1.row } else { -1 };
    let c_min = if has_r { p0.col } else { -1 };
    let c_max = if has_r { p1.col } else { -1 };
    let multi_range = has_r && (r_min != r_max || c_min != c_max);

    let chk_cnt = checked_count(st);
    if chk_cnt > 0 { st.last_checked_cnt = chk_cnt; }
    let all_checked = chk_cnt == st.rows.len && st.rows.len > 0;
    let some_checked = chk_cnt > 0 && !all_checked;

    let _, td_foc = find_cell_by_eid(base, vis.len, st.columns.len, ui.focused_eid);
    st.editor_was_focused = st.editing_active && ui.is_focused(st.cell_editor.id);
    st.grid_was_focused = !st.editing_active && (ui.is_focused(card_eid(base)) || td_foc);
    let focus_within = st.editor_was_focused || st.grid_was_focused || is_table_focus_within(st, ui, base, vis.len);

    // 8. Build Table Header + Body with Sort View Transition inside Horizontal Scroll Wrapper
    let thead_row = build_thead_row(
        ui,
        base,
        st.columns,
        st.has_sel,
        st.active_cell.col,
        st.has_sort,
        st.sort_col,
        st.sort_dir,
        all_checked,
        some_checked,
        wash,
        accent,
        icon_color,
        row_line,
        p,
    );

    let tbody = build_tbody(
        ui,
        base,
        st.rows,
        vis,
        st.columns,
        st.tag_tones,
        st.has_sel,
        r_min,
        r_max,
        c_min,
        c_max,
        multi_range,
        st.active_cell,
        st.editing_active,
        st.editing_cell,
        st.cell_editor,
        focus_within,
        card_bg,
        row_line,
        row_hover,
        sel_fill,
        accent,
        underline_c,
        dark,
        p,
    );

    let sort_key: i64 = if st.has_sort {
        (st.sort_col + 1) * 4 + (if st.sort_dir == SortDirection.Desc { 2 } else { 1 })
    } else {
        0
    };
    let transitioned_tbody = kui::pro_view_transition(ui, sort_vtx_eid(base), sort_key, tbody);

    let scroll_wrap = kui_ui::div(ui)
        .id_u64(hscroll_eid(base))
        .w_full()
        .overflow_x_scroll()
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_w(600.0)
                .flex_col()
                .child(thead_row)
                .child(transitioned_tbody)
        );

    // 9. Footer Bar (`Add row` strictly guarded by `st.editable`, animated `pro_swap_label` summary)
    let footer_left = if st.editable {
        tactile_btn(
            ui,
            add_row_eid(base),
            kui::tr(ui, "Add row", "添加行"),
            6.0,
            kgpui::transparent_black(),
            wash,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            kui_ui::div(ui)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::svg_el(ui, PLUS_ROW_SVG, 16.0, 16.0, icon_color))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Add row", "添加行"))
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.text)
                        .whitespace_nowrap()
                ),
            p,
        ).flex_none()
    } else {
        kui_ui::div(ui).pl(8.0)
    };

    let sum_lbl = summary_text(st, ui);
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
        .child(footer_left)
        .child(
            kui_ui::div(ui)
                .min_w_0()
                .overflow_hidden()
                .child(kui::pro_swap_label(ui, summary_lbl_eid(base), sum_lbl, 12.0, p.muted, false))
        );

    // 10. Compose Main Card Shell
    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Grid)
        .aria_label(st.title)
        .tab_index(0)
        .w_full()
        .max_w(720.0)
        .relative()
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(dark))
        .overflow_hidden()
        .flex_col()
        .child(header_bar)
        .child(scroll_wrap)
        .child(footer_bar);

    // 11. Floating Bulk Action Bar Overlay (`pro_popover_presence` 0.20s / 0.15s, centered bottom=52, ZERO layout jump)
    let bulk_open = chk_cnt > 0;
    let bulk_amt = kui::pro_phase(ui, bulk_pop_eid(base), bulk_open, 0.20, 0.15);
    if bulk_open || bulk_amt > 0.003 {
        let display_cnt = if bulk_open { chk_cnt } else { max(1, st.last_checked_cnt) };
        card = card.child(build_bulk_overlay(
            ui,
            base,
            display_cnt,
            st.editable,
            bulk_amt,
            bulk_open,
            card_bg,
            row_line,
            wash,
            accent,
            dark,
            p,
        ));
    }

    // 12. Floating Tag Picker Popover Overlay (`pro_popover_presence` 0.20s / 0.15s, ZERO layout jump)
    if st.tag_picker_open {
        st.has_last_tag_picker = true;
        st.last_tag_picker_cell = st.tag_picker_cell;
        st.last_tag_picker_hi = st.tag_picker_hi;
    }
    let picker_amt = kui::pro_phase(ui, tag_picker_pres_eid(base), st.tag_picker_open, 0.20, 0.15);
    if (st.tag_picker_open || picker_amt > 0.003) && st.has_last_tag_picker {
        let tgt_pos = if st.tag_picker_open { st.tag_picker_cell } else { st.last_tag_picker_cell };
        let tgt_hi = if st.tag_picker_open { st.tag_picker_hi } else { st.last_tag_picker_hi };
        let card_w = ui.bounds_of(card_eid(base)).size.width;
        let pop_el, pop_ok = build_tag_picker_overlay(
            ui,
            base,
            st.columns,
            st.rows,
            vis,
            st.tag_tones,
            tgt_pos,
            tgt_hi,
            picker_amt,
            st.tag_picker_open,
            card_w,
            card_bg,
            accent,
            dark,
            p,
        );
        if pop_ok {
            card = card.child(pop_el);
        }
    }

    // 13. Floating Timed Toast (`pro_timed_toast` with hover pause & smooth enter/exit, ZERO layout jump)
    if st.has_toast && st.toast_msg.len > 0 && st.toast_timer.started >= 0.0 {
        card = card.child(
            kui::pro_timed_toast(ui, toast_eid(base), st.toast_timer, st.toast_msg)
                .overlay()
                .z_index(28)
        );
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(card)
}

// --- Session-Isolated Preview Demo (`previews[16]` indexed by `ui.preview_slot` + `begin_demo`) ---

var previews: DataTable[16] = [DataTable {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("data-table"); }
    buf48(str("data-table-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let tbl .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_data_table(tbl, sid);
    }
    tbl.render(ui)
}
