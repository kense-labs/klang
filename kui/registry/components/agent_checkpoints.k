// AgentCheckpoints — Git-like checkpoint rail for an autonomous agent run with non-destructive branch rewind.
// 1:1 source-level, visual, layout, motion, and keyboard/interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_checkpoints.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_checkpoints;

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

// --- Layout & Capacity Constants (1:1 with agent_checkpoints.rs) ---

const ROW_H: f32 = 30.0;
const RAIL_X0: f32 = 22.0;
const LANE_STEP: f32 = 14.0;
const BASE_GUTTER: f32 = 38.0;
const MAX_VISIBLE_ROWS: i64 = 14;
const MAX_CHECKPOINTS: i64 = 96;
const MAX_EVENTS: i64 = 16;

// --- SVG Artwork Constants (1:1 with agent_checkpoints.rs) ---

let HEADER_BRANCH_SVG: const u8[:] = "<path d=\"M5 2.5v11\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" opacity=\"0.45\" fill=\"none\"/><path d=\"M5 8c0 2 1.6 2.6 3.2 2.6H9\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" opacity=\"0.45\" fill=\"none\"/><circle cx=\"5\" cy=\"5\" r=\"2.25\" fill=\"currentColor\"/><circle cx=\"11.25\" cy=\"10.6\" r=\"2.25\" fill=\"currentColor\"/>";
let REWIND_ICON_SVG: const u8[:] = "<path d=\"M2.6 3.6A4 4 0 1 1 2 6.4\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" fill=\"none\"/><path d=\"M2.2 1.6v2.4h2.4\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let FOLDER_META_SVG: const u8[:] = "<path d=\"M1.4 3.1c0-.72.58-1.3 1.3-1.3h1.72c.38 0 .73.19.94.5l.6.9h3.34c.72 0 1.3.58 1.3 1.3V6H1.4Z\" fill=\"currentColor\"/><path d=\"M1 6.95C.86 6.3 1.36 5.7 2.02 5.7h7.96c.66 0 1.16.6 1.02 1.25l-.5 2.4a1.3 1.3 0 0 1-1.27 1.05H2.77A1.3 1.3 0 0 1 1.5 9.35Z\" fill=\"currentColor\" opacity=\"0.45\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_checkpoints:slot0",  "demo:agent_checkpoints:slot1",
    "demo:agent_checkpoints:slot2",  "demo:agent_checkpoints:slot3",
    "demo:agent_checkpoints:slot4",  "demo:agent_checkpoints:slot5",
    "demo:agent_checkpoints:slot6",  "demo:agent_checkpoints:slot7",
    "demo:agent_checkpoints:slot8",  "demo:agent_checkpoints:slot9",
    "demo:agent_checkpoints:slot10", "demo:agent_checkpoints:slot11",
    "demo:agent_checkpoints:slot12", "demo:agent_checkpoints:slot13",
    "demo:agent_checkpoints:slot14", "demo:agent_checkpoints:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_checkpoints.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "card") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "loading") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "empty") }
fn cp_cnt_eid(base: u64) -> u64 { eid_key(base, "cp-cnt") }
fn total_cost_eid(base: u64) -> u64 { eid_key(base, "total-cost") }
fn lane_gutter_eid(base: u64) -> u64 { eid_key(base, "lane-gutter") }
fn list_h_eid(base: u64) -> u64 { eid_key(base, "list-h") }
fn list_eid(base: u64) -> u64 { eid_key(base, "list") }
fn rail_canvas_eid(base: u64) -> u64 { eid_key(base, "rail-canvas") }
fn row_eid(base: u64, cp_id: const u8[:]) -> u64 { eid_key(base, str("row-", cp_id)) }
fn shim_eid(base: u64, cp_id: const u8[:]) -> u64 { eid_key(base, str("shim-", cp_id)) }
fn files_num_eid(base: u64, cp_id: const u8[:]) -> u64 { eid_key(base, str("files-n-", cp_id)) }
fn files_btn_eid(base: u64, cp_id: const u8[:]) -> u64 { eid_key(base, str("files-btn-", cp_id)) }
fn time_eid(base: u64, cp_id: const u8[:]) -> u64 { eid_key(base, str("time-s-", cp_id)) }
fn rw_btn_eid(base: u64, cp_id: const u8[:]) -> u64 { eid_key(base, str("rw-btn-", cp_id)) }
fn close_insp_eid(base: u64) -> u64 { eid_key(base, "close-cp-insp") }
fn insp_fold_phase_eid(base: u64) -> u64 { eid_key(base, "cp-inspector-fold-phase") }
fn insp_fold_box_eid(base: u64) -> u64 { eid_key(base, "cp-inspector-fold") }
fn insp_cost_eid(base: u64) -> u64 { eid_key(base, "insp-cost") }

// --- UTF-8 Safe Bounded Buffer & String Helpers ---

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

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

// --- Public Types & Formatting Helpers (1:1 Rust Parity) ---

// Execution status of a single `Checkpoint`.
enum CheckpointStatus {
    Done,
    Running,
    Failed,
    Stopped,
}

// One saved state snapshot in `AgentCheckpoints`.
struct Checkpoint {
    id: u8[..48] = [],
    title: u8[..96] = [],
    has_title_zh: bool = false,
    title_zh: u8[..96] = [],
    has_icon: bool = false,
    icon: u8[..32] = [],
    has_parent: bool = false,
    parent: u8[..48] = [],
    has_summary: bool = false,
    summary: u8[..128] = [],
    status: CheckpointStatus = CheckpointStatus.Done,
    has_at_ms: bool = false,
    at_ms: i64 = 0,
    has_duration: bool = false,
    duration_ms: i64 = 0,
    has_files: bool = false,
    files: i64 = 0,
    has_cost: bool = false,
    cost: f64 = 0.0,
}

fn checkpoint_new(id: const u8[:], title: const u8[:]) -> Checkpoint {
    Checkpoint {
        id: buf48(id),
        title: buf96(title),
        has_title_zh: false,
        title_zh: [],
        has_icon: false,
        icon: [],
        has_parent: false,
        parent: [],
        has_summary: false,
        summary: [],
        status: CheckpointStatus.Done,
        has_at_ms: false,
        at_ms: 0,
        has_duration: false,
        duration_ms: 0,
        has_files: false,
        files: 0,
        has_cost: false,
        cost: 0.0,
    }
}

fn checkpoint(id: const u8[:], title: const u8[:]) -> Checkpoint {
    checkpoint_new(id, title)
}

fn new(id: const u8[:], title: const u8[:]) -> Checkpoint {
    checkpoint_new(id, title)
}

fn with_title_zh(cp: Checkpoint, title_zh: const u8[:]) -> Checkpoint {
    var out = cp;
    out.has_title_zh = title_zh.len > 0;
    out.title_zh = buf96(title_zh);
    out
}

fn with_icon(cp: Checkpoint, icon: const u8[:]) -> Checkpoint {
    var out = cp;
    out.has_icon = icon.len > 0;
    out.icon = buf32(icon);
    out
}

fn with_parent(cp: Checkpoint, parent: const u8[:]) -> Checkpoint {
    var out = cp;
    out.has_parent = parent.len > 0;
    out.parent = buf48(parent);
    out
}

fn with_status(cp: Checkpoint, status: CheckpointStatus) -> Checkpoint {
    var out = cp;
    out.status = status;
    out
}

fn with_at_ms(cp: Checkpoint, at_ms: i64) -> Checkpoint {
    var out = cp;
    out.has_at_ms = true;
    out.at_ms = max(0, at_ms);
    out
}

fn with_time(cp: Checkpoint, at_ms: i64) -> Checkpoint {
    cp.with_at_ms(at_ms)
}

fn with_duration(cp: Checkpoint, duration_ms: i64) -> Checkpoint {
    var out = cp;
    let clamped = max(0, duration_ms);
    out.has_duration = true;
    out.duration_ms = clamped;
    if !out.has_at_ms {
        out.has_at_ms = true;
        out.at_ms = clamped;
    }
    out
}

fn with_files(cp: Checkpoint, files: i64) -> Checkpoint {
    var out = cp;
    out.has_files = true;
    out.files = max(0, files);
    out
}

fn with_cost(cp: Checkpoint, cost: f64) -> Checkpoint {
    var out = cp;
    out.has_cost = true;
    out.cost = if is_finite(cost as f32) { cost } else { 0.0 };
    out
}

fn with_summary(cp: Checkpoint, summary: const u8[:]) -> Checkpoint {
    var out = cp;
    out.has_summary = summary.len > 0;
    out.summary = buf128(summary);
    out
}

fn display_title(cp: const Checkpoint&, ui: const kui_ui::Ui&) -> const u8[:] {
    if cp.has_title_zh {
        return kui::tr(ui, cp.title, cp.title_zh);
    }
    cp.title
}

fn parent_id(cp: const Checkpoint&) -> const u8[:], bool {
    if cp.has_parent {
        return cp.parent, true;
    }
    return "", false;
}

// Typed events emitted by `AgentCheckpoints`.
enum AgentCheckpointsEvent {
    Rewind {
        parent_id: u8[..48],
        has_new_head: bool,
        new_head_id: u8[..48],
        attempt: i64,
    },
}

// Computed graph node for a single checkpoint row.
struct ComputedCheckpointNode {
    lane: i64 = 0,
    parent_idx: i64 = -1,
    attempt_badge: i64 = 0, // 0 = None, >= 2 = Some(attempt)
    is_live: bool = false,
    is_head: bool = false,
}

// Computed checkpoint rail graph with lane assignments and live ancestor mask.
struct ComputedCheckpointGraph {
    nodes: ComputedCheckpointNode[..96] = [],
    num_lanes: i64 = 1,
    head_idx: i64 = -1,
}

fn find_checkpoint_idx(cps: const Checkpoint[:], limit: i64, target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var idx = limit - 1;
    while idx >= 0 {
        if bytes_eq(cps[idx].id, target_id) {
            return idx;
        }
        idx -= 1;
    }
    -1
}

// Compute parallel branch lanes, attempt badges, and live ancestor chain from `head`.
// Matches `agent_checkpoints.rs::compute_checkpoint_graph` with dynamic vectors (no fixed [16] cap).
fn compute_checkpoint_graph(
    cps: const Checkpoint[:],
    head_id: const u8[:] = "",
) -> ComputedCheckpointGraph {
    var out = ComputedCheckpointGraph {
        nodes: [],
        num_lanes: 1,
        head_idx: -1,
    };
    let n = min(cps.len, MAX_CHECKPOINTS);
    if n <= 0 {
        return out;
    }

    let found_head = if head_id.len > 0 { find_checkpoint_idx(cps, n, head_id) } else { -1 };
    let resolved_head = if found_head >= 0 { found_head } else { n - 1 };

    // Dynamic arrays so graph calculation never panics on >16 checkpoints.
    var live: bool[>..] = [];
    var child_counts: i64[>..] = [];
    var lanes: i64[>..] = [];
    var parent_indices: i64[>..] = [];
    var attempt_badges: i64[>..] = [];
    var init_i: i64 = 0;
    while init_i < n {
        live.push(false);
        child_counts.push(0);
        lanes.push(0);
        parent_indices.push(-1);
        attempt_badges.push(0);
        init_i += 1;
    }

    // Mark live ancestor chain starting at `resolved_head`.
    var cursor: i64 = resolved_head;
    var hops: i64 = 0;
    while cursor >= 0 && cursor < n && hops <= n {
        if live[cursor] { break; }
        live[cursor] = true;
        hops += 1;
        if cps[cursor].has_parent {
            let p_idx = find_checkpoint_idx(cps, n, cps[cursor].parent);
            if p_idx >= 0 && p_idx < cursor {
                cursor = p_idx;
            } else {
                cursor = -1;
            }
        } else {
            cursor = -1;
        }
    }

    // Assign lanes and attempt badges in chronological order.
    var next_lane: i64 = 0;
    var idx: i64 = 0;
    while idx < n {
        var p_idx: i64 = -1;
        if cps[idx].has_parent {
            let found_p = find_checkpoint_idx(cps, n, cps[idx].parent);
            if found_p >= 0 && found_p < idx {
                p_idx = found_p;
            }
        }
        parent_indices[idx] = p_idx;
        if p_idx < 0 {
            let lane = next_lane;
            next_lane += 1;
            lanes[idx] = lane;
            attempt_badges[idx] = if idx > 0 { lane + 1 } else { 0 };
        } else {
            child_counts[p_idx] += 1;
            let count = child_counts[p_idx];
            if count == 1 {
                lanes[idx] = lanes[p_idx];
                attempt_badges[idx] = 0;
            } else {
                let lane = next_lane;
                next_lane += 1;
                lanes[idx] = lane;
                attempt_badges[idx] = count;
            }
        }
        idx += 1;
    }

    var j: i64 = 0;
    while j < n {
        out.nodes.push(ComputedCheckpointNode {
            lane: lanes[j],
            parent_idx: parent_indices[j],
            attempt_badge: attempt_badges[j],
            is_live: live[j],
            is_head: j == resolved_head,
        });
        j += 1;
    }
    out.num_lanes = max(1, next_lane);
    out.head_idx = resolved_head;
    out
}

// Format elapsed milliseconds into compact `m:ss` or `h:mm:ss` checkpoint notation.
fn format_checkpoint_ms(ms: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let safe_ms = if ms > 0 { ms } else { 0 };
    let total_secs = safe_ms / 1000;
    let hours = total_secs / 3600;
    let mins = (total_secs % 3600) / 60;
    let secs = total_secs % 60;
    if hours > 0 {
        out.append(str(hours, ":"));
        if mins < 10 { out.push('0'); }
        out.append(str(mins, ":"));
        if secs < 10 { out.push('0'); }
        out.append(str(secs));
    } else {
        out.append(str(mins, ":"));
        if secs < 10 { out.push('0'); }
        out.append(str(secs));
    }
    out
}

fn format_usd(amount: f64, prefix: const u8[:] = "$") -> u8[..32] {
    var out: u8[..32] = [];
    let safe = if is_finite(amount as f32) { amount } else { 0.0 };
    let neg = safe < 0.0;
    let mag = if neg { -safe } else { safe };
    let cents: i64 = floor(mag * 100.0 + 0.5) as i64;
    let dollars = cents / 100;
    let rem = cents % 100;
    if neg { out.push('-'); }
    out.append(prefix);
    out.append(str(dollars, "."));
    if rem < 10 { out.push('0'); }
    out.append(str(rem));
    out
}

// Default 4-checkpoint `"Ship the pricing page"` run (1:1 with agent_checkpoints.rs).
fn default_checkpoints() -> Checkpoint[..96] {
    var out: Checkpoint[..96] = [];
    out.push(
        checkpoint_new("c1", "Read the brief")
            .with_title_zh("阅读需求简报")
            .with_icon("slack")
            .with_at_ms(9000)
            .with_cost(0.03),
    );
    out.push(
        checkpoint_new("c2", "Scaffolded the pricing page")
            .with_title_zh("搭建定价页骨架")
            .with_parent("c1")
            .with_icon("github")
            .with_files(4)
            .with_at_ms(30000)
            .with_cost(0.06),
    );
    out.push(
        checkpoint_new("c3", "Wrote the plan copy")
            .with_title_zh("撰写套餐方案文案")
            .with_parent("c2")
            .with_icon("notion")
            .with_files(1)
            .with_at_ms(47000)
            .with_cost(0.04),
    );
    out.push(
        checkpoint_new("c4", "Built the pricing table")
            .with_title_zh("构建定价对比表格")
            .with_parent("c3")
            .with_icon("figma")
            .with_files(3)
            .with_at_ms(81000)
            .with_cost(0.11)
            .with_status(CheckpointStatus.Running),
    );
    out
}

fn demo_streaming_fourth_checkpoint() -> Checkpoint {
    checkpoint_new("c4", "Built the pricing table")
        .with_title_zh("构建定价对比表格")
        .with_parent("c3")
        .with_icon("figma")
        .with_files(3)
        .with_at_ms(81000)
        .with_cost(0.11)
        .with_status(CheckpointStatus.Running)
}

fn rewind_branch_template(seq: i64, parent_id_str: const u8[:], next_at_ms: i64) -> Checkpoint {
    let slot = (max(0, seq - 1)) % 4;
    let rw_id = str("c-rw-", seq);
    if slot == 0 {
        return checkpoint_new(rw_id, "Switched to Stripe Elements")
            .with_title_zh("切换至 Stripe Elements 组件")
            .with_parent(parent_id_str)
            .with_icon("stripe")
            .with_files(3)
            .with_at_ms(next_at_ms)
            .with_cost(0.08)
            .with_status(CheckpointStatus.Running);
    }
    if slot == 1 {
        return checkpoint_new(rw_id, "Rebuilt plan toggle & annual math")
            .with_title_zh("重构年付切换与折扣计费")
            .with_parent(parent_id_str)
            .with_icon("github")
            .with_files(2)
            .with_at_ms(next_at_ms)
            .with_cost(0.06)
            .with_status(CheckpointStatus.Running);
    }
    if slot == 2 {
        return checkpoint_new(rw_id, "Aligned enterprise FAQ copy")
            .with_title_zh("对齐企业版常见问题文案")
            .with_parent(parent_id_str)
            .with_icon("notion")
            .with_files(2)
            .with_at_ms(next_at_ms)
            .with_cost(0.05)
            .with_status(CheckpointStatus.Running);
    }
    checkpoint_new(rw_id, "Verified responsive tier cards")
        .with_title_zh("校验响应式套餐卡片布局")
        .with_parent(parent_id_str)
        .with_icon("figma")
        .with_files(4)
        .with_at_ms(next_at_ms)
        .with_cost(0.07)
        .with_status(CheckpointStatus.Running)
}

// --- Main AgentCheckpoints State Struct ---

struct AgentCheckpoints {
    id_buf: u8[..64] = [],
    has_custom_title: bool = false,
    title_buf: u8[..96] = [],
    has_custom_task: bool = false,
    task_buf: u8[..128] = [],
    items: Checkpoint[..96] = [],
    has_head: bool = false,
    head_buf: u8[..48] = [],
    auto_branch_on_rewind: bool = true,
    demo_stream_pending: bool = false,
    mounted_at: f64 = 0.0,
    hovered_idx: i64 = -1,
    focused_idx: i64 = -1,
    has_expanded: bool = false,
    expanded_id: u8[..48] = [],
    has_last_inspected: bool = false,
    last_inspected_id: u8[..48] = [],
    rewind_seq: i64 = 0,
    has_last_added: bool = false,
    last_added_id: u8[..48] = [],
    last_added_at: f64 = -10.0,
    loading: bool = false,
    empty: bool = false,
    event_log: AgentCheckpointsEvent[..16] = [],
}

fn id_str(ac: const AgentCheckpoints&) -> const u8[:] {
    if ac.id_buf.len > 0 { return ac.id_buf; }
    "agent-checkpoints"
}

fn push_event(ac: AgentCheckpoints&, ev: AgentCheckpointsEvent) {
    if ac.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < ac.event_log.len {
            ac.event_log[idx] = ac.event_log[idx + 1];
            idx += 1;
        }
        ac.event_log.resize(MAX_EVENTS - 1);
    }
    ac.event_log.push(ev);
}

// --- Public Constructor, Builders, Getters & Domain Methods (1:1 Rust Parity) ---

// Create an `AgentCheckpoints` card preloaded with the `"Ship the pricing page"` run.
fn new(id: const u8[:] = "agent-checkpoints") -> AgentCheckpoints {
    let clean_id = if id.len > 0 { id } else { "agent-checkpoints" };
    AgentCheckpoints {
        id_buf: buf64(clean_id),
        has_custom_title: false,
        title_buf: [],
        has_custom_task: false,
        task_buf: [],
        items: default_checkpoints(),
        has_head: true,
        head_buf: buf48("c4"),
        auto_branch_on_rewind: true,
        demo_stream_pending: false,
        mounted_at: kui_ui::now_secs(),
        hovered_idx: -1,
        focused_idx: -1,
        has_expanded: false,
        expanded_id: [],
        has_last_inspected: false,
        last_inspected_id: [],
        rewind_seq: 0,
        has_last_added: false,
        last_added_id: [],
        last_added_at: -10.0,
        loading: false,
        empty: false,
        event_log: [],
    }
}

fn with_title(ac: AgentCheckpoints, title: const u8[:]) -> AgentCheckpoints {
    var out = ac;
    out.has_custom_title = true;
    out.title_buf = buf96(title);
    out
}

fn with_task(ac: AgentCheckpoints, task: const u8[:]) -> AgentCheckpoints {
    var out = ac;
    out.has_custom_task = true;
    out.task_buf = buf128(task);
    out
}

fn with_checkpoints(ac: AgentCheckpoints, cps: const Checkpoint[:]) -> AgentCheckpoints {
    var out = ac;
    out.items.resize(0);
    let n = min(cps.len, MAX_CHECKPOINTS);
    var idx: i64 = 0;
    while idx < n {
        out.items.push(cps[idx]);
        idx += 1;
    }
    if out.items.len > 0 {
        out.has_head = true;
        out.head_buf = out.items[out.items.len - 1].id;
    } else {
        out.has_head = false;
        out.head_buf.resize(0);
    }
    out.demo_stream_pending = false;
    out
}

fn with_head(ac: AgentCheckpoints, head_id: const u8[:]) -> AgentCheckpoints {
    var out = ac;
    out.has_head = head_id.len > 0;
    out.head_buf = buf48(head_id);
    out.demo_stream_pending = false;
    out
}

fn with_auto_branch_on_rewind(ac: AgentCheckpoints, enabled: bool) -> AgentCheckpoints {
    var out = ac;
    out.auto_branch_on_rewind = enabled;
    out
}

fn with_loading(ac: AgentCheckpoints, loading: bool) -> AgentCheckpoints {
    var out = ac;
    out.loading = loading;
    out
}

fn with_empty(ac: AgentCheckpoints, empty: bool) -> AgentCheckpoints {
    var out = ac;
    out.empty = empty;
    out
}

fn checkpoints(ac: const AgentCheckpoints&) -> const Checkpoint[:] {
    ac.items
}

fn head(ac: const AgentCheckpoints&) -> const u8[:], bool {
    if ac.has_head {
        return ac.head_buf, true;
    }
    if ac.items.len > 0 {
        return ac.items[ac.items.len - 1].id, true;
    }
    return "", false;
}

fn head_str(ac: const AgentCheckpoints&) -> const u8[:] {
    let h_str, ok = ac.head();
    if ok { return h_str; }
    ""
}

fn events(ac: const AgentCheckpoints&) -> const AgentCheckpointsEvent[:] {
    ac.event_log
}

fn clear_events(ac: AgentCheckpoints&) {
    ac.event_log.resize(0);
}

// Rewind to `checkpoint_id` without deleting history: marks any `Running` head as `Stopped`,
// fades the abandoned branch, and (when `auto_branch_on_rewind` is enabled) appends a new
// checkpoint with `parent = checkpoint_id` and moves `head` to it.
fn rewind_to(ac: AgentCheckpoints&, checkpoint_id: const u8[:]) -> u8[..48], bool {
    let target_idx = find_checkpoint_idx(ac.items, ac.items.len, checkpoint_id);
    if target_idx < 0 {
        var none_id: u8[..48] = [];
        return none_id, false;
    }
    ac.demo_stream_pending = false;

    // Mark any currently running checkpoint (especially the active head) as Stopped.
    var idx: i64 = 0;
    while idx < ac.items.len {
        if ac.items[idx].status == CheckpointStatus.Running {
            ac.items[idx].status = CheckpointStatus.Stopped;
        }
        idx += 1;
    }

    let chosen_parent = ac.items[target_idx].id;
    var sibling_count: i64 = 0;
    var s_idx: i64 = 0;
    while s_idx < ac.items.len {
        if ac.items[s_idx].has_parent && bytes_eq(ac.items[s_idx].parent, chosen_parent) {
            sibling_count += 1;
        }
        s_idx += 1;
    }
    let attempt = sibling_count + 1;

    if ac.auto_branch_on_rewind && ac.items.len < MAX_CHECKPOINTS {
        ac.rewind_seq += 1;
        var has_any_at = false;
        var max_at: i64 = 0;
        var m_idx: i64 = 0;
        while m_idx < ac.items.len {
            if ac.items[m_idx].has_at_ms {
                if !has_any_at || ac.items[m_idx].at_ms > max_at {
                    max_at = ac.items[m_idx].at_ms;
                    has_any_at = true;
                }
            }
            m_idx += 1;
        }
        let base_at = if has_any_at { max_at } else { 45000 };
        let next_cp = rewind_branch_template(ac.rewind_seq, chosen_parent, base_at + 19000);
        let new_id = next_cp.id;
        ac.items.push(next_cp);
        ac.has_head = true;
        ac.head_buf = new_id;
        ac.has_last_added = true;
        ac.last_added_id = new_id;
        ac.last_added_at = kui_ui::now_secs();
        push_event(ac, AgentCheckpointsEvent.Rewind {
            parent_id: chosen_parent,
            has_new_head: true,
            new_head_id: new_id,
            attempt: attempt,
        });
        return new_id, true;
    }

    ac.has_head = true;
    ac.head_buf = chosen_parent;
    var empty_head: u8[..48] = [];
    push_event(ac, AgentCheckpointsEvent.Rewind {
        parent_id: chosen_parent,
        has_new_head: false,
        new_head_id: empty_head,
        attempt: attempt,
    });
    return empty_head, false;
}

// --- Progressive Edge Sampling & Canvas Vector Helpers (1:1 with agent_checkpoints.rs) ---

struct EdgeSamples {
    pts: kgpui::Point[..40] = [],
}

fn sample_edge_points(x0: f32, y0: f32, x1: f32, y1: f32, progress_in: f32) -> EdgeSamples {
    var out = EdgeSamples { pts: [] };
    let progress = kui_ui::clamp01(progress_in);
    if progress <= 0.002 {
        return out;
    }
    let total_steps: i64 = 36;
    let raw_steps: i64 = ceil(36.0 * progress) as i64;
    let active_steps: i64 = max(1, min(total_steps, raw_steps));
    if abs(x1 - x0) < 0.5 {
        var step: i64 = 0;
        while step <= active_steps {
            let t = ((step as f32) / active_steps) * progress;
            out.pts.push(kui_ui::point(x0, y0 + (y1 - y0) * t));
            step += 1;
        }
    } else {
        let bend_h = kui_ui::clampf(y1 - y0, 12.0, 24.0);
        let y_turn = y0 + bend_h;
        let straight_h = max(0.0, y1 - y_turn);
        let dx = x1 - x0;
        let curve_len = max(1.0, sqrt(bend_h * bend_h + dx * dx));
        let total_len = curve_len + straight_h;
        let curve_frac = kui_ui::clampf(curve_len / total_len, 0.15, 1.0);
        var step: i64 = 0;
        while step <= active_steps {
            let s = ((step as f32) / active_steps) * progress;
            if s <= curve_frac {
                let u = kui_ui::clamp01(s / curve_frac);
                let inv = 1.0 - u;
                // Smooth S-bend out of parent checkpoint into parallel attempt lane
                let cx1 = x0;
                let cy1 = y0 + bend_h * 0.55;
                let cx2 = x1;
                let cy2 = y_turn - bend_h * 0.55;
                let bx = inv * inv * inv * x0
                    + 3.0 * inv * inv * u * cx1
                    + 3.0 * inv * u * u * cx2
                    + u * u * u * x1;
                let by = inv * inv * inv * y0
                    + 3.0 * inv * inv * u * cy1
                    + 3.0 * inv * u * u * cy2
                    + u * u * u * y_turn;
                out.pts.push(kui_ui::point(bx, by));
            } else {
                let denom = max(0.0001, 1.0 - curve_frac);
                let v = kui_ui::clamp01((s - curve_frac) / denom);
                out.pts.push(kui_ui::point(x1, y_turn + straight_h * v));
            }
            step += 1;
        }
    }
    out
}

fn paint_circle_disc(
    dl: kui_ui::DrawList&,
    cx: f32,
    cy: f32,
    radius: f32,
    fill_color: kgpui::Hsla,
    stroke_color: kgpui::Hsla,
    stroke_w: f32,
) {
    if radius <= 0.4 { return; }
    var pb = kui_ui::PathBuilder { .. };
    if !fill_color.is_transparent() {
        pb.add_circle(cx, cy, radius, 24);
        pb.fill_into(dl, fill_color);
    }
    if stroke_w > 0.1 && !stroke_color.is_transparent() {
        pb.reset();
        pb.add_circle(cx, cy, radius, 24);
        pb.stroke_into(dl, stroke_w, stroke_color, true);
    }
}

// --- Shared Elevation & Tactile Button Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn shadow_xs_token() -> kgpui::BoxShadow {
    kui_ui::box_shadow(kgpui::black().opacity(0.05), kui_ui::point(0.0, 1.0), 2.0, 0.0)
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
    is_sel: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), is_sel, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    let inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .child(content);

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(is_sel)
        .tab_index(0)
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe: slices + while loops, no local `e`) ---

fn build_loading_card(
    ui: kui_ui::Ui&,
    base: u64,
    header: kui_ui::El,
    mounted_at: f64,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    rm: bool,
) -> kui_ui::El {
    var phase: f32 = 0.5;
    if !rm {
        ui.request_animation_frame();
        let elapsed = max(0.0, (kui_ui::now_secs() - mounted_at) as f32);
        let raw_p = elapsed * 0.9;
        phase = raw_p - floor(raw_p);
    }

    var skel = kui_ui::div(ui)
        .id_u64(loading_eid(base))
        .w_full()
        .pb(12.0)
        .pt(4.0)
        .flex_col()
        .gap(6.0);

    var r_idx: i64 = 0;
    while r_idx < 3 {
        let rf = r_idx as f32;
        let row_phase = phase + rf * 0.12;
        let skel_row = kui_ui::div(ui)
            .w_full()
            .h(ROW_H)
            .pl(BASE_GUTTER)
            .pr(16.0)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 18.0, 18.0, 5.0, row_phase).flex_none())
            .child(kui::pro_skeleton_bar_shimmer(ui, 150.0 + rf * 24.0, 12.0, 4.0, row_phase).flex_shrink(1.0))
            .child(kui_ui::div(ui).flex_1())
            .child(kui::pro_skeleton_bar_shimmer(ui, 42.0, 11.0, 4.0, row_phase).flex_none());
        skel = skel.child(skel_row);
        r_idx += 1;
    }

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(480.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(skel);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading agent checkpoints", "正在加载智能体检查点"))
        .busy(true)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_empty_card(
    ui: kui_ui::Ui&,
    base: u64,
    header: kui_ui::El,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let empty_body = kui_ui::div(ui)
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
                .flex_none()
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.GitBranch, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No checkpoints yet", "暂无检查点"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
                .text_center(),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "State snapshots appear here as the agent completes each step.",
                    "智能体完成每一步后，状态快照会依次记录于此。",
                ),
            )
            .w_full()
            .max_w(320.0)
            .text_size(13.0)
            .line_height(19.0)
            .text_color(p.muted)
            .text_center(),
        );

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(480.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow_sm()
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(empty_body);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_rail_canvas(
    ui: kui_ui::Ui&,
    cps: const Checkpoint[:],
    nodes: const ComputedCheckpointNode[:],
    rail_w: f32,
    rail_h: f32,
    has_new_anim: bool,
    last_added_id: const u8[:],
    new_anim_age: f32,
    rail_live: kgpui::Hsla,
    rail_dim: kgpui::Hsla,
    head_dot: kgpui::Hsla,
    card_bg: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let n = min(cps.len, nodes.len);

    // Pass 0: non-live (abandoned/faded) edges, Pass 1: live blue edges on top.
    var pass: i64 = 0;
    while pass < 2 {
        let want_live = pass == 1;
        var idx: i64 = 0;
        while idx < n {
            let nd = nodes[idx];
            if nd.is_live == want_live && nd.parent_idx >= 0 && nd.parent_idx < n {
                let p_idx = nd.parent_idx;
                let p_lane = nodes[p_idx].lane;
                let x0 = RAIL_X0 + p_lane * LANE_STEP;
                let y0 = p_idx * ROW_H + ROW_H * 0.5;
                let x1 = RAIL_X0 + nd.lane * LANE_STEP;
                let y1 = idx * ROW_H + ROW_H * 0.5;

                let is_newly_added = has_new_anim && bytes_eq(last_added_id, cps[idx].id);
                let draw_prog: f32 = if is_newly_added {
                    let dur: f32 = if p_lane != nd.lane { 0.36 } else { 0.22 };
                    kui::pro_ease(kui_ui::clamp01(new_anim_age / dur))
                } else {
                    1.0
                };

                let sampled = sample_edge_points(x0, y0, x1, y1, draw_prog);
                if sampled.pts.len >= 2 {
                    pb.reset();
                    var k: i64 = 0;
                    while k < sampled.pts.len {
                        if k == 0 {
                            pb.move_to(sampled.pts[k]);
                        } else {
                            pb.line_to(sampled.pts[k]);
                        }
                        k += 1;
                    }
                    pb.stroke_into(dl, 1.55, if want_live { rail_live } else { rail_dim }, true);
                }
            }
            idx += 1;
        }
        pass += 1;
    }

    // Dots on every checkpoint node (with pop-in & one-shot arrival glint on newly added head).
    var d_idx: i64 = 0;
    while d_idx < n {
        let nd = nodes[d_idx];
        let cx_pt = RAIL_X0 + nd.lane * LANE_STEP;
        let cy_pt = d_idx * ROW_H + ROW_H * 0.5;
        let is_newly_added = has_new_anim && bytes_eq(last_added_id, cps[d_idx].id);
        let pop_scale: f32 = if is_newly_added {
            0.4 + 0.6 * kui::pro_ease(kui_ui::clamp01(new_anim_age / 0.18))
        } else {
            1.0
        };

        if nd.is_head {
            // Subtle one-shot arrival glint ring on newly added head checkpoint
            if is_newly_added && new_anim_age > 0.10 {
                let gt = kui_ui::clamp01((new_anim_age - 0.10) / 0.55);
                let halo_r = 4.5 + 6.0 * kui::pro_ease(gt);
                let alpha = (1.0 - gt) * 0.42;
                paint_circle_disc(
                    dl,
                    cx_pt,
                    cy_pt,
                    halo_r,
                    kgpui::transparent_black(),
                    head_dot.opacity(alpha),
                    1.3,
                );
            }
            paint_circle_disc(dl, cx_pt, cy_pt, 4.3 * pop_scale, head_dot, card_bg, 1.6);
        } else if nd.is_live {
            paint_circle_disc(dl, cx_pt, cy_pt, 3.3 * pop_scale, rail_live, card_bg, 1.5);
        } else {
            paint_circle_disc(dl, cx_pt, cy_pt, 3.1 * pop_scale, card_bg, rail_dim, 1.5);
        }
        d_idx += 1;
    }

    kui_ui::canvas_el(ui, rail_w, rail_h, dl.vertices)
        .absolute()
        .top(0.0)
        .left(0.0)
}

fn build_rows_wrap(
    ui: kui_ui::Ui&,
    base: u64,
    cps: const Checkpoint[:],
    nodes: const ComputedCheckpointNode[:],
    rail_canvas: kui_ui::El,
    gutter: f32,
    hovered_idx: i64,
    focused_idx: i64,
    has_expanded: bool,
    expanded_id: const u8[:],
    has_new_anim: bool,
    last_added_id: const u8[:],
    new_anim_age: f32,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    zh: bool,
    rm: bool,
) -> kui_ui::El {
    var rows_wrap = kui_ui::div(ui)
        .relative()
        .w_full()
        .pb(10.0)
        .flex_col()
        .child(rail_canvas);

    let n = min(cps.len, nodes.len);
    var idx: i64 = 0;
    while idx < n {
        let cp = cps[idx];
        let nd = nodes[idx];
        let is_hov = hovered_idx == idx;
        let is_foc = focused_idx == idx;
        let is_exp = has_expanded && bytes_eq(expanded_id, cp.id);
        let show_rewind = !nd.is_head && (is_hov || is_foc);

        let content_opacity: f32 = if nd.is_live {
            1.0
        } else if is_hov || is_foc {
            0.80
        } else {
            0.48
        };

        let is_newly_added = has_new_anim && bytes_eq(last_added_id, cp.id);
        let rise_t: f32 = if is_newly_added {
            kui::pro_ease(kui_ui::clamp01(new_anim_age / 0.20))
        } else {
            1.0
        };

        let title_str = display_title(cp, ui);
        let title_wrap = match cp.status {
            Running => kui_ui::div(ui)
                .min_w_0()
                .flex_shrink(1.0)
                .h(20.0)
                .overflow_hidden()
                .flex_row()
                .items_center()
                .child(kui::pro_shimmer_text(
                    ui,
                    shim_eid(base, cp.id),
                    title_str,
                    p.ink,
                    p.faint,
                    13.0,
                    20.0,
                )),
            Stopped => kui_ui::text_el(ui, title_str)
                .min_w_0()
                .flex_shrink(1.0)
                .truncate()
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted),
            _ => kui_ui::text_el(ui, title_str)
                .min_w_0()
                .flex_shrink(1.0)
                .truncate()
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.ink),
        };

        var left_content = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(7.0)
            .opacity(content_opacity * rise_t);

        if cp.has_icon && cp.icon.len > 0 {
            left_content = left_content.child(kui::pro_app_tile(ui, cp.icon, 18.0));
        }
        left_content = left_content.child(title_wrap);

        if nd.attempt_badge >= 2 {
            let att_txt = if zh {
                str("第 ", nd.attempt_badge, " 次尝试")
            } else {
                str("Attempt ", nd.attempt_badge)
            };
            left_content = left_content.child(
                kui_ui::div(ui)
                    .h(18.0)
                    .px_pad(6.0)
                    .flex_none()
                    .rounded(5.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, att_txt)
                            .text_size(11.0)
                            .font_medium()
                            .text_color(p.text)
                            .whitespace_nowrap(),
                    ),
            );
        }

        if cp.status == CheckpointStatus.Failed {
            left_content = left_content.child(
                kui_ui::div(ui)
                    .h(18.0)
                    .px_pad(6.0)
                    .flex_none()
                    .rounded(5.0)
                    .bg(p.red_soft)
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败"))
                            .text_size(11.0)
                            .font_medium()
                            .text_color(p.red_ink)
                            .whitespace_nowrap(),
                    ),
            );
        } else if cp.status == CheckpointStatus.Stopped {
            left_content = left_content.child(
                kui_ui::div(ui)
                    .h(18.0)
                    .px_pad(6.0)
                    .flex_none()
                    .rounded(5.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Stopped", "已停止"))
                            .text_size(11.0)
                            .font_medium()
                            .text_color(p.muted)
                            .whitespace_nowrap(),
                    ),
            );
        }

        var meta_group = kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(8.0)
            .opacity(if show_rewind { 0.0 } else { content_opacity * rise_t });

        if cp.has_files {
            let suffix: const u8[:] = if zh {
                " 个文件"
            } else if cp.files == 1 {
                " file"
            } else {
                " files"
            };
            let shown_files, files_dy = kui::pro_rolling_value(ui, files_num_eid(base, cp.id), cp.files);
            let files_int: i64 = max(0, floor(shown_files + 0.5) as i64);
            let files_aria = str(cp.files, suffix);
            let files_inner = kui_ui::div(ui)
                .h(20.0)
                .px_pad(5.0)
                .flex_row()
                .items_center()
                .gap(3.0)
                .child(kui_ui::svg_el(ui, FOLDER_META_SVG, 11.5, 12.0, p.muted))
                .child(
                    kui_ui::text_el(ui, str(files_int, suffix))
                        .relative()
                        .top(files_dy)
                        .text_size(11.5)
                        .line_height(16.0)
                        .text_color(if is_exp { p.ink } else { p.faint })
                        .whitespace_nowrap(),
                );
            let files_btn = build_tactile_btn(
                ui,
                files_btn_eid(base, cp.id),
                files_aria,
                5.0,
                if is_exp { p.chip } else { kgpui::transparent_black() },
                p.hover,
                kgpui::transparent_black(),
                kgpui::transparent_black(),
                is_exp,
                files_inner,
                p,
                rm,
            );
            meta_group = meta_group.child(files_btn);
        }

        if cp.has_at_ms {
            if cp.at_ms < 60000 {
                let shown_sec, time_dy = kui::pro_rolling_value(ui, time_eid(base, cp.id), cp.at_ms / 1000);
                let sec_int: i64 = max(0, floor(shown_sec + 0.5) as i64);
                let time_box = kui_ui::div(ui)
                    .min_w(32.0)
                    .flex_none()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::text_el(ui, format_checkpoint_ms(sec_int * 1000))
                            .relative()
                            .top(time_dy)
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted)
                            .whitespace_nowrap(),
                    );
                meta_group = meta_group.child(time_box);
            } else {
                let time_box = kui_ui::div(ui)
                    .min_w(32.0)
                    .flex_none()
                    .flex_row()
                    .justify_end()
                    .child(
                        kui_ui::text_el(ui, format_checkpoint_ms(cp.at_ms))
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted)
                            .whitespace_nowrap(),
                    );
                meta_group = meta_group.child(time_box);
            }
        }

        let row_bg = if is_hov || is_foc || is_exp {
            p.hover
        } else {
            kgpui::transparent_black()
        };

        var inset_pill = kui_ui::div(ui)
            .absolute()
            .top(2.0)
            .bottom(2.0)
            .left(6.0)
            .right(6.0)
            .rounded(7.0)
            .bg(row_bg);
        if is_foc {
            inset_pill = inset_pill.border_1().border_color(p.focus);
        }

        let aria = if nd.is_head {
            str(title_str, ", current")
        } else {
            str(title_str, " – press Enter to rewind here")
        };

        var row = kui_ui::div(ui)
            .id_u64(row_eid(base, cp.id))
            .role(kgpui::Role.ListItem)
            .aria_label(aria)
            .selected(is_foc)
            .expanded(is_exp)
            .w_full()
            .h(ROW_H)
            .relative()
            .top(4.0 * (1.0 - rise_t))
            .pl(gutter)
            .pr(14.0)
            .flex_row()
            .items_center()
            .gap(8.0)
            .cursor_pointer()
            .child(inset_pill)
            .child(left_content)
            .child(meta_group);

        if show_rewind {
            let rw_aria = str(kui::tr(ui, "Rewind to", "回退至"), " ", title_str);
            let rw_inner = kui_ui::div(ui)
                .h(22.0)
                .pl(7.0)
                .pr(9.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::svg_el(ui, REWIND_ICON_SVG, 11.5, 12.0, p.muted))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Rewind", "回退"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                );
            var rw_btn = build_tactile_btn(
                ui,
                rw_btn_eid(base, cp.id),
                rw_aria,
                6.0,
                card_bg,
                p.chip_hover,
                p.line_strong,
                p.line_strong,
                false,
                rw_inner,
                p,
                rm,
            );
            if !p.dark {
                rw_btn = rw_btn.shadow(shadow_xs_token());
            }
            row = row.child(
                kui_ui::div(ui)
                    .absolute()
                    .right(10.0)
                    .top(0.0)
                    .bottom(0.0)
                    .flex_row()
                    .items_center()
                    .child(rw_btn),
            );
        }

        rows_wrap = rows_wrap.child(row);
        idx += 1;
    }

    rows_wrap
}

fn build_inspector_content(
    ui: kui_ui::Ui&,
    base: u64,
    cp: Checkpoint,
    show_close: bool,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let files_n = if cp.has_files { cp.files } else { 1 };
    let show_n = max(1, min(4, files_n));
    let cost_v: f64 = if cp.has_cost { cp.cost } else { 0.0 };

    let sample_files: (const u8[:])[4] = [
        "src/pricing/page.tsx",
        "src/pricing/tiers.ts",
        "src/pricing/faq.md",
        "tests/pricing.spec.ts",
    ];

    var chips = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0);
    var fi: i64 = 0;
    while fi < show_n {
        chips = chips.child(
            kui_ui::div(ui)
                .h(20.0)
                .px_pad(6.0)
                .rounded(5.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, sample_files[fi])
                        .font_mono()
                        .text_size(11.0)
                        .text_color(p.text)
                        .whitespace_nowrap(),
                ),
        );
        fi += 1;
    }

    let shown_cost, cost_dy = kui::pro_rolling_value(ui, insp_cost_eid(base), cost_v);
    var meta_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::text_el(ui, str("#", cp.id))
                .font_mono()
                .text_size(11.5)
                .line_height(16.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, "·")
                .text_size(11.5)
                .line_height(16.0)
                .text_color(p.muted),
        )
        .child(
            kui_ui::text_el(ui, format_usd(shown_cost, "+$"))
                .relative()
                .top(cost_dy)
                .text_size(11.5)
                .line_height(16.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap(),
        );

    if cp.has_at_ms {
        meta_row = meta_row
            .child(
                kui_ui::text_el(ui, "·")
                    .text_size(11.5)
                    .line_height(16.0)
                    .text_color(p.muted),
            )
            .child(
                kui_ui::text_el(ui, format_checkpoint_ms(cp.at_ms))
                    .text_size(11.5)
                    .line_height(16.0)
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            );
    }

    meta_row = meta_row.child(kui_ui::div(ui).flex_1());

    if show_close {
        let close_eid = close_insp_eid(base);
        let close_aria = kui::tr(ui, "Close checkpoint details", "关闭检查点详情");
        let close_press_dy: f32 = if !rm && ui.control_pressed(close_eid) { 0.5 } else { 0.0 };
        let close_btn = kui_ui::div(ui)
            .id_u64(close_eid)
            .role(kgpui::Role.Button)
            .aria_label(close_aria)
            .tab_index(0)
            .size(22.0)
            .flex_none()
            .rounded(6.0)
            .hover_bg(p.hover)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .relative()
                    .top(close_press_dy)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted)),
            );
        meta_row = meta_row.child(close_btn);
    }

    var box_el = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(9.0)
        .border_t_1()
        .border_color(card_border)
        .bg(p.subtle)
        .flex_col()
        .gap(6.0)
        .child(meta_row);

    if cp.has_summary && cp.summary.len > 0 {
        box_el = box_el.child(
            kui_ui::text_el(ui, cp.summary)
                .text_size(11.5)
                .line_height(16.0)
                .text_color(p.muted),
        );
    }

    box_el.child(chips)
}

// --- Pre-Render Pointer & Keyboard Interaction Pass (Zero 1-Frame Stale Updates) ---

fn has_component_focus(ui: const kui_ui::Ui&, base: u64, cps: const Checkpoint[:]) -> bool {
    if ui.focused_eid == 0 { return true; }
    if ui.focused_eid == base
        || ui.focused_eid == card_eid(base)
        || ui.focused_eid == list_eid(base)
        || ui.focused_eid == close_insp_eid(base)
    {
        return true;
    }
    var idx: i64 = 0;
    while idx < cps.len {
        let cid = cps[idx].id;
        if ui.focused_eid == row_eid(base, cid)
            || ui.focused_eid == files_btn_eid(base, cid)
            || ui.focused_eid == rw_btn_eid(base, cid)
        {
            return true;
        }
        idx += 1;
    }
    false
}

fn toggle_expanded_id(ac: AgentCheckpoints&, cp_id: const u8[:]) {
    if ac.has_expanded && bytes_eq(ac.expanded_id, cp_id) {
        ac.has_expanded = false;
        ac.expanded_id.resize(0);
    } else {
        ac.has_expanded = true;
        ac.expanded_id = buf48(cp_id);
        ac.has_last_inspected = true;
        ac.last_inspected_id = buf48(cp_id);
    }
}

fn handle_interactions(ac: AgentCheckpoints&, ui: kui_ui::Ui&, base: u64) {
    let n_before = ac.items.len;
    if n_before <= 0 {
        ac.hovered_idx = -1;
        ac.focused_idx = -1;
        ac.has_expanded = false;
        ac.expanded_id.resize(0);
        return;
    }

    var handled_click = false;

    // 1. Inspector Close button click (processed before inspector builds so zero 1-frame stale drawer).
    if ac.has_expanded && ui.was_clicked(close_insp_eid(base)) {
        ac.has_expanded = false;
        ac.expanded_id.resize(0);
        handled_click = true;
    }

    // 2. Row / Files / Rewind clicks (resolved against current head BEFORE mutating).
    let cur_head_str, has_cur_head = ac.head();
    let cur_head_idx = if has_cur_head {
        let found_h = find_checkpoint_idx(ac.items, n_before, cur_head_str);
        if found_h >= 0 { found_h } else { n_before - 1 }
    } else {
        n_before - 1
    };

    if !handled_click {
        var idx: i64 = 0;
        while idx < n_before {
            let cid = ac.items[idx].id;
            let is_head = idx == cur_head_idx;
            let f_eid = files_btn_eid(base, cid);
            let rw_eid = rw_btn_eid(base, cid);
            let r_eid = row_eid(base, cid);

            if ac.items[idx].has_files && ui.was_clicked(f_eid) {
                toggle_expanded_id(ac, cid);
                handled_click = true;
                break;
            }
            if !is_head && ui.was_clicked(rw_eid) {
                ac.focused_idx = idx;
                let _, _ = ac.rewind_to(cid);
                handled_click = true;
                break;
            }
            if ui.was_clicked(r_eid) {
                ac.focused_idx = idx;
                if !is_head {
                    let _, _ = ac.rewind_to(cid);
                } else {
                    toggle_expanded_id(ac, cid);
                }
                handled_click = true;
                break;
            }
            idx += 1;
        }
    }

    // 3. Keyboard navigation: Up / Down / Home / End / Return / Space / Escape.
    let n_now = ac.items.len;
    if n_now > 0 && has_component_focus(ui, base, ac.items) {
        let now_head_str, has_now_head = ac.head();
        let now_head_idx = if has_now_head {
            let found_nh = find_checkpoint_idx(ac.items, n_now, now_head_str);
            if found_nh >= 0 { found_nh } else { n_now - 1 }
        } else {
            n_now - 1
        };
        let cur = if ac.focused_idx >= 0 && ac.focused_idx < n_now {
            ac.focused_idx
        } else {
            now_head_idx
        };

        let key_up = ui.key_pressed_named("Up")
            || ui.key_pressed_named("ArrowUp")
            || ui.key_pressed_named("up");
        let key_down = ui.key_pressed_named("Down")
            || ui.key_pressed_named("ArrowDown")
            || ui.key_pressed_named("down");
        let key_home = ui.key_pressed_named("Home") || ui.key_pressed_named("home");
        let key_end = ui.key_pressed_named("End") || ui.key_pressed_named("end");
        let key_activate = ui.key_pressed_named("Return")
            || ui.key_pressed_named("Enter")
            || ui.key_pressed_named("enter")
            || ui.key_pressed_named("Space")
            || ui.key_pressed_named(" ")
            || ui.key_pressed_named("space");
        let key_escape = ui.key_pressed_named("Escape") || ui.key_pressed_named("escape");

        if key_up {
            ac.focused_idx = max(0, cur - 1);
        } else if key_down {
            ac.focused_idx = min(n_now - 1, cur + 1);
        } else if key_home {
            ac.focused_idx = 0;
        } else if key_end {
            ac.focused_idx = n_now - 1;
        } else if key_activate && !handled_click && (ui.is_focused(list_eid(base)) || ac.focused_idx >= 0) {
            let target_id = ac.items[cur].id;
            if !has_now_head || !bytes_eq(now_head_str, target_id) {
                let _, _ = ac.rewind_to(target_id);
            }
        } else if key_escape {
            if ac.has_expanded {
                ac.has_expanded = false;
                ac.expanded_id.resize(0);
            } else if ac.focused_idx >= 0 {
                ac.focused_idx = -1;
            }
        }
    }

    // 4. Live row hover tracking (keeps row hovered when pointer moves onto Files / Rewind children).
    let list_b = ui.bounds_of(list_eid(base));
    let in_list = list_b.size.width <= 1.0 || list_b.contains(ui.mouse_pos);
    var next_hov: i64 = -1;
    var h_idx: i64 = 0;
    while h_idx < ac.items.len {
        let cid = ac.items[h_idx].id;
        let r_eid = row_eid(base, cid);
        let f_eid = files_btn_eid(base, cid);
        let rw_eid = rw_btn_eid(base, cid);
        let rb = ui.bounds_of(r_eid);
        let ptr_in = in_list && rb.size.width > 1.0 && rb.size.height > 1.0 && rb.contains(ui.mouse_pos);
        if ui.is_hovered(r_eid) || ui.is_hovered(f_eid) || ui.is_hovered(rw_eid) || ptr_in {
            next_hov = h_idx;
            break;
        }
        h_idx += 1;
    }
    ac.hovered_idx = next_hov;
}

fn sum_checkpoint_costs(cps: const Checkpoint[:]) -> f64 {
    var total: f64 = 0.0;
    var idx: i64 = 0;
    while idx < cps.len {
        if cps[idx].has_cost {
            total += cps[idx].cost;
        }
        idx += 1;
    }
    total
}

// --- Main Render Entry Point ---

fn render(ac: AgentCheckpoints&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(ac.id_str());

    // Stream the 4th live running checkpoint (`Built the pricing table`) smoothly in non-reduced mode.
    if ac.demo_stream_pending && !rm && !ac.loading && !ac.empty {
        let elapsed = max(0.0, (kui_ui::now_secs() - ac.mounted_at) as f32);
        if elapsed >= 1.15 && ac.items.len < MAX_CHECKPOINTS {
            let fourth = demo_streaming_fourth_checkpoint();
            let fourth_id = fourth.id;
            ac.items.push(fourth);
            ac.has_head = true;
            ac.head_buf = fourth_id;
            ac.has_last_added = true;
            ac.last_added_id = fourth_id;
            ac.last_added_at = kui_ui::now_secs();
            ac.demo_stream_pending = false;
        } else {
            ui.request_animation_frame();
        }
    }

    // Process pointer clicks, keyboard navigation, and hover BEFORE building header/graph/rows/inspector.
    if !ac.loading && !ac.empty && ac.items.len > 0 {
        handle_interactions(ac, ui, base);
    }

    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1f } else { 0xffffff });
    let card_border = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.10)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.065)
    };
    let outer_bdr = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.11)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.08)
    };
    // `#82bcff` active checkpoint rail + deep/bright head dot
    let rail_live = kui_ui::rgb(0x82bcff);
    let rail_dim = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.16)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.13)
    };
    let head_dot = kui_ui::rgb(if p.dark { 0x4fb0fe } else { 0x0070d6 });

    let heading_text: const u8[:] = if ac.has_custom_title {
        ac.title_buf
    } else {
        kui::tr(ui, "Checkpoints", "检查点")
    };
    let task_text: const u8[:] = if ac.has_custom_task {
        ac.task_buf
    } else {
        kui::tr(ui, "Ship the pricing page", "上线定价页面")
    };

    let count: i64 = if ac.empty { 0 } else { ac.items.len };
    let total_cost: f64 = if ac.empty { 0.0 } else { sum_checkpoint_costs(ac.items) };
    let count_suffix: const u8[:] = if count == 1 {
        kui::tr(ui, "checkpoint", "个检查点")
    } else {
        kui::tr(ui, "checkpoints", "个检查点")
    };

    let shown_cnt, cnt_dy = kui::pro_rolling_value(ui, cp_cnt_eid(base), count);
    let cnt_int: i64 = max(0, floor(shown_cnt + 0.5) as i64);
    let shown_total_cost, cost_dy = kui::pro_rolling_value(ui, total_cost_eid(base), total_cost);

    let header = kui_ui::div(ui)
        .w_full()
        .pt(12.0)
        .pr(16.0)
        .pb(6.0)
        .pl(14.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .size(16.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, HEADER_BRANCH_SVG, 16.0, 16.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, heading_text)
                .flex_none()
                .text_size(13.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, task_text)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, str(cnt_int))
                        .relative()
                        .top(cnt_dy)
                        .text_size(12.0)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, count_suffix)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, "·")
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                )
                .child(
                    kui_ui::text_el(ui, format_usd(shown_total_cost, "$"))
                        .relative()
                        .top(cost_dy)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );

    if ac.loading {
        return build_loading_card(ui, base, header, ac.mounted_at, card_bg, card_border, rm);
    }

    if ac.empty || ac.items.len == 0 {
        return build_empty_card(ui, base, header, card_bg, card_border, p);
    }

    let head_slice = ac.head_str();
    let graph = compute_checkpoint_graph(ac.items, head_slice);
    let extra_lanes = max(0, graph.num_lanes - 1) as f32;
    let target_gutter = BASE_GUTTER + extra_lanes * LANE_STEP;
    let gutter = kui::pro_spring_f32(ui, lane_gutter_eid(base), target_gutter, 0.24);

    let vis_rows = min(ac.items.len, MAX_VISIBLE_ROWS) as f32;
    let target_list_h = vis_rows * ROW_H + 10.0;
    let animated_list_h = kui::pro_spring_f32(ui, list_h_eid(base), target_list_h, 0.22);

    // One-shot arrival animation window (`0.72s`) for newly branched checkpoint.
    var has_new_anim = false;
    var new_anim_age: f32 = 0.0;
    if ac.has_last_added && !rm {
        let age = max(0.0, (kui_ui::now_secs() - ac.last_added_at) as f32);
        if age < 0.72 {
            ui.request_animation_frame();
            has_new_anim = true;
            new_anim_age = age;
        }
    }

    let rail_w = gutter + 8.0;
    let rail_h = ac.items.len * ROW_H + 6.0;
    let rail_canvas = build_rail_canvas(
        ui,
        ac.items,
        graph.nodes,
        rail_w,
        rail_h,
        has_new_anim,
        ac.last_added_id,
        new_anim_age,
        rail_live,
        rail_dim,
        head_dot,
        card_bg,
    );

    let rows_wrap = build_rows_wrap(
        ui,
        base,
        ac.items,
        graph.nodes,
        rail_canvas,
        gutter,
        ac.hovered_idx,
        ac.focused_idx,
        ac.has_expanded,
        ac.expanded_id,
        has_new_anim,
        ac.last_added_id,
        new_anim_age,
        card_bg,
        p,
        zh,
        rm,
    );

    let scrolls = ac.items.len > MAX_VISIBLE_ROWS;
    var list_container = kui_ui::div(ui)
        .id_u64(list_eid(base))
        .role(kgpui::Role.List)
        .aria_label(kui::tr(ui, "Agent checkpoints", "智能体检查点列表"))
        .tab_index(0)
        .w_full()
        .h(animated_list_h)
        .max_h(420.0)
        .focus_ring(p.focus)
        .flex_col()
        .child(rows_wrap);
    if scrolls {
        list_container = list_container.overflow_y_scroll();
    } else {
        list_container = list_container.overflow_hidden();
    }

    // Smooth `pro_fold` file/cost snapshot disclosure when inspecting a checkpoint.
    let inspected_idx = if ac.has_expanded {
        find_checkpoint_idx(ac.items, ac.items.len, ac.expanded_id)
    } else {
        -1
    };
    let inspector_open = inspected_idx >= 0;
    let insp_amt = kui::pro_phase(ui, insp_fold_phase_eid(base), inspector_open, 0.24, 0.24);

    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(480.0)
        .rounded(12.0)
        .bg(card_bg)
        .border_1()
        .border_color(outer_bdr)
        .overflow_hidden()
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(header)
        .child(list_container);

    if inspector_open || insp_amt > 0.002 {
        let render_idx = if inspector_open {
            inspected_idx
        } else if ac.has_last_inspected {
            find_checkpoint_idx(ac.items, ac.items.len, ac.last_inspected_id)
        } else {
            -1
        };
        if render_idx >= 0 && render_idx < ac.items.len {
            let insp_content = build_inspector_content(
                ui,
                base,
                ac.items[render_idx],
                inspector_open,
                card_border,
                p,
                rm,
            );
            let insp_fold = kui::pro_fold(ui, insp_fold_box_eid(base), insp_amt, 62.0, insp_content);
            card = card.child(insp_fold);
        }
    }

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `begin_demo`) ---

var previews: AgentCheckpoints[16] = [AgentCheckpoints {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-checkpoints"); }
    buf48(str("agent-checkpoints-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let ac .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        ac = new(sid);
    }
    ac.render(ui)
}
