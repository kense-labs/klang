// AgentLanes — Live horizontal multi-agent swimlane timeline with inter-lane handoff curves
// and inline approvals.
// 1:1 source-level, visual, animation, live time-window, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_lanes.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_lanes;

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

const LANE_H: f32 = 48.0;
const BLOCK_TOP: f32 = 10.0;
const BLOCK_H: f32 = 28.0;
const AGENT_COL_W: f32 = 158.0;
const DEFAULT_SPAN_MS: i64 = 1800000;

const MAX_AGENTS: i64 = 12;
const MAX_TASKS: i64 = 16;
const MAX_SUMMARY: i64 = 6;
const MAX_TOOLS: i64 = 3;
const MAX_EVENTS: i64 = 12;

let SPARK_BAR_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"></path><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" opacity=\"0.55\"></circle>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_lanes:slot0",  "demo:agent_lanes:slot1",
    "demo:agent_lanes:slot2",  "demo:agent_lanes:slot3",
    "demo:agent_lanes:slot4",  "demo:agent_lanes:slot5",
    "demo:agent_lanes:slot6",  "demo:agent_lanes:slot7",
    "demo:agent_lanes:slot8",  "demo:agent_lanes:slot9",
    "demo:agent_lanes:slot10", "demo:agent_lanes:slot11",
    "demo:agent_lanes:slot12", "demo:agent_lanes:slot13",
    "demo:agent_lanes:slot14", "demo:agent_lanes:slot15",
];

// --- ElementId Helpers (Unique, Scoped, Surface-Separated) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "card-shell") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "loading-shell") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "empty-state") }
fn run_cnt_eid(base: u64) -> u64 { eid_key(base, "lanes-run-cnt") }
fn wait_cnt_eid(base: u64) -> u64 { eid_key(base, "lanes-wait-cnt") }
fn track_area_eid(base: u64) -> u64 { eid_key(base, "lanes-track-area") }
fn scrub_alpha_eid(base: u64) -> u64 { eid_key(base, "lanes-scrub-a") }
fn scrub_pill_eid(base: u64) -> u64 { eid_key(base, "lanes-scrub-pill") }

fn agent_row_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("lane-ag-", aid)) }
fn agent_spot_eid(base: u64, aid: const u8[:]) -> u64 { eid_key(base, str("lane-ag-spot-", aid)) }

fn task_blk_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("lane-blk-", tid)) }
fn task_left_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("lane-l-", tid)) }
fn task_width_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("lane-w-", tid)) }
fn task_alpha_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("lane-blk-a-", tid)) }
fn task_hot_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("lane-blk-hot-", tid)) }
fn task_chk_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("lane-chk-", tid)) }

fn handoff_spot_eid(base: u64, src_tid: const u8[:], dst_tid: const u8[:]) -> u64 {
    eid_key(base, str("lane-ho-", src_tid, "-", dst_tid))
}

// Distinct element IDs for inline task-block buttons vs decision-popover buttons.
fn inline_reject_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("inl-rej-", tid)) }
fn inline_approve_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("inl-app-", tid)) }
fn pop_reject_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("pop-rej-", tid)) }
fn pop_approve_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("pop-app-", tid)) }
fn open_run_eid(base: u64, tid: const u8[:]) -> u64 { eid_key(base, str("open-run-", tid)) }
fn pop_close_eid(base: u64) -> u64 { eid_key(base, "pop-close") }
fn ask_pop_eid(base: u64) -> u64 { eid_key(base, "lane-ask-pop") }
fn ask_dialog_eid(base: u64) -> u64 { eid_key(base, "lane-decision-dialog") }
fn sum_pop_eid(base: u64) -> u64 { eid_key(base, "lane-sum-pop") }
fn sum_card_eid(base: u64) -> u64 { eid_key(base, "lane-summary-card") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "lane-toast") }

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf24(src: const u8[:]) -> u8[..24] {
    var out: u8[..24] = [];
    let n = utf8_clip(src, 24);
    if n > 0 { out.append(src[0..n]); }
    out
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

fn buf112(src: const u8[:]) -> u8[..112] {
    var out: u8[..112] = [];
    let n = utf8_clip(src, 112);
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

fn eq_ci_trimmed(src: const u8[:], target: const u8[:]) -> bool {
    let trimmed = trim(src);
    if trimmed.len != target.len { return false; }
    var idx: i64 = 0;
    while idx < trimmed.len {
        var a = trimmed[idx];
        var b = target[idx];
        if a >= 'A' && a <= 'Z' { a += 32; }
        if b >= 'A' && b <= 'Z' { b += 32; }
        if a != b { return false; }
        idx += 1;
    }
    true
}

// --- Public Data Types & Builders (1:1 Rust Parity) ---

// Execution state of a `LaneTask` block.
enum LaneTaskStatus {
    Done,
    Running,
    Waiting,
    Failed,
}

// Single bullet summary item rendered inside a task's click-to-inspect popover.
struct LaneSummaryLine {
    text: u8[..112] = [],
}

// Single app/tool mark key rendered inside a task block (up to 3 per task).
struct LaneToolKey {
    key: u8[..24] = [],
}

// One agent swimlane row in `AgentLanes`.
struct LaneAgent {
    id: u8[..32] = [],
    name: u8[..48] = [],
    has_name_zh: bool = false,
    name_zh: u8[..48] = [],
    has_model: bool = false,
    model: u8[..48] = [],
    has_avatar: bool = false,
    avatar: u8[..32] = [],
}

fn lane_agent_new(id: const u8[:], name: const u8[:]) -> LaneAgent {
    LaneAgent {
        id: buf32(id),
        name: buf48(name),
        has_name_zh: false,
        name_zh: [],
        has_model: false,
        model: [],
        has_avatar: false,
        avatar: [],
    }
}

fn with_name_zh(ag: LaneAgent, zh: const u8[:]) -> LaneAgent {
    var out = ag;
    out.has_name_zh = zh.len > 0;
    out.name_zh = buf48(zh);
    out
}

fn with_model(ag: LaneAgent, model: const u8[:]) -> LaneAgent {
    var out = ag;
    out.has_model = model.len > 0;
    out.model = buf48(model);
    out
}

fn with_avatar(ag: LaneAgent, avatar: const u8[:]) -> LaneAgent {
    var out = ag;
    out.has_avatar = avatar.len > 0;
    out.avatar = buf32(avatar);
    out
}

fn display_name(ag: const LaneAgent&, ui: const kui_ui::Ui&) -> const u8[:] {
    if ag.has_name_zh {
        return kui::tr(ui, ag.name, ag.name_zh);
    }
    ag.name
}

// One scheduled or running task block inside an agent's swimlane.
struct LaneTask {
    id: u8[..32] = [],
    agent_id: u8[..32] = [],
    title: u8[..64] = [],
    has_title_zh: bool = false,
    title_zh: u8[..64] = [],
    status: LaneTaskStatus = LaneTaskStatus.Done,
    start_ms: i64 = 0,
    has_end_ms: bool = false,
    end_ms: i64 = 0,
    has_handoff_to: bool = false,
    handoff_to: u8[..32] = [],
    has_ask: bool = false,
    ask: u8[..160] = [],
    has_ask_zh: bool = false,
    ask_zh: u8[..160] = [],
    summary: LaneSummaryLine[..6] = [],
    tools: LaneToolKey[..3] = [],
}

fn lane_task_new(
    id: const u8[:],
    agent_id: const u8[:],
    title: const u8[:],
    status: LaneTaskStatus,
    start_ms: i64,
) -> LaneTask {
    LaneTask {
        id: buf32(id),
        agent_id: buf32(agent_id),
        title: buf64(title),
        has_title_zh: false,
        title_zh: [],
        status: status,
        start_ms: max(0, start_ms),
        has_end_ms: false,
        end_ms: 0,
        has_handoff_to: false,
        handoff_to: [],
        has_ask: false,
        ask: [],
        has_ask_zh: false,
        ask_zh: [],
        summary: [],
        tools: [],
    }
}

fn with_title_zh(t: LaneTask, zh: const u8[:]) -> LaneTask {
    var out = t;
    out.has_title_zh = zh.len > 0;
    out.title_zh = buf64(zh);
    out
}

fn with_end_ms(t: LaneTask, end_ms: i64) -> LaneTask {
    var out = t;
    out.has_end_ms = true;
    out.end_ms = max(0, end_ms);
    out
}

fn with_handoff_to(t: LaneTask, next_task_id: const u8[:]) -> LaneTask {
    var out = t;
    out.has_handoff_to = next_task_id.len > 0;
    out.handoff_to = buf32(next_task_id);
    out
}

fn with_ask(t: LaneTask, ask_txt: const u8[:]) -> LaneTask {
    var out = t;
    out.has_ask = ask_txt.len > 0;
    out.ask = buf160(ask_txt);
    out
}

fn with_ask_zh(t: LaneTask, zh: const u8[:]) -> LaneTask {
    var out = t;
    out.has_ask_zh = zh.len > 0;
    out.ask_zh = buf160(zh);
    out
}

fn with_summary(t: LaneTask, bullets: const u8[:][:]) -> LaneTask {
    var out = t;
    out.summary.resize(0);
    let n = min(bullets.len, MAX_SUMMARY);
    var idx: i64 = 0;
    while idx < n {
        if bullets[idx].len > 0 {
            out.summary.push(LaneSummaryLine { text: buf112(bullets[idx]) });
        }
        idx += 1;
    }
    out
}

fn add_summary(t: LaneTask, bullet: const u8[:]) -> LaneTask {
    var out = t;
    if bullet.len > 0 && out.summary.len < MAX_SUMMARY {
        out.summary.push(LaneSummaryLine { text: buf112(bullet) });
    }
    out
}

fn with_tools(t: LaneTask, tool_keys: const u8[:][:]) -> LaneTask {
    var out = t;
    out.tools.resize(0);
    let n = min(tool_keys.len, MAX_TOOLS);
    var idx: i64 = 0;
    while idx < n {
        if tool_keys[idx].len > 0 {
            out.tools.push(LaneToolKey { key: buf24(tool_keys[idx]) });
        }
        idx += 1;
    }
    out
}

fn add_tool(t: LaneTask, tool_key: const u8[:]) -> LaneTask {
    var out = t;
    if tool_key.len > 0 && out.tools.len < MAX_TOOLS {
        out.tools.push(LaneToolKey { key: buf24(tool_key) });
    }
    out
}

fn display_title(t: const LaneTask&, ui: const kui_ui::Ui&) -> const u8[:] {
    if t.has_title_zh {
        return kui::tr(ui, t.title, t.title_zh);
    }
    t.title
}

fn display_ask(t: const LaneTask&, ui: const kui_ui::Ui&) -> const u8[:], bool {
    if t.has_ask && t.has_ask_zh {
        return kui::tr(ui, t.ask, t.ask_zh), true;
    }
    if t.has_ask {
        return t.ask, true;
    }
    return "", false;
}

// Typed events emitted by `AgentLanes`.
enum AgentLanesEvent {
    TaskApproved { task_id: u8[..32] },
    TaskRejected { task_id: u8[..32] },
    OpenTask { task_id: u8[..32] },
    TaskSelected { has_task: bool, task_id: u8[..32] },
}

// --- Default Dataset (1:1 Rust Parity) ---

fn default_lane_agents() -> LaneAgent[..12] {
    var out: LaneAgent[..12] = [];
    out.push(
        lane_agent_new("research", "Researcher")
            .with_name_zh("研究智能体")
            .with_model("Opus 5.5")
            .with_avatar("claude"),
    );
    out.push(
        lane_agent_new("writer", "Writer")
            .with_name_zh("写作智能体")
            .with_model("GPT-6 Sol")
            .with_avatar("openai"),
    );
    out.push(
        lane_agent_new("reviewer", "Reviewer")
            .with_name_zh("审查智能体")
            .with_model("Gemini 3 Pro")
            .with_avatar("gemini"),
    );
    out.push(
        lane_agent_new("ops", "Ops")
            .with_name_zh("运维智能体")
            .with_model("Gemini 3.8 Flash")
            .with_avatar("gemini"),
    );
    out
}

fn default_lane_tasks() -> LaneTask[..16] {
    var out: LaneTask[..16] = [];
    // Timeline window `[0 .. 1_800_000]` (`30m` = `1_800_000ms`):
    let audit_tools: (const u8[:])[2] = ["drive", "notion"];
    let audit_sum: (const u8[:])[2] = [
        "Compared 6 SaaS tier tables and seat models",
        "Saved structured matrix to Notion brief",
    ];
    out.push(
        lane_task_new("t-audit", "research", "Competitor pricing audit", LaneTaskStatus.Done, 60000)
            .with_title_zh("竞品定价调研")
            .with_end_ms(760000)
            .with_tools(audit_tools)
            .with_handoff_to("t-copy")
            .with_summary(audit_sum),
    );

    let sla_tools: (const u8[:])[1] = ["notion"];
    let sla_sum: (const u8[:])[2] = [
        "Reviewing uptime credit clauses across 4 vendors",
        "Drafting SOC2 & SSO tier inclusions",
    ];
    out.push(
        lane_task_new("t-sla", "research", "Enterprise SLA benchmarks", LaneTaskStatus.Running, 1080000)
            .with_title_zh("企业级 SLA 基准对比")
            .with_tools(sla_tools)
            .with_summary(sla_sum),
    );

    let copy_tools: (const u8[:])[2] = ["slack", "figma"];
    let copy_sum: (const u8[:])[2] = [
        "Wrote headline, 3 tier cards, and 8 billing FAQs",
        "Synced copy frames directly into Figma",
    ];
    out.push(
        lane_task_new("t-copy", "writer", "Draft tier copy & FAQs", LaneTaskStatus.Done, 660000)
            .with_title_zh("撰写套餐文案与常见问答")
            .with_end_ms(1320000)
            .with_tools(copy_tools)
            .with_handoff_to("t-verify")
            .with_summary(copy_sum),
    );

    let verify_tools: (const u8[:])[2] = ["github", "linear"];
    let verify_sum: (const u8[:])[2] = [
        "Checked 20% annual discount & proration edge cases",
        "Running Playwright checkout assertions",
    ];
    out.push(
        lane_task_new("t-verify", "reviewer", "Verify annual billing math", LaneTaskStatus.Running, 1120000)
            .with_title_zh("校验年付折扣计费逻辑")
            .with_tools(verify_tools)
            .with_summary(verify_sum),
    );

    let crm_tools: (const u8[:])[1] = ["hubspot"];
    let crm_sum: (const u8[:])[1] = [
        "Mapped Pro & Enterprise lifecycle properties in HubSpot",
    ];
    out.push(
        lane_task_new("t-crm", "ops", "Sync CRM plan tags", LaneTaskStatus.Done, 160000)
            .with_title_zh("同步 CRM 套餐标签")
            .with_end_ms(740000)
            .with_tools(crm_tools)
            .with_handoff_to("t-stripe")
            .with_summary(crm_sum),
    );

    let stripe_tools: (const u8[:])[1] = ["stripe"];
    let stripe_sum: (const u8[:])[1] = [
        "Staged 4 monthly/annual price objects in Stripe",
    ];
    out.push(
        lane_task_new("t-stripe", "ops", "Publish Stripe price IDs", LaneTaskStatus.Waiting, 780000)
            .with_title_zh("发布 Stripe 正式价格 ID")
            .with_tools(stripe_tools)
            .with_ask("Create live Stripe price IDs for Pro ($29/mo) and Team ($79/mo) in production?")
            .with_ask_zh("确认在生产环境创建 Pro（$29/月）与 Team（$79/月）的正式 Stripe 价格 ID？")
            .with_summary(stripe_sum),
    );
    out
}

// --- Brand / Avatar Seed Helpers (1:1 Rust Parity) ---

fn lane_brand_is_model(brand: const u8[:]) -> bool {
    eq_ci_trimmed(brand, "claude")
        || eq_ci_trimmed(brand, "anthropic")
        || eq_ci_trimmed(brand, "openai")
        || eq_ci_trimmed(brand, "gpt")
        || eq_ci_trimmed(brand, "codex")
        || eq_ci_trimmed(brand, "gemini")
        || eq_ci_trimmed(brand, "deepseek")
        || eq_ci_trimmed(brand, "mistral")
        || eq_ci_trimmed(brand, "qwen")
        || eq_ci_trimmed(brand, "meta")
        || eq_ci_trimmed(brand, "llama")
        || eq_ci_trimmed(brand, "xai")
        || eq_ci_trimmed(brand, "grok")
}

fn lane_agent_avatar_seed(agent: const LaneAgent&) -> const u8[:] {
    if agent.has_avatar {
        if kui::contains_ci(agent.avatar, "claude") || kui::contains_ci(agent.avatar, "anthropic") { return "claude"; }
        if kui::contains_ci(agent.avatar, "openai") || kui::contains_ci(agent.avatar, "gpt") || kui::contains_ci(agent.avatar, "codex") { return "gpt"; }
        if kui::contains_ci(agent.avatar, "gemini") { return "gemini"; }
        if kui::contains_ci(agent.avatar, "deepseek") { return "deepseek"; }
        if kui::contains_ci(agent.avatar, "mistral") { return "mistral"; }
        if kui::contains_ci(agent.avatar, "qwen") { return "qwen"; }
        if kui::contains_ci(agent.avatar, "meta") || kui::contains_ci(agent.avatar, "llama") { return "meta"; }
        if kui::contains_ci(agent.avatar, "xai") || kui::contains_ci(agent.avatar, "grok") { return "xai"; }
    }
    if agent.has_model {
        if kui::contains_ci(agent.model, "claude") || kui::contains_ci(agent.model, "opus") || kui::contains_ci(agent.model, "sonnet") || kui::contains_ci(agent.model, "haiku") {
            return "claude";
        }
        if kui::contains_ci(agent.model, "gpt") || kui::contains_ci(agent.model, "openai") || kui::contains_ci(agent.model, "codex") {
            return "gpt";
        }
        if kui::contains_ci(agent.model, "gemini") { return "gemini"; }
        if kui::contains_ci(agent.model, "deepseek") { return "deepseek"; }
        if kui::contains_ci(agent.model, "mistral") { return "mistral"; }
        if kui::contains_ci(agent.model, "qwen") { return "qwen"; }
        if kui::contains_ci(agent.model, "llama") || kui::contains_ci(agent.model, "meta") { return "meta"; }
        if kui::contains_ci(agent.model, "grok") || kui::contains_ci(agent.model, "xai") { return "xai"; }
    }
    if kui::contains_ci(agent.id, "ops") || kui::contains_ci(agent.name, "ops")
        || kui::contains_ci(agent.id, "review") || kui::contains_ci(agent.name, "review")
        || kui::contains_ci(agent.id, "gemini") || kui::contains_ci(agent.name, "gemini")
    {
        return "gemini";
    }
    if kui::contains_ci(agent.id, "code") || kui::contains_ci(agent.name, "code")
        || kui::contains_ci(agent.id, "gpt") || kui::contains_ci(agent.name, "gpt")
    {
        return "gpt";
    }
    "claude"
}

// --- Main AgentLanes State Struct ---

struct AgentLanes {
    id_buf: u8[..64] = [],
    has_custom_title: bool = false,
    title_buf: u8[..96] = [],
    agent_items: LaneAgent[..12] = [],
    task_items: LaneTask[..16] = [],
    span_ms: i64 = DEFAULT_SPAN_MS,
    base_now_ms: i64 = DEFAULT_SPAN_MS,
    live: bool = true,
    has_selected_task: bool = false,
    selected_task_id: u8[..32] = [],
    has_last_selected_task: bool = false,
    last_selected_task: LaneTask = LaneTask {},
    has_hovered_task: bool = false,
    hovered_task_id: u8[..32] = [],
    has_hovered_agent: bool = false,
    hovered_agent_id: u8[..32] = [],
    has_scrubber: bool = false,
    scrubber_frac: f32 = 0.85,
    scrubber_slide: kui_ui::Slide = kui_ui::slide_snappy(0.85),
    last_vp_w: f32 = 0.0,
    started_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: AgentLanesEvent[..12] = [],
}

fn id_str(al: const AgentLanes&) -> const u8[:] {
    if al.id_buf.len > 0 { return al.id_buf; }
    "agent-lanes"
}

fn push_event(al: AgentLanes&, ev: AgentLanesEvent) {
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

fn show_toast(al: AgentLanes&, msg: const u8[:]) {
    al.toast_msg = buf96(msg);
    al.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

// --- Public Constructor & Builders (1:1 Rust Parity) ---

fn new(id: const u8[:] = "agent-lanes") -> AgentLanes {
    let clean_id = if id.len > 0 { id } else { "agent-lanes" };
    AgentLanes {
        id_buf: buf64(clean_id),
        has_custom_title: false,
        title_buf: [],
        agent_items: default_lane_agents(),
        task_items: default_lane_tasks(),
        span_ms: DEFAULT_SPAN_MS,
        base_now_ms: DEFAULT_SPAN_MS,
        live: true,
        has_selected_task: false,
        selected_task_id: [],
        has_last_selected_task: false,
        last_selected_task: LaneTask {},
        has_hovered_task: false,
        hovered_task_id: [],
        has_hovered_agent: false,
        hovered_agent_id: [],
        has_scrubber: false,
        scrubber_frac: 0.85,
        scrubber_slide: kui_ui::slide_snappy(0.85),
        last_vp_w: 0.0,
        started_at: kui_ui::now_secs(),
        loading: false,
        empty: false,
        toast_msg: [],
        toast_timer: kui::ProToastTimer {},
        event_log: [],
    }
}

fn with_title(al: AgentLanes, title: const u8[:]) -> AgentLanes {
    var out = al;
    out.has_custom_title = title.len > 0;
    out.title_buf = buf96(title);
    out
}

fn with_agents(al: AgentLanes, agent_list: const LaneAgent[:]) -> AgentLanes {
    var out = al;
    out.agent_items.resize(0);
    let n = min(agent_list.len, MAX_AGENTS);
    var idx: i64 = 0;
    while idx < n {
        out.agent_items.push(agent_list[idx]);
        idx += 1;
    }
    out
}

fn with_tasks(al: AgentLanes, task_list: const LaneTask[:]) -> AgentLanes {
    var out = al;
    out.task_items.resize(0);
    let n = min(task_list.len, MAX_TASKS);
    var idx: i64 = 0;
    while idx < n {
        out.task_items.push(task_list[idx]);
        idx += 1;
    }
    out
}

fn with_span(al: AgentLanes, span_ms: i64) -> AgentLanes {
    var out = al;
    out.span_ms = max(60000, span_ms);
    out
}

fn with_now(al: AgentLanes, now_ms: i64) -> AgentLanes {
    var out = al;
    out.base_now_ms = max(0, now_ms);
    out
}

fn with_live(al: AgentLanes, live_flag: bool) -> AgentLanes {
    var out = al;
    out.live = live_flag;
    out
}

fn with_loading(al: AgentLanes, loading_flag: bool) -> AgentLanes {
    var out = al;
    out.loading = loading_flag;
    out
}

fn with_empty(al: AgentLanes, empty_flag: bool) -> AgentLanes {
    var out = al;
    out.empty = empty_flag;
    out
}

// --- Public Queries & Mutations (1:1 Rust Parity) ---

fn set_loading(al: AgentLanes&, loading_flag: bool) {
    al.loading = loading_flag;
}

fn set_empty(al: AgentLanes&, empty_flag: bool) {
    al.empty = empty_flag;
}

fn current_now_ms(al: const AgentLanes&, reduced: bool) -> i64 {
    if al.live && !reduced {
        let elapsed_s = max(0.0, kui_ui::now_secs() - al.started_at);
        let delta = floor(elapsed_s * 1500.0) as i64;
        return al.base_now_ms + delta;
    }
    al.base_now_ms
}

fn active_counts(al: const AgentLanes&) -> i64, i64 {
    var running_cnt: i64 = 0;
    var waiting_cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < al.task_items.len {
        if al.task_items[idx].status == LaneTaskStatus.Running { running_cnt += 1; }
        if al.task_items[idx].status == LaneTaskStatus.Waiting { waiting_cnt += 1; }
        idx += 1;
    }
    return running_cnt, waiting_cnt;
}

fn tasks(al: const AgentLanes&) -> const LaneTask[:] {
    al.task_items
}

fn agents(al: const AgentLanes&) -> const LaneAgent[:] {
    al.agent_items
}

fn events(al: const AgentLanes&) -> const AgentLanesEvent[:] {
    al.event_log
}

fn clear_events(al: AgentLanes&) {
    al.event_log.resize(0);
}

fn selected_task(al: const AgentLanes&) -> const u8[:], bool {
    if al.has_selected_task {
        return al.selected_task_id, true;
    }
    return "", false;
}

fn find_agent_index(agent_slice: const LaneAgent[:], aid: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < agent_slice.len {
        if bytes_eq(agent_slice[idx].id, aid) { return idx; }
        idx += 1;
    }
    -1
}

fn find_task_index(task_slice: const LaneTask[:], tid: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < task_slice.len {
        if bytes_eq(task_slice[idx].id, tid) { return idx; }
        idx += 1;
    }
    -1
}

fn approve_task_internal(al: AgentLanes&, task_id: const u8[:], zh: bool) -> bool {
    let tidx = find_task_index(al.task_items, task_id);
    if tidx < 0 { return false; }
    let snap = al.task_items[tidx];
    al.task_items[tidx].status = LaneTaskStatus.Running;
    let tid = al.task_items[tidx].id;
    if al.has_selected_task && bytes_eq(al.selected_task_id, tid) {
        al.has_last_selected_task = true;
        al.last_selected_task = snap;
        al.has_selected_task = false;
        al.selected_task_id.resize(0);
    }
    push_event(al, AgentLanesEvent.TaskApproved { task_id: tid });
    let disp = if zh && snap.has_title_zh { snap.title_zh } else { snap.title };
    if zh {
        show_toast(al, str("已批准 · ", disp));
    } else {
        show_toast(al, str("Approved · ", disp));
    }
    true
}

fn approve_task(al: AgentLanes&, task_id: const u8[:]) -> bool {
    approve_task_internal(al, task_id, kui::ui_language() == kui::UiLanguage.Chinese)
}

fn reject_task_internal(al: AgentLanes&, task_id: const u8[:], run_now_ms: i64, zh: bool) -> bool {
    let tidx = find_task_index(al.task_items, task_id);
    if tidx < 0 { return false; }
    let snap = al.task_items[tidx];
    al.task_items[tidx].status = LaneTaskStatus.Failed;
    al.task_items[tidx].has_end_ms = true;
    al.task_items[tidx].end_ms = max(0, run_now_ms);
    let tid = al.task_items[tidx].id;
    if al.has_selected_task && bytes_eq(al.selected_task_id, tid) {
        al.has_last_selected_task = true;
        al.last_selected_task = snap;
        al.has_selected_task = false;
        al.selected_task_id.resize(0);
    }
    push_event(al, AgentLanesEvent.TaskRejected { task_id: tid });
    let disp = if zh && snap.has_title_zh { snap.title_zh } else { snap.title };
    if zh {
        show_toast(al, str("已拒绝 · ", disp));
    } else {
        show_toast(al, str("Rejected · ", disp));
    }
    true
}

fn reject_task(al: AgentLanes&, task_id: const u8[:], run_now_ms: i64) -> bool {
    reject_task_internal(al, task_id, run_now_ms, kui::ui_language() == kui::UiLanguage.Chinese)
}

fn toggle_select_task(al: AgentLanes&, task_id: const u8[:]) {
    let tidx = find_task_index(al.task_items, task_id);
    if tidx < 0 {
        if al.has_selected_task {
            al.has_selected_task = false;
            al.selected_task_id.resize(0);
            push_event(al, AgentLanesEvent.TaskSelected { has_task: false, task_id: [] });
        }
        return;
    }
    let snap = al.task_items[tidx];
    al.has_last_selected_task = true;
    al.last_selected_task = snap;
    if al.has_selected_task && bytes_eq(al.selected_task_id, snap.id) {
        al.has_selected_task = false;
        al.selected_task_id.resize(0);
        push_event(al, AgentLanesEvent.TaskSelected { has_task: false, task_id: [] });
    } else {
        al.has_selected_task = true;
        al.selected_task_id = snap.id;
        push_event(al, AgentLanesEvent.TaskSelected { has_task: true, task_id: snap.id });
    }
}

fn clear_selection(al: AgentLanes&) {
    if !al.has_selected_task { return; }
    let tidx = find_task_index(al.task_items, al.selected_task_id);
    if tidx >= 0 {
        al.has_last_selected_task = true;
        al.last_selected_task = al.task_items[tidx];
    }
    al.has_selected_task = false;
    al.selected_task_id.resize(0);
    push_event(al, AgentLanesEvent.TaskSelected { has_task: false, task_id: [] });
}

fn open_task_run(al: AgentLanes&, task_id: const u8[:], zh: bool) -> bool {
    let tidx = find_task_index(al.task_items, task_id);
    if tidx < 0 { return false; }
    let snap = al.task_items[tidx];
    al.has_last_selected_task = true;
    al.last_selected_task = snap;
    al.has_selected_task = false;
    al.selected_task_id.resize(0);
    push_event(al, AgentLanesEvent.OpenTask { task_id: snap.id });
    let disp = if zh && snap.has_title_zh { snap.title_zh } else { snap.title };
    if zh {
        show_toast(al, str("打开运行 · ", disp));
    } else {
        show_toast(al, str("Opened run · ", disp));
    }
    true
}

// --- Shared Visual, Shadow & Artwork Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn render_app_artwork_12(ui: kui_ui::Ui&, key: const u8[:], p: kui::ProPalette) -> kui_ui::El, bool {
    let art = kui::pro_app_artwork(key);
    if art.len > 0 {
        return kui_ui::svg_el(ui, art, 12.0, 24.0, p.ink).flex_none(), true;
    }
    let bm, has_bm = kui::infer_app_brand(key);
    if has_bm {
        return kui::brand_mark_el(ui, bm, 12.0, p.ink).flex_none(), true;
    }
    return kui_ui::div(ui), false;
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
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, hov);
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, hov);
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
    ui.nodes[btn.idx].style.stop_propagation = true;
    btn
}

fn build_pop_action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    with_check: bool,
    primary: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let rest_bg = if primary { p.primary } else { p.card };
    let hov_bg = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let rest_bdr = if primary { kgpui::transparent_black() } else { p.line_strong };
    let fg_c = if primary { p.on_primary } else { p.ink };

    var content = kui_ui::div(ui)
        .h(28.0)
        .px_pad(9.0)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if with_check {
        content = content.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, fg_c).flex_none());
    }
    content = content.child(
        kui_ui::text_el(ui, label)
            .text_size(12.5)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap(),
    );

    build_tactile_btn(ui, eid, label, 7.0, rest_bg, hov_bg, rest_bdr, rest_bdr, content, p, rm)
}

// --- Handoff Geometry & Dashed Cubic Spline Painter (1:1 Rust Parity) ---

struct HandoffSpec {
    u0: f32 = 0.0,
    row0: i64 = 0,
    u1: f32 = 0.0,
    row1: i64 = 0,
    is_live: bool = false,
    ho_spot: f32 = 0.0,
}

fn paint_dashed_cubic_handoff(
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    phase_offset: f32,
    col: kgpui::Hsla,
) {
    let steps: i64 = 36;
    let dx = max(18.0, abs(x1 - x0));
    let c1x = x0 + dx * 0.52;
    let c1y = y0;
    let c2x = x1 - dx * 0.52;
    let c2y = y1;

    var pts_x: f32[37] = [0.0; 37];
    var pts_y: f32[37] = [0.0; 37];
    var cum_len: f32[37] = [0.0; 37];
    var acc: f32 = 0.0;

    var i: i64 = 0;
    while i <= steps {
        let u = (i as f32) / steps;
        let inv = 1.0 - u;
        let bx = inv * inv * inv * x0
            + 3.0 * inv * inv * u * c1x
            + 3.0 * inv * u * u * c2x
            + u * u * u * x1;
        let by = inv * inv * inv * y0
            + 3.0 * inv * inv * u * c1y
            + 3.0 * inv * u * u * c2y
            + u * u * u * y1;
        if i > 0 {
            let ddx = bx - pts_x[i - 1];
            let ddy = by - pts_y[i - 1];
            acc += sqrt(ddx * ddx + ddy * ddy);
        }
        pts_x[i] = bx;
        pts_y[i] = by;
        cum_len[i] = acc;
        i += 1;
    }

    let dash_period: f32 = 6.5;
    var seg_i: i64 = 0;
    while seg_i < steps {
        let mid_d = (cum_len[seg_i] + cum_len[seg_i + 1]) * 0.5 - phase_offset * dash_period;
        let m = mid_d - (floor((mid_d / dash_period) as f64) as f32) * dash_period;
        if m <= dash_period * 0.52 {
            var pb = kui_ui::PathBuilder { .. };
            pb.move_to(kui_ui::point(pts_x[seg_i], pts_y[seg_i]));
            pb.line_to(kui_ui::point(pts_x[seg_i + 1], pts_y[seg_i + 1]));
            pb.stroke_into(dl, 1.25, col, true);
        }
        seg_i += 1;
    }
}

fn compute_handoffs(
    ui: kui_ui::Ui&,
    base: u64,
    agent_slice: const LaneAgent[:],
    task_slice: const LaneTask[:],
    win_start_ms: i64,
    now_ms: i64,
    span_f: f32,
    has_focus_task: bool,
    focus_task_id: const u8[:],
) -> HandoffSpec[..16] {
    var out: HandoffSpec[..16] = [];
    var ti: i64 = 0;
    while ti < task_slice.len {
        let src = task_slice[ti];
        if src.has_handoff_to {
            let r0 = find_agent_index(agent_slice, src.agent_id);
            let dst_idx = find_task_index(task_slice, src.handoff_to);
            if r0 >= 0 && dst_idx >= 0 {
                let dst = task_slice[dst_idx];
                let r1 = find_agent_index(agent_slice, dst.agent_id);
                if r1 >= 0 {
                    let t0_end = if src.has_end_ms { src.end_ms } else { now_ms };
                    if t0_end >= win_start_ms && dst.start_ms <= now_ms {
                        let u0 = kui_ui::clamp01(max(0, t0_end - win_start_ms) / span_f);
                        let u1 = kui_ui::clamp01(max(0, dst.start_ms - win_start_ms) / span_f);
                        let is_live_handoff = dst.status == LaneTaskStatus.Running
                            || dst.status == LaneTaskStatus.Waiting;
                        let ho_hot = has_focus_task
                            && (bytes_eq(focus_task_id, src.id) || bytes_eq(focus_task_id, dst.id));
                        let ho_spot = kui_ui::clamp01(kui::pro_spring_f32(
                            ui,
                            handoff_spot_eid(base, src.id, dst.id),
                            if ho_hot { 1.0 } else { 0.0 },
                            0.22,
                        ));
                        out.push(HandoffSpec {
                            u0: u0,
                            row0: r0,
                            u1: u1,
                            row1: r1,
                            is_live: is_live_handoff || ho_hot,
                            ho_spot: ho_spot,
                        });
                    }
                }
            }
        }
        ti += 1;
    }
    out
}

// --- Pre-Render Interaction Pass (Zero 1-Frame Stale Bugs!) ---

fn handle_interactions(
    al: AgentLanes&,
    ui: kui_ui::Ui&,
    base: u64,
    now_ms: i64,
    rm: bool,
    zh: bool,
) {
    var inner_handled = false;

    // 1. Popover actions (handled first when a popover is open).
    if al.has_selected_task {
        let sel_id = al.selected_task_id;
        if ui.was_clicked(pop_close_eid(base)) {
            inner_handled = true;
            clear_selection(al);
        } else if ui.was_clicked(pop_approve_eid(base, sel_id)) {
            inner_handled = true;
            approve_task_internal(al, sel_id, zh);
        } else if ui.was_clicked(pop_reject_eid(base, sel_id)) {
            inner_handled = true;
            reject_task_internal(al, sel_id, now_ms, zh);
        } else if ui.was_clicked(open_run_eid(base, sel_id)) {
            inner_handled = true;
            open_task_run(al, sel_id, zh);
        }
    }

    // 2. Inline task-block Approve / Reject buttons (distinct IDs from popover buttons!).
    if !inner_handled {
        var ti: i64 = 0;
        while ti < al.task_items.len {
            let tid = al.task_items[ti].id;
            if ui.was_clicked(inline_approve_eid(base, tid)) {
                inner_handled = true;
                approve_task_internal(al, tid, zh);
                break;
            }
            if ui.was_clicked(inline_reject_eid(base, tid)) {
                inner_handled = true;
                reject_task_internal(al, tid, now_ms, zh);
                break;
            }
            ti += 1;
        }
    }

    // 3. Task block click or keyboard Return/Space toggle (skipped if inline/popover button handled).
    if !inner_handled {
        var ti: i64 = 0;
        while ti < al.task_items.len {
            let tid = al.task_items[ti].id;
            if ui.was_clicked(task_blk_eid(base, tid)) {
                toggle_select_task(al, tid);
                break;
            }
            ti += 1;
        }
    }

    // 4. Native Escape key closes active task popover cleanly on the same frame.
    if ui.key_pressed_named("Escape") && al.has_selected_task {
        clear_selection(al);
    }

    // 5. Hover tracking for agent rows, task blocks (including inline buttons), and time-scrubber crosshair.
    al.has_hovered_agent = false;
    al.hovered_agent_id.resize(0);
    var ai: i64 = 0;
    while ai < al.agent_items.len {
        let aid = al.agent_items[ai].id;
        if ui.is_hovered(agent_row_eid(base, aid)) {
            al.has_hovered_agent = true;
            al.hovered_agent_id = aid;
            break;
        }
        ai += 1;
    }

    al.has_hovered_task = false;
    al.hovered_task_id.resize(0);
    var hti: i64 = 0;
    while hti < al.task_items.len {
        let tid = al.task_items[hti].id;
        if ui.is_hovered(task_blk_eid(base, tid))
            || ui.is_hovered(inline_approve_eid(base, tid))
            || ui.is_hovered(inline_reject_eid(base, tid))
        {
            al.has_hovered_task = true;
            al.hovered_task_id = tid;
            break;
        }
        hti += 1;
    }

    // Interactive hover time-scrubber crosshair across measured track bounds (suppressed when hovering an open popover).
    var over_popover = false;
    if al.has_selected_task {
        let sid = al.selected_task_id;
        let heid = ui.hovered_eid;
        if heid != 0 && (
            heid == ask_dialog_eid(base)
            || heid == sum_card_eid(base)
            || heid == pop_close_eid(base)
            || heid == pop_approve_eid(base, sid)
            || heid == pop_reject_eid(base, sid)
            || heid == open_run_eid(base, sid)
        ) {
            over_popover = true;
        }
    }
    let tb = ui.bounds_of(track_area_eid(base));
    if !over_popover && tb.size.width > 8.0 && tb.size.height > 4.0 && tb.contains(ui.mouse_pos) {
        let frac = kui_ui::clamp01((ui.mouse_pos.x - tb.origin.x) / tb.size.width);
        al.has_scrubber = true;
        al.scrubber_frac = frac;
        al.scrubber_slide.set(frac, rm);
    } else {
        al.has_scrubber = false;
    }
}

// --- Loop-Safe Extracted UI Builders (`libtcc -O2` safe) ---

fn build_header_bar(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    running_cnt: i64,
    waiting_cnt: i64,
    span_mins: i64,
    pulse_alpha: f32,
    run_fg: kgpui::Hsla,
    warn_fg: kgpui::Hsla,
    p: kui::ProPalette,
    zh: bool,
) -> kui_ui::El {
    let win_lbl = if zh {
        str("最近 ", span_mins, " 分钟")
    } else {
        str("Last ", span_mins, "m")
    };
    let run_word = kui::tr(ui, "running", "个运行中");
    let wait_word = kui::tr(ui, "needs you", "个待确认");

    let run_shown, run_dy = kui::pro_rolling_value(ui, run_cnt_eid(base), running_cnt);
    let run_int: i64 = floor(run_shown + 0.5) as i64;

    var counts_row = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(run_fg).flex_none())
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .top(run_dy)
                        .flex_none()
                        .child(
                            kui_ui::text_el(ui, str(run_int))
                                .text_size(12.0)
                                .font_medium()
                                .text_color(p.ink)
                                .whitespace_nowrap(),
                        ),
                )
                .child(
                    kui_ui::text_el(ui, run_word)
                        .text_size(12.0)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );

    if waiting_cnt > 0 {
        let wait_shown, wait_dy = kui::pro_rolling_value(ui, wait_cnt_eid(base), waiting_cnt);
        let wait_int: i64 = floor(wait_shown + 0.5) as i64;
        counts_row = counts_row.child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .size(6.0)
                        .rounded_full()
                        .bg(warn_fg.opacity(pulse_alpha))
                        .flex_none(),
                )
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .top(wait_dy)
                        .flex_none()
                        .child(
                            kui_ui::text_el(ui, str(wait_int))
                                .text_size(12.0)
                                .font_medium()
                                .text_color(warn_fg)
                                .whitespace_nowrap(),
                        ),
                )
                .child(
                    kui_ui::text_el(ui, wait_word)
                        .text_size(12.0)
                        .text_color(warn_fg)
                        .whitespace_nowrap(),
                ),
        );
    }

    kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .py_pad(13.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui_ui::svg_el(ui, SPARK_BAR_SVG, 15.0, 14.0, run_fg).flex_none())
        .child(
            kui_ui::text_el(ui, title_str)
                .text_size(13.0)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap()
                .flex_none(),
        )
        .child(counts_row)
        .child(
            kui_ui::div(ui)
                .h(21.0)
                .px_pad(8.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, win_lbl)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.text)
                        .whitespace_nowrap(),
                ),
        )
}

fn build_loading_card(
    ui: kui_ui::Ui&,
    base: u64,
    bar_header: kui_ui::El,
    elapsed_s: f32,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let raw_cycle = elapsed_s * 0.9;
    let phase: f32 = if rm { 0.5 } else { raw_cycle - (floor(raw_cycle as f64) as f32) };

    var skel = kui_ui::div(ui)
        .id_u64(loading_eid(base))
        .w_full()
        .p(16.0)
        .flex_col()
        .gap(10.0);
    var idx: i64 = 0;
    while idx < 4 {
        let ph = phase + idx * 0.1;
        let bar_max_w = 260.0 + idx * 40.0;
        let bar_wrap = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .max_w(bar_max_w)
            .overflow_hidden()
            .child(kui::pro_skeleton_bar_shimmer(ui, bar_max_w, 26.0, 6.0, ph).w_full());
        skel = skel.child(
            kui_ui::div(ui)
                .w_full()
                .h(36.0)
                .flex_row()
                .items_center()
                .gap(14.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 24.0, 24.0, 6.0, ph).flex_none())
                .child(kui::pro_skeleton_bar_shimmer(ui, 110.0, 12.0, 4.0, ph).flex_none())
                .child(bar_wrap),
        );
        idx += 1;
    }

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(800.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(bar_header)
        .child(skel);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading agent lanes", "正在加载智能体泳道"))
        .busy(true)
        .w_full()
        .flex_col()
        .items_center()
        .child(card)
}

fn build_empty_card(
    ui: kui_ui::Ui&,
    base: u64,
    bar_header: kui_ui::El,
    card_bg: kgpui::Hsla,
    card_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let empty_title = kui::tr(ui, "No active agent lanes", "暂无智能体泳道");
    let empty_desc = kui::tr(
        ui,
        "Add agents and live tasks to monitor parallel work, handoffs, and approvals.",
        "配置智能体与任务后，可在此实时检视多智能体并行执行、交接连线与待办审批。",
    );

    let empty_inner = kui_ui::div(ui)
        .id_u64(empty_eid(base))
        .w_full()
        .py_pad(40.0)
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
                .child(kui::pro_icon(ui, kui::ProIcon.Users, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, empty_title)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
                .text_center(),
        )
        .child(
            kui_ui::text_el(ui, empty_desc)
                .w_full()
                .max_w(360.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center(),
        );

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(800.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(bar_header)
        .child(empty_inner);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(empty_title)
        .w_full()
        .flex_col()
        .items_center()
        .child(card)
}

fn agent_task_flags(task_slice: const LaneTask[:], aid: const u8[:]) -> bool, bool {
    var has_run = false;
    var has_wait = false;
    var idx: i64 = 0;
    while idx < task_slice.len {
        if bytes_eq(task_slice[idx].agent_id, aid) {
            if task_slice[idx].status == LaneTaskStatus.Running { has_run = true; }
            if task_slice[idx].status == LaneTaskStatus.Waiting { has_wait = true; }
        }
        idx += 1;
    }
    return has_run, has_wait;
}

fn build_agents_col(
    ui: kui_ui::Ui&,
    base: u64,
    agent_slice: const LaneAgent[:],
    task_slice: const LaneTask[:],
    has_hovered_agent: bool,
    hovered_agent_id: const u8[:],
    has_focus_agent: bool,
    focus_agent_id: const u8[:],
    run_fg: kgpui::Hsla,
    warn_bg: kgpui::Hsla,
    warn_fg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var col = kui_ui::div(ui).w(AGENT_COL_W).flex_none().flex_col();
    var ai: i64 = 0;
    while ai < agent_slice.len {
        let ag = agent_slice[ai];
        let has_running, has_waiting = agent_task_flags(task_slice, ag.id);
        let is_faded = if has_hovered_agent {
            !bytes_eq(hovered_agent_id, ag.id)
        } else if has_focus_agent {
            !bytes_eq(focus_agent_id, ag.id)
        } else {
            false
        };
        let ag_alpha = kui_ui::clampf(
            kui::pro_spring_f32(
                ui,
                agent_spot_eid(base, ag.id),
                if is_faded { 0.44 } else { 1.0 },
                0.22,
            ),
            0.2,
            1.0,
        );

        let avatar_seed = lane_agent_avatar_seed(ag);
        var avatar_el = if ag.has_avatar && !lane_brand_is_model(ag.avatar) {
            kui::pro_app_tile(ui, ag.avatar, 24.0)
        } else {
            var av = kui::agent_avatar(ui, avatar_seed, 24.0, run_fg, has_running);
            if !p.dark {
                av = av.shadow(kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 1.0), 2.0, 0.0));
            }
            av
        };

        let disp_name = ag.display_name(ui);
        var name_row = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .min_w_0()
            .child(
                kui_ui::text_el(ui, disp_name)
                    .text_size(13.0)
                    .line_height(18.0)
                    .font_medium()
                    .text_color(p.ink)
                    .truncate(),
            );

        if has_waiting {
            name_row = name_row.child(
                kui_ui::div(ui)
                    .h(16.0)
                    .px_pad(5.0)
                    .ml(5.0)
                    .flex_none()
                    .rounded(4.0)
                    .bg(warn_bg)
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待确认"))
                            .text_size(10.5)
                            .font_medium()
                            .text_color(warn_fg)
                            .whitespace_nowrap(),
                    ),
            );
        } else if !has_running {
            name_row = name_row.child(
                kui_ui::div(ui)
                    .h(16.0)
                    .px_pad(5.0)
                    .ml(5.0)
                    .flex_none()
                    .rounded(4.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Idle", "空闲"))
                            .text_size(10.5)
                            .font_medium()
                            .text_color(p.muted)
                            .whitespace_nowrap(),
                    ),
            );
        }

        var meta_col = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_col()
            .child(name_row);
        if ag.has_model {
            meta_col = meta_col.child(
                kui_ui::text_el(ui, ag.model)
                    .text_size(11.5)
                    .line_height(15.0)
                    .text_color(p.muted)
                    .truncate(),
            );
        }

        col = col.child(
            kui_ui::div(ui)
                .id_u64(agent_row_eid(base, ag.id))
                .w_full()
                .h(LANE_H)
                .pl(14.0)
                .pr(8.0)
                .opacity(ag_alpha)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(avatar_el)
                .child(meta_col),
        );
        ai += 1;
    }
    col
}

fn build_top_ticks(
    ui: kui_ui::Ui&,
    base: u64,
    tw: f32,
    span_ms: i64,
    scrub_x: f32,
    scrub_alpha: f32,
    card_bg: kgpui::Hsla,
    run_bg: kgpui::Hsla,
    run_fg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let span_mins = max(1, span_ms / 60000);
    var top_ticks = kui_ui::div(ui).w_full().h(20.0).relative();
    var step: i64 = 1;
    while step < 6 {
        let mins_ago = ((6 - step) * span_mins) / 6;
        let frac = step / 6.0;
        let lx = frac * tw - 14.0;
        top_ticks = top_ticks.child(
            kui_ui::div(ui)
                .absolute()
                .left(lx)
                .top(2.0)
                .child(
                    kui_ui::text_el(ui, str("−", mins_ago, "m"))
                        .text_size(11.0)
                        .line_height(14.0)
                        .text_color(p.faint)
                        .whitespace_nowrap(),
                ),
        );
        step += 1;
    }

    top_ticks = top_ticks.child(
        kui_ui::div(ui)
            .absolute()
            .right(0.0)
            .top(2.0)
            .h(15.0)
            .px_pad(5.0)
            .rounded(4.0)
            .bg(run_bg)
            .flex_row()
            .items_center()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "now", "此刻"))
                    .text_size(10.5)
                    .font_medium()
                    .text_color(run_fg)
                    .whitespace_nowrap(),
            ),
    );

    if scrub_alpha > 0.01 {
        let scrub_mins = floor((1.0 - scrub_x) * (span_ms / 60000.0) + 0.5) as i64;
        let scrub_txt = if scrub_mins <= 0 {
            str(kui::tr(ui, "now", "此刻"))
        } else {
            str("−", scrub_mins, "m")
        };
        let sx = kui_ui::clampf(scrub_x, 0.04, 0.90) * tw - 16.0;
        top_ticks = top_ticks.child(
            kui_ui::div(ui)
                .id_u64(scrub_pill_eid(base))
                .absolute()
                .left(sx)
                .top(1.0)
                .h(16.0)
                .px_pad(5.0)
                .rounded(4.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line_strong)
                .opacity(scrub_alpha)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, scrub_txt)
                        .text_size(10.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                ),
        );
    }

    top_ticks
}

fn build_track_canvas(
    ui: kui_ui::Ui&,
    tw: f32,
    track_h: f32,
    num_lanes: i64,
    handoff_slice: const HandoffSpec[:],
    scrub_x: f32,
    scrub_alpha: f32,
    flow_phase: f32,
    grid_line_c: kgpui::Hsla,
    scrub_line_c: kgpui::Hsla,
    run_edge: kgpui::Hsla,
    run_fg: kgpui::Hsla,
    rail_c: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    if tw > 4.0 && track_h > 4.0 {
        // Horizontal lane dividers (`1..=num_lanes`)
        var r: i64 = 1;
        while r <= num_lanes {
            let ly = r * LANE_H;
            var pb = kui_ui::PathBuilder { .. };
            pb.move_to(kui_ui::point(0.0, ly));
            pb.line_to(kui_ui::point(tw, ly));
            pb.stroke_into(dl, 1.0, grid_line_c, true);
            r += 1;
        }

        // Vertical dashed time ticks (`1/6 .. 5/6`)
        var step: i64 = 1;
        while step < 6 {
            let tx = (step / 6.0) * tw;
            var y0: f32 = 0.0;
            while y0 < track_h {
                let y1 = min(track_h, y0 + 2.5);
                var pb = kui_ui::PathBuilder { .. };
                pb.move_to(kui_ui::point(tx, y0));
                pb.line_to(kui_ui::point(tx, y1));
                pb.stroke_into(dl, 1.0, grid_line_c, true);
                y0 += 5.5;
            }
            step += 1;
        }

        // Smooth `Slide::snappy` hover time-scrubber crosshair
        if scrub_alpha > 0.01 {
            let sx = scrub_x * tw;
            var spb = kui_ui::PathBuilder { .. };
            spb.move_to(kui_ui::point(sx, 0.0));
            spb.line_to(kui_ui::point(sx, track_h));
            spb.stroke_into(dl, 1.0, scrub_line_c.opacity(scrub_line_c.a * scrub_alpha), true);
        }

        // Right-edge `now` cursor line
        var now_pb = kui_ui::PathBuilder { .. };
        now_pb.move_to(kui_ui::point(tw - 0.75, 0.0));
        now_pb.line_to(kui_ui::point(tw - 0.75, track_h));
        now_pb.stroke_into(dl, 1.5, run_edge, true);

        // Inter-lane curved dashed handoff splines
        var hi: i64 = 0;
        while hi < handoff_slice.len {
            let ho = handoff_slice[hi];
            let x0 = ho.u0 * tw;
            let y0 = ho.row0 * LANE_H + LANE_H * 0.5;
            let x1 = max(x0 + 4.0, ho.u1 * tw);
            let y1 = ho.row1 * LANE_H + LANE_H * 0.5;
            let base_hc = if ho.is_live { run_edge } else { rail_c };
            let hc = kui::pro_mix_color(base_hc, run_fg, ho.ho_spot);
            paint_dashed_cubic_handoff(
                dl,
                x0,
                y0,
                x1,
                y1,
                if ho.is_live { flow_phase } else { 0.0 },
                hc,
            );
            hi += 1;
        }
    }

    kui_ui::div(ui)
        .absolute()
        .inset_0()
        .overflow_hidden()
        .child(kui_ui::canvas_el(ui, tw, track_h, dl.vertices))
}

fn build_tools_row(
    ui: kui_ui::Ui&,
    tool_slice: const LaneToolKey[:],
    p: kui::ProPalette,
) -> kui_ui::El, i64 {
    var row = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
    var count: i64 = 0;
    var ki: i64 = 0;
    while ki < tool_slice.len && ki < MAX_TOOLS {
        let mark, ok = render_app_artwork_12(ui, tool_slice[ki].key, p);
        if ok {
            row = row.child(mark);
            count += 1;
        }
        ki += 1;
    }
    return row, count;
}

fn task_is_connected(
    task_slice: const LaneTask[:],
    task: const LaneTask&,
    has_focus_task: bool,
    focus_task_id: const u8[:],
) -> bool {
    if !has_focus_task { return false; }
    if bytes_eq(focus_task_id, task.id) { return true; }
    if task.has_handoff_to && bytes_eq(task.handoff_to, focus_task_id) { return true; }
    var oi: i64 = 0;
    while oi < task_slice.len {
        let other = task_slice[oi];
        if bytes_eq(other.id, focus_task_id) && other.has_handoff_to && bytes_eq(other.handoff_to, task.id) {
            return true;
        }
        oi += 1;
    }
    false
}

fn build_task_blocks(
    ui: kui_ui::Ui&,
    track_in: kui_ui::El,
    base: u64,
    agent_slice: const LaneAgent[:],
    task_slice: const LaneTask[:],
    tw: f32,
    win_start_ms: i64,
    now_ms: i64,
    span_f: f32,
    has_hovered_task: bool,
    hovered_task_id: const u8[:],
    has_selected_task: bool,
    selected_task_id: const u8[:],
    has_hovered_agent: bool,
    hovered_agent_id: const u8[:],
    has_focus_task: bool,
    focus_task_id: const u8[:],
    pulse_alpha: f32,
    card_bg: kgpui::Hsla,
    done_bg: kgpui::Hsla,
    run_bg: kgpui::Hsla,
    run_fg: kgpui::Hsla,
    run_edge: kgpui::Hsla,
    warn_bg: kgpui::Hsla,
    warn_fg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var track = track_in;
    var ti: i64 = 0;
    while ti < task_slice.len {
        let task = task_slice[ti];
        let lane_idx = find_agent_index(agent_slice, task.agent_id);
        let t_end = if task.has_end_ms { task.end_ms } else { now_ms };
        if lane_idx >= 0 && t_end > win_start_ms && task.start_ms < now_ms {
            let clamped_start = max(task.start_ms, win_start_ms);
            let clamped_end = min(t_end, now_ms);
            let raw_left = kui_ui::clampf((clamped_start - win_start_ms) / span_f, 0.0, 0.98);
            let raw_width = kui_ui::clampf(max(0, clamped_end - clamped_start) / span_f, 0.015, 1.0 - raw_left);

            let left_frac = kui_ui::clampf(
                kui::pro_spring_f32(ui, task_left_eid(base, task.id), raw_left, 0.26),
                0.0,
                0.98,
            );
            let width_frac = kui_ui::clampf(
                kui::pro_spring_f32(ui, task_width_eid(base, task.id), raw_width, 0.26),
                0.015,
                1.0 - left_frac,
            );

            let lx = left_frac * tw;
            let bw = max(14.0, width_frac * tw);

            let blk_bg = match task.status {
                Done => done_bg,
                Running => run_bg,
                Waiting => warn_bg,
                Failed => p.red_soft,
            };
            let blk_fg = match task.status {
                Done => p.text,
                Running => run_fg,
                Waiting => warn_fg,
                Failed => p.red_ink,
            };

            let is_selected = has_selected_task && bytes_eq(selected_task_id, task.id);
            let is_hot = (has_hovered_task && bytes_eq(hovered_task_id, task.id)) || is_selected;
            let is_connected = task_is_connected(task_slice, task, has_focus_task, focus_task_id);
            let is_faded = if has_hovered_agent {
                !bytes_eq(hovered_agent_id, task.agent_id)
            } else if has_focus_task {
                !is_connected
            } else {
                false
            };

            let blk_alpha = kui_ui::clampf(
                kui::pro_spring_f32(
                    ui,
                    task_alpha_eid(base, task.id),
                    if is_faded { 0.42 } else { 1.0 },
                    0.20,
                ),
                0.15,
                1.0,
            );
            let hot_amt = kui_ui::clamp01(
                kui::pro_spring_f32(
                    ui,
                    task_hot_eid(base, task.id),
                    if is_hot { 1.0 } else { 0.0 },
                    0.18,
                ),
            );

            let is_waiting = task.status == LaneTaskStatus.Waiting;
            let is_done = task.status == LaneTaskStatus.Done;
            let is_running = task.status == LaneTaskStatus.Running;
            let show_inline_actions = is_waiting && width_frac >= 0.30 && bw >= 170.0;
            let blk_border_c = kui::pro_mix_color(kgpui::transparent_black(), run_edge, hot_amt);
            let title_txt = task.display_title(ui);

            var blk = kui_ui::div(ui)
                .id_u64(task_blk_eid(base, task.id))
                .role(kgpui::Role.Button)
                .aria_label(title_txt)
                .selected(is_selected)
                .expanded(is_selected)
                .tab_index(0)
                .absolute()
                .top(lane_idx * LANE_H + BLOCK_TOP - 0.8 * hot_amt)
                .left(lx)
                .w(bw)
                .h(BLOCK_H + 1.6 * hot_amt)
                .px_pad(7.0)
                .rounded(6.0)
                .overflow_hidden()
                .opacity(blk_alpha)
                .bg(blk_bg)
                .flex_row()
                .items_center()
                .gap(4.0)
                .cursor_pointer()
                .focus_ring(p.focus);

            if is_running {
                ui.nodes[blk.idx].style.border_widths = kgpui::BorderWidths {
                    top: 1.0,
                    right: 2.0,
                    bottom: 1.0,
                    left: 1.0,
                };
                blk = blk.border_color(run_edge);
            } else if hot_amt > 0.01 {
                blk = blk.border_1().border_color(blk_border_c);
            }

            if is_done {
                blk = blk.child(kui::pro_check_draw(ui, task_chk_eid(base, task.id), true, 12.0, false, p.green_ink));
            }
            if task.tools.len > 0 {
                let tools_row, tool_cnt = build_tools_row(ui, task.tools, p);
                if tool_cnt > 0 {
                    blk = blk.child(tools_row);
                }
            }

            blk = blk.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .child(
                        kui_ui::text_el(ui, title_txt)
                            .text_size(11.5)
                            .font_medium()
                            .text_color(blk_fg)
                            .truncate(),
                    ),
            );

            if show_inline_actions {
                let rej_btn = build_tactile_btn(
                    ui,
                    inline_reject_eid(base, task.id),
                    kui::tr(ui, "Reject task", "拒绝任务"),
                    4.0,
                    card_bg,
                    p.hover,
                    p.line_strong,
                    p.line_strong,
                    kui_ui::div(ui)
                        .h(20.0)
                        .px_pad(6.0)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝"))
                                .text_size(11.0)
                                .font_medium()
                                .text_color(p.ink)
                                .whitespace_nowrap(),
                        ),
                    p,
                    rm,
                );
                let app_btn = build_tactile_btn(
                    ui,
                    inline_approve_eid(base, task.id),
                    kui::tr(ui, "Approve task", "批准任务"),
                    4.0,
                    p.primary,
                    p.primary.opacity(0.88),
                    p.primary,
                    p.primary.opacity(0.88),
                    kui_ui::div(ui)
                        .h(20.0)
                        .px_pad(7.0)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准"))
                                .text_size(11.0)
                                .font_medium()
                                .text_color(p.on_primary)
                                .whitespace_nowrap(),
                        ),
                    p,
                    rm,
                );
                let ctrl_wrap = kui_ui::div(ui)
                    .pl(6.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(rej_btn)
                    .child(app_btn);
                ui.nodes[ctrl_wrap.idx].style.stop_propagation = true;
                blk = blk.child(ctrl_wrap);
            } else if is_waiting {
                blk = blk.child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .px_pad(5.0)
                        .flex_none()
                        .rounded(4.0)
                        .bg(card_bg)
                        .opacity(pulse_alpha)
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待确认"))
                                .text_size(10.5)
                                .font_medium()
                                .text_color(warn_fg)
                                .whitespace_nowrap(),
                        ),
                );
            }

            track = track.child(blk);
        }
        ti += 1;
    }
    track
}

fn build_summary_bullets(ui: kui_ui::Ui&, bullet_slice: const LaneSummaryLine[:]) -> kui_ui::El {
    var col = kui_ui::div(ui).w_full().flex_col().gap(3.0);
    var bi: i64 = 0;
    while bi < bullet_slice.len {
        let line = bullet_slice[bi].text;
        if line.len > 0 {
            col = col.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_start()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .mt(6.0)
                            .size(3.5)
                            .flex_none()
                            .rounded_full()
                            .bg(kgpui::hsla(0.0, 0.0, 1.0, 0.50)),
                    )
                    .child(
                        kui_ui::text_el(ui, line)
                            .flex_1()
                            .min_w_0()
                            .text_size(11.5)
                            .line_height(16.0)
                            .text_color(kgpui::hsla(0.0, 0.0, 1.0, 0.84)),
                    ),
            );
        }
        bi += 1;
    }
    col
}

fn build_popover(
    ui: kui_ui::Ui&,
    base: u64,
    sel_task: const LaneTask&,
    pop_is_open: bool,
    selected_lane_idx: i64,
    agent_label: const u8[:],
    now_ms: i64,
    tw: f32,
    track_h: f32,
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El, bool {
    let is_wait = sel_task.status == LaneTaskStatus.Waiting;
    let ask_amt = kui::pro_phase(ui, ask_pop_eid(base), pop_is_open && is_wait, 0.20, 0.15);
    let sum_amt = kui::pro_phase(ui, sum_pop_eid(base), pop_is_open && !is_wait, 0.20, 0.15);
    let st_title = sel_task.display_title(ui);

    if is_wait {
        if !pop_is_open && ask_amt <= 0.005 {
            return kui_ui::div(ui), false;
        }
        let ask_raw, has_ask = sel_task.display_ask(ui);
        let ask_txt: const u8[:] = if has_ask {
            ask_raw
        } else {
            kui::tr(ui, "Approve this step?", "确认批准此操作？")
        };
        let place_above = selected_lane_idx >= 2;
        let top_y: f32 = if place_above {
            max(4.0, selected_lane_idx * LANE_H - 96.0)
        } else {
            (selected_lane_idx + 1) * LANE_H - 4.0
        };
        let pop_w = min(284.0, max(196.0, tw + AGENT_COL_W - 24.0));
        let close_btn = kui_ui::div(ui)
            .id_u64(pop_close_eid(base))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Close", "关闭"))
            .tab_index(0)
            .size(20.0)
            .flex_none()
            .rounded(5.0)
            .hover_bg(p.hover)
            .cursor_pointer()
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.5, p.muted));
        ui.nodes[close_btn.idx].style.stop_propagation = true;

        let btn_rej = build_pop_action_btn(
            ui,
            pop_reject_eid(base, sel_task.id),
            kui::tr(ui, "Reject", "拒绝"),
            false,
            false,
            p,
            rm,
        );
        let btn_app = build_pop_action_btn(
            ui,
            pop_approve_eid(base, sel_task.id),
            kui::tr(ui, "Approve", "批准"),
            true,
            true,
            p,
            rm,
        );

        let card = kui_ui::div(ui)
            .id_u64(ask_dialog_eid(base))
            .role(kgpui::Role.Dialog)
            .aria_label(st_title)
            .w(pop_w)
            .p(12.0)
            .rounded(10.0)
            .bg(card_bg)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(4.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(6.0)
                    .child(
                        kui_ui::text_el(ui, st_title)
                            .flex_1()
                            .min_w_0()
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.strong)
                            .truncate(),
                    )
                    .child(close_btn),
            )
            .child(
                kui_ui::text_el(ui, ask_txt)
                    .w_full()
                    .text_size(12.0)
                    .line_height(17.0)
                    .text_color(p.text),
            )
            .child(
                kui_ui::div(ui)
                    .mt(6.0)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_end()
                    .gap(6.0)
                    .child(btn_rej)
                    .child(btn_app),
            );
        ui.nodes[card.idx].style.stop_propagation = true;

        let dy: f32 = if rm { 0.0 } else { 5.0 * (1.0 - ask_amt) };
        let wrap = kui_ui::div(ui)
            .absolute()
            .right(8.0)
            .top(top_y + dy)
            .opacity(ask_amt)
            .overlay()
            .child(card);
        return wrap, true;
    }

    // Summary popover for Done / Running / Failed tasks
    if !pop_is_open && sum_amt <= 0.005 {
        return kui_ui::div(ui), false;
    }

    let end_v = if sel_task.has_end_ms { sel_task.end_ms } else { now_ms };
    let dur_mins = max(1, max(0, end_v - sel_task.start_ms) / 60000);
    let sub_lbl = if agent_label.len > 0 {
        str(agent_label, " · ", dur_mins, "m")
    } else {
        str(dur_mins, "m")
    };
    let open_lbl = kui::tr(ui, "Open run", "打开运行记录");
    let tip_bg = kui_ui::rgb(if p.dark { 0x27272b } else { 0x18181b });
    let top_y = kui_ui::clampf(
        (selected_lane_idx + 1) * LANE_H - 4.0,
        4.0,
        max(4.0, track_h - 68.0),
    );
    let pop_w = min(248.0, max(188.0, tw + AGENT_COL_W - 32.0));

    let close_btn = kui_ui::div(ui)
        .id_u64(pop_close_eid(base))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Close", "关闭"))
        .tab_index(0)
        .size(18.0)
        .flex_none()
        .rounded(4.0)
        .hover_bg(kgpui::hsla(0.0, 0.0, 1.0, 0.10))
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, kgpui::hsla(0.0, 0.0, 1.0, 0.72)));
    ui.nodes[close_btn.idx].style.stop_propagation = true;

    let open_btn = kui_ui::div(ui)
        .id_u64(open_run_eid(base, sel_task.id))
        .role(kgpui::Role.Button)
        .aria_label(open_lbl)
        .tab_index(0)
        .mt(2.0)
        .flex_row()
        .items_center()
        .gap(4.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, open_lbl)
                .text_size(11.5)
                .font_medium()
                .text_color(kui_ui::rgb(0x82bcff))
                .whitespace_nowrap(),
        )
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 11.5, kui_ui::rgb(0x82bcff)).flex_none());
    ui.nodes[open_btn.idx].style.stop_propagation = true;

    var card = kui_ui::div(ui)
        .id_u64(sum_card_eid(base))
        .role(kgpui::Role.Dialog)
        .aria_label(st_title)
        .w(pop_w)
        .max_w(248.0)
        .px_pad(10.0)
        .py_pad(8.0)
        .rounded(8.0)
        .bg(tip_bg)
        .shadow_md()
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(
                    kui_ui::text_el(ui, sub_lbl)
                        .text_size(11.0)
                        .text_color(kgpui::hsla(0.0, 0.0, 1.0, 0.55))
                        .whitespace_nowrap(),
                )
                .child(close_btn),
        )
        .child(
            kui_ui::text_el(ui, st_title)
                .text_size(12.5)
                .font_medium()
                .text_color(kui_ui::rgb(0xffffff)),
        );

    if sel_task.summary.len > 0 {
        card = card.child(build_summary_bullets(ui, sel_task.summary));
    }
    card = card.child(open_btn);
    ui.nodes[card.idx].style.stop_propagation = true;

    let dy: f32 = if rm { 0.0 } else { 5.0 * (1.0 - sum_amt) };
    let wrap = kui_ui::div(ui)
        .absolute()
        .right(16.0)
        .top(top_y + dy)
        .opacity(sum_amt)
        .overlay()
        .child(card);
    return wrap, true;
}

// --- Main Render Entry Point ---

fn render(al: AgentLanes&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(al.id_str());

    let now_ms = al.current_now_ms(rm);
    let elapsed_s = max(0.0, (kui_ui::now_secs() - al.started_at) as f32);

    // Process all interactions BEFORE computing header counts, lanes, handoffs, and popovers!
    if !al.loading && !al.empty && al.agent_items.len > 0 {
        handle_interactions(al, ui, base, now_ms, rm, zh);
    }

    let running_cnt, waiting_cnt = al.active_counts();
    if ((al.live && (running_cnt > 0 || waiting_cnt > 0)) || al.loading) && !rm {
        ui.request_animation_frame();
    }

    // Palette tokens matching `agent_lanes.rs:585-625`
    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1f } else { 0xffffff });
    let card_border = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.10)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.065)
    };
    let run_bg = if p.dark {
        kui_ui::rgb(0x0077ff).opacity(58.0 / 255.0)
    } else {
        kui_ui::rgb(0x008ff5).opacity(25.0 / 255.0)
    };
    let run_fg = if p.dark {
        kui_ui::rgb(0x4fb0fe)
    } else {
        kui_ui::rgb(0x006dcb).opacity(242.0 / 255.0)
    };
    let run_edge = if p.dark {
        kui_ui::rgb(0x4fb0fe).opacity(0.62)
    } else {
        kui_ui::rgb(0x0060e2).opacity(128.0 / 255.0)
    };
    let warn_bg = if p.dark {
        kui_ui::rgb(0xfb6a00).opacity(40.0 / 255.0)
    } else {
        kui_ui::rgb(0xff9c00).opacity(41.0 / 255.0)
    };
    let warn_fg = p.amber_ink;
    let done_bg = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.065)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.05)
    };
    let rail_c = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.22)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.16)
    };

    let pulse_alpha: f32 = if rm {
        1.0
    } else {
        (0.55 + 0.45 * abs(cos(((elapsed_s / 1.6) as f64) * TAU))) as f32
    };
    let raw_flow = elapsed_s / 0.90;
    let flow_phase: f32 = if rm {
        0.0
    } else {
        raw_flow - (floor(raw_flow as f64) as f32)
    };

    let title_str: const u8[:] = if al.has_custom_title {
        al.title_buf
    } else {
        kui::tr(ui, "Agents", "智能体泳道")
    };
    let span_mins = max(1, al.span_ms / 60000);

    let bar_header = build_header_bar(
        ui,
        base,
        title_str,
        running_cnt,
        waiting_cnt,
        span_mins,
        pulse_alpha,
        run_fg,
        warn_fg,
        p,
        zh,
    );

    if al.loading {
        return build_loading_card(ui, base, bar_header, elapsed_s, card_bg, card_border, p, rm);
    }

    if al.empty || al.agent_items.len == 0 {
        return build_empty_card(ui, base, bar_header, card_bg, card_border, p);
    }

    // Measure responsive track width without any minimum-width overflow on narrow viewports.
    let tb = ui.bounds_of(track_area_eid(base));
    let cb = ui.bounds_of(card_eid(base));
    let vp_changed = al.last_vp_w > 1.0 && abs(al.last_vp_w - ui.viewport_w) > 1.0;
    al.last_vp_w = ui.viewport_w;
    let est_card_w: f32 = if cb.size.width > 20.0 && !vp_changed {
        cb.size.width
    } else if ui.viewport_w > 20.0 {
        min(800.0, ui.viewport_w)
    } else {
        800.0
    };
    let est_tw = max(80.0, est_card_w - AGENT_COL_W - 18.0);
    let tw: f32 = if tb.size.width > 20.0 && !vp_changed {
        tb.size.width
    } else {
        est_tw
    };

    let span_f: f32 = max(60000, al.span_ms);
    let win_start_ms: i64 = max(0, now_ms - al.span_ms);

    let has_focus_task = al.has_hovered_task || al.has_selected_task;
    let focus_task_id: const u8[:] = if al.has_hovered_task {
        al.hovered_task_id
    } else if al.has_selected_task {
        al.selected_task_id
    } else {
        ""
    };

    var has_focus_agent = false;
    var focus_agent_id: u8[..32] = [];
    if has_focus_task {
        let f_idx = find_task_index(al.task_items, focus_task_id);
        if f_idx >= 0 {
            has_focus_agent = true;
            focus_agent_id = al.task_items[f_idx].agent_id;
        }
    }

    let agents_col = build_agents_col(
        ui,
        base,
        al.agent_items,
        al.task_items,
        al.has_hovered_agent,
        al.hovered_agent_id,
        has_focus_agent,
        focus_agent_id,
        run_fg,
        warn_bg,
        warn_fg,
        p,
    );

    let handoffs = compute_handoffs(
        ui,
        base,
        al.agent_items,
        al.task_items,
        win_start_ms,
        now_ms,
        span_f,
        has_focus_task,
        focus_task_id,
    );

    let raw_scrub_x, scrub_moving = al.scrubber_slide.value(rm);
    if scrub_moving { ui.request_animation_frame(); }
    let scrub_x = kui_ui::clamp01(raw_scrub_x);
    let scrub_alpha = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        scrub_alpha_eid(base),
        if al.has_scrubber { 1.0 } else { 0.0 },
        0.18,
    ));

    let num_lanes = al.agent_items.len;
    let track_h: f32 = num_lanes * LANE_H;

    let track_canvas = build_track_canvas(
        ui,
        tw,
        track_h,
        num_lanes,
        handoffs,
        scrub_x,
        scrub_alpha,
        flow_phase,
        p.line,
        p.ink.opacity(0.32),
        run_edge,
        run_fg,
        rail_c,
    );

    let top_ticks = build_top_ticks(
        ui,
        base,
        tw,
        al.span_ms,
        scrub_x,
        scrub_alpha,
        card_bg,
        run_bg,
        run_fg,
        p,
    );

    var track_box = kui_ui::div(ui)
        .id_u64(track_area_eid(base))
        .w_full()
        .h(track_h)
        .relative()
        .child(track_canvas);

    track_box = build_task_blocks(
        ui,
        track_box,
        base,
        al.agent_items,
        al.task_items,
        tw,
        win_start_ms,
        now_ms,
        span_f,
        al.has_hovered_task,
        al.hovered_task_id,
        al.has_selected_task,
        al.selected_task_id,
        al.has_hovered_agent,
        al.hovered_agent_id,
        has_focus_task,
        focus_task_id,
        pulse_alpha,
        card_bg,
        done_bg,
        run_bg,
        run_fg,
        run_edge,
        warn_bg,
        warn_fg,
        p,
        rm,
    );

    // Click-to-inspect popover (`ask` decision card for `Waiting`, dark summary card for other states)
    var has_snapshot = false;
    var snapshot = LaneTask {};
    var pop_is_open = false;
    if al.has_selected_task {
        let s_idx = find_task_index(al.task_items, al.selected_task_id);
        if s_idx >= 0 {
            has_snapshot = true;
            snapshot = al.task_items[s_idx];
            pop_is_open = true;
        }
    }
    if !has_snapshot && al.has_last_selected_task {
        has_snapshot = true;
        snapshot = al.last_selected_task;
    }

    var right_col = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .pr(16.0)
        .relative()
        .flex_col()
        .child(top_ticks)
        .child(track_box);

    if has_snapshot {
        let sel_lane_raw = find_agent_index(al.agent_items, snapshot.agent_id);
        let sel_lane_idx = if sel_lane_raw >= 0 { sel_lane_raw } else { 0 };
        let ag_lbl: const u8[:] = if sel_lane_raw >= 0 {
            al.agent_items[sel_lane_raw].display_name(ui)
        } else {
            ""
        };
        let pop_el, show_pop = build_popover(
            ui,
            base,
            snapshot,
            pop_is_open,
            sel_lane_idx,
            ag_lbl,
            now_ms,
            tw,
            track_h,
            card_bg,
            p,
            rm,
        );
        if show_pop {
            right_col = right_col.child(pop_el);
        }
    }

    let body = kui_ui::div(ui)
        .w_full()
        .pt(6.0)
        .pb(12.0)
        .flex_row()
        .items_end()
        .child(agents_col)
        .child(right_col);

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(800.0)
        .rounded(10.0)
        .bg(card_bg)
        .border_1()
        .border_color(card_border)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(bar_header)
        .child(body);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card);

    if al.toast_msg.len > 0 && al.toast_timer.started >= 0.0 {
        root = root.child(kui::pro_timed_toast(ui, toast_eid(base), al.toast_timer, al.toast_msg).overlay());
    }

    root
}

// --- Session-Isolated Preview Demo (`previews[16]` + `kui_ui::begin_demo`) ---

var previews: AgentLanes[16] = [AgentLanes {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-lanes"); }
    buf48(str("agent-lanes-", slot))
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
