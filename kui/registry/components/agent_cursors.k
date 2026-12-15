// AgentCursors — Multiplayer document & table canvas with gliding AI agent pointers,
// inline suggestions, letter-by-letter patches, resizable figures, and margin comments.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_cursors.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_cursors;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

// --- Capacity Constants ---

const MAX_AGENTS: i64 = 12;
const MAX_BLOCKS: i64 = 16;
const MAX_TABLE_ROWS: i64 = 24;
const MAX_BLOCK_TABLE_ROWS: i64 = 8;
const MAX_TABLE_COLS: i64 = 6;
const MAX_SUGGESTIONS: i64 = 16;
const MAX_COMMENTS: i64 = 12;
const MAX_REPLIES: i64 = 8;
const MAX_CURSORS: i64 = 12;
const MAX_TABS: i64 = 6;
const MAX_EVENTS: i64 = 16;

// --- Exact SVG Assets (1:1 with agent_cursors.rs) ---

let DOC_ICON_SVG: const u8[:] = "<path d=\"M14 2.5H7.5a2 2 0 0 0-2 2v15a2 2 0 0 0 2 2h9a2 2 0 0 0 2-2V7z\" stroke=\"currentColor\" stroke-width=\"1.6\" stroke-linejoin=\"round\" fill=\"none\"></path><path d=\"M14 2.5V7h4.5M9 12.5h6M9 16h4\" stroke=\"currentColor\" stroke-width=\"1.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"></path>";
let PLAY_SOLID_SVG: const u8[:] = "<path d=\"M7.5 5.6c0-.88.96-1.42 1.72-.96l8.9 5.4c.72.44.72 1.48 0 1.92l-8.9 5.4c-.76.46-1.72-.08-1.72-.96V5.6Z\" fill=\"currentColor\"></path>";
// Dark shadow path has translate(0 0.8) baked directly into path coordinates for engine/svg.k.
let CURSOR_ARROW_DARK_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"36\" height=\"36\" viewBox=\"0 0 18 18\"><path d=\"M3 3.3L13.5 9.0L8.6 10.4L6.8 15.3L3 3.3Z\" fill=\"#000000\" fill-opacity=\"0.34\"/><path d=\"M3 2.5L13.5 8.2L8.6 9.6L6.8 14.5L3 2.5Z\" fill=\"#18181b\" stroke=\"#ffffff\" stroke-width=\"1.5\" stroke-linejoin=\"round\"/></svg>";
let CURSOR_ARROW_LIGHT_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"36\" height=\"36\" viewBox=\"0 0 18 18\"><path d=\"M3 2.5L13.5 8.2L8.6 9.6L6.8 14.5L3 2.5Z\" fill=\"none\" stroke=\"#000000\" stroke-opacity=\"0.18\" stroke-width=\"2.6\" stroke-linejoin=\"round\"/><path d=\"M3 2.5L13.5 8.2L8.6 9.6L6.8 14.5L3 2.5Z\" fill=\"#18181b\" stroke=\"#ffffff\" stroke-width=\"1.5\" stroke-linejoin=\"round\"/></svg>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_cursors:slot0",  "demo:agent_cursors:slot1",
    "demo:agent_cursors:slot2",  "demo:agent_cursors:slot3",
    "demo:agent_cursors:slot4",  "demo:agent_cursors:slot5",
    "demo:agent_cursors:slot6",  "demo:agent_cursors:slot7",
    "demo:agent_cursors:slot8",  "demo:agent_cursors:slot9",
    "demo:agent_cursors:slot10", "demo:agent_cursors:slot11",
    "demo:agent_cursors:slot12", "demo:agent_cursors:slot13",
    "demo:agent_cursors:slot14", "demo:agent_cursors:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_cursors.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn sheet_eid(base: u64) -> u64 { eid_key(base, "sheet") }
fn tabs_track_eid(base: u64) -> u64 { eid_key(base, "tabs") }
fn tab_eid(base: u64, tab_id: const u8[:]) -> u64 { eid_key(base, str("tab-", tab_id)) }
fn people_eid(base: u64) -> u64 { eid_key(base, "people") }
fn face_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("face-", aid)) }
fn face_tip_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("face-tip-", aid)) }
fn face_tip_pres_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("face-tip-pres-", aid)) }
fn accept_all_eid(base: u64) -> u64 { eid_key(base, "accept-all") }
fn accept_all_chk_eid(base: u64) -> u64 { eid_key(base, "accept-all-chk") }
fn sug_count_lbl_eid(base: u64) -> u64 { eid_key(base, "sug-count-lbl") }
fn total_cost_eid(base: u64) -> u64 { eid_key(base, "total-cost") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "loading-body") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "empty-body") }
fn restore_doc_eid(base: u64) -> u64 { eid_key(base, "restore-doc") }
fn hero_w_eid(base: u64) -> u64 { eid_key(base, "hero-w") }
fn stage_tx_eid(base: u64) -> u64 { eid_key(base, "stage-tx") }
fn sug_eid(base: u64, sid: const u8[:]) -> u64 { eid_key(base, str("sug-", sid)) }
fn sug_popover_eid(base: u64) -> u64 { eid_key(base, "sug-popover") }
fn sug_pop_pres_eid(base: u64) -> u64 { eid_key(base, "sug-pop-pres") }
fn sug_pop_close_eid(base: u64) -> u64 { eid_key(base, "sug-pop-close") }
fn sug_reject_eid(base: u64) -> u64 { eid_key(base, "sug-reject") }
fn sug_accept_eid(base: u64) -> u64 { eid_key(base, "sug-accept") }
fn cmt_open_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-open-", cid)) }
fn cmt_open_pop_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-open-pop-", cid)) }
fn cmt_pin_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-pin-", cid)) }
fn cmt_pin_pop_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-pin-pop-", cid)) }
fn cmt_fold_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-fold-", cid)) }
fn cmt_reply_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-reply-", cid)) }
fn cmt_res_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-res-", cid)) }
fn cmt_chk_eid(base: u64, cid: const u8[:]) -> u64 { eid_key(base, str("cmt-chk-", cid)) }
fn ptr_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("ptr-", aid)) }
fn ptr_pill_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(ptr_eid(base, aid), "pill") }
fn tbl_root_eid(base: u64) -> u64 { eid_key(base, "tbl-root") }
fn tbl_row_eid(base: u64, row_idx: i64) -> u64 { eid_key(base, str("tbl-row-", row_idx)) }
fn add_table_row_eid(base: u64) -> u64 { eid_key(base, "add-table-row") }
fn tbl_ptr_r_eid(base: u64) -> u64 { eid_key(base, "tbl-ptr-r") }
fn tbl_ptr_c_eid(base: u64) -> u64 { eid_key(base, "tbl-ptr-c") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "ac-toast") }
fn doc_h2_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("doc-h2-", idx)) }
fn doc_h3_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("doc-h3-", idx)) }
fn title_target_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("doc-title-target-", idx)) }
fn hero_card_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("doc-hero-", idx)) }

// --- UTF-8 & String Helpers ---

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

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf160(src: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    let n = utf8_clip(src, 160);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf192(src: const u8[:]) -> u8[..192] {
    var out: u8[..192] = [];
    let n = utf8_clip(src, 192);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf320(src: const u8[:]) -> u8[..320] {
    var out: u8[..320] = [];
    let n = utf8_clip(src, 320);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn clamp_i64(val: i64, lo: i64, hi: i64) -> i64 {
    if val < lo { return lo; }
    if val > hi { return hi; }
    val
}

fn utf8_char_count(src: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    var pos: i64 = 0;
    while pos < src.len {
        let _, nxt = kui_ui::utf8_next(src, pos);
        if nxt <= pos { break; }
        pos = nxt;
        cnt += 1;
    }
    cnt
}

fn utf8_byte_offset_for_char(src: const u8[:], char_idx: i64) -> i64 {
    if char_idx <= 0 { return 0; }
    var cnt: i64 = 0;
    var pos: i64 = 0;
    while pos < src.len && cnt < char_idx {
        let _, nxt = kui_ui::utf8_next(src, pos);
        if nxt <= pos { break; }
        pos = nxt;
        cnt += 1;
    }
    pos
}

fn utf8_take_chars(src: const u8[:], n_chars: i64) -> const u8[:] {
    let b_end = utf8_byte_offset_for_char(src, n_chars);
    src[0..b_end]
}

fn format_usd(val: f64) -> u8[..24] {
    var out: u8[..24] = [];
    let safe_v = if is_finite(val) && val >= 0.0 { val } else { 0.0 };
    let cents = round(safe_v * 100.0) as i64;
    let dollars = cents / 100;
    let rem = cents % 100;
    if rem < 10 {
        out.append(str("$", dollars, ".0", rem));
    } else {
        out.append(str("$", dollars, ".", rem));
    }
    out
}

fn split_title_selection(title: const u8[:]) -> const u8[:], const u8[:] {
    var sp: i64 = -1;
    var idx: i64 = 0;
    while idx < title.len {
        if title[idx] == ' ' { sp = idx; }
        idx += 1;
    }
    if sp >= 0 {
        return title[0..sp], title[(sp + 1)..title.len];
    }
    return title, "";
}

// --- Public Enums & Data Types (1:1 Rust Parity) ---

enum DocBlockKind {
    Title,
    Heading,
    Paragraph,
    Item,
    Code,
    Image,
    Table,
}

enum ImageFloat {
    None,
    Left,
    Right,
}

enum CellTone {
    None,
    Gray,
    Blue,
    Green,
    Amber,
}

enum ImageAnchor {
    TopLeft,
    TopRight,
    BottomLeft,
    BottomRight,
    Center,
}

// Collaborating AI teammate shown in the header bar, document pointers, and comment pins.
struct CursorAgent {
    id: u8[..48] = [],
    name: u8[..48] = [],
    has_name_zh: bool = false,
    name_zh: u8[..48] = [],
    has_provider: bool = false,
    provider: u8[..32] = [],
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
    has_tint: bool = false,
    tint: kgpui::Hsla = kgpui::Hsla { .. },
    has_cost: bool = false,
    cost: f64 = 0.0,
}

fn cursor_agent_new(id: const u8[:], name: const u8[:]) -> CursorAgent {
    CursorAgent {
        id: buf48(id),
        name: buf48(name),
        has_name_zh: false,
        name_zh: [],
        has_provider: false,
        provider: [],
        has_color: false,
        color: kgpui::Hsla { .. },
        has_tint: false,
        tint: kgpui::Hsla { .. },
        has_cost: false,
        cost: 0.0,
    }
}

fn with_name_zh(ag: CursorAgent, name_zh: const u8[:]) -> CursorAgent {
    var out = ag;
    out.has_name_zh = name_zh.len > 0;
    out.name_zh = buf48(name_zh);
    out
}

fn with_provider(ag: CursorAgent, provider: const u8[:]) -> CursorAgent {
    var out = ag;
    out.has_provider = provider.len > 0;
    out.provider = buf32(provider);
    out
}

fn with_color(ag: CursorAgent, color: kgpui::Hsla) -> CursorAgent {
    var out = ag;
    out.has_color = true;
    out.color = color;
    out
}

fn with_tint(ag: CursorAgent, tint: kgpui::Hsla) -> CursorAgent {
    var out = ag;
    out.has_tint = true;
    out.tint = tint;
    out
}

fn with_cost(ag: CursorAgent, cost: f64) -> CursorAgent {
    var out = ag;
    out.has_cost = true;
    out.cost = cost;
    out
}

fn agent_label(ag: const CursorAgent&, ui: const kui_ui::Ui&) -> const u8[:] {
    if ag.has_name_zh { return kui::tr(ui, ag.name, ag.name_zh); }
    ag.name
}

// One cell inside a structured table row.
struct TableCell {
    text: u8[..64] = [],
    has_text_zh: bool = false,
    text_zh: u8[..64] = [],
    tone: CellTone = CellTone.None,
}

fn table_cell_new(text: const u8[:]) -> TableCell {
    TableCell {
        text: buf64(text),
        has_text_zh: false,
        text_zh: [],
        tone: CellTone.None,
    }
}

fn with_text_zh(cell: TableCell, text_zh: const u8[:]) -> TableCell {
    var out = cell;
    out.has_text_zh = text_zh.len > 0;
    out.text_zh = buf64(text_zh);
    out
}

fn with_tone(cell: TableCell, tone: CellTone) -> TableCell {
    var out = cell;
    out.tone = tone;
    out
}

fn cell_display(cell: const TableCell&, ui: const kui_ui::Ui&) -> const u8[:] {
    if cell.has_text_zh { return kui::tr(ui, cell.text, cell.text_zh); }
    cell.text
}

// Dynamic multi-column table row (1..=6 cells, never hardcoded to 4 fixed columns).
struct TableRow {
    cells: TableCell[..6] = [],
}

fn table_row_new(cells: const TableCell[:]) -> TableRow {
    var out = TableRow {};
    var idx: i64 = 0;
    while idx < cells.len && idx < MAX_TABLE_COLS {
        out.cells.push(cells[idx]);
        idx += 1;
    }
    out
}

fn table_row_4(c0: TableCell, c1: TableCell, c2: TableCell, c3: TableCell) -> TableRow {
    var out = TableRow {};
    out.cells.push(c0);
    out.cells.push(c1);
    out.cells.push(c2);
    out.cells.push(c3);
    out
}

fn push_cell(row: TableRow&, cell: TableCell) {
    if row.cells.len < MAX_TABLE_COLS {
        row.cells.push(cell);
    }
}

// Document block rendered inside `AgentCursors`.
struct DocBlock {
    id: u8[..48] = [],
    kind: DocBlockKind = DocBlockKind.Paragraph,
    text: u8[..320] = [],
    has_text_zh: bool = false,
    text_zh: u8[..320] = [],
    width_ratio: f32 = 0.50,
    aspect_ratio: f32 = 3.45,
    float_mode: ImageFloat = ImageFloat.None,
    loading: bool = false,
    rows: TableRow[..8] = [],
}

fn doc_block_new(id: const u8[:], kind: DocBlockKind, text: const u8[:]) -> DocBlock {
    DocBlock {
        id: buf48(id),
        kind: kind,
        text: buf320(text),
        has_text_zh: false,
        text_zh: [],
        width_ratio: 0.50,
        aspect_ratio: 3.45,
        float_mode: ImageFloat.None,
        loading: false,
        rows: [],
    }
}

fn with_text_zh(blk: DocBlock, text_zh: const u8[:]) -> DocBlock {
    var out = blk;
    out.has_text_zh = text_zh.len > 0;
    out.text_zh = buf320(text_zh);
    out
}

fn with_image_layout(blk: DocBlock, width_ratio: f32, aspect_ratio: f32, float_mode: ImageFloat) -> DocBlock {
    var out = blk;
    out.width_ratio = kui_ui::clampf(width_ratio, 0.25, 1.0);
    out.aspect_ratio = max(0.5, aspect_ratio);
    out.float_mode = float_mode;
    out
}

fn with_loading_shimmer(blk: DocBlock, loading: bool) -> DocBlock {
    var out = blk;
    out.loading = loading;
    out
}

fn with_rows(blk: DocBlock, rows: const TableRow[:]) -> DocBlock {
    var out = blk;
    out.rows.resize(0);
    var idx: i64 = 0;
    while idx < rows.len && idx < MAX_BLOCK_TABLE_ROWS {
        out.rows.push(rows[idx]);
        idx += 1;
    }
    out
}

// Live pointer position and activity metadata for one `CursorAgent`.
struct LiveCursor {
    block_id: u8[..48] = [],
    at: i64 = 0,
    has_in_suggestion: bool = false,
    in_suggestion: u8[..48] = [],
    select_len: i64 = 0,
    has_point: bool = false,
    point: ImageAnchor = ImageAnchor.Center,
    has_doing: bool = false,
    doing: u8[..64] = [],
    has_doing_zh: bool = false,
    doing_zh: u8[..64] = [],
    typing: bool = false,
    x_ratio: f32 = 0.25,
    y_px: f32 = 40.0,
}

fn live_cursor_new(block_id: const u8[:], x_ratio: f32, y_px: f32) -> LiveCursor {
    LiveCursor {
        block_id: buf48(block_id),
        at: 0,
        has_in_suggestion: false,
        in_suggestion: [],
        select_len: 0,
        has_point: false,
        point: ImageAnchor.Center,
        has_doing: false,
        doing: [],
        has_doing_zh: false,
        doing_zh: [],
        typing: false,
        x_ratio: kui_ui::clampf(x_ratio, 0.04, 0.92),
        y_px: max(12.0, y_px),
    }
}

fn with_span(cur: LiveCursor, at: i64, select_len: i64) -> LiveCursor {
    var out = cur;
    out.at = max(0, at);
    out.select_len = max(0, select_len);
    out
}

fn with_suggestion(cur: LiveCursor, suggestion_id: const u8[:], typing: bool) -> LiveCursor {
    var out = cur;
    out.has_in_suggestion = suggestion_id.len > 0;
    out.in_suggestion = buf48(suggestion_id);
    out.typing = typing;
    out
}

fn with_image_point(cur: LiveCursor, pt: ImageAnchor) -> LiveCursor {
    var out = cur;
    out.has_point = true;
    out.point = pt;
    out
}

fn with_doing(cur: LiveCursor, doing: const u8[:], doing_zh: const u8[:] = "") -> LiveCursor {
    var out = cur;
    out.has_doing = doing.len > 0;
    out.doing = buf64(doing);
    out.has_doing_zh = doing_zh.len > 0;
    out.doing_zh = buf64(doing_zh);
    out
}

fn doing_text(cur: const LiveCursor&, ui: const kui_ui::Ui&) -> const u8[:] {
    if cur.has_doing && cur.has_doing_zh { return kui::tr(ui, cur.doing, cur.doing_zh); }
    if cur.has_doing { return cur.doing; }
    ""
}

// Pair of `(agent_id, LiveCursor)` matching Rust `CursorEntry`.
struct AgentCursor {
    agent_id: u8[..48] = [],
    cursor: LiveCursor = LiveCursor {},
}

type CursorEntry = AgentCursor;

fn agent_cursor_new(agent_id: const u8[:], cur: LiveCursor) -> AgentCursor {
    AgentCursor {
        agent_id: buf48(agent_id),
        cursor: cur,
    }
}

// Inline prose or code edit proposed by an agent, awaiting user acceptance.
struct DocSuggestion {
    id: u8[..48] = [],
    agent: u8[..48] = [],
    block_id: u8[..48] = [],
    at: i64 = 0,
    remove: u8[..128] = [],
    insert: u8[..128] = [],
    has_note: bool = false,
    note: u8[..160] = [],
    has_note_zh: bool = false,
    note_zh: u8[..160] = [],
}

fn doc_suggestion_new(
    id: const u8[:],
    agent: const u8[:],
    block_id: const u8[:],
    at: i64,
    remove: const u8[:],
    insert: const u8[:],
) -> DocSuggestion {
    DocSuggestion {
        id: buf48(id),
        agent: buf48(agent),
        block_id: buf48(block_id),
        at: max(0, at),
        remove: buf128(remove),
        insert: buf128(insert),
        has_note: false,
        note: [],
        has_note_zh: false,
        note_zh: [],
    }
}

fn with_note(sug: DocSuggestion, note: const u8[:], note_zh: const u8[:] = "") -> DocSuggestion {
    var out = sug;
    out.has_note = note.len > 0;
    out.note = buf160(note);
    out.has_note_zh = note_zh.len > 0;
    out.note_zh = buf160(note_zh);
    out
}

fn suggestion_note_text(sug: const DocSuggestion&, ui: const kui_ui::Ui&) -> const u8[:] {
    if sug.has_note && sug.has_note_zh { return kui::tr(ui, sug.note, sug.note_zh); }
    if sug.has_note { return sug.note; }
    kui::tr(ui, "Proposed inline change", "智能体建议的内联修改")
}

// One quick reply posted onto a margin comment card.
struct CommentReply {
    text: u8[..128] = [],
}

// Margin comment pin placed beside a document block with independent `open`, `resolved`, and `replies`.
struct DocComment {
    id: u8[..48] = [],
    agent: u8[..48] = [],
    block_id: u8[..48] = [],
    x: f32 = 0.02,
    y: f32 = 272.0,
    text: u8[..192] = [],
    has_text_zh: bool = false,
    text_zh: u8[..192] = [],
    open: bool = false,
    resolved: bool = false,
    replies: CommentReply[..8] = [],
}

fn doc_comment_new(
    id: const u8[:],
    agent: const u8[:],
    block_id: const u8[:],
    x: f32,
    y: f32,
    text: const u8[:],
) -> DocComment {
    DocComment {
        id: buf48(id),
        agent: buf48(agent),
        block_id: buf48(block_id),
        x: kui_ui::clampf(x, 0.02, 0.94),
        y: max(24.0, y),
        text: buf192(text),
        has_text_zh: false,
        text_zh: [],
        open: false,
        resolved: false,
        replies: [],
    }
}

fn with_text_zh(cmt: DocComment, text_zh: const u8[:]) -> DocComment {
    var out = cmt;
    out.has_text_zh = text_zh.len > 0;
    out.text_zh = buf192(text_zh);
    out
}

fn with_open(cmt: DocComment, open_flag: bool) -> DocComment {
    var out = cmt;
    out.open = open_flag;
    out
}

fn comment_body(cmt: const DocComment&, ui: const kui_ui::Ui&) -> const u8[:] {
    if cmt.has_text_zh { return kui::tr(ui, cmt.text, cmt.text_zh); }
    cmt.text
}

// Top view tab descriptor (`Doc`, `Table`, etc.).
struct DocTab {
    id: u8[..32] = [],
    label: u8[..48] = [],
    has_label_zh: bool = false,
    label_zh: u8[..48] = [],
}

fn doc_tab_new(id: const u8[:], label: const u8[:]) -> DocTab {
    DocTab {
        id: buf32(id),
        label: buf48(label),
        has_label_zh: false,
        label_zh: [],
    }
}

fn with_label_zh(tab: DocTab, label_zh: const u8[:]) -> DocTab {
    var out = tab;
    out.has_label_zh = label_zh.len > 0;
    out.label_zh = buf48(label_zh);
    out
}

fn tab_text(tab: const DocTab&, ui: const kui_ui::Ui&) -> const u8[:] {
    if tab.has_label_zh { return kui::tr(ui, tab.label, tab.label_zh); }
    tab.label
}

// Typed events emitted by `AgentCursors` (1:1 payloads with Rust `AgentCursorsEvent`).
enum AgentCursorsEvent {
    AcceptSuggestion { suggestion: DocSuggestion },
    RejectSuggestion { suggestion: DocSuggestion },
    AcceptAll { count: i64 },
    ResolveComment { comment: DocComment },
    ReplyComment { comment_id: u8[..48], text: u8[..128] },
    FollowChanged { has_agent: bool, agent_id: u8[..48] },
    TabChanged { tab_id: u8[..32] },
    RowAdded { row_count: i64 },
}

// --- Pure Text Splicing & Offset Shifting (`accept_suggestion`, 1:1 with Rust) ---

// Apply suggestion `id` into `blocks`, removing it from `suggestions` and shifting later
// sibling suggestion offsets on the same block.
fn accept_suggestion(
    blocks: const DocBlock[:],
    suggestions: const DocSuggestion[:],
    id: const u8[:],
) -> DocBlock[..16], DocSuggestion[..16] {
    var next_blocks: DocBlock[..16] = [];
    var next_sugs: DocSuggestion[..16] = [];

    var target_idx: i64 = -1;
    var si: i64 = 0;
    while si < suggestions.len {
        if bytes_eq(suggestions[si].id, id) {
            target_idx = si;
            break;
        }
        si += 1;
    }

    if target_idx < 0 {
        var bi0: i64 = 0;
        while bi0 < blocks.len && bi0 < MAX_BLOCKS {
            next_blocks.push(blocks[bi0]);
            bi0 += 1;
        }
        var si0: i64 = 0;
        while si0 < suggestions.len && si0 < MAX_SUGGESTIONS {
            next_sugs.push(suggestions[si0]);
            si0 += 1;
        }
        return next_blocks, next_sugs;
    }

    let target = suggestions[target_idx];
    let rem_chars = utf8_char_count(target.remove);
    let ins_chars = utf8_char_count(target.insert);
    let delta = ins_chars - rem_chars;

    var bi: i64 = 0;
    while bi < blocks.len && bi < MAX_BLOCKS {
        var blk = blocks[bi];
        if bytes_eq(blk.id, target.block_id) {
            let total_chars = utf8_char_count(blk.text);
            let start_c = clamp_i64(target.at, 0, total_chars);
            let end_c = clamp_i64(start_c + rem_chars, 0, total_chars);
            let start_b = utf8_byte_offset_for_char(blk.text, start_c);
            let end_b = utf8_byte_offset_for_char(blk.text, end_c);

            var updated: u8[..320] = [];
            if start_b > 0 {
                let p_n = utf8_clip(blk.text[0..start_b], 320);
                if p_n > 0 { updated.append(blk.text[0..p_n]); }
            }
            if target.insert.len > 0 && updated.len < 320 {
                let rem_cap = 320 - updated.len;
                let i_n = utf8_clip(target.insert, rem_cap);
                if i_n > 0 { updated.append(target.insert[0..i_n]); }
            }
            if end_b < blk.text.len && updated.len < 320 {
                let tail = blk.text[end_b..blk.text.len];
                let rem_cap = 320 - updated.len;
                let t_n = utf8_clip(tail, rem_cap);
                if t_n > 0 { updated.append(tail[0..t_n]); }
            }
            blk.text = updated;
            // Clear static translation once underlying source string has been spliced.
            blk.has_text_zh = false;
            blk.text_zh.resize(0);
        }
        next_blocks.push(blk);
        bi += 1;
    }

    var sj: i64 = 0;
    while sj < suggestions.len && next_sugs.len < MAX_SUGGESTIONS {
        if sj != target_idx {
            var cand = suggestions[sj];
            if bytes_eq(cand.block_id, target.block_id) && cand.at > target.at {
                cand.at = max(0, cand.at + delta);
            }
            next_sugs.push(cand);
        }
        sj += 1;
    }

    return next_blocks, next_sugs;
}

// --- Default Dataset Builders (1:1 with agent_cursors.rs) ---

fn default_agents() -> CursorAgent[..12] {
    var out: CursorAgent[..12] = [];
    out.push(
        cursor_agent_new("writer", "Writer")
            .with_name_zh("撰稿智能体")
            .with_provider("claude")
            .with_color(kui_ui::rgb(0xf28a2e))
            .with_cost(0.11),
    );
    out.push(
        cursor_agent_new("researcher", "Researcher")
            .with_name_zh("研究智能体")
            .with_provider("gemini")
            .with_color(kui_ui::rgb(0x4fb0fe))
            .with_cost(0.24),
    );
    out.push(
        cursor_agent_new("designer", "Designer")
            .with_name_zh("设计智能体")
            .with_provider("mistral")
            .with_color(kui_ui::rgb(0xa651f0))
            .with_cost(0.17),
    );
    out.push(
        cursor_agent_new("coder", "Coder")
            .with_name_zh("编码智能体")
            .with_provider("openai")
            .with_color(kui_ui::rgb(0x13b3a0))
            .with_cost(0.12),
    );
    out
}

fn default_doc_blocks() -> DocBlock[..16] {
    var out: DocBlock[..16] = [];
    out.push(
        doc_block_new("title", DocBlockKind.Title, "Pulse 2.0 – launch brief")
            .with_text_zh("Pulse 2.0 – 发布简报"),
    );
    out.push(
        doc_block_new(
            "why",
            DocBlockKind.Paragraph,
            "Teams lose about 40% of their week to status updates. Pulse turns that work into a short daily brief, so nobody has to write one.",
        ),
    );
    out.push(
        doc_block_new("hero", DocBlockKind.Image, "Monday morning brief preview")
            .with_image_layout(0.50, 3.45, ImageFloat.Left)
            .with_loading_shimmer(true),
    );
    out.push(
        doc_block_new(
            "hero-copy",
            DocBlockKind.Paragraph,
            "The hero is the brief itself: one calm screen a team lead reads on Monday morning. Short, current and written from the work, so the week starts without a status meeting.",
        )
        .with_text_zh("首屏即简报本身：团队负责人在周一清晨阅读的一屏清爽摘要，直接由项目进展生成，无需再开例会同步进度。"),
    );
    out.push(
        doc_block_new("rollout-head", DocBlockKind.Heading, "Rollout")
            .with_text_zh("上线排期"),
    );
    out.push(
        doc_block_new(
            "rollout-code",
            DocBlockKind.Code,
            "const rollout = {\n  waitlist: \"Nov 3\",\n  everyone: \"second week of November\",\n};",
        ),
    );
    out.push(
        doc_block_new(
            "launch-week",
            DocBlockKind.Paragraph,
            "Launch week: one short post, a demo video and an email to the waitlist.",
        )
        .with_text_zh("发布周计划：一篇精炼公告、一段演示视频，以及面向候补名单的邮件推送。"),
    );
    out.push(
        doc_block_new("ships-head", DocBlockKind.Heading, "What ships")
            .with_text_zh("本次交付"),
    );
    out.push(
        doc_block_new(
            "ship-1",
            DocBlockKind.Item,
            "Daily briefs for every project, written from the work itself",
        )
        .with_text_zh("每个项目自动生成每日简报，直接提炼自真实研发进展"),
    );
    out.push(
        doc_block_new(
            "ship-2",
            DocBlockKind.Item,
            "Nudges when a task has been quiet for too long",
        )
        .with_text_zh("当某项任务静默时间过长时自动发出温和提醒"),
    );
    out
}

fn default_table_rows() -> TableRow[..24] {
    var out: TableRow[..24] = [];
    out.push(table_row_4(
        table_cell_new("Deliverable").with_text_zh("交付项"),
        table_cell_new("Owner").with_text_zh("负责人"),
        table_cell_new("Status").with_text_zh("状态"),
        table_cell_new("Target").with_text_zh("目标日期"),
    ));
    out.push(table_row_4(
        table_cell_new("Daily project brief engine").with_text_zh("项目每日简报引擎"),
        table_cell_new("Coder").with_text_zh("编码智能体"),
        table_cell_new("Ready").with_text_zh("已就绪").with_tone(CellTone.Green),
        table_cell_new("Nov 3").with_text_zh("11月3日"),
    ));
    out.push(table_row_4(
        table_cell_new("Monday hero interactive preview").with_text_zh("周一首屏交互预览"),
        table_cell_new("Designer").with_text_zh("设计智能体"),
        table_cell_new("Resizing").with_text_zh("调优尺寸").with_tone(CellTone.Blue),
        table_cell_new("Nov 3").with_text_zh("11月3日"),
    ));
    out.push(table_row_4(
        table_cell_new("Waitlist & GA rollout post").with_text_zh("候补名单与全量公告"),
        table_cell_new("Researcher").with_text_zh("研究智能体"),
        table_cell_new("In review").with_text_zh("审校中").with_tone(CellTone.Amber),
        table_cell_new("Nov 10").with_text_zh("11月10日"),
    ));
    out
}

fn default_suggestions() -> DocSuggestion[..16] {
    var out: DocSuggestion[..16] = [];
    out.push(
        doc_suggestion_new("s-num", "researcher", "why", 11, "about 40%", "38%")
            .with_note(
                "Verified against the Q3 survey across 140 engineering teams.",
                "已与覆盖 140 支工程团队的 Q3 调研数据核对。",
            ),
    );
    out.push(
        doc_suggestion_new(
            "s-date",
            "coder",
            "rollout-code",
            52,
            "second week of November",
            "Nov 10",
        )
        .with_note(
            "Matches the launch calendar date format.",
            "与发布日历中的日期格式保持一致。",
        ),
    );
    out
}

fn default_comments() -> DocComment[..12] {
    var out: DocComment[..12] = [];
    out.push(
        doc_comment_new(
            "c-date",
            "coder",
            "rollout-code",
            0.02,
            272.0,
            "Should waitlist and everyone share one date format? I'd use \"Nov 3\" everywhere.",
        )
        .with_text_zh("waitlist 与 everyone 是否应统一日期格式？建议统一写成“Nov 3”风格。")
        .with_open(false),
    );
    out
}

fn default_cursors() -> AgentCursor[..12] {
    var out: AgentCursor[..12] = [];
    out.push(agent_cursor_new(
        "writer",
        live_cursor_new("title", 0.38, 24.0)
            .with_span(19, 5)
            .with_doing("Renaming", "打磨简报标题"),
    ));
    out.push(agent_cursor_new(
        "researcher",
        live_cursor_new("why", 0.24, 78.0)
            .with_span(11, 3)
            .with_doing("Fixing the number", "核准数据指标"),
    ));
    out.push(agent_cursor_new(
        "designer",
        live_cursor_new("hero", 0.26, 192.0)
            .with_image_point(ImageAnchor.Center)
            .with_doing("Looks right", "确认首屏预览"),
    ));
    out.push(agent_cursor_new(
        "coder",
        live_cursor_new("rollout-code", 0.48, 336.0)
            .with_suggestion("s-date", true)
            .with_doing("Fixing the date", "修正上线日期"),
    ));
    out
}

fn default_tabs() -> DocTab[..6] {
    var out: DocTab[..6] = [];
    out.push(doc_tab_new("doc", "Doc").with_label_zh("文档"));
    out.push(doc_tab_new("table", "Table").with_label_zh("表格"));
    out
}

// --- Gliding Pointer State & Spring Driver (1:1 with Rust `GlidingPointerState`) ---

struct GlidingPointerState {
    tx: f32 = 0.0,
    ty: f32 = 0.0,
    dimmed: bool = false,
    x: kui_ui::Slide = kui_ui::Slide {},
    y: kui_ui::Slide = kui_ui::Slide {},
    alpha: kui_ui::Slide = kui_ui::Slide {},
}

fn step_gliding_pointer(
    ui: kui_ui::Ui&,
    ptr_id: u64,
    tx: f32,
    ty: f32,
    glide_secs: f32,
    dimmed: bool,
    rm: bool,
) -> f32, f32, f32 {
    let xy_id = eid_key(ptr_id, "glide-xy");
    let a_id = eid_key(ptr_id, "glide-alpha");
    let init_alpha: f32 = if dimmed { 0.22 } else { 1.0 };

    var cur_x: f32 = tx;
    var cur_y: f32 = ty;
    var moving_xy = false;
    {
        let st .= ui.state_of(xy_id);
        if !st.initialized {
            st.initialized = true;
            st.float_val = tx;
            st.float_val2 = ty;
            st.primary_slide = kui_ui::slide_new(tx);
            st.secondary_slide = kui_ui::slide_new(ty);
        }
        if abs(st.float_val - tx) > 0.4 || abs(st.float_val2 - ty) > 0.4 {
            st.float_val = tx;
            st.float_val2 = ty;
            st.primary_slide.duration(tx, glide_secs, rm);
            st.secondary_slide.duration(ty, glide_secs, rm);
        }
        let vx, ax = st.primary_slide.value(rm);
        let vy, ay = st.secondary_slide.value(rm);
        cur_x = vx;
        cur_y = vy;
        moving_xy = ax || ay;
    }

    var cur_a: f32 = init_alpha;
    var moving_a = false;
    {
        let sta .= ui.state_of(a_id);
        if !sta.initialized {
            sta.initialized = true;
            sta.bool_val = dimmed;
            sta.primary_slide = kui_ui::slide_snappy(init_alpha);
        }
        if sta.bool_val != dimmed {
            sta.bool_val = dimmed;
            sta.primary_slide.duration(if dimmed { 0.22 } else { 1.0 }, 0.20, rm);
        }
        let va, aa = sta.primary_slide.value(rm);
        cur_a = kui_ui::clampf(va, 0.18, 1.0);
        moving_a = aa;
    }

    if moving_xy || moving_a {
        ui.request_animation_frame();
    }
    return cur_x, cur_y, cur_a;
}

// --- Main AgentCursors Component Struct ---

struct AgentCursors {
    initialized: bool = false,
    id_buf: u8[..64] = [],
    title_buf: u8[..96] = [],
    has_title_zh: bool = false,
    title_zh_buf: u8[..96] = [],
    agent_items: CursorAgent[..12] = [],
    block_items: DocBlock[..16] = [],
    table_row_items: TableRow[..24] = [],
    suggestion_items: DocSuggestion[..16] = [],
    comment_items: DocComment[..12] = [],
    cursor_items: AgentCursor[..12] = [],
    tab_items: DocTab[..6] = [],
    active_tab_buf: u8[..32] = [],
    has_following: bool = false,
    following_buf: u8[..48] = [],
    has_hovered_agent: bool = false,
    hovered_agent_buf: u8[..48] = [],
    has_open_suggestion: bool = false,
    open_suggestion_buf: u8[..48] = [],
    has_last_open_sug: bool = false,
    last_open_sug: DocSuggestion = DocSuggestion {},
    has_toast: bool = false,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    has_fixed_height: bool = false,
    fixed_height: f32 = 0.0,
    live_demo: bool = true,
    loading_flag: bool = false,
    empty_flag: bool = false,
    has_started_at: bool = false,
    started_at: f64 = 0.0,
    event_log: AgentCursorsEvent[..16] = [],
}

type State = AgentCursors;

fn id_str(ac: const AgentCursors&) -> const u8[:] {
    if ac.id_buf.len > 0 { return ac.id_buf; }
    "agent-cursors"
}

fn push_event(ac: AgentCursors&, ev: AgentCursorsEvent) {
    if ac.event_log.len >= MAX_EVENTS {
        var idx: i64 = 1;
        while idx < ac.event_log.len {
            ac.event_log[idx - 1] = ac.event_log[idx];
            idx += 1;
        }
        ac.event_log[ac.event_log.len - 1] = ev;
        return;
    }
    ac.event_log.push(ev);
}

fn show_toast(ac: AgentCursors&, msg: const u8[:]) {
    ac.has_toast = true;
    ac.toast_msg = buf96(msg);
    ac.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn init_agent_cursors(ac: AgentCursors&, id: const u8[:]) {
    let clean_id: const u8[:] = if id.len > 0 { id } else { "agent-cursors" };
    ac.initialized = true;
    ac.id_buf = buf64(clean_id);
    ac.title_buf = buf96("Product / Launches");
    ac.has_title_zh = true;
    ac.title_zh_buf = buf96("产品 / 发布简报");
    ac.agent_items = default_agents();
    ac.block_items = default_doc_blocks();
    ac.table_row_items = default_table_rows();
    ac.suggestion_items = default_suggestions();
    ac.comment_items = default_comments();
    ac.cursor_items = default_cursors();
    ac.tab_items = default_tabs();
    ac.active_tab_buf = buf32("doc");
    ac.has_following = false;
    ac.following_buf.resize(0);
    ac.has_hovered_agent = false;
    ac.hovered_agent_buf.resize(0);
    ac.has_open_suggestion = false;
    ac.open_suggestion_buf.resize(0);
    ac.has_last_open_sug = false;
    ac.last_open_sug = DocSuggestion {};
    ac.has_toast = false;
    ac.toast_msg.resize(0);
    ac.toast_timer = kui::ProToastTimer {};
    ac.has_fixed_height = false;
    ac.fixed_height = 0.0;
    ac.live_demo = true;
    ac.loading_flag = false;
    ac.empty_flag = false;
    ac.has_started_at = true;
    ac.started_at = kui_ui::now_secs();
    ac.event_log.resize(0);
}

fn ensure_init(ac: AgentCursors&) {
    if !ac.initialized {
        let sid: const u8[:] = if ac.id_buf.len > 0 { ac.id_buf } else { "agent-cursors" };
        init_agent_cursors(ac, sid);
    }
}

// --- Public Constructor & Builders (1:1 Rust Parity) ---

fn new(id: const u8[:] = "agent-cursors") -> AgentCursors {
    var out = AgentCursors {};
    init_agent_cursors(out, id);
    out
}

fn with_title(ac: AgentCursors, title: const u8[:]) -> AgentCursors {
    var out = ac;
    out.title_buf = buf96(title);
    out.has_title_zh = false;
    out.title_zh_buf.resize(0);
    out
}

fn with_title_zh(ac: AgentCursors, title_zh: const u8[:]) -> AgentCursors {
    var out = ac;
    out.has_title_zh = title_zh.len > 0;
    out.title_zh_buf = buf96(title_zh);
    out
}

fn with_agents(ac: AgentCursors, items: const CursorAgent[:]) -> AgentCursors {
    var out = ac;
    out.agent_items.resize(0);
    var idx: i64 = 0;
    while idx < items.len && idx < MAX_AGENTS {
        out.agent_items.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_blocks(ac: AgentCursors, items: const DocBlock[:]) -> AgentCursors {
    var out = ac;
    out.block_items.resize(0);
    var idx: i64 = 0;
    while idx < items.len && idx < MAX_BLOCKS {
        out.block_items.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_table_rows(ac: AgentCursors, items: const TableRow[:]) -> AgentCursors {
    var out = ac;
    out.table_row_items.resize(0);
    var idx: i64 = 0;
    while idx < items.len && idx < MAX_TABLE_ROWS {
        out.table_row_items.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_suggestions(ac: AgentCursors, items: const DocSuggestion[:]) -> AgentCursors {
    var out = ac;
    out.suggestion_items.resize(0);
    var idx: i64 = 0;
    while idx < items.len && idx < MAX_SUGGESTIONS {
        out.suggestion_items.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_comments(ac: AgentCursors, items: const DocComment[:]) -> AgentCursors {
    var out = ac;
    out.comment_items.resize(0);
    var idx: i64 = 0;
    while idx < items.len && idx < MAX_COMMENTS {
        out.comment_items.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_cursors(ac: AgentCursors, items: const AgentCursor[:]) -> AgentCursors {
    var out = ac;
    out.cursor_items.resize(0);
    var idx: i64 = 0;
    while idx < items.len && idx < MAX_CURSORS {
        out.cursor_items.push(items[idx]);
        idx += 1;
    }
    // Matches Rust: supplying explicit cursors disables automatic demo cycling.
    out.live_demo = false;
    out
}

fn with_tabs(ac: AgentCursors, items: const DocTab[:]) -> AgentCursors {
    var out = ac;
    out.tab_items.resize(0);
    var idx: i64 = 0;
    while idx < items.len && idx < MAX_TABS {
        out.tab_items.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_active_tab(ac: AgentCursors, tab: const u8[:]) -> AgentCursors {
    var out = ac;
    out.active_tab_buf = buf32(tab);
    out
}

fn with_following(ac: AgentCursors, agent_id: const u8[:], is_some: bool = true) -> AgentCursors {
    var out = ac;
    if is_some && agent_id.len > 0 {
        out.has_following = true;
        out.following_buf = buf48(agent_id);
    } else {
        out.has_following = false;
        out.following_buf.resize(0);
    }
    out
}

fn with_height(ac: AgentCursors, height: f32) -> AgentCursors {
    var out = ac;
    out.has_fixed_height = true;
    out.fixed_height = max(260.0, height);
    out
}

fn with_live_demo(ac: AgentCursors, live: bool) -> AgentCursors {
    var out = ac;
    out.live_demo = live;
    out
}

fn with_loading(ac: AgentCursors, flag: bool) -> AgentCursors {
    var out = ac;
    out.loading_flag = flag;
    out
}

fn with_empty(ac: AgentCursors, flag: bool) -> AgentCursors {
    var out = ac;
    out.empty_flag = flag;
    out
}

// --- Public Queries & Mutations (1:1 Rust Parity) ---

fn blocks(ac: const AgentCursors&) -> const DocBlock[:] { ac.block_items }
fn table_rows(ac: const AgentCursors&) -> const TableRow[:] { ac.table_row_items }
fn suggestions(ac: const AgentCursors&) -> const DocSuggestion[:] { ac.suggestion_items }
fn comments(ac: const AgentCursors&) -> const DocComment[:] { ac.comment_items }
fn agents(ac: const AgentCursors&) -> const CursorAgent[:] { ac.agent_items }
fn cursors(ac: const AgentCursors&) -> const AgentCursor[:] { ac.cursor_items }
fn tabs(ac: const AgentCursors&) -> const DocTab[:] { ac.tab_items }
fn active_tab(ac: const AgentCursors&) -> const u8[:] { ac.active_tab_buf }
fn loading(ac: const AgentCursors&) -> bool { ac.loading_flag }
fn empty(ac: const AgentCursors&) -> bool { ac.empty_flag }
fn events(ac: const AgentCursors&) -> const AgentCursorsEvent[:] { ac.event_log }
fn toast_message(ac: const AgentCursors&) -> const u8[:] { ac.toast_msg }

fn clear_events(ac: AgentCursors&) {
    ac.event_log.resize(0);
}

fn following(ac: const AgentCursors&) -> const u8[:], bool {
    if ac.has_following { return ac.following_buf, true; }
    return "", false;
}

fn is_following(ac: const AgentCursors&, agent_id: const u8[:]) -> bool {
    ac.has_following && bytes_eq(ac.following_buf, agent_id)
}

fn set_loading(ac: AgentCursors&, flag: bool) {
    ac.loading_flag = flag;
}

fn set_empty(ac: AgentCursors&, flag: bool) {
    ac.empty_flag = flag;
}

fn toggle_follow(ac: AgentCursors&, agent_id: const u8[:]) {
    if ac.has_following && bytes_eq(ac.following_buf, agent_id) {
        ac.has_following = false;
        ac.following_buf.resize(0);
    } else {
        ac.has_following = true;
        ac.following_buf = buf48(agent_id);
    }
    ac.push_event(AgentCursorsEvent.FollowChanged {
        has_agent: ac.has_following,
        agent_id: ac.following_buf,
    });
}

fn set_active_tab(ac: AgentCursors&, tab_id: const u8[:]) -> bool {
    if bytes_eq(ac.active_tab_buf, tab_id) { return false; }
    ac.active_tab_buf = buf32(tab_id);
    ac.push_event(AgentCursorsEvent.TabChanged { tab_id: ac.active_tab_buf });
    true
}

fn accept_one(ac: AgentCursors&, suggestion_id: const u8[:], zh: bool = false) -> bool {
    var found_idx: i64 = -1;
    var idx: i64 = 0;
    while idx < ac.suggestion_items.len {
        if bytes_eq(ac.suggestion_items[idx].id, suggestion_id) {
            found_idx = idx;
            break;
        }
        idx += 1;
    }
    if found_idx < 0 { return false; }

    let found = ac.suggestion_items[found_idx];
    ac.has_last_open_sug = true;
    ac.last_open_sug = found;
    let next_blocks, next_sugs = accept_suggestion(ac.block_items, ac.suggestion_items, suggestion_id);
    ac.block_items = next_blocks;
    ac.suggestion_items = next_sugs;
    if ac.has_open_suggestion && bytes_eq(ac.open_suggestion_buf, suggestion_id) {
        ac.has_open_suggestion = false;
        ac.open_suggestion_buf.resize(0);
    }
    let is_zh = zh || kui::ui_language() == kui::UiLanguage.Chinese;
    ac.show_toast(if is_zh { "已采纳修改建议" } else { "Suggestion accepted" });
    ac.push_event(AgentCursorsEvent.AcceptSuggestion { suggestion: found });
    true
}

fn reject_one(ac: AgentCursors&, suggestion_id: const u8[:]) -> bool {
    var found_idx: i64 = -1;
    var idx: i64 = 0;
    while idx < ac.suggestion_items.len {
        if bytes_eq(ac.suggestion_items[idx].id, suggestion_id) {
            found_idx = idx;
            break;
        }
        idx += 1;
    }
    if found_idx < 0 { return false; }

    let removed = ac.suggestion_items[found_idx];
    var shift_i = found_idx;
    while shift_i + 1 < ac.suggestion_items.len {
        ac.suggestion_items[shift_i] = ac.suggestion_items[shift_i + 1];
        shift_i += 1;
    }
    ac.suggestion_items.resize(ac.suggestion_items.len - 1);
    ac.has_last_open_sug = true;
    ac.last_open_sug = removed;
    if ac.has_open_suggestion && bytes_eq(ac.open_suggestion_buf, suggestion_id) {
        ac.has_open_suggestion = false;
        ac.open_suggestion_buf.resize(0);
    }
    ac.push_event(AgentCursorsEvent.RejectSuggestion { suggestion: removed });
    true
}

fn accept_all(ac: AgentCursors&, zh: bool = false) -> i64 {
    let count = ac.suggestion_items.len;
    if count == 0 { return 0; }
    while ac.suggestion_items.len > 0 {
        let sid = ac.suggestion_items[0].id;
        let nb, ns = accept_suggestion(ac.block_items, ac.suggestion_items, sid);
        ac.block_items = nb;
        ac.suggestion_items = ns;
    }
    ac.has_open_suggestion = false;
    ac.open_suggestion_buf.resize(0);
    let is_zh = zh || kui::ui_language() == kui::UiLanguage.Chinese;
    let msg = if is_zh {
        buf96(str(count, " 处建议已全部采纳"))
    } else {
        buf96(str(count, " suggestions accepted"))
    };
    ac.show_toast(msg);
    ac.push_event(AgentCursorsEvent.AcceptAll { count: count });
    count
}

fn resolve_comment(ac: AgentCursors&, comment_id: const u8[:], zh: bool = false) -> bool {
    var found_idx: i64 = -1;
    var idx: i64 = 0;
    while idx < ac.comment_items.len {
        if bytes_eq(ac.comment_items[idx].id, comment_id) {
            found_idx = idx;
            break;
        }
        idx += 1;
    }
    if found_idx < 0 { return false; }

    var removed = ac.comment_items[found_idx];
    removed.resolved = true;
    removed.open = false;
    var shift_i = found_idx;
    while shift_i + 1 < ac.comment_items.len {
        ac.comment_items[shift_i] = ac.comment_items[shift_i + 1];
        shift_i += 1;
    }
    ac.comment_items.resize(ac.comment_items.len - 1);
    let is_zh = zh || kui::ui_language() == kui::UiLanguage.Chinese;
    ac.show_toast(if is_zh { "评论已标记已解决" } else { "Comment resolved" });
    ac.push_event(AgentCursorsEvent.ResolveComment { comment: removed });
    true
}

fn reply_comment(ac: AgentCursors&, comment_id: const u8[:], reply_text: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < ac.comment_items.len {
        if bytes_eq(ac.comment_items[idx].id, comment_id) {
            if ac.comment_items[idx].replies.len < MAX_REPLIES {
                ac.comment_items[idx].replies.push(CommentReply { text: buf128(reply_text) });
            }
            ac.push_event(AgentCursorsEvent.ReplyComment {
                comment_id: buf48(comment_id),
                text: buf128(reply_text),
            });
            return true;
        }
        idx += 1;
    }
    false
}

fn set_comment_open(ac: AgentCursors&, comment_id: const u8[:], open_flag: bool) -> bool {
    var idx: i64 = 0;
    while idx < ac.comment_items.len {
        if bytes_eq(ac.comment_items[idx].id, comment_id) {
            ac.comment_items[idx].open = open_flag;
            return true;
        }
        idx += 1;
    }
    false
}

fn add_deliverable(ac: AgentCursors&) -> i64 {
    if ac.table_row_items.len >= MAX_TABLE_ROWS {
        return ac.table_row_items.len;
    }
    let idx = ac.table_row_items.len;
    ac.table_row_items.push(table_row_4(
        table_cell_new(str("Launch checklist #", idx)).with_text_zh(str("发布核对项 #", idx)),
        table_cell_new("Writer").with_text_zh("撰稿智能体"),
        table_cell_new("Drafting").with_text_zh("起草中").with_tone(CellTone.Blue),
        table_cell_new("Nov 10").with_text_zh("11月10日"),
    ));
    let total = ac.table_row_items.len;
    ac.push_event(AgentCursorsEvent.RowAdded { row_count: total });
    total
}

// --- Lookup & Visual Chrome Helpers ---

fn find_agent_idx(agents: const CursorAgent[:], aid: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < agents.len {
        if bytes_eq(agents[idx].id, aid) { return idx; }
        idx += 1;
    }
    -1
}

fn resolve_agent_color(agents: const CursorAgent[:], aid: const u8[:], p: kui::ProPalette) -> kgpui::Hsla {
    let idx = find_agent_idx(agents, aid);
    if idx >= 0 && agents[idx].has_color {
        return agents[idx].color;
    }
    if p.dark { return kui_ui::rgb(0xe4e4e7); }
    kui_ui::rgb(0x1f1f22)
}

fn border_b(el: kui_ui::El, width_px: f32) -> kui_ui::El {
    el.ui.nodes[el.idx].style.border_widths.bottom = width_px;
    el
}

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn strike_text(
    ui: kui_ui::Ui&,
    content: const u8[:],
    size_px: f32,
    lh_px: f32,
    color: kgpui::Hsla,
    medium: bool,
    mono: bool,
) -> kui_ui::El {
    var txt = kui_ui::text_el(ui, content)
        .text_size(size_px)
        .line_height(lh_px)
        .text_color(color)
        .whitespace_nowrap();
    if medium { txt = txt.font_medium(); }
    if mono { txt = txt.font_mono(); }
    let line_y = lh_px * 0.5;
    let line_h: f32 = if size_px >= 18.0 { 1.5 } else { 1.0 };
    kui_ui::div(ui)
        .relative()
        .flex_row()
        .items_center()
        .child(txt)
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .top(line_y)
                .w_pct(1.0)
                .h(line_h)
                .bg(color.opacity(0.85)),
        )
}

fn build_tactile_btn(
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
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let down = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_spring_f32(ui, eid_key(eid, "sel"), if selected { 1.0 } else { 0.0 }, 0.20);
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
    let dip: f32 = if rm { 0.0 } else { 0.75 * down };
    btn.child(
        kui_ui::div(ui)
            .relative()
            .top(dip)
            .w_full()
            .h_full()
            .flex_row()
            .items_center()
            .justify_center()
            .child(content),
    )
}

fn build_action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    height_px: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let small = height_px <= 29.0;
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let isz: f32 = if small { 13.0 } else { 14.0 };
    let rest_bg = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_bg = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var row = kui_ui::div(ui)
        .h(height_px)
        .px_pad(pad_x)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        row = row.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    row = row.child(
        kui_ui::text_el(ui, label)
            .text_size(fs)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap(),
    );
    build_tactile_btn(ui, eid, label, 7.0, rest_bg, hov_bg, bc, bc, false, row, p, rm)
        .h(height_px)
        .flex_none()
}

fn render_agent_mark(
    ui: kui_ui::Ui&,
    agent: CursorAgent,
    side: f32,
    p: kui::ProPalette,
    mono_fg: kgpui::Hsla,
) -> kui_ui::El {
    let col = if agent.has_color { agent.color } else { p.blue };
    let art_side = max(11.0, round(side * 0.88));
    if agent.has_provider && agent.provider.len > 0 {
        let art = kui::pro_app_artwork(agent.provider);
        if art.len > 0 {
            return kui_ui::svg_el(ui, art, art_side, 24.0, mono_fg);
        }
        let bm, ok = kui::infer_app_brand(agent.provider);
        if ok {
            return kui::brand_mark_el(ui, bm, art_side, mono_fg);
        }
    }
    kui::agent_avatar(ui, agent.id, side, col, true)
}

fn avatar_arc_canvas(ui: kui_ui::Ui&, col: kgpui::Hsla, start_a: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let sweep = TAU * 0.72;
    pb.add_arc(13.0, 13.0, 12.0, start_a, start_a + sweep, 20);
    pb.stroke_into(dl, 1.5, col, false);
    kui_ui::canvas_el(ui, 26.0, 26.0, dl.vertices)
}

// --- Gliding Pointer Renderer (Real Slide x/y/alpha Springs + Exact Rust SVG & Glow Pill) ---

fn render_gliding_pointer(
    ui: kui_ui::Ui&,
    ptr_id: u64,
    target_x: f32,
    target_y: f32,
    glide_secs: f32,
    dimmed: bool,
    typing: bool,
    free_handle: bool,
    caret_blink_on: bool,
    accent: kgpui::Hsla,
    name: const u8[:],
    cost_tag: const u8[:],
    doing: const u8[:],
    clickable: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let cur_x, cur_y, ptr_alpha = step_gliding_pointer(ui, ptr_id, target_x, target_y, glide_secs, dimmed, rm);

    let flag_bg = if p.dark { kui_ui::rgb(0xeaeaef).opacity(0.95) } else { kui_ui::rgb(0x1c1c20).opacity(0.95) };
    let flag_ink = if p.dark { kui_ui::rgb(0x16161a) } else { kui_ui::rgb(0xf4f4f6) };
    let flag_muted = if p.dark { kui_ui::rgb(0x56565e) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.62) };
    let flag_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.55) } else { kgpui::hsla(0.0, 0.0, 1.0, 0.11) };
    let caret_ink = if p.dark { kui_ui::rgb(0xf4f4f5) } else { kui_ui::rgb(0x18181b) };

    let arrow_svg: const u8[:] = if p.dark { CURSOR_ARROW_DARK_SVG } else { CURSOR_ARROW_LIGHT_SVG };
    let arrow_el = kui_ui::svg_el(ui, arrow_svg, 16.0, 18.0, kui_ui::rgb(0x18181b));

    // Horizontal 90-deg gradient edge bar (bg_gradient_angle = 0.0 -> 90 deg in engine/layout.k).
    let edge_bar = kui_ui::div(ui)
        .w_full()
        .h(1.5)
        .bg_gradient(accent.opacity(0.70), p.blue.opacity(0.55), 0.0);

    let show_caret = !free_handle && (typing || caret_blink_on);
    let arrow_left: f32 = if free_handle { -2.0 } else { -1.0 };
    let arrow_top: f32 = if free_handle { -1.0 } else { 11.0 };
    let flag_top: f32 = if free_handle { 12.0 } else { 23.0 };
    let flag_left: f32 = if free_handle { 10.0 } else { 12.0 };

    var name_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, name)
                .text_size(11.5)
                .font_semibold()
                .text_color(flag_ink)
                .whitespace_nowrap(),
        );
    if cost_tag.len > 0 {
        name_row = name_row.child(
            kui_ui::text_el(ui, cost_tag)
                .text_size(11.0)
                .font_medium()
                .text_color(flag_muted)
                .whitespace_nowrap(),
        );
    }

    var pill_col = kui_ui::div(ui)
        .px_pad(9.0)
        .py_pad(4.5)
        .flex_col()
        .gap(1.0)
        .child(name_row);
    if !dimmed && doing.len > 0 {
        pill_col = pill_col.child(
            kui_ui::text_el(ui, doing)
                .text_size(11.0)
                .text_color(flag_muted)
                .whitespace_nowrap(),
        );
    }

    let glow_shadow = if p.dark {
        kui_ui::box_shadow(accent.opacity(0.28), kui_ui::point(0.0, 5.0), 12.0, -1.0)
    } else {
        kui_ui::box_shadow(accent.opacity(0.24), kui_ui::point(0.0, 5.0), 12.0, -1.0)
    };
    let depth_shadow = if p.dark {
        kui_ui::box_shadow(kgpui::black().opacity(0.36), kui_ui::point(0.0, 2.0), 6.0, 0.0)
    } else {
        kui_ui::box_shadow(kgpui::black().opacity(0.18), kui_ui::point(0.0, 3.0), 8.0, 0.0)
    };

    var pill_inner = kui_ui::div(ui)
        .rounded(8.0)
        .overflow_hidden()
        .bg(flag_bg)
        .border_1()
        .border_color(flag_border)
        .shadow(glow_shadow)
        .flex_col()
        .child(pill_col)
        .child(edge_bar);

    var pill_wrap = kui_ui::div(ui)
        .id_u64(eid_key(ptr_id, "pill"))
        .absolute()
        .left(flag_left)
        .top(flag_top)
        .rounded(8.0)
        .shadow(depth_shadow)
        .child(pill_inner);

    if clickable {
        pill_wrap = pill_wrap
            .role(kgpui::Role.Button)
            .aria_label(name)
            .tab_index(0)
            .cursor_pointer()
            .focus_ring(p.focus);
    }

    // Outer anchor sits at exact spring-interpolated (cur_x, cur_y) with 0x0 footprint so
    // it never steals clicks from underlying chips/comments.
    var wrap = kui_ui::div(ui)
        .id_u64(ptr_id)
        .absolute()
        .left(cur_x)
        .top(cur_y)
        .opacity(ptr_alpha);

    if !free_handle {
        wrap = wrap.child(
            kui_ui::div(ui)
                .absolute()
                .left(-0.5)
                .top(0.0)
                .w(1.6)
                .h(17.0)
                .rounded(1.0)
                .bg(caret_ink.opacity(if show_caret { 0.92 } else { 0.0 })),
        );
    }

    wrap
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(arrow_left)
                .top(arrow_top)
                .child(arrow_el),
        )
        .child(pill_wrap)
}

// --- Cursor Coordinate Simulation (1:1 with Rust `compute_cursor_xy`) ---

fn compute_cursor_xy(
    live_demo: bool,
    agent_id: const u8[:],
    cur: LiveCursor,
    phase_slot: i64,
    typed_step: i64,
    hero_w: f32,
    hero_h: f32,
) -> f32, f32, f32 {
    if !live_demo {
        return 40.0 + cur.x_ratio * 580.0, cur.y_px, 0.48;
    }
    if bytes_eq(agent_id, "designer") {
        let s = phase_slot % 3;
        if s == 0 { return 40.0 + hero_w * 0.52, 138.0 + hero_h * 0.56, 0.46; }
        if s == 1 { return 40.0 + hero_w * 0.58, 138.0 + hero_h * 0.60, 0.46; }
        return 40.0 + hero_w * 0.48, 138.0 + hero_h * 0.54, 0.46;
    }
    if bytes_eq(agent_id, "coder") {
        let n = clamp_i64(typed_step % 11, 2, 6) as f32;
        return 292.0 + n * 7.0, 336.0, 0.14;
    }
    if bytes_eq(agent_id, "researcher") {
        let s = phase_slot % 3;
        if s == 0 { return 164.0, 78.0, 0.54; }
        if s == 1 { return 178.0, 78.0, 0.54; }
        return 156.0, 78.0, 0.54;
    }
    if bytes_eq(agent_id, "writer") {
        let s = phase_slot % 3;
        if s == 0 { return 258.0, 24.0, 0.56; }
        if s == 1 { return 272.0, 24.0, 0.56; }
        return 250.0, 24.0, 0.56;
    }
    return 40.0 + cur.x_ratio * 580.0, cur.y_px, 0.48;
}

// --- Pre-Render Pointer & Keyboard Interaction Pass (Zero Stale-Frame Mutations) ---

fn handle_interactions(ac: AgentCursors&, ui: kui_ui::Ui&, base: u64) {
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let key_activate = ui.key_pressed_named("Return")
        || ui.key_pressed_named("Enter")
        || ui.key_pressed_named("Space")
        || ui.key_pressed_named(" ");

    // 1. Top view tabs (click + Return/Space + ArrowLeft/ArrowRight)
    var focused_tab_idx: i64 = -1;
    var ti: i64 = 0;
    while ti < ac.tab_items.len {
        let tid = tab_eid(base, ac.tab_items[ti].id);
        if ui.is_focused(tid) { focused_tab_idx = ti; }
        if ui.was_clicked(tid) || (key_activate && ui.is_focused(tid)) {
            let _ = ac.set_active_tab(ac.tab_items[ti].id);
        }
        ti += 1;
    }
    if focused_tab_idx >= 0 && ac.tab_items.len > 1 {
        if ui.key_pressed_named("ArrowRight") {
            let nxt = (focused_tab_idx + 1) % ac.tab_items.len;
            let _ = ac.set_active_tab(ac.tab_items[nxt].id);
            ui.set_focus(tab_eid(base, ac.tab_items[nxt].id), true);
        } else if ui.key_pressed_named("ArrowLeft") {
            let prv = (focused_tab_idx + ac.tab_items.len - 1) % ac.tab_items.len;
            let _ = ac.set_active_tab(ac.tab_items[prv].id);
            ui.set_focus(tab_eid(base, ac.tab_items[prv].id), true);
        }
    }

    // 2. Header agent avatars (hover tooltip + click/keyboard follow toggle)
    var next_hov_idx: i64 = -1;
    var ai: i64 = 0;
    while ai < ac.agent_items.len {
        let aid = ac.agent_items[ai].id;
        let fid = face_eid(base, aid);
        let fb = ui.bounds_of(fid);
        let is_hov = ui.is_hovered(fid)
            || (fb.size.width > 1.0 && fb.size.height > 1.0 && fb.contains(ui.mouse_pos));
        if is_hov { next_hov_idx = ai; }
        if ui.was_clicked(fid) || (key_activate && ui.is_focused(fid)) {
            ac.toggle_follow(aid);
        }
        ai += 1;
    }
    if next_hov_idx >= 0 {
        ac.has_hovered_agent = true;
        ac.hovered_agent_buf = ac.agent_items[next_hov_idx].id;
    } else {
        ac.has_hovered_agent = false;
        ac.hovered_agent_buf.resize(0);
    }

    // 3. Header `Accept all` button
    let acc_all_id = accept_all_eid(base);
    if ac.suggestion_items.len > 0 && (ui.was_clicked(acc_all_id) || (key_activate && ui.is_focused(acc_all_id))) {
        let _ = ac.accept_all(zh);
    }

    // 4. Empty state restore button
    let restore_id = restore_doc_eid(base);
    if ui.was_clicked(restore_id) || (key_activate && ui.is_focused(restore_id)) {
        ac.empty_flag = false;
        if ac.block_items.len == 0 {
            ac.block_items = default_doc_blocks();
            ac.suggestion_items = default_suggestions();
            ac.comment_items = default_comments();
        }
        if ac.table_row_items.len == 0 {
            ac.table_row_items = default_table_rows();
        }
    }

    if ac.loading_flag || ac.empty_flag {
        return;
    }

    // 5. Table stage actions
    if bytes_eq(ac.active_tab_buf, "table") {
        let add_id = add_table_row_eid(base);
        if ui.was_clicked(add_id) || (key_activate && ui.is_focused(add_id)) {
            let _ = ac.add_deliverable();
        }
        return;
    }

    // 6. Document stage: suggestion review popover buttons (handle before chips/Escape)
    if ac.has_open_suggestion {
        let close_id = sug_pop_close_eid(base);
        let rej_id = sug_reject_eid(base);
        let acc_id = sug_accept_eid(base);
        let open_sid = ac.open_suggestion_buf;
        if ui.was_clicked(close_id) || (key_activate && ui.is_focused(close_id)) {
            ac.has_open_suggestion = false;
            ac.open_suggestion_buf.resize(0);
        } else if ui.was_clicked(rej_id) || (key_activate && ui.is_focused(rej_id)) {
            let _ = ac.reject_one(open_sid);
        } else if ui.was_clicked(acc_id) || (key_activate && ui.is_focused(acc_id)) {
            let _ = ac.accept_one(open_sid, zh);
        }
    }

    // 7. Inline suggestion chips
    var si: i64 = 0;
    while si < ac.suggestion_items.len {
        let sug = ac.suggestion_items[si];
        let sid_el = sug_eid(base, sug.id);
        if ui.was_clicked(sid_el) || (key_activate && ui.is_focused(sid_el)) {
            if ac.has_open_suggestion && bytes_eq(ac.open_suggestion_buf, sug.id) {
                ac.has_open_suggestion = false;
                ac.open_suggestion_buf.resize(0);
            } else {
                ac.has_last_open_sug = true;
                ac.last_open_sug = sug;
                ac.has_open_suggestion = true;
                ac.open_suggestion_buf = sug.id;
            }
            break;
        }
        si += 1;
    }

    // 8. Margin comment pins, collapse, quick reply, and resolve
    var resolve_cid: u8[..48] = [];
    var ci: i64 = 0;
    while ci < ac.comment_items.len {
        if !ac.comment_items[ci].resolved {
            let cid = ac.comment_items[ci].id;
            let pin_id = cmt_pin_eid(base, cid);
            let fold_id = cmt_fold_eid(base, cid);
            let reply_id = cmt_reply_eid(base, cid);
            let res_id = cmt_res_eid(base, cid);
            if !ac.comment_items[ci].open && (ui.was_clicked(pin_id) || (key_activate && ui.is_focused(pin_id))) {
                ac.comment_items[ci].open = true;
            } else if ac.comment_items[ci].open && (ui.was_clicked(fold_id) || (key_activate && ui.is_focused(fold_id))) {
                ac.comment_items[ci].open = false;
            } else if ac.comment_items[ci].open && (ui.was_clicked(reply_id) || (key_activate && ui.is_focused(reply_id))) {
                let rtxt: const u8[:] = if zh { "统一采用 \"Nov 3\" 格式" } else { "Use \"Nov 3\" everywhere" };
                let _ = ac.reply_comment(cid, rtxt);
            } else if ac.comment_items[ci].open && (ui.was_clicked(res_id) || (key_activate && ui.is_focused(res_id))) {
                resolve_cid = cid;
            }
        }
        ci += 1;
    }
    if resolve_cid.len > 0 {
        let _ = ac.resolve_comment(resolve_cid, zh);
    }

    // 9. Gliding pointer pill clicks (exact Rust priority: comment -> suggestion -> toggle_follow)
    var pi: i64 = 0;
    while pi < ac.cursor_items.len {
        let aid = ac.cursor_items[pi].agent_id;
        let pill_id = ptr_pill_eid(base, aid);
        if ui.was_clicked(pill_id) || (key_activate && ui.is_focused(pill_id)) {
            var matched_cmt: i64 = -1;
            var cj: i64 = 0;
            while cj < ac.comment_items.len {
                if !ac.comment_items[cj].resolved && bytes_eq(ac.comment_items[cj].agent, aid) {
                    matched_cmt = cj;
                    break;
                }
                cj += 1;
            }
            if matched_cmt >= 0 {
                ac.comment_items[matched_cmt].open = !ac.comment_items[matched_cmt].open;
            } else {
                var matched_sug: i64 = -1;
                var sj: i64 = 0;
                while sj < ac.suggestion_items.len {
                    if bytes_eq(ac.suggestion_items[sj].agent, aid) {
                        matched_sug = sj;
                        break;
                    }
                    sj += 1;
                }
                if matched_sug >= 0 {
                    let s_item = ac.suggestion_items[matched_sug];
                    if ac.has_open_suggestion && bytes_eq(ac.open_suggestion_buf, s_item.id) {
                        ac.has_open_suggestion = false;
                        ac.open_suggestion_buf.resize(0);
                    } else {
                        ac.has_last_open_sug = true;
                        ac.last_open_sug = s_item;
                        ac.has_open_suggestion = true;
                        ac.open_suggestion_buf = s_item.id;
                    }
                } else {
                    ac.toggle_follow(aid);
                }
            }
            break;
        }
        pi += 1;
    }

    // 10. Escape dismisses open suggestion popover (or open margin comment card)
    if ui.key_pressed_named("Escape") {
        if ac.has_open_suggestion {
            ac.has_open_suggestion = false;
            ac.open_suggestion_buf.resize(0);
        } else {
            var ck: i64 = 0;
            while ck < ac.comment_items.len {
                if ac.comment_items[ck].open {
                    ac.comment_items[ck].open = false;
                }
                ck += 1;
            }
        }
    }
}

// --- Extracted Loop-Bearing Sub-Builders (libtcc -O2 safe: dynamic slices + `while`) ---

fn build_tabs_bar(
    ui: kui_ui::Ui&,
    base: u64,
    tab_slice: const DocTab[:],
    active_tab_id: const u8[:],
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let track_id = tabs_track_eid(base);
    var active_eid = if tab_slice.len > 0 { tab_eid(base, tab_slice[0].id) } else { 0 };
    var scan: i64 = 0;
    while scan < tab_slice.len {
        if bytes_eq(tab_slice[scan].id, active_tab_id) {
            active_eid = tab_eid(base, tab_slice[scan].id);
            break;
        }
        scan += 1;
    }

    var tabs_track = kui_ui::div(ui)
        .id_u64(track_id)
        .role(kgpui::Role.TabList)
        .aria_label(kui::tr(ui, "Views", "视图"))
        .h(32.0)
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .border_1()
        .border_color(p.line_soft)
        .relative()
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            track_id,
            active_eid,
            6.0,
            card_bg,
            p.line_strong,
            !p.dark,
        ));

    var idx: i64 = 0;
    while idx < tab_slice.len {
        let tab = tab_slice[idx];
        let is_sel = bytes_eq(active_tab_id, tab.id);
        let tid = tab_eid(base, tab.id);
        let lbl = tab_text(tab, ui);
        let is_hov = ui.is_hovered(tid);
        tabs_track = tabs_track.child(
            kui_ui::div(ui)
                .id_u64(tid)
                .role(kgpui::Role.Tab)
                .aria_label(lbl)
                .selected(is_sel)
                .tab_index(if is_sel { 0 } else { -1 })
                .relative()
                .h(28.0)
                .px_pad(12.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, lbl)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(if is_sel || is_hov { p.ink } else { p.muted })
                        .whitespace_nowrap(),
                ),
        );
        idx += 1;
    }

    kui_ui::div(ui).mb(6.0).flex_row().items_center().child(tabs_track)
}

fn find_cursor_doing(
    cursor_slice: const AgentCursor[:],
    aid: const u8[:],
    ui: const kui_ui::Ui&,
) -> const u8[:] {
    var idx: i64 = 0;
    while idx < cursor_slice.len {
        if bytes_eq(cursor_slice[idx].agent_id, aid) {
            let txt = doing_text(cursor_slice[idx].cursor, ui);
            if txt.len > 0 { return txt; }
        }
        idx += 1;
    }
    kui::tr(ui, "Collaborating", "协作编辑中")
}

fn has_cursor_for(cursor_slice: const AgentCursor[:], aid: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < cursor_slice.len {
        if bytes_eq(cursor_slice[idx].agent_id, aid) { return true; }
        idx += 1;
    }
    false
}

fn build_people_row(
    ui: kui_ui::Ui&,
    base: u64,
    agent_slice: const CursorAgent[:],
    cursor_slice: const AgentCursor[:],
    has_following: bool,
    following_id: const u8[:],
    has_hovered_agent: bool,
    hovered_agent_id: const u8[:],
    live_demo: bool,
    spin_angle: f32,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .id_u64(people_eid(base))
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Agents in this document", "当前文档中的智能体"))
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0);

    let start_a: f32 = if rm { -(PI as f32) * 0.5 } else { spin_angle };

    var idx: i64 = 0;
    while idx < agent_slice.len {
        let ag = agent_slice[idx];
        let is_fol = has_following && bytes_eq(following_id, ag.id);
        let is_hov = has_hovered_agent && bytes_eq(hovered_agent_id, ag.id);
        let ag_col = resolve_agent_color(agent_slice, ag.id, p);
        let tint_bg = if ag.has_tint { ag.tint } else { ag_col.opacity(0.16) };
        let present = live_demo || has_cursor_for(cursor_slice, ag.id);
        let doing_tip = find_cursor_doing(cursor_slice, ag.id, ui);
        let name_str = agent_label(ag, ui);
        let aria = buf128(str(kui::tr(ui, "Follow", "跟随"), " ", name_str, " – ", doing_tip));

        var inner = kui_ui::div(ui)
            .size(26.0)
            .relative()
            .flex_row()
            .items_center()
            .justify_center();
        if present {
            inner = inner.child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .child(avatar_arc_canvas(ui, ag_col, start_a)),
            );
        }
        inner = inner.child(render_agent_mark(ui, ag, 15.0, p, p.ink));

        let ring_btn = build_tactile_btn(
            ui,
            face_eid(base, ag.id),
            aria,
            999.0,
            if is_fol { tint_bg } else { card_bg },
            tint_bg,
            if is_fol { ag_col } else { p.line },
            ag_col,
            is_fol,
            inner,
            p,
            rm,
        )
        .size(26.0)
        .rounded_full()
        .opacity(if present { 1.0 } else { 0.42 });

        var slot = kui_ui::div(ui)
            .relative()
            .size(26.0)
            .flex_none()
            .child(ring_btn);

        let tip_amt = kui::pro_phase(ui, face_tip_pres_eid(base, ag.id), is_hov, 0.16, 0.12);
        if is_hov || tip_amt > 0.005 {
            let tip_dy: f32 = if rm { 0.0 } else { 4.0 * (1.0 - tip_amt) };
            slot = slot.child(
                kui_ui::div(ui)
                    .id_u64(face_tip_eid(base, ag.id))
                    .absolute()
                    .top(31.0 + tip_dy)
                    .right(-4.0)
                    .overlay()
                    .z_index(26)
                    .opacity(tip_amt)
                    .px_pad(8.0)
                    .py_pad(4.5)
                    .rounded(6.0)
                    .bg(p.primary)
                    .shadow_md()
                    .flex_col()
                    .gap(1.0)
                    .child(
                        kui_ui::text_el(ui, name_str)
                            .text_size(11.5)
                            .font_semibold()
                            .text_color(p.on_primary)
                            .whitespace_nowrap(),
                    )
                    .child(
                        kui_ui::text_el(ui, doing_tip)
                            .text_size(11.0)
                            .text_color(p.on_primary.opacity(0.76))
                            .whitespace_nowrap(),
                    ),
            );
        }

        row = row.child(slot);
        idx += 1;
    }

    row
}

fn build_header(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    people_row: kui_ui::El,
    sug_count: i64,
    total_cost: f64,
    narrow: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var sug_lbl: u8[..48] = [];
    if sug_count == 0 {
        sug_lbl = buf48(kui::tr(ui, "All accepted", "已全部采纳"));
    } else if sug_count == 1 {
        sug_lbl = buf48(kui::tr(ui, "1 suggestion", "1 处建议"));
    } else {
        sug_lbl = buf48(str(sug_count, " ", kui::tr(ui, "suggestions", "处建议")));
    }

    let shown_cost, cost_dy = kui::pro_rolling_value(ui, total_cost_eid(base), total_cost);
    let cost_buf = format_usd(shown_cost);

    var status_group = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(if narrow { 4.0 } else { 6.0 });
    if sug_count == 0 {
        status_group = status_group.child(
            kui::pro_check_draw(
                ui,
                accept_all_chk_eid(base),
                true,
                14.0,
                false,
                p.green,
            ).id_u64(accept_all_chk_eid(base)),
        );
    }
    status_group = status_group
        .child(kui::pro_swap_label(
            ui,
            sug_count_lbl_eid(base),
            sug_lbl,
            12.0,
            if sug_count == 0 { p.green_ink } else { p.muted },
            false,
        ))
        .child(
            kui_ui::div(ui)
                .relative()
                .top(if rm { 0.0 } else { cost_dy })
                .child(
                    kui_ui::text_el(ui, cost_buf)
                        .text_size(12.0)
                        .font_semibold()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                ),
        );

    var hdr = kui_ui::div(ui)
        .w_full()
        .h(44.0)
        .px_pad(if narrow { 10.0 } else { 14.0 })
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(if narrow { 5.0 } else { 8.0 })
        .child(kui_ui::svg_el(ui, DOC_ICON_SVG, 16.0, 24.0, p.muted))
        .child(
            kui_ui::text_el(ui, title_str)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_medium()
                .text_color(p.muted),
        )
        .child(people_row)
        .child(status_group);

    if sug_count > 0 {
        hdr = hdr.child(build_action_btn(
            ui,
            accept_all_eid(base),
            kui::tr(ui, "Accept all", "全部采纳"),
            false,
            kui::ProIcon.Check,
            kui::ProBtnStyle.Primary,
            27.0,
            p,
            rm,
        ));
    }

    hdr
}

fn build_skeleton_bar(ui: kui_ui::Ui&, max_w_px: f32, h_px: f32, radius: f32, phase: f32, p: kui::ProPalette, rm: bool) -> kui_ui::El {
    let pulse: f32 = if rm {
        0.55
    } else {
        (0.42 + 0.26 * abs(sin((phase as f64) * TAU))) as f32
    };
    kui_ui::div(ui)
        .w_full()
        .max_w(max_w_px)
        .h(h_px)
        .rounded(radius)
        .bg(p.chip_hover.opacity(pulse))
}

fn build_loading_body(ui: kui_ui::Ui&, base: u64, elapsed_secs: f32, p: kui::ProPalette, rm: bool) -> kui_ui::El {
    let raw = elapsed_secs * 0.9;
    let phase = raw - floor(raw);
    kui_ui::div(ui)
        .id_u64(loading_eid(base))
        .w_full()
        .p(32.0)
        .flex_col()
        .gap(14.0)
        .child(build_skeleton_bar(ui, 240.0, 22.0, 6.0, phase, p, rm))
        .child(build_skeleton_bar(ui, 520.0, 14.0, 4.0, phase + 0.15, p, rm))
        .child(build_skeleton_bar(ui, 460.0, 14.0, 4.0, phase + 0.30, p, rm))
        .child(build_skeleton_bar(ui, 300.0, 88.0, 8.0, phase + 0.45, p, rm))
        .child(build_skeleton_bar(ui, 500.0, 74.0, 8.0, phase + 0.60, p, rm))
}

fn build_empty_body(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette, rm: bool) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(empty_eid(base))
        .w_full()
        .p(32.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .rounded(10.0)
                .bg(p.subtle)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 20.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Empty document", "暂无文档内容"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Load blocks or switch to a live collaborative brief to watch agents edit together.",
                    "加载文档块或恢复示例简报，即可实时查看多个智能体协同编辑。",
                ),
            )
            .text_size(13.0)
            .line_height(19.0)
            .text_color(p.muted)
            .text_center(),
        )
        .child(
            kui_ui::div(ui).pt(4.0).child(build_action_btn(
                ui,
                restore_doc_eid(base),
                kui::tr(ui, "Load launch brief", "加载发布简报"),
                false,
                kui::ProIcon.PageDoc,
                kui::ProBtnStyle.Secondary,
                30.0,
                p,
                rm,
            )),
        )
}

// --- Inline Suggestion Chip & Segmented Text Rendering ---

fn build_suggestion_chip(
    ui: kui_ui::Ui&,
    base: u64,
    sug: DocSuggestion,
    agents: const CursorAgent[:],
    has_open_sug: bool,
    open_sug_id: const u8[:],
    live_demo: bool,
    is_code: bool,
    typed_step: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ag_col = resolve_agent_color(agents, sug.agent, p);
    let is_open = has_open_sug && bytes_eq(open_sug_id, sug.id);
    let fs: f32 = if is_code { 12.0 } else { 13.5 };
    let lh: f32 = if is_code { 20.0 } else { 22.0 };

    let shown_ins: const u8[:] = if live_demo && bytes_eq(sug.id, "s-date") {
        let total = max(1, utf8_char_count(sug.insert));
        let n = clamp_i64(typed_step % (total + 5), 2, total);
        utf8_take_chars(sug.insert, n)
    } else {
        sug.insert
    };

    let ag_idx = find_agent_idx(agents, sug.agent);
    let ag_name: const u8[:] = if ag_idx >= 0 { agent_label(agents[ag_idx], ui) } else { sug.agent };
    let aria = buf128(str(ag_name, " ", kui::tr(ui, "suggests", "建议修改为"), ": ", sug.insert));

    let chip_bg = ag_col.opacity(if is_open { 0.18 } else { 0.08 });
    let hover_bg = ag_col.opacity(0.18);
    let underline_col = if is_code { p.ink.opacity(0.75) } else { ag_col };

    var chip = kui_ui::div(ui)
        .id_u64(sug_eid(base, sug.id))
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .expanded(is_open)
        .tab_index(0)
        .px_pad(if is_code { 1.0 } else { 2.0 })
        .rounded(3.0)
        .flex_row()
        .items_center()
        .gap(if is_code { 3.0 } else { 4.0 })
        .cursor_pointer()
        .focus_ring(p.focus);

    if sug.remove.len > 0 {
        chip = chip.child(strike_text(ui, sug.remove, fs, lh, p.muted, false, is_code));
    }

    if shown_ins.len > 0 {
        var ins_txt = kui_ui::text_el(ui, shown_ins)
            .text_size(fs)
            .line_height(lh)
            .font_medium()
            .text_color(p.strong)
            .whitespace_nowrap();
        if is_code { ins_txt = ins_txt.font_mono(); }

        let ins_box = border_b(
            kui_ui::div(ui)
                .px_pad(2.0)
                .rounded(2.5)
                .bg(chip_bg)
                .hover_bg(hover_bg)
                .border_color(underline_col)
                .flex_row()
                .items_center()
                .child(ins_txt),
            2.0,
        );
        chip = chip.child(ins_box);
    }

    chip
}

fn append_prose_words(
    ui: kui_ui::Ui&,
    wrap_in: kui_ui::El,
    chunk: const u8[:],
    fs: f32,
    lh: f32,
    fg: kgpui::Hsla,
) -> kui_ui::El {
    var wrap = wrap_in;
    var pos: i64 = 0;
    while pos < chunk.len {
        while pos < chunk.len && (chunk[pos] == ' ' || chunk[pos] == '\t' || chunk[pos] == '\n' || chunk[pos] == '\r') {
            pos += 1;
        }
        let start = pos;
        while pos < chunk.len && chunk[pos] != ' ' && chunk[pos] != '\t' && chunk[pos] != '\n' && chunk[pos] != '\r' {
            pos += 1;
        }
        if pos > start {
            wrap = wrap.child(
                kui_ui::text_el(ui, chunk[start..pos])
                    .text_size(fs)
                    .line_height(lh)
                    .text_color(fg)
                    .whitespace_nowrap(),
            );
        }
    }
    wrap
}

fn push_code_text_chunk(
    ui: kui_ui::Ui&,
    lines_col_in: kui_ui::El,
    cur_line_in: kui_ui::El,
    line_start_in: bool,
    chunk: const u8[:],
    fg: kgpui::Hsla,
) -> kui_ui::El, kui_ui::El, bool {
    var lines_col = lines_col_in;
    var cur_line = cur_line_in;
    var line_start = line_start_in;
    var pos: i64 = 0;
    var seg_idx: i64 = 0;

    while true {
        var nl = pos;
        while nl < chunk.len && chunk[nl] != '\n' {
            nl += 1;
        }
        if seg_idx > 0 {
            lines_col = lines_col.child(cur_line);
            cur_line = kui_ui::div(ui).flex_row().flex_wrap().items_center();
            line_start = true;
        }
        let seg = chunk[pos..nl];
        if seg.len > 0 {
            if line_start {
                var sp: i64 = 0;
                while sp < seg.len && seg[sp] == ' ' { sp += 1; }
                if sp > 0 {
                    cur_line = cur_line.pl(sp * 7.2);
                }
                let trimmed = seg[sp..seg.len];
                if trimmed.len > 0 {
                    cur_line = cur_line.child(
                        kui_ui::text_el(ui, trimmed)
                            .font_mono()
                            .text_size(12.0)
                            .line_height(20.0)
                            .text_color(fg)
                            .whitespace_nowrap(),
                    );
                    line_start = false;
                }
            } else {
                cur_line = cur_line.child(
                    kui_ui::text_el(ui, seg)
                        .font_mono()
                        .text_size(12.0)
                        .line_height(20.0)
                        .text_color(fg)
                        .whitespace_nowrap(),
                );
            }
        }
        if nl >= chunk.len { break; }
        pos = nl + 1;
        seg_idx += 1;
    }

    return lines_col, cur_line, line_start;
}

fn render_plain_code_lines(ui: kui_ui::Ui&, txt: const u8[:], fg: kgpui::Hsla) -> kui_ui::El {
    var col = kui_ui::div(ui).flex_col();
    var pos: i64 = 0;
    while true {
        var nl = pos;
        while nl < txt.len && txt[nl] != '\n' { nl += 1; }
        let line = txt[pos..nl];
        var sp: i64 = 0;
        while sp < line.len && line[sp] == ' ' { sp += 1; }
        let trimmed = line[sp..line.len];
        col = col.child(
            kui_ui::div(ui)
                .pl(sp * 7.2)
                .child(
                    kui_ui::text_el(ui, trimmed)
                        .font_mono()
                        .text_size(12.0)
                        .line_height(20.0)
                        .text_color(fg),
                ),
        );
        if nl >= txt.len { break; }
        pos = nl + 1;
    }
    col
}

fn render_segmented_text(
    ui: kui_ui::Ui&,
    base: u64,
    blk: DocBlock,
    suggestions: const DocSuggestion[:],
    agents: const CursorAgent[:],
    has_open_sug: bool,
    open_sug_id: const u8[:],
    live_demo: bool,
    is_code: bool,
    typed_step: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    // Collect & sort suggestion indices targeting `blk.id` by `sug.at` ascending.
    var matched: i64[..16] = [];
    var si: i64 = 0;
    while si < suggestions.len && matched.len < MAX_SUGGESTIONS {
        if bytes_eq(suggestions[si].block_id, blk.id) {
            matched.push(si);
        }
        si += 1;
    }
    var sort_i: i64 = 1;
    while sort_i < matched.len {
        let key_idx = matched[sort_i];
        let key_at = suggestions[key_idx].at;
        var j = sort_i - 1;
        while j >= 0 && suggestions[matched[j]].at > key_at {
            matched[j + 1] = matched[j];
            j -= 1;
        }
        matched[j + 1] = key_idx;
        sort_i += 1;
    }

    let fs: f32 = if is_code { 12.0 } else { 13.5 };
    let lh: f32 = if is_code { 20.0 } else { 22.0 };
    let base_fg = if is_code { p.ink } else { p.text };

    if matched.len == 0 {
        let txt: const u8[:] = if blk.has_text_zh { kui::tr(ui, blk.text, blk.text_zh) } else { blk.text };
        if is_code {
            return render_plain_code_lines(ui, txt, base_fg);
        }
        return kui_ui::text_el(ui, txt)
            .text_size(fs)
            .line_height(lh)
            .text_color(base_fg);
    }

    let total_chars = utf8_char_count(blk.text);
    var cur_char: i64 = 0;

    if is_code {
        var lines_col = kui_ui::div(ui).flex_col();
        var cur_line = kui_ui::div(ui).flex_row().flex_wrap().items_center();
        var line_start = true;

        var mi: i64 = 0;
        while mi < matched.len {
            let sug = suggestions[matched[mi]];
            let start_c = clamp_i64(sug.at, 0, total_chars);
            if start_c > cur_char {
                let b0 = utf8_byte_offset_for_char(blk.text, cur_char);
                let b1 = utf8_byte_offset_for_char(blk.text, start_c);
                let nc, nl, ns = push_code_text_chunk(ui, lines_col, cur_line, line_start, blk.text[b0..b1], base_fg);
                lines_col = nc;
                cur_line = nl;
                line_start = ns;
            }
            let rem_len = utf8_char_count(sug.remove);
            cur_char = clamp_i64(start_c + rem_len, 0, total_chars);
            cur_line = cur_line.child(build_suggestion_chip(
                ui, base, sug, agents, has_open_sug, open_sug_id, live_demo, true, typed_step, p,
            ));
            line_start = false;
            mi += 1;
        }
        if cur_char < total_chars {
            let b0 = utf8_byte_offset_for_char(blk.text, cur_char);
            let nc, nl, _ = push_code_text_chunk(ui, lines_col, cur_line, line_start, blk.text[b0..blk.text.len], base_fg);
            lines_col = nc;
            cur_line = nl;
        }
        return lines_col.child(cur_line);
    }

    var wrap = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap_x(3.5)
        .gap_y(2.0);

    var mi2: i64 = 0;
    while mi2 < matched.len {
        let sug = suggestions[matched[mi2]];
        let start_c = clamp_i64(sug.at, 0, total_chars);
        if start_c > cur_char {
            let b0 = utf8_byte_offset_for_char(blk.text, cur_char);
            let b1 = utf8_byte_offset_for_char(blk.text, start_c);
            wrap = append_prose_words(ui, wrap, blk.text[b0..b1], fs, lh, base_fg);
        }
        let rem_len = utf8_char_count(sug.remove);
        cur_char = clamp_i64(start_c + rem_len, 0, total_chars);
        wrap = wrap.child(build_suggestion_chip(
            ui, base, sug, agents, has_open_sug, open_sug_id, live_demo, false, typed_step, p,
        ));
        mi2 += 1;
    }

    if cur_char < total_chars {
        let b0 = utf8_byte_offset_for_char(blk.text, cur_char);
        wrap = append_prose_words(ui, wrap, blk.text[b0..blk.text.len], fs, lh, base_fg);
    }

    wrap
}

// --- Dynamic Table Card Builder (shared by Table tab AND DocBlockKind.Table blocks) ---

fn build_table_row_cells(
    ui: kui_ui::Ui&,
    cells: const TableCell[:],
    is_head: bool,
    p: kui::ProPalette,
    row_el_in: kui_ui::El,
) -> kui_ui::El {
    var row_el = row_el_in;
    var c_idx: i64 = 0;
    while c_idx < cells.len {
        let cell = cells[c_idx];
        let txt = cell_display(cell, ui);
        let cell_el = if is_head {
            kui_ui::text_el(ui, txt)
                .text_size(12.0)
                .font_medium()
                .text_color(p.muted)
                .truncate()
        } else if cell.tone != CellTone.None {
            let pill_bg = match cell.tone {
                Green => p.green_soft,
                Blue => p.accent_soft,
                Amber => p.amber_soft,
                _ => p.chip,
            };
            let pill_fg = match cell.tone {
                Green => p.green_ink,
                Blue => p.blue,
                Amber => p.amber_ink,
                _ => p.muted,
            };
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .h(21.0)
                        .px_pad(8.0)
                        .rounded_full()
                        .bg(pill_bg)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, txt)
                                .text_size(11.5)
                                .font_medium()
                                .text_color(pill_fg)
                                .whitespace_nowrap(),
                        ),
                )
        } else {
            kui_ui::text_el(ui, txt)
                .text_size(13.0)
                .text_color(p.ink)
                .truncate()
        };

        let wrapper = if c_idx == 0 {
            kui_ui::div(ui).w_pct(0.40).min_w_0().child(cell_el)
        } else {
            kui_ui::div(ui).flex_1().min_w_0().child(cell_el)
        };
        row_el = row_el.child(wrapper);
        c_idx += 1;
    }
    row_el
}

fn build_table_card(
    ui: kui_ui::Ui&,
    base: u64,
    rows: const TableRow[:],
    include_add_footer: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var table_card = kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col();

    var r_idx: i64 = 0;
    while r_idx < rows.len {
        let is_head = r_idx == 0;
        var row_el = kui_ui::div(ui)
            .id_u64(tbl_row_eid(base, r_idx))
            .role(kgpui::Role.Row)
            .w_full()
            .h(40.0)
            .px_pad(14.0)
            .flex_row()
            .items_center()
            .gap(12.0);
        if r_idx > 0 { row_el = row_el.border_t_1().border_color(p.line); }
        if is_head { row_el = row_el.bg(p.subtle); }
        row_el = build_table_row_cells(ui, rows[r_idx].cells, is_head, p, row_el);
        table_card = table_card.child(row_el);
        r_idx += 1;
    }

    if include_add_footer {
        table_card = table_card.child(
            kui_ui::div(ui)
                .w_full()
                .h(40.0)
                .px_pad(8.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .child(build_action_btn(
                    ui,
                    add_table_row_eid(base),
                    kui::tr(ui, "Add deliverable", "添加交付项"),
                    true,
                    kui::ProIcon.Plus,
                    kui::ProBtnStyle.Ghost,
                    27.0,
                    p,
                    rm,
                )),
        );
    }

    table_card
}

// --- Data-Driven Document Block Column Builder ---

fn build_doc_blocks(
    ui: kui_ui::Ui&,
    base: u64,
    block_slice: const DocBlock[:],
    suggestions: const DocSuggestion[:],
    agents: const CursorAgent[:],
    has_following: bool,
    following_id: const u8[:],
    has_open_sug: bool,
    open_sug_id: const u8[:],
    live_demo: bool,
    elapsed_secs: f32,
    typed_step: i64,
    hero_w: f32,
    hero_h: f32,
    narrow: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let doc_px: f32 = if narrow { 20.0 } else { 40.0 };
    var doc_col = kui_ui::div(ui)
        .w_full()
        .px_pad(doc_px)
        .pt(28.0)
        .pb(42.0)
        .flex_col()
        .gap(14.0);

    let writer_dimmed = has_following && !bytes_eq(following_id, "writer");

    var idx: i64 = 0;
    while idx < block_slice.len {
        let blk = block_slice[idx];
        match blk.kind {
            Title => {
                let title_txt: const u8[:] = if blk.has_text_zh { kui::tr(ui, blk.text, blk.text_zh) } else { blk.text };
                let lead, target_word = split_title_selection(title_txt);
                var title_row = kui_ui::div(ui)
                    .id_u64(doc_h2_eid(base, idx))
                    .role(kgpui::Role.Heading)
                    .w_full()
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .gap(5.0)
                    .child(
                        kui_ui::text_el(ui, lead)
                            .text_size(20.0)
                            .line_height(28.0)
                            .font_medium()
                            .text_color(p.strong),
                    );
                if target_word.len > 0 {
                    if !writer_dimmed {
                        let word_bg = if p.dark {
                            kgpui::hsla(0.0, 0.0, 1.0, 0.06)
                        } else {
                            kgpui::hsla(0.0, 0.0, 0.0, 0.045)
                        };
                        title_row = title_row.child(
                            kui_ui::div(ui)
                                .id_u64(title_target_eid(base, idx))
                                .px_pad(2.5)
                                .rounded(4.0)
                                .bg(word_bg)
                                .child(strike_text(ui, target_word, 20.0, 28.0, p.muted, true, false)),
                        );
                    } else {
                        title_row = title_row.child(
                            kui_ui::div(ui)
                                .id_u64(title_target_eid(base, idx))
                                .px_pad(2.5)
                                .rounded(4.0)
                                .child(
                                    kui_ui::text_el(ui, target_word)
                                        .text_size(20.0)
                                        .line_height(28.0)
                                        .font_medium()
                                        .text_color(p.strong),
                                ),
                        );
                    }
                }
                doc_col = doc_col.child(title_row);
                idx += 1;
            },
            Heading => {
                let h_txt: const u8[:] = if blk.has_text_zh { kui::tr(ui, blk.text, blk.text_zh) } else { blk.text };
                doc_col = doc_col.child(
                    kui_ui::div(ui)
                        .id_u64(doc_h3_eid(base, idx))
                        .pt(8.0)
                        .role(kgpui::Role.Heading)
                        .child(
                            kui_ui::text_el(ui, h_txt)
                                .text_size(14.5)
                                .line_height(22.0)
                                .font_medium()
                                .text_color(p.strong),
                        ),
                );
                idx += 1;
            },
            Paragraph => {
                doc_col = doc_col.child(render_segmented_text(
                    ui, base, blk, suggestions, agents, has_open_sug, open_sug_id, live_demo, false, typed_step, p,
                ));
                idx += 1;
            },
            Image => {
                let media_bg = if p.dark { kui_ui::rgb(0x252529) } else { kui_ui::rgb(0xebebee) };
                let media_border = if p.dark {
                    kgpui::hsla(0.0, 0.0, 1.0, 0.07)
                } else {
                    kgpui::hsla(0.0, 0.0, 0.0, 0.055)
                };
                let play_fg = if p.dark {
                    kgpui::hsla(0.0, 0.0, 1.0, 0.86)
                } else {
                    kui_ui::rgb(0x18181b)
                };
                let is_default_hero = bytes_eq(blk.id, "hero");
                let fig_w: f32 = if is_default_hero {
                    hero_w
                } else {
                    let max_w: f32 = if narrow { max(120.0, ui.viewport_w - 40.0) } else { 620.0 };
                    kui_ui::clampf(max_w * blk.width_ratio, 120.0, max_w)
                };
                let fig_h: f32 = if is_default_hero {
                    hero_h
                } else {
                    max(64.0, fig_w / max(0.5, blk.aspect_ratio))
                };
                let raw_sh = elapsed_secs / 2.2;
                let shimmer_phase: f32 = if rm { 0.35 } else { raw_sh - floor(raw_sh) };
                let sheen_x = -80.0 + shimmer_phase * (fig_w + 140.0);

                var figure_el = kui_ui::div(ui)
                    .id_u64(hero_card_eid(base, idx))
                    .relative()
                    .w(fig_w)
                    .h(fig_h)
                    .flex_none()
                    .rounded(10.0)
                    .bg(media_bg)
                    .border_1()
                    .border_color(media_border)
                    .overflow_hidden()
                    .flex_row()
                    .items_center()
                    .justify_center();

                if p.dark {
                    figure_el = figure_el.child(
                        kui_ui::div(ui)
                            .absolute()
                            .w(120.0)
                            .h(64.0)
                            .rounded_full()
                            .bg(kgpui::hsla(0.0, 0.0, 1.0, 0.035)),
                    );
                }
                if blk.loading && !rm {
                    figure_el = figure_el.child(
                        kui_ui::div(ui)
                            .absolute()
                            .top(0.0)
                            .bottom(0.0)
                            .left(sheen_x)
                            .w(68.0)
                            .bg(p.ink.opacity(0.028)),
                    );
                }
                figure_el = figure_el.child(
                    kui_ui::div(ui)
                        .relative()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::svg_el(ui, PLAY_SOLID_SVG, 16.0, 24.0, play_fg)),
                );

                if blk.float_mode != ImageFloat.None
                    && idx + 1 < block_slice.len
                    && block_slice[idx + 1].kind == DocBlockKind.Paragraph
                {
                    let beside = render_segmented_text(
                        ui, base, block_slice[idx + 1], suggestions, agents, has_open_sug, open_sug_id, live_demo, false, typed_step, p,
                    );
                    let row = if blk.float_mode == ImageFloat.Left {
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .gap(if narrow { 12.0 } else { 20.0 })
                            .child(figure_el)
                            .child(kui_ui::div(ui).flex_1().min_w_0().child(beside))
                    } else {
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .gap(if narrow { 12.0 } else { 20.0 })
                            .child(kui_ui::div(ui).flex_1().min_w_0().child(beside))
                            .child(figure_el)
                    };
                    doc_col = doc_col.child(row);
                    idx += 2;
                } else {
                    doc_col = doc_col.child(figure_el);
                    idx += 1;
                }
            },
            Code => {
                let code_bg = if p.dark {
                    kgpui::hsla(0.0, 0.0, 1.0, 0.035)
                } else {
                    kgpui::hsla(0.0, 0.0, 0.0, 0.025)
                };
                doc_col = doc_col.child(
                    kui_ui::div(ui)
                        .w_full()
                        .px_pad(16.0)
                        .py_pad(13.0)
                        .rounded(8.0)
                        .bg(code_bg)
                        .border_1()
                        .border_color(p.line)
                        .child(render_segmented_text(
                            ui, base, blk, suggestions, agents, has_open_sug, open_sug_id, live_demo, true, typed_step, p,
                        )),
                );
                idx += 1;
            },
            Item => {
                var list_el = kui_ui::div(ui).w_full().pl(6.0).flex_col().gap(5.0);
                while idx < block_slice.len && block_slice[idx].kind == DocBlockKind.Item {
                    let item_blk = block_slice[idx];
                    list_el = list_el.child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .gap(9.0)
                            .child(
                                kui_ui::div(ui)
                                    .mt(8.5)
                                    .size(4.5)
                                    .rounded_full()
                                    .flex_none()
                                    .bg(p.faint),
                            )
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w_0()
                                    .child(render_segmented_text(
                                        ui, base, item_blk, suggestions, agents, has_open_sug, open_sug_id, live_demo, false, typed_step, p,
                                    )),
                            ),
                    );
                    idx += 1;
                }
                doc_col = doc_col.child(list_el);
            },
            Table => {
                if blk.rows.len > 0 {
                    doc_col = doc_col.child(build_table_card(ui, eid_key(base, blk.id), blk.rows, false, p, rm));
                }
                idx += 1;
            },
        }
    }

    doc_col
}

// --- Margin Comments Layer & Replies Builder ---

fn build_comment_replies(
    ui: kui_ui::Ui&,
    replies: const CommentReply[:],
    you_prefix: const u8[:],
    pin_soft: kgpui::Hsla,
    pin_ink: kgpui::Hsla,
    card_in: kui_ui::El,
) -> kui_ui::El {
    var card = card_in;
    var ri: i64 = 0;
    while ri < replies.len {
        let rep = replies[ri];
        card = card.child(
            kui_ui::div(ui)
                .px_pad(8.0)
                .py_pad(4.5)
                .rounded(6.0)
                .bg(pin_soft)
                .child(
                    kui_ui::text_el(ui, str(you_prefix, ": ", rep.text))
                        .text_size(11.5)
                        .text_color(pin_ink.opacity(0.85)),
                ),
        );
        ri += 1;
    }
    card
}

fn build_comments_layer(
    ui: kui_ui::Ui&,
    base: u64,
    comment_slice: const DocComment[:],
    agents: const CursorAgent[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let pin_bg = if p.dark { kui_ui::rgb(0xf4f4f5) } else { kui_ui::rgb(0x141416) };
    let pin_ink = if p.dark { kui_ui::rgb(0x141416) } else { kui_ui::rgb(0xffffff) };
    let pin_soft = if p.dark {
        kgpui::hsla(0.0, 0.0, 0.0, 0.08)
    } else {
        kgpui::hsla(0.0, 0.0, 1.0, 0.14)
    };

    var layer = kui_ui::div(ui).absolute().inset_0();
    var idx: i64 = 0;
    while idx < comment_slice.len {
        let cmt = comment_slice[idx];
        if !cmt.resolved {
            let cid = cmt.id;
            let ag_idx = find_agent_idx(agents, cmt.agent);
            let ag_name: const u8[:] = if ag_idx >= 0 { agent_label(agents[ag_idx], ui) } else { cmt.agent };
            let pin_x = kui_ui::clampf(cmt.x * 640.0, 12.0, 420.0);
            let pin_y = cmt.y;
            let body_str = comment_body(cmt, ui);
            let now_lbl = kui::tr(ui, "now", "刚刚");
            let you_prefix = kui::tr(ui, "You", "你");

            // Expanded comment card with animated spring presence
            let open_amt = kui::pro_phase(ui, cmt_open_pop_eid(base, cid), cmt.open, 0.20, 0.15);
            if cmt.open || open_amt > 0.004 {
                let open_dy: f32 = if rm { 0.0 } else { 4.0 * (1.0 - open_amt) };
                let fold_btn = build_tactile_btn(
                    ui,
                    cmt_fold_eid(base, cid),
                    kui::tr(ui, "Collapse comment", "收起评论"),
                    5.0,
                    kgpui::transparent_black(),
                    pin_soft,
                    kgpui::transparent_black(),
                    kgpui::transparent_black(),
                    false,
                    kui::pro_icon(ui, kui::ProIcon.Minus, 11.0, pin_ink.opacity(0.75)),
                    p,
                    rm,
                )
                .size(20.0)
                .flex_none();

                let reply_btn = build_tactile_btn(
                    ui,
                    cmt_reply_eid(base, cid),
                    kui::tr(ui, "Reply to comment", "快速回复"),
                    6.0,
                    pin_soft,
                    pin_ink.opacity(0.18),
                    kgpui::transparent_black(),
                    pin_ink.opacity(0.24),
                    false,
                    kui_ui::div(ui)
                        .w_full()
                        .h(28.0)
                        .px_pad(9.0)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Reply “Use Nov 3”…", "回复“统一用 Nov 3”…"))
                                .text_size(12.0)
                                .text_color(pin_ink.opacity(0.78))
                                .truncate(),
                        ),
                    p,
                    rm,
                )
                .flex_1()
                .min_w_0()
                .h(28.0);

                let res_btn = build_tactile_btn(
                    ui,
                    cmt_res_eid(base, cid),
                    kui::tr(ui, "Resolve comment", "标记评论已解决"),
                    6.0,
                    pin_ink,
                    p.green,
                    kgpui::transparent_black(),
                    kgpui::transparent_black(),
                    false,
                    kui::pro_check_draw(ui, cmt_chk_eid(base, cid), true, 15.0, false, p.green),
                    p,
                    rm,
                )
                .size(28.0)
                .flex_none();

                var hdr_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0);
                if ag_idx >= 0 {
                    hdr_row = hdr_row.child(render_agent_mark(ui, agents[ag_idx], 14.0, p, pin_ink));
                }
                hdr_row = hdr_row
                    .child(
                        kui_ui::text_el(ui, ag_name)
                            .flex_1()
                            .min_w_0()
                            .truncate()
                            .text_size(12.0)
                            .font_semibold()
                            .text_color(pin_ink),
                    )
                    .child(
                        kui_ui::text_el(ui, now_lbl)
                            .text_size(11.0)
                            .text_color(pin_ink.opacity(0.52))
                            .whitespace_nowrap(),
                    )
                    .child(fold_btn);

                var card = kui_ui::div(ui)
                    .id_u64(cmt_open_eid(base, cid))
                    .role(kgpui::Role.Group)
                    .aria_label(str(kui::tr(ui, "Comment from", "评论来自"), " ", ag_name))
                    .absolute()
                    .right(16.0)
                    .top(pin_y + open_dy)
                    .overlay()
                    .z_index(20)
                    .opacity(open_amt)
                    .w(248.0)
                    .p(10.0)
                    .rounded(10.0)
                    .bg(pin_bg)
                    .border_1()
                    .border_color(pin_soft)
                    .shadow_lg()
                    .flex_col()
                    .gap(6.0)
                    .child(hdr_row)
                    .child(
                        kui_ui::text_el(ui, body_str)
                            .text_size(12.5)
                            .line_height(18.5)
                            .text_color(pin_ink.opacity(0.88)),
                    );

                if cmt.replies.len > 0 {
                    card = build_comment_replies(ui, cmt.replies, you_prefix, pin_soft, pin_ink, card);
                }

                card = card.child(
                    kui_ui::div(ui)
                        .pt(2.0)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(reply_btn)
                        .child(res_btn),
                );
                layer = layer.child(card);
            }

            // Collapsed comment pin with animated spring presence
            let pin_amt = kui::pro_phase(ui, cmt_pin_pop_eid(base, cid), !cmt.open, 0.18, 0.14);
            if !cmt.open || pin_amt > 0.004 {
                let pin_aria = buf160(str(kui::tr(ui, "Comment from", "评论来自"), " ", ag_name, ": ", body_str));
                let mark_el = if ag_idx >= 0 {
                    render_agent_mark(ui, agents[ag_idx], 14.0, p, pin_ink)
                } else {
                    kui::pro_icon(ui, kui::ProIcon.Thread, 13.0, pin_ink)
                };
                let pin_btn = build_tactile_btn(
                    ui,
                    cmt_pin_eid(base, cid),
                    pin_aria,
                    14.0,
                    pin_bg,
                    pin_bg,
                    pin_soft,
                    p.blue,
                    false,
                    mark_el,
                    p,
                    rm,
                )
                .absolute()
                .left(pin_x)
                .top(pin_y)
                .size(28.0)
                .opacity(pin_amt)
                .shadow_md();

                layer = layer.child(pin_btn);
            }
        }
        idx += 1;
    }

    layer
}

// --- Gliding Cursors Layer Builder ---

fn build_doc_cursors_layer(
    ui: kui_ui::Ui&,
    base: u64,
    cursor_slice: const AgentCursor[:],
    agents: const CursorAgent[:],
    has_following: bool,
    following_id: const u8[:],
    live_demo: bool,
    phase_slot: i64,
    typed_step: i64,
    caret_blink_on: bool,
    hero_w: f32,
    hero_h: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var layer = kui_ui::div(ui).absolute().inset_0();
    var idx: i64 = 0;
    while idx < cursor_slice.len {
        let entry = cursor_slice[idx];
        let ag_idx = find_agent_idx(agents, entry.agent_id);
        if ag_idx >= 0 {
            let ag = agents[ag_idx];
            let dimmed = has_following && !bytes_eq(following_id, entry.agent_id);
            let ag_col = resolve_agent_color(agents, entry.agent_id, p);
            let tx, ty, glide_secs = compute_cursor_xy(
                live_demo,
                entry.agent_id,
                entry.cursor,
                phase_slot,
                typed_step,
                hero_w,
                hero_h,
            );
            let cost_buf = if ag.has_cost { format_usd(ag.cost) } else { [] };
            let doing_str = doing_text(entry.cursor, ui);
            let name_str = agent_label(ag, ui);

            layer = layer.child(render_gliding_pointer(
                ui,
                ptr_eid(base, entry.agent_id),
                tx,
                ty,
                glide_secs,
                dimmed,
                entry.cursor.typing,
                entry.cursor.has_point,
                caret_blink_on,
                ag_col,
                name_str,
                cost_buf,
                doing_str,
                true,
                p,
                rm,
            ));
        }
        idx += 1;
    }
    layer
}

// --- Suggestion Review Popover Builder ---

fn build_suggestion_popover(
    ui: kui_ui::Ui&,
    base: u64,
    sug: DocSuggestion,
    is_open: bool,
    pop_amt: f32,
    agents: const CursorAgent[:],
    narrow: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El, bool {
    if !is_open && pop_amt <= 0.004 {
        return kui_ui::div(ui), false;
    }

    let ag_idx = find_agent_idx(agents, sug.agent);
    let ag_name: const u8[:] = if ag_idx >= 0 { agent_label(agents[ag_idx], ui) } else { sug.agent };
    let note_str = suggestion_note_text(sug, ui);
    let top_y: f32 = if bytes_eq(sug.id, "s-date") { 238.0 } else { 96.0 };
    let dy: f32 = if rm { 0.0 } else { 4.0 * (1.0 - pop_amt) };

    let close_btn = build_tactile_btn(
        ui,
        sug_pop_close_eid(base),
        kui::tr(ui, "Close", "关闭"),
        6.0,
        kgpui::transparent_black(),
        p.hover,
        kgpui::transparent_black(),
        kgpui::transparent_black(),
        false,
        kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted),
        p,
        rm,
    )
    .size(22.0)
    .flex_none();

    let rej_btn = build_action_btn(
        ui,
        sug_reject_eid(base),
        kui::tr(ui, "Reject", "拒绝"),
        false,
        kui::ProIcon.Close,
        kui::ProBtnStyle.Secondary,
        27.0,
        p,
        rm,
    );
    let acc_btn = build_action_btn(
        ui,
        sug_accept_eid(base),
        kui::tr(ui, "Accept", "采纳"),
        true,
        kui::ProIcon.Check,
        kui::ProBtnStyle.Primary,
        27.0,
        p,
        rm,
    );

    var hdr_left = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    if ag_idx >= 0 {
        hdr_left = hdr_left.child(render_agent_mark(ui, agents[ag_idx], 18.0, p, p.ink));
    }
    hdr_left = hdr_left
        .child(
            kui_ui::text_el(ui, ag_name)
                .text_size(12.5)
                .font_semibold()
                .text_color(p.ink),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "suggests", "建议"))
                .text_size(12.0)
                .text_color(p.muted),
        );

    let pop_w: f32 = if narrow { 244.0 } else { 264.0 };
    let pop = kui_ui::div(ui)
        .id_u64(sug_popover_eid(base))
        .role(kgpui::Role.Group)
        .aria_label(str(ag_name, " ", kui::tr(ui, "suggestion", "修改建议")))
        .absolute()
        .right(if narrow { 12.0 } else { 28.0 })
        .top(top_y + dy)
        .overlay()
        .z_index(22)
        .opacity(pop_amt)
        .w(pop_w)
        .p(11.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .flex_col()
        .gap(7.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(hdr_left)
                .child(close_btn),
        )
        .child(
            kui_ui::text_el(ui, note_str)
                .text_size(12.5)
                .line_height(18.0)
                .text_color(p.text),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_end()
                .gap(6.0)
                .pt(2.0)
                .child(rej_btn)
                .child(acc_btn),
        );
    return pop, true;
}

// --- Table Stage Builder ---

fn build_table_stage(
    ui: kui_ui::Ui&,
    base: u64,
    rows: const TableRow[:],
    agents: const CursorAgent[:],
    has_following: bool,
    following_id: const u8[:],
    live_demo: bool,
    elapsed_secs: f32,
    narrow: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let table_card = build_table_card(ui, base, rows, true, p, rm);
    let slot: i64 = if live_demo && !rm { ((elapsed_secs / 2.6) as i64) % 2 } else { 0 };
    let r_col = resolve_agent_color(agents, "researcher", p);
    let c_col = resolve_agent_color(agents, "coder", p);

    let r_idx = find_agent_idx(agents, "researcher");
    let c_idx = find_agent_idx(agents, "coder");
    let r_cost = if r_idx >= 0 && agents[r_idx].has_cost { format_usd(agents[r_idx].cost) } else { format_usd(0.24) };
    let c_cost = if c_idx >= 0 && agents[c_idx].has_cost { format_usd(agents[c_idx].cost) } else { format_usd(0.12) };

    kui_ui::div(ui)
        .relative()
        .w_full()
        .p(if narrow { 14.0 } else { 28.0 })
        .child(
            kui_ui::div(ui)
                .id_u64(tbl_root_eid(base))
                .role(kgpui::Role.Table)
                .w_full()
                .child(table_card),
        )
        .child(render_gliding_pointer(
            ui,
            tbl_ptr_r_eid(base),
            if slot == 0 { 418.0 } else { 442.0 },
            if slot == 0 { 92.0 } else { 132.0 },
            0.50,
            has_following && !bytes_eq(following_id, "researcher"),
            false,
            true,
            true,
            r_col,
            kui::tr(ui, "Researcher", "研究智能体"),
            r_cost,
            kui::tr(ui, "Verifying owners", "核对负责人"),
            false,
            p,
            rm,
        ))
        .child(render_gliding_pointer(
            ui,
            tbl_ptr_c_eid(base),
            if slot == 0 { 548.0 } else { 536.0 },
            if slot == 0 { 172.0 } else { 92.0 },
            0.52,
            has_following && !bytes_eq(following_id, "coder"),
            false,
            true,
            true,
            c_col,
            kui::tr(ui, "Coder", "编码智能体"),
            c_cost,
            kui::tr(ui, "Syncing rollout dates", "同步上线排期"),
            false,
            p,
            rm,
        ))
}

fn sum_agent_costs(agents: const CursorAgent[:]) -> f64 {
    var total: f64 = 0.0;
    var idx: i64 = 0;
    while idx < agents.len {
        if agents[idx].has_cost { total += agents[idx].cost; }
        idx += 1;
    }
    total
}

fn find_suggestion_idx(suggestions: const DocSuggestion[:], sid: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < suggestions.len {
        if bytes_eq(suggestions[idx].id, sid) { return idx; }
        idx += 1;
    }
    -1
}

// --- Main Component Render ---

fn render(ac: AgentCursors&, ui: kui_ui::Ui&) -> kui_ui::El {
    ensure_init(ac);

    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(ac.id_str());

    if !ac.has_started_at {
        ac.has_started_at = true;
        ac.started_at = kui_ui::now_secs();
    }

    // Pre-render interaction pass so all state changes apply on the very same frame.
    handle_interactions(ac, ui, base);

    let now_s = kui_ui::now_secs();
    let elapsed_secs: f32 = if rm {
        0.0
    } else {
        max(0.0, (now_s - ac.started_at) as f32)
    };

    let active_here = ac.cursor_items.len > 0 || ac.live_demo;
    if !rm && (ac.loading_flag || (ac.live_demo && active_here)) {
        ui.request_animation_frame();
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let card_border = p.line;
    let narrow = ui.viewport_w > 0.0 && ui.viewport_w < 480.0;

    let tabs_bar = build_tabs_bar(ui, base, ac.tab_items, ac.active_tab_buf, card_bg, p);

    let spin_raw = elapsed_secs / 0.85;
    let spin_angle = (spin_raw - floor(spin_raw)) * TAU;
    let people_row = build_people_row(
        ui,
        base,
        ac.agent_items,
        ac.cursor_items,
        ac.has_following,
        ac.following_buf,
        ac.has_hovered_agent,
        ac.hovered_agent_buf,
        ac.live_demo,
        spin_angle,
        card_bg,
        p,
        rm,
    );

    let total_cost = sum_agent_costs(ac.agent_items);
    let title_str: const u8[:] = if ac.has_title_zh {
        kui::tr(ui, ac.title_buf, ac.title_zh_buf)
    } else {
        ac.title_buf
    };
    let header = build_header(ui, base, title_str, people_row, ac.suggestion_items.len, total_cost, narrow, p, rm);

    // Loading skeleton branch
    if ac.loading_flag {
        var load_sheet = kui_ui::div(ui)
            .id_u64(sheet_eid(base))
            .w_full()
            .relative()
            .rounded(12.0)
            .bg(card_bg)
            .border_1()
            .border_color(card_border)
            .shadow(pro_card_shadow_token(p.dark))
            .overflow_hidden()
            .flex_col()
            .child(header)
            .child(build_loading_body(ui, base, elapsed_secs, p, rm));
        if ac.has_fixed_height { load_sheet = load_sheet.h(ac.fixed_height); }

        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .flex_row()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .max_w(700.0)
                    .flex_col()
                    .child(tabs_bar)
                    .child(load_sheet),
            );
    }

    // Empty state branch
    if ac.empty_flag || (ac.block_items.len == 0 && ac.table_row_items.len == 0) {
        var empty_sheet = kui_ui::div(ui)
            .id_u64(sheet_eid(base))
            .w_full()
            .relative()
            .rounded(12.0)
            .bg(card_bg)
            .border_1()
            .border_color(card_border)
            .shadow(pro_card_shadow_token(p.dark))
            .overflow_hidden()
            .flex_col()
            .child(header)
            .child(build_empty_body(ui, base, p, rm));
        if ac.has_fixed_height { empty_sheet = empty_sheet.h(ac.fixed_height); }

        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .flex_row()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .max_w(700.0)
                    .flex_col()
                    .child(tabs_bar)
                    .child(empty_sheet),
            );
    }

    // Dynamic simulation parameters for live demo mode (1:1 with Rust)
    let typed_step: i64 = if ac.live_demo && !rm {
        (elapsed_secs * 3.6) as i64
    } else {
        6
    };
    let hero_wave: f32 = if ac.live_demo && !rm {
        0.5 + 0.5 * (sin((elapsed_secs * 1.15) as f64) as f32)
    } else {
        0.5
    };
    let hero_w_target: f32 = 208.0 + 8.0 * hero_wave;
    let hero_w_spring = kui::pro_spring_f32(ui, hero_w_eid(base), hero_w_target, 0.38);
    let hero_w_eff: f32 = if narrow {
        min(hero_w_spring, max(120.0, ui.viewport_w * 0.42))
    } else {
        hero_w_spring
    };
    let hero_h: f32 = 98.0;

    let body_content = if bytes_eq(ac.active_tab_buf, "table") {
        build_table_stage(
            ui,
            base,
            ac.table_row_items,
            ac.agent_items,
            ac.has_following,
            ac.following_buf,
            ac.live_demo,
            elapsed_secs,
            narrow,
            p,
            rm,
        )
    } else {
        let doc_col = build_doc_blocks(
            ui,
            base,
            ac.block_items,
            ac.suggestion_items,
            ac.agent_items,
            ac.has_following,
            ac.following_buf,
            ac.has_open_suggestion,
            ac.open_suggestion_buf,
            ac.live_demo,
            elapsed_secs,
            typed_step,
            hero_w_eff,
            hero_h,
            narrow,
            p,
            rm,
        );

        let caret_blink_on = rm || (((elapsed_secs * 1.8) as i64) % 2 == 0);
        let phase_slot: i64 = if ac.live_demo && !rm { ((elapsed_secs / 2.8) as i64) % 3 } else { 0 };

        let cursors_layer = build_doc_cursors_layer(
            ui,
            base,
            ac.cursor_items,
            ac.agent_items,
            ac.has_following,
            ac.following_buf,
            ac.live_demo,
            phase_slot,
            typed_step,
            caret_blink_on,
            hero_w_eff,
            hero_h,
            p,
            rm,
        );

        let comments_layer = build_comments_layer(ui, base, ac.comment_items, ac.agent_items, p, rm);

        var stage = kui_ui::div(ui)
            .relative()
            .w_full()
            .child(doc_col)
            .child(cursors_layer)
            .child(comments_layer);

        var active_sug_idx: i64 = -1;
        if ac.has_open_suggestion {
            active_sug_idx = find_suggestion_idx(ac.suggestion_items, ac.open_suggestion_buf);
        }
        let sug_is_open = active_sug_idx >= 0;
        let pop_amt = kui::pro_phase(ui, sug_pop_pres_eid(base), sug_is_open, 0.20, 0.15);
        if (sug_is_open || pop_amt > 0.004) && (sug_is_open || ac.has_last_open_sug) {
            let shown_sug = if sug_is_open {
                ac.suggestion_items[active_sug_idx]
            } else {
                ac.last_open_sug
            };
            let pop_el, pop_visible = build_suggestion_popover(ui, base, shown_sug, sug_is_open, pop_amt, ac.agent_items, narrow, p, rm);
            if pop_visible {
                stage = stage.child(pop_el);
            }
        }
        stage
    };

    let tab_key = kui_ui::eid_hash(ac.active_tab_buf) as i64;
    let transitioned_body = kui::pro_view_transition(ui, stage_tx_eid(base), tab_key, body_content);

    var sheet = kui_ui::div(ui)
        .id_u64(sheet_eid(base))
        .w_full()
        .relative()
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(transitioned_body);

    if ac.has_toast && ac.toast_msg.len > 0 && ac.toast_timer.started >= 0.0 {
        sheet = sheet.child(
            kui::pro_timed_toast(ui, toast_eid(base), ac.toast_timer, ac.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    if ac.has_fixed_height {
        sheet = sheet.h(ac.fixed_height);
    }

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(700.0)
                .flex_col()
                .child(tabs_bar)
                .child(sheet),
        )
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: AgentCursors[16] = [AgentCursors {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-cursors"); }
    buf48(str("agent-cursors-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let ac .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_agent_cursors(ac, sid);
    }
    ac.render(ui)
}
