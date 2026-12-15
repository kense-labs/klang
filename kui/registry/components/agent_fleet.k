// AgentFleet — Side-by-side fleet of parallel lead agents whose sub-agent trees unfold to the right.
// 1:1 source-level, visual, bounds-measured connector, motion, and keyboard parity port of upstream KUI:
//   - registry/src/components/agent_fleet.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_fleet;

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

const MAX_NODES: i64 = 40;
const MAX_SUBTREE_NODES: i64 = 12;
const MAX_STEPS_PER_AGENT: i64 = 6;
const MAX_TOOLS_PER_AGENT: i64 = 6;
const MAX_EVENTS: i64 = 16;
const MAX_EDGES: i64 = 24;
const WIDE_BREAKPOINT: f32 = 650.0;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_fleet:slot0",  "demo:agent_fleet:slot1",
    "demo:agent_fleet:slot2",  "demo:agent_fleet:slot3",
    "demo:agent_fleet:slot4",  "demo:agent_fleet:slot5",
    "demo:agent_fleet:slot6",  "demo:agent_fleet:slot7",
    "demo:agent_fleet:slot8",  "demo:agent_fleet:slot9",
    "demo:agent_fleet:slot10", "demo:agent_fleet:slot11",
    "demo:agent_fleet:slot12", "demo:agent_fleet:slot13",
    "demo:agent_fleet:slot14", "demo:agent_fleet:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_fleet.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn root_eid(base: u64) -> u64 { base }
fn stage_eid(base: u64) -> u64 { eid_key(base, "fleet-stage") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "fleet-loading") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "fleet-empty") }
fn fleet_cost_eid(base: u64) -> u64 { eid_key(base, "fleet-cost") }
fn open_branch_eid(base: u64) -> u64 { eid_key(base, "open-branch") }
fn any_spot_eid(base: u64) -> u64 { eid_key(base, "f-any-spot") }
fn sr_fleet_eid(base: u64) -> u64 { eid_key(base, "sr-fleet") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "fleet-toast") }

fn lead_card_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("lead-", agent_id)) }
fn lead_dim_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("ldim-", agent_id)) }
fn lprog_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("lprog-", agent_id)) }
fn pie_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("pie-", agent_id)) }
fn lsum_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("lsum-", agent_id)) }
fn lcost_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("lcost-", agent_id)) }

fn mob_branch_phase_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("mob-branch-ph-", agent_id)) }
fn mob_branch_box_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("mob-branch-", agent_id)) }

fn sub_card_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("sub-", agent_id)) }
fn sprog_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("sprog-", agent_id)) }
fn scost_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("scost-", agent_id)) }
fn sub_pop_phase_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("sub-pop-ph-", agent_id)) }
fn sub_pop_box_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("sub-pop-", agent_id)) }
fn drawer_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("drawer-", agent_id)) }

fn rej_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("rej-", agent_id)) }
fn app_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("app-", agent_id)) }
fn dis_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("dis-", agent_id)) }
fn ret_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("ret-", agent_id)) }
fn drw_cnt_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("drw-cnt-", agent_id)) }
fn drw_bar_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("drw-bar-", agent_id)) }
fn st_chk_eid(base: u64, agent_id: const u8[:], idx: i64) -> u64 { eid_key(base, str("st-chk-", agent_id, "-", idx)) }
fn st_shim_eid(base: u64, agent_id: const u8[:], idx: i64) -> u64 { eid_key(base, str("st-shim-", agent_id, "-", idx)) }

fn f_done_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("f-done-", agent_id)) }
fn f_stlbl_eid(base: u64, agent_id: const u8[:]) -> u64 { eid_key(base, str("f-stlbl-", agent_id)) }
fn edge_spot_eid(base: u64, from_id: const u8[:], to_id: const u8[:]) -> u64 {
    eid_key(base, str("f-edge-", from_id, "-", to_id))
}

// --- UTF-8 Buffer, Byte & Formatting Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf16(src: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = utf8_clip(src, 16);
    if n > 0 { out.append(src[0..n]); }
    out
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

fn buf144(src: const u8[:]) -> u8[..144] {
    var out: u8[..144] = [];
    let n = utf8_clip(src, 144);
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

fn safe_cost(v: f64) -> f64 {
    if is_finite(v as f32) && v >= 0.0 { return v; }
    0.0
}

fn format_usd_2(value: f64) -> u8[..32] {
    var out: u8[..32] = [];
    let v = safe_cost(value);
    let cents: i64 = floor(v * 100.0 + 0.5) as i64;
    let dollars = cents / 100;
    let rem = cents % 100;
    out.append(str("$", dollars, "."));
    if rem < 10 { out.push('0'); }
    out.append(str(rem));
    out
}

fn format_duration_secs(secs: u64) -> u8[..32] {
    var out: u8[..32] = [];
    let mins = secs / 60;
    let rem = secs % 60;
    if mins >= 60 {
        let hrs = mins / 60;
        let m = mins % 60;
        out.append(str(hrs, "h "));
        if m < 10 { out.push('0'); }
        out.append(str(m, "m"));
    } else {
        out.append(str(mins, "m "));
        if rem < 10 { out.push('0'); }
        out.append(str(rem, "s"));
    }
    out
}

// --- Public API Types (1:1 Rust Parity with agent_fleet.rs) ---

// Execution status of a lead agent, sub-agent, or task step inside `AgentFleet`.
enum FleetStatus {
    Queued,
    Running,
    Waiting,
    Done,
    Failed,
    Stopped,
}

fn status_is_terminal(s: FleetStatus) -> bool {
    match s {
        Done => true,
        Failed => true,
        Stopped => true,
        _ => false,
    }
}

fn status_is_muted(s: FleetStatus) -> bool {
    match s {
        Queued => true,
        Stopped => true,
        _ => false,
    }
}

fn status_label(ui: const kui_ui::Ui&, s: FleetStatus) -> const u8[:] {
    match s {
        Queued => kui::tr(ui, "Queued", "排队中"),
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
    }
}

// Individual work step inside a sub-agent's task breakdown in `AgentFleet`.
struct FleetStep {
    title: u8[..64] = [],
    status: FleetStatus = FleetStatus.Done,
    has_tool: bool = false,
    tool: u8[..24] = [],
    has_took: bool = false,
    took: u8[..16] = [],
}

// Construct a completed `FleetStep` with `title`, optional `tool`, and `took` duration.
fn step_done(title: const u8[:], tool: const u8[:] = "", took: const u8[:] = "") -> FleetStep {
    FleetStep {
        title: buf64(title),
        status: FleetStatus.Done,
        has_tool: tool.len > 0,
        tool: buf24(tool),
        has_took: took.len > 0,
        took: buf16(took),
    }
}

// Construct a `FleetStep` with an explicit `FleetStatus`.
fn step_with_status(title: const u8[:], status: FleetStatus, tool: const u8[:] = "") -> FleetStep {
    FleetStep {
        title: buf64(title),
        status: status,
        has_tool: tool.len > 0,
        tool: buf24(tool),
        has_took: false,
        took: [],
    }
}

// Single agent record stored inside a `FleetAgent` subtree or `AgentFleet` node arena.
struct FleetNode {
    id: u8[..32] = [],
    name: u8[..48] = [],
    model: u8[..32] = [],
    task: u8[..96] = [],
    status: FleetStatus = FleetStatus.Running,
    tools: u8[..24][..6] = [],
    cost: f64 = 0.15,
    elapsed_secs: u64 = 240,
    steps: FleetStep[..6] = [],
    has_ask: bool = false,
    ask: u8[..144] = [],
    has_error: bool = false,
    error: u8[..144] = [],
    parent_idx: i64 = -1,
}

// Lead orchestrator or nested sub-agent tree specification in `AgentFleet`.
// `nodes[0]` is this agent (`parent_idx == -1`); descendants reference their parent within `nodes`.
struct FleetAgent {
    nodes: FleetNode[..12] = [],
}

// Construct a `FleetAgent` with `id`, `name`, `task`, and `status`.
fn agent_new(
    id: const u8[:],
    name: const u8[:],
    task: const u8[:],
    status: FleetStatus,
) -> FleetAgent {
    var out = FleetAgent {};
    out.nodes.push(FleetNode {
        id: buf32(id),
        name: buf48(name),
        model: [],
        task: buf96(task),
        status: status,
        tools: [],
        cost: 0.15,
        elapsed_secs: 240,
        steps: [],
        has_ask: false,
        ask: [],
        has_error: false,
        error: [],
        parent_idx: -1,
    });
    out
}

// Set the model label displayed beneath `name`.
fn with_model(ag: FleetAgent, model: const u8[:]) -> FleetAgent {
    var out = ag;
    if out.nodes.len > 0 {
        out.nodes[0].model = buf32(model);
    }
    out
}

// Attach overlapping tool tiles shown ahead of `task` (dynamic slice, up to MAX_TOOLS_PER_AGENT).
fn with_tools(ag: FleetAgent, tools: const u8[:][:]) -> FleetAgent {
    var out = ag;
    if out.nodes.len > 0 {
        out.nodes[0].tools.resize(0);
        var idx: i64 = 0;
        while idx < tools.len && idx < MAX_TOOLS_PER_AGENT {
            if tools[idx].len > 0 {
                out.nodes[0].tools.push(buf24(tools[idx]));
            }
            idx += 1;
        }
    }
    out
}

// Set this agent's own USD spend and elapsed seconds.
fn with_usage(ag: FleetAgent, cost: f64, elapsed_secs: u64) -> FleetAgent {
    var out = ag;
    if out.nodes.len > 0 {
        out.nodes[0].cost = safe_cost(cost);
        out.nodes[0].elapsed_secs = elapsed_secs;
    }
    out
}

// Attach task breakdown steps inspectable on click.
fn with_steps(ag: FleetAgent, steps: const FleetStep[:]) -> FleetAgent {
    var out = ag;
    if out.nodes.len > 0 {
        out.nodes[0].steps.resize(0);
        var idx: i64 = 0;
        while idx < steps.len && idx < MAX_STEPS_PER_AGENT {
            out.nodes[0].steps.push(steps[idx]);
            idx += 1;
        }
    }
    out
}

// Set the approval prompt shown when `status == FleetStatus.Waiting`.
fn with_ask(ag: FleetAgent, ask: const u8[:]) -> FleetAgent {
    var out = ag;
    if out.nodes.len > 0 {
        out.nodes[0].has_ask = ask.len > 0;
        out.nodes[0].ask = buf144(ask);
    }
    out
}

// Set the failure detail shown when `status == FleetStatus.Failed`.
fn with_error(ag: FleetAgent, err: const u8[:]) -> FleetAgent {
    var out = ag;
    if out.nodes.len > 0 {
        out.nodes[0].has_error = err.len > 0;
        out.nodes[0].error = buf144(err);
    }
    out
}

// Attach child sub-agents (and their nested descendants) below this agent.
fn with_children(ag: FleetAgent, children: const FleetAgent[:]) -> FleetAgent {
    var out = ag;
    if out.nodes.len == 0 { return out; }
    out.nodes.resize(1);
    var ci: i64 = 0;
    while ci < children.len {
        let ch = children[ci];
        let base_off = out.nodes.len;
        var ni: i64 = 0;
        while ni < ch.nodes.len && out.nodes.len < MAX_SUBTREE_NODES {
            var nd = ch.nodes[ni];
            if nd.parent_idx < 0 {
                nd.parent_idx = 0;
            } else {
                nd.parent_idx = base_off + nd.parent_idx;
            }
            out.nodes.push(nd);
            ni += 1;
        }
        ci += 1;
    }
    out
}

// Sum own spend plus every descendant's spend across a `FleetAgent` tree.
fn branch_cost(ag: const FleetAgent&) -> f64 {
    var sum: f64 = 0.0;
    var idx: i64 = 0;
    while idx < ag.nodes.len {
        sum += safe_cost(ag.nodes[idx].cost);
        idx += 1;
    }
    sum
}

// Count this agent plus every descendant in a `FleetAgent` tree.
fn count_fleet_all(ag: const FleetAgent&) -> i64 {
    ag.nodes.len
}

// Resolution decision for a waiting or failed sub-agent in `AgentFleet`.
enum FleetResolveAction {
    Approve,
    Reject,
    Retry,
    Dismiss,
}

// Typed events emitted by `AgentFleet`.
enum AgentFleetEvent {
    OpenChanged { has_open: bool, open_id: u8[..32] },
    SubAgentSelected { agent_id: u8[..32] },
    Resolved { agent_id: u8[..32], action: FleetResolveAction },
}

// Recorded live connector segment geometry (in stage-local pixels) painted on the last wide frame.
struct FleetConnectorGeom {
    from_id: u8[..32] = [],
    to_id: u8[..32] = [],
    horizontal_bridge: bool = true,
    x0: f32 = 0.0,
    y0: f32 = 0.0,
    x1: f32 = 0.0,
    y1: f32 = 0.0,
}

struct ConnectorEdgeSpec {
    from_idx: i64 = -1,
    to_idx: i64 = -1,
    horizontal_bridge: bool = true,
    is_muted: bool = false,
    spot: f32 = 0.0,
}

struct AnchorDot {
    x: f32 = 0.0,
    y: f32 = 0.0,
    spot: f32 = 0.0,
}

// --- Localization & Avatar Seed Helpers (1:1 with agent_fleet.rs) ---

fn tr_fleet_name_zh(zh: bool, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if !zh {
        if id == "launch" { return "Launch lead"; }
        if id == "support" { return "Support lead"; }
        if id == "release" { return "Release manager"; }
        if id == "analyst" { return "Market analyst"; }
        if id == "l-research" { return "Researcher"; }
        if id == "l-writer" { return "Writer"; }
        if id == "l-coder" { return "Coder"; }
        if id == "l-qa" { return "QA verifier"; }
        if id == "s-triage" { return "Triage bot"; }
        if id == "s-billing" { return "Billing responder"; }
        if id == "s-repro" { return "Bug reproducer"; }
        if id == "s-router" { return "Escalation router"; }
        if id == "r-notes" { return "Changelog writer"; }
        if id == "r-ios" { return "iOS build runner"; }
        if id == "r-tf" { return "TestFlight uploader"; }
        if id == "m-prices" { return "Pricing tracker"; }
        if id == "m-changes" { return "Changelog reader"; }
        if id == "m-deck" { return "Deck synthesizer"; }
        return fallback;
    }
    if id == "launch" { return "发布负责人"; }
    if id == "support" { return "工单负责人"; }
    if id == "release" { return "发版管理员"; }
    if id == "analyst" { return "市场分析师"; }
    if id == "l-research" { return "竞品调研员"; }
    if id == "l-writer" { return "文案撰写员"; }
    if id == "l-coder" { return "前端编码员"; }
    if id == "l-qa" { return "视觉验收员"; }
    if id == "s-triage" { return "工单分拣器"; }
    if id == "s-billing" { return "账单回复员"; }
    if id == "s-repro" { return "故障复现员"; }
    if id == "s-router" { return "升级路由员"; }
    if id == "r-notes" { return "变更日志撰写"; }
    if id == "r-ios" { return "iOS 构建器"; }
    if id == "r-tf" { return "TestFlight 上传"; }
    if id == "m-prices" { return "价格追踪员"; }
    if id == "m-changes" { return "动态抓取员"; }
    if id == "m-deck" { return "周报合成器"; }
    fallback
}

fn tr_fleet_task(ui: const kui_ui::Ui&, en: const u8[:]) -> const u8[:] {
    if en == "Launch the new pricing page by Friday" {
        return kui::tr(ui, "Launch the new pricing page by Friday", "周五前上线新版定价页面");
    }
    if en == "Answer the 48 open tickets in the queue" {
        return kui::tr(ui, "Answer the 48 open tickets in the queue", "回复队列中 48 张待处理工单");
    }
    if en == "Ship version 2.4 to the App Store" {
        return kui::tr(ui, "Ship version 2.4 to the App Store", "将 2.4 版本提交至 App Store");
    }
    if en == "Write the weekly competitor report" {
        return kui::tr(ui, "Write the weekly competitor report", "撰写本周竞品动态分析报告");
    }
    if en == "Compare five competitors" {
        return kui::tr(ui, "Compare five competitors", "对比五家竞品定价方案");
    }
    if en == "Write the plan copy" {
        return kui::tr(ui, "Write the plan copy", "撰写套餐卡片与主标题文案");
    }
    if en == "Build billing toggle & tiers" {
        return kui::tr(ui, "Build billing toggle & tiers", "构建计费周期切换与档位表");
    }
    if en == "Verify mobile Safari & dark mode" {
        return kui::tr(ui, "Verify mobile Safari & dark mode", "验收移动端与深色模式表现");
    }
    en
}

fn fleet_avatar_seed(model: const u8[:], name: const u8[:], id: const u8[:]) -> const u8[:] {
    if kui::contains_ci(model, "claude") || kui::contains_ci(model, "opus")
        || kui::contains_ci(model, "sonnet") || kui::contains_ci(model, "haiku") {
        return "claude";
    }
    if kui::contains_ci(model, "gpt") || kui::contains_ci(model, "openai") || kui::contains_ci(model, "codex") {
        return "gpt";
    }
    if kui::contains_ci(model, "gemini") { return "gemini"; }
    if kui::contains_ci(model, "deepseek") { return "deepseek"; }
    if kui::contains_ci(model, "mistral") { return "mistral"; }
    if kui::contains_ci(model, "qwen") { return "qwen"; }
    if kui::contains_ci(name, "claude") || kui::contains_ci(id, "claude")
        || kui::contains_ci(name, "writer") || kui::contains_ci(id, "writer")
        || kui::contains_ci(name, "research") || kui::contains_ci(id, "research")
        || kui::contains_ci(name, "billing") || kui::contains_ci(id, "billing")
        || kui::contains_ci(name, "notes") || kui::contains_ci(id, "notes")
        || kui::contains_ci(name, "change") || kui::contains_ci(id, "change")
        || kui::contains_ci(name, "launch") || kui::contains_ci(id, "launch")
        || kui::contains_ci(name, "support") || kui::contains_ci(id, "support") {
        return "claude";
    }
    if kui::contains_ci(name, "gemini") || kui::contains_ci(id, "gemini")
        || kui::contains_ci(name, "qa") || kui::contains_ci(id, "qa")
        || kui::contains_ci(name, "triage") || kui::contains_ci(id, "triage")
        || kui::contains_ci(name, "router") || kui::contains_ci(id, "router")
        || kui::contains_ci(name, "analyst") || kui::contains_ci(id, "analyst")
        || kui::contains_ci(name, "price") || kui::contains_ci(id, "price")
        || kui::contains_ci(name, "deck") || kui::contains_ci(id, "deck") {
        return "gemini";
    }
    if kui::contains_ci(name, "deepseek") || kui::contains_ci(id, "deepseek") { return "deepseek"; }
    if kui::contains_ci(name, "mistral") || kui::contains_ci(id, "mistral") { return "mistral"; }
    if kui::contains_ci(name, "qwen") || kui::contains_ci(id, "qwen") { return "qwen"; }
    "gpt"
}

// --- Default Fleet Data (4 leads, 14 sub-agents, $4.03 rolled-up cost) ---

fn default_fleet_agents() -> FleetAgent[..8] {
    var out: FleetAgent[..8] = [];

    // 0: Launch lead ($0.42 + $0.31 + $0.42 + $0.48 + $0.12 = $1.75)
    let qa_steps: FleetStep[2] = [
        step_done("Desktop 1440px contrast audit", "", "1m 48s"),
        step_with_status("iPhone 390px viewport sweep", FleetStatus.Running),
    ];
    let coder_children: FleetAgent[1] = [
        agent_new("l-qa", "QA verifier", "Verify mobile Safari & dark mode", FleetStatus.Running)
            .with_usage(0.12, 255)
            .with_steps(qa_steps),
    ];
    let research_steps: FleetStep[3] = [
        step_done("Scrape competitor tier tables", "Globe", "2m 10s"),
        step_done("Normalize annual billing discounts", "", "1m 55s"),
        step_done("Publish matrix to shared doc", "Notion", "2m 55s"),
    ];
    let writer_steps: FleetStep[3] = [
        step_done("Draft Pro & Enterprise card bullets", "", "3m 40s"),
        step_done("Check Kense tone & terminology guide", "", "1m 20s"),
        step_with_status("Await headline sign-off", FleetStatus.Waiting),
    ];
    let coder_steps: FleetStep[3] = [
        step_done("Scaffold responsive tier grid", "GitHub", "4m 12s"),
        step_with_status("Wire live Stripe price IDs", FleetStatus.Running, "Stripe"),
        step_with_status("Run visual regression suite", FleetStatus.Queued),
    ];
    let launch_tools: (const u8[:])[3] = ["Figma", "Slack", "GitHub"];
    let launch_children: FleetAgent[3] = [
        agent_new("l-research", "Researcher", "Compare five competitors", FleetStatus.Done)
            .with_usage(0.31, 420)
            .with_steps(research_steps),
        agent_new("l-writer", "Writer", "Write the plan copy", FleetStatus.Waiting)
            .with_usage(0.42, 723)
            .with_ask("Approve hero headline \"Simple pricing that scales with every team\" before staging publish?")
            .with_steps(writer_steps),
        agent_new("l-coder", "Coder", "Build billing toggle & tiers", FleetStatus.Running)
            .with_usage(0.48, 680)
            .with_steps(coder_steps)
            .with_children(coder_children),
    ];
    out.push(
        agent_new("launch", "Launch lead", "Launch the new pricing page by Friday", FleetStatus.Running)
            .with_model("Opus 5.5")
            .with_tools(launch_tools)
            .with_usage(0.42, 843)
            .with_children(launch_children)
    );

    // 1: Support lead ($0.12 + $0.18 + $0.29 + $0.24 + $0.04 = $0.87)
    let triage_steps: FleetStep[2] = [
        step_done("Classify 48 open threads", "", "2m 05s"),
        step_done("Tag enterprise priority accounts", "", "1m 05s"),
    ];
    let billing_steps: FleetStep[2] = [
        step_done("Verify Stripe invoice webhooks", "Stripe", "3m 10s"),
        step_with_status("Drafting 14 customer replies", FleetStatus.Running),
    ];
    let repro_steps: FleetStep[1] = [
        step_with_status("Replay SAML assertion trace", FleetStatus.Running),
    ];
    let support_tools: (const u8[:])[2] = ["Slack", "Notion"];
    let support_children: FleetAgent[4] = [
        agent_new("s-triage", "Triage bot", "Cluster tickets by topic & SLA", FleetStatus.Done)
            .with_usage(0.18, 310)
            .with_steps(triage_steps),
        agent_new("s-billing", "Billing responder", "Draft invoice & refund replies", FleetStatus.Running)
            .with_usage(0.29, 640)
            .with_steps(billing_steps),
        agent_new("s-repro", "Bug reproducer", "Reproduce SSO callback timeout", FleetStatus.Running)
            .with_usage(0.24, 590)
            .with_steps(repro_steps),
        agent_new("s-router", "Escalation router", "Notify on-call engineer for P1s", FleetStatus.Queued)
            .with_usage(0.04, 0),
    ];
    out.push(
        agent_new("support", "Support lead", "Answer the 48 open tickets in the queue", FleetStatus.Running)
            .with_model("Sonnet 5.5")
            .with_tools(support_tools)
            .with_usage(0.12, 1563)
            .with_children(support_children)
    );

    // 2: Release manager ($0.18 + $0.14 + $0.22 + $0.05 = $0.59)
    let notes_steps: FleetStep[1] = [
        step_done("Summarize customer-facing fixes", "", "3m 50s"),
    ];
    let ios_steps: FleetStep[2] = [
        step_done("Compile Release arm64 targets", "", "9m 40s"),
        step_with_status("CodeSign release archive", FleetStatus.Failed),
    ];
    let release_tools: (const u8[:])[2] = ["GitHub", "Linear"];
    let release_children: FleetAgent[3] = [
        agent_new("r-notes", "Changelog writer", "Compile 34 merged PRs into notes", FleetStatus.Done)
            .with_usage(0.14, 380)
            .with_steps(notes_steps),
        agent_new("r-ios", "iOS build runner", "Archive & sign release ipa", FleetStatus.Failed)
            .with_usage(0.22, 810)
            .with_error("Provisioning profile expired for com.kense.app.release (exit code 65).")
            .with_steps(ios_steps),
        agent_new("r-tf", "TestFlight uploader", "Upload signed build to App Store Connect", FleetStatus.Stopped)
            .with_usage(0.05, 45),
    ];
    out.push(
        agent_new("release", "Release manager", "Ship version 2.4 to the App Store", FleetStatus.Running)
            .with_model("GPT-6 Sol")
            .with_tools(release_tools)
            .with_usage(0.18, 2283)
            .with_children(release_children)
    );

    // 3: Market analyst ($0.15 + $0.24 + $0.21 + $0.22 = $0.82)
    let prices_steps: FleetStep[1] = [
        step_done("Compare 12 tracked SKUs", "", "6m 20s"),
    ];
    let changes_steps: FleetStep[1] = [
        step_done("Extract 9 product launches", "", "7m 10s"),
    ];
    let deck_steps: FleetStep[1] = [
        step_done("Share weekly digest to Slack", "", "4m 05s"),
    ];
    let analyst_tools: (const u8[:])[2] = ["Google Drive", "Stripe"];
    let analyst_children: FleetAgent[3] = [
        agent_new("m-prices", "Pricing tracker", "Diff public pricing changes", FleetStatus.Done)
            .with_usage(0.24, 780)
            .with_steps(prices_steps),
        agent_new("m-changes", "Changelog reader", "Summarize shipped competitor features", FleetStatus.Done)
            .with_usage(0.21, 840)
            .with_steps(changes_steps),
        agent_new("m-deck", "Deck synthesizer", "Publish executive summary brief", FleetStatus.Done)
            .with_usage(0.22, 900)
            .with_steps(deck_steps),
    ];
    out.push(
        agent_new("analyst", "Market analyst", "Write the weekly competitor report", FleetStatus.Done)
            .with_model("Gemini 3.8 Pro")
            .with_tools(analyst_tools)
            .with_usage(0.15, 2520)
            .with_children(analyst_children)
    );

    out
}

// --- Main AgentFleet State Struct ---

struct AgentFleet {
    id_buf: u8[..64] = [],
    has_custom_title: bool = false,
    title_buf: u8[..96] = [],
    nodes: FleetNode[..40] = [],
    custom_data: bool = false,
    has_open_lead: bool = false,
    open_lead_id: u8[..32] = [],
    has_open_sub: bool = false,
    open_sub_id: u8[..32] = [],
    focused_lead_idx: i64 = 0,
    has_hovered_lead: bool = false,
    hovered_lead_id: u8[..32] = [],
    has_hovered_sub: bool = false,
    hovered_sub_id: u8[..32] = [],
    branch_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    branch_clock_pending: bool = true,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    loading: bool = false,
    empty: bool = false,
    boot_secs: f64 = -1.0,
    measured_width: f32 = 780.0,
    last_vp_w: f32 = 0.0,
    bounds_dirty: bool = true,
    last_wide: bool = true,
    last_bounds_sig: f32 = 0.0,
    painted_edges: FleetConnectorGeom[..24] = [],
    event_log: AgentFleetEvent[..16] = [],
}

fn id_str(f: const AgentFleet&) -> const u8[:] {
    if f.id_buf.len > 0 { return f.id_buf; }
    "agent-fleet"
}

fn push_event(f: AgentFleet&, ev: AgentFleetEvent) {
    if f.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < f.event_log.len {
            f.event_log[idx] = f.event_log[idx + 1];
            idx += 1;
        }
        f.event_log.resize(MAX_EVENTS - 1);
    }
    f.event_log.push(ev);
}

fn show_toast(f: AgentFleet&, msg: const u8[:]) {
    f.toast_msg = buf96(msg);
    f.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn append_fleet_trees(nodes: FleetNode[..40]&, agents: const FleetAgent[:]) {
    nodes.resize(0);
    var ai: i64 = 0;
    while ai < agents.len {
        let tree = agents[ai];
        let base_off = nodes.len;
        var ni: i64 = 0;
        while ni < tree.nodes.len && nodes.len < MAX_NODES {
            var nd = tree.nodes[ni];
            if nd.parent_idx >= 0 {
                nd.parent_idx = base_off + nd.parent_idx;
            }
            nodes.push(nd);
            ni += 1;
        }
        ai += 1;
    }
}

fn is_descendant_of(nodes: const FleetNode[:], idx: i64, ancestor: i64) -> bool {
    var cur = nodes[idx].parent_idx;
    var hops: i64 = 0;
    while cur >= 0 && cur < nodes.len && hops < 16 {
        if cur == ancestor { return true; }
        cur = nodes[cur].parent_idx;
        hops += 1;
    }
    false
}

fn find_lead_node_idx(nodes: const FleetNode[:], lead_id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < nodes.len {
        if nodes[idx].parent_idx < 0 && bytes_eq(nodes[idx].id, lead_id) {
            return idx;
        }
        idx += 1;
    }
    -1
}

fn find_lead_ordinal(nodes: const FleetNode[:], lead_id: const u8[:]) -> i64 {
    var ord: i64 = 0;
    var idx: i64 = 0;
    while idx < nodes.len {
        if nodes[idx].parent_idx < 0 {
            if bytes_eq(nodes[idx].id, lead_id) { return ord; }
            ord += 1;
        }
        idx += 1;
    }
    -1
}

fn lead_idx_by_ordinal(nodes: const FleetNode[:], target_ord: i64) -> i64 {
    var ord: i64 = 0;
    var idx: i64 = 0;
    while idx < nodes.len {
        if nodes[idx].parent_idx < 0 {
            if ord == target_ord { return idx; }
            ord += 1;
        }
        idx += 1;
    }
    -1
}

fn count_leads(nodes: const FleetNode[:]) -> i64 {
    var total: i64 = 0;
    var idx: i64 = 0;
    while idx < nodes.len {
        if nodes[idx].parent_idx < 0 { total += 1; }
        idx += 1;
    }
    total
}

fn subtree_cost(nodes: const FleetNode[:], root_idx: i64) -> f64 {
    if root_idx < 0 || root_idx >= nodes.len { return 0.0; }
    var sum = safe_cost(nodes[root_idx].cost);
    var idx: i64 = 0;
    while idx < nodes.len {
        if is_descendant_of(nodes, idx, root_idx) {
            sum += safe_cost(nodes[idx].cost);
        }
        idx += 1;
    }
    sum
}

fn has_any_children(nodes: const FleetNode[:], parent_idx: i64) -> bool {
    var idx: i64 = 0;
    while idx < nodes.len {
        if nodes[idx].parent_idx == parent_idx { return true; }
        idx += 1;
    }
    false
}

fn any_running_node(nodes: const FleetNode[:]) -> bool {
    var idx: i64 = 0;
    while idx < nodes.len {
        if nodes[idx].status == FleetStatus.Running { return true; }
        idx += 1;
    }
    false
}

// --- Public Constructor, Builders & Domain Methods (1:1 Rust Parity) ---

// Create a live `AgentFleet` with four parallel lead agents and `"launch"` unfolded.
fn new(id: const u8[:] = "agent-fleet") -> AgentFleet {
    let clean_id = if id.len > 0 { id } else { "agent-fleet" };
    var out = AgentFleet {
        id_buf: buf64(clean_id),
        boot_secs: -1.0,
        measured_width: 780.0,
        branch_clock_pending: true,
        bounds_dirty: true,
        last_wide: true,
        ..
    };
    let defaults = default_fleet_agents();
    append_fleet_trees(out.nodes, defaults);
    if out.nodes.len > 0 && out.nodes[0].parent_idx < 0 {
        out.has_open_lead = true;
        out.open_lead_id = out.nodes[0].id;
    }
    out
}

// Override the fleet header title (defaults to `"Fleet"` / `"智能体舰队"`).
fn with_title(f: AgentFleet, title: const u8[:]) -> AgentFleet {
    var out = f;
    out.has_custom_title = title.len > 0;
    out.title_buf = buf96(title);
    out
}

// Replace the fleet with custom lead `FleetAgent` trees.
fn with_agents(f: AgentFleet, agents: const FleetAgent[:]) -> AgentFleet {
    var out = f;
    out.custom_data = true;
    out.has_open_sub = false;
    out.open_sub_id.resize(0);
    out.bounds_dirty = true;
    if agents.len == 0 {
        out.nodes.resize(0);
        out.has_open_lead = false;
        out.open_lead_id.resize(0);
        out.focused_lead_idx = 0;
        out.empty = true;
        return out;
    }
    append_fleet_trees(out.nodes, agents);
    out.empty = false;
    if out.has_open_lead && find_lead_node_idx(out.nodes, out.open_lead_id) >= 0 {
        let ord = find_lead_ordinal(out.nodes, out.open_lead_id);
        out.focused_lead_idx = if ord >= 0 { ord } else { 0 };
    } else {
        let first_idx = lead_idx_by_ordinal(out.nodes, 0);
        if first_idx >= 0 {
            out.has_open_lead = true;
            out.open_lead_id = out.nodes[first_idx].id;
        } else {
            out.has_open_lead = false;
            out.open_lead_id.resize(0);
        }
        out.focused_lead_idx = 0;
    }
    out
}

// Set which lead agent starts unfolded (`""` folds all lead agents).
fn with_default_open(f: AgentFleet, open_id: const u8[:]) -> AgentFleet {
    var out = f;
    out.bounds_dirty = true;
    if open_id.len > 0 && find_lead_node_idx(out.nodes, open_id) >= 0 {
        out.has_open_lead = true;
        out.open_lead_id = buf32(open_id);
        let ord = find_lead_ordinal(out.nodes, open_id);
        if ord >= 0 { out.focused_lead_idx = ord; }
    } else {
        out.has_open_lead = false;
        out.open_lead_id.resize(0);
    }
    out
}

// Render skeleton placeholders when `loading` is `true`.
fn with_loading(f: AgentFleet, loading: bool) -> AgentFleet {
    var out = f;
    out.loading = loading;
    out.bounds_dirty = true;
    out
}

// Force the empty state when `empty` is `true`.
fn with_empty(f: AgentFleet, empty: bool) -> AgentFleet {
    var out = f;
    out.empty = empty;
    out.bounds_dirty = true;
    out
}

// Return the currently unfolded lead agent identifier `(id, has_open)`.
fn open_id(f: const AgentFleet&) -> const u8[:], bool {
    if f.has_open_lead {
        return f.open_lead_id, true;
    }
    return "", false;
}

// Return the currently inspected sub-agent identifier `(id, has_open)`.
fn open_sub_id(f: const AgentFleet&) -> const u8[:], bool {
    if f.has_open_sub {
        return f.open_sub_id, true;
    }
    return "", false;
}

// Compute the total rolled-up USD spend across the entire fleet.
fn total_fleet_cost(f: const AgentFleet&) -> f64 {
    var sum: f64 = 0.0;
    var idx: i64 = 0;
    while idx < f.nodes.len {
        sum += safe_cost(f.nodes[idx].cost);
        idx += 1;
    }
    sum
}

// Compute the rolled-up USD spend for any agent branch by `id`.
fn branch_cost_by_id(f: const AgentFleet&, id: const u8[:]) -> f64 {
    let idx = f.find_agent(id);
    if idx < 0 { return 0.0; }
    subtree_cost(f.nodes, idx)
}

// Find an agent's index in `f.nodes` by `id` (or `-1` if absent).
fn find_agent(f: const AgentFleet&, id: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < f.nodes.len {
        if bytes_eq(f.nodes[idx].id, id) { return idx; }
        idx += 1;
    }
    -1
}

fn lead_count(f: const AgentFleet&) -> i64 {
    count_leads(f.nodes)
}

fn sub_count(f: const AgentFleet&) -> i64 {
    let total = f.nodes.len;
    let leads = count_leads(f.nodes);
    max(0, total - leads)
}

fn is_loading(f: const AgentFleet&) -> bool {
    f.loading
}

fn is_empty(f: const AgentFleet&) -> bool {
    f.empty || count_leads(f.nodes) == 0
}

fn events(f: const AgentFleet&) -> const AgentFleetEvent[:] {
    f.event_log
}

fn clear_events(f: AgentFleet&) {
    f.event_log.resize(0);
}

// Open a specific lead agent's tree (or pass `""` to fold all trees).
fn set_open(f: AgentFleet&, next_id: const u8[:]) {
    let valid = next_id.len > 0 && find_lead_node_idx(f.nodes, next_id) >= 0;
    if valid && f.has_open_lead && bytes_eq(f.open_lead_id, next_id) {
        return;
    }
    if !valid && !f.has_open_lead {
        return;
    }
    if valid {
        f.has_open_lead = true;
        f.open_lead_id = buf32(next_id);
    } else {
        f.has_open_lead = false;
        f.open_lead_id.resize(0);
    }
    f.has_open_sub = false;
    f.open_sub_id.resize(0);
    f.has_hovered_sub = false;
    f.hovered_sub_id.resize(0);
    f.branch_clock_pending = true;
    f.bounds_dirty = true;
    push_event(f, AgentFleetEvent.OpenChanged {
        has_open: f.has_open_lead,
        open_id: f.open_lead_id,
    });
}

// Toggle a lead agent open, or fold it if already open.
fn toggle_lead(f: AgentFleet&, lead_id: const u8[:]) {
    if f.has_open_lead && bytes_eq(f.open_lead_id, lead_id) {
        f.set_open("");
    } else {
        let ord = find_lead_ordinal(f.nodes, lead_id);
        if ord >= 0 {
            f.focused_lead_idx = ord;
        }
        f.set_open(lead_id);
    }
}

// Resolve a waiting or failed sub-agent and emit `AgentFleetEvent.Resolved`.
fn resolve_sub_agent(
    f: AgentFleet&,
    sub_id: const u8[:],
    action: FleetResolveAction,
    zh: bool = false,
) {
    var resolved_name: u8[..48] = buf48(sub_id);
    let idx = f.find_agent(sub_id);
    if idx >= 0 {
        let nd .= f.nodes[idx];
        let raw_name: const u8[:] = if f.custom_data {
            nd.name
        } else {
            tr_fleet_name_zh(zh, nd.id, nd.name)
        };
        resolved_name = buf48(raw_name);
        match action {
            Approve => {
                nd.status = FleetStatus.Done;
                nd.has_ask = false;
                nd.ask.resize(0);
                nd.cost = safe_cost(nd.cost) + 0.04;
                var si: i64 = 0;
                while si < nd.steps.len {
                    if nd.steps[si].status == FleetStatus.Waiting {
                        nd.steps[si].status = FleetStatus.Done;
                        nd.steps[si].has_took = true;
                        nd.steps[si].took = buf16("0m 18s");
                    }
                    si += 1;
                }
            },
            Reject => {
                nd.status = FleetStatus.Stopped;
                nd.has_ask = false;
                nd.ask.resize(0);
            },
            Retry => {
                nd.status = FleetStatus.Running;
                nd.has_error = false;
                nd.error.resize(0);
                nd.cost = safe_cost(nd.cost) + 0.03;
                var si: i64 = 0;
                while si < nd.steps.len {
                    if nd.steps[si].status == FleetStatus.Failed {
                        nd.steps[si].status = FleetStatus.Running;
                    }
                    si += 1;
                }
            },
            Dismiss => {
                nd.status = FleetStatus.Stopped;
                nd.has_error = false;
                nd.error.resize(0);
            },
        }
    }
    f.has_open_sub = false;
    f.open_sub_id.resize(0);
    f.bounds_dirty = true;

    let verb: const u8[:] = match action {
        Approve => if zh { "已批准" } else { "Approved" },
        Reject => if zh { "已拒绝" } else { "Rejected" },
        Retry => if zh { "正在重试" } else { "Retrying" },
        Dismiss => if zh { "已忽略" } else { "Dismissed" },
    };
    show_toast(f, str(verb, " ", resolved_name));
    push_event(f, AgentFleetEvent.Resolved {
        agent_id: buf32(sub_id),
        action: action,
    });
}

// Toggle skeleton loading placeholders at runtime.
fn set_loading(f: AgentFleet&, loading: bool) {
    if f.loading != loading {
        f.loading = loading;
        f.bounds_dirty = true;
    }
}

// Toggle empty state at runtime.
fn set_empty(f: AgentFleet&, empty: bool) {
    if f.empty != empty {
        f.empty = empty;
        f.bounds_dirty = true;
    }
}

// --- Shared Visual, Shadow, Button & Tactile Primitives ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn build_tactile_card(
    ui: kui_ui::Ui&,
    eid: u64,
    role_val: kgpui::Role,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    expanded_val: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.45));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    let inner = kui_ui::div(ui)
        .w_full()
        .relative()
        .top(dy)
        .flex_col()
        .child(content);

    kui_ui::div(ui)
        .id_u64(eid)
        .role(role_val)
        .aria_label(aria)
        .selected(selected)
        .expanded(expanded_val)
        .tab_index(0)
        .rounded(radius)
        .bg(bg_c)
        .border_1()
        .border_color(bdr_c)
        .shadow(pro_card_shadow_token(p.dark))
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_col()
        .child(inner)
}

fn build_drawer_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    primary: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let rest_bg = if primary { p.primary } else { p.card };
    let hov_bg = if primary {
        kui::pro_mix_color(p.primary, p.on_primary, 0.12)
    } else {
        p.chip_hover
    };
    let fg_c = if primary { p.on_primary } else { p.ink };
    let bdr_c = if primary { kgpui::transparent_black() } else { p.line_strong };
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let face_bg = kui::pro_mix_color(rest_bg, hov_bg, hov);
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        inner = inner.child(kui::pro_icon(ui, icon, 13.0, fg_c).flex_none());
    }
    inner = inner.child(
        kui_ui::text_el(ui, label)
            .text_size(12.5)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap()
    );

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(7.0)
        .bg(face_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn render_rolling_usd(
    ui: kui_ui::Ui&,
    eid: u64,
    value: f64,
    size_px: f32,
    color: kgpui::Hsla,
    medium: bool,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, eid, safe_cost(value));
    let formatted = format_usd_2(shown);
    var txt = kui_ui::text_el(ui, formatted)
        .relative()
        .top(dy)
        .text_size(size_px)
        .text_color(color)
        .whitespace_nowrap();
    if medium { txt = txt.font_medium(); }
    txt
}

fn render_rolling_step_count(
    ui: kui_ui::Ui&,
    eid: u64,
    done_steps: i64,
    total_steps: i64,
    p: kui::ProPalette,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, eid, done_steps);
    let rounded: i64 = max(0, floor(shown + 0.5) as i64);
    kui_ui::text_el(ui, str(rounded, "/", total_steps))
        .relative()
        .top(dy)
        .text_size(11.5)
        .text_color(p.muted)
        .whitespace_nowrap()
}

// --- Vector Graphics: Pie Ring, Spinner, Live Connectors, Sub Elbow & Ring Dots ---

fn render_pie_ring(ui: kui_ui::Ui&, eid: u64, ratio: f32, color: kgpui::Hsla) -> kui_ui::El {
    let r_target = kui_ui::clamp01(ratio);
    let r_clamped = kui_ui::clamp01(kui::pro_spring_f32(ui, eid, r_target, 0.32));
    let sz: f32 = 11.0;
    let cx: f32 = 5.5;
    let cy: f32 = 5.5;
    var dl = kui_ui::DrawList { .. };

    // Outer ring (r = 4.4, stroke 1.35)
    var ring = kui_ui::PathBuilder { .. };
    ring.add_circle(cx, cy, 4.4, 24);
    ring.stroke_into(dl, 1.35, color.opacity(0.85), true);

    // Inner pie wedge (r = 2.7) starting at -90 deg
    if r_clamped > 0.02 {
        var wedge = kui_ui::PathBuilder { .. };
        let steps: i64 = max(4, ceil(r_clamped * 20.0) as i64);
        let start_a: f32 = -(PI as f32) * 0.5;
        let tau_f: f32 = TAU;
        wedge.move_to(kui_ui::point(cx, cy));
        var idx: i64 = 0;
        while idx <= steps {
            let frac = ((idx as f32) / steps) * r_clamped;
            let ang = start_a + frac * tau_f;
            wedge.line_to(kui_ui::point(cx + 2.7 * cos(ang), cy + 2.7 * sin(ang)));
            idx += 1;
        }
        wedge.close();
        wedge.fill_into(dl, color);
    }
    kui_ui::canvas_el(ui, sz, sz, dl.vertices).flex_none()
}

fn render_spin_arc(ui: kui_ui::Ui&, color: kgpui::Hsla, now_s: f32, rm: bool) -> kui_ui::El {
    let sz: f32 = 11.5;
    let c: f32 = sz * 0.5;
    let rad: f32 = 4.05;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(c, c, rad, 18);
    pb.stroke_into(dl, 1.25, color.opacity(0.25), true);
    pb.reset();
    let a0: f32 = if rm { -1.5707963 } else { -1.5707963 + now_s * 4.2 };
    pb.add_arc(c, c, rad, a0, a0 + 1.5707963, 12);
    pb.stroke_into(dl, 1.35, color, false);
    kui_ui::canvas_el(ui, sz, sz, dl.vertices).flex_none()
}

fn render_status_pill(
    ui: kui_ui::Ui&,
    base: u64,
    agent_id: const u8[:],
    status: FleetStatus,
    p: kui::ProPalette,
    now_s: f32,
    rm: bool,
) -> kui_ui::El {
    let bg_c = match status {
        Running => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    };
    let fg_c = match status {
        Running => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        _ => p.muted,
    };

    var pill = kui_ui::div(ui)
        .h(18.0)
        .px_pad(6.0)
        .flex_none()
        .rounded(4.0)
        .bg(bg_c)
        .flex_row()
        .items_center()
        .gap(4.0);

    if status == FleetStatus.Running {
        pill = pill.child(render_spin_arc(ui, fg_c, now_s, rm));
    } else if status == FleetStatus.Done {
        pill = pill.child(kui::pro_check_draw(ui, f_done_eid(base, agent_id), true, 12.0, false, p.green));
    } else if status == FleetStatus.Waiting {
        pill = pill.child(kui::pro_icon(ui, kui::ProIcon.Clock, 11.0, fg_c).flex_none());
    } else if status == FleetStatus.Failed {
        pill = pill.child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 11.0, fg_c).flex_none());
    }

    pill.child(kui::pro_swap_label(
        ui,
        f_stlbl_eid(base, agent_id),
        status_label(ui, status),
        11.0,
        fg_c,
        true,
    ))
}

// Exact 1:1 port of Rust `pro_connector_pulse(..., vertical_first = false)` for horizontal tree bridges.
fn fleet_connector_pulse(
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    radius: f32,
    base_color: kgpui::Hsla,
    pulse_color: kgpui::Hsla,
    progress: f32,
    stroke_w: f32,
) {
    var pts: kgpui::Point[..64] = [];
    let xm = (x0 + x1) * 0.5;
    let dy = y1 - y0;
    let dx1 = xm - x0;
    let dx2 = x1 - xm;
    let r = max(0.0, min(radius, min(abs(dy) * 0.5, min(abs(dx1), abs(dx2)))));
    if r < 1.0 || abs(dy) < 1.0 {
        var idx: i64 = 0;
        while idx <= 40 {
            let t = (idx as f32) / 40.0;
            pts.push(kui_ui::point(x0 + (x1 - x0) * t, y0 + dy * t));
            idx += 1;
        }
    } else {
        let sy: f32 = if dy >= 0.0 { 1.0 } else { -1.0 };
        let sx1: f32 = if dx1 >= 0.0 { 1.0 } else { -1.0 };
        let sx2: f32 = if dx2 >= 0.0 { 1.0 } else { -1.0 };
        let bx = xm - sx1 * r;
        let by = y0;
        let c1x = xm;
        let c1y = y0;
        let dx_pt = xm;
        let dy_pt = y0 + sy * r;
        let ex_pt = xm;
        let ey_pt = y1 - sy * r;
        let c2x = xm;
        let c2y = y1;
        let fx = xm + sx2 * r;
        let fy = y1;

        pts.push(kui_ui::point(x0, y0));
        pts.push(kui_ui::point(bx, by));
        var k: i64 = 1;
        while k <= 8 {
            let u = (k as f32) / 8.0;
            let inv = 1.0 - u;
            pts.push(kui_ui::point(
                inv * inv * bx + 2.0 * inv * u * c1x + u * u * dx_pt,
                inv * inv * by + 2.0 * inv * u * c1y + u * u * dy_pt,
            ));
            k += 1;
        }
        k = 1;
        while k <= 10 {
            let u = (k as f32) / 10.0;
            pts.push(kui_ui::point(xm, dy_pt + (ey_pt - dy_pt) * u));
            k += 1;
        }
        k = 1;
        while k <= 8 {
            let u = (k as f32) / 8.0;
            let inv = 1.0 - u;
            pts.push(kui_ui::point(
                inv * inv * ex_pt + 2.0 * inv * u * c2x + u * u * fx,
                inv * inv * ey_pt + 2.0 * inv * u * c2y + u * u * fy,
            ));
            k += 1;
        }
        pts.push(kui_ui::point(x1, y1));
    }

    if pts.len < 2 { return; }
    var base_pb = kui_ui::PathBuilder { .. };
    var pi: i64 = 0;
    while pi < pts.len {
        if pi == 0 { base_pb.move_to(pts[pi]); } else { base_pb.line_to(pts[pi]); }
        pi += 1;
    }
    base_pb.stroke_into(dl, stroke_w, base_color, false);

    if progress >= 0.0 {
        let prog = kui_ui::clamp01(progress);
        let seg_count = pts.len - 1;
        let total = seg_count as f32;
        let head = prog * total;
        let span = max(3.0, total * 0.24);
        var seg_pb = kui_ui::PathBuilder { .. };
        var si: i64 = 0;
        while si < seg_count {
            let mid = (si as f32) + 0.5;
            let dist = abs(mid - head);
            if dist <= span {
                let falloff = kui_ui::clamp01(1.0 - dist / span);
                let alpha = falloff * falloff;
                seg_pb.reset();
                seg_pb.move_to(pts[si]);
                seg_pb.line_to(pts[si + 1]);
                seg_pb.stroke_into(dl, stroke_w + 0.6 * alpha, pulse_color.opacity(alpha), false);
            }
            si += 1;
        }
    }
}

// Exact 1:1 port of Rust `paint_sub_elbow` for parent-sub -> grandchild connectors.
fn paint_sub_elbow(
    dl: kui_ui::DrawList&,
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    radius: f32,
    color: kgpui::Hsla,
    stroke_w: f32,
) {
    let dy = y1 - y0;
    let dx = x1 - x0;
    let r = max(0.0, min(radius, min(abs(dy) * 0.5, abs(dx) * 0.5)));
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(x0, y0));
    if r < 1.0 {
        pb.line_to(kui_ui::point(x0, y1));
        pb.line_to(kui_ui::point(x1, y1));
    } else {
        let sy: f32 = if dy >= 0.0 { 1.0 } else { -1.0 };
        let sx: f32 = if dx >= 0.0 { 1.0 } else { -1.0 };
        let bx = x0;
        let by = y1 - sy * r;
        let cx = x0;
        let cy = y1;
        let dx_pt = x0 + sx * r;
        let dy_pt = y1;
        pb.line_to(kui_ui::point(bx, by));
        var k: i64 = 1;
        while k <= 6 {
            let u = (k as f32) / 6.0;
            let inv = 1.0 - u;
            pb.line_to(kui_ui::point(
                inv * inv * bx + 2.0 * inv * u * cx + u * u * dx_pt,
                inv * inv * by + 2.0 * inv * u * cy + u * u * dy_pt,
            ));
            k += 1;
        }
        pb.line_to(kui_ui::point(x1, y1));
    }
    pb.stroke_into(dl, stroke_w, color, false);
}

fn paint_ring_dot(
    dl: kui_ui::DrawList&,
    cx: f32,
    cy: f32,
    rad: f32,
    fill_color: kgpui::Hsla,
    stroke_color: kgpui::Hsla,
    stroke_w: f32,
) {
    let outer = rad + stroke_w * 0.5;
    let inner = max(1.0, outer - stroke_w);
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(cx, cy, outer, 16);
    pb.fill_into(dl, stroke_color);
    pb.reset();
    pb.add_circle(cx, cy, inner, 14);
    pb.fill_into(dl, fill_color);
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe, taking dynamic slices) ---

fn build_tools_strip(ui: kui_ui::Ui&, tools: const u8[..24][:]) -> kui_ui::El {
    var strip = kui_ui::div(ui).flex_none().flex_row().items_center();
    let shown = min(3, tools.len);
    var ti: i64 = 0;
    while ti < shown {
        let tile = kui::pro_app_tile(ui, tools[ti], 16.0);
        if ti > 0 {
            strip = strip.child(kui_ui::div(ui).ml(-4.0).flex_none().child(tile));
        } else {
            strip = strip.child(tile);
        }
        ti += 1;
    }
    strip
}

fn build_steps_list(
    ui: kui_ui::Ui&,
    base: u64,
    sub_id: const u8[:],
    steps: const FleetStep[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var list = kui_ui::div(ui).w_full().flex_col().gap(4.0);
    var idx: i64 = 0;
    while idx < steps.len {
        let st = steps[idx];
        let right_el = match st.status {
            Done => kui_ui::text_el(ui, if st.has_took && st.took.len > 0 { st.took } else { kui::tr(ui, "Done", "已完成") })
                .text_size(11.0)
                .text_color(p.muted)
                .whitespace_nowrap()
                .flex_none(),
            Running => kui::pro_shimmer_text(
                ui,
                st_shim_eid(base, sub_id, idx),
                kui::tr(ui, "Running", "运行中"),
                p.blue,
                p.strong,
                11.0,
                15.0,
            ).flex_none(),
            Waiting => kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待确认"))
                .text_size(11.0)
                .font_medium()
                .text_color(p.amber_ink)
                .whitespace_nowrap()
                .flex_none(),
            Failed => kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败"))
                .text_size(11.0)
                .font_medium()
                .text_color(p.red_ink)
                .whitespace_nowrap()
                .flex_none(),
            _ => kui_ui::text_el(ui, kui::tr(ui, "Queued", "排队中"))
                .text_size(11.0)
                .text_color(p.faint)
                .whitespace_nowrap()
                .flex_none(),
        };

        let title_col = if status_is_muted(st.status) {
            p.faint
        } else if st.status == FleetStatus.Running || st.status == FleetStatus.Waiting || st.status == FleetStatus.Failed {
            p.strong
        } else {
            p.text
        };

        let chk_el = kui::pro_check_draw(
            ui,
            st_chk_eid(base, sub_id, idx),
            st.status == FleetStatus.Done,
            13.0,
            false,
            p.green,
        );

        let row = kui_ui::div(ui)
            .w_full()
            .py_pad(2.0)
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
                    .gap(6.0)
                    .child(chk_el)
                    .child(
                        kui_ui::text_el(ui, st.title)
                            .flex_1()
                            .min_w_0()
                            .text_size(12.0)
                            .text_color(title_col)
                            .truncate(),
                    ),
            )
            .child(right_el);
        list = list.child(row);
        idx += 1;
    }
    list
}

fn build_sub_tasks_drawer(
    ui: kui_ui::Ui&,
    base: u64,
    sub: const FleetNode&,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var box_el = kui_ui::div(ui)
        .id_u64(drawer_eid(base, sub.id))
        .w_full()
        .rounded(9.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line_strong)
        .shadow_md()
        .p(10.0)
        .flex_col()
        .gap(8.0);

    // Waiting decision section (p.panel + p.ink + border_b_1 divider, exact Rust styling)
    if sub.status == FleetStatus.Waiting && sub.has_ask && sub.ask.len > 0 {
        let ask_sec = kui_ui::div(ui)
            .w_full()
            .pb(8.0)
            .border_b_1()
            .border_color(p.line)
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Needs your decision", "需要你的确认"))
                    .text_size(11.5)
                    .font_medium()
                    .text_color(p.amber_ink),
            )
            .child(
                kui_ui::text_el(ui, sub.ask)
                    .text_size(12.0)
                    .line_height(17.0)
                    .text_color(p.ink),
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .justify_end()
                    .gap(6.0)
                    .child(build_drawer_btn(
                        ui,
                        rej_eid(base, sub.id),
                        kui::tr(ui, "Reject", "拒绝"),
                        false,
                        kui::ProIcon.Close,
                        false,
                        p,
                        rm,
                    ))
                    .child(build_drawer_btn(
                        ui,
                        app_eid(base, sub.id),
                        kui::tr(ui, "Approve", "批准"),
                        true,
                        kui::ProIcon.Check,
                        true,
                        p,
                        rm,
                    )),
            );
        box_el = box_el.child(ask_sec);
    }

    // Failed error section (p.panel + p.ink + border_b_1 divider, exact Rust styling)
    if sub.status == FleetStatus.Failed && sub.has_error && sub.error.len > 0 {
        let err_sec = kui_ui::div(ui)
            .w_full()
            .pb(8.0)
            .border_b_1()
            .border_color(p.line)
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Execution failed", "执行失败"))
                    .text_size(11.5)
                    .font_medium()
                    .text_color(p.red_ink),
            )
            .child(
                kui_ui::text_el(ui, sub.error)
                    .text_size(12.0)
                    .line_height(17.0)
                    .text_color(p.ink),
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .justify_end()
                    .gap(6.0)
                    .child(build_drawer_btn(
                        ui,
                        dis_eid(base, sub.id),
                        kui::tr(ui, "Dismiss", "忽略"),
                        false,
                        kui::ProIcon.Close,
                        false,
                        p,
                        rm,
                    ))
                    .child(build_drawer_btn(
                        ui,
                        ret_eid(base, sub.id),
                        kui::tr(ui, "Retry", "重试"),
                        true,
                        kui::ProIcon.Refresh,
                        true,
                        p,
                        rm,
                    )),
            );
        box_el = box_el.child(err_sec);
    }

    // Steps breakdown
    if sub.steps.len > 0 {
        var done_steps: i64 = 0;
        var si: i64 = 0;
        while si < sub.steps.len {
            if sub.steps[si].status == FleetStatus.Done { done_steps += 1; }
            si += 1;
        }
        let total_steps = sub.steps.len;
        let ratio = (done_steps as f32) / max(1, total_steps);

        box_el = box_el
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Tasks", "任务步骤"))
                            .text_size(11.5)
                            .font_medium()
                            .text_color(p.ink),
                    )
                    .child(render_rolling_step_count(ui, drw_cnt_eid(base, sub.id), done_steps, total_steps, p)),
            )
            .child(kui::pro_spring_bar_keyed(
                ui,
                drw_bar_eid(base, sub.id),
                ratio,
                p.green,
                p.chip,
                3.0,
                1.5,
            ))
            .child(build_steps_list(ui, base, sub.id, sub.steps, p));
    }

    kui_ui::div(ui).w_full().flex_col().child(box_el)
}

fn build_sub_card(
    ui: kui_ui::Ui&,
    base: u64,
    sub: const FleetNode&,
    custom_data: bool,
    is_popped: bool,
    wide: bool,
    enter_t: f32,
    live_tick_secs: u64,
    zh: bool,
    p: kui::ProPalette,
    now_s: f32,
    rm: bool,
) -> kui_ui::El {
    let disp_name: const u8[:] = if custom_data { sub.name } else { tr_fleet_name_zh(zh, sub.id, sub.name) };
    let disp_task: const u8[:] = if custom_data { sub.task } else { tr_fleet_task(ui, sub.task) };
    let elapsed: u64 = if sub.status == FleetStatus.Running {
        sub.elapsed_secs + live_tick_secs
    } else {
        sub.elapsed_secs
    };
    let muted = status_is_muted(sub.status);
    let needs_decision = sub.status == FleetStatus.Waiting && sub.has_ask && sub.ask.len > 0;
    let needs_resolve = sub.status == FleetStatus.Failed && sub.has_error && sub.error.len > 0;
    let action_lbl: const u8[:] = if needs_decision {
        kui::tr(ui, "Answer", "处理")
    } else if needs_resolve {
        kui::tr(ui, "Resolve", "解决")
    } else if sub.steps.len > 0 {
        kui::tr(ui, "Steps", "步骤")
    } else {
        ""
    };

    let sub_accent = match sub.status {
        Waiting => p.amber,
        Failed => p.red,
        _ => p.blue,
    };

    let dx: f32 = if wide { -8.0 * (1.0 - enter_t) } else { 0.0 };
    let base_alpha = (if muted { 0.62 } else { 1.0 }) * kui_ui::clamp01(enter_t);

    var footer = kui_ui::div(ui)
        .w_full()
        .h(20.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(3.0)
                .child(render_rolling_usd(ui, scost_eid(base, sub.id), sub.cost, 11.0, p.ink, true))
                .child(
                    kui_ui::text_el(ui, str("· ", format_duration_secs(elapsed)))
                        .text_size(11.0)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );

    if action_lbl.len > 0 {
        footer = footer.child(
            kui_ui::div(ui)
                .h(20.0)
                .px_pad(7.0)
                .rounded(5.0)
                .bg(if is_popped { p.chip_hover } else { p.chip })
                .border_1()
                .border_color(p.line)
                .flex_none()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, action_lbl)
                        .text_size(11.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                ),
        );
    }

    var sub_body = kui_ui::div(ui)
        .w_full()
        .p(10.0)
        .pb(8.0)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .min_w_0()
                .child(kui::agent_avatar(
                    ui,
                    fleet_avatar_seed(sub.model, sub.name, sub.id),
                    22.0,
                    sub_accent,
                    sub.status == FleetStatus.Running,
                ))
                .child(
                    kui_ui::text_el(ui, disp_name)
                        .flex_1()
                        .min_w_0()
                        .text_size(12.5)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate(),
                )
                .child(render_status_pill(ui, base, sub.id, sub.status, p, now_s, rm)),
        )
        .child(
            kui_ui::text_el(ui, disp_task)
                .w_full()
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.text)
                .truncate(),
        );

    if sub.steps.len > 0 {
        var done_n: i64 = 0;
        var si: i64 = 0;
        while si < sub.steps.len {
            if sub.steps[si].status == FleetStatus.Done { done_n += 1; }
            si += 1;
        }
        let sr = (done_n as f32) / sub.steps.len;
        let bar_col = match sub.status {
            Failed => p.red,
            Waiting => p.amber,
            Done => p.green,
            _ => p.blue,
        };
        sub_body = sub_body.child(kui::pro_spring_bar_keyed(
            ui,
            sprog_eid(base, sub.id),
            sr,
            bar_col,
            p.chip,
            2.5,
            1.5,
        ));
    }
    sub_body = sub_body.child(footer);

    let border_c = if is_popped { p.line_strong } else { p.line };
    var card_box = build_tactile_card(
        ui,
        sub_card_eid(base, sub.id),
        kgpui::Role.TreeItem,
        str(disp_name, ": ", status_label(ui, sub.status)),
        8.0,
        p.card,
        p.subtle,
        border_c,
        p.line_strong,
        is_popped,
        is_popped,
        sub_body,
        p,
        rm,
    )
    .relative()
    .left(dx)
    .opacity(base_alpha);

    if wide {
        card_box = card_box.w(240.0);
    } else {
        card_box = card_box.w_full();
    }

    let fold_amt = kui::pro_phase(ui, sub_pop_phase_eid(base, sub.id), is_popped, 0.24, 0.24);

    var wrap = kui_ui::div(ui).flex_col().gap(6.0);
    if wide {
        wrap = wrap.w(240.0);
    } else {
        wrap = wrap.w_full();
    }
    wrap = wrap.child(card_box);
    if is_popped || fold_amt > 0.002 {
        let drawer_el = build_sub_tasks_drawer(ui, base, sub, p, rm);
        let fold_panel = kui::pro_fold(ui, sub_pop_box_eid(base, sub.id), fold_amt, 150.0, drawer_el);
        wrap = wrap.child(fold_panel);
    }
    wrap
}

fn summarize_lead_subs(
    ui: const kui_ui::Ui&,
    nodes: const FleetNode[:],
    lead_idx: i64,
    p: kui::ProPalette,
) -> f32, u8[..48], kgpui::Hsla {
    var subs_tot: i64 = 0;
    var finished: i64 = 0;
    var waiting: i64 = 0;
    var failed: i64 = 0;
    var running: i64 = 0;
    var idx: i64 = 0;
    while idx < nodes.len {
        if is_descendant_of(nodes, idx, lead_idx) {
            subs_tot += 1;
            let st = nodes[idx].status;
            if status_is_terminal(st) { finished += 1; }
            if st == FleetStatus.Waiting { waiting += 1; }
            if st == FleetStatus.Failed { failed += 1; }
            if st == FleetStatus.Running { running += 1; }
        }
        idx += 1;
    }

    if subs_tot == 0 {
        let ratio: f32 = if status_is_terminal(nodes[lead_idx].status) { 1.0 } else { 0.35 };
        return ratio, buf48(kui::tr(ui, "Solo agent", "独立运行")), p.muted;
    }

    let ratio = (finished as f32) / subs_tot;
    if waiting > 0 {
        return ratio, buf48(str(waiting, " ", kui::tr(ui, "needs you", "待确认"))), p.amber_ink;
    }
    if failed > 0 {
        return ratio, buf48(str(failed, " ", kui::tr(ui, "failed", "已失败"))), p.red_ink;
    }
    if running > 0 {
        return ratio, buf48(str(running, "/", subs_tot, " ", kui::tr(ui, "running", "运行中"))), p.muted;
    }
    return 1.0, buf48(str(kui::tr(ui, "All", "全部"), " ", subs_tot, " ", kui::tr(ui, "done", "已完成"))), p.muted;
}

fn build_lead_card(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const FleetNode[:],
    lead_idx: i64,
    custom_data: bool,
    is_open: bool,
    has_any_open: bool,
    is_hovered: bool,
    wide: bool,
    live_tick_secs: u64,
    zh: bool,
    p: kui::ProPalette,
    now_s: f32,
    rm: bool,
) -> kui_ui::El {
    let lead = nodes[lead_idx];
    let disp_name: const u8[:] = if custom_data { lead.name } else { tr_fleet_name_zh(zh, lead.id, lead.name) };
    let disp_task: const u8[:] = if custom_data { lead.task } else { tr_fleet_task(ui, lead.task) };
    let total_cost = subtree_cost(nodes, lead_idx);
    let elapsed: u64 = if lead.status == FleetStatus.Running {
        lead.elapsed_secs + live_tick_secs
    } else {
        lead.elapsed_secs
    };

    let dim_target: f32 = if !has_any_open || is_open {
        1.0
    } else if is_hovered {
        0.86
    } else {
        0.50
    };
    let card_op = kui_ui::clampf(
        kui::pro_spring_f32(ui, lead_dim_eid(base, lead.id), dim_target, 0.28),
        0.2,
        1.0,
    );

    let pie_ratio, summary_phrase, summary_tone = summarize_lead_subs(ui, nodes, lead_idx, p);
    let avatar_el = kui::agent_avatar(
        ui,
        fleet_avatar_seed(lead.model, lead.name, lead.id),
        22.0,
        p.blue,
        lead.status == FleetStatus.Running,
    );

    var name_col = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .child(
            kui_ui::text_el(ui, disp_name)
                .text_size(13.0)
                .line_height(16.0)
                .font_medium()
                .text_color(p.strong)
                .truncate(),
        );
    if lead.model.len > 0 {
        name_col = name_col.child(
            kui_ui::text_el(ui, lead.model)
                .text_size(11.0)
                .line_height(14.0)
                .text_color(p.muted)
                .truncate(),
        );
    }

    var task_row = kui_ui::div(ui)
        .w_full()
        .h(16.0)
        .flex_row()
        .items_center()
        .gap(6.0)
        .min_w_0();
    if lead.tools.len > 0 {
        task_row = task_row.child(build_tools_strip(ui, lead.tools));
    }
    task_row = task_row.child(
        kui_ui::text_el(ui, disp_task)
            .flex_1()
            .min_w_0()
            .text_size(12.0)
            .line_height(16.0)
            .text_color(p.text)
            .truncate(),
    );

    let card_body = kui_ui::div(ui)
        .w_full()
        .p(10.0)
        .pb(8.0)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(8.0)
                .min_w_0()
                .child(avatar_el)
                .child(name_col)
                .child(render_status_pill(ui, base, lead.id, lead.status, p, now_s, rm)),
        )
        .child(task_row)
        .child(kui::pro_spring_bar_keyed(
            ui,
            lprog_eid(base, lead.id),
            pie_ratio,
            if lead.status == FleetStatus.Done { p.green } else { p.blue },
            p.chip,
            2.5,
            1.5,
        ))
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(20.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .min_w_0()
                        .child(render_pie_ring(ui, pie_eid(base, lead.id), pie_ratio, summary_tone))
                        .child(kui::pro_swap_label(
                            ui,
                            lsum_eid(base, lead.id),
                            summary_phrase,
                            11.0,
                            summary_tone,
                            true,
                        )),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(3.0)
                        .child(render_rolling_usd(ui, lcost_eid(base, lead.id), total_cost, 11.0, p.ink, true))
                        .child(
                            kui_ui::text_el(ui, str("· ", format_duration_secs(elapsed)))
                                .text_size(11.0)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                ),
        );

    let border_c = if is_open { p.line_strong } else { p.line };
    var card = build_tactile_card(
        ui,
        lead_card_eid(base, lead.id),
        kgpui::Role.Button,
        str(disp_name, ": ", status_label(ui, lead.status)),
        10.0,
        p.card,
        p.subtle,
        border_c,
        p.line_strong,
        is_open,
        is_open,
        card_body,
        p,
        rm,
    )
    .opacity(card_op);

    if wide {
        card = card.w(288.0);
    } else {
        card = card.w_full();
    }
    card
}

fn build_mobile_branch(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const FleetNode[:],
    lead_idx: i64,
    custom_data: bool,
    has_open_sub: bool,
    open_sub_id: const u8[:],
    live_tick_secs: u64,
    zh: bool,
    p: kui::ProPalette,
    now_s: f32,
    rm: bool,
) -> kui_ui::El {
    var branch = kui_ui::div(ui)
        .w_full()
        .pl(24.0)
        .pt(4.0)
        .pb(4.0)
        .flex_col()
        .gap(8.0);

    var si: i64 = 0;
    while si < nodes.len {
        if nodes[si].parent_idx == lead_idx {
            let sub_popped = has_open_sub && bytes_eq(open_sub_id, nodes[si].id);
            branch = branch.child(build_sub_card(
                ui,
                base,
                nodes[si],
                custom_data,
                sub_popped,
                false,
                1.0,
                live_tick_secs,
                zh,
                p,
                now_s,
                rm,
            ));

            // Grandchildren indented 24px inside mobile branch
            var gi: i64 = 0;
            while gi < nodes.len {
                if nodes[gi].parent_idx == si {
                    let grand_popped = has_open_sub && bytes_eq(open_sub_id, nodes[gi].id);
                    let grand_card = build_sub_card(
                        ui,
                        base,
                        nodes[gi],
                        custom_data,
                        grand_popped,
                        false,
                        1.0,
                        live_tick_secs,
                        zh,
                        p,
                        now_s,
                        rm,
                    );
                    branch = branch.child(
                        kui_ui::div(ui).w_full().pl(24.0).flex_col().child(grand_card)
                    );
                }
                gi += 1;
            }
        }
        si += 1;
    }
    branch
}

fn build_left_column(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const FleetNode[:],
    custom_data: bool,
    has_open_lead: bool,
    open_lead_id: const u8[:],
    has_open_sub: bool,
    open_sub_id: const u8[:],
    has_hovered_lead: bool,
    hovered_lead_id: const u8[:],
    wide: bool,
    live_tick_secs: u64,
    zh: bool,
    p: kui::ProPalette,
    now_s: f32,
    rm: bool,
) -> kui_ui::El {
    var left_col = kui_ui::div(ui).flex_col().gap(8.0);
    if wide {
        left_col = left_col.w(288.0).flex_none();
    } else {
        left_col = left_col.w_full();
    }

    var idx: i64 = 0;
    while idx < nodes.len {
        if nodes[idx].parent_idx < 0 {
            let lead = nodes[idx];
            let is_open = has_open_lead && bytes_eq(open_lead_id, lead.id);
            let is_hov = has_hovered_lead && bytes_eq(hovered_lead_id, lead.id);
            let card_el = build_lead_card(
                ui,
                base,
                nodes,
                idx,
                custom_data,
                is_open,
                has_open_lead,
                is_hov,
                wide,
                live_tick_secs,
                zh,
                p,
                now_s,
                rm,
            );

            if !wide && has_any_children(nodes, idx) {
                let mob_amt = kui::pro_phase(ui, mob_branch_phase_eid(base, lead.id), is_open, 0.24, 0.24);
                var slot = kui_ui::div(ui).w_full().flex_col().gap(6.0).child(card_el);
                if is_open || mob_amt > 0.002 {
                    let mob_inner = build_mobile_branch(
                        ui,
                        base,
                        nodes,
                        idx,
                        custom_data,
                        has_open_sub,
                        open_sub_id,
                        live_tick_secs,
                        zh,
                        p,
                        now_s,
                        rm,
                    );
                    let mob_fold = kui::pro_fold(
                        ui,
                        mob_branch_box_eid(base, lead.id),
                        mob_amt,
                        220.0,
                        mob_inner,
                    );
                    slot = slot.child(mob_fold);
                }
                left_col = left_col.child(slot);
            } else {
                left_col = left_col.child(card_el);
            }
        }
        idx += 1;
    }

    left_col
}

fn sub_subtree_matches_focus(
    nodes: const FleetNode[:],
    sub_idx: i64,
    has_focus: bool,
    focus_id: const u8[:],
) -> bool {
    if !has_focus { return false; }
    if bytes_eq(nodes[sub_idx].id, focus_id) { return true; }
    var gi: i64 = 0;
    while gi < nodes.len {
        if nodes[gi].parent_idx == sub_idx && bytes_eq(nodes[gi].id, focus_id) {
            return true;
        }
        gi += 1;
    }
    false
}

fn build_grand_column(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const FleetNode[:],
    sub_idx: i64,
    custom_data: bool,
    has_open_sub: bool,
    open_sub_id: const u8[:],
    has_focus_sub: bool,
    focus_sub_id: const u8[:],
    stagger: f32,
    live_tick_secs: u64,
    zh: bool,
    p: kui::ProPalette,
    now_s: f32,
    rm: bool,
    edges: ConnectorEdgeSpec[..24]&,
) -> kui_ui::El {
    var grand_col = kui_ui::div(ui).pl(32.0).flex_col().gap(10.0);
    var gi: i64 = 0;
    while gi < nodes.len {
        if nodes[gi].parent_idx == sub_idx {
            let grand = nodes[gi];
            let lit2 = has_focus_sub && (bytes_eq(focus_sub_id, nodes[sub_idx].id) || bytes_eq(focus_sub_id, grand.id));
            let spot2 = kui_ui::clamp01(kui::pro_spring_f32(
                ui,
                edge_spot_eid(base, nodes[sub_idx].id, grand.id),
                if lit2 { 1.0 } else { 0.0 },
                0.22,
            ));
            if edges.len < MAX_EDGES {
                edges.push(ConnectorEdgeSpec {
                    from_idx: sub_idx,
                    to_idx: gi,
                    horizontal_bridge: false,
                    is_muted: status_is_muted(grand.status),
                    spot: spot2,
                });
            }
            let g_popped = has_open_sub && bytes_eq(open_sub_id, grand.id);
            grand_col = grand_col.child(build_sub_card(
                ui,
                base,
                grand,
                custom_data,
                g_popped,
                true,
                stagger,
                live_tick_secs,
                zh,
                p,
                now_s,
                rm,
            ));
        }
        gi += 1;
    }
    grand_col
}

fn build_right_tree(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const FleetNode[:],
    open_lead_idx: i64,
    custom_data: bool,
    has_open_sub: bool,
    open_sub_id: const u8[:],
    has_hovered_lead: bool,
    hovered_lead_id: const u8[:],
    has_focus_sub: bool,
    focus_sub_id: const u8[:],
    branch_age: f32,
    live_tick_secs: u64,
    zh: bool,
    p: kui::ProPalette,
    now_s: f32,
    rm: bool,
    edges: ConnectorEdgeSpec[..24]&,
) -> kui_ui::El {
    let open_lead = nodes[open_lead_idx];
    let lead_disp: const u8[:] = if custom_data { open_lead.name } else { tr_fleet_name_zh(zh, open_lead.id, open_lead.name) };
    var col = kui_ui::div(ui)
        .id_u64(open_branch_eid(base))
        .role(kgpui::Role.Tree)
        .aria_label(str(kui::tr(ui, "Sub-agents of ", "子智能体："), lead_disp))
        .flex_1()
        .min_w_0()
        .flex_col()
        .gap(10.0);

    if !has_any_children(nodes, open_lead_idx) {
        return col.child(
            kui_ui::div(ui)
                .py_pad(12.0)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(ui, "Working solo — no sub-agents spawned", "独立执行中，未派生子智能体"),
                    )
                    .text_size(12.0)
                    .text_color(p.muted),
                ),
        );
    }

    var child_ord: i64 = 0;
    var si: i64 = 0;
    while si < nodes.len {
        if nodes[si].parent_idx == open_lead_idx {
            let sub = nodes[si];
            let delay = (child_ord as f32) * 0.05;
            let stagger: f32 = if rm {
                1.0
            } else {
                kui::pro_ease(kui_ui::clamp01((branch_age - delay) / 0.30))
            };

            let lit1 = sub_subtree_matches_focus(nodes, si, has_focus_sub, focus_sub_id)
                || (has_hovered_lead && bytes_eq(hovered_lead_id, open_lead.id));
            let spot1 = kui_ui::clamp01(kui::pro_spring_f32(
                ui,
                edge_spot_eid(base, open_lead.id, sub.id),
                if lit1 { 1.0 } else { 0.0 },
                0.22,
            ));
            if edges.len < MAX_EDGES {
                edges.push(ConnectorEdgeSpec {
                    from_idx: open_lead_idx,
                    to_idx: si,
                    horizontal_bridge: true,
                    is_muted: status_is_muted(sub.status),
                    spot: spot1,
                });
            }

            let sub_popped = has_open_sub && bytes_eq(open_sub_id, sub.id);
            let sub_el = build_sub_card(
                ui,
                base,
                sub,
                custom_data,
                sub_popped,
                true,
                stagger,
                live_tick_secs,
                zh,
                p,
                now_s,
                rm,
            );

            if !has_any_children(nodes, si) {
                col = col.child(sub_el);
            } else {
                let grand_col = build_grand_column(
                    ui,
                    base,
                    nodes,
                    si,
                    custom_data,
                    has_open_sub,
                    open_sub_id,
                    has_focus_sub,
                    focus_sub_id,
                    stagger,
                    live_tick_secs,
                    zh,
                    p,
                    now_s,
                    rm,
                    edges,
                );
                col = col.child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(10.0)
                        .child(sub_el)
                        .child(grand_col),
                );
            }
            child_ord += 1;
        }
        si += 1;
    }

    col
}

// Bounds-measured live tree connector overlay canvas (1:1 with Rust agent_fleet.rs:1475-1540).
fn build_links_canvas(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const FleetNode[:],
    edges: const ConnectorEdgeSpec[:],
    enter_base: f32,
    any_sub_spot: f32,
    pulse_t: f32,
    p: kui::ProPalette,
    painted_out: FleetConnectorGeom[..24]&,
) -> kui_ui::El, bool {
    painted_out.resize(0);
    var dl = kui_ui::DrawList { .. };
    var missing_bounds = false;

    let stage_b = ui.bounds_of(stage_eid(base));
    if stage_b.size.width < 1.0 || stage_b.size.height < 1.0 {
        if edges.len > 0 { missing_bounds = true; }
        return kui_ui::canvas_el(ui, 1.0, 1.0, dl.vertices).absolute().top(0.0).left(0.0), missing_bounds;
    }

    let sx = stage_b.origin.x;
    let sy = stage_b.origin.y;
    let link_blue = if p.dark {
        p.blue.opacity(0.75 * enter_base)
    } else {
        kui_ui::rgb(0x83c7fe)
    };
    let link_muted = p.line_strong.opacity(enter_base);
    let pulse_blue = p.blue;
    let card_bg = p.card;

    var anchors: AnchorDot[..24] = [];

    var ei: i64 = 0;
    while ei < edges.len {
        let edge = edges[ei];
        if edge.from_idx < 0 || edge.from_idx >= nodes.len || edge.to_idx < 0 || edge.to_idx >= nodes.len {
            ei += 1;
            continue;
        }
        let from_nd = nodes[edge.from_idx];
        let to_nd = nodes[edge.to_idx];
        let from_eid = if from_nd.parent_idx < 0 {
            lead_card_eid(base, from_nd.id)
        } else {
            sub_card_eid(base, from_nd.id)
        };
        let to_eid = sub_card_eid(base, to_nd.id);

        let b0 = ui.bounds_of(from_eid);
        let b1 = ui.bounds_of(to_eid);
        if b0.size.width < 1.0 || b0.size.height < 1.0 || b1.size.width < 1.0 || b1.size.height < 1.0 {
            missing_bounds = true;
            ei += 1;
            continue;
        }

        let b0_l = b0.origin.x - sx;
        let b0_r = b0.origin.x + b0.size.width - sx;
        let b0_t = b0.origin.y - sy;
        let b0_b = b0.origin.y + b0.size.height - sy;
        let b1_l = b1.origin.x - sx;
        let b1_t = b1.origin.y - sy;
        let b1_b = b1.origin.y + b1.size.height - sy;

        let dim_factor = 1.0 - 0.36 * any_sub_spot * (1.0 - edge.spot);
        let base_col = if edge.is_muted {
            link_muted
        } else {
            link_blue.opacity((if p.dark { 0.72 } else { 0.92 }) * enter_base)
        };
        let stroke_col = if edge.spot > 0.01 {
            pulse_blue.opacity((0.55 + 0.43 * edge.spot) * enter_base)
        } else {
            base_col.opacity(kui_ui::clampf(base_col.a * dim_factor, 0.16, 1.0))
        };
        let stroke_w = 1.5 + 0.85 * edge.spot;

        if edge.horizontal_bridge {
            let x0 = b0_r;
            let y0 = (b0_t + b0_b) * 0.5;
            let x1 = b1_l;
            let y1 = (b1_t + b1_b) * 0.5;
            let prog: f32 = if edge.is_muted && edge.spot < 0.1 { -1.0 } else { pulse_t };
            fleet_connector_pulse(dl, x0, y0, x1, y1, 8.0, stroke_col, pulse_blue, prog, stroke_w);
            if painted_out.len < MAX_EDGES {
                painted_out.push(FleetConnectorGeom {
                    from_id: from_nd.id,
                    to_id: to_nd.id,
                    horizontal_bridge: true,
                    x0: x0,
                    y0: y0,
                    x1: x1,
                    y1: y1,
                });
            }
            var found_anchor = false;
            var ai: i64 = 0;
            while ai < anchors.len {
                if abs(anchors[ai].x - x0) < 1.0 && abs(anchors[ai].y - y0) < 1.0 {
                    if edge.spot > anchors[ai].spot { anchors[ai].spot = edge.spot; }
                    found_anchor = true;
                    break;
                }
                ai += 1;
            }
            if !found_anchor && anchors.len < MAX_EDGES {
                anchors.push(AnchorDot { x: x0, y: y0, spot: edge.spot });
            }
        } else {
            let x0 = b0_l + 16.0;
            let y0 = b0_b;
            let x1 = b1_l;
            let y1 = (b1_t + b1_b) * 0.5;
            paint_sub_elbow(dl, x0, y0, x1, y1, 5.5, stroke_col, stroke_w);
            if painted_out.len < MAX_EDGES {
                painted_out.push(FleetConnectorGeom {
                    from_id: from_nd.id,
                    to_id: to_nd.id,
                    horizontal_bridge: false,
                    x0: x0,
                    y0: y0,
                    x1: x1,
                    y1: y1,
                });
            }
            if anchors.len < MAX_EDGES {
                anchors.push(AnchorDot { x: x0, y: y0, spot: edge.spot });
            }
        }
        ei += 1;
    }

    var ai: i64 = 0;
    while ai < anchors.len {
        let dot = anchors[ai];
        paint_ring_dot(
            dl,
            dot.x,
            dot.y,
            3.25 + 0.5 * dot.spot,
            card_bg,
            if dot.spot > 0.05 { pulse_blue } else { link_blue },
            1.5 + 0.4 * dot.spot,
        );
        ai += 1;
    }

    return kui_ui::canvas_el(ui, stage_b.size.width, stage_b.size.height, dl.vertices)
        .absolute()
        .top(0.0)
        .left(0.0), missing_bounds;
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    boot_secs: f64,
    wide: bool,
    rm: bool,
) -> kui_ui::El {
    if !rm { ui.request_animation_frame(); }
    let elapsed = max(0.0, (kui_ui::now_secs() - boot_secs) as f32);
    let raw = elapsed / 1.2;
    let phase: f32 = if rm { 0.3 } else { raw - floor(raw) };

    let header_row = kui_ui::div(ui)
        .id_u64(loading_eid(base))
        .w_full()
        .flex_row()
        .flex_wrap()
        .justify_between()
        .gap(8.0)
        .child(kui::pro_skeleton_bar_shimmer(ui, 120.0, 18.0, 5.0, phase))
        .child(kui::pro_skeleton_bar_shimmer(ui, 210.0, 16.0, 5.0, phase + 0.12));

    let body = if wide {
        kui_ui::div(ui)
            .w_full()
            .flex_row()
            .gap(48.0)
            .child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(8.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 288.0, 96.0, 10.0, phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 288.0, 96.0, 10.0, phase + 0.1))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 288.0, 96.0, 10.0, phase + 0.2)),
            )
            .child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(10.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 240.0, 90.0, 8.0, phase + 0.15))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 240.0, 90.0, 8.0, phase + 0.25)),
            )
    } else {
        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(8.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 288.0, 96.0, 10.0, phase).w_full())
            .child(kui::pro_skeleton_bar_shimmer(ui, 288.0, 96.0, 10.0, phase + 0.1).w_full())
            .child(kui::pro_skeleton_bar_shimmer(ui, 288.0, 96.0, 10.0, phase + 0.2).w_full())
    };

    kui_ui::div(ui)
        .id_u64(root_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading fleet", "正在加载智能体舰队"))
        .busy(true)
        .w_full()
        .p(14.0)
        .flex_col()
        .gap(12.0)
        .child(header_row)
        .child(body)
}

fn build_empty_view(ui: kui_ui::Ui&, base: u64) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(root_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Fleet", "智能体舰队"))
        .w_full()
        .flex_col()
        .child(
            kui::pro_empty_state(
                ui,
                kui::ProIcon.Sparkles,
                kui::tr(ui, "No agents in fleet", "舰队中暂无智能体"),
                kui::tr(
                    ui,
                    "Launch one or more orchestrator agents to compare progress, cost, and sub-agent trees.",
                    "启动一个或多个主控智能体，即可并排查看子智能体进度、待办审批与实时花费。",
                ),
            )
            .id_u64(empty_eid(base)),
        )
}

// --- Pre-Render Interaction & Keyboard Handling (Zero 1-Frame Stale State) ---

fn handle_interactions(
    f: AgentFleet&,
    ui: kui_ui::Ui&,
    base: u64,
    zh: bool,
) {
    let lead_n = count_leads(f.nodes);
    if lead_n <= 0 { return; }

    var handled = false;

    // 1. Drawer action buttons first (never bubble into sub-card toggle)
    var idx: i64 = 0;
    while idx < f.nodes.len {
        if f.nodes[idx].parent_idx >= 0 {
            let sid = f.nodes[idx].id;
            if ui.was_clicked(rej_eid(base, sid)) {
                f.resolve_sub_agent(sid, FleetResolveAction.Reject, zh);
                handled = true;
                break;
            }
            if ui.was_clicked(app_eid(base, sid)) {
                f.resolve_sub_agent(sid, FleetResolveAction.Approve, zh);
                handled = true;
                break;
            }
            if ui.was_clicked(dis_eid(base, sid)) {
                f.resolve_sub_agent(sid, FleetResolveAction.Dismiss, zh);
                handled = true;
                break;
            }
            if ui.was_clicked(ret_eid(base, sid)) {
                f.resolve_sub_agent(sid, FleetResolveAction.Retry, zh);
                handled = true;
                break;
            }
        }
        idx += 1;
    }

    // 2. Sub-agent card toggle
    if !handled {
        idx = 0;
        while idx < f.nodes.len {
            if f.nodes[idx].parent_idx >= 0 {
                let sid = f.nodes[idx].id;
                if ui.was_clicked(sub_card_eid(base, sid)) {
                    if f.has_open_sub && bytes_eq(f.open_sub_id, sid) {
                        f.has_open_sub = false;
                        f.open_sub_id.resize(0);
                    } else {
                        f.has_open_sub = true;
                        f.open_sub_id = sid;
                        push_event(f, AgentFleetEvent.SubAgentSelected { agent_id: sid });
                    }
                    f.bounds_dirty = true;
                    handled = true;
                    break;
                }
            }
            idx += 1;
        }
    }

    // 3. Lead card toggle
    if !handled {
        var ord: i64 = 0;
        idx = 0;
        while idx < f.nodes.len {
            if f.nodes[idx].parent_idx < 0 {
                let lid = f.nodes[idx].id;
                if ui.was_clicked(lead_card_eid(base, lid)) {
                    f.focused_lead_idx = ord;
                    f.toggle_lead(lid);
                    handled = true;
                    break;
                }
                ord += 1;
            }
            idx += 1;
        }
    }

    // Sync focused_lead_idx when keyboard Tab focuses a lead card directly
    var tab_ord: i64 = 0;
    idx = 0;
    while idx < f.nodes.len {
        if f.nodes[idx].parent_idx < 0 {
            if ui.is_focused(lead_card_eid(base, f.nodes[idx].id)) {
                f.focused_lead_idx = tab_ord;
                break;
            }
            tab_ord += 1;
        }
        idx += 1;
    }

    // 4. Keyboard navigation: Escape, Down, Up, Home, End, Return/Enter/Space
    if ui.key_pressed_named("Escape") || ui.key_pressed_named("escape") {
        if f.has_open_sub {
            f.has_open_sub = false;
            f.open_sub_id.resize(0);
            f.bounds_dirty = true;
            let focus_ni = lead_idx_by_ordinal(f.nodes, min(lead_n - 1, max(0, f.focused_lead_idx)));
            if focus_ni >= 0 {
                ui.set_focus(lead_card_eid(base, f.nodes[focus_ni].id), true);
            }
        } else if f.has_open_lead {
            f.set_open("");
        }
    } else if ui.key_pressed_named("Down") || ui.key_pressed_named("ArrowDown") || ui.key_pressed_named("down") {
        f.focused_lead_idx = (f.focused_lead_idx + 1) % lead_n;
        let focus_ni = lead_idx_by_ordinal(f.nodes, f.focused_lead_idx);
        if focus_ni >= 0 {
            ui.set_focus(lead_card_eid(base, f.nodes[focus_ni].id), true);
        }
    } else if ui.key_pressed_named("Up") || ui.key_pressed_named("ArrowUp") || ui.key_pressed_named("up") {
        f.focused_lead_idx = if f.focused_lead_idx <= 0 { lead_n - 1 } else { f.focused_lead_idx - 1 };
        let focus_ni = lead_idx_by_ordinal(f.nodes, f.focused_lead_idx);
        if focus_ni >= 0 {
            ui.set_focus(lead_card_eid(base, f.nodes[focus_ni].id), true);
        }
    } else if ui.key_pressed_named("Home") || ui.key_pressed_named("home") {
        f.focused_lead_idx = 0;
        let focus_ni = lead_idx_by_ordinal(f.nodes, 0);
        if focus_ni >= 0 {
            ui.set_focus(lead_card_eid(base, f.nodes[focus_ni].id), true);
        }
    } else if ui.key_pressed_named("End") || ui.key_pressed_named("end") {
        f.focused_lead_idx = lead_n - 1;
        let focus_ni = lead_idx_by_ordinal(f.nodes, f.focused_lead_idx);
        if focus_ni >= 0 {
            ui.set_focus(lead_card_eid(base, f.nodes[focus_ni].id), true);
        }
    } else if !handled && (
        ui.key_pressed_named("Return") || ui.key_pressed_named("Enter") || ui.key_pressed_named("enter")
        || ui.key_pressed_named("Space") || ui.key_pressed_named(" ") || ui.key_pressed_named("space")
    ) {
        let clamped_ord = min(lead_n - 1, max(0, f.focused_lead_idx));
        let target_ni = lead_idx_by_ordinal(f.nodes, clamped_ord);
        if target_ni >= 0 {
            let lid = f.nodes[target_ni].id;
            f.toggle_lead(lid);
            ui.set_focus(lead_card_eid(base, lid), true);
        }
    }

    // 5. Live hover tracking for lead dim-spotlight & connector edge highlight
    f.has_hovered_lead = false;
    f.hovered_lead_id.resize(0);
    f.has_hovered_sub = false;
    f.hovered_sub_id.resize(0);
    idx = 0;
    while idx < f.nodes.len {
        let nd = f.nodes[idx];
        if nd.parent_idx < 0 {
            if ui.is_hovered(lead_card_eid(base, nd.id)) {
                f.has_hovered_lead = true;
                f.hovered_lead_id = nd.id;
            }
        } else {
            if ui.is_hovered(sub_card_eid(base, nd.id)) {
                f.has_hovered_sub = true;
                f.hovered_sub_id = nd.id;
            }
        }
        idx += 1;
    }
}

// --- Main Render Entry Point ---

fn render(f: AgentFleet&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(f.id_str());

    let now_f64 = kui_ui::now_secs();
    if f.boot_secs < 0.0 {
        f.boot_secs = now_f64;
    }
    let boot_elapsed_f = max(0.0, (now_f64 - f.boot_secs) as f32);
    let live_tick_secs: u64 = floor(boot_elapsed_f) as u64;
    let now_s = now_f64 as f32;

    // Measure actual root width for responsive breakpoint (`wide >= 650px`; narrow `< 650px` / `< 600px` inline fold).
    let root_bw = ui.bounds_of(root_eid(base)).size.width;
    let vp_changed = f.last_vp_w > 1.0 && abs(f.last_vp_w - ui.viewport_w) > 1.0;
    f.last_vp_w = ui.viewport_w;
    let measured: f32 = if root_bw > 20.0 && !vp_changed {
        root_bw
    } else if ui.viewport_w > 20.0 {
        ui.viewport_w
    } else {
        f.measured_width
    };
    f.measured_width = measured;
    let wide = measured >= WIDE_BREAKPOINT;
    if wide != f.last_wide || vp_changed {
        f.last_wide = wide;
        f.bounds_dirty = true;
    }
    if root_bw < 1.0 {
        ui.request_animation_frame();
    }

    if f.loading {
        return build_loading_view(ui, base, f.boot_secs, wide, rm);
    }

    if f.empty || count_leads(f.nodes) == 0 {
        return build_empty_view(ui, base);
    }

    // Handle pointer clicks, keyboard navigation, and hover BEFORE building UI (zero 1-frame stale state).
    handle_interactions(f, ui, base, zh);

    // Continuous RAF only when live motion is active and reduced motion is off.
    if any_running_node(f.nodes) && !rm {
        ui.request_animation_frame();
    }

    // Aggregate fleet totals (always computed AFTER interactions so Approve/Reject/Retry reflect immediately).
    var leads_n: i64 = 0;
    var subs_n: i64 = 0;
    var running_n: i64 = 0;
    var waiting_n: i64 = 0;
    var fleet_cost: f64 = 0.0;
    var ni: i64 = 0;
    while ni < f.nodes.len {
        let nd = f.nodes[ni];
        if nd.parent_idx < 0 { leads_n += 1; } else { subs_n += 1; }
        if nd.status == FleetStatus.Running { running_n += 1; }
        if nd.status == FleetStatus.Waiting { waiting_n += 1; }
        fleet_cost += safe_cost(nd.cost);
        ni += 1;
    }

    let title_str: const u8[:] = if f.has_custom_title {
        f.title_buf
    } else {
        kui::tr(ui, "Fleet", "智能体舰队")
    };

    var header_right = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(10.0)
        .child(
            kui_ui::text_el(
                ui,
                str(
                    leads_n,
                    " ",
                    kui::tr(ui, "agents", "个主智能体"),
                    " / ",
                    subs_n,
                    " ",
                    kui::tr(ui, "sub-agents", "个子智能体"),
                ),
            )
            .text_size(12.0)
            .text_color(p.muted)
            .whitespace_nowrap(),
        );
    if running_n > 0 {
        header_right = header_right.child(
            kui_ui::text_el(ui, str(running_n, " ", kui::tr(ui, "running", "运行中")))
                .text_size(12.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );
    }
    if waiting_n > 0 {
        header_right = header_right.child(
            kui_ui::text_el(ui, str(waiting_n, " ", kui::tr(ui, "needs you", "待确认")))
                .text_size(12.0)
                .font_medium()
                .text_color(p.amber_ink)
                .whitespace_nowrap(),
        );
    }
    header_right = header_right.child(
        render_rolling_usd(ui, fleet_cost_eid(base), fleet_cost, 12.0, p.ink, true),
    );

    let header = kui_ui::div(ui)
        .w_full()
        .mb(16.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 14.0, p.blue).flex_none())
                .child(
                    kui_ui::text_el(ui, title_str)
                        .text_size(13.5)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                ),
        )
        .child(header_right);

    // Branch unfold clock (staggered sub-tree entry 0.05s/card, dx = -8 -> 0)
    if f.branch_clock_pending {
        f.branch_clock.restart(rm);
        f.branch_clock_pending = false;
    }
    let branch_age, branch_moving = f.branch_clock.time(0.38, rm);
    if branch_moving {
        ui.request_animation_frame();
    }
    let enter_base: f32 = if rm {
        1.0
    } else {
        kui::pro_ease(kui_ui::clamp01(branch_age / 0.34))
    };

    let has_focus_sub = f.has_hovered_sub || f.has_open_sub;
    let focus_sub_id: const u8[:] = if f.has_hovered_sub {
        f.hovered_sub_id
    } else if f.has_open_sub {
        f.open_sub_id
    } else {
        ""
    };
    let any_sub_spot = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        any_spot_eid(base),
        if has_focus_sub { 1.0 } else { 0.0 },
        0.22,
    ));

    let left_col = build_left_column(
        ui,
        base,
        f.nodes,
        f.custom_data,
        f.has_open_lead,
        f.open_lead_id,
        f.has_open_sub,
        f.open_sub_id,
        f.has_hovered_lead,
        f.hovered_lead_id,
        wide,
        live_tick_secs,
        zh,
        p,
        now_s,
        rm,
    );

    var stage = kui_ui::div(ui).id_u64(stage_eid(base)).w_full().relative();
    if wide {
        var edges: ConnectorEdgeSpec[..24] = [];
        let open_lead_idx = if f.has_open_lead {
            find_lead_node_idx(f.nodes, f.open_lead_id)
        } else {
            -1
        };

        var has_right = false;
        var right_el = kui_ui::div(ui);
        if open_lead_idx >= 0 {
            has_right = true;
            right_el = build_right_tree(
                ui,
                base,
                f.nodes,
                open_lead_idx,
                f.custom_data,
                f.has_open_sub,
                f.open_sub_id,
                f.has_hovered_lead,
                f.hovered_lead_id,
                has_focus_sub,
                focus_sub_id,
                branch_age,
                live_tick_secs,
                zh,
                p,
                now_s,
                rm,
                edges,
            );
        }

        let pulse_raw = boot_elapsed_f / 2.2;
        let pulse_t: f32 = if !rm { pulse_raw - floor(pulse_raw) } else { -1.0 };
        let links_canvas, missing_bounds = build_links_canvas(
            ui,
            base,
            f.nodes,
            edges,
            enter_base,
            any_sub_spot,
            pulse_t,
            p,
            f.painted_edges,
        );
        var cur_sig: f32 = 0.0;
        let st_b = ui.bounds_of(stage_eid(base));
        if st_b.size.width > 0.5 {
            cur_sig += st_b.size.width + st_b.size.height;
        }
        var pe_i: i64 = 0;
        while pe_i < f.painted_edges.len {
            let pe = f.painted_edges[pe_i];
            cur_sig += pe.x0 + pe.y0 + pe.x1 + pe.y1;
            pe_i += 1;
        }
        let sig_changed = !missing_bounds && f.last_bounds_sig > 0.5 && abs(cur_sig - f.last_bounds_sig) > 0.25;
        if !missing_bounds && cur_sig > 0.5 {
            f.last_bounds_sig = cur_sig;
        } else if missing_bounds {
            f.last_bounds_sig = 0.0;
        }
        if missing_bounds || f.bounds_dirty || sig_changed {
            f.bounds_dirty = false;
            ui.request_animation_frame();
        }

        stage = stage
            .flex_row()
            .items_start()
            .gap(56.0)
            .child(links_canvas)
            .child(left_col);
        if has_right {
            stage = stage.child(right_el);
        }
    } else {
        f.painted_edges.resize(0);
        f.last_bounds_sig = 0.0;
        f.bounds_dirty = false;
        stage = stage.flex_col().child(left_col);
    }

    let sr_announce = str(
        leads_n, " agents, ", running_n, " running, ", waiting_n, " needs you, ", format_usd_2(fleet_cost)
    );

    var root_el = kui_ui::div(ui)
        .id_u64(root_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .p(12.0)
        .relative()
        .flex_col()
        .child(header)
        .child(stage)
        .child(
            kui_ui::div(ui)
                .id_u64(sr_fleet_eid(base))
                .role(kgpui::Role.Status)
                .aria_label(sr_announce)
                .absolute()
                .size(0.0),
        );

    if f.toast_msg.len > 0 && f.toast_timer.started >= 0.0 {
        root_el = root_el.child(kui::pro_timed_toast(ui, toast_eid(base), f.toast_timer, f.toast_msg).overlay());
    }

    root_el
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: AgentFleet[16] = [AgentFleet {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-fleet"); }
    buf48(str("agent-fleet-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let fleet .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        fleet = new(sid);
    }
    fleet.render(ui)
}
