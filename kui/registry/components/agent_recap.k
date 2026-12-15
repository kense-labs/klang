// AgentRecap — Overnight "While you were away" recap widget with Gaussian event-peak curve and 3-lane action board.
// 1:1 source-level, visual, layout, motion, responsive, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_recap.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_recap;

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
import primitives.ops_surface;
import components.pro_chrome;

// --- Capacity & Metric Constants (1:1 with agent_recap.rs) ---

const MAX_RECAP_EVENTS: i64 = 48;
const MAX_EMITTED_EVENTS: i64 = 16;

let CARD_H: f32 = 90.0;
let CHART_H: f32 = 96.0;

let ICON_DONE_SVG: const u8[:] = "<circle cx=\"8\" cy=\"8\" r=\"5.75\" stroke=\"currentColor\" stroke-width=\"1.35\" fill=\"none\"/><path d=\"m5.6 8.2 1.6 1.6 3.2-3.4\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let ICON_NEEDS_SVG: const u8[:] = "<circle cx=\"8\" cy=\"5.25\" r=\"2.5\" stroke=\"currentColor\" stroke-width=\"1.35\" fill=\"none\"/><path d=\"M3.25 13.25c.6-2.35 2.45-3.75 4.75-3.75s4.15 1.4 4.75 3.75\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" fill=\"none\"/>";
let ICON_FAILED_SVG: const u8[:] = "<path d=\"M7.13 2.75a1 1 0 0 1 1.74 0l5.2 9.25a1 1 0 0 1-.87 1.5H2.8a1 1 0 0 1-.87-1.5z\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linejoin=\"round\" fill=\"none\"/><path d=\"M8 6.5v2.75M8 11.25v.01\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" fill=\"none\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_recap:slot0",  "demo:agent_recap:slot1",
    "demo:agent_recap:slot2",  "demo:agent_recap:slot3",
    "demo:agent_recap:slot4",  "demo:agent_recap:slot5",
    "demo:agent_recap:slot6",  "demo:agent_recap:slot7",
    "demo:agent_recap:slot8",  "demo:agent_recap:slot9",
    "demo:agent_recap:slot10", "demo:agent_recap:slot11",
    "demo:agent_recap:slot12", "demo:agent_recap:slot13",
    "demo:agent_recap:slot14", "demo:agent_recap:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_recap.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn loading_eid(base: u64) -> u64 { eid_key(base, "recap-loading") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "recap-empty") }
fn chart_box_eid(base: u64) -> u64 { eid_key(base, "recap-chart") }
fn head_done_chk_eid(base: u64) -> u64 { eid_key(base, "recap-head-done-chk") }
fn cnt_done_eid(base: u64) -> u64 { eid_key(base, "recap-cnt-done") }
fn cnt_needs_eid(base: u64) -> u64 { eid_key(base, "recap-cnt-needs") }
fn cnt_failed_eid(base: u64) -> u64 { eid_key(base, "recap-cnt-failed") }
fn spot_u_eid(base: u64) -> u64 { eid_key(base, "recap-spot-u") }
fn spot_alpha_eid(base: u64) -> u64 { eid_key(base, "recap-spot-alpha") }
fn tip_pop_eid(base: u64) -> u64 { eid_key(base, "recap-tip-pop") }
fn announce_eid(base: u64) -> u64 { eid_key(base, "recap-announce") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "recap-toast") }

fn lane_eid(base: u64, kind: RecapKind) -> u64 {
    match kind {
        Needs => eid_key(base, "lane-Needs"),
        Failed => eid_key(base, "lane-Failed"),
        Done => eid_key(base, "lane-Done"),
    }
}

fn lane_cnt_eid(base: u64, kind: RecapKind) -> u64 {
    match kind {
        Needs => eid_key(base, "lane-cnt-Needs"),
        Failed => eid_key(base, "lane-cnt-Failed"),
        Done => eid_key(base, "lane-cnt-Done"),
    }
}

fn pdot_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("pdot-", ev_id)) }
fn pdot_sz_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("pdot-sz-", ev_id)) }
fn rcard_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("rcard-", ev_id)) }
fn rcard_chk_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("rcard-chk-", ev_id)) }
fn rcard_cnt_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("rcard-cnt-", ev_id)) }
fn rcard_pill_chk_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("rcard-pill-chk-", ev_id)) }
fn rcard_st_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("rcard-st-", ev_id)) }
fn rev_btn_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("rev-", ev_id)) }
fn act_btn_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("act-", ev_id)) }
fn retry_btn_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("retry-", ev_id)) }
fn undo_btn_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("undo-", ev_id)) }
fn redo_btn_eid(base: u64, ev_id: const u8[:]) -> u64 { eid_key(base, str("redo-", ev_id)) }

// --- UTF-8 Safe Bounded Buffer & Slice Helpers ---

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

// Lane bucket of an overnight `RecapEvent`.
enum RecapKind {
    Needs,
    Failed,
    Done,
}

// Per-card resolution state.
enum RecapCardState {
    Open,
    Resolved,
    Undone,
}

// Single overnight milestone plotted on the curve and grouped into `AgentRecap`.
struct RecapEvent {
    id: u8[..48] = [],
    kind: RecapKind = RecapKind.Done,
    position: f32 = 0.5,
    at: u8[..32] = [],
    title: u8[..96] = [],
    has_title_zh: bool = false,
    title_zh: u8[..96] = [],
    has_detail: bool = false,
    detail: u8[..128] = [],
    has_detail_zh: bool = false,
    detail_zh: u8[..128] = [],
    has_logo: bool = false,
    logo: u8[..32] = [],
    has_count: bool = false,
    count: i64 = 0,
    has_action: bool = false,
    action: u8[..48] = [],
    has_action_zh: bool = false,
    action_zh: u8[..48] = [],
    has_done_label: bool = false,
    done_label: u8[..48] = [],
    has_done_label_zh: bool = false,
    done_label_zh: u8[..48] = [],
}

// Construct a new `RecapEvent` at normalized time `position` (clamped to 0.02..=0.98).
fn event_new(
    id: const u8[:],
    kind: RecapKind,
    position: f32,
    at: const u8[:],
    title: const u8[:],
) -> RecapEvent {
    RecapEvent {
        id: buf48(id),
        kind: kind,
        position: kui_ui::clampf(position, 0.02, 0.98),
        at: buf32(at),
        title: buf96(title),
        has_title_zh: false,
        title_zh: [],
        has_detail: false,
        detail: [],
        has_detail_zh: false,
        detail_zh: [],
        has_logo: false,
        logo: [],
        has_count: false,
        count: 0,
        has_action: false,
        action: [],
        has_action_zh: false,
        action_zh: [],
        has_done_label: false,
        done_label: [],
        has_done_label_zh: false,
        done_label_zh: [],
    }
}

fn new(
    id: const u8[:],
    kind: RecapKind,
    position: f32,
    at: const u8[:],
    title: const u8[:],
) -> RecapEvent {
    event_new(id, kind, position, at, title)
}

fn with_title_zh(item: RecapEvent, title_zh: const u8[:]) -> RecapEvent {
    var out = item;
    out.has_title_zh = title_zh.len > 0;
    out.title_zh = buf96(title_zh);
    out
}

// Attach a secondary detail or error description.
fn with_detail(item: RecapEvent, detail: const u8[:]) -> RecapEvent {
    var out = item;
    out.has_detail = detail.len > 0;
    out.detail = buf128(detail);
    out
}

fn with_detail_zh(item: RecapEvent, detail_zh: const u8[:]) -> RecapEvent {
    var out = item;
    out.has_detail_zh = detail_zh.len > 0;
    out.detail_zh = buf128(detail_zh);
    out
}

// Set the app/provider artwork key ("slack", "github", "drive", "linear").
fn with_logo(item: RecapEvent, logo: const u8[:]) -> RecapEvent {
    var out = item;
    out.has_logo = logo.len > 0;
    out.logo = buf32(logo);
    out
}

// Set an aggregated item count pill (38, 17, 6) — also scales peak height.
fn with_count(item: RecapEvent, count: i64) -> RecapEvent {
    var out = item;
    out.has_count = true;
    out.count = max(0, count);
    out
}

// Customize the primary button label and resolved past-tense badge.
fn with_action_labels(
    item: RecapEvent,
    action: const u8[:],
    done_label: const u8[:],
) -> RecapEvent {
    var out = item;
    out.has_action = action.len > 0;
    out.action = buf48(action);
    out.has_done_label = done_label.len > 0;
    out.done_label = buf48(done_label);
    out
}

fn with_action_labels_zh(
    item: RecapEvent,
    action_zh: const u8[:],
    done_label_zh: const u8[:],
) -> RecapEvent {
    var out = item;
    out.has_action_zh = action_zh.len > 0;
    out.action_zh = buf48(action_zh);
    out.has_done_label_zh = done_label_zh.len > 0;
    out.done_label_zh = buf48(done_label_zh);
    out
}

fn peak_weight(item: const RecapEvent&) -> f32 {
    if item.has_count {
        if item.count >= 30 { return 0.88; }
        if item.count >= 12 { return 0.78; }
        if item.count >= 4 { return 0.66; }
    }
    0.62
}

fn event_title_text(item: const RecapEvent&, zh: bool) -> const u8[:] {
    if zh && item.has_title_zh { return item.title_zh; }
    item.title
}

fn event_detail_text(item: const RecapEvent&, zh: bool) -> const u8[:] {
    if zh && item.has_detail_zh { return item.detail_zh; }
    if item.has_detail { return item.detail; }
    ""
}

fn event_action_text(item: const RecapEvent&, zh: bool) -> const u8[:] {
    if zh && item.has_action_zh { return item.action_zh; }
    if item.has_action { return item.action; }
    match item.kind {
        Needs => if zh { "批准" } else { "Approve" },
        Failed => if zh { "重试" } else { "Retry" },
        Done => if zh { "已完成" } else { "Done" },
    }
}

fn event_done_label_text(item: const RecapEvent&, zh: bool) -> const u8[:] {
    if zh && item.has_done_label_zh { return item.done_label_zh; }
    if item.has_done_label { return item.done_label; }
    match item.kind {
        Needs => if zh { "已批准" } else { "Approved" },
        Failed => if zh { "已修复" } else { "Fixed" },
        Done => if zh { "已完成" } else { "Done" },
    }
}

// Strongly typed events emitted by `AgentRecap` (1:1 with agent_recap.rs).
enum AgentRecapEvent {
    PrimaryAction {
        id: u8[..48],
    },
    Review {
        id: u8[..48],
    },
    Undo {
        id: u8[..48],
    },
    Redo {
        id: u8[..48],
    },
    SpotlightChanged {
        has_id: bool,
        id: u8[..48],
    },
}

// Single Gaussian peak pair `(position, amplitude)` for `eval_recap_curve_peaks`.
struct RecapPeak {
    position: f32 = 0.0,
    amp: f32 = 0.62,
}

// Evaluate Gaussian sum curve from explicit `(position, amplitude)` peaks (1:1 with Rust `eval_recap_curve`).
fn eval_recap_curve_peaks(u: f32, peaks: const RecapPeak[:]) -> f32 {
    let sigma: f32 = 0.036;
    var sum: f32 = 0.0;
    var idx: i64 = 0;
    while idx < peaks.len {
        let z = (u - peaks[idx].position) / sigma;
        sum += peaks[idx].amp * exp(-0.5 * z * z);
        idx += 1;
    }
    kui_ui::clampf(sum, 0.0, 0.94)
}

// Evaluate Gaussian sum curve directly from a slice of `RecapEvent` items.
fn eval_recap_curve(u: f32, items: const RecapEvent[:]) -> f32 {
    let sigma: f32 = 0.036;
    var sum: f32 = 0.0;
    var idx: i64 = 0;
    while idx < items.len {
        let item = items[idx];
        let z = (u - item.position) / sigma;
        let amp = peak_weight(item);
        sum += amp * exp(-0.5 * z * z);
        idx += 1;
    }
    kui_ui::clampf(sum, 0.0, 0.94)
}

// Default 6-event overnight window ("6:40 PM" to "8:10 AM", 1:1 with agent_recap.rs:165-239).
fn default_recap_events() -> RecapEvent[..48] {
    var out: RecapEvent[..48] = [];
    out.push(
        event_new("refund", RecapKind.Needs, 0.56, "2:14 AM", "Refund $240 to Acme Corp")
            .with_title_zh("向 Acme Corp 退款 $240")
            .with_logo("slack")
            .with_detail("Support agent · over the $200 auto-approve limit")
            .with_detail_zh("客服智能体 · 超出 $200 自动放行额度")
            .with_action_labels("Approve", "Approved")
            .with_action_labels_zh("批准", "已批准"),
    );
    out.push(
        event_new("merge", RecapKind.Needs, 0.735, "4:37 AM", "Merge the checkout fix")
            .with_title_zh("合并结账修复补丁")
            .with_logo("github")
            .with_detail("All 212 tests green · needs maintainer merge")
            .with_detail_zh("全部 212 项测试通过 · 待维护者合并")
            .with_action_labels("Merge", "Merged")
            .with_action_labels_zh("合并", "已合并"),
    );
    out.push(
        event_new("sync", RecapKind.Failed, 0.62, "3:02 AM", "Contact sync to the CRM")
            .with_title_zh("同步联系人至 CRM")
            .with_logo("drive")
            .with_detail("Token expired after 1,284 of 3,900 contacts")
            .with_detail_zh("同步至 1,284 / 3,900 位联系人时令牌过期")
            .with_action_labels("Retry", "Fixed")
            .with_action_labels_zh("重试", "已修复"),
    );
    out.push(
        event_new("tickets", RecapKind.Done, 0.035, "7:05 PM", "Answered support tickets")
            .with_title_zh("自动回复客服工单")
            .with_logo("slack")
            .with_detail("first reply in 2 min")
            .with_detail_zh("平均首响 2 分钟")
            .with_count(38),
    );
    out.push(
        event_new("prs", RecapKind.Done, 0.115, "8:10 PM", "Closed stale pull requests")
            .with_title_zh("关闭陈旧拉取请求")
            .with_logo("github")
            .with_count(6),
    );
    out.push(
        event_new("issues", RecapKind.Done, 0.285, "10:30 PM", "Triaged new issues")
            .with_title_zh("完成新问题分级分派")
            .with_logo("linear")
            .with_detail("4 marked urgent")
            .with_detail_zh("4 项标记为紧急")
            .with_count(17),
    );
    out
}

// --- Main AgentRecap State Struct ---

struct RecapStateEntry {
    id: u8[..48] = [],
    state: RecapCardState = RecapCardState.Open,
}

struct AgentRecap {
    id_buf: u8[..64] = [],
    has_custom_title: bool = false,
    title_buf: u8[..96] = [],
    since_buf: u8[..32] = [],
    until_buf: u8[..32] = [],
    duration_buf: u8[..32] = [],
    items: RecapEvent[..48] = [],
    states: RecapStateEntry[..48] = [],
    limit: i64 = 3,
    replay_ms: i64 = 1200,
    has_spotlight: bool = false,
    spotlight_id: u8[..48] = [],
    has_last_spotlight: bool = false,
    last_spotlight_id: u8[..48] = [],
    has_hover_spot: bool = false,
    hover_spot_id: u8[..48] = [],
    loading: bool = false,
    empty: bool = false,
    started_at: f64 = 0.0,
    measured_w: f32 = 804.0,
    has_toast: bool = false,
    toast_msg: u8[..160] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    announcement: u8[..160] = [],
    event_log: AgentRecapEvent[..16] = [],
}

fn find_event_idx(items: const RecapEvent[:], target_id: const u8[:]) -> i64 {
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

fn card_state_in(states: const RecapStateEntry[:], target_id: const u8[:]) -> RecapCardState {
    if target_id.len == 0 { return RecapCardState.Open; }
    var idx: i64 = 0;
    while idx < states.len {
        if bytes_eq(states[idx].id, target_id) {
            return states[idx].state;
        }
        idx += 1;
    }
    RecapCardState.Open
}

fn set_card_state(ar: AgentRecap&, target_id: const u8[:], next_state: RecapCardState) {
    if target_id.len == 0 { return; }
    var idx: i64 = 0;
    while idx < ar.states.len {
        if bytes_eq(ar.states[idx].id, target_id) {
            ar.states[idx].state = next_state;
            return;
        }
        idx += 1;
    }
    if ar.states.len < MAX_RECAP_EVENTS {
        ar.states.push(RecapStateEntry {
            id: buf48(target_id),
            state: next_state,
        });
    }
}

fn push_event(ar: AgentRecap&, ev_item: AgentRecapEvent) {
    if ar.event_log.len >= MAX_EMITTED_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < ar.event_log.len {
            ar.event_log[idx] = ar.event_log[idx + 1];
            idx += 1;
        }
        ar.event_log.resize(MAX_EMITTED_EVENTS - 1);
    }
    ar.event_log.push(ev_item);
}

fn show_toast(ar: AgentRecap&, msg: const u8[:]) {
    ar.has_toast = msg.len > 0;
    ar.toast_msg = buf160(msg);
    ar.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

// --- Public Constructor, Builders, Getters & Mutators (1:1 Rust Parity) ---

// Create an `AgentRecap` preloaded with the 6-event overnight window ("6:40 PM" to "8:10 AM").
fn recap_new(id: const u8[:] = "morning-recap") -> AgentRecap {
    let clean_id = if id.len > 0 { id } else { "morning-recap" };
    AgentRecap {
        id_buf: buf64(clean_id),
        has_custom_title: false,
        title_buf: [],
        since_buf: buf32("6:40 PM"),
        until_buf: buf32("8:10 AM"),
        duration_buf: buf32("13h 30m"),
        items: default_recap_events(),
        states: [],
        limit: 3,
        replay_ms: 1200,
        has_spotlight: false,
        spotlight_id: [],
        has_last_spotlight: false,
        last_spotlight_id: [],
        has_hover_spot: false,
        hover_spot_id: [],
        loading: false,
        empty: false,
        started_at: kui_ui::now_secs(),
        measured_w: 804.0,
        has_toast: false,
        toast_msg: [],
        toast_timer: kui::ProToastTimer {},
        announcement: [],
        event_log: [],
    }
}

fn new(id: const u8[:] = "morning-recap") -> AgentRecap {
    recap_new(id)
}

fn id_str(ar: const AgentRecap&) -> const u8[:] {
    if ar.id_buf.len > 0 { return ar.id_buf; }
    "morning-recap"
}

// Override the main heading ("While you were away" by default).
fn with_title(ar: AgentRecap, title: const u8[:]) -> AgentRecap {
    var out = ar;
    out.has_custom_title = title.len > 0;
    out.title_buf = buf96(title);
    out
}

// Customize the offline window labels (`since`, `until`, and elapsed `duration` badge).
fn with_window(
    ar: AgentRecap,
    since: const u8[:],
    until: const u8[:],
    duration: const u8[:],
) -> AgentRecap {
    var out = ar;
    out.since_buf = buf32(since);
    out.until_buf = buf32(until);
    out.duration_buf = buf32(duration);
    out
}

// Provide custom overnight `RecapEvent` items (up to 48, no 8-event cap).
fn with_events(ar: AgentRecap, src: const RecapEvent[:]) -> AgentRecap {
    var out = ar;
    out.items.resize(0);
    let n = min(src.len, MAX_RECAP_EVENTS);
    var idx: i64 = 0;
    while idx < n {
        out.items.push(src[idx]);
        idx += 1;
    }
    out
}

// Set the maximum cards shown per lane (3 default; lanes reserve equal height for `limit`).
fn with_limit(ar: AgentRecap, limit: i64) -> AgentRecap {
    var out = ar;
    out.limit = max(1, limit);
    out
}

// Configure the initial curve replay duration in milliseconds (`0` shows everything immediately).
fn with_replay_ms(ar: AgentRecap, replay_ms: i64) -> AgentRecap {
    var out = ar;
    out.replay_ms = max(0, replay_ms);
    out
}

// Render skeleton placeholders while overnight events load.
fn with_loading(ar: AgentRecap, loading: bool) -> AgentRecap {
    var out = ar;
    out.loading = loading;
    out
}

// Render the empty overnight recap state.
fn with_empty(ar: AgentRecap, empty: bool) -> AgentRecap {
    var out = ar;
    out.empty = empty;
    out
}

fn set_loading(ar: AgentRecap&, loading: bool) {
    ar.loading = loading;
}

fn set_empty(ar: AgentRecap&, empty: bool) {
    ar.empty = empty;
}

fn set_replay_ms(ar: AgentRecap&, replay_ms: i64) {
    ar.replay_ms = max(0, replay_ms);
}

fn set_limit(ar: AgentRecap&, limit: i64) {
    ar.limit = max(1, limit);
}

// Restart the overnight curve reveal animation from 0.0 -> 1.0.
fn replay(ar: AgentRecap&) {
    ar.started_at = kui_ui::now_secs();
}

fn card_state(ar: const AgentRecap&, event_id: const u8[:]) -> RecapCardState {
    card_state_in(ar.states, event_id)
}

fn recap_events(ar: const AgentRecap&) -> const RecapEvent[:] {
    ar.items
}

fn events(ar: const AgentRecap&) -> const AgentRecapEvent[:] {
    ar.event_log
}

fn clear_events(ar: AgentRecap&) {
    ar.event_log.resize(0);
}

fn spotlight_id(ar: const AgentRecap&) -> const u8[:], bool {
    if ar.has_spotlight {
        return ar.spotlight_id, true;
    }
    return "", false;
}

fn announcement_text(ar: const AgentRecap&) -> const u8[:] {
    ar.announcement
}

fn live_counts_from(items: const RecapEvent[:], states: const RecapStateEntry[:]) -> i64, i64, i64 {
    var done_n: i64 = 0;
    var needs_n: i64 = 0;
    var failed_n: i64 = 0;
    var idx: i64 = 0;
    while idx < items.len {
        let item = items[idx];
        let st = card_state_in(states, item.id);
        match item.kind {
            Needs => {
                if st == RecapCardState.Open { needs_n += 1; }
                else if st == RecapCardState.Resolved { done_n += 1; }
            },
            Failed => {
                if st == RecapCardState.Open { failed_n += 1; }
                else if st == RecapCardState.Resolved { done_n += 1; }
            },
            Done => {
                if st != RecapCardState.Undone { done_n += 1; }
            },
        }
        idx += 1;
    }
    return done_n, needs_n, failed_n;
}

fn live_counts(ar: const AgentRecap&) -> i64, i64, i64 {
    live_counts_from(ar.items, ar.states)
}

fn set_spotlight(ar: AgentRecap&, target_id: const u8[:]) {
    if target_id.len == 0 {
        clear_spotlight(ar);
        return;
    }
    if ar.has_spotlight && bytes_eq(ar.spotlight_id, target_id) {
        return;
    }
    let id_b = buf48(target_id);
    ar.has_spotlight = true;
    ar.spotlight_id = id_b;
    ar.has_last_spotlight = true;
    ar.last_spotlight_id = id_b;
    push_event(ar, AgentRecapEvent.SpotlightChanged { has_id: true, id: id_b });
}

fn clear_spotlight(ar: AgentRecap&) {
    if !ar.has_spotlight { return; }
    ar.has_spotlight = false;
    ar.spotlight_id.resize(0);
    push_event(ar, AgentRecapEvent.SpotlightChanged { has_id: false, id: [] });
}

fn run_primary(ar: AgentRecap&, event_id: const u8[:], zh: bool = false) -> bool {
    let idx = find_event_idx(ar.items, event_id);
    if idx < 0 { return false; }
    let item = ar.items[idx];
    let done_lbl = event_done_label_text(item, zh);
    let title_txt = event_title_text(item, zh);
    let msg = buf160(str(done_lbl, ": ", title_txt));
    set_card_state(ar, item.id, RecapCardState.Resolved);
    ar.announcement = msg;
    show_toast(ar, msg);
    push_event(ar, AgentRecapEvent.PrimaryAction { id: item.id });
    true
}

fn run_review(ar: AgentRecap&, event_id: const u8[:], zh: bool = false) -> bool {
    let idx = find_event_idx(ar.items, event_id);
    if idx < 0 { return false; }
    let item = ar.items[idx];
    let prefix: const u8[:] = if zh { "已打开复核" } else { "Opened review" };
    let title_txt = event_title_text(item, zh);
    let msg = buf160(str(prefix, ": ", title_txt));
    show_toast(ar, msg);
    ar.has_spotlight = true;
    ar.spotlight_id = item.id;
    ar.has_last_spotlight = true;
    ar.last_spotlight_id = item.id;
    push_event(ar, AgentRecapEvent.Review { id: item.id });
    true
}

fn run_undo(ar: AgentRecap&, event_id: const u8[:], zh: bool = false) -> bool {
    let idx = find_event_idx(ar.items, event_id);
    if idx < 0 { return false; }
    let item = ar.items[idx];
    let next_state = match item.kind {
        Done => RecapCardState.Undone,
        _ => RecapCardState.Open,
    };
    set_card_state(ar, item.id, next_state);
    let prefix: const u8[:] = if zh { "已撤销" } else { "Undid" };
    let title_txt = event_title_text(item, zh);
    let msg = buf160(str(prefix, ": ", title_txt));
    ar.announcement = msg;
    show_toast(ar, msg);
    push_event(ar, AgentRecapEvent.Undo { id: item.id });
    true
}

fn run_redo(ar: AgentRecap&, event_id: const u8[:], zh: bool = false) -> bool {
    let idx = find_event_idx(ar.items, event_id);
    if idx < 0 { return false; }
    let item = ar.items[idx];
    set_card_state(ar, item.id, RecapCardState.Open);
    let prefix: const u8[:] = if zh { "已重做" } else { "Reapplied" };
    let title_txt = event_title_text(item, zh);
    let msg = buf160(str(prefix, ": ", title_txt));
    ar.announcement = msg;
    show_toast(ar, msg);
    push_event(ar, AgentRecapEvent.Redo { id: item.id });
    true
}

// --- Shared Visual Helpers (matching pro_chrome.rs) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn shadow_xs_token() -> kgpui::BoxShadow {
    kui_ui::box_shadow(kgpui::black().opacity(0.05), kui_ui::point(0.0, 1.0), 2.0, 0.0)
}

fn build_rolling_int(
    ui: kui_ui::Ui&,
    eid: u64,
    value: i64,
    font_size: f32,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, eid, value);
    let rounded: i64 = max(0, floor(shown + 0.5) as i64);
    kui_ui::text_el(ui, str(rounded))
        .relative()
        .top(dy)
        .text_size(font_size)
        .font_medium()
        .text_color(color)
        .whitespace_nowrap()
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
    with_shadow_xs: bool,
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

    var el = kui_ui::div(ui)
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
        .child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .h_full()
                .flex_row()
                .items_center()
                .child(content),
        );
    if with_shadow_xs {
        el = el.shadow(shadow_xs_token());
    }
    el
}

// --- Pre-Render Interaction Handling (Zero 1-Frame Stale Counts/Dots/Cards) ---

fn is_card_subtree_hovered(ui: const kui_ui::Ui&, base: u64, ev_id: const u8[:]) -> bool {
    ui.is_hovered(rcard_eid(base, ev_id))
        || ui.is_hovered(rev_btn_eid(base, ev_id))
        || ui.is_hovered(act_btn_eid(base, ev_id))
        || ui.is_hovered(retry_btn_eid(base, ev_id))
        || ui.is_hovered(undo_btn_eid(base, ev_id))
        || ui.is_hovered(redo_btn_eid(base, ev_id))
}

fn find_hovered_event_id(
    items: const RecapEvent[:],
    ui: const kui_ui::Ui&,
    base: u64,
) -> u8[..48], bool {
    // Peak dots take priority when hovered directly.
    var idx: i64 = 0;
    while idx < items.len {
        let ev_id = items[idx].id;
        if ui.is_hovered(pdot_eid(base, ev_id)) {
            return ev_id, true;
        }
        idx += 1;
    }
    idx = 0;
    while idx < items.len {
        let ev_id = items[idx].id;
        if is_card_subtree_hovered(ui, base, ev_id) {
            return ev_id, true;
        }
        idx += 1;
    }
    return [], false;
}

fn handle_interactions(ar: AgentRecap&, ui: kui_ui::Ui&, base: u64, zh: bool) {
    let n = ar.items.len;
    if n <= 0 {
        if ar.has_hover_spot {
            ar.has_hover_spot = false;
            ar.hover_spot_id.resize(0);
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

    // 1. Sync edge-triggered pointer hover across peak dots AND cards (two-way cross-highlight).
    let cur_hov_id, cur_has_hov = find_hovered_event_id(ar.items, ui, base);
    let hover_changed = (cur_has_hov != ar.has_hover_spot)
        || (cur_has_hov && !bytes_eq(cur_hov_id, ar.hover_spot_id));
    if hover_changed {
        let prev_has = ar.has_hover_spot;
        let prev_id = ar.hover_spot_id;
        ar.has_hover_spot = cur_has_hov;
        if cur_has_hov {
            ar.hover_spot_id = cur_hov_id;
            set_spotlight(ar, cur_hov_id);
        } else {
            ar.hover_spot_id.resize(0);
            if prev_has && ar.has_spotlight && bytes_eq(ar.spotlight_id, prev_id) {
                clear_spotlight(ar);
            }
        }
    }

    // 2. Handle card footer button clicks & keyboard activations BEFORE rendering header/chart/lanes.
    var handled_action = false;
    var idx: i64 = 0;
    while idx < n {
        let item = ar.items[idx];
        let st = card_state_in(ar.states, item.id);
        if item.kind == RecapKind.Needs && st == RecapCardState.Open {
            let rev_id = rev_btn_eid(base, item.id);
            let act_id = act_btn_eid(base, item.id);
            if ui.was_clicked(rev_id) || (ui.is_focused(rev_id) && key_activate) {
                let target = item.id;
                let _ = run_review(ar, target, zh);
                handled_action = true;
                break;
            }
            let act_fvis = ui.is_focus_visible(act_id);
            if ui.was_clicked(act_id) || (ui.is_focused(act_id) && key_activate) {
                let target = item.id;
                if run_primary(ar, target, zh) && act_fvis {
                    ui.set_focus(undo_btn_eid(base, target), true);
                }
                handled_action = true;
                break;
            }
        } else if item.kind == RecapKind.Failed && st == RecapCardState.Open {
            let ret_id = retry_btn_eid(base, item.id);
            let ret_fvis = ui.is_focus_visible(ret_id);
            if ui.was_clicked(ret_id) || (ui.is_focused(ret_id) && key_activate) {
                let target = item.id;
                if run_primary(ar, target, zh) && ret_fvis {
                    ui.set_focus(undo_btn_eid(base, target), true);
                }
                handled_action = true;
                break;
            }
        } else if st == RecapCardState.Undone {
            let redo_id = redo_btn_eid(base, item.id);
            let redo_fvis = ui.is_focus_visible(redo_id);
            if ui.was_clicked(redo_id) || (ui.is_focused(redo_id) && key_activate) {
                let target = item.id;
                if run_redo(ar, target, zh) && redo_fvis {
                    ui.set_focus(undo_btn_eid(base, target), true);
                }
                handled_action = true;
                break;
            }
        } else {
            let undo_id = undo_btn_eid(base, item.id);
            let undo_fvis = ui.is_focus_visible(undo_id);
            if ui.was_clicked(undo_id) || (ui.is_focused(undo_id) && key_activate) {
                let target = item.id;
                let kind = item.kind;
                if run_undo(ar, target, zh) && undo_fvis {
                    let next_focus = match kind {
                        Done => redo_btn_eid(base, target),
                        Needs => act_btn_eid(base, target),
                        Failed => retry_btn_eid(base, target),
                    };
                    ui.set_focus(next_focus, true);
                }
                handled_action = true;
                break;
            }
        }
        idx += 1;
    }

    // 3. Handle peak dot & card click / keyboard activation to toggle spotlight.
    if !handled_action {
        idx = 0;
        while idx < n {
            let ev_id = ar.items[idx].id;
            let dot_id = pdot_eid(base, ev_id);
            let crd_id = rcard_eid(base, ev_id);
            let dot_act = ui.was_clicked(dot_id) || (ui.is_focused(dot_id) && key_activate);
            let crd_act = ui.was_clicked(crd_id) || (ui.is_focused(crd_id) && key_activate);
            if dot_act || crd_act {
                if ar.has_spotlight && bytes_eq(ar.spotlight_id, ev_id) {
                    clear_spotlight(ar);
                } else {
                    set_spotlight(ar, ev_id);
                }
                break;
            }
            idx += 1;
        }
    }

    // 4. Escape clears spotlight and dismisses focus cleanly.
    if key_escape {
        clear_spotlight(ar);
        var f_idx: i64 = 0;
        while f_idx < ar.items.len {
            let fid = ar.items[f_idx].id;
            if ui.is_focused(pdot_eid(base, fid))
                || ui.is_focused(rcard_eid(base, fid))
                || ui.is_focused(rev_btn_eid(base, fid))
                || ui.is_focused(act_btn_eid(base, fid))
                || ui.is_focused(retry_btn_eid(base, fid))
                || ui.is_focused(undo_btn_eid(base, fid))
                || ui.is_focused(redo_btn_eid(base, fid))
            {
                ui.clear_focus();
                break;
            }
            f_idx += 1;
        }
    }
}

// --- Chart Painting Helpers (140 Samples + Vertical Linear Gradient) ---

fn paint_area_gradient(
    dl: kui_ui::DrawList&,
    xs: const f32[:],
    ys: const f32[:],
    bot_y: f32,
    base_color: kgpui::Hsla,
    top_a: f32,
) {
    if xs.len < 2 || ys.len < 2 || top_a <= 0.0005 { return; }
    let count = min(xs.len, ys.len);
    var min_y = ys[0];
    var idx: i64 = 1;
    while idx < count {
        if ys[idx] < min_y { min_y = ys[idx]; }
        idx += 1;
    }
    let y_span = max(1.0, bot_y - min_y);
    let ch = kgpui::color_channels(base_color);
    let start_v = dl.begin_tris();
    var seg: i64 = 0;
    while seg + 1 < count {
        let x0 = xs[seg];
        let y0 = ys[seg];
        let x1 = xs[seg + 1];
        let y1 = ys[seg + 1];
        let a0 = top_a * (1.0 - kui_ui::clamp01((y0 - min_y) / y_span));
        let a1 = top_a * (1.0 - kui_ui::clamp01((y1 - min_y) / y_span));

        dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: ch.r, g: ch.g, b: ch.b, a: a0 });
        dl.vertices.push(kui_ui::PathVertex { x: x1, y: y1, r: ch.r, g: ch.g, b: ch.b, a: a1 });
        dl.vertices.push(kui_ui::PathVertex { x: x1, y: bot_y, r: ch.r, g: ch.g, b: ch.b, a: 0.0 });

        dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: ch.r, g: ch.g, b: ch.b, a: a0 });
        dl.vertices.push(kui_ui::PathVertex { x: x1, y: bot_y, r: ch.r, g: ch.g, b: ch.b, a: 0.0 });
        dl.vertices.push(kui_ui::PathVertex { x: x0, y: bot_y, r: ch.r, g: ch.g, b: ch.b, a: 0.0 });
        seg += 1;
    }
    dl.end_tris(start_v);
}

fn build_chart_canvas(
    ui: kui_ui::Ui&,
    items: const RecapEvent[:],
    chart_w: f32,
    reveal: f32,
    smooth_u: f32,
    spot_alpha: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let grid_c = p.line_soft;
    let stroke_c = if p.dark {
        kui_ui::hsla(0.0, 0.0, 1.0, 0.50)
    } else {
        kui_ui::hsla(0.0, 0.0, 0.0, 0.42)
    };
    let area_rgb = if p.dark { kgpui::white() } else { kgpui::black() };
    let area_top_a: f32 = if p.dark { 0.085 } else { 0.07 };
    let cursor_c = if p.dark {
        kui_ui::hsla(0.0, 0.0, 1.0, 0.28 * spot_alpha)
    } else {
        kui_ui::hsla(0.0, 0.0, 0.0, 0.22 * spot_alpha)
    };

    let pad_top: f32 = 10.0;
    let pad_bot: f32 = 6.0;
    let usable_h = max(10.0, CHART_H - pad_top - pad_bot);
    let baseline_y = CHART_H - pad_bot;

    var dl = kui_ui::DrawList { .. };

    // Subtle background grid (4 horizontal bands + 16 vertical columns).
    var gr: i64 = 0;
    while gr <= 4 {
        let gy = (gr / 4.0) * (CHART_H - 1.0);
        var gl = kui_ui::PathBuilder { .. };
        gl.move_to(kui_ui::point(0.0, gy));
        gl.line_to(kui_ui::point(chart_w, gy));
        gl.stroke_into(dl, 1.0, grid_c, false);
        gr += 1;
    }
    var gc: i64 = 1;
    while gc < 16 {
        let gx = (gc / 16.0) * chart_w;
        var gl = kui_ui::PathBuilder { .. };
        gl.move_to(kui_ui::point(gx, 0.0));
        gl.line_to(kui_ui::point(gx, CHART_H));
        gl.stroke_into(dl, 1.0, grid_c, false);
        gc += 1;
    }

    // Spotlight vertical guide line.
    if spot_alpha > 0.01 {
        let cx_line = smooth_u * chart_w;
        var cur = kui_ui::PathBuilder { .. };
        cur.move_to(kui_ui::point(cx_line, 0.0));
        cur.line_to(kui_ui::point(cx_line, CHART_H));
        cur.stroke_into(dl, 1.0, cursor_c, false);
    }

    // 140-sample Gaussian event-peak curve with reveal sweep + vertical linear gradient.
    let samples: i64 = 140;
    let raw_vis = ceil(samples * reveal) as i64;
    let visible_samples = max(2, min(samples, raw_vis));

    var xs: f32[..144] = [];
    var ys: f32[..144] = [];
    var line_pb = kui_ui::PathBuilder { .. };

    var s: i64 = 0;
    while s <= visible_samples {
        let u = (s as f32) / samples;
        let val = eval_recap_curve(u, items);
        let px_x = u * chart_w;
        let px_y = baseline_y - val * usable_h;
        xs.push(px_x);
        ys.push(px_y);
        if s == 0 {
            line_pb.move_to(kui_ui::point(px_x, px_y));
        } else {
            line_pb.line_to(kui_ui::point(px_x, px_y));
        }
        s += 1;
    }

    paint_area_gradient(dl, xs, ys, baseline_y, area_rgb, area_top_a);
    line_pb.stroke_into(dl, 1.5, stroke_c, true);

    kui_ui::canvas_el(ui, chart_w, CHART_H, dl.vertices)
        .absolute()
        .top(0.0)
        .left(0.0)
}

// --- Modular UI Builder Helpers (libtcc -O2 Safe) ---

fn build_loading_lanes(
    ui: kui_ui::Ui&,
    phase: f32,
    stack_lanes: bool,
    avail_w: f32,
) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().gap(10.0);
    if stack_lanes {
        row = row.flex_col();
    } else {
        row = row.flex_row();
    }
    let bar_w = if stack_lanes {
        avail_w
    } else {
        max(60.0, (avail_w - 20.0) / 3.0)
    };
    let bar_h: f32 = if stack_lanes { 120.0 } else { 210.0 };
    var idx: i64 = 0;
    while idx < 3 {
        let fidx = idx as f32;
        var slot = kui_ui::div(ui)
            .child(kui::pro_skeleton_bar_shimmer(ui, bar_w, bar_h, 12.0, phase + fidx * 0.1));
        if stack_lanes {
            slot = slot.w_full();
        } else {
            slot = slot.flex_1().min_w_0();
        }
        row = row.child(slot);
        idx += 1;
    }
    row
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    card_bg: kgpui::Hsla,
    width_px: f32,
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
    let avail_w = max(200.0, width_px - 34.0);
    let stack_lanes = width_px < 640.0;

    let card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title_str)
        .w_full()
        .max_w(860.0)
        .min_w_0()
        .p(16.0)
        .rounded(14.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .id_u64(loading_eid(base))
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, min(180.0, avail_w * 0.55), 20.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, min(160.0, avail_w * 0.42), 14.0, 4.0, phase + 0.15)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, min(420.0, avail_w), 88.0, 8.0, phase + 0.2))
        .child(build_loading_lanes(ui, phase, stack_lanes, avail_w));

    kui_ui::div(ui).w_full().flex_row().justify_center().child(card)
}

fn build_head_row(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    since_label: const u8[:],
    duration_pill: const u8[:],
    done_cnt: i64,
    needs_cnt: i64,
    failed_cnt: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_start()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, title_str)
                        .text_size(15.0)
                        .line_height(22.0)
                        .font_medium()
                        .text_color(p.strong),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(ui, str(kui::tr(ui, "Since", "始于"), " ", since_label))
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        )
                        .child(
                            kui_ui::div(ui)
                                .h(18.0)
                                .px_pad(6.0)
                                .rounded(5.0)
                                .bg(p.chip)
                                .flex_row()
                                .items_center()
                                .flex_none()
                                .child(
                                    kui_ui::text_el(ui, duration_pill)
                                        .text_size(11.5)
                                        .font_medium()
                                        .text_color(p.text)
                                        .whitespace_nowrap(),
                                ),
                        ),
                ),
        )
        .child(
            kui_ui::div(ui)
                .pt(3.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .flex_none()
                        .child(kui::pro_check_draw(ui, head_done_chk_eid(base), done_cnt > 0, 14.0, false, p.green_ink))
                        .child(build_rolling_int(ui, cnt_done_eid(base), done_cnt, 12.0, p.ink))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "done", "已完成"))
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .flex_none()
                        .child(kui_ui::svg_el(ui, ICON_NEEDS_SVG, 14.0, 16.0, p.muted))
                        .child(build_rolling_int(ui, cnt_needs_eid(base), needs_cnt, 12.0, p.ink))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "need you", "待确认"))
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .flex_none()
                        .child(kui_ui::svg_el(ui, ICON_FAILED_SVG, 14.0, 16.0, p.muted))
                        .child(build_rolling_int(ui, cnt_failed_eid(base), failed_cnt, 12.0, p.ink))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "failed", "失败"))
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                ),
        )
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    head_row: kui_ui::El,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let empty_box = kui_ui::div(ui)
        .id_u64(empty_eid(base))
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
                .child(kui::pro_icon(ui, kui::ProIcon.Clock, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Quiet night — zero agent events", "离线期间无智能体事件"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
                .text_center(),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(320.0)
                .flex_row()
                .justify_center()
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Overnight approvals, failures, and completed background work appear here when you return.",
                            "后台智能体在离线期间产生的待审批、异常与已完成事项会汇总在此。",
                        ),
                    )
                    .text_size(13.0)
                    .line_height(19.0)
                    .text_color(p.muted)
                    .text_center(),
                ),
        );

    let card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title_str)
        .w_full()
        .max_w(860.0)
        .min_w_0()
        .p(16.0)
        .rounded(14.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .gap(12.0)
        .child(head_row)
        .child(empty_box);

    kui_ui::div(ui).w_full().flex_row().justify_center().child(card)
}

fn build_peak_dots_layer(
    ui: kui_ui::Ui&,
    base: u64,
    items: const RecapEvent[:],
    states: const RecapStateEntry[:],
    has_spot: bool,
    spot_id: const u8[:],
    has_tip_ref: bool,
    tip_ref_idx: i64,
    chart_w: f32,
    reveal: f32,
    smooth_u: f32,
    card_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let usable_h = CHART_H - 16.0;
    let dot_neutral = if p.dark {
        kui_ui::hsla(0.0, 0.0, 1.0, 0.68)
    } else {
        kui_ui::hsla(0.0, 0.0, 0.0, 0.58)
    };

    var layer = kui_ui::div(ui).absolute().inset_0();
    var idx: i64 = 0;
    while idx < items.len {
        let item = items[idx];
        // Gate unrevealed peak dots cleanly during curve reveal sweep (1:1 with agent_recap.rs:1248).
        if item.position <= reveal + 0.02 {
            let st = card_state_in(states, item.id);
            let dot_c = if item.kind == RecapKind.Needs && st == RecapCardState.Open {
                p.orange
            } else if item.kind == RecapKind.Failed && st == RecapCardState.Open {
                p.red
            } else {
                dot_neutral
            };
            let is_hot = has_spot && bytes_eq(spot_id, item.id);
            let dot_sz = kui::pro_spring_f32(
                ui,
                pdot_sz_eid(base, item.id),
                if is_hot { 9.0 } else { 6.0 },
                0.20,
            );
            let val = eval_recap_curve(item.position, items);
            let py = (CHART_H - 6.0) - val * usable_h;
            let hit_sz: f32 = 18.0;
            let left_px = item.position * chart_w - hit_sz * 0.5;
            let top_px = py - hit_sz * 0.5;
            let item_title = event_title_text(item, zh);
            let aria_lbl = buf128(str(item.at, " · ", item_title));

            layer = layer.child(
                kui_ui::div(ui)
                    .id_u64(pdot_eid(base, item.id))
                    .role(kgpui::Role.Button)
                    .aria_label(aria_lbl)
                    .selected(is_hot)
                    .tab_index(0)
                    .focus_ring(p.focus)
                    .absolute()
                    .left(left_px)
                    .top(top_px)
                    .size(hit_sz)
                    .rounded_full()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui)
                            .size(dot_sz)
                            .rounded_full()
                            .bg(dot_c)
                            .border(1.5)
                            .border_color(card_bg),
                    ),
            );
        }
        idx += 1;
    }

    // Floating spotlight tooltip using bidirectional popover presence (200ms enter / 150ms exit + 5px settle).
    let tip_amt = kui::pro_phase(ui, tip_pop_eid(base), has_spot, 0.20, 0.15);
    if tip_amt > 0.005 && has_tip_ref && tip_ref_idx >= 0 && tip_ref_idx < items.len {
        let tip_ev = items[tip_ref_idx];
        let tip_title = event_title_text(tip_ev, zh);
        let tip_txt = buf160(str(tip_ev.at, " · ", tip_title));
        let tip_bg = kui_ui::rgb(if p.dark { 0xfafafa } else { 0x18181b });
        let tip_fg = kui_ui::rgb(if p.dark { 0x111113 } else { 0xfafafa });
        let clamped_u = kui_ui::clampf(smooth_u, 0.14, 0.86);
        let tip_w = min(192.0, max(120.0, chart_w - 8.0));
        let tip_left = kui_ui::clampf(clamped_u * chart_w - tip_w * 0.5, 4.0, max(4.0, chart_w - tip_w - 4.0));
        let tip_dy = 5.0 * (1.0 - tip_amt);

        layer = layer.child(
            kui_ui::div(ui)
                .absolute()
                .top(4.0)
                .left(tip_left)
                .w(tip_w)
                .flex_row()
                .justify_center()
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .top(tip_dy)
                        .opacity(tip_amt)
                        .max_w(240.0)
                        .px_pad(8.0)
                        .py_pad(3.0)
                        .rounded(6.0)
                        .bg(tip_bg)
                        .shadow_sm()
                        .overflow_hidden()
                        .child(
                            kui_ui::text_el(ui, tip_txt)
                                .text_size(11.5)
                                .text_color(tip_fg)
                                .truncate(),
                        ),
                ),
        );
    }

    layer
}

fn build_card(
    ui: kui_ui::Ui&,
    base: u64,
    item: const RecapEvent&,
    st: RecapCardState,
    is_hot: bool,
    card_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let is_quiet = st == RecapCardState.Resolved || st == RecapCardState.Undone;
    let is_done_check = st == RecapCardState.Resolved
        || (item.kind == RecapKind.Done && st == RecapCardState.Open);

    let mark_el = if st == RecapCardState.Resolved {
        kui::pro_check_draw(ui, rcard_chk_eid(base, item.id), true, 18.0, true, p.green_ink)
    } else if item.has_logo {
        kui_ui::div(ui)
            .flex_none()
            .opacity(if st == RecapCardState.Undone { 0.5 } else { 1.0 })
            .child(kui::pro_app_tile(ui, item.logo, 18.0))
    } else if is_done_check {
        kui::pro_check_draw(ui, rcard_chk_eid(base, item.id), true, 18.0, true, p.green_ink)
    } else {
        kui_ui::div(ui)
            .size(18.0)
            .flex_none()
            .rounded(5.0)
            .bg(p.chip)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 11.0, p.muted))
    };

    let item_title = event_title_text(item, zh);
    let item_detail = event_detail_text(item, zh);
    let detail_color = if item.kind == RecapKind.Failed && st == RecapCardState.Open {
        p.red
    } else {
        p.muted
    };

    let top_row = kui_ui::div(ui)
        .w_full()
        .h(20.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(mark_el)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, item_title)
                        .w_full()
                        .text_size(13.0)
                        .font_medium()
                        .text_color(if is_quiet { p.muted } else { p.ink })
                        .truncate(),
                ),
        );

    var detail_slot = kui_ui::div(ui).flex_1().min_w_0().overflow_hidden();
    if item_detail.len > 0 {
        detail_slot = detail_slot.child(
            kui_ui::text_el(ui, item_detail)
                .w_full()
                .text_size(12.0)
                .text_color(detail_color)
                .truncate(),
        );
    }

    var meta_row = kui_ui::div(ui)
        .w_full()
        .h(18.0)
        .pl(26.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(detail_slot);

    if item.has_count {
        meta_row = meta_row.child(
            kui_ui::div(ui)
                .h(16.0)
                .px_pad(5.0)
                .flex_none()
                .rounded(4.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .child(build_rolling_int(ui, rcard_cnt_eid(base, item.id), item.count, 10.5, p.text)),
        );
    }

    meta_row = meta_row.child(
        kui_ui::text_el(ui, item.at)
            .flex_none()
            .text_size(11.0)
            .text_color(p.faint)
            .whitespace_nowrap(),
    );

    let hover_ghost = p.hover;
    let hover_main = kui::pro_mix_color(card_bg, p.ink, 0.04);
    var foot_row = kui_ui::div(ui)
        .w_full()
        .h(24.0)
        .mt(6.0)
        .flex_row()
        .items_center();

    if item.kind == RecapKind.Needs && st == RecapCardState.Open {
        let act_lbl = event_action_text(item, zh);
        let rev_aria = buf128(str("Review: ", item_title));
        let act_aria = buf128(str(act_lbl, ": ", item_title));
        let rev_btn = build_tactile_btn(
            ui,
            rev_btn_eid(base, item.id),
            rev_aria,
            6.0,
            kgpui::transparent_black(),
            hover_ghost,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            false,
            kui_ui::div(ui)
                .h(24.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Review", "查看"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
            p,
            rm,
        );
        let act_btn = build_tactile_btn(
            ui,
            act_btn_eid(base, item.id),
            act_aria,
            6.0,
            card_bg,
            hover_main,
            p.line_strong,
            p.line_strong,
            false,
            !p.dark,
            kui_ui::div(ui)
                .h(24.0)
                .px_pad(9.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, act_lbl)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                ),
            p,
            rm,
        );
        foot_row = foot_row.justify_end().gap(4.0).child(rev_btn).child(act_btn);
    } else if item.kind == RecapKind.Failed && st == RecapCardState.Open {
        let act_lbl = event_action_text(item, zh);
        let ret_aria = buf128(str(act_lbl, ": ", item_title));
        let ret_btn = build_tactile_btn(
            ui,
            retry_btn_eid(base, item.id),
            ret_aria,
            6.0,
            card_bg,
            hover_main,
            p.line_strong,
            p.line_strong,
            false,
            !p.dark,
            kui_ui::div(ui)
                .h(24.0)
                .px_pad(9.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, act_lbl)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                ),
            p,
            rm,
        );
        foot_row = foot_row.justify_end().child(ret_btn);
    } else if st == RecapCardState.Undone {
        let redo_aria = buf128(str("Redo: ", item_title));
        let redo_btn = build_tactile_btn(
            ui,
            redo_btn_eid(base, item.id),
            redo_aria,
            6.0,
            kgpui::transparent_black(),
            hover_ghost,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            false,
            kui_ui::div(ui)
                .h(24.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Redo", "重做"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
            p,
            rm,
        );
        foot_row = foot_row
            .justify_between()
            .child(
                kui_ui::div(ui)
                    .h(20.0)
                    .px_pad(6.0)
                    .rounded(5.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .flex_none()
                    .child(kui::pro_swap_label(
                        ui,
                        rcard_st_eid(base, item.id),
                        kui::tr(ui, "Undone", "已撤销"),
                        11.5,
                        p.muted,
                        true,
                    )),
            )
            .child(redo_btn);
    } else {
        let badge_lbl: const u8[:] = if st == RecapCardState.Resolved {
            event_done_label_text(item, zh)
        } else {
            kui::tr(ui, "Done", "已完成")
        };
        let undo_aria = buf128(str("Undo: ", item_title));
        let undo_btn = build_tactile_btn(
            ui,
            undo_btn_eid(base, item.id),
            undo_aria,
            6.0,
            kgpui::transparent_black(),
            hover_ghost,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            false,
            false,
            kui_ui::div(ui)
                .h(24.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
            p,
            rm,
        );
        foot_row = foot_row
            .justify_between()
            .child(
                kui_ui::div(ui)
                    .h(20.0)
                    .px_pad(6.0)
                    .rounded(5.0)
                    .bg(p.green_soft)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .flex_none()
                    .child(kui::pro_check_draw(
                        ui,
                        rcard_pill_chk_eid(base, item.id),
                        true,
                        12.0,
                        false,
                        p.green_ink,
                    ))
                    .child(kui::pro_swap_label(
                        ui,
                        rcard_st_eid(base, item.id),
                        badge_lbl,
                        11.5,
                        p.green_ink,
                        true,
                    )),
            )
            .child(undo_btn);
    }

    let c_eid = rcard_eid(base, item.id);
    let c_hov = kui::pro_snappy(ui, eid_key(c_eid, "hov"), is_card_subtree_hovered(ui, base, item.id));
    let c_prs = kui::pro_snappy(ui, eid_key(c_eid, "prs"), ui.control_pressed(c_eid));
    let c_sel = kui::pro_phase(ui, eid_key(c_eid, "sel"), is_hot, 0.20, 0.20);
    let rest_bdr = if is_hot { p.blue.opacity(0.65) } else { p.line };
    let hov_bdr = p.blue.opacity(0.55);
    let bg_c = kui::pro_mix_color(card_bg, kui::pro_mix_color(card_bg, p.ink, 0.02), max(c_hov, c_sel * 0.65));
    let bdr_c = kui::pro_mix_color(rest_bdr, hov_bdr, max(c_hov, c_sel));
    let c_dy: f32 = if rm { 0.0 } else { 0.5 * c_prs };
    let card_aria = buf128(str(item.at, " · ", item_title));

    var card_el = kui_ui::div(ui)
        .id_u64(c_eid)
        .role(kgpui::Role.Button)
        .aria_label(card_aria)
        .selected(is_hot)
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .h(CARD_H)
        .rounded(10.0)
        .bg(bg_c)
        .border_1()
        .border_color(bdr_c)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .relative()
                .top(c_dy)
                .w_full()
                .h_full()
                .px_pad(10.0)
                .py_pad(9.0)
                .flex_col()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(2.0)
                        .child(top_row)
                        .child(meta_row),
                )
                .child(foot_row),
        );
    if !p.dark {
        card_el = card_el.shadow(shadow_xs_token());
    }
    card_el
}

fn build_lane(
    ui: kui_ui::Ui&,
    base: u64,
    items: const RecapEvent[:],
    states: const RecapStateEntry[:],
    has_spot: bool,
    spot_id: const u8[:],
    kind: RecapKind,
    limit: i64,
    lane_min_h: f32,
    stack_lanes: bool,
    card_bg: kgpui::Hsla,
    lane_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let lane_svg: const u8[:] = match kind {
        Needs => ICON_NEEDS_SVG,
        Failed => ICON_FAILED_SVG,
        Done => ICON_DONE_SVG,
    };
    let lane_title: const u8[:] = match kind {
        Needs => kui::tr(ui, "Needs you", "待你确认"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Done => kui::tr(ui, "Done", "已完成"),
    };

    var total_in_lane: i64 = 0;
    var cards_col = kui_ui::div(ui)
        .w_full()
        .min_h(lane_min_h)
        .flex_col()
        .gap(4.0);

    var idx: i64 = 0;
    while idx < items.len {
        let item = items[idx];
        if item.kind == kind {
            if total_in_lane < limit {
                let st = card_state_in(states, item.id);
                let is_hot = has_spot && bytes_eq(spot_id, item.id);
                cards_col = cards_col.child(build_card(ui, base, item, st, is_hot, card_bg, zh, p, rm));
            }
            total_in_lane += 1;
        }
        idx += 1;
    }

    if total_in_lane == 0 {
        cards_col = kui_ui::div(ui)
            .w_full()
            .min_h(lane_min_h)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Nothing in this lane", "暂无事项"))
                    .text_size(12.0)
                    .text_color(p.faint),
            );
    }

    var lane = kui_ui::div(ui)
        .id_u64(lane_eid(base, kind))
        .p(4.0)
        .rounded(14.0)
        .bg(lane_bg)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(32.0)
                .px_pad(10.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::svg_el(ui, lane_svg, 14.0, 16.0, p.muted))
                        .child(
                            kui_ui::text_el(ui, lane_title)
                                .text_size(11.5)
                                .font_medium()
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .min_w(20.0)
                        .px_pad(5.0)
                        .rounded(6.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .flex_none()
                        .child(build_rolling_int(ui, lane_cnt_eid(base, kind), total_in_lane, 11.0, p.text)),
                ),
        )
        .child(cards_col);

    if stack_lanes {
        lane = lane.w_full();
    } else {
        lane = lane.flex_1().min_w_0();
    }
    lane
}

// --- Main Render Entry Points ---

fn render(ar: AgentRecap&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(ar.id_str());

    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1f } else { 0xffffff });
    let lane_bg = kui_ui::rgb(if p.dark { 0x161618 } else { 0xf4f4f5 });
    let title_str: const u8[:] = if ar.has_custom_title {
        ar.title_buf
    } else {
        kui::tr(ui, "While you were away", "在你离开期间")
    };
    let since_lbl: const u8[:] = if ar.since_buf.len > 0 { ar.since_buf } else { "6:40 PM" };
    let until_lbl: const u8[:] = if ar.until_buf.len > 0 { ar.until_buf } else { "8:10 AM" };
    let dur_lbl: const u8[:] = if ar.duration_buf.len > 0 { ar.duration_buf } else { "13h 30m" };

    // Responsive width measurement matching Rust `measured_w` + `stack_lanes < 640.0`.
    let measured = ui.bounds_of(base).size.width;
    var width_px: f32 = 804.0;
    if measured > 40.0 {
        if abs(ar.measured_w - measured) > 1.0 {
            ar.measured_w = measured;
            ui.request_animation_frame();
        }
        width_px = max(280.0, measured);
    } else {
        let est = if ui.viewport_w > 40.0 { min(860.0, ui.viewport_w) } else { 804.0 };
        ar.measured_w = est;
        width_px = max(280.0, est);
    }

    if ar.loading {
        return build_loading_view(ui, base, title_str, card_bg, width_px, ar.started_at, p, rm);
    }

    // Pre-render interaction pass (same-frame Approve/Merge/Review/Retry/Undo/Redo + two-way cross-highlight).
    if !ar.empty && ar.items.len > 0 {
        handle_interactions(ar, ui, base, zh);
    }

    let done_cnt, needs_cnt, failed_cnt = live_counts_from(ar.items, ar.states);
    let head_row = build_head_row(
        ui,
        base,
        title_str,
        since_lbl,
        dur_lbl,
        done_cnt,
        needs_cnt,
        failed_cnt,
        p,
    );

    if ar.empty || ar.items.len == 0 {
        return build_empty_view(ui, base, title_str, head_row, card_bg, p);
    }

    // Curve reveal sweep (0.0 -> 1.0 over `replay_ms`, snapping immediately to 1.0 in reduced motion).
    let elapsed_secs = max(0.0, (kui_ui::now_secs() - ar.started_at) as f32);
    let replay_secs: f32 = max(0.0, (ar.replay_ms as f32) / 1000.0);
    var reveal: f32 = 1.0;
    if !rm && replay_secs > 0.001 {
        let r = kui_ui::clamp01(elapsed_secs / replay_secs);
        if r < 1.0 {
            ui.request_animation_frame();
        }
        reveal = kui::pro_ease(r);
    }

    // Spotlight cursor & tooltip reference springs.
    var has_tip_ref = false;
    var tip_ref_idx: i64 = -1;
    if ar.has_spotlight {
        tip_ref_idx = find_event_idx(ar.items, ar.spotlight_id);
        has_tip_ref = tip_ref_idx >= 0;
    } else if ar.has_last_spotlight {
        tip_ref_idx = find_event_idx(ar.items, ar.last_spotlight_id);
        has_tip_ref = tip_ref_idx >= 0;
    }
    let target_u: f32 = if has_tip_ref { ar.items[tip_ref_idx].position } else { 0.5 };
    let smooth_u = kui::pro_spring_f32(ui, spot_u_eid(base), target_u, 0.22);
    let spot_alpha = kui::pro_spring_f32(
        ui,
        spot_alpha_eid(base),
        if ar.has_spotlight { 1.0 } else { 0.0 },
        0.18,
    );

    // Chart width derived from measured chart container or container interior (`width_px - 34`).
    let c_eid = chart_box_eid(base);
    let measured_cw = ui.bounds_of(c_eid).size.width;
    let chart_w = if measured_cw > 40.0 {
        measured_cw
    } else {
        max(200.0, width_px - 34.0)
    };

    let chart_canvas = build_chart_canvas(ui, ar.items, chart_w, reveal, smooth_u, spot_alpha, p);
    let dots_layer = build_peak_dots_layer(
        ui,
        base,
        ar.items,
        ar.states,
        ar.has_spotlight,
        ar.spotlight_id,
        has_tip_ref,
        tip_ref_idx,
        chart_w,
        reveal,
        smooth_u,
        card_bg,
        zh,
        p,
    );

    let chart_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(c_eid)
                .relative()
                .w_full()
                .h(CHART_H)
                .child(chart_canvas)
                .child(dots_layer),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, since_lbl)
                        .text_size(10.5)
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, until_lbl)
                        .text_size(10.5)
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                ),
        );

    // 3-Group Board (`Needs you`, `Failed`, `Done`).
    let stack_lanes = width_px < 640.0;
    let lane_limit = max(1, ar.limit);
    let lane_min_h: f32 = if stack_lanes {
        CARD_H
    } else {
        lane_limit * CARD_H + (lane_limit - 1) * 4.0
    };

    var board = kui_ui::div(ui).w_full().mt(4.0).gap(10.0);
    if stack_lanes {
        board = board.flex_col();
    } else {
        board = board.flex_row().items_start();
    }
    board = board
        .child(build_lane(ui, base, ar.items, ar.states, ar.has_spotlight, ar.spotlight_id, RecapKind.Needs, lane_limit, lane_min_h, stack_lanes, card_bg, lane_bg, zh, p, rm))
        .child(build_lane(ui, base, ar.items, ar.states, ar.has_spotlight, ar.spotlight_id, RecapKind.Failed, lane_limit, lane_min_h, stack_lanes, card_bg, lane_bg, zh, p, rm))
        .child(build_lane(ui, base, ar.items, ar.states, ar.has_spotlight, ar.spotlight_id, RecapKind.Done, lane_limit, lane_min_h, stack_lanes, card_bg, lane_bg, zh, p, rm));

    var root_card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title_str)
        .relative()
        .w_full()
        .max_w(860.0)
        .min_w_0()
        .pt(16.0)
        .px_pad(16.0)
        .pb(12.0)
        .rounded(14.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .gap(10.0)
        .child(head_row)
        .child(chart_section)
        .child(board);

    if ar.announcement.len > 0 {
        root_card = root_card.child(
            kui_ui::div(ui)
                .id_u64(announce_eid(base))
                .role(kgpui::Role.Status)
                .aria_label(ar.announcement)
                .size(0.0)
                .overflow_hidden(),
        );
    }

    if ar.has_toast {
        let t_eid = toast_eid(base);
        let toast_el = kui::pro_timed_toast(ui, t_eid, ar.toast_timer, ar.toast_msg);
        let now_s = kui_ui::now_secs();
        let eff_age = ((if ui.is_hovered(t_eid) && ar.toast_timer.hover_start >= 0.0 {
            ar.toast_timer.hover_start
        } else {
            now_s
        }) - ar.toast_timer.started - ar.toast_timer.paused) as f32;
        if eff_age >= 2.60 && !ui.is_hovered(t_eid) {
            ar.has_toast = false;
        }
        root_card = root_card.child(toast_el);
    }

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(root_card)
}

fn render(ui: kui_ui::Ui&, ar: AgentRecap&) -> kui_ui::El {
    ar.render(ui)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `begin_demo`) ---

var previews: AgentRecap[16] = [AgentRecap {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-recap"); }
    buf48(str("agent-recap-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let ar .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        ar = new(sid);
    }
    ar.render(ui)
}
