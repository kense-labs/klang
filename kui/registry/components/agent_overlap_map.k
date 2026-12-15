// AgentOverlapMap — Multi-user AI agent collision radar with Bezier tangle curves,
// hover spotlight springs, narrow single-column responsive mode, and conflict resolution.
// 1:1 source-level, visual, layout, motion, responsive, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_overlap_map.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_overlap_map;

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

const MAX_PEOPLE: i64 = 48;
const MAX_CONFLICTS: i64 = 48;
const MAX_SIDES_PER_CONFLICT: i64 = 16;
const MAX_SLOTS: i64 = 64;
const MAX_EVENTS: i64 = 16;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_overlap_map:slot0",  "demo:agent_overlap_map:slot1",
    "demo:agent_overlap_map:slot2",  "demo:agent_overlap_map:slot3",
    "demo:agent_overlap_map:slot4",  "demo:agent_overlap_map:slot5",
    "demo:agent_overlap_map:slot6",  "demo:agent_overlap_map:slot7",
    "demo:agent_overlap_map:slot8",  "demo:agent_overlap_map:slot9",
    "demo:agent_overlap_map:slot10", "demo:agent_overlap_map:slot11",
    "demo:agent_overlap_map:slot12", "demo:agent_overlap_map:slot13",
    "demo:agent_overlap_map:slot14", "demo:agent_overlap_map:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_overlap_map.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn loading_body_eid(base: u64) -> u64 { eid_key(base, "o-loading-body") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "o-empty") }
fn cnt_eid(base: u64) -> u64 { eid_key(base, "o-cnt") }
fn sev_tabs_eid(base: u64) -> u64 { eid_key(base, "o-sev-tabs") }
fn diagram_eid(base: u64) -> u64 { eid_key(base, "o-diagram") }
fn curves_eid(base: u64) -> u64 { eid_key(base, "o-curves") }
fn left_col_eid(base: u64) -> u64 { eid_key(base, "o-left-col") }
fn mid_col_eid(base: u64) -> u64 { eid_key(base, "o-mid-col") }
fn right_col_eid(base: u64) -> u64 { eid_key(base, "o-right-col") }
fn sync_footer_eid(base: u64) -> u64 { eid_key(base, "o-sync-footer") }
fn reset_all_eid(base: u64) -> u64 { eid_key(base, "o-reset-all") }
fn modal_pres_eid(base: u64) -> u64 { eid_key(base, "o-modal-pres") }
fn modal_pop_eid(base: u64) -> u64 { eid_key(base, "o-modal-pop") }
fn modal_vtx_eid(base: u64) -> u64 { eid_key(base, "o-modal-vtx") }
fn scrim_eid(base: u64) -> u64 { eid_key(base, "o-scrim") }
fn conflict_dlg_eid(base: u64) -> u64 { eid_key(base, "o-cdlg") }
fn close_cdlg_eid(base: u64) -> u64 { eid_key(base, "o-close-cdlg") }
fn keep_btn_eid(base: u64) -> u64 { eid_key(base, "o-keep-btn") }
fn resolve_btn_eid(base: u64) -> u64 { eid_key(base, "o-resolve-btn") }
fn agent_dlg_eid(base: u64) -> u64 { eid_key(base, "o-adlg") }
fn close_adlg_eid(base: u64) -> u64 { eid_key(base, "o-close-adlg") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "o-toast") }

fn ftab_eid(base: u64, tab_idx: i64) -> u64 {
    if tab_idx == 0 { return eid_key(base, "o-ftab-all"); }
    if tab_idx == 1 { return eid_key(base, "o-ftab-high"); }
    if tab_idx == 2 { return eid_key(base, "o-ftab-med"); }
    eid_key(base, "o-ftab-low")
}

fn chip_eid(base: u64, slot_key: const u8[:]) -> u64 {
    eid_key(base, str("ochip-", slot_key))
}

fn chip_op_eid(base: u64, slot_key: const u8[:]) -> u64 {
    eid_key(base, str("ochip-op-", slot_key))
}

fn badge_eid(base: u64, conflict_id: const u8[:]) -> u64 {
    eid_key(base, str("obadge-", conflict_id))
}

fn badge_op_eid(base: u64, conflict_id: const u8[:]) -> u64 {
    eid_key(base, str("obadge-op-", conflict_id))
}

fn edge_alpha_eid(base: u64, conflict_id: const u8[:], slot_key: const u8[:]) -> u64 {
    eid_key(base, str("oedge-a-", conflict_id, "->", slot_key))
}

fn edge_width_eid(base: u64, conflict_id: const u8[:], slot_key: const u8[:]) -> u64 {
    eid_key(base, str("oedge-w-", conflict_id, "->", slot_key))
}

fn arel_eid(base: u64, conflict_id: const u8[:]) -> u64 {
    eid_key(base, str("o-arel-", conflict_id))
}

// --- UTF-8 Safe Bounded Buffer & libtcc -O2-Safe Slice Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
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

fn buf80(src: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    let n = utf8_clip(src, 80);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf120(src: const u8[:]) -> u8[..120] {
    var out: u8[..120] = [];
    let n = utf8_clip(src, 120);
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

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn ascii_lower(ch: u8) -> u8 {
    if ch >= 'A' && ch <= 'Z' { return ch + 32; }
    ch
}

fn contains_ci_local(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    let limit = hay.len - needle.len + 1;
    var i: i64 = 0;
    while i < limit {
        var matched = true;
        var j: i64 = 0;
        while j < needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) {
                matched = false;
                break;
            }
            j += 1;
        }
        if matched { return true; }
        i += 1;
    }
    false
}

fn is_unicode_ws(cp: u32) -> bool {
    if cp == 0x20 || cp == 0x09 || cp == 0x0A || cp == 0x0B || cp == 0x0C || cp == 0x0D {
        return true;
    }
    if cp == 0x85 || cp == 0xA0 || cp == 0x1680 || cp == 0x3000 {
        return true;
    }
    if cp >= 0x2000 && cp <= 0x200A { return true; }
    if cp == 0x2028 || cp == 0x2029 || cp == 0x202F || cp == 0x205F { return true; }
    false
}

fn is_unicode_alpha(cp: u32) -> bool {
    // ASCII letters
    if (cp >= 0x41 && cp <= 0x5A) || (cp >= 0x61 && cp <= 0x7A) { return true; }
    // Latin-1 Supplement & Extended letters
    if (cp >= 0x00C0 && cp <= 0x00D6) || (cp >= 0x00D8 && cp <= 0x00F6) || (cp >= 0x00F8 && cp <= 0x02AF) {
        return true;
    }
    // Greek, Cyrillic, Armenian, Hebrew, Arabic
    if (cp >= 0x0370 && cp <= 0x03FF)
        || (cp >= 0x0400 && cp <= 0x052F)
        || (cp >= 0x0531 && cp <= 0x0587)
        || (cp >= 0x05D0 && cp <= 0x05EA)
        || (cp >= 0x0620 && cp <= 0x064A)
        || (cp >= 0x066E && cp <= 0x06D5)
    {
        return true;
    }
    // Indic, Thai, Georgian, Hangul Jamo, Latin/Greek Extended
    if (cp >= 0x0904 && cp <= 0x137F) || (cp >= 0x1E00 && cp <= 0x1FFF) { return true; }
    // Kana, CJK, Hangul Syllables (emojis live in 0x2600..0x27BF & 0x1F000..0x1FFFF -> false)
    if (cp >= 0x3041 && cp <= 0x30FA)
        || (cp >= 0x3400 && cp <= 0x4DBF)
        || (cp >= 0x4E00 && cp <= 0x9FFF)
        || (cp >= 0xAC00 && cp <= 0xD7A3)
        || (cp >= 0xF900 && cp <= 0xFAFF)
    {
        return true;
    }
    false
}

// Extract the first whitespace-delimited token containing an alphabetic character,
// skipping leading emojis/symbols (matches Rust `first_word_name("🦊 Kit Fox") == "Kit"`).
fn first_word_name(full: const u8[:]) -> u8[..80] {
    var pos: i64 = 0;
    while pos < full.len {
        // Skip whitespace
        while pos < full.len {
            let cp, next = kui_ui::utf8_next(full, pos);
            if !is_unicode_ws(cp) { break; }
            pos = next;
        }
        if pos >= full.len { break; }
        let tok_start = pos;
        var has_alpha = false;
        while pos < full.len {
            let cp, next = kui_ui::utf8_next(full, pos);
            if is_unicode_ws(cp) { break; }
            if is_unicode_alpha(cp) { has_alpha = true; }
            pos = next;
        }
        if has_alpha && pos > tok_start {
            return buf80(full[tok_start..pos]);
        }
    }
    // Fallback: return whitespace-trimmed full string
    var lo: i64 = 0;
    while lo < full.len {
        let cp, next = kui_ui::utf8_next(full, lo);
        if !is_unicode_ws(cp) { break; }
        lo = next;
    }
    var hi = lo;
    var scan = lo;
    while scan < full.len {
        let cp, next = kui_ui::utf8_next(full, scan);
        if !is_unicode_ws(cp) { hi = next; }
        scan = next;
    }
    if hi > lo { return buf80(full[lo..hi]); }
    var empty_out: u8[..80] = [];
    empty_out
}

// --- Public Types & Builders (1:1 Rust Parity with agent_overlap_map.rs) ---

// Severity level of an `OverlapConflict` inside `AgentOverlapMap`.
enum OverlapSeverity {
    High,
    Medium,
    Low,
}

fn severity_legend_label(ui: const kui_ui::Ui&, sev: OverlapSeverity) -> const u8[:] {
    match sev {
        High => kui::tr(ui, "Needs a decision", "需立即决策"),
        Medium => kui::tr(ui, "Heads-up", "留意协调"),
        Low => kui::tr(ui, "Minor", "轻微重叠"),
    }
}

// Bounded display-name item returned by `synced_people`.
struct OverlapName {
    buf: u8[..80] = [],
}

// Team member whose AI agent(s) participate in `AgentOverlapMap`.
struct OverlapPerson {
    id: u8[..48] = [],
    name: u8[..80] = [],
    note: u8[..160] = [],
    has_note_zh: bool = false,
    note_zh: u8[..160] = [],
}

fn person_new(id: const u8[:], name: const u8[:], note: const u8[:]) -> OverlapPerson {
    OverlapPerson {
        id: buf48(id),
        name: buf80(name),
        note: buf160(note),
        has_note_zh: false,
        note_zh: [],
    }
}

fn person(id: const u8[:], name: const u8[:], note: const u8[:]) -> OverlapPerson {
    person_new(id, name, note)
}

fn with_note_zh(item: OverlapPerson, note_zh: const u8[:]) -> OverlapPerson {
    var out = item;
    out.has_note_zh = note_zh.len > 0;
    out.note_zh = buf160(note_zh);
    out
}

// One participating `(person, agent)` endpoint in an `OverlapConflict`.
struct OverlapSide {
    person_id: u8[..48] = [],
    agent_name: u8[..64] = [],
    harness: u8[..48] = [],
}

fn side_new(person_id: const u8[:], agent_name: const u8[:], harness: const u8[:]) -> OverlapSide {
    OverlapSide {
        person_id: buf48(person_id),
        agent_name: buf64(agent_name),
        harness: buf48(harness),
    }
}

fn side(person_id: const u8[:], agent_name: const u8[:], harness: const u8[:]) -> OverlapSide {
    side_new(person_id, agent_name, harness)
}

fn make_slot_key(person_id: const u8[:], agent_name: const u8[:]) -> u8[..120] {
    buf120(str(person_id, "::", agent_name))
}

fn side_key(item: const OverlapSide&) -> u8[..120] {
    make_slot_key(item.person_id, item.agent_name)
}

// Detected collision between two or more teammates' AI agents.
struct OverlapConflict {
    id: u8[..48] = [],
    label: u8[..64] = [],
    title: u8[..192] = [],
    has_title_zh: bool = false,
    title_zh: u8[..192] = [],
    severity: OverlapSeverity = OverlapSeverity.Medium,
    sides: OverlapSide[..16] = [],
}

fn conflict_new(
    id: const u8[:],
    label: const u8[:],
    title: const u8[:],
    severity: OverlapSeverity,
    sides: const OverlapSide[:],
) -> OverlapConflict {
    var out = OverlapConflict {
        id: buf48(id),
        label: buf64(label),
        title: buf192(title),
        has_title_zh: false,
        title_zh: [],
        severity: severity,
        sides: [],
    };
    var idx: i64 = 0;
    while idx < sides.len && out.sides.len < MAX_SIDES_PER_CONFLICT {
        out.sides.push(sides[idx]);
        idx += 1;
    }
    out
}

fn conflict(
    id: const u8[:],
    label: const u8[:],
    title: const u8[:],
    severity: OverlapSeverity,
    sides: const OverlapSide[:],
) -> OverlapConflict {
    conflict_new(id, label, title, severity, sides)
}

fn with_side(cf: OverlapConflict, extra: OverlapSide) -> OverlapConflict {
    var out = cf;
    if out.sides.len < MAX_SIDES_PER_CONFLICT {
        out.sides.push(extra);
    }
    out
}

fn with_title_zh(cf: OverlapConflict, title_zh: const u8[:]) -> OverlapConflict {
    var out = cf;
    out.has_title_zh = title_zh.len > 0;
    out.title_zh = buf192(title_zh);
    out
}

// Typed events emitted by `AgentOverlapMap` (1:1 payloads with agent_overlap_map.rs).
enum AgentOverlapMapEvent {
    ConflictSelected {
        conflict_id: u8[..48],
    },
    AgentSelected {
        person_id: u8[..48],
        agent_name: u8[..64],
    },
    ConflictResolved {
        conflict_id: u8[..48],
    },
}

enum OverlapHoverKind {
    None,
    Conflict,
    Agent,
}

enum OverlapModalKind {
    None,
    Conflict,
    Agent,
}

struct AgentSlot {
    key: u8[..120] = [],
    person_id: u8[..48] = [],
    first_name: u8[..80] = [],
    full_name: u8[..80] = [],
    note: u8[..160] = [],
    has_note_zh: bool = false,
    note_zh: u8[..160] = [],
    agent_name: u8[..64] = [],
    harness: u8[..48] = [],
    color_idx: i64 = 0,
    left_col: bool = true,
}

// Multi-user AI agent collision radar with Bezier tangle curves, hover focus, and conflict resolution.
struct AgentOverlapMap {
    id_buf: u8[..48] = [],
    has_title: bool = false,
    title_buf: u8[..80] = [],
    people: OverlapPerson[..48] = [],
    conflicts: OverlapConflict[..48] = [],
    custom_data: bool = false,
    has_severity_filter: bool = false,
    severity_filter: OverlapSeverity = OverlapSeverity.High,
    hover_kind: OverlapHoverKind = OverlapHoverKind.None,
    hover_key: u8[..120] = [],
    modal_kind: OverlapModalKind = OverlapModalKind.None,
    modal_key: u8[..120] = [],
    last_modal_kind: OverlapModalKind = OverlapModalKind.None,
    last_modal_key: u8[..120] = [],
    toast_active: bool = false,
    toast_label: u8[..64] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    loading: bool = false,
    empty: bool = false,
    boot_secs: f64 = 0.0,
    measured_width: f32 = 780.0,
    last_layout_sig: u64 = 0,
    event_log: AgentOverlapMapEvent[..16] = [],
}

// --- Lookup & Domain Helpers (1:1 Rust Parity) ---

fn id_str(om: const AgentOverlapMap&) -> const u8[:] {
    if om.id_buf.len > 0 { return om.id_buf; }
    "agent-overlap-map"
}

fn find_person_idx(people: const OverlapPerson[:], target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < people.len {
        if bytes_eq(people[idx].id, target_id) { return idx; }
        idx += 1;
    }
    -1
}

fn find_conflict_idx(conflicts: const OverlapConflict[:], target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < conflicts.len {
        if bytes_eq(conflicts[idx].id, target_id) { return idx; }
        idx += 1;
    }
    -1
}

fn find_slot_idx(slots: const AgentSlot[:], target_key: const u8[:]) -> i64 {
    if target_key.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < slots.len {
        if bytes_eq(slots[idx].key, target_key) { return idx; }
        idx += 1;
    }
    -1
}

fn conflict_has_side_key(cf: const OverlapConflict&, target_key: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < cf.sides.len {
        let sk = side_key(cf.sides[idx]);
        if bytes_eq(sk, target_key) { return true; }
        idx += 1;
    }
    false
}

fn conflict_has_person_id(cf: const OverlapConflict&, person_id: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < cf.sides.len {
        if bytes_eq(cf.sides[idx].person_id, person_id) { return true; }
        idx += 1;
    }
    false
}

fn sides_contain_key(sides: const OverlapSide[:], target_key: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < sides.len {
        let sk = side_key(sides[idx]);
        if bytes_eq(sk, target_key) { return true; }
        idx += 1;
    }
    false
}

fn is_preferred_left_key(slot_key: const u8[:]) -> bool {
    bytes_eq(slot_key, "lena::Codex")
        || bytes_eq(slot_key, "priya::Claude Code")
        || bytes_eq(slot_key, "ava::Claude Code")
        || bytes_eq(slot_key, "elif::Gemini CLI")
        || bytes_eq(slot_key, "sam::Claude Code")
}

fn default_slot_order(slot_key: const u8[:]) -> i64 {
    if bytes_eq(slot_key, "lena::Codex") { return 0; }
    if bytes_eq(slot_key, "priya::Claude Code") { return 1; }
    if bytes_eq(slot_key, "ava::Claude Code") { return 2; }
    if bytes_eq(slot_key, "elif::Gemini CLI") { return 3; }
    if bytes_eq(slot_key, "sam::Claude Code") { return 4; }
    if bytes_eq(slot_key, "marco::Gemini CLI") { return 5; }
    if bytes_eq(slot_key, "sam::Codex") { return 6; }
    if bytes_eq(slot_key, "tom::Claude Code") { return 7; }
    if bytes_eq(slot_key, "noah::Codex") { return 8; }
    99
}

fn name_list_contains(names: const OverlapName[:], target: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < names.len {
        if bytes_eq(names[idx].buf, target) { return true; }
        idx += 1;
    }
    false
}

fn tr_conflict_label(ui: const kui_ui::Ui&, raw_label: const u8[:]) -> const u8[:] {
    if bytes_eq(raw_label, "Same files") { return kui::tr(ui, "Same files", "同一文件"); }
    if bytes_eq(raw_label, "Out of sync") { return kui::tr(ui, "Out of sync", "版本失步"); }
    if bytes_eq(raw_label, "Contradicts") { return kui::tr(ui, "Contradicts", "逻辑冲突"); }
    if bytes_eq(raw_label, "Same work") { return kui::tr(ui, "Same work", "重复开发"); }
    raw_label
}

fn display_conflict_label(ui: const kui_ui::Ui&, custom_data: bool, raw_label: const u8[:]) -> const u8[:] {
    if custom_data { return raw_label; }
    tr_conflict_label(ui, raw_label)
}

fn display_conflict_title(cf: const OverlapConflict&, custom_data: bool, zh: bool) -> const u8[:] {
    if !custom_data && zh && cf.has_title_zh { return cf.title_zh; }
    cf.title
}

fn display_slot_note(sl: const AgentSlot&, custom_data: bool, zh: bool) -> const u8[:] {
    if !custom_data && zh && sl.has_note_zh { return sl.note_zh; }
    sl.note
}

// --- Default 9-Teammate, 8-Conflict Dataset (1:1 Rust Parity) ---

fn default_overlap_dataset() -> OverlapPerson[..48], OverlapConflict[..48] {
    var people: OverlapPerson[..48] = [];
    people.push(person_new("lena", "Lena Vogel", "Billing emails & dunning templates").with_note_zh("账单邮件与催缴模板"));
    people.push(person_new("priya", "Priya Nair", "Pricing page and plan seat limits").with_note_zh("定价页与套餐席位上限"));
    people.push(person_new("ava", "Ava Chen", "Design tokens and Tailwind theme").with_note_zh("设计令牌与 Tailwind 主题"));
    people.push(person_new("elif", "Elif Demir", "Invoice tax & rounding calculations").with_note_zh("发票税率与舍入计算"));
    people.push(person_new("sam", "Sam Ortiz", "Marketing tier comparison & tokens").with_note_zh("营销版本对比表与令牌"));
    people.push(person_new("marco", "Marco Rossi", "Stripe checkout & invoice totals").with_note_zh("Stripe 结算与发票总额"));
    people.push(person_new("tom", "Tom Lindqvist", "Responsive layout configuration").with_note_zh("响应式布局配置"));
    people.push(person_new("noah", "Noah Brooks", "Developer billing documentation").with_note_zh("开发者计费文档"));
    people.push(person_new("jonas", "Jonas Weber", "Workspace onboarding flow").with_note_zh("工作区引导流程"));

    var conflicts: OverlapConflict[..48] = [];

    let c1_sides: OverlapSide[3] = [
        side_new("lena", "Codex", "openai"),
        side_new("marco", "Gemini CLI", "gemini"),
        side_new("sam", "Codex", "openai"),
    ];
    conflicts.push(
        conflict_new(
            "c1",
            "Same files",
            "Three agents are editing billing/invoice.ts at the same time.",
            OverlapSeverity.High,
            c1_sides,
        ).with_title_zh("三个智能体正在同时修改 billing/invoice.ts。"),
    );

    let c2_sides: OverlapSide[2] = [
        side_new("priya", "Claude Code", "claude"),
        side_new("marco", "Gemini CLI", "gemini"),
    ];
    conflicts.push(
        conflict_new(
            "c2",
            "Out of sync",
            "Marco’s agent still uses the old price IDs Priya’s agent replaced this morning.",
            OverlapSeverity.Medium,
            c2_sides,
        ).with_title_zh("Marco 的智能体仍在使用 Priya 的智能体今早已替换的旧价格 ID。"),
    );

    let c3_sides: OverlapSide[2] = [
        side_new("lena", "Codex", "openai"),
        side_new("priya", "Claude Code", "claude"),
    ];
    conflicts.push(
        conflict_new(
            "c3",
            "Contradicts",
            "Priya’s agent raises the Pro limit to 50 seats while Lena’s keeps 25 in the emails.",
            OverlapSeverity.High,
            c3_sides,
        ).with_title_zh("Priya 的智能体将 Pro 上限提高到 50 席位，但 Lena 的邮件模板仍写着 25。"),
    );

    let c4_sides: OverlapSide[2] = [
        side_new("elif", "Gemini CLI", "gemini"),
        side_new("marco", "Gemini CLI", "gemini"),
    ];
    conflicts.push(
        conflict_new(
            "c4",
            "Contradicts",
            "Elif’s agent rounds invoice totals per line while Marco’s rounds once per invoice.",
            OverlapSeverity.High,
            c4_sides,
        ).with_title_zh("Elif 的智能体逐行舍入发票金额，而 Marco 的智能体按整张发票舍入。"),
    );

    let c5_sides: OverlapSide[2] = [
        side_new("ava", "Claude Code", "claude"),
        side_new("sam", "Codex", "openai"),
    ];
    conflicts.push(
        conflict_new(
            "c5",
            "Same files",
            "Sam’s and Ava’s agents both touched tokens/colors.css.",
            OverlapSeverity.Low,
            c5_sides,
        ).with_title_zh("Sam 与 Ava 的智能体都修改了 tokens/colors.css。"),
    );

    let c6_sides: OverlapSide[2] = [
        side_new("ava", "Claude Code", "claude"),
        side_new("tom", "Claude Code", "claude"),
    ];
    conflicts.push(
        conflict_new(
            "c6",
            "Same files",
            "Tom’s and Ava’s agents both changed tailwind.config.ts.",
            OverlapSeverity.Low,
            c6_sides,
        ).with_title_zh("Tom 与 Ava 的智能体都修改了 tailwind.config.ts。"),
    );

    let c7_sides: OverlapSide[2] = [
        side_new("priya", "Claude Code", "claude"),
        side_new("sam", "Claude Code", "claude"),
    ];
    conflicts.push(
        conflict_new(
            "c7",
            "Same work",
            "Sam’s and Priya’s agents are both building the plan comparison table.",
            OverlapSeverity.Medium,
            c7_sides,
        ).with_title_zh("Sam 与 Priya 的智能体都在重复构建套餐对比表格。"),
    );

    let c8_sides: OverlapSide[2] = [
        side_new("elif", "Gemini CLI", "gemini"),
        side_new("noah", "Codex", "openai"),
    ];
    conflicts.push(
        conflict_new(
            "c8",
            "Same work",
            "Noah’s and Elif’s agents are both writing the usage-based billing guide.",
            OverlapSeverity.Medium,
            c8_sides,
        ).with_title_zh("Noah 与 Elif 的智能体都在编写按量计费指南。"),
    );

    return people, conflicts;
}

// --- Event Log & Core Domain Methods (1:1 Rust Parity) ---

fn push_event(om: AgentOverlapMap&, ev: AgentOverlapMapEvent) {
    if om.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < om.event_log.len {
            om.event_log[idx] = om.event_log[idx + 1];
            idx += 1;
        }
        om.event_log.resize(MAX_EVENTS - 1);
    }
    om.event_log.push(ev);
}

fn events(om: const AgentOverlapMap&) -> const AgentOverlapMapEvent[:] {
    om.event_log
}

fn clear_events(om: AgentOverlapMap&) {
    om.event_log.resize(0);
}

// Create a live `AgentOverlapMap` with 9 teammates, 8 open collisions, and "Jonas is in sync".
fn new(id: const u8[:] = "agent-overlap-map") -> AgentOverlapMap {
    let clean_id = if id.len > 0 { id } else { "agent-overlap-map" };
    let people, conflicts = default_overlap_dataset();
    AgentOverlapMap {
        id_buf: buf48(clean_id),
        has_title: false,
        title_buf: [],
        people: people,
        conflicts: conflicts,
        custom_data: false,
        has_severity_filter: false,
        severity_filter: OverlapSeverity.High,
        hover_kind: OverlapHoverKind.None,
        hover_key: [],
        modal_kind: OverlapModalKind.None,
        modal_key: [],
        last_modal_kind: OverlapModalKind.None,
        last_modal_key: [],
        toast_active: false,
        toast_label: [],
        toast_timer: kui::ProToastTimer {},
        loading: false,
        empty: false,
        boot_secs: kui_ui::now_secs(),
        measured_width: 780.0,
        last_layout_sig: 0,
        event_log: [],
    }
}

fn with_title(om: AgentOverlapMap, title: const u8[:]) -> AgentOverlapMap {
    var out = om;
    out.has_title = true;
    out.title_buf = buf80(title);
    out
}

fn with_people(om: AgentOverlapMap, people: const OverlapPerson[:]) -> AgentOverlapMap {
    var out = om;
    out.custom_data = true;
    out.people.resize(0);
    if people.len == 0 {
        out.empty = true;
    } else {
        let n = min(people.len, MAX_PEOPLE);
        var idx: i64 = 0;
        while idx < n {
            out.people.push(people[idx]);
            idx += 1;
        }
    }
    out
}

fn with_conflicts(om: AgentOverlapMap, conflicts: const OverlapConflict[:]) -> AgentOverlapMap {
    var out = om;
    out.custom_data = true;
    out.conflicts.resize(0);
    let n = min(conflicts.len, MAX_CONFLICTS);
    var idx: i64 = 0;
    while idx < n {
        out.conflicts.push(conflicts[idx]);
        idx += 1;
    }
    out
}

fn with_loading(om: AgentOverlapMap, loading: bool) -> AgentOverlapMap {
    var out = om;
    out.loading = loading;
    out
}

fn with_empty(om: AgentOverlapMap, empty: bool) -> AgentOverlapMap {
    var out = om;
    out.empty = empty;
    out
}

fn set_loading(om: AgentOverlapMap&, loading: bool) {
    om.loading = loading;
}

fn is_loading(om: const AgentOverlapMap&) -> bool {
    om.loading
}

fn set_empty(om: AgentOverlapMap&, empty: bool) {
    om.empty = empty;
}

fn is_empty(om: const AgentOverlapMap&) -> bool {
    om.empty || om.people.len == 0
}

fn set_severity_filter(om: AgentOverlapMap&, has_filter: bool, sev: OverlapSeverity = OverlapSeverity.High) {
    om.has_severity_filter = has_filter;
    om.severity_filter = sev;
}

// Filter conflicts to those with at least one known person side, deduplicating sides per conflict by key.
fn valid_conflicts(om: const AgentOverlapMap&) -> OverlapConflict[..48] {
    var out: OverlapConflict[..48] = [];
    var ci: i64 = 0;
    while ci < om.conflicts.len && out.len < MAX_CONFLICTS {
        let src = om.conflicts[ci];
        var dedup: OverlapSide[..16] = [];
        var si: i64 = 0;
        while si < src.sides.len && dedup.len < MAX_SIDES_PER_CONFLICT {
            let item = src.sides[si];
            if find_person_idx(om.people, item.person_id) >= 0 {
                let sk = side_key(item);
                if !sides_contain_key(dedup, sk) {
                    dedup.push(item);
                }
            }
            si += 1;
        }
        if dedup.len > 0 {
            var copy = src;
            copy.sides = dedup;
            out.push(copy);
        }
        ci += 1;
    }
    out
}

// Build ordered agent slots for either two-sided desktop layout or single-column narrow layout.
fn build_slots(
    om: const AgentOverlapMap&,
    valid: const OverlapConflict[:],
    two_sided: bool,
) -> AgentSlot[..64] {
    var slots: AgentSlot[..64] = [];
    var ci: i64 = 0;
    while ci < valid.len {
        let cf = valid[ci];
        var si: i64 = 0;
        while si < cf.sides.len {
            let sd = cf.sides[si];
            let sk = side_key(sd);
            if find_slot_idx(slots, sk) < 0 && slots.len < MAX_SLOTS {
                let p_idx = find_person_idx(om.people, sd.person_id);
                if p_idx >= 0 {
                    let person_rec = om.people[p_idx];
                    let slot_ord = slots.len;
                    let is_left: bool = if !two_sided {
                        true
                    } else if !om.custom_data {
                        is_preferred_left_key(sk)
                    } else {
                        (slot_ord % 2) == 0
                    };
                    slots.push(AgentSlot {
                        key: sk,
                        person_id: person_rec.id,
                        first_name: first_word_name(person_rec.name),
                        full_name: person_rec.name,
                        note: person_rec.note,
                        has_note_zh: person_rec.has_note_zh,
                        note_zh: person_rec.note_zh,
                        agent_name: sd.agent_name,
                        harness: sd.harness,
                        color_idx: slot_ord,
                        left_col: is_left,
                    });
                }
            }
            si += 1;
        }
        ci += 1;
    }

    // Default dataset in two-sided mode uses canonical 9-slot vertical ordering and color assignment.
    if !om.custom_data && two_sided {
        var i: i64 = 1;
        while i < slots.len {
            let cur = slots[i];
            let cur_ord = default_slot_order(cur.key);
            var j = i;
            while j > 0 && default_slot_order(slots[j - 1].key) > cur_ord {
                slots[j] = slots[j - 1];
                j -= 1;
            }
            slots[j] = cur;
            i += 1;
        }
        var k: i64 = 0;
        while k < slots.len {
            slots[k].color_idx = k;
            k += 1;
        }
    }

    slots
}

// Return the count of remaining valid open conflicts.
fn conflict_count(om: const AgentOverlapMap&) -> i64 {
    valid_conflicts(om).len
}

// Return first names of teammates whose agents currently have zero conflicts ("In sync").
fn synced_people(om: const AgentOverlapMap&) -> OverlapName[..48] {
    let valid = valid_conflicts(om);
    var out: OverlapName[..48] = [];
    var pi: i64 = 0;
    while pi < om.people.len && out.len < MAX_PEOPLE {
        let pid = om.people[pi].id;
        var has_any = false;
        var ci: i64 = 0;
        while ci < valid.len {
            if conflict_has_person_id(valid[ci], pid) {
                has_any = true;
                break;
            }
            ci += 1;
        }
        if !has_any {
            out.push(OverlapName { buf: first_word_name(om.people[pi].name) });
        }
        pi += 1;
    }
    out
}

// Resolve a conflict by id, removing it from open conflicts, clearing modal/hover, showing toast, and emitting ConflictResolved.
fn resolve_conflict(om: AgentOverlapMap&, conflict_id: const u8[:]) {
    let target = buf48(conflict_id);
    var lbl = buf64(conflict_id);
    let pos = find_conflict_idx(om.conflicts, target);
    if pos >= 0 {
        lbl = om.conflicts[pos].label;
        var k = pos;
        while k + 1 < om.conflicts.len {
            om.conflicts[k] = om.conflicts[k + 1];
            k += 1;
        }
        om.conflicts.resize(om.conflicts.len - 1);
    }
    om.modal_kind = OverlapModalKind.None;
    om.modal_key.resize(0);
    om.hover_kind = OverlapHoverKind.None;
    om.hover_key.resize(0);
    om.toast_active = true;
    om.toast_label = lbl;
    om.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
    push_event(om, AgentOverlapMapEvent.ConflictResolved { conflict_id: target });
}

// Restore the default 9-person, 8-conflict dataset when using built-in data.
fn reset_defaults(om: AgentOverlapMap&) {
    if !om.custom_data {
        let people, conflicts = default_overlap_dataset();
        om.people = people;
        om.conflicts = conflicts;
        om.modal_kind = OverlapModalKind.None;
        om.modal_key.resize(0);
        om.hover_kind = OverlapHoverKind.None;
        om.hover_key.resize(0);
        om.has_severity_filter = false;
    }
}

// --- Visual, Color, Brand Artwork & Bezier Helpers (1:1 Rust Parity) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn severity_badge_bg(sev: OverlapSeverity, p: kui::ProPalette) -> kgpui::Hsla {
    match sev {
        High => p.red_soft,
        Medium => p.amber_soft,
        Low => p.chip,
    }
}

fn severity_badge_fg(sev: OverlapSeverity, p: kui::ProPalette) -> kgpui::Hsla {
    match sev {
        High => p.red_ink,
        Medium => p.amber_ink,
        Low => p.text,
    }
}

fn severity_stroke_color(sev: OverlapSeverity, p: kui::ProPalette) -> kgpui::Hsla {
    match sev {
        High => p.red,
        Medium => p.amber,
        Low => p.muted,
    }
}

fn slot_color(idx: i64, p: kui::ProPalette) -> kgpui::Hsla {
    let m = if idx >= 0 { idx % 9 } else { 0 };
    if m == 0 || m == 3 { return p.purple; }
    if m == 1 || m == 7 { return p.blue; }
    if m == 2 { return p.pink; }
    if m == 4 { return p.green; }
    if m == 5 { return p.orange; }
    if m == 6 { return p.cyan; }
    if p.dark { kui_ui::rgb(0x6e9eff) } else { kui_ui::rgb(0x3b6cf6) }
}

fn overlap_avatar_seed(harness: const u8[:], agent_name: const u8[:]) -> const u8[:] {
    if contains_ci_local(harness, "claude") || contains_ci_local(harness, "anthropic") {
        return "claude";
    }
    if contains_ci_local(harness, "gemini") { return "gemini"; }
    if contains_ci_local(harness, "deepseek") { return "deepseek"; }
    if contains_ci_local(harness, "mistral") { return "mistral"; }
    if contains_ci_local(harness, "qwen") { return "qwen"; }
    if contains_ci_local(harness, "codex")
        || contains_ci_local(harness, "openai")
        || contains_ci_local(harness, "gpt")
        || contains_ci_local(harness, "cursor")
    {
        return "gpt";
    }
    if contains_ci_local(agent_name, "claude")
        || contains_ci_local(agent_name, "opus")
        || contains_ci_local(agent_name, "sonnet")
        || contains_ci_local(agent_name, "docs")
    {
        return "claude";
    }
    if contains_ci_local(agent_name, "gemini") { return "gemini"; }
    "gpt"
}

fn has_bare_app_artwork(name: const u8[:]) -> bool {
    if kui::pro_app_artwork(name).len > 0 { return true; }
    let _, has_bm = kui::infer_app_brand(name);
    has_bm
}

// Bare multicolor/monochrome app/provider artwork without bordered tile (matches Rust `pro_app_artwork(name, side, cx)`).
fn render_bare_app_artwork(ui: kui_ui::Ui&, name: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    let art = kui::pro_app_artwork(name);
    if art.len > 0 {
        return kui_ui::svg_el(ui, art, side, 24.0, p.ink).flex_none();
    }
    let bm, has_bm = kui::infer_app_brand(name);
    if has_bm {
        return kui::brand_mark_el(ui, bm, side, p.ink).flex_none();
    }
    kui_ui::div(ui).flex_none()
}

// Paint solid or 18-dash horizontal S-curve cubic Bezier (exact match to `paint_dashed_cubic_bezier` in Rust).
fn paint_overlap_bezier(
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    dashed: bool,
    col: kgpui::Hsla,
    stroke_w: f32,
) {
    let mid_x = (x0 + x1) * 0.5;
    if dashed {
        let dashes: i64 = 18;
        let dashes_f: f32 = 18.0;
        var d: i64 = 0;
        while d < dashes {
            let t0 = d / dashes_f;
            let t1 = (d + 0.52) / dashes_f;
            let inv0 = 1.0 - t0;
            let ax = inv0 * inv0 * inv0 * x0
                + 3.0 * inv0 * inv0 * t0 * mid_x
                + 3.0 * inv0 * t0 * t0 * mid_x
                + t0 * t0 * t0 * x1;
            let ay = inv0 * inv0 * inv0 * y0
                + 3.0 * inv0 * inv0 * t0 * y0
                + 3.0 * inv0 * t0 * t0 * y1
                + t0 * t0 * t0 * y1;
            let inv1 = 1.0 - t1;
            let bx = inv1 * inv1 * inv1 * x0
                + 3.0 * inv1 * inv1 * t1 * mid_x
                + 3.0 * inv1 * t1 * t1 * mid_x
                + t1 * t1 * t1 * x1;
            let by = inv1 * inv1 * inv1 * y0
                + 3.0 * inv1 * inv1 * t1 * y0
                + 3.0 * inv1 * t1 * t1 * y1
                + t1 * t1 * t1 * y1;
            var seg = kui_ui::PathBuilder { .. };
            seg.move_to(kui_ui::point(ax, ay));
            seg.line_to(kui_ui::point(bx, by));
            seg.stroke_into(dl, stroke_w, col, true);
            d += 1;
        }
    } else {
        var pb = kui_ui::PathBuilder { .. };
        pb.move_to(kui_ui::point(x0, y0));
        pb.cubic_to(
            kui_ui::point(mid_x, y0),
            kui_ui::point(mid_x, y1),
            kui_ui::point(x1, y1),
        );
        pb.stroke_into(dl, stroke_w, col, true);
    }
}

// --- Shared Spring-Driven Tactile & Button Primitives ---

fn build_tactile_surface(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    fill_w: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .h_full()
        .flex_row()
        .items_center()
        .child(content);
    if fill_w {
        inner = inner.w_full();
    }

    var root = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .border_1()
        .border_color(bdr_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(inner);
    if fill_w {
        root = root.w_full();
    }
    root
}

fn build_small_pro_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    primary: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let base_bg = if primary { p.primary } else { p.card };
    let hov_bg = if primary {
        kui::pro_mix_color(p.primary, p.on_primary, 0.12)
    } else {
        p.chip_hover
    };
    let bg_c = kui::pro_mix_color(base_bg, hov_bg, hov);
    let fg_c = if primary { p.on_primary } else { p.ink };
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var row = kui_ui::div(ui)
        .relative()
        .top(dy)
        .h_full()
        .px_pad(9.0)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        row = row.child(kui::pro_icon(ui, icon, 13.0, fg_c).flex_none());
    }
    row = row.child(
        kui_ui::text_el(ui, label)
            .text_size(12.5)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap(),
    );

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(28.0)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(row);
    if !primary {
        btn = btn.border_1().border_color(p.line_strong);
    }
    btn
}

fn build_close_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg_c = kui::pro_mix_color(p.muted, p.ink, hov * 0.75);
    let icon_px: f32 = if rm { 13.0 } else { 13.0 * (1.0 - 0.10 * prs) };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(24.0)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, kui::ProIcon.Close, icon_px, fg_c).flex_none())
}

// --- Filtered Conflict Slice Helper ---

fn filter_conflicts_by_severity(
    all_valid: const OverlapConflict[:],
    has_filter: bool,
    sev: OverlapSeverity,
) -> OverlapConflict[..48] {
    var out: OverlapConflict[..48] = [];
    var idx: i64 = 0;
    while idx < all_valid.len && out.len < MAX_CONFLICTS {
        if !has_filter || all_valid[idx].severity == sev {
            out.push(all_valid[idx]);
        }
        idx += 1;
    }
    out
}

fn active_filter_tab_idx(om: const AgentOverlapMap&) -> i64 {
    if !om.has_severity_filter { return 0; }
    match om.severity_filter {
        High => 1,
        Medium => 2,
        Low => 3,
    }
}

fn apply_filter_tab_idx(om: AgentOverlapMap&, tab_idx: i64) {
    if tab_idx <= 0 {
        om.has_severity_filter = false;
    } else if tab_idx == 1 {
        om.has_severity_filter = true;
        om.severity_filter = OverlapSeverity.High;
    } else if tab_idx == 2 {
        om.has_severity_filter = true;
        om.severity_filter = OverlapSeverity.Medium;
    } else {
        om.has_severity_filter = true;
        om.severity_filter = OverlapSeverity.Low;
    }
}

// --- Layout Signature Helper (Locks Bezier Curves to Laid-Out Bounds cleanly) ---

fn compute_layout_sig(
    two_sided: bool,
    container_w: f32,
    valid: const OverlapConflict[:],
    slots: const AgentSlot[:],
    tab_idx: i64,
) -> u64 {
    var h: u64 = 14695981039346656037;
    h ^= if two_sided { 1 } else { 0 };
    h *= 1099511628211;
    let w_bucket = max(0, floor(container_w + 0.5) as i64) as u64;
    h ^= w_bucket;
    h *= 1099511628211;
    h ^= (tab_idx as u64);
    h *= 1099511628211;
    h ^= (valid.len as u64);
    h *= 1099511628211;
    h ^= (slots.len as u64);
    h *= 1099511628211;
    var ci: i64 = 0;
    while ci < valid.len {
        h ^= kui_ui::eid_hash(valid[ci].id);
        h *= 1099511628211;
        ci += 1;
    }
    if h == 0 { return 1; }
    h
}

// --- Pre-Render Pointer & Keyboard Interaction Pass (Zero 1-Frame Stale Updates) ---

fn restore_card_focus(ui: kui_ui::Ui&, target: u64, keyboard: bool) {
    ui.focused_eid = target;
    ui.focus_visible = keyboard;
    ui.kg_state.focus = target as i64;
    ui.kg_state.keyboard = keyboard;
}

fn is_control_activated(ui: const kui_ui::Ui&, eid: u64, key_activate: bool) -> bool {
    ui.was_clicked(eid) || (key_activate && ui.is_focused(eid))
}

fn handle_interactions(
    om: AgentOverlapMap&,
    ui: kui_ui::Ui&,
    base: u64,
    two_sided: bool,
) {
    let key_escape = ui.key_pressed_named("Escape") || ui.key_pressed_named("escape");
    let key_activate = ui.key_pressed_named("Return")
        || ui.key_pressed_named("Enter")
        || ui.key_pressed_named("enter")
        || ui.key_pressed_named("Space")
        || ui.key_pressed_named(" ")
        || ui.key_pressed_named("space");
    let key_left = ui.key_pressed_named("Left") || ui.key_pressed_named("ArrowLeft");
    let key_right = ui.key_pressed_named("Right") || ui.key_pressed_named("ArrowRight");

    // 1. Active modal intercepts Escape, scrim click, close/keep/resolve actions, and agent-dialog conflict rows.
    if om.modal_kind != OverlapModalKind.None {
        if key_escape {
            om.modal_kind = OverlapModalKind.None;
            om.modal_key.resize(0);
            om.hover_kind = OverlapHoverKind.None;
            om.hover_key.resize(0);
            restore_card_focus(ui, base, true);
            return;
        }
        if ui.was_clicked(scrim_eid(base)) {
            om.modal_kind = OverlapModalKind.None;
            om.modal_key.resize(0);
            om.hover_kind = OverlapHoverKind.None;
            om.hover_key.resize(0);
            restore_card_focus(ui, base, false);
            return;
        }
        if om.modal_kind == OverlapModalKind.Conflict {
            if is_control_activated(ui, close_cdlg_eid(base), key_activate)
                || is_control_activated(ui, keep_btn_eid(base), key_activate)
            {
                let kb = key_activate && (ui.is_focused(close_cdlg_eid(base)) || ui.is_focused(keep_btn_eid(base)));
                om.modal_kind = OverlapModalKind.None;
                om.modal_key.resize(0);
                om.hover_kind = OverlapHoverKind.None;
                om.hover_key.resize(0);
                restore_card_focus(ui, base, kb);
                return;
            }
            if is_control_activated(ui, resolve_btn_eid(base), key_activate) {
                let kb = key_activate && ui.is_focused(resolve_btn_eid(base));
                let target_cid = om.modal_key;
                om.resolve_conflict(target_cid);
                restore_card_focus(ui, base, kb);
                return;
            }
        } else if om.modal_kind == OverlapModalKind.Agent {
            if is_control_activated(ui, close_adlg_eid(base), key_activate) {
                let kb = key_activate && ui.is_focused(close_adlg_eid(base));
                om.modal_kind = OverlapModalKind.None;
                om.modal_key.resize(0);
                om.hover_kind = OverlapHoverKind.None;
                om.hover_key.resize(0);
                restore_card_focus(ui, base, kb);
                return;
            }
            let all_valid = valid_conflicts(om);
            var ci: i64 = 0;
            while ci < all_valid.len {
                let cf = all_valid[ci];
                if conflict_has_side_key(cf, om.modal_key) {
                    let reid = arel_eid(base, cf.id);
                    if is_control_activated(ui, reid, key_activate) {
                        om.modal_kind = OverlapModalKind.Conflict;
                        om.modal_key = buf120(cf.id);
                        push_event(om, AgentOverlapMapEvent.ConflictSelected { conflict_id: cf.id });
                        return;
                    }
                }
                ci += 1;
            }
        }
        om.hover_kind = OverlapHoverKind.None;
        om.hover_key.resize(0);
        return;
    }

    // 2. Severity filter tabs (click, Return/Space, or Left/Right arrows when tab focused)
    let all_valid_pre = valid_conflicts(om);
    if all_valid_pre.len > 0 {
        var fi: i64 = 0;
        while fi < 4 {
            let teid = ftab_eid(base, fi);
            if is_control_activated(ui, teid, key_activate) {
                apply_filter_tab_idx(om, fi);
                if key_activate && ui.is_focused(teid) {
                    restore_card_focus(ui, teid, true);
                }
                break;
            }
            if ui.is_focused(teid) && (key_left || key_right) {
                let next_fi = if key_right { (fi + 1) % 4 } else { (fi + 3) % 4 };
                apply_filter_tab_idx(om, next_fi);
                restore_card_focus(ui, ftab_eid(base, next_fi), true);
                break;
            }
            fi += 1;
        }
    }

    let valid = filter_conflicts_by_severity(all_valid_pre, om.has_severity_filter, om.severity_filter);

    // 3. All-clear reset button (only when built-in data and 0 visible conflicts)
    if valid.len == 0 {
        if !om.custom_data && is_control_activated(ui, reset_all_eid(base), key_activate) {
            om.reset_defaults();
        }
        om.hover_kind = OverlapHoverKind.None;
        om.hover_key.resize(0);
        return;
    }

    let slots = build_slots(om, valid, two_sided);

    // 4. Agent chip click / keyboard activation
    var si: i64 = 0;
    while si < slots.len {
        let sl = slots[si];
        let ceid = chip_eid(base, sl.key);
        if is_control_activated(ui, ceid, key_activate) {
            om.modal_kind = OverlapModalKind.Agent;
            om.modal_key = sl.key;
            push_event(om, AgentOverlapMapEvent.AgentSelected {
                person_id: sl.person_id,
                agent_name: sl.agent_name,
            });
            return;
        }
        si += 1;
    }

    // 5. Conflict badge click / keyboard activation
    var bi: i64 = 0;
    while bi < valid.len {
        let cf = valid[bi];
        let beid = badge_eid(base, cf.id);
        if is_control_activated(ui, beid, key_activate) {
            om.modal_kind = OverlapModalKind.Conflict;
            om.modal_key = buf120(cf.id);
            push_event(om, AgentOverlapMapEvent.ConflictSelected { conflict_id: cf.id });
            return;
        }
        bi += 1;
    }

    // 6. Live hover spotlight detection across agent chips and conflict badges
    var next_hov_kind = OverlapHoverKind.None;
    var next_hov_key: u8[..120] = [];
    var hsi: i64 = 0;
    while hsi < slots.len {
        let sk = slots[hsi].key;
        if ui.is_hovered(chip_eid(base, sk)) {
            next_hov_kind = OverlapHoverKind.Agent;
            next_hov_key = sk;
        }
        hsi += 1;
    }
    var hbi: i64 = 0;
    while hbi < valid.len {
        let cid = valid[hbi].id;
        if ui.is_hovered(badge_eid(base, cid)) {
            next_hov_kind = OverlapHoverKind.Conflict;
            next_hov_key = buf120(cid);
        }
        hbi += 1;
    }
    om.hover_kind = next_hov_kind;
    om.hover_key = next_hov_key;
}

// --- Loading & Empty Views (1:1 Rust Parity) ---

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    container_w: f32,
    boot_secs: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let elapsed_ms = max(0.0, (kui_ui::now_secs() - boot_secs) as f32) * 1000.0;
    let raw_phase = elapsed_ms / 1200.0;
    let phase = raw_phase - floor(raw_phase);
    if !rm {
        ui.request_animation_frame();
    }
    let right_bar_w = min(240.0, max(120.0, container_w - 44.0));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .busy(true)
        .w_full()
        .p(22.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .gap(20.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 150.0, 20.0, 6.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, right_bar_w, 16.0, 5.0, phase)),
        )
        .child(
            kui::pro_skeleton_bar_shimmer(ui, 720.0, 300.0, 10.0, phase)
                .id_u64(loading_body_eid(base))
                .w_full(),
        )
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .child(
            kui::pro_empty_state(
                ui,
                kui::ProIcon.Users,
                kui::tr(ui, "No team agents connected", "暂无已连接的团队智能体"),
                kui::tr(
                    ui,
                    "Add teammates and active coding agents to detect overlapping edits and contradicting assumptions.",
                    "添加团队成员与编程智能体后，即可自动检测跨会话的文件冲突与重复工作。",
                ),
            )
            .id_u64(empty_eid(base)),
        )
}

// --- Header & Severity Filter Tabs (with `pro_rolling_value` + `pro_pill_indicator`) ---

fn build_filter_tabs(
    ui: kui_ui::Ui&,
    base: u64,
    active_idx: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let tabs_surf = sev_tabs_eid(base);
    let sel_tab_eid = ftab_eid(base, active_idx);
    let pill_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { p.card };

    var bar = kui_ui::div(ui)
        .id_u64(tabs_surf)
        .role(kgpui::Role.TabList)
        .relative()
        .p(2.0)
        .rounded(8.0)
        .bg(p.subtle)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            tabs_surf,
            sel_tab_eid,
            6.0,
            pill_bg,
            p.line,
            !p.dark,
        ));

    var fi: i64 = 0;
    while fi < 4 {
        let teid = ftab_eid(base, fi);
        let active = active_idx == fi;
        let hovered = ui.is_hovered(teid);
        let lbl: const u8[:] = if fi == 0 {
            kui::tr(ui, "All", "全部")
        } else if fi == 1 {
            severity_legend_label(ui, OverlapSeverity.High)
        } else if fi == 2 {
            severity_legend_label(ui, OverlapSeverity.Medium)
        } else {
            severity_legend_label(ui, OverlapSeverity.Low)
        };
        let fg_c = if active || hovered { p.strong } else { p.muted };

        var tab = kui_ui::div(ui)
            .id_u64(teid)
            .role(kgpui::Role.Tab)
            .aria_label(lbl)
            .selected(active)
            .tab_index(if active { 0 } else { -1 })
            .relative()
            .h(24.0)
            .px_pad(8.0)
            .rounded(6.0)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(5.0);

        if fi > 0 {
            let dot_c = if fi == 1 { p.red } else if fi == 2 { p.amber } else { p.faint };
            tab = tab.child(kui_ui::div(ui).size(6.0).rounded_full().bg(dot_c).flex_none());
        }

        var t_el = kui_ui::text_el(ui, lbl)
            .text_size(11.5)
            .text_color(fg_c)
            .whitespace_nowrap();
        if active {
            t_el = t_el.font_medium();
        }
        tab = tab.child(t_el);
        bar = bar.child(tab);
        fi += 1;
    }

    bar
}

fn build_header(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    visible_count: i64,
    show_filters: bool,
    active_filter_idx: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let shown_cnt, cnt_dy = kui::pro_rolling_value(ui, cnt_eid(base), visible_count);
    let disp_cnt = max(0, floor(shown_cnt + 0.5) as i64);

    let count_pill = kui_ui::div(ui)
        .h(20.0)
        .px_pad(7.0)
        .rounded(6.0)
        .bg(p.chip)
        .flex_none()
        .overflow_hidden()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, str(disp_cnt))
                .relative()
                .top(cnt_dy)
                .text_size(12.0)
                .font_medium()
                .text_color(p.muted)
                .whitespace_nowrap(),
        );

    var header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, title_str)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                )
                .child(count_pill),
        );

    if show_filters {
        header = header.child(build_filter_tabs(ui, base, active_filter_idx, p));
    }

    header
}

// --- Modal Dialogs (1:1 Rust Parity) ---

fn build_conflict_dialog(
    ui: kui_ui::Ui&,
    base: u64,
    cf: const OverlapConflict&,
    slots: const AgentSlot[:],
    custom_data: bool,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let disp_lbl = display_conflict_label(ui, custom_data, cf.label);
    let disp_title = display_conflict_title(cf, custom_data, zh);
    let sev_bg = severity_badge_bg(cf.severity, p);
    let sev_fg = severity_badge_fg(cf.severity, p);

    let close_btn = build_close_icon_btn(
        ui,
        close_cdlg_eid(base),
        kui::tr(ui, "Close conflict card", "关闭冲突卡片"),
        p,
        rm,
    );

    var involved = kui_ui::div(ui)
        .w_full()
        .pt(8.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(6.0);

    var si: i64 = 0;
    while si < cf.sides.len {
        let sk = side_key(cf.sides[si]);
        let sl_idx = find_slot_idx(slots, sk);
        if sl_idx >= 0 {
            let sl = slots[sl_idx];
            let col = slot_color(sl.color_idx, p);
            let sl_note = display_slot_note(sl, custom_data, zh);
            let avatar = kui::agent_avatar(
                ui,
                overlap_avatar_seed(sl.harness, sl.agent_name),
                22.0,
                col,
                false,
            );

            var top_row = kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(5.0)
                .child(
                    kui_ui::text_el(ui, sl.full_name)
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                );
            if has_bare_app_artwork(sl.harness) {
                top_row = top_row.child(render_bare_app_artwork(ui, sl.harness, 11.5, p));
            }
            top_row = top_row.child(
                kui_ui::text_el(ui, sl.agent_name)
                    .text_size(11.5)
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            );

            var info_col = kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(top_row);
            if sl_note.len > 0 {
                info_col = info_col.child(
                    kui_ui::text_el(ui, sl_note)
                        .text_size(11.5)
                        .text_color(p.muted)
                        .truncate(),
                );
            }

            involved = involved.child(
                kui_ui::div(ui)
                    .w_full()
                    .p(6.0)
                    .rounded(7.0)
                    .bg(p.subtle)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(avatar)
                    .child(info_col),
            );
        }
        si += 1;
    }

    kui_ui::div(ui)
        .id_u64(conflict_dlg_eid(base))
        .role(kgpui::Role.Dialog)
        .aria_label(disp_lbl)
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .p(12.0)
        .flex_col()
        .gap(9.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(7.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(7.0)
                        .child(
                            kui_ui::div(ui)
                                .h(21.0)
                                .px_pad(8.0)
                                .rounded(5.0)
                                .bg(sev_bg)
                                .flex_none()
                                .flex_row()
                                .items_center()
                                .child(
                                    kui_ui::text_el(ui, disp_lbl)
                                        .text_size(11.5)
                                        .font_medium()
                                        .text_color(sev_fg)
                                        .whitespace_nowrap(),
                                ),
                        )
                        .child(
                            kui_ui::text_el(ui, severity_legend_label(ui, cf.severity))
                                .text_size(11.5)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                )
                .child(close_btn),
        )
        .child(
            kui_ui::text_el(ui, disp_title)
                .text_size(12.5)
                .line_height(18.0)
                .text_color(p.ink),
        )
        .child(involved)
        .child(
            kui_ui::div(ui)
                .w_full()
                .pt(6.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .flex_wrap()
                .justify_end()
                .gap(6.0)
                .child(build_small_pro_btn(
                    ui,
                    keep_btn_eid(base),
                    kui::tr(ui, "Keep watching", "继续观察"),
                    false,
                    kui::ProIcon.Check,
                    false,
                    p,
                    rm,
                ))
                .child(build_small_pro_btn(
                    ui,
                    resolve_btn_eid(base),
                    kui::tr(ui, "Resolve conflict", "标记已解决"),
                    true,
                    kui::ProIcon.Check,
                    true,
                    p,
                    rm,
                )),
        )
}

fn build_agent_dialog(
    ui: kui_ui::Ui&,
    base: u64,
    sl: const AgentSlot&,
    all_valid: const OverlapConflict[:],
    custom_data: bool,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let col = slot_color(sl.color_idx, p);
    let sl_note = display_slot_note(sl, custom_data, zh);
    let close_btn = build_close_icon_btn(
        ui,
        close_adlg_eid(base),
        kui::tr(ui, "Close agent card", "关闭智能体卡片"),
        p,
        rm,
    );

    var list = kui_ui::div(ui)
        .w_full()
        .pt(8.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(6.0);

    var ci: i64 = 0;
    while ci < all_valid.len {
        let rc = all_valid[ci];
        if conflict_has_side_key(rc, sl.key) {
            let sbg = severity_badge_bg(rc.severity, p);
            let sfg = severity_badge_fg(rc.severity, p);
            let row_lbl = display_conflict_label(ui, custom_data, rc.label);
            let row_title = display_conflict_title(rc, custom_data, zh);
            let row_body = kui_ui::div(ui)
                .w_full()
                .p(7.0)
                .flex_col()
                .gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::div(ui)
                                .h(19.0)
                                .px_pad(6.0)
                                .rounded(4.0)
                                .bg(sbg)
                                .flex_none()
                                .flex_row()
                                .items_center()
                                .child(
                                    kui_ui::text_el(ui, row_lbl)
                                        .text_size(11.0)
                                        .font_medium()
                                        .text_color(sfg)
                                        .whitespace_nowrap(),
                                ),
                        )
                        .child(
                            kui_ui::text_el(ui, severity_legend_label(ui, rc.severity))
                                .text_size(11.0)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                )
                .child(
                    kui_ui::text_el(ui, row_title)
                        .text_size(12.0)
                        .line_height(16.5)
                        .text_color(p.text),
                );
            let row_btn = build_tactile_surface(
                ui,
                arel_eid(base, rc.id),
                str(row_lbl, " — ", row_title),
                7.0,
                p.subtle,
                p.hover,
                kgpui::transparent_black(),
                p.line_strong,
                false,
                true,
                row_body,
                p,
                rm,
            );
            list = list.child(row_btn);
        }
        ci += 1;
    }

    var sub_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(4.0);
    if has_bare_app_artwork(sl.harness) {
        sub_row = sub_row.child(render_bare_app_artwork(ui, sl.harness, 11.5, p));
    }
    sub_row = sub_row.child(
        kui_ui::text_el(ui, sl.agent_name)
            .text_size(11.5)
            .text_color(p.muted)
            .whitespace_nowrap(),
    );

    var dlg = kui_ui::div(ui)
        .id_u64(agent_dlg_eid(base))
        .role(kgpui::Role.Dialog)
        .aria_label(str(sl.full_name, " · ", sl.agent_name))
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .p(12.0)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::agent_avatar(
                    ui,
                    overlap_avatar_seed(sl.harness, sl.agent_name),
                    26.0,
                    col,
                    false,
                ))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, sl.full_name)
                                .text_size(13.5)
                                .font_medium()
                                .text_color(p.strong)
                                .truncate(),
                        )
                        .child(sub_row),
                )
                .child(close_btn),
        );

    if sl_note.len > 0 {
        dlg = dlg.child(
            kui_ui::text_el(ui, sl_note)
                .text_size(12.0)
                .text_color(p.text),
        );
    }

    dlg.child(list)
}

// --- Floating Timed Toast Banner (`pro_timed_toast`) ---

fn build_toast_layer(
    ui: kui_ui::Ui&,
    base: u64,
    om: AgentOverlapMap&,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El, bool {
    if !om.toast_active {
        return kui_ui::div(ui).absolute(), false;
    }
    let disp_lbl = display_conflict_label(ui, om.custom_data, om.toast_label);
    let msg = str(kui::tr(ui, "Resolved overlap", "已解决冲突"), " (", disp_lbl, ")");
    let tid = toast_eid(base);

    if !rm {
        let now = kui_ui::now_secs();
        let hovered = ui.is_hovered(tid);
        let eff_age = max(
            0.0,
            ((if hovered && om.toast_timer.hover_start >= 0.0 {
                om.toast_timer.hover_start
            } else {
                now
            }) - om.toast_timer.started
                - om.toast_timer.paused) as f32,
        );
        if eff_age >= 2.60 {
            om.toast_active = false;
            return kui_ui::div(ui).absolute(), false;
        }
        return kui::pro_timed_toast(ui, tid, om.toast_timer, msg), true;
    }

    let age = max(0.0, (kui_ui::now_secs() - om.toast_timer.started) as f32);
    if age >= 2.60 {
        om.toast_active = false;
        return kui_ui::div(ui).absolute(), false;
    }
    let static_toast = kui_ui::div(ui)
        .id_u64(tid)
        .role(kgpui::Role.Status)
        .aria_label(msg)
        .absolute()
        .bottom(16.0)
        .right(16.0)
        .h(34.0)
        .px_pad(12.0)
        .rounded(8.0)
        .bg(kui_ui::rgb(if p.dark { 0x232327 } else { 0x18181b }))
        .border_1()
        .border_color(if p.dark { p.line_strong } else { kgpui::white().opacity(0.12) })
        .shadow_md()
        .flex_row()
        .items_center()
        .gap(7.0)
        .child(kui::pro_check_draw(ui, eid_key(tid, "check"), true, 15.0, false, p.green))
        .child(
            kui_ui::text_el(ui, msg)
                .text_size(12.5)
                .font_medium()
                .text_color(kgpui::white())
                .whitespace_nowrap(),
        );
    return static_toast, true;
}

// --- Bezier Curve Canvas Builder (Measured Bounds + Analytical First-Frame Fallback) ---

fn build_curves_canvas(
    ui: kui_ui::Ui&,
    base: u64,
    valid: const OverlapConflict[:],
    slots: const AgentSlot[:],
    inner_w: f32,
    two_sided: bool,
    chip_w: f32,
    foc_kind: OverlapHoverKind,
    foc_key: const u8[:],
    custom_data: bool,
    use_measured: bool,
    diag_b: kui_ui::Bounds,
    p: kui::ProPalette,
) -> kui_ui::El {
    let chip_h: f32 = 36.0;
    let chip_gap: f32 = 12.0;
    let badge_h: f32 = 24.0;
    let badge_gap: f32 = 15.0;
    let col_gap: f32 = if two_sided { 20.0 } else { 14.0 };

    // Precompute analytical fallback centers matching exact flex column geometry
    var left_cnt: i64 = 0;
    var right_cnt: i64 = 0;
    var si_c: i64 = 0;
    while si_c < slots.len {
        if slots[si_c].left_col || !two_sided {
            left_cnt += 1;
        } else {
            right_cnt += 1;
        }
        si_c += 1;
    }
    let left_h: f32 = if left_cnt > 0 { left_cnt * chip_h + (left_cnt - 1) * chip_gap } else { 0.0 };
    let right_h: f32 = if two_sided && right_cnt > 0 { right_cnt * chip_h + (right_cnt - 1) * chip_gap } else { 0.0 };
    let mid_h: f32 = if valid.len > 0 { valid.len * badge_h + (valid.len - 1) * badge_gap } else { 0.0 };
    let est_h = max(left_h, max(right_h, mid_h)) + 12.0;

    let canvas_w: f32 = if use_measured && diag_b.size.width > 20.0 { diag_b.size.width } else { inner_w };
    let canvas_h: f32 = if use_measured && diag_b.size.height > 20.0 { diag_b.size.height } else { est_h };

    let left_y0 = (canvas_h - left_h) * 0.5;
    let right_y0 = (canvas_h - right_h) * 0.5;
    let mid_y0 = (canvas_h - mid_h) * 0.5;
    let mid_cx: f32 = if two_sided {
        canvas_w * 0.5
    } else {
        let mid_start = chip_w + col_gap;
        mid_start + max(0.0, canvas_w - mid_start) * 0.5
    };

    var fb_slot_cy: f32[..64] = [];
    var fb_slot_l: f32[..64] = [];
    var fb_slot_r: f32[..64] = [];
    var li_ord: i64 = 0;
    var ri_ord: i64 = 0;
    var si: i64 = 0;
    while si < slots.len {
        if slots[si].left_col || !two_sided {
            fb_slot_cy.push(left_y0 + li_ord * (chip_h + chip_gap) + chip_h * 0.5);
            fb_slot_l.push(0.0);
            fb_slot_r.push(chip_w);
            li_ord += 1;
        } else {
            fb_slot_cy.push(right_y0 + ri_ord * (chip_h + chip_gap) + chip_h * 0.5);
            fb_slot_l.push(max(0.0, canvas_w - chip_w));
            fb_slot_r.push(canvas_w);
            ri_ord += 1;
        }
        si += 1;
    }

    var dl = kui_ui::DrawList { .. };
    var ci: i64 = 0;
    while ci < valid.len {
        let cf = valid[ci];
        let disp_lbl = display_conflict_label(ui, custom_data, cf.label);
        let est_bw = kui_ui::measure_text_width(disp_lbl, 12.5, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Regular) + 22.0;

        var by = mid_y0 + ci * (badge_h + badge_gap) + badge_h * 0.5;
        var bl = mid_cx - est_bw * 0.5;
        var br = mid_cx + est_bw * 0.5;
        if use_measured {
            let b_rect = ui.bounds_of(badge_eid(base, cf.id));
            if b_rect.size.width > 1.0 && b_rect.size.height > 1.0 {
                by = (b_rect.origin.y + b_rect.size.height * 0.5) - diag_b.origin.y;
                bl = b_rect.origin.x - diag_b.origin.x;
                br = (b_rect.origin.x + b_rect.size.width) - diag_b.origin.x;
            }
        }
        let b_cx = (bl + br) * 0.5;

        let base_col = severity_stroke_color(cf.severity, p);
        let is_low = cf.severity == OverlapSeverity.Low;
        let base_rest: f32 = if is_low { 0.28 } else { 0.44 };

        var k: i64 = 0;
        while k < cf.sides.len {
            let sk = side_key(cf.sides[k]);
            let sl_idx = find_slot_idx(slots, sk);
            if sl_idx >= 0 {
                var sy = fb_slot_cy[sl_idx];
                var sl_left = fb_slot_l[sl_idx];
                var sl_right = fb_slot_r[sl_idx];
                if use_measured {
                    let s_rect = ui.bounds_of(chip_eid(base, sk));
                    if s_rect.size.width > 1.0 && s_rect.size.height > 1.0 {
                        sy = (s_rect.origin.y + s_rect.size.height * 0.5) - diag_b.origin.y;
                        sl_left = s_rect.origin.x - diag_b.origin.x;
                        sl_right = (s_rect.origin.x + s_rect.size.width) - diag_b.origin.x;
                    }
                }
                let s_cx = (sl_left + sl_right) * 0.5;
                let x0: f32 = if s_cx <= b_cx { sl_right } else { sl_left };
                let x1: f32 = if s_cx <= b_cx { bl } else { br };

                let is_lit = (foc_kind == OverlapHoverKind.Conflict && bytes_eq(foc_key, cf.id))
                    || (foc_kind == OverlapHoverKind.Agent && bytes_eq(foc_key, sk));
                let is_dim = foc_kind != OverlapHoverKind.None && !is_lit;
                let target_alpha: f32 = if is_lit { 0.90 } else if is_dim { 0.10 } else { base_rest };
                let target_w: f32 = if is_lit { 1.85 } else { 1.25 };

                let sp_a = kui::pro_spring_f32(ui, edge_alpha_eid(base, cf.id, sk), target_alpha, 0.22);
                let sp_w = kui::pro_spring_f32(ui, edge_width_eid(base, cf.id, sk), target_w, 0.20);

                paint_overlap_bezier(dl, x0, sy, x1, by, is_low, base_col.opacity(sp_a), sp_w);
            }
            k += 1;
        }
        ci += 1;
    }

    kui_ui::canvas_el(ui, canvas_w, canvas_h, dl.vertices)
        .id_u64(curves_eid(base))
        .absolute()
        .left(0.0)
        .top(0.0)
}

// --- Main Render Entry Point ---

fn render(om: AgentOverlapMap&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(om.id_str());

    let title_str: const u8[:] = if om.has_title {
        om.title_buf
    } else {
        kui::tr(ui, "Agent overlaps", "智能体工作重叠")
    };

    // Measure laid-out card width (responsive w_full(), zero mobile overflow).
    let measured = ui.bounds_of(base).size.width;
    let container_w: f32 = if measured > 20.0 {
        if abs(om.measured_width - measured) > 1.0 {
            om.measured_width = measured;
            ui.request_animation_frame();
        }
        measured
    } else if ui.viewport_w > 20.0 {
        om.measured_width = ui.viewport_w;
        ui.viewport_w
    } else {
        om.measured_width
    };
    let two_sided = container_w >= 580.0;

    if om.loading {
        return build_loading_view(ui, base, title_str, container_w, om.boot_secs, p, rm);
    }

    if om.empty || om.people.len == 0 {
        return build_empty_view(ui, base, title_str);
    }

    // Handle pointer clicks, Escape/Return/Space/Arrow keys, and hover BEFORE building UI (zero 1-frame lag).
    handle_interactions(om, ui, base, two_sided);

    if om.modal_kind != OverlapModalKind.None {
        om.last_modal_kind = om.modal_kind;
        om.last_modal_key = om.modal_key;
    }

    let all_valid = valid_conflicts(om);
    let valid = filter_conflicts_by_severity(all_valid, om.has_severity_filter, om.severity_filter);
    let active_tab = active_filter_tab_idx(om);
    let header = build_header(ui, base, title_str, valid.len, all_valid.len > 0, active_tab, p);

    // All-clear or empty-filter view (filter tabs hidden when 0 open conflicts remain in `all_valid`).
    if valid.len == 0 {
        var clear_body = kui_ui::div(ui)
            .w_full()
            .py_pad(28.0)
            .flex_col()
            .items_center()
            .gap(10.0)
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "No overlaps right now — everyone’s agents are in sync.",
                        "当前没有任何冲突——所有成员的智能体均保持同步。",
                    ),
                )
                .text_size(13.0)
                .text_color(p.muted)
                .text_center(),
            );
        if !om.custom_data {
            clear_body = clear_body.child(build_small_pro_btn(
                ui,
                reset_all_eid(base),
                kui::tr(ui, "Reset sample overlaps", "恢复示例冲突"),
                true,
                kui::ProIcon.Refresh,
                false,
                p,
                rm,
            ));
        }

        var clear_card = kui_ui::div(ui)
            .id_u64(base)
            .role(kgpui::Role.Region)
            .aria_label(title_str)
            .w_full()
            .p(22.0)
            .rounded(14.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .shadow(pro_card_shadow_token(p.dark))
            .relative()
            .overflow_hidden()
            .flex_col()
            .gap(18.0)
            .child(header)
            .child(clear_body);

        let toast_el, has_toast = build_toast_layer(ui, base, om, p, rm);
        if has_toast {
            clear_card = clear_card.child(toast_el);
        }
        return clear_card;
    }

    let slots = build_slots(om, valid, two_sided);
    let synced = synced_people(om);

    // Active spotlight focus: live hover takes precedence over open modal
    var foc_kind = om.hover_kind;
    var foc_key = om.hover_key;
    if foc_kind == OverlapHoverKind.None {
        if om.modal_kind == OverlapModalKind.Conflict {
            foc_kind = OverlapHoverKind.Conflict;
            foc_key = om.modal_key;
        } else if om.modal_kind == OverlapModalKind.Agent {
            foc_kind = OverlapHoverKind.Agent;
            foc_key = om.modal_key;
        }
    }

    // Track layout signature so Bezier curves request 1 settlement frame after mount / resize / filter change
    let layout_sig = compute_layout_sig(two_sided, container_w, valid, slots, active_tab);
    let diag_b = ui.bounds_of(diagram_eid(base));
    let layout_changed = om.last_layout_sig != layout_sig;
    if layout_changed || diag_b.size.width <= 20.0 {
        om.last_layout_sig = layout_sig;
        ui.request_animation_frame();
    }
    let use_measured = !layout_changed && diag_b.size.width > 20.0 && diag_b.size.height > 20.0;

    let inner_w = max(240.0, container_w - 44.0);
    let chip_w: f32 = if two_sided { 214.0 } else { 172.0 };
    let chip_bg = if p.dark { kui_ui::rgb(0x1f1f23) } else { kui_ui::rgb(0xffffff) };

    // Build Bezier curves canvas (behind left/mid/right flex columns)
    let curves_canvas = build_curves_canvas(
        ui,
        base,
        valid,
        slots,
        inner_w,
        two_sided,
        chip_w,
        foc_kind,
        foc_key,
        om.custom_data,
        use_measured,
        diag_b,
        p,
    );

    // Build agent chips in left_col (all slots when !two_sided) and right_col (only when two_sided)
    var left_col = kui_ui::div(ui)
        .id_u64(left_col_eid(base))
        .flex_none()
        .flex_col()
        .justify_center()
        .gap(12.0);
    var right_col = kui_ui::El { idx: -1, ui: ui };
    if two_sided {
        right_col = kui_ui::div(ui)
            .id_u64(right_col_eid(base))
            .flex_none()
            .flex_col()
            .justify_center()
            .gap(12.0);
    }

    var si: i64 = 0;
    while si < slots.len {
        let sl = slots[si];
        let col = slot_color(sl.color_idx, p);
        let is_sel = om.modal_kind == OverlapModalKind.Agent && bytes_eq(om.modal_key, sl.key);
        var dimmed = false;
        if foc_kind == OverlapHoverKind.Agent {
            dimmed = !bytes_eq(foc_key, sl.key);
        } else if foc_kind == OverlapHoverKind.Conflict {
            let f_ci = find_conflict_idx(valid, foc_key);
            if f_ci >= 0 {
                dimmed = !conflict_has_side_key(valid[f_ci], sl.key);
            }
        }
        let op = kui::pro_spring_f32(ui, chip_op_eid(base, sl.key), if dimmed { 0.28 } else { 1.0 }, 0.22);

        var harness_row = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(5.0)
            .min_w_0();
        if two_sided {
            harness_row = harness_row.flex_1();
        }
        if has_bare_app_artwork(sl.harness) {
            harness_row = harness_row.child(render_bare_app_artwork(ui, sl.harness, 13.0, p));
        }
        if two_sided {
            harness_row = harness_row.child(
                kui_ui::text_el(ui, sl.agent_name)
                    .text_size(12.5)
                    .text_color(p.muted)
                    .truncate(),
            );
        }

        let chip_inner = kui_ui::div(ui)
            .w_full()
            .h(36.0)
            .px_pad(11.0)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui::pro_person_avatar(ui, sl.full_name, 18.0, false, kui::ProPresence.Hidden))
            .child(
                kui_ui::text_el(ui, sl.first_name)
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.strong)
                    .whitespace_nowrap()
                    .truncate(),
            )
            .child(harness_row);

        let chip_btn = build_tactile_surface(
            ui,
            chip_eid(base, sl.key),
            str(sl.full_name, " · ", sl.agent_name),
            8.0,
            chip_bg,
            kui::pro_mix_color(chip_bg, col, if p.dark { 0.08 } else { 0.04 }),
            if is_sel { col.opacity(0.65) } else { p.line_strong.opacity(0.75) },
            p.line_strong,
            is_sel,
            true,
            chip_inner,
            p,
            rm,
        )
        .w(chip_w)
        .h(36.0)
        .opacity(op);

        if sl.left_col || !two_sided {
            left_col = left_col.child(chip_btn);
        } else {
            right_col = right_col.child(chip_btn);
        }
        si += 1;
    }

    // Build auto-width conflict badges in mid_col
    var mid_col = kui_ui::div(ui)
        .id_u64(mid_col_eid(base))
        .flex_1()
        .min_w_0()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(15.0);

    var ci: i64 = 0;
    while ci < valid.len {
        let cf = valid[ci];
        let is_cf_sel = om.modal_kind == OverlapModalKind.Conflict && bytes_eq(om.modal_key, cf.id);
        var dimmed = false;
        if foc_kind == OverlapHoverKind.Conflict {
            dimmed = !bytes_eq(foc_key, cf.id);
        } else if foc_kind == OverlapHoverKind.Agent {
            dimmed = !conflict_has_side_key(cf, foc_key);
        }
        let bop = kui::pro_spring_f32(ui, badge_op_eid(base, cf.id), if dimmed { 0.25 } else { 1.0 }, 0.22);

        let bg_c = severity_badge_bg(cf.severity, p);
        let fg_c = severity_badge_fg(cf.severity, p);
        let bdr_c = match cf.severity {
            High => p.red.opacity(0.28),
            Medium => p.amber.opacity(0.30),
            Low => p.line,
        };
        let disp_lbl = display_conflict_label(ui, om.custom_data, cf.label);
        let disp_title = display_conflict_title(cf, om.custom_data, zh);

        let badge_inner = kui_ui::div(ui)
            .h(24.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, disp_lbl)
                    .text_size(12.5)
                    .text_color(fg_c)
                    .whitespace_nowrap(),
            );

        let badge_btn = build_tactile_surface(
            ui,
            badge_eid(base, cf.id),
            str(disp_lbl, " — ", disp_title),
            6.0,
            bg_c,
            kui::pro_mix_color(bg_c, fg_c, 0.08),
            bdr_c,
            fg_c.opacity(0.55),
            is_cf_sel,
            false,
            badge_inner,
            p,
            rm,
        )
        .h(24.0)
        .opacity(bop);

        mid_col = mid_col.child(badge_btn);
        ci += 1;
    }

    var diagram = kui_ui::div(ui)
        .id_u64(diagram_eid(base))
        .w_full()
        .py_pad(6.0)
        .relative()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(if two_sided { 20.0 } else { 14.0 })
        .child(curves_canvas)
        .child(left_col)
        .child(mid_col);
    if two_sided {
        diagram = diagram.child(right_col);
    }

    var card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .p(22.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .relative()
        .overflow_hidden()
        .flex_col()
        .gap(20.0)
        .child(header)
        .child(diagram);

    // In-sync footer (uses first_sync_name for avatar so "Jonas" -> "J", exact match with Rust)
    if synced.len > 0 {
        var names_buf: u8[..256] = [];
        var syn_i: i64 = 0;
        while syn_i < synced.len {
            if syn_i > 0 { names_buf.append(", "); }
            let left_cap = 256 - names_buf.len;
            let clip_n = utf8_clip(synced[syn_i].buf, left_cap);
            if clip_n > 0 { names_buf.append(synced[syn_i].buf[0..clip_n]); }
            syn_i += 1;
        }
        let phrase: const u8[:] = if synced.len == 1 {
            kui::tr(ui, "is in sync", "处于同步状态")
        } else {
            kui::tr(ui, "are in sync", "处于同步状态")
        };
        card = card.child(
            kui_ui::div(ui)
                .id_u64(sync_footer_eid(base))
                .w_full()
                .pt(12.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_person_avatar(ui, synced[0].buf, 18.0, false, kui::ProPresence.Hidden))
                .child(
                    kui_ui::text_el(ui, str(names_buf, " ", phrase))
                        .text_size(12.0)
                        .text_color(p.muted),
                ),
        );
    }

    // Animated modal presence (`pro_presence` 0.18/0.14 + `pro_popover_presence` 0.20/0.15 + `pro_view_transition`)
    let modal_open = om.modal_kind != OverlapModalKind.None;
    let scrim_amt = kui::pro_phase(ui, modal_pres_eid(base), modal_open, 0.18, 0.14);
    let pop_amt = kui::pro_phase(ui, modal_pop_eid(base), modal_open, 0.20, 0.15);

    if modal_open || scrim_amt > 0.003 || pop_amt > 0.003 {
        let shown_kind = if modal_open { om.modal_kind } else { om.last_modal_kind };
        let shown_key = if modal_open { om.modal_key } else { om.last_modal_key };
        let all_slots = build_slots(om, all_valid, two_sided);
        let max_dlg_w = max(220.0, container_w - 32.0);

        var has_modal_card = false;
        var dlg_w: f32 = 348.0;
        var vtx_key: i64 = 0;
        var modal_card = kui_ui::div(ui);

        if shown_kind == OverlapModalKind.Conflict {
            let m_ci = find_conflict_idx(all_valid, shown_key);
            if m_ci >= 0 {
                has_modal_card = true;
                dlg_w = min(348.0, max_dlg_w);
                vtx_key = kui_ui::eid_hash(str("cf:", all_valid[m_ci].id)) as! i64;
                modal_card = build_conflict_dialog(
                    ui,
                    base,
                    all_valid[m_ci],
                    all_slots,
                    om.custom_data,
                    zh,
                    p,
                    rm,
                );
            }
        } else if shown_kind == OverlapModalKind.Agent {
            let m_si = find_slot_idx(all_slots, shown_key);
            if m_si >= 0 {
                has_modal_card = true;
                dlg_w = min(340.0, max_dlg_w);
                vtx_key = kui_ui::eid_hash(str("ag:", all_slots[m_si].key)) as! i64;
                modal_card = build_agent_dialog(
                    ui,
                    base,
                    all_slots[m_si],
                    all_valid,
                    om.custom_data,
                    zh,
                    p,
                    rm,
                );
            }
        }

        if has_modal_card {
            let card_vtx = kui::pro_view_transition(ui, modal_vtx_eid(base), vtx_key, modal_card);
            let card_pop = kui_ui::div(ui)
                .w(dlg_w)
                .relative()
                .top(5.0 * (1.0 - pop_amt))
                .opacity(pop_amt)
                .flex_col()
                .child(card_vtx);

            let scrim_alpha: f32 = if p.dark { 0.46 } else { 0.20 };
            var scrim = kui_ui::div(ui)
                .absolute()
                .inset_0()
                .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_alpha * scrim_amt))
                .flex_row()
                .items_center()
                .justify_center()
                .p(16.0)
                .child(card_pop);
            if modal_open {
                scrim = scrim.id_u64(scrim_eid(base));
            }
            card = card.child(scrim);
        }
    }

    // Floating timed toast banner
    let toast_el, has_toast = build_toast_layer(ui, base, om, p, rm);
    if has_toast {
        card = card.child(toast_el);
    }

    card
}

// --- Session-Isolated Preview Demo (`previews[16]` + `kui_ui::begin_demo`) ---

var previews: AgentOverlapMap[16] = [AgentOverlapMap {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-overlap-map"); }
    buf48(str("agent-overlap-map-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let om .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        om = new(sid);
    }
    om.render(ui)
}
