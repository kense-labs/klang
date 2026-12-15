// AgentLedger — System-mutation audit ledger with before -> after diffs and dependency-aware Undo / Redo.
// 1:1 source-level, visual, layout, motion, responsive, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_ledger.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_ledger;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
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

const MAX_ENTRIES: i64 = 48;
const MAX_DEPS: i64 = 12;
const MAX_EVENTS: i64 = 16;

// --- SVG Artwork Constants (1:1 with agent_ledger.rs) ---

let LEDGER_DOC_SVG: const u8[:] = "<rect x=\"2\" y=\"1.8\" width=\"12\" height=\"12.4\" rx=\"2.6\" stroke=\"currentColor\" stroke-width=\"1.3\" fill=\"none\"/><path d=\"M5 5.4h6M5 8h6M5 10.6h3.6\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\" fill=\"none\"/>";
let REDO_SVG: const u8[:] = "<path d=\"M20 7H9C5.68629 7 3 9.68629 3 13C3 16.3137 5.68629 19 9 19H16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\" fill=\"none\"/><path d=\"M16 3L20 7L16 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\" fill=\"none\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_ledger:slot0",  "demo:agent_ledger:slot1",
    "demo:agent_ledger:slot2",  "demo:agent_ledger:slot3",
    "demo:agent_ledger:slot4",  "demo:agent_ledger:slot5",
    "demo:agent_ledger:slot6",  "demo:agent_ledger:slot7",
    "demo:agent_ledger:slot8",  "demo:agent_ledger:slot9",
    "demo:agent_ledger:slot10", "demo:agent_ledger:slot11",
    "demo:agent_ledger:slot12", "demo:agent_ledger:slot13",
    "demo:agent_ledger:slot14", "demo:agent_ledger:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_ledger.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn list_eid(base: u64) -> u64 { eid_key(base, "ledger-list") }
fn tot_cnt_eid(base: u64) -> u64 { eid_key(base, "led-tot-cnt") }
fn undone_pres_eid(base: u64) -> u64 { eid_key(base, "led-undone-pres") }
fn undone_pres_box_eid(base: u64) -> u64 { eid_key(base, "led-undone-pres-box") }
fn undone_cnt_eid(base: u64) -> u64 { eid_key(base, "led-und-cnt") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "led-toast") }
fn loading_card_eid(base: u64) -> u64 { eid_key(base, "led-loading") }
fn empty_card_eid(base: u64) -> u64 { eid_key(base, "led-empty") }
fn row_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("lrow-", entry_id)) }
fn divider_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("ldiv-", entry_id)) }
fn strike_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("strike-", entry_id)) }
fn strike_bar_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("strike-bar-", entry_id)) }
fn before_strike_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("before-strike-", entry_id)) }
fn blast_root_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("blast-root-", entry_id)) }
fn blast_also_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("blast-also-", entry_id)) }
fn blast_kept_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("blast-kept-", entry_id)) }
fn undo_hov_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("undo-hov-", entry_id)) }
fn undo_btn_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("undo-", entry_id)) }
fn redo_btn_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("redo-", entry_id)) }
fn also_badge_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("also-badge-", entry_id)) }
fn kept_badge_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("kept-badge-", entry_id)) }
fn irrev_badge_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("irrev-badge-", entry_id)) }
fn what_line_eid(base: u64, entry_id: const u8[:]) -> u64 { eid_key(base, str("what-", entry_id)) }

// --- UTF-8 Safe Bounded Buffer & String Helpers ---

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

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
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

// --- Public Types & Builders (1:1 Rust Parity) ---

// Bounded UTF-8 mutation identifier used for dependency graphs, undone sets, and event payloads.
struct LedgerId {
    buf: u8[..48] = [],
}

fn ledger_id(src: const u8[:]) -> LedgerId {
    LedgerId { buf: buf48(src) }
}

fn id_list_contains(list: const LedgerId[:], target: const u8[:]) -> bool {
    if target.len == 0 { return false; }
    var idx: i64 = 0;
    while idx < list.len {
        if bytes_eq(list[idx].buf, target) {
            return true;
        }
        idx += 1;
    }
    false
}

// Single system mutation recorded in `AgentLedger`.
struct LedgerEntry {
    id: u8[..48] = [],
    action: u8[..80] = [],
    has_action_zh: bool = false,
    action_zh: u8[..80] = [],
    has_target: bool = false,
    target: u8[..80] = [],
    has_target_zh: bool = false,
    target_zh: u8[..80] = [],
    system: u8[..48] = [],
    has_icon: bool = false,
    icon: u8[..48] = [],
    age_secs: i64 = 0,
    has_change: bool = false,
    before_val: u8[..64] = [],
    after_val: u8[..80] = [],
    has_after_zh: bool = false,
    after_zh: u8[..80] = [],
    has_detail: bool = false,
    detail: u8[..128] = [],
    has_detail_zh: bool = false,
    detail_zh: u8[..128] = [],
    reversible: bool = true,
    depends_on: LedgerId[..12] = [],
}

// Construct a reversible `LedgerEntry` in `system`.
fn entry_new(id: const u8[:], action: const u8[:], system: const u8[:]) -> LedgerEntry {
    LedgerEntry {
        id: buf48(id),
        action: buf80(action),
        has_action_zh: false,
        action_zh: [],
        has_target: false,
        target: [],
        has_target_zh: false,
        target_zh: [],
        system: buf48(system),
        has_icon: false,
        icon: [],
        age_secs: 0,
        has_change: false,
        before_val: [],
        after_val: [],
        has_after_zh: false,
        after_zh: [],
        has_detail: false,
        detail: [],
        has_detail_zh: false,
        detail_zh: [],
        reversible: true,
        depends_on: [],
    }
}

fn new(id: const u8[:], action: const u8[:], system: const u8[:]) -> LedgerEntry {
    entry_new(id, action, system)
}

fn with_action_zh(item: LedgerEntry, action_zh: const u8[:]) -> LedgerEntry {
    var out = item;
    out.has_action_zh = action_zh.len > 0;
    out.action_zh = buf80(action_zh);
    out
}

fn with_target(item: LedgerEntry, target: const u8[:]) -> LedgerEntry {
    var out = item;
    out.has_target = target.len > 0;
    out.target = buf80(target);
    out
}

fn with_target_zh(item: LedgerEntry, target_zh: const u8[:]) -> LedgerEntry {
    var out = item;
    out.has_target_zh = target_zh.len > 0;
    out.target_zh = buf80(target_zh);
    out
}

fn with_icon(item: LedgerEntry, icon: const u8[:]) -> LedgerEntry {
    var out = item;
    out.has_icon = icon.len > 0;
    out.icon = buf48(icon);
    out
}

fn with_age_secs(item: LedgerEntry, age_secs: i64) -> LedgerEntry {
    var out = item;
    out.age_secs = max(0, age_secs);
    out
}

fn with_change(item: LedgerEntry, before: const u8[:], after: const u8[:]) -> LedgerEntry {
    var out = item;
    out.has_change = true;
    out.before_val = buf64(before);
    out.after_val = buf80(after);
    out
}

fn with_after_zh(item: LedgerEntry, after_zh: const u8[:]) -> LedgerEntry {
    var out = item;
    out.has_after_zh = after_zh.len > 0;
    out.after_zh = buf80(after_zh);
    out
}

fn with_detail(item: LedgerEntry, detail: const u8[:]) -> LedgerEntry {
    var out = item;
    out.has_detail = detail.len > 0;
    out.detail = buf128(detail);
    out
}

fn with_detail_zh(item: LedgerEntry, detail_zh: const u8[:]) -> LedgerEntry {
    var out = item;
    out.has_detail_zh = detail_zh.len > 0;
    out.detail_zh = buf128(detail_zh);
    out
}

fn with_reversible(item: LedgerEntry, reversible: bool) -> LedgerEntry {
    var out = item;
    out.reversible = reversible;
    out
}

// Declare upstream mutation IDs that this entry depends upon (dynamic string list).
fn with_depends_on(item: LedgerEntry, ids: const (const u8[:])[:]) -> LedgerEntry {
    var out = item;
    out.depends_on.resize(0);
    var idx: i64 = 0;
    while idx < ids.len && out.depends_on.len < MAX_DEPS {
        let dep_id = ids[idx];
        if dep_id.len > 0 && !id_list_contains(out.depends_on, dep_id) {
            out.depends_on.push(ledger_id(dep_id));
        }
        idx += 1;
    }
    out
}

fn entry_action_text(item: const LedgerEntry&, zh: bool) -> const u8[:] {
    if zh && item.has_action_zh { return item.action_zh; }
    item.action
}

fn entry_target_text(item: const LedgerEntry&, zh: bool) -> const u8[:] {
    if zh && item.has_target_zh { return item.target_zh; }
    item.target
}

fn entry_after_text(item: const LedgerEntry&, zh: bool) -> const u8[:] {
    if zh && item.has_after_zh { return item.after_zh; }
    item.after_val
}

fn entry_detail_text(item: const LedgerEntry&, zh: bool) -> const u8[:] {
    if zh && item.has_detail_zh { return item.detail_zh; }
    item.detail
}

// Strongly typed events emitted by `AgentLedger` (1:1 with agent_ledger.rs).
enum AgentLedgerEvent {
    Undo {
        ids: LedgerId[..48],
    },
    Redo {
        ids: LedgerId[..48],
    },
    PreviewChanged {
        has_id: bool,
        id: u8[..48],
    },
}

// Transitive downstream blast radius for undoing a mutation.
struct UndoBlastRadius {
    also_undone: LedgerId[..48] = [],
    kept_irreversible: LedgerId[..48] = [],
}

fn find_entry_idx(items: const LedgerEntry[:], target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < items.len {
        if bytes_eq(items[idx].id, target_id) {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn entry_depends_on_id(item: const LedgerEntry&, dep_id: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < item.depends_on.len {
        if bytes_eq(item.depends_on[idx].buf, dep_id) {
            return true;
        }
        idx += 1;
    }
    false
}

// Compute transitive downstream impact of undoing `root_id` (1:1 with agent_ledger.rs:150-193).
// CRITICAL: skips already-undone nodes so blast radius NEVER propagates through undone intermediates.
fn compute_undo_blast(
    items: const LedgerEntry[:],
    undone_ids: const LedgerId[:],
    root_id: const u8[:],
) -> UndoBlastRadius {
    var out = UndoBlastRadius {
        also_undone: [],
        kept_irreversible: [],
    };
    if root_id.len == 0 || items.len == 0 {
        return out;
    }

    var visited: LedgerId[..48] = [];
    var stack: LedgerId[..48] = [];
    visited.push(ledger_id(root_id));
    stack.push(ledger_id(root_id));

    while stack.len > 0 {
        let cur = stack[stack.len - 1];
        stack.resize(stack.len - 1);

        var idx: i64 = 0;
        while idx < items.len {
            let dep_item = items[idx];
            if entry_depends_on_id(dep_item, cur.buf) {
                if !id_list_contains(visited, dep_item.id) {
                    if visited.len < MAX_ENTRIES {
                        visited.push(ledger_id(dep_item.id));
                    }
                    // Skip already-undone nodes and do NOT push them onto `stack`.
                    if !id_list_contains(undone_ids, dep_item.id) {
                        if dep_item.reversible {
                            if out.also_undone.len < MAX_ENTRIES {
                                out.also_undone.push(ledger_id(dep_item.id));
                            }
                            if stack.len < MAX_ENTRIES {
                                stack.push(ledger_id(dep_item.id));
                            }
                        } else {
                            if out.kept_irreversible.len < MAX_ENTRIES {
                                out.kept_irreversible.push(ledger_id(dep_item.id));
                            }
                            // Even if an intermediate step is irreversible, inspect anything built on top of it.
                            if stack.len < MAX_ENTRIES {
                                stack.push(ledger_id(dep_item.id));
                            }
                        }
                    }
                }
            }
            idx += 1;
        }
    }

    out
}

// Compute undone upstream prerequisites that must be reapplied when redoing `target_id`
// (1:1 with agent_ledger.rs:196-221).
fn compute_redo_chain(
    items: const LedgerEntry[:],
    undone_ids: const LedgerId[:],
    target_id: const u8[:],
) -> LedgerId[..48] {
    var chain: LedgerId[..48] = [];
    if target_id.len == 0 || items.len == 0 {
        return chain;
    }

    var visited: LedgerId[..48] = [];
    var stack: LedgerId[..48] = [];
    stack.push(ledger_id(target_id));

    while stack.len > 0 {
        let cur = stack[stack.len - 1];
        stack.resize(stack.len - 1);

        let found_idx = find_entry_idx(items, cur.buf);
        if found_idx < 0 { continue; }
        let cur_item = items[found_idx];
        if id_list_contains(visited, cur_item.id) { continue; }
        if visited.len < MAX_ENTRIES {
            visited.push(ledger_id(cur_item.id));
        }

        if id_list_contains(undone_ids, cur_item.id) && cur_item.reversible {
            if chain.len < MAX_ENTRIES {
                chain.push(ledger_id(cur_item.id));
            }
        }

        var d_idx: i64 = 0;
        while d_idx < cur_item.depends_on.len {
            if stack.len < MAX_ENTRIES {
                stack.push(cur_item.depends_on[d_idx]);
            }
            d_idx += 1;
        }
    }

    chain
}

// Sort entry indices newest-first by `(age_secs, idx)` (1:1 with agent_ledger.rs:527-528).
fn sort_entry_indices(items: const LedgerEntry[:]) -> i64[..48] {
    var order: i64[..48] = [];
    let n = min(items.len, MAX_ENTRIES);
    var idx: i64 = 0;
    while idx < n {
        order.push(idx);
        idx += 1;
    }
    var i: i64 = 1;
    while i < n {
        let key_idx = order[i];
        let key_age = items[key_idx].age_secs;
        var j = i - 1;
        while j >= 0 {
            let cur_idx = order[j];
            let cur_age = items[cur_idx].age_secs;
            if cur_age > key_age || (cur_age == key_age && cur_idx > key_idx) {
                order[j + 1] = cur_idx;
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

fn format_relative_age(ui: const kui_ui::Ui&, secs: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let safe_secs = max(0, secs);
    if safe_secs < 5 {
        out.append(kui::tr(ui, "just now", "刚刚"));
    } else if safe_secs < 60 {
        out.append(str(safe_secs, "s ", kui::tr(ui, "ago", "前")));
    } else if safe_secs < 3600 {
        out.append(str(safe_secs / 60, "m ", kui::tr(ui, "ago", "前")));
    } else {
        out.append(str(safe_secs / 3600, "h ", kui::tr(ui, "ago", "前")));
    }
    out
}

// Default 5-mutation `"Launch agent"` audit trail (1:1 with agent_ledger.rs:244-283).
fn default_ledger_entries() -> LedgerEntry[..48] {
    var out: LedgerEntry[..48] = [];
    let email_deps: (const u8[:])[2] = ["price", "deploy"];
    let deals_deps: (const u8[:])[1] = ["price"];
    let deploy_deps: (const u8[:])[1] = ["pr"];

    out.push(
        entry_new("email", "Sent launch email", "Gmail")
            .with_action_zh("已发送上线邮件")
            .with_target("3,812 customers")
            .with_target_zh("3,812 位客户")
            .with_age_secs(0)
            .with_detail("New Pro pricing & launch code KENSE20")
            .with_detail_zh("新版 Pro 定价说明与优惠码 KENSE20")
            .with_reversible(false)
            .with_depends_on(email_deps),
    );
    out.push(
        entry_new("deals", "Updated 212 deals", "HubSpot")
            .with_action_zh("更新 212 笔商机")
            .with_target("Renewals in Q4")
            .with_target_zh("Q4 续约合同")
            .with_age_secs(25)
            .with_change("$29 / seat", "$34 / seat")
            .with_depends_on(deals_deps),
    );
    out.push(
        entry_new("price", "Changed price", "Stripe")
            .with_action_zh("调整套餐单价")
            .with_target("Pro plan")
            .with_target_zh("Pro 专业版")
            .with_age_secs(60)
            .with_change("$29 / month", "$34 / month"),
    );
    out.push(
        entry_new("deploy", "Deployed", "Vercel")
            .with_action_zh("部署生产站点")
            .with_target("kense.dev")
            .with_age_secs(120)
            .with_change("#481", "#483 in production")
            .with_after_zh("#483 生产生效")
            .with_depends_on(deploy_deps),
    );
    out.push(
        entry_new("pr", "Merged PR #482", "GitHub")
            .with_action_zh("合并 PR #482")
            .with_target("Pricing page v2")
            .with_target_zh("新版定价页 v2")
            .with_age_secs(180)
            .with_change("pricing-v2", "main"),
    );
    out
}

// --- Main AgentLedger State Struct ---

struct AgentLedger {
    id_buf: u8[..64] = [],
    has_custom_title: bool = false,
    title_buf: u8[..80] = [],
    has_agent: bool = true,
    has_custom_agent: bool = false,
    agent_buf: u8[..80] = [],
    entries: LedgerEntry[..48] = [],
    undone: LedgerId[..48] = [],
    has_point_at: bool = false,
    point_at_buf: u8[..48] = [],
    has_hovered_undo: bool = false,
    hovered_undo_buf: u8[..48] = [],
    loading: bool = false,
    empty: bool = false,
    started_at: f64 = 0.0,
    measured_w: f32 = 680.0,
    has_toast: bool = false,
    toast_kind: i64 = 0, // 1=undo1, 2=undoChain, 3=redo
    toast_count: i64 = 0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: AgentLedgerEvent[..16] = [],
}

fn id_str(al: const AgentLedger&) -> const u8[:] {
    if al.id_buf.len > 0 { return al.id_buf; }
    "launch-ledger"
}

fn push_event(al: AgentLedger&, ev: AgentLedgerEvent) {
    if al.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < al.event_log.len {
            al.event_log[idx] = al.event_log[idx + 1];
            idx += 1;
        }
        al.event_log.resize(MAX_EVENTS - 1);
    }
    al.event_log.push(ev);
}

fn insert_undone_id(al: AgentLedger&, entry_id: const u8[:]) {
    if entry_id.len == 0 || id_list_contains(al.undone, entry_id) { return; }
    if al.undone.len < MAX_ENTRIES {
        al.undone.push(ledger_id(entry_id));
    }
}

fn remove_undone_id(al: AgentLedger&, entry_id: const u8[:]) {
    var idx: i64 = 0;
    while idx < al.undone.len {
        if bytes_eq(al.undone[idx].buf, entry_id) {
            var shift = idx;
            while shift + 1 < al.undone.len {
                al.undone[shift] = al.undone[shift + 1];
                shift += 1;
            }
            al.undone.resize(al.undone.len - 1);
            return;
        }
        idx += 1;
    }
}

// --- Public Constructor, Builders, Getters & Mutators (1:1 Rust Parity) ---

// Create an `AgentLedger` preloaded with the 5-mutation `"Launch agent"` audit trail.
fn ledger_new(id: const u8[:] = "launch-ledger") -> AgentLedger {
    let clean_id = if id.len > 0 { id } else { "launch-ledger" };
    AgentLedger {
        id_buf: buf64(clean_id),
        has_custom_title: false,
        title_buf: [],
        has_agent: true,
        has_custom_agent: false,
        agent_buf: [],
        entries: default_ledger_entries(),
        undone: [],
        has_point_at: false,
        point_at_buf: [],
        has_hovered_undo: false,
        hovered_undo_buf: [],
        loading: false,
        empty: false,
        started_at: kui_ui::now_secs(),
        measured_w: 680.0,
        has_toast: false,
        toast_kind: 0,
        toast_count: 0,
        toast_timer: kui::ProToastTimer {},
        event_log: [],
    }
}

fn new(id: const u8[:] = "launch-ledger") -> AgentLedger {
    ledger_new(id)
}

fn with_title(al: AgentLedger, title: const u8[:]) -> AgentLedger {
    var out = al;
    out.has_custom_title = title.len > 0;
    out.title_buf = buf80(title);
    out
}

fn with_agent(al: AgentLedger, agent: const u8[:]) -> AgentLedger {
    var out = al;
    out.has_agent = agent.len > 0;
    out.has_custom_agent = agent.len > 0;
    out.agent_buf = buf80(agent);
    out
}

fn with_entries(al: AgentLedger, items: const LedgerEntry[:]) -> AgentLedger {
    var out = al;
    out.entries.resize(0);
    let n = min(items.len, MAX_ENTRIES);
    var idx: i64 = 0;
    while idx < n {
        out.entries.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_undone(al: AgentLedger, ids: const (const u8[:])[:]) -> AgentLedger {
    var out = al;
    out.undone.resize(0);
    var idx: i64 = 0;
    while idx < ids.len && out.undone.len < MAX_ENTRIES {
        let uid = ids[idx];
        if uid.len > 0 && !id_list_contains(out.undone, uid) {
            out.undone.push(ledger_id(uid));
        }
        idx += 1;
    }
    out
}

fn with_point_at(al: AgentLedger, point_at: const u8[:]) -> AgentLedger {
    var out = al;
    out.has_point_at = point_at.len > 0;
    out.point_at_buf = buf48(point_at);
    out
}

fn with_loading(al: AgentLedger, loading: bool) -> AgentLedger {
    var out = al;
    out.loading = loading;
    out
}

fn with_empty(al: AgentLedger, empty: bool) -> AgentLedger {
    var out = al;
    out.empty = empty;
    out
}

fn is_undone(al: const AgentLedger&, entry_id: const u8[:]) -> bool {
    id_list_contains(al.undone, entry_id)
}

fn undone_count(al: const AgentLedger&) -> i64 {
    var cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < al.entries.len {
        if id_list_contains(al.undone, al.entries[idx].id) {
            cnt += 1;
        }
        idx += 1;
    }
    cnt
}

fn entries(al: const AgentLedger&) -> const LedgerEntry[:] {
    al.entries
}

fn undone_ids(al: const AgentLedger&) -> const LedgerId[:] {
    al.undone
}

fn events(al: const AgentLedger&) -> const AgentLedgerEvent[:] {
    al.event_log
}

fn clear_events(al: AgentLedger&) {
    al.event_log.resize(0);
}

fn active_preview_id(al: const AgentLedger&) -> const u8[:], bool {
    if al.has_hovered_undo && !al.is_undone(al.hovered_undo_buf) {
        return al.hovered_undo_buf, true;
    }
    if al.has_point_at && !al.is_undone(al.point_at_buf) {
        return al.point_at_buf, true;
    }
    return "", false;
}

// Revert `root_id` and all active reversible downstream dependents, emitting `AgentLedgerEvent.Undo`.
fn undo_entry(al: AgentLedger&, root_id: const u8[:]) -> bool {
    let found_idx = find_entry_idx(al.entries, root_id);
    if found_idx < 0 { return false; }
    let root_item = al.entries[found_idx];
    if !root_item.reversible || al.is_undone(root_item.id) {
        return false;
    }

    let blast = compute_undo_blast(al.entries, al.undone, root_item.id);
    var reverted: LedgerId[..48] = [];
    reverted.push(ledger_id(root_item.id));
    insert_undone_id(al, root_item.id);

    var idx: i64 = 0;
    while idx < blast.also_undone.len {
        let dep_id = blast.also_undone[idx];
        insert_undone_id(al, dep_id.buf);
        if reverted.len < MAX_ENTRIES {
            reverted.push(dep_id);
        }
        idx += 1;
    }

    al.has_hovered_undo = false;
    al.hovered_undo_buf.resize(0);

    al.has_toast = true;
    al.toast_kind = if reverted.len > 1 { 2 } else { 1 };
    al.toast_count = reverted.len;
    al.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };

    push_event(al, AgentLedgerEvent.Undo { ids: reverted });
    true
}

// Reapply `target_id` and any undone upstream prerequisites, emitting `AgentLedgerEvent.Redo`.
fn redo_entry(al: AgentLedger&, target_id: const u8[:]) -> bool {
    let chain = compute_redo_chain(al.entries, al.undone, target_id);
    if chain.len == 0 { return false; }

    var idx: i64 = 0;
    while idx < chain.len {
        remove_undone_id(al, chain[idx].buf);
        idx += 1;
    }

    al.has_toast = true;
    al.toast_kind = 3;
    al.toast_count = chain.len;
    al.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };

    push_event(al, AgentLedgerEvent.Redo { ids: chain });
    true
}

// --- Shared Visual Helpers (matching pro_chrome.rs) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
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
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    let inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .h_full()
        .flex_row()
        .items_center()
        .child(content);

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .h(24.0)
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .border_1()
        .border_color(bdr_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(inner)
}

// --- Pre-Render Interaction Handling (Zero 1-Frame Stale Row States) ---

fn handle_interactions(al: AgentLedger&, ui: kui_ui::Ui&, base: u64) {
    let n = al.entries.len;
    if n <= 0 {
        if al.has_hovered_undo {
            al.has_hovered_undo = false;
            al.hovered_undo_buf.resize(0);
            push_event(al, AgentLedgerEvent.PreviewChanged { has_id: false, id: [] });
        }
        return;
    }

    let key_activate = ui.key_pressed_named("Return")
        || ui.key_pressed_named("Enter")
        || ui.key_pressed_named("enter")
        || ui.key_pressed_named("Space")
        || ui.key_pressed_named(" ")
        || ui.key_pressed_named("space");
    let key_escape = ui.key_pressed_named("Escape") || ui.key_pressed_named("escape");

    // 1. Handle Undo / Redo pointer clicks and keyboard activation BEFORE rendering any row.
    var idx: i64 = 0;
    while idx < n {
        let item = al.entries[idx];
        if item.reversible {
            let entry_undone = al.is_undone(item.id);
            let u_eid = undo_btn_eid(base, item.id);
            let r_eid = redo_btn_eid(base, item.id);
            if !entry_undone {
                let u_focus_vis = ui.is_focus_visible(u_eid);
                if ui.was_clicked(u_eid) || (ui.is_focused(u_eid) && key_activate) {
                    let target_id = item.id;
                    let did_undo = al.undo_entry(target_id);
                    if did_undo && u_focus_vis {
                        ui.set_focus(r_eid, true);
                    }
                    break;
                }
            } else {
                let r_focus_vis = ui.is_focus_visible(r_eid);
                if ui.was_clicked(r_eid) || (ui.is_focused(r_eid) && key_activate) {
                    let target_id = item.id;
                    let did_redo = al.redo_entry(target_id);
                    if did_redo && r_focus_vis {
                        ui.set_focus(u_eid, true);
                    }
                    break;
                }
            }
        }
        idx += 1;
    }

    // 2. Escape dismisses keyboard focus / preview cleanly.
    if key_escape {
        var f_idx: i64 = 0;
        while f_idx < al.entries.len {
            let fid = al.entries[f_idx].id;
            if ui.is_focused(undo_btn_eid(base, fid)) || ui.is_focused(redo_btn_eid(base, fid)) {
                ui.clear_focus();
                break;
            }
            f_idx += 1;
        }
    }

    // 3. Detect live Undo hover or focus against post-click state for blast-radius preview.
    var next_has = false;
    var next_buf: u8[..48] = [];
    var p_idx: i64 = 0;
    while p_idx < al.entries.len {
        let item = al.entries[p_idx];
        if item.reversible && !al.is_undone(item.id) {
            let u_eid = undo_btn_eid(base, item.id);
            let u_hov = undo_hov_eid(base, item.id);
            if ui.is_hovered(u_eid) || ui.is_hovered(u_hov) || ui.is_focused(u_eid) {
                next_has = true;
                next_buf = item.id;
                break;
            }
        }
        p_idx += 1;
    }

    let preview_changed = (next_has != al.has_hovered_undo)
        || (next_has && !bytes_eq(next_buf, al.hovered_undo_buf));
    if preview_changed {
        al.has_hovered_undo = next_has;
        if next_has {
            al.hovered_undo_buf = next_buf;
        } else {
            al.hovered_undo_buf.resize(0);
        }
        push_event(al, AgentLedgerEvent.PreviewChanged {
            has_id: next_has,
            id: next_buf,
        });
    }
}

// --- Modular Loop-Bearing UI Helpers (libtcc -O2 Safe) ---

fn build_loading_rows(ui: kui_ui::Ui&, phase: f32) -> kui_ui::El {
    var col = kui_ui::div(ui).w_full().flex_col().gap(4.0);
    var idx: i64 = 0;
    while idx < 4 {
        let fidx = idx as f32;
        let row = kui_ui::div(ui)
            .w_full()
            .h(54.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .gap(12.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 28.0, 28.0, 7.0, phase + fidx * 0.08).flex_none())
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(6.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 190.0, 13.0, 4.0, phase + fidx * 0.10))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 130.0, 11.0, 4.0, phase + fidx * 0.12)),
            );
        col = col.child(row);
        idx += 1;
    }
    col
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    panel_bg: kgpui::Hsla,
    started_at: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    if !rm {
        ui.request_animation_frame();
    }
    let elapsed = max(0.0, (kui_ui::now_secs() - started_at) as f32);
    let raw_phase = elapsed / 1.4;
    let phase = raw_phase - floor(raw_phase);

    let inner = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title_str)
        .w_full()
        .max_w(680.0)
        .min_w_0()
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui::pro_skeleton_bar_shimmer(ui, 150.0, 16.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 80.0, 14.0, 4.0, phase + 0.15)),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(loading_card_eid(base))
                .w_full()
                .p(6.0)
                .rounded(10.0)
                .bg(panel_bg)
                .border_1()
                .border_color(p.line)
                .shadow(pro_card_shadow_token(p.dark))
                .flex_col()
                .child(build_loading_rows(ui, phase)),
        );

    kui_ui::div(ui).w_full().flex_row().justify_center().child(inner)
}

fn build_top_bar(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    has_agent: bool,
    agent_str: const u8[:],
    total_count: i64,
    undone_cnt: i64,
    compact: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let shown_tot, tot_dy = kui::pro_rolling_value(ui, tot_cnt_eid(base), total_count);
    let tot_int: i64 = max(0, floor(shown_tot + 0.5) as i64);

    let total_el = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(
            kui_ui::text_el(ui, str(tot_int))
                .relative()
                .top(tot_dy)
                .text_size(12.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "changes", "项变更"))
                .text_size(12.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );

    let undone_amt = kui::pro_phase(ui, undone_pres_eid(base), undone_cnt > 0, 0.18, 0.14);

    var stats = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(total_el);

    if undone_amt > 0.005 {
        let shown_und, und_dy = kui::pro_rolling_value(ui, undone_cnt_eid(base), max(1, undone_cnt));
        let und_int: i64 = max(1, floor(shown_und + 0.5) as i64);
        let undone_el = kui_ui::div(ui)
            .id_u64(undone_pres_box_eid(base))
            .opacity(undone_amt)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(
                kui_ui::text_el(ui, str(und_int))
                    .relative()
                    .top(und_dy)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "undone", "已撤销"))
                    .text_size(12.0)
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            );
        stats = stats.child(undone_el);
    }

    var heading_row = kui_ui::div(ui)
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui_ui::svg_el(ui, LEDGER_DOC_SVG, 16.0, 16.0, p.blue).flex_none())
        .child(
            kui_ui::text_el(ui, title_str)
                .flex_none()
                .text_size(13.0)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap(),
        );
    if has_agent {
        heading_row = heading_row.child(
            kui_ui::text_el(ui, agent_str)
                .min_w_0()
                .text_size(13.0)
                .text_color(p.muted)
                .truncate(),
        );
    }

    if compact {
        return kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(4.0)
            .child(heading_row.w_full())
            .child(stats.w_full().justify_between());
    }

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(heading_row.flex_1())
        .child(stats.flex_none())
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    top_bar: kui_ui::El,
    panel_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let empty_content = kui_ui::div(ui)
        .w_full()
        .py_pad(48.0)
        .px_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.ClipboardDoc, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No system changes yet", "尚无外部系统变更"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Every record an agent creates, edits, or deploys appears here with before/after values and dependency-safe Undo.",
                    "智能体在外部系统中执行的创建、修改或部署操作都将在此记录并支持依赖感知回滚。",
                ),
            )
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center(),
        );

    let inner = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title_str)
        .w_full()
        .max_w(680.0)
        .min_w_0()
        .flex_col()
        .gap(14.0)
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .id_u64(empty_card_eid(base))
                .w_full()
                .rounded(10.0)
                .bg(panel_bg)
                .border_1()
                .border_color(p.line)
                .shadow(pro_card_shadow_token(p.dark))
                .child(empty_content),
        );

    kui_ui::div(ui).w_full().flex_row().justify_center().child(inner)
}

fn build_second_line(
    ui: kui_ui::Ui&,
    base: u64,
    item: const LedgerEntry&,
    is_undone: bool,
    zh: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    if item.has_change {
        let disp_after = entry_after_text(item, zh);
        let before_el = kui_ui::div(ui)
            .relative()
            .flex_none()
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, item.before_val)
                    .text_size(12.0)
                    .line_height(17.0)
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(before_strike_eid(base, item.id))
                    .absolute()
                    .left(0.0)
                    .right(0.0)
                    .top(8.5)
                    .h(1.0)
                    .bg(p.muted),
            );
        return kui_ui::div(ui)
            .w_full()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(5.0)
            .overflow_hidden()
            .child(before_el)
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 11.0, p.faint).flex_none())
            .child(
                kui_ui::text_el(ui, disp_after)
                    .flex_1()
                    .min_w_0()
                    .text_size(12.0)
                    .line_height(17.0)
                    .text_color(if is_undone { p.muted } else { p.text })
                    .truncate(),
            );
    }
    if item.has_detail {
        let disp_detail = entry_detail_text(item, zh);
        return kui_ui::text_el(ui, disp_detail)
            .w_full()
            .min_w_0()
            .text_size(12.0)
            .line_height(17.0)
            .text_color(p.muted)
            .truncate();
    }
    kui_ui::div(ui)
}

fn build_right_slot(
    ui: kui_ui::Ui&,
    base: u64,
    item: const LedgerEntry&,
    is_undone: bool,
    is_preview_root: bool,
    is_also: bool,
    is_kept: bool,
    own_blast: i64,
    compact: bool,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    if is_also {
        return kui_ui::div(ui)
            .id_u64(also_badge_eid(base, item.id))
            .h(22.0)
            .px_pad(7.0)
            .rounded(5.0)
            .bg(p.accent_soft)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Undo, 11.5, p.blue).flex_none())
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Also undone", "一并撤销"))
                    .text_size(11.5)
                    .font_medium()
                    .text_color(p.blue)
                    .whitespace_nowrap(),
            );
    }

    if is_kept {
        return kui_ui::div(ui)
            .id_u64(kept_badge_eid(base, item.id))
            .h(22.0)
            .px_pad(7.0)
            .rounded(5.0)
            .bg(p.amber_soft)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Lock, 11.5, p.amber_ink).flex_none())
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Can't undo", "无法撤回"))
                    .text_size(11.5)
                    .font_medium()
                    .text_color(p.amber_ink)
                    .whitespace_nowrap(),
            );
    }

    let age_s = format_relative_age(ui, item.age_secs);
    let time_str = str(age_s, " · ", item.system);
    let disp_action = entry_action_text(item, zh);
    let disp_target = entry_target_text(item, zh);

    if !item.reversible {
        var lock_pill = kui_ui::div(ui)
            .id_u64(irrev_badge_eid(base, item.id))
            .aria_label(kui::tr(ui, "Irreversible", "不可逆"))
            .h(24.0)
            .px_pad(if compact { 6.0 } else { 7.0 })
            .rounded(6.0)
            .bg(p.chip)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Lock, 12.0, p.muted).flex_none());
        if !compact {
            lock_pill = lock_pill.child(
                kui_ui::text_el(ui, kui::tr(ui, "Irreversible", "不可逆"))
                    .text_size(11.5)
                    .font_medium()
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            );
        }
        var wrap = kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0);
        if !compact {
            wrap = wrap.child(
                kui_ui::text_el(ui, time_str)
                    .text_size(12.0)
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            );
        }
        return wrap.child(lock_pill);
    }

    if is_undone {
        var aria_buf: u8[..192] = [];
        if item.has_target {
            aria_buf.append(str("Redo: ", disp_action, " ", disp_target));
        } else {
            aria_buf.append(str("Redo: ", disp_action));
        }

        var redo_inner = kui_ui::div(ui)
            .h_full()
            .px_pad(if compact { 6.0 } else { 8.0 })
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(kui_ui::svg_el(ui, REDO_SVG, 12.5, 24.0, p.ink).flex_none());
        if !compact {
            redo_inner = redo_inner.child(
                kui_ui::text_el(ui, kui::tr(ui, "Redo", "重做"))
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            );
        }

        let redo_btn = build_tactile_btn(
            ui,
            redo_btn_eid(base, item.id),
            aria_buf,
            6.0,
            p.chip,
            p.chip_hover,
            kgpui::transparent_black(),
            p.line,
            false,
            redo_inner,
            p,
            rm,
        );

        var wrap = kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0);
        if !compact {
            wrap = wrap.child(
                kui_ui::text_el(ui, time_str)
                    .text_size(12.0)
                    .text_color(p.faint)
                    .whitespace_nowrap(),
            );
        }
        return wrap.child(redo_btn);
    }

    let btn_bg = if is_preview_root { p.accent_soft } else { p.chip };
    let btn_fg = if is_preview_root { p.blue } else { p.ink };

    var aria_buf: u8[..192] = [];
    if item.has_target {
        if own_blast > 0 {
            aria_buf.append(str("Undo: ", disp_action, " ", disp_target, " – and ", own_blast, " dependent changes"));
        } else {
            aria_buf.append(str("Undo: ", disp_action, " ", disp_target));
        }
    } else {
        if own_blast > 0 {
            aria_buf.append(str("Undo: ", disp_action, " – and ", own_blast, " dependent changes"));
        } else {
            aria_buf.append(str("Undo: ", disp_action));
        }
    }

    var undo_inner = kui_ui::div(ui)
        .h_full()
        .px_pad(if compact { 6.0 } else { 8.0 })
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.5, btn_fg).flex_none());
    if !compact {
        undo_inner = undo_inner.child(
            kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销"))
                .text_size(12.0)
                .font_medium()
                .text_color(btn_fg)
                .whitespace_nowrap(),
        );
    }

    let undo_btn = build_tactile_btn(
        ui,
        undo_btn_eid(base, item.id),
        aria_buf,
        6.0,
        btn_bg,
        p.accent_soft,
        kgpui::transparent_black(),
        p.blue.opacity(0.45),
        is_preview_root,
        undo_inner,
        p,
        rm,
    );

    let hov_wrap = kui_ui::div(ui)
        .id_u64(undo_hov_eid(base, item.id))
        .flex_none()
        .child(undo_btn);

    var wrap = kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0);
    if !compact {
        wrap = wrap.child(
            kui_ui::text_el(ui, time_str)
                .text_size(12.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );
    }
    wrap.child(hov_wrap)
}

fn build_ledger_row(
    ui: kui_ui::Ui&,
    base: u64,
    items: const LedgerEntry[:],
    undone_list: const LedgerId[:],
    item: const LedgerEntry&,
    pos: i64,
    is_undone: bool,
    is_preview_root: bool,
    is_also: bool,
    is_kept: bool,
    compact: bool,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let strike_amt = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        strike_eid(base, item.id),
        if is_undone { 1.0 } else { 0.0 },
        0.32,
    ));
    let root_t = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        blast_root_eid(base, item.id),
        if is_preview_root { 1.0 } else { 0.0 },
        0.22,
    ));
    let also_t = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        blast_also_eid(base, item.id),
        if is_also { 1.0 } else { 0.0 },
        0.22,
    ));
    let kept_t = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        blast_kept_eid(base, item.id),
        if is_kept { 1.0 } else { 0.0 },
        0.22,
    ));

    var has_row_bg = false;
    var row_bg = kgpui::transparent_black();
    if root_t > 0.01 {
        has_row_bg = true;
        row_bg = kui::pro_mix_color(
            kgpui::transparent_black(),
            p.blue.opacity(if p.dark { 0.11 } else { 0.065 }),
            root_t,
        );
    } else if also_t > 0.01 {
        has_row_bg = true;
        row_bg = kui::pro_mix_color(
            kgpui::transparent_black(),
            p.blue.opacity(if p.dark { 0.075 } else { 0.045 }),
            also_t,
        );
    } else if kept_t > 0.01 {
        has_row_bg = true;
        row_bg = kui::pro_mix_color(
            kgpui::transparent_black(),
            p.amber.opacity(if p.dark { 0.10 } else { 0.08 }),
            kept_t,
        );
    }

    let show_hairline = pos > 0 && !has_row_bg;
    let hover_row_bg = p.hover.opacity(0.60);

    let own_blast: i64 = if item.reversible && !is_undone {
        compute_undo_blast(items, undone_list, item.id).also_undone.len
    } else {
        0
    };

    let disp_action = entry_action_text(item, zh);
    let disp_target = entry_target_text(item, zh);
    let icon_key: const u8[:] = if item.has_icon { item.icon } else { item.system };

    let strike_c = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.50)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.45)
    };

    var what_inner = kui_ui::div(ui)
        .id_u64(what_line_eid(base, item.id))
        .relative()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(6.0)
        .overflow_hidden()
        .child(
            kui_ui::text_el(ui, disp_action)
                .flex_none()
                .text_size(13.0)
                .font_medium()
                .text_color(if is_undone { p.muted } else { p.ink })
                .whitespace_nowrap(),
        );
    if item.has_target {
        what_inner = what_inner.child(
            kui_ui::text_el(ui, disp_target)
                .min_w_0()
                .flex_shrink(1.0)
                .text_size(13.0)
                .text_color(if is_undone { p.muted } else { p.text })
                .truncate(),
        );
    }
    if strike_amt > 0.01 {
        what_inner = what_inner.child(
            kui_ui::div(ui)
                .id_u64(strike_bar_eid(base, item.id))
                .absolute()
                .top(9.5)
                .left(0.0)
                .w_pct(strike_amt)
                .h(1.0)
                .rounded(1.0)
                .bg(strike_c),
        );
    }

    let what_line = kui_ui::div(ui)
        .w_full()
        .min_w_0()
        .flex_row()
        .items_center()
        .overflow_hidden()
        .child(what_inner);

    let second_line = build_second_line(ui, base, item, is_undone, zh, p);
    let right_slot = build_right_slot(
        ui,
        base,
        item,
        is_undone,
        is_preview_root,
        is_also,
        is_kept,
        own_blast,
        compact,
        zh,
        p,
        rm,
    );

    let tile = kui_ui::div(ui)
        .flex_none()
        .opacity(if is_undone { 0.48 } else { 1.0 })
        .child(kui::pro_app_tile(ui, icon_key, 28.0));

    var row_wrap = kui_ui::div(ui)
        .id_u64(row_eid(base, item.id))
        .role(kgpui::Role.ListBoxOption)
        .aria_label(disp_action)
        .relative()
        .w_full()
        .min_h(56.0)
        .px_pad(if compact { 8.0 } else { 10.0 })
        .py_pad(8.0)
        .rounded(7.0)
        .flex_row()
        .items_center()
        .gap(if compact { 10.0 } else { 12.0 });

    if has_row_bg {
        row_wrap = row_wrap.bg(row_bg);
    } else {
        row_wrap = row_wrap.hover_bg(hover_row_bg);
    }

    if show_hairline {
        row_wrap = row_wrap.child(
            kui_ui::div(ui)
                .id_u64(divider_eid(base, item.id))
                .absolute()
                .top(0.0)
                .left(if compact { 46.0 } else { 50.0 })
                .right(10.0)
                .h(1.0)
                .bg(p.line),
        );
    }

    row_wrap
        .child(tile)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .items_start()
                .child(what_line)
                .child(second_line),
        )
        .child(kui_ui::div(ui).flex_none().child(right_slot))
}

fn build_ledger_rows(
    ui: kui_ui::Ui&,
    base: u64,
    items: const LedgerEntry[:],
    sorted_indices: const i64[:],
    undone_list: const LedgerId[:],
    has_preview: bool,
    preview_id: const u8[:],
    also_list: const LedgerId[:],
    kept_list: const LedgerId[:],
    compact: bool,
    zh: bool,
    title_str: const u8[:],
    panel_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var list_panel = kui_ui::div(ui)
        .id_u64(list_eid(base))
        .role(kgpui::Role.ListBox)
        .aria_label(title_str)
        .w_full()
        .p(4.0)
        .rounded(10.0)
        .bg(panel_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col();

    var pos: i64 = 0;
    while pos < sorted_indices.len {
        let entry_idx = sorted_indices[pos];
        if entry_idx >= 0 && entry_idx < items.len {
            let item = items[entry_idx];
            let entry_undone = id_list_contains(undone_list, item.id);
            let is_preview_root = has_preview && bytes_eq(preview_id, item.id);
            let is_also = id_list_contains(also_list, item.id);
            let is_kept = id_list_contains(kept_list, item.id);
            let row = build_ledger_row(
                ui,
                base,
                items,
                undone_list,
                item,
                pos,
                entry_undone,
                is_preview_root,
                is_also,
                is_kept,
                compact,
                zh,
                p,
                rm,
            );
            list_panel = list_panel.child(row);
        }
        pos += 1;
    }

    list_panel
}

// --- Main Render Entry Point ---

fn render(al: AgentLedger&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(al.id_str());
    let panel_bg = kui_ui::rgb(if p.dark { 0x1c1c1f } else { 0xffffff });

    let title_str: const u8[:] = if al.has_custom_title {
        al.title_buf
    } else {
        kui::tr(ui, "Ledger", "系统变更账本")
    };
    let agent_str: const u8[:] = if al.has_custom_agent {
        al.agent_buf
    } else {
        kui::tr(ui, "Launch agent", "发布智能体")
    };

    if al.loading {
        return build_loading_view(ui, base, title_str, panel_bg, al.started_at, p, rm);
    }

    // Handle Undo/Redo clicks, keyboard activation, and hover/focus preview BEFORE rendering any row.
    if !al.empty && al.entries.len > 0 {
        handle_interactions(al, ui, base);
    }

    // Responsive width measurement matching Rust `measured_w` + `compact < 480.0`.
    let measured = ui.bounds_of(base).size.width;
    var width_px: f32 = 680.0;
    if measured > 40.0 {
        if abs(al.measured_w - measured) > 1.0 {
            al.measured_w = measured;
            ui.request_animation_frame();
        }
        width_px = max(260.0, measured);
    } else {
        let est = if ui.viewport_w > 40.0 { min(680.0, ui.viewport_w) } else { 680.0 };
        al.measured_w = est;
        width_px = max(260.0, est);
    }
    let compact = width_px < 480.0;

    let total_count = al.entries.len;
    let undone_cnt = al.undone_count();

    let top_bar = build_top_bar(
        ui,
        base,
        title_str,
        al.has_agent,
        agent_str,
        total_count,
        undone_cnt,
        compact,
        p,
    );

    if al.empty || total_count == 0 {
        return build_empty_view(ui, base, title_str, top_bar, panel_bg, p);
    }

    // Sort newest-first by `(age_secs, idx)`.
    let sorted_indices = sort_entry_indices(al.entries);

    // Compute live dependency blast radius from hovered/focused Undo or `point_at`.
    let preview_str, has_preview = al.active_preview_id();
    let blast = if has_preview {
        compute_undo_blast(al.entries, al.undone, preview_str)
    } else {
        UndoBlastRadius { .. }
    };

    let list_panel = build_ledger_rows(
        ui,
        base,
        al.entries,
        sorted_indices,
        al.undone,
        has_preview,
        preview_str,
        blast.also_undone,
        blast.kept_irreversible,
        compact,
        zh,
        title_str,
        panel_bg,
        p,
        rm,
    );

    var root_el = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title_str)
        .relative()
        .w_full()
        .max_w(680.0)
        .min_w_0()
        .flex_col()
        .gap(12.0)
        .child(top_bar)
        .child(list_panel);

    if al.has_toast {
        let t_eid = toast_eid(base);
        var toast_buf: u8[..128] = [];
        if al.toast_kind == 2 {
            toast_buf.append(str(
                kui::tr(ui, "Rolled back mutation chain", "已回滚关联变更链"),
                " (",
                al.toast_count,
                ")",
            ));
        } else if al.toast_kind == 1 {
            toast_buf.append(kui::tr(ui, "Undid mutation", "已撤销该项变更"));
        } else {
            toast_buf.append(kui::tr(ui, "Reapplied mutation", "已重做变更"));
        }
        let toast_el = kui::pro_timed_toast(ui, t_eid, al.toast_timer, toast_buf);
        let now_s = kui_ui::now_secs();
        let eff_age = ((if ui.is_hovered(t_eid) && al.toast_timer.hover_start >= 0.0 {
            al.toast_timer.hover_start
        } else {
            now_s
        }) - al.toast_timer.started - al.toast_timer.paused) as f32;
        if eff_age >= 2.60 && !ui.is_hovered(t_eid) {
            al.has_toast = false;
        }
        root_el = root_el.child(toast_el);
    }

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(root_el)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `begin_demo`) ---

var previews: AgentLedger[16] = [AgentLedger {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-ledger"); }
    buf48(str("agent-ledger-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let al .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        al = new(sid);
    }
    al.render(ui)
}
