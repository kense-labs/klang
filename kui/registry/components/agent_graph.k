// AgentGraph — Living orbital network topology of agents, tools, bidirectional call pulses, and link heat.
// 1:1 source-level, visual, animation, live-traffic simulation, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_graph.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_graph;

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
import primitives.control;
import primitives.family;
import primitives.kense_mark;
import primitives.pro_icons;
import primitives.ops_surface;
import components.pro_chrome;

// --- Capacity Constants ---

const MAX_NODES: i64 = 32;
const MAX_EDGES: i64 = 64;
const MAX_CALLS: i64 = 24;
const MAX_PULSES: i64 = 32;
const MAX_RIPPLES: i64 = 32;
const MAX_EVENTS: i64 = 16;

// --- SVG Marks (1:1 with agent_graph.rs) ---

let NETWORK_MARK_SVG: const u8[:] = "<path d=\"M8 8.4 3.2 4M8 8.4l5-4.2M8 8.4l4.4 4\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\" opacity=\"0.55\" fill=\"none\"/><circle cx=\"8\" cy=\"8.4\" r=\"2.4\" fill=\"currentColor\"/><circle cx=\"3.2\" cy=\"4\" r=\"1.6\" fill=\"currentColor\"/><circle cx=\"13\" cy=\"4.2\" r=\"1.6\" fill=\"currentColor\"/><circle cx=\"12.4\" cy=\"12.4\" r=\"1.6\" fill=\"currentColor\"/>";
let OPERATOR_MARK_SVG: const u8[:] = "<rect x=\"9.2\" y=\"4.2\" width=\"5.4\" height=\"5.4\" rx=\"1.1\" fill=\"currentColor\"/><rect x=\"4.8\" y=\"8.8\" width=\"5.6\" height=\"5.6\" rx=\"1.1\" stroke=\"currentColor\" stroke-width=\"1.7\" fill=\"none\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_graph:slot0",  "demo:agent_graph:slot1",
    "demo:agent_graph:slot2",  "demo:agent_graph:slot3",
    "demo:agent_graph:slot4",  "demo:agent_graph:slot5",
    "demo:agent_graph:slot6",  "demo:agent_graph:slot7",
    "demo:agent_graph:slot8",  "demo:agent_graph:slot9",
    "demo:agent_graph:slot10", "demo:agent_graph:slot11",
    "demo:agent_graph:slot12", "demo:agent_graph:slot13",
    "demo:agent_graph:slot14", "demo:agent_graph:slot15",
];

// --- UTF-8 Safe Bounded Buffer & Comparison Helpers ---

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

fn cmp_bytes(lhs: const u8[:], rhs: const u8[:]) -> i64 {
    let n = min(lhs.len, rhs.len);
    var idx: i64 = 0;
    while idx < n {
        if lhs[idx] < rhs[idx] { return -1; }
        if lhs[idx] > rhs[idx] { return 1; }
        idx += 1;
    }
    if lhs.len < rhs.len { return -1; }
    if lhs.len > rhs.len { return 1; }
    0
}

fn format_fixed_f64(value: f64, decimals: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let safe: f64 = if is_finite(value) { value } else { 0.0 };
    let dec = max(0, min(6, decimals));
    var scale: i64 = 1;
    var di: i64 = 0;
    while di < dec {
        scale *= 10;
        di += 1;
    }
    let neg = safe < 0.0;
    let av = if neg { -safe } else { safe };
    let scaled: i64 = floor(av * scale + 0.5) as i64;
    let whole: i64 = scaled / scale;
    let frac: i64 = scaled % scale;
    if neg && scaled > 0 {
        out.push('-');
    }
    var rev: u8[..24] = [];
    if whole == 0 {
        rev.push('0');
    } else {
        var tmp = whole;
        while tmp > 0 {
            rev.push(('0' + (tmp % 10)) as u8);
            tmp /= 10;
        }
    }
    var ri = rev.len - 1;
    while ri >= 0 {
        out.push(rev[ri]);
        ri -= 1;
    }
    if dec > 0 {
        out.push('.');
        var fdigits: u8[..8] = [];
        var ftmp = frac;
        var fi: i64 = 0;
        while fi < dec {
            fdigits.push(('0' + (ftmp % 10)) as u8);
            ftmp /= 10;
            fi += 1;
        }
        var fj = dec - 1;
        while fj >= 0 {
            out.push(fdigits[fj]);
            fj -= 1;
        }
    }
    out
}

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_graph.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "g-card") }
fn stage_eid(base: u64) -> u64 { eid_key(base, "g-stage") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "g-loading") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "g-empty") }
fn burst_btn_eid(base: u64) -> u64 { eid_key(base, "g-burst-btn") }
fn wait_chip_eid(base: u64) -> u64 { eid_key(base, "g-wait-chip") }
fn err_chip_eid(base: u64) -> u64 { eid_key(base, "g-err-chip") }
fn cpm_eid(base: u64) -> u64 { eid_key(base, "g-cpm") }
fn total_cost_eid(base: u64) -> u64 { eid_key(base, "g-total-cost") }
fn node_btn_eid(base: u64, node_id: const u8[:]) -> u64 { eid_key(base, str("gnode-", node_id)) }
fn node_op_eid(base: u64, node_id: const u8[:]) -> u64 { eid_key(base, str("gn-op-", node_id)) }
fn node_chk_eid(base: u64, node_id: const u8[:]) -> u64 { eid_key(base, str("gn-chk-", node_id)) }
fn modal_pres_eid(base: u64) -> u64 { eid_key(base, "gmodal-pres") }
fn modal_scrim_eid(base: u64) -> u64 { eid_key(base, "gmodal-scrim") }
fn modal_vtx_eid(base: u64) -> u64 { eid_key(base, "gmodal-vtx") }
fn modal_dlg_eid(base: u64) -> u64 { eid_key(base, "gnode-dialog") }
fn modal_close_eid(base: u64) -> u64 { eid_key(base, "gclose-dlg") }
fn modal_decline_eid(base: u64) -> u64 { eid_key(base, "g-decline") }
fn modal_approve_eid(base: u64) -> u64 { eid_key(base, "g-approve") }
fn dlg_chk_eid(base: u64, node_id: const u8[:]) -> u64 { eid_key(base, str("gdlg-chk-", node_id)) }
fn dlg_st_eid(base: u64, node_id: const u8[:]) -> u64 { eid_key(base, str("gdlg-st-", node_id)) }
fn dlg_calls_eid(base: u64, node_id: const u8[:]) -> u64 { eid_key(base, str("gdlg-calls-", node_id)) }
fn dlg_cost_eid(base: u64, node_id: const u8[:]) -> u64 { eid_key(base, str("gdlg-cost-", node_id)) }
fn toast_eid(base: u64) -> u64 { eid_key(base, "g-toast") }

fn edge_vis_eid(base: u64, a: const u8[:], b: const u8[:]) -> u64 {
    if cmp_bytes(a, b) <= 0 {
        return eid_key(base, str("ge-vis-", a, "-", b));
    }
    eid_key(base, str("ge-vis-", b, "-", a))
}

fn edge_spot_eid(base: u64, a: const u8[:], b: const u8[:]) -> u64 {
    if cmp_bytes(a, b) <= 0 {
        return eid_key(base, str("ge-spt-", a, "-", b));
    }
    eid_key(base, str("ge-spt-", b, "-", a))
}

// --- Public API Types (1:1 Rust Parity with agent_graph.rs) ---

// Category of a node inside `AgentGraph`.
enum GraphNodeKind {
    Agent,
    Tool,
    User,
}

// Runtime status of a `GraphNode` inside `AgentGraph`.
enum GraphNodeStatus {
    Idle,
    Working,
    Waiting,
    Error,
    Done,
}

fn label(st: GraphNodeStatus, ui: const kui_ui::Ui&) -> const u8[:] {
    match st {
        Idle => kui::tr(ui, "Idle", "空闲"),
        Working => kui::tr(ui, "Working", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Error => kui::tr(ui, "Failed", "失败"),
        Done => kui::tr(ui, "Done", "已完成"),
    }
}

fn status_label(ui: const kui_ui::Ui&, st: GraphNodeStatus) -> const u8[:] {
    st.label(ui)
}

// Outcome or flight phase of a `GraphCall` in `AgentGraph`.
enum GraphCallStatus {
    Pending,
    Ok,
    NeedsYou,
    Error,
}

// Visual channel of a traveling call/answer pulse or landing ripple.
enum PulseKind {
    Call,
    Answer,
    NeedsYou,
    Failed,
}

// One agent, tool, or user vertex in `AgentGraph`.
struct GraphNode {
    id: u8[..48] = [],
    name: u8[..64] = [],
    has_short: bool = false,
    short: u8[..48] = [],
    kind: GraphNodeKind = GraphNodeKind.Agent,
    detail: u8[..64] = [],
    status: GraphNodeStatus = GraphNodeStatus.Working,
    doing: u8[..160] = [],
    has_ask: bool = false,
    ask: u8[..192] = [],
    cost: f64 = 0.0,
    lead: bool = false,
    has_pos: bool = false,
    pos_x: f32 = 0.50,
    pos_y: f32 = 0.50,
}

fn node_new(
    id: const u8[:],
    name: const u8[:],
    kind: GraphNodeKind = GraphNodeKind.Agent,
    status: GraphNodeStatus = GraphNodeStatus.Working,
) -> GraphNode {
    GraphNode {
        id: buf48(id),
        name: buf64(name),
        has_short: false,
        short: [],
        kind: kind,
        detail: [],
        status: status,
        doing: [],
        has_ask: false,
        ask: [],
        cost: 0.0,
        lead: false,
        has_pos: false,
        pos_x: 0.50,
        pos_y: 0.50,
    }
}

fn with_short(node: GraphNode, short_lbl: const u8[:]) -> GraphNode {
    var out = node;
    out.has_short = short_lbl.len > 0;
    out.short = buf48(short_lbl);
    out
}

fn with_detail(node: GraphNode, detail_txt: const u8[:]) -> GraphNode {
    var out = node;
    out.detail = buf64(detail_txt);
    out
}

fn with_doing(node: GraphNode, doing_txt: const u8[:]) -> GraphNode {
    var out = node;
    out.doing = buf160(doing_txt);
    out
}

fn with_ask(node: GraphNode, ask_txt: const u8[:]) -> GraphNode {
    var out = node;
    out.has_ask = ask_txt.len > 0;
    out.ask = buf192(ask_txt);
    out
}

fn with_cost(node: GraphNode, cost_usd: f64) -> GraphNode {
    var out = node;
    out.cost = if is_finite(cost_usd) && cost_usd >= 0.0 { cost_usd } else { 0.0 };
    out
}

fn as_lead(node: GraphNode) -> GraphNode {
    var out = node;
    out.lead = true;
    out
}

fn with_pos(node: GraphNode, nx: f32, ny: f32) -> GraphNode {
    var out = node;
    out.has_pos = true;
    out.pos_x = kui_ui::clampf(nx, 0.06, 0.94);
    out.pos_y = kui_ui::clampf(ny, 0.08, 0.92);
    out
}

// Persistent undirected link between two vertices with dynamic heat & last-touched clock.
struct GraphEdge {
    from: u8[..48] = [],
    to: u8[..48] = [],
    heat: f32 = 0.0,
    touched_at: f64 = 0.0,
}

fn edge_new(from: const u8[:], to: const u8[:], heat: f32 = 0.0, touched_at: f64 = 0.0) -> GraphEdge {
    GraphEdge {
        from: buf48(from),
        to: buf48(to),
        heat: max(0.0, heat),
        touched_at: touched_at,
    }
}

// Recorded tool or agent invocation across an `AgentGraph` link.
struct GraphCall {
    id: u8[..48] = [],
    from: u8[..48] = [],
    to: u8[..48] = [],
    status: GraphCallStatus = GraphCallStatus.Pending,
    label: u8[..96] = [],
    has_ms: bool = false,
    ms: i64 = 0,
}

fn call_new(
    id: const u8[:],
    from: const u8[:],
    to: const u8[:],
    status: GraphCallStatus,
    label_txt: const u8[:],
    ms: i64 = -1,
) -> GraphCall {
    GraphCall {
        id: buf48(id),
        from: buf48(from),
        to: buf48(to),
        status: status,
        label: buf96(label_txt),
        has_ms: ms >= 0,
        ms: if ms >= 0 { ms } else { 0 },
    }
}

// Active traveling call/answer pulse along a circuit link.
struct GraphCallPulse {
    from: u8[..48] = [],
    to: u8[..48] = [],
    kind: PulseKind = PulseKind.Call,
    started_at: f64 = 0.0,
    duration: f32 = 0.92,
}

// Expanding landing ripple emitted when a pulse reaches its target node.
struct GraphRipple {
    node_id: u8[..48] = [],
    kind: PulseKind = PulseKind.Call,
    started_at: f64 = 0.0,
}

// Normalized `(x, y)` coordinates in `0.0..=1.0` computed by `resolve_node_positions`.
struct ResolvedPos {
    id: u8[..48] = [],
    x: f32 = 0.50,
    y: f32 = 0.50,
}

// Typed events emitted by `AgentGraph`.
enum AgentGraphEvent {
    NodeSelected { has_node: bool, node_id: u8[..48] },
    CallDispatched { call: GraphCall },
    Approved { node_id: u8[..48], approved: bool },
}

// Automatic orbital layout matching Rust `resolve_node_positions` (`agent_graph.rs:1958-1984`).
// Pinned nodes keep their `pos`; unpinned `lead` nodes sit at `(0.50, 0.50)`;
// unpinned specialist agents orbit `(0.19, 0.21)` starting at `-PI/4`;
// unpinned tools/users orbit `(0.37, 0.38)` starting at `-PI/2`.
fn resolve_node_positions(nodes: const GraphNode[:]) -> ResolvedPos[..32] {
    var out: ResolvedPos[..32] = [];
    var auto_agents: i64[..32] = [];
    var auto_outer: i64[..32] = [];

    var idx: i64 = 0;
    while idx < nodes.len && out.len < MAX_NODES {
        let item = nodes[idx];
        var rx: f32 = 0.50;
        var ry: f32 = 0.50;
        if item.has_pos {
            rx = item.pos_x;
            ry = item.pos_y;
        } else if item.lead {
            rx = 0.50;
            ry = 0.50;
        } else if item.kind == GraphNodeKind.Agent {
            auto_agents.push(idx);
        } else {
            auto_outer.push(idx);
        }
        out.push(ResolvedPos { id: item.id, x: rx, y: ry });
        idx += 1;
    }

    let na: f64 = max(1, auto_agents.len);
    var ai: i64 = 0;
    while ai < auto_agents.len {
        let node_i = auto_agents[ai];
        let ang = -(PI * 0.25) + (ai / na) * TAU;
        out[node_i].x = (0.50 + 0.19 * cos(ang)) as f32;
        out[node_i].y = (0.50 + 0.21 * sin(ang)) as f32;
        ai += 1;
    }

    let no: f64 = max(1, auto_outer.len);
    var oi: i64 = 0;
    while oi < auto_outer.len {
        let node_i = auto_outer[oi];
        let ang = -(PI * 0.50) + (oi / no) * TAU;
        out[node_i].x = (0.50 + 0.37 * cos(ang)) as f32;
        out[node_i].y = (0.50 + 0.38 * sin(ang)) as f32;
        oi += 1;
    }

    out
}

fn find_pos_idx(coords: const ResolvedPos[:], target: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < coords.len {
        if bytes_eq(coords[idx].id, target) { return idx; }
        idx += 1;
    }
    -1
}

// --- Main AgentGraph State Struct ---

struct AgentGraph {
    id_buf: u8[..64] = [],
    has_custom_title: bool = false,
    title_buf: u8[..96] = [],
    nodes: GraphNode[..32] = [],
    edges: GraphEdge[..64] = [],
    calls: GraphCall[..24] = [],
    custom_data: bool = false,
    has_selected: bool = false,
    selected_id: u8[..48] = [],
    has_last_selected: bool = false,
    last_selected_id: u8[..48] = [],
    has_hovered: bool = false,
    hovered_id: u8[..48] = [],
    pulses: GraphCallPulse[..32] = [],
    ripples: GraphRipple[..32] = [],
    auto_traffic: bool = true,
    demo_tick: i64 = 0,
    last_auto_at: f64 = 0.0,
    has_fixed_height: bool = false,
    fixed_height: f32 = 420.0,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    loading: bool = false,
    empty: bool = false,
    boot_at: f64 = 0.0,
    measured_width: f32 = 760.0,
    last_vp_w: f32 = 0.0,
    event_log: AgentGraphEvent[..16] = [],
}

fn id_str(g: const AgentGraph&) -> const u8[:] {
    if g.id_buf.len > 0 { return g.id_buf; }
    "agent-graph"
}

fn find_node_idx_slice(nodes: const GraphNode[:], target: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < nodes.len {
        if bytes_eq(nodes[idx].id, target) { return idx; }
        idx += 1;
    }
    -1
}

fn find_node_idx(g: const AgentGraph&, target: const u8[:]) -> i64 {
    find_node_idx_slice(g.nodes, target)
}

fn edge_matches_undirected(edge: GraphEdge, a: const u8[:], b: const u8[:]) -> bool {
    (bytes_eq(edge.from, a) && bytes_eq(edge.to, b))
        || (bytes_eq(edge.from, b) && bytes_eq(edge.to, a))
}

fn find_edge_idx_slice(edges: const GraphEdge[:], a: const u8[:], b: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < edges.len {
        if edge_matches_undirected(edges[idx], a, b) { return idx; }
        idx += 1;
    }
    -1
}

fn edge_heat_of(g: const AgentGraph&, a: const u8[:], b: const u8[:]) -> f32 {
    let idx = find_edge_idx_slice(g.edges, a, b);
    if idx < 0 { return 0.0; }
    g.edges[idx].heat
}

fn push_event(g: AgentGraph&, ev: AgentGraphEvent) {
    if g.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < g.event_log.len {
            g.event_log[idx] = g.event_log[idx + 1];
            idx += 1;
        }
        g.event_log.resize(MAX_EVENTS - 1);
    }
    g.event_log.push(ev);
}

fn push_pulse(g: AgentGraph&, pulse: GraphCallPulse) {
    if g.pulses.len >= MAX_PULSES {
        var idx: i64 = 0;
        while idx + 1 < g.pulses.len {
            g.pulses[idx] = g.pulses[idx + 1];
            idx += 1;
        }
        g.pulses.resize(MAX_PULSES - 1);
    }
    g.pulses.push(pulse);
}

fn push_ripple(g: AgentGraph&, ripple: GraphRipple) {
    if g.ripples.len >= MAX_RIPPLES {
        var idx: i64 = 0;
        while idx + 1 < g.ripples.len {
            g.ripples[idx] = g.ripples[idx + 1];
            idx += 1;
        }
        g.ripples.resize(MAX_RIPPLES - 1);
    }
    g.ripples.push(ripple);
}

fn show_toast(g: AgentGraph&, msg: const u8[:]) {
    g.toast_msg = buf96(msg);
    g.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

// --- Default 12-Node Orbital Topology (1:1 with agent_graph.rs:2117-2308) ---

fn default_nodes() -> GraphNode[..32] {
    var out: GraphNode[..32] = [];
    out.push(
        node_new("lead", "Orchestrator", GraphNodeKind.Agent, GraphNodeStatus.Working)
            .as_lead()
            .with_short("Lead")
            .with_detail("Opus 5.5")
            .with_doing("Coordinating four specialist agents across the pricing launch.")
            .with_cost(0.08)
            .with_pos(0.50, 0.50),
    );
    out.push(
        node_new("research", "Researcher", GraphNodeKind.Agent, GraphNodeStatus.Working)
            .with_short("Research")
            .with_detail("Sonnet 5.5")
            .with_doing("Reading the pricing pages of five competitors.")
            .with_cost(0.04)
            .with_pos(0.64, 0.35),
    );
    out.push(
        node_new("analyst", "Analyst", GraphNodeKind.Agent, GraphNodeStatus.Working)
            .with_short("Analyst")
            .with_detail("Gemini 3.8 Pro")
            .with_doing("Counting seats and upgrades per plan in warehouse.")
            .with_cost(0.03)
            .with_pos(0.64, 0.66),
    );
    out.push(
        node_new("coder", "Coder", GraphNodeKind.Agent, GraphNodeStatus.Working)
            .with_short("Coder")
            .with_detail("GPT-6 Sol")
            .with_doing("Building the pricing page on a feature branch.")
            .with_cost(0.03)
            .with_pos(0.36, 0.66),
    );
    out.push(
        node_new("writer", "Writer", GraphNodeKind.Agent, GraphNodeStatus.Waiting)
            .with_short("Writer")
            .with_detail("Opus 5.5")
            .with_doing("Drafting enterprise tier SLA & security copy.")
            .with_ask("Approve publishing the 99.99% enterprise SLA commitment to the Notion launch spec?")
            .with_cost(0.02)
            .with_pos(0.36, 0.35),
    );
    out.push(
        node_new("web", "Web search", GraphNodeKind.Tool, GraphNodeStatus.Idle)
            .with_short("Search")
            .with_detail("Search tool")
            .with_doing("Live web indexing & competitor page extraction.")
            .with_pos(0.85, 0.35),
    );
    out.push(
        node_new("notion", "Notion", GraphNodeKind.Tool, GraphNodeStatus.Idle)
            .with_detail("Workspace docs")
            .with_doing("Launch spec & tier matrix documents.")
            .with_pos(0.64, 0.14),
    );
    out.push(
        node_new("hubspot", "HubSpot", GraphNodeKind.Tool, GraphNodeStatus.Idle)
            .with_detail("CRM")
            .with_doing("Enterprise pipeline & deal stage lookups.")
            .with_pos(0.85, 0.66),
    );
    out.push(
        node_new("db", "Database", GraphNodeKind.Tool, GraphNodeStatus.Idle)
            .with_short("DB")
            .with_detail("Analytics SQL")
            .with_doing("Read-only billing & seat telemetry replica.")
            .with_pos(0.64, 0.86),
    );
    out.push(
        node_new("github", "GitHub", GraphNodeKind.Tool, GraphNodeStatus.Idle)
            .with_detail("Repository")
            .with_doing("Pull requests, checks, and preview deploys.")
            .with_pos(0.28, 0.84),
    );
    out.push(
        node_new("slack", "Slack", GraphNodeKind.Tool, GraphNodeStatus.Idle)
            .with_detail("#launch-pricing")
            .with_doing("Team release channel notifications.")
            .with_pos(0.11, 0.35),
    );
    out.push(
        node_new("you", "You", GraphNodeKind.User, GraphNodeStatus.Idle)
            .with_detail("Operator")
            .with_doing("Requested the pricing page launch and approves external commits.")
            .with_pos(0.28, 0.16),
    );
    out
}

fn default_edges(now: f64) -> GraphEdge[..64] {
    var out: GraphEdge[..64] = [];
    out.push(edge_new("you", "lead", 0.0, now));
    out.push(edge_new("lead", "research", 2.4, now));
    out.push(edge_new("lead", "analyst", 0.0, now));
    out.push(edge_new("lead", "coder", 0.0, now));
    out.push(edge_new("lead", "writer", 0.0, now));
    out.push(edge_new("lead", "slack", 0.0, now));
    out.push(edge_new("research", "web", 3.2, now));
    out.push(edge_new("research", "notion", 0.0, now));
    out.push(edge_new("analyst", "hubspot", 0.0, now));
    out.push(edge_new("analyst", "db", 1.8, now));
    out.push(edge_new("coder", "github", 2.0, now));
    out.push(edge_new("writer", "notion", 0.0, now));
    out.push(edge_new("writer", "slack", 0.0, now));
    out.push(edge_new("writer", "you", 0.0, now));
    out
}

fn default_calls() -> GraphCall[..24] {
    var out: GraphCall[..24] = [];
    out.push(call_new("c1", "you", "lead", GraphCallStatus.Ok, "Launch pricing page", 120));
    out.push(call_new("c2", "lead", "research", GraphCallStatus.Ok, "Compare 5 competitors", 340));
    out.push(call_new("c3", "research", "web", GraphCallStatus.Ok, "pricing linear.app", 820));
    out.push(call_new("c4", "research", "web", GraphCallStatus.Ok, "pricing vercel.com", 760));
    out.push(call_new("c5", "lead", "analyst", GraphCallStatus.Ok, "Count seats per tier", 280));
    out.push(call_new("c6", "analyst", "db", GraphCallStatus.Ok, "SELECT seats, plan", 195));
    out.push(call_new("c7", "lead", "coder", GraphCallStatus.Ok, "Scaffold pricing grid", 310));
    out.push(call_new("c8", "coder", "github", GraphCallStatus.Ok, "open PR #418", 450));
    out.push(call_new("c9", "writer", "you", GraphCallStatus.NeedsYou, "Approve enterprise SLA?", -1));
    out
}

fn default_pulses(now: f64) -> GraphCallPulse[..32] {
    var out: GraphCallPulse[..32] = [];
    out.push(GraphCallPulse {
        from: buf48("research"),
        to: buf48("web"),
        kind: PulseKind.Call,
        started_at: now,
        duration: 0.95,
    });
    out.push(GraphCallPulse {
        from: buf48("db"),
        to: buf48("analyst"),
        kind: PulseKind.Answer,
        started_at: now,
        duration: 1.05,
    });
    out.push(GraphCallPulse {
        from: buf48("writer"),
        to: buf48("you"),
        kind: PulseKind.NeedsYou,
        started_at: now,
        duration: 1.15,
    });
    out
}

// --- Public Constructor, Builders, Queries & Mutators (1:1 Rust Parity) ---

// Create a live `AgentGraph` with 5 agents, 6 tools, 1 user node, and active call traffic.
fn new(id: const u8[:] = "agent-graph") -> AgentGraph {
    let clean_id = if id.len > 0 { id } else { "agent-graph" };
    let now = kui_ui::now_secs();
    AgentGraph {
        id_buf: buf64(clean_id),
        has_custom_title: false,
        title_buf: [],
        nodes: default_nodes(),
        edges: default_edges(now),
        calls: default_calls(),
        custom_data: false,
        has_selected: false,
        selected_id: [],
        has_last_selected: false,
        last_selected_id: [],
        has_hovered: false,
        hovered_id: [],
        pulses: default_pulses(now),
        ripples: [],
        auto_traffic: true,
        demo_tick: 0,
        last_auto_at: now,
        has_fixed_height: false,
        fixed_height: 420.0,
        toast_msg: [],
        toast_timer: kui::ProToastTimer {},
        loading: false,
        empty: false,
        boot_at: now,
        measured_width: 760.0,
        last_vp_w: 0.0,
        event_log: [],
    }
}

fn with_title(g: AgentGraph, title: const u8[:]) -> AgentGraph {
    var out = g;
    out.has_custom_title = true;
    out.title_buf = buf96(title);
    out
}

fn with_nodes(g: AgentGraph, items: const GraphNode[:]) -> AgentGraph {
    var out = g;
    out.custom_data = true;
    out.nodes.resize(0);
    if items.len == 0 {
        out.empty = true;
    } else {
        out.empty = false;
        let cap = min(items.len, MAX_NODES);
        var idx: i64 = 0;
        while idx < cap {
            out.nodes.push(items[idx]);
            idx += 1;
        }
    }
    out.pulses.resize(0);
    out.ripples.resize(0);
    if out.has_selected && find_node_idx_slice(out.nodes, out.selected_id) < 0 {
        out.has_selected = false;
        out.selected_id.resize(0);
    }
    if out.has_last_selected && find_node_idx_slice(out.nodes, out.last_selected_id) < 0 {
        out.has_last_selected = false;
        out.last_selected_id.resize(0);
    }
    if out.has_hovered && find_node_idx_slice(out.nodes, out.hovered_id) < 0 {
        out.has_hovered = false;
        out.hovered_id.resize(0);
    }
    out
}

fn with_edges(g: AgentGraph, items: const GraphEdge[:]) -> AgentGraph {
    var out = g;
    out.edges.resize(0);
    let now = kui_ui::now_secs();
    let cap = min(items.len, MAX_EDGES);
    var idx: i64 = 0;
    while idx < cap {
        var edge = items[idx];
        if edge.heat > 0.0 && edge.touched_at <= 0.0 {
            edge.touched_at = now;
        }
        out.edges.push(edge);
        idx += 1;
    }
    out
}

fn with_calls(g: AgentGraph, items: const GraphCall[:]) -> AgentGraph {
    var out = g;
    out.calls.resize(0);
    let start = if items.len > MAX_CALLS { items.len - MAX_CALLS } else { 0 };
    var idx = start;
    while idx < items.len {
        out.calls.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_auto_traffic(g: AgentGraph, enabled: bool) -> AgentGraph {
    var out = g;
    out.auto_traffic = enabled;
    if !enabled {
        out.pulses.resize(0);
    }
    out
}

fn with_height(g: AgentGraph, height: f32) -> AgentGraph {
    var out = g;
    out.has_fixed_height = true;
    out.fixed_height = max(240.0, height);
    out
}

fn with_loading(g: AgentGraph, loading: bool) -> AgentGraph {
    var out = g;
    out.loading = loading;
    out
}

fn with_empty(g: AgentGraph, empty: bool) -> AgentGraph {
    var out = g;
    out.empty = empty;
    out
}

// --- Public Queries ---

fn selected_node_id(g: const AgentGraph&) -> const u8[:] {
    if g.has_selected { return g.selected_id; }
    ""
}

fn total_cost(g: const AgentGraph&) -> f64 {
    var sum: f64 = 0.0;
    var idx: i64 = 0;
    while idx < g.nodes.len {
        sum += g.nodes[idx].cost;
        idx += 1;
    }
    sum
}

fn calls_per_minute(g: const AgentGraph&) -> i64 {
    g.calls.len
}

fn is_loading(g: const AgentGraph&) -> bool {
    g.loading
}

fn is_empty(g: const AgentGraph&) -> bool {
    g.empty || g.nodes.len == 0
}

// --- Public Mutators ---

fn set_loading(g: AgentGraph&, loading: bool) {
    g.loading = loading;
}

fn set_empty(g: AgentGraph&, empty: bool) {
    g.empty = empty;
}

// Select a node by id (or pass `""` to close the inspector modal).
fn select_node(g: AgentGraph&, node_id: const u8[:]) {
    let valid = node_id.len > 0 && find_node_idx(g, node_id) >= 0;
    if valid {
        g.has_last_selected = true;
        g.last_selected_id = buf48(node_id);
    }
    let changed = if valid {
        !g.has_selected || !bytes_eq(g.selected_id, node_id)
    } else {
        g.has_selected
    };
    if changed {
        g.has_selected = valid;
        if valid {
            g.selected_id = buf48(node_id);
        } else {
            g.selected_id.resize(0);
        }
        push_event(g, AgentGraphEvent.NodeSelected {
            has_node: g.has_selected,
            node_id: g.selected_id,
        });
    }
}

// Record a new `GraphCall`, thicken its link (adding the edge if absent), launch outbound/return pulse,
// and maintain the rolling 24-call window.
fn record_call(g: AgentGraph&, call: GraphCall, reduced: bool = false) {
    let now = kui_ui::now_secs();
    var edge_i = find_edge_idx_slice(g.edges, call.from, call.to);
    if edge_i < 0 && g.edges.len < MAX_EDGES {
        edge_i = g.edges.len;
        g.edges.push(edge_new(call.from, call.to, 0.0, now));
    }
    if edge_i >= 0 {
        g.edges[edge_i].heat = min(4.0, g.edges[edge_i].heat + 1.15);
        g.edges[edge_i].touched_at = now;
    }

    if !reduced && !kui::disabled_motion() {
        let pkind = match call.status {
            Pending => PulseKind.Call,
            Ok => PulseKind.Answer,
            NeedsYou => PulseKind.NeedsYou,
            Error => PulseKind.Failed,
        };
        let is_answer = call.status == GraphCallStatus.Ok;
        let src = if is_answer { call.to } else { call.from };
        let dst = if is_answer { call.from } else { call.to };
        push_pulse(g, GraphCallPulse {
            from: src,
            to: dst,
            kind: pkind,
            started_at: now,
            duration: 0.90,
        });
    }

    if g.calls.len >= MAX_CALLS {
        var ci: i64 = 0;
        while ci + 1 < g.calls.len {
            g.calls[ci] = g.calls[ci + 1];
            ci += 1;
        }
        g.calls.resize(MAX_CALLS - 1);
    }
    g.calls.push(call);
    push_event(g, AgentGraphEvent.CallDispatched { call: call });
}

// Fire one burst call across the topology, billing +$0.01 to the calling agent.
fn trigger_call_burst(g: AgentGraph&, reduced: bool = false) {
    g.demo_tick += 1;
    let idx = g.demo_tick;
    let slot = idx % 5;

    var s_from: const u8[:] = "research";
    var s_to: const u8[:] = "web";
    var s_status = GraphCallStatus.Pending;
    var s_label: const u8[:] = "pricing figma.com/enterprise";
    var s_ms: i64 = -1;

    if slot == 1 {
        s_from = "research";
        s_to = "web";
        s_status = GraphCallStatus.Ok;
        s_label = "200 OK · 5 tiers parsed";
        s_ms = 640;
    } else if slot == 2 {
        s_from = "coder";
        s_to = "github";
        s_status = GraphCallStatus.Ok;
        s_label = "push feat/pricing-grid";
        s_ms = 410;
    } else if slot == 3 {
        s_from = "analyst";
        s_to = "db";
        s_status = GraphCallStatus.Ok;
        s_label = "SELECT plan, seats FROM orgs";
        s_ms = 190;
    } else if slot == 4 {
        s_from = "lead";
        s_to = "analyst";
        s_status = GraphCallStatus.Pending;
        s_label = "Validate annual ARPU lift";
        s_ms = -1;
    }

    let from_i = find_node_idx(g, s_from);
    let to_i = find_node_idx(g, s_to);
    if from_i >= 0 && to_i >= 0 {
        if g.nodes[from_i].kind == GraphNodeKind.Agent {
            g.nodes[from_i].cost += 0.01;
        }
        record_call(g, call_new(str("burst-", idx), s_from, s_to, s_status, s_label, s_ms), reduced);
    }
}

fn localized_default_name_zh(id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if id == "lead" { return "主控编排器"; }
    if id == "research" { return "调研智能体"; }
    if id == "analyst" { return "分析智能体"; }
    if id == "coder" { return "编码智能体"; }
    if id == "writer" { return "文案智能体"; }
    if id == "web" { return "网页检索"; }
    if id == "db" { return "数据库"; }
    if id == "you" { return "你"; }
    fallback
}

fn tr_graph_name(ui: const kui_ui::Ui&, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese {
        return localized_default_name_zh(id, fallback);
    }
    if id == "lead" { return "Orchestrator"; }
    if id == "research" { return "Researcher"; }
    if id == "analyst" { return "Analyst"; }
    if id == "coder" { return "Coder"; }
    if id == "writer" { return "Writer"; }
    if id == "web" { return "Web search"; }
    if id == "db" { return "Database"; }
    if id == "you" { return "You"; }
    fallback
}

// Approve or decline ANY amber `Waiting` agent node by id (1:1 with Rust `approve_node`).
fn approve_node(
    g: AgentGraph&,
    node_id: const u8[:],
    approved: bool,
    zh: bool = false,
    reduced: bool = false,
) {
    let target = buf48(node_id);
    var node_name = buf64(node_id);
    let idx = find_node_idx(g, target);
    if idx >= 0 {
        if zh && !g.custom_data {
            node_name = buf64(localized_default_name_zh(g.nodes[idx].id, g.nodes[idx].name));
        } else {
            node_name = g.nodes[idx].name;
        }
        g.nodes[idx].status = if approved { GraphNodeStatus.Working } else { GraphNodeStatus.Idle };
        g.nodes[idx].has_ask = false;
        g.nodes[idx].ask.resize(0);
        if approved {
            g.nodes[idx].doing = buf160(if zh {
                "正在将已批准的企业版文案同步至 Notion"
            } else {
                "Publishing approved enterprise copy to Notion"
            });
        } else {
            g.nodes[idx].doing = buf160(if zh {
                "已暂停，等待修订文案"
            } else {
                "Paused awaiting revised wording"
            });
        }
        g.nodes[idx].cost += 0.02;
    }

    if !reduced && !kui::disabled_motion() && find_node_idx(g, "you") >= 0 && idx >= 0 {
        push_pulse(g, GraphCallPulse {
            from: buf48("you"),
            to: target,
            kind: if approved { PulseKind.Answer } else { PulseKind.NeedsYou },
            started_at: kui_ui::now_secs(),
            duration: 0.88,
        });
    }

    g.has_selected = false;
    g.selected_id.resize(0);

    let verb = if approved {
        if zh { "已批准" } else { "Approved" }
    } else {
        if zh { "已拒绝" } else { "Declined" }
    };
    show_toast(g, str(verb, " ", node_name));

    push_event(g, AgentGraphEvent.Approved {
        node_id: target,
        approved: approved,
    });
}

// Decline ANY waiting agent node by id (convenience wrapper matching `approve_node(..., false)`).
fn decline_node(g: AgentGraph&, node_id: const u8[:], zh: bool = false, reduced: bool = false) {
    approve_node(g, node_id, false, zh, reduced);
}

// Step live traffic simulation: advance pulses -> landing ripples, expire ripples after 0.60s,
// decay quiet edge heat after 3.5s, and dispatch periodic background flights every 1.55s.
// Returns `true` when animation frames are needed.
fn step_simulation(g: AgentGraph&, reduced: bool = false) -> bool {
    if reduced || kui::disabled_motion() {
        g.pulses.resize(0);
        g.ripples.resize(0);
        return false;
    }

    let now = kui_ui::now_secs();

    // Retain active pulses; spawn ripples for landed pulses
    var kept_pulses: GraphCallPulse[..32] = [];
    var pi: i64 = 0;
    while pi < g.pulses.len {
        let pl = g.pulses[pi];
        let age = (now - pl.started_at) as f32;
        if age >= pl.duration {
            push_ripple(g, GraphRipple {
                node_id: pl.to,
                kind: pl.kind,
                started_at: now,
            });
        } else {
            kept_pulses.push(pl);
        }
        pi += 1;
    }
    g.pulses = kept_pulses;

    // Expire ripples older than 0.60s
    var kept_ripples: GraphRipple[..32] = [];
    var ri: i64 = 0;
    while ri < g.ripples.len {
        let rp = g.ripples[ri];
        let age = (now - rp.started_at) as f32;
        if age >= 0.0 && age < 0.60 {
            kept_ripples.push(rp);
        }
        ri += 1;
    }
    g.ripples = kept_ripples;

    // Decay link heat smoothly after 3.5s of quiet
    var ei: i64 = 0;
    while ei < g.edges.len {
        if g.edges[ei].heat > 0.0 {
            let quiet = (now - g.edges[ei].touched_at) as f32;
            if quiet > 3.5 {
                g.edges[ei].heat = max(0.0, g.edges[ei].heat - 0.03);
            }
            if g.edges[ei].heat <= 0.04 {
                g.edges[ei].heat = 0.0;
            }
        }
        ei += 1;
    }

    // Periodic background call & answer flights across all 8 scripted legs (1.55s interval)
    if g.auto_traffic && ((now - g.last_auto_at) as f32) >= 1.55 {
        g.last_auto_at = now;
        g.demo_tick += 1;
        let step = g.demo_tick % 8;

        var f_id: const u8[:] = "lead";
        var t_id: const u8[:] = "research";
        var pkind = PulseKind.Call;

        if step == 1 {
            f_id = "research";
            t_id = "web";
            pkind = PulseKind.Call;
        } else if step == 2 {
            f_id = "web";
            t_id = "research";
            pkind = PulseKind.Answer;
        } else if step == 3 {
            f_id = "coder";
            t_id = "github";
            pkind = PulseKind.Call;
        } else if step == 4 {
            f_id = "github";
            t_id = "coder";
            pkind = PulseKind.Answer;
        } else if step == 5 {
            f_id = "analyst";
            t_id = "db";
            pkind = PulseKind.Call;
        } else if step == 6 {
            f_id = "db";
            t_id = "analyst";
            pkind = PulseKind.Answer;
        } else if step == 7 {
            f_id = "research";
            t_id = "lead";
            pkind = PulseKind.Answer;
        }

        if find_node_idx(g, f_id) >= 0 && find_node_idx(g, t_id) >= 0 {
            let edge_i = find_edge_idx_slice(g.edges, f_id, t_id);
            if edge_i >= 0 {
                g.edges[edge_i].heat = min(3.8, g.edges[edge_i].heat + 0.85);
                g.edges[edge_i].touched_at = now;
            }
            push_pulse(g, GraphCallPulse {
                from: buf48(f_id),
                to: buf48(t_id),
                kind: pkind,
                started_at: now,
                duration: 0.92,
            });
        }
    }

    var any_working = false;
    var ni: i64 = 0;
    while ni < g.nodes.len {
        let st = g.nodes[ni].status;
        if st == GraphNodeStatus.Working || st == GraphNodeStatus.Waiting {
            any_working = true;
            break;
        }
        ni += 1;
    }

    any_working || g.pulses.len > 0 || g.ripples.len > 0
}

// --- Shared Visual, Shadow, Tactile & Rolling Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn was_activated(ui: const kui_ui::Ui&, eid: u64) -> bool {
    if ui.was_clicked(eid) { return true; }
    if ui.is_focused(eid) && (
        ui.key_pressed_named("Return")
        || ui.key_pressed_named("Enter")
        || ui.key_pressed_named("Space")
        || ui.key_pressed_named(" ")
    ) {
        return true;
    }
    false
}

fn rolling_number_el(
    ui: kui_ui::Ui&,
    eid: u64,
    value: f64,
    decimals: i64,
    prefix: const u8[:],
    suffix: const u8[:],
    font_size: f32,
    medium: bool,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let safe: f64 = if is_finite(value) { value } else { 0.0 };
    let shown, dy = kui::pro_rolling_value(ui, eid, safe);
    let num_s = format_fixed_f64(shown, decimals);
    var txt_el = kui_ui::text_el(ui, str(prefix, num_s, suffix))
        .relative()
        .top(dy)
        .text_size(font_size)
        .text_color(color)
        .whitespace_nowrap();
    if medium { txt_el = txt_el.font_medium(); }
    txt_el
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
        .flex_row()
        .items_center()
        .justify_center()
        .child(content);

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .flex_none()
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_small_action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label_txt: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    primary: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let rest_bg = if primary { p.primary } else { p.card };
    let hov_bg = if primary { kui::pro_mix_color(p.primary, p.on_primary, 0.12) } else { p.chip_hover };
    let rest_bdr = if primary { kgpui::transparent_black() } else { p.line_strong };
    let hov_bdr = if primary { kgpui::transparent_black() } else { p.line_strong };
    let fg = if primary { p.on_primary } else { p.ink };

    var row = kui_ui::div(ui)
        .h(28.0)
        .px_pad(9.0)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        row = row.child(kui::pro_icon(ui, icon, 13.0, fg));
    }
    row = row.child(
        kui_ui::text_el(ui, label_txt)
            .text_size(12.5)
            .font_medium()
            .text_color(fg)
            .whitespace_nowrap(),
    );

    build_tactile_btn(ui, eid, label_txt, 7.0, rest_bg, hov_bg, rest_bdr, hov_bdr, false, row, p, rm)
}

fn build_close_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    side: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let face_bg = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg = kui::pro_mix_color(p.muted, p.ink, hov * 0.75);
    let icon_px = kui_ui::clampf(round(side * 0.56), 12.0, 16.0) * (if rm { 1.0 } else { 1.0 - 0.08 * prs });

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(side)
        .flex_none()
        .rounded(7.0)
        .bg(face_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, icon_px, fg))
}

// --- Circuit Geometry & Vector Streak Painting (libtcc -O2 safe) ---

fn build_circuit_polyline(x0: f32, y0: f32, x1: f32, y1: f32, radius: f32) -> kgpui::Point[..32] {
    var pts: kgpui::Point[..32] = [];
    let dx = x1 - x0;
    let dy = y1 - y0;
    if abs(dx) < 2.5 || abs(dy) < 2.5 {
        var i: i64 = 0;
        while i <= 16 {
            let t = (i as f32) / 16.0;
            pts.push(kui_ui::point(x0 + dx * t, y0 + dy * t));
            i += 1;
        }
        return pts;
    }

    let r = max(1.0, min(radius, min(abs(dx) * 0.45, abs(dy) * 0.45)));
    let sx: f32 = if dx > 0.0 { 1.0 } else { -1.0 };
    let sy: f32 = if dy > 0.0 { 1.0 } else { -1.0 };
    let bx = x0;
    let by = y1 - sy * r;
    let dxp = x0 + sx * r;
    let dyp = y1;

    var k1: i64 = 0;
    while k1 <= 8 {
        let u = (k1 as f32) / 8.0;
        pts.push(kui_ui::point(x0, y0 + (by - y0) * u));
        k1 += 1;
    }
    var k2: i64 = 1;
    while k2 <= 6 {
        let u = (k2 as f32) / 6.0;
        let inv = 1.0 - u;
        let px_v = inv * inv * bx + 2.0 * inv * u * x0 + u * u * dxp;
        let py_v = inv * inv * by + 2.0 * inv * u * y1 + u * u * dyp;
        pts.push(kui_ui::point(px_v, py_v));
        k2 += 1;
    }
    var k3: i64 = 1;
    while k3 <= 10 {
        let u = (k3 as f32) / 10.0;
        pts.push(kui_ui::point(dxp + (x1 - dxp) * u, dyp));
        k3 += 1;
    }
    pts
}

fn paint_polyline_streak(
    dl: kui_ui::DrawList&,
    pts: const kgpui::Point[:],
    u: f32,
    col: kgpui::Hsla,
    hollow_head: bool,
    card_bg: kgpui::Hsla,
) {
    if pts.len < 2 { return; }
    let n = (pts.len - 1) as f32;
    let head = u * n;
    let tail_span = max(3.0, n * 0.28);
    var seg = kui_ui::PathBuilder { .. };
    var idx: i64 = 0;
    while idx < pts.len - 1 {
        let pos = (idx as f32) + 0.5;
        let behind = head - pos;
        if behind >= -0.6 && behind <= tail_span {
            let falloff = if behind < 0.0 {
                kui_ui::clamp01(1.0 + behind / 0.6)
            } else {
                kui_ui::clamp01(1.0 - behind / tail_span)
            };
            let alpha = falloff * falloff;
            seg.reset();
            seg.move_to(pts[idx]);
            seg.line_to(pts[idx + 1]);
            seg.stroke_into(dl, 2.2 + 1.0 * alpha, col.opacity(alpha), true);
        }
        idx += 1;
    }

    var h_idx = floor(head) as i64;
    if h_idx < 0 { h_idx = 0; }
    if h_idx > pts.len - 2 { h_idx = pts.len - 2; }
    let frac = kui_ui::clamp01(head - h_idx);
    let hx = pts[h_idx].x + (pts[h_idx + 1].x - pts[h_idx].x) * frac;
    let hy = pts[h_idx].y + (pts[h_idx + 1].y - pts[h_idx].y) * frac;
    let r: f32 = if hollow_head { 3.6 } else { 3.1 };
    seg.reset();
    seg.add_circle(hx, hy, r, 14);
    seg.fill_into(dl, col);
    if hollow_head {
        seg.reset();
        seg.add_circle(hx, hy, 1.8, 12);
        seg.fill_into(dl, card_bg);
    }
}

fn pulse_color(kind: PulseKind, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Call => p.blue,
        Answer => p.green,
        NeedsYou => p.amber,
        Failed => p.red,
    }
}

fn render_node_glyph(
    ui: kui_ui::Ui&,
    node: const GraphNode&,
    side: f32,
    p: kui::ProPalette,
    in_dialog: bool = false,
) -> kui_ui::El {
    match node.kind {
        User => {
            let col = if in_dialog { p.ink } else { p.on_primary };
            kui_ui::svg_el(ui, OPERATOR_MARK_SVG, side, 20.0, col)
        },
        Agent => {
            if kui::contains_ci(node.detail, "opus")
                || kui::contains_ci(node.detail, "sonnet")
                || kui::contains_ci(node.detail, "haiku")
                || kui::contains_ci(node.detail, "claude")
            {
                return kui::brand_mark_el(ui, kui::BrandMark.Claude, side, p.ink);
            }
            if kui::contains_ci(node.detail, "gemini") {
                return kui::brand_mark_el(ui, kui::BrandMark.Gemini, side, p.ink);
            }
            if kui::contains_ci(node.detail, "deepseek") {
                return kui::brand_mark_el(ui, kui::BrandMark.DeepSeek, side, p.ink);
            }
            if kui::contains_ci(node.detail, "mistral") {
                return kui::brand_mark_el(ui, kui::BrandMark.Mistral, side, p.ink);
            }
            if kui::contains_ci(node.detail, "qwen") {
                return kui::brand_mark_el(ui, kui::BrandMark.Qwen, side, p.ink);
            }
            if kui::contains_ci(node.detail, "llama") || kui::contains_ci(node.detail, "meta") {
                return kui::brand_mark_el(ui, kui::BrandMark.Meta, side, p.ink);
            }
            if kui::contains_ci(node.detail, "grok") || kui::contains_ci(node.detail, "xai") {
                return kui::brand_mark_el(ui, kui::BrandMark.XAi, side, p.ink);
            }
            kui::brand_mark_el(ui, kui::BrandMark.OpenAi, side, p.ink)
        },
        Tool => {
            if bytes_eq(node.id, "web")
                || kui::contains_ci(node.name, "search")
                || kui::contains_ci(node.name, "web")
            {
                return kui::pro_icon(ui, kui::ProIcon.Search, side, p.blue);
            }
            if bytes_eq(node.id, "db")
                || kui::contains_ci(node.name, "database")
                || kui::contains_ci(node.name, "postgres")
                || kui::contains_ci(node.name, "db")
            {
                return kui::pro_icon(ui, kui::ProIcon.Database, side, p.teal);
            }
            let bm, ok = kui::infer_app_brand(node.name);
            if ok {
                return kui::brand_mark_el(ui, bm, side, p.ink);
            }
            let art = kui::pro_app_artwork(node.name);
            if art.len > 0 {
                return kui_ui::svg_el(ui, art, side, 24.0, p.ink);
            }
            kui::pro_icon(ui, kui::ProIcon.Terminal, side, p.ink)
        },
    }
}

// --- Loop-Safe Extracted Builders (Dynamic Slices + while, libtcc -O2 Safe) ---

struct GraphStats {
    agent_cnt: i64 = 0,
    tool_cnt: i64 = 0,
    wait_cnt: i64 = 0,
    err_cnt: i64 = 0,
    first_wait_idx: i64 = -1,
    first_err_idx: i64 = -1,
    lead_idx: i64 = -1,
    total_cost: f64 = 0.0,
}

fn compute_graph_stats(nodes: const GraphNode[:]) -> GraphStats {
    var st = GraphStats {};
    var idx: i64 = 0;
    while idx < nodes.len {
        let item = nodes[idx];
        if item.kind == GraphNodeKind.Agent { st.agent_cnt += 1; }
        if item.kind == GraphNodeKind.Tool { st.tool_cnt += 1; }
        if item.status == GraphNodeStatus.Waiting {
            st.wait_cnt += 1;
            if st.first_wait_idx < 0 { st.first_wait_idx = idx; }
        }
        if item.status == GraphNodeStatus.Error {
            st.err_cnt += 1;
            if st.first_err_idx < 0 { st.first_err_idx = idx; }
        }
        if item.lead && st.lead_idx < 0 {
            st.lead_idx = idx;
        }
        st.total_cost += item.cost;
        idx += 1;
    }
    st
}

fn is_neighbor_slice(edges: const GraphEdge[:], focus_id: const u8[:], node_id: const u8[:]) -> bool {
    if focus_id.len == 0 { return true; }
    if bytes_eq(focus_id, node_id) { return true; }
    var idx: i64 = 0;
    while idx < edges.len {
        if edge_matches_undirected(edges[idx], focus_id, node_id) { return true; }
        idx += 1;
    }
    false
}

fn poll_node_interactions(
    nodes: const GraphNode[:],
    ui: const kui_ui::Ui&,
    base: u64,
) -> i64, i64 {
    var clicked_idx: i64 = -1;
    var hovered_idx: i64 = -1;
    var idx: i64 = 0;
    while idx < nodes.len {
        let nid = node_btn_eid(base, nodes[idx].id);
        if was_activated(ui, nid) && clicked_idx < 0 {
            clicked_idx = idx;
        }
        if ui.is_hovered(nid) {
            hovered_idx = idx;
        }
        idx += 1;
    }
    return clicked_idx, hovered_idx;
}

fn build_network_canvas(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const GraphNode[:],
    edges: const GraphEdge[:],
    pulses: const GraphCallPulse[:],
    ripples: const GraphRipple[:],
    coords: const ResolvedPos[:],
    has_focus: bool,
    focus_id: const u8[:],
    stage_w: f32,
    stage_h: f32,
    now: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // 1. Paint rounded circuit edges with dynamic heat stroke-width & pro_spring_f32 focus spotlight
    var ei: i64 = 0;
    while ei < edges.len {
        let edge = edges[ei];
        let ia = find_node_idx_slice(nodes, edge.from);
        let ib = find_node_idx_slice(nodes, edge.to);
        if ia >= 0 && ib >= 0 && ia < coords.len && ib < coords.len {
            let x0 = coords[ia].x * stage_w;
            let y0 = coords[ia].y * stage_h;
            let x1 = coords[ib].x * stage_w;
            let y1 = coords[ib].y * stage_h;
            let pts = build_circuit_polyline(x0, y0, x1, y1, 8.0);

            let near = !has_focus || bytes_eq(edge.from, focus_id) || bytes_eq(edge.to, focus_id);
            let target_vis: f32 = if near { 1.0 } else { 0.22 };
            let target_spot: f32 = if has_focus && near { 1.0 } else { 0.0 };
            let vis = kui_ui::clamp01(kui::pro_spring_f32(
                ui,
                edge_vis_eid(base, edge.from, edge.to),
                target_vis,
                0.22,
                rm,
            ));
            let spot = kui_ui::clamp01(kui::pro_spring_f32(
                ui,
                edge_spot_eid(base, edge.from, edge.to),
                target_spot,
                0.22,
                rm,
            ));

            let stroke_w = kui_ui::clampf(1.25 + edge.heat * 0.54 + 0.48 * spot, 1.25, 3.6);
            let a_st = nodes[ia].status;
            let b_st = nodes[ib].status;
            let is_err = a_st == GraphNodeStatus.Error || b_st == GraphNodeStatus.Error;
            let is_ask = a_st == GraphNodeStatus.Waiting || b_st == GraphNodeStatus.Waiting;

            let rest_col = if is_err {
                p.red.opacity(0.76 * vis)
            } else if is_ask {
                p.amber.opacity(0.66 * vis)
            } else if edge.heat > 0.3 {
                p.blue.opacity(kui_ui::clampf(0.22 + edge.heat * 0.11, 0.22, 0.62) * vis)
            } else {
                p.line_strong.opacity(0.92 * vis)
            };
            let spot_col = if is_err {
                p.red.opacity(0.90)
            } else if is_ask {
                p.amber.opacity(0.86)
            } else {
                p.blue.opacity(0.80)
            };
            let edge_col = kui::pro_mix_color(rest_col, spot_col, spot * 0.65);

            pb.reset();
            var pt_i: i64 = 0;
            while pt_i < pts.len {
                if pt_i == 0 {
                    pb.move_to(pts[pt_i]);
                } else {
                    pb.line_to(pts[pt_i]);
                }
                pt_i += 1;
            }
            pb.stroke_into(dl, stroke_w + 1.2, edge_col.opacity(edge_col.a * 0.20), false);
            pb.stroke_into(dl, stroke_w, edge_col, false);
        }
        ei += 1;
    }

    // 2. Paint real traveling Call, Answer, NeedsYou & Failed pulses along circuit polylines
    if !rm {
        var pi: i64 = 0;
        while pi < pulses.len {
            let pl = pulses[pi];
            let ia = find_pos_idx(coords, pl.from);
            let ib = find_pos_idx(coords, pl.to);
            if ia >= 0 && ib >= 0 {
                let pts = build_circuit_polyline(
                    coords[ia].x * stage_w,
                    coords[ia].y * stage_h,
                    coords[ib].x * stage_w,
                    coords[ib].y * stage_h,
                    8.0,
                );
                if pts.len >= 2 {
                    let dur = max(0.05, pl.duration);
                    let raw_u = kui_ui::clamp01(((now - pl.started_at) as f32) / dur);
                    let u = kui::pro_ease(raw_u);
                    let col = pulse_color(pl.kind, p);
                    paint_polyline_streak(dl, pts, u, col, pl.kind == PulseKind.Answer, p.card);
                }
            }
            pi += 1;
        }

        // 3. Paint expanding landing ripples on any target node
        var ri: i64 = 0;
        while ri < ripples.len {
            let rp = ripples[ri];
            let ni = find_pos_idx(coords, rp.node_id);
            if ni >= 0 {
                let cx_px = coords[ni].x * stage_w;
                let cy_px = coords[ni].y * stage_h;
                let t = kui_ui::clamp01(((now - rp.started_at) as f32) / 0.60);
                let side = 38.0 + 24.0 * kui::pro_ease(t);
                let alpha = (1.0 - t) * 0.45;
                let rcol = pulse_color(rp.kind, p);
                pb.reset();
                pb.add_rounded_rect(
                    cx_px - side * 0.5,
                    cy_px - side * 0.5,
                    side,
                    side,
                    side * 0.34,
                    side * 0.34,
                );
                pb.stroke_into(dl, 1.2, rcol.opacity(alpha), true);
            }
            ri += 1;
        }
    }

    kui_ui::canvas_el(ui, stage_w, stage_h, dl.vertices).absolute().top(0.0).left(0.0)
}

fn append_node_tiles(
    ui: kui_ui::Ui&,
    canvas_in: kui_ui::El,
    base: u64,
    nodes: const GraphNode[:],
    edges: const GraphEdge[:],
    coords: const ResolvedPos[:],
    custom_data: bool,
    has_focus: bool,
    focus_id: const u8[:],
    has_selected: bool,
    selected_id: const u8[:],
    stage_w: f32,
    stage_h: f32,
    narrow: bool,
    breathe: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var canvas_box = canvas_in;
    let dark_tile = kui_ui::rgb(0x242428);
    let light_tile = kui_ui::rgb(0xffffff);
    let base_tile_bg = if p.dark { dark_tile } else { light_tile };
    let base_tile_bdr = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.09)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.07)
    };

    var idx: i64 = 0;
    while idx < nodes.len && idx < coords.len {
        let node = nodes[idx];
        let nx = coords[idx].x;
        let ny = coords[idx].y;
        let nid = node_btn_eid(base, node.id);

        // Exact Rust tile sizes (`46/38/36/34` desktop, `42/34/32/28` narrow)
        let side: f32 = if node.lead {
            if narrow { 42.0 } else { 46.0 }
        } else if node.kind == GraphNodeKind.Agent {
            if narrow { 34.0 } else { 38.0 }
        } else if node.kind == GraphNodeKind.User {
            if narrow { 32.0 } else { 36.0 }
        } else if narrow {
            28.0
        } else {
            34.0
        };

        let dimmed = has_focus && !is_neighbor_slice(edges, focus_id, node.id);
        let node_op = kui_ui::clamp01(kui::pro_spring_f32(
            ui,
            node_op_eid(base, node.id),
            if dimmed { 0.32 } else { 1.0 },
            0.22,
            rm,
        ));

        let disp_name = if narrow && node.has_short {
            node.short
        } else if custom_data {
            node.name
        } else {
            tr_graph_name(ui, node.id, node.name)
        };

        let disc_bg = if node.kind == GraphNodeKind.User {
            p.primary
        } else if node.status == GraphNodeStatus.Waiting {
            if p.dark { kui_ui::rgb(0x2b2419) } else { kui_ui::rgb(0xfff9ee) }
        } else if node.status == GraphNodeStatus.Error {
            if p.dark { kui_ui::rgb(0x2d1b1b) } else { kui_ui::rgb(0xffefed) }
        } else {
            base_tile_bg
        };
        let disc_bdr = if node.kind == GraphNodeKind.User {
            p.primary
        } else if node.status == GraphNodeStatus.Waiting {
            p.amber.opacity(0.65)
        } else if node.status == GraphNodeStatus.Error {
            p.red.opacity(0.65)
        } else {
            base_tile_bdr
        };
        let hov_border = if node.status == GraphNodeStatus.Waiting { p.amber } else { p.blue };
        let disc_hov_bg = kui::pro_mix_color(disc_bg, p.chip_hover, 0.45);
        let is_sel = has_selected && bytes_eq(selected_id, node.id);
        let tile_r = round(kui_ui::clampf(side * 0.30, 9.0, 14.0));

        var inner_tile = kui_ui::div(ui)
            .size(side)
            .relative()
            .flex_row()
            .items_center()
            .justify_center()
            .child(render_node_glyph(ui, node, round(side * 0.47), p, false));

        if node.status == GraphNodeStatus.Waiting {
            inner_tile = inner_tile.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(-4.0)
                    .right(-4.0)
                    .size(14.0)
                    .rounded_full()
                    .bg(p.amber)
                    .border_1()
                    .border_color(p.panel)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Clock, 9.5, kui_ui::rgb(0x111113))),
            );
        } else if node.status == GraphNodeStatus.Error {
            inner_tile = inner_tile.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(-4.0)
                    .right(-4.0)
                    .size(14.0)
                    .rounded_full()
                    .bg(p.red)
                    .border_1()
                    .border_color(p.panel)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 9.5, kgpui::white())),
            );
        } else if node.status == GraphNodeStatus.Done {
            inner_tile = inner_tile.child(
                kui_ui::div(ui)
                    .absolute()
                    .top(-4.0)
                    .right(-4.0)
                    .child(kui::pro_check_draw(ui, node_chk_eid(base, node.id), true, 14.0, false, p.green)),
            );
        }

        let aria_txt = str(disp_name, ", ", status_label(ui, node.status));
        let disc_btn = build_tactile_btn(
            ui,
            nid,
            aria_txt,
            tile_r,
            disc_bg,
            disc_hov_bg,
            disc_bdr,
            hov_border,
            is_sel,
            inner_tile,
            p,
            rm,
        )
        .size(side)
        .shadow(pro_card_shadow_token(p.dark));

        // Delicate frosted outer rounded-square halo for Agent nodes
        let is_agent = node.kind == GraphNodeKind.Agent;
        let outer_side = if is_agent { side + 10.0 } else { side };
        let node_tile = if is_agent {
            let halo_bg = if node.status == GraphNodeStatus.Waiting {
                p.amber.opacity((if p.dark { 0.08 } else { 0.07 }) + 0.04 * breathe)
            } else if node.status == GraphNodeStatus.Error {
                p.red.opacity(0.09)
            } else {
                p.blue.opacity((if p.dark { 0.08 } else { 0.07 }) + 0.03 * breathe)
            };
            let halo_bdr = if node.status == GraphNodeStatus.Waiting {
                p.amber.opacity((if p.dark { 0.24 } else { 0.22 }) + (if p.dark { 0.10 } else { 0.08 }) * breathe)
            } else if node.status == GraphNodeStatus.Error {
                p.red.opacity(0.24)
            } else {
                p.blue.opacity((if p.dark { 0.17 } else { 0.15 }) + (if p.dark { 0.06 } else { 0.05 }) * breathe)
            };
            kui_ui::div(ui)
                .size(outer_side)
                .p(5.0)
                .rounded(tile_r + 4.5)
                .bg(halo_bg)
                .border_1()
                .border_color(halo_bdr)
                .flex_row()
                .items_center()
                .justify_center()
                .child(disc_btn)
        } else {
            disc_btn
        };

        var label_box = kui_ui::div(ui)
            .px_pad(5.0)
            .py_pad(1.0)
            .rounded(5.0)
            .bg(p.panel.opacity(0.88))
            .flex_col()
            .items_center()
            .child(
                kui_ui::text_el(ui, disp_name)
                    .text_size(if narrow { 11.0 } else { 12.0 })
                    .line_height(15.0)
                    .font_weight(if is_agent { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(if is_agent { p.strong } else { p.text })
                    .whitespace_nowrap(),
            );

        if !narrow {
            if node.status == GraphNodeStatus.Waiting {
                label_box = label_box.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待确认"))
                        .text_size(10.5)
                        .line_height(13.0)
                        .font_medium()
                        .text_color(p.amber_ink)
                        .whitespace_nowrap(),
                );
            } else if node.status == GraphNodeStatus.Error {
                label_box = label_box.child(
                    kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败"))
                        .text_size(10.5)
                        .line_height(13.0)
                        .font_medium()
                        .text_color(p.red_ink)
                        .whitespace_nowrap(),
                );
            } else if is_agent && node.detail.len > 0 {
                label_box = label_box.child(
                    kui_ui::text_el(ui, node.detail)
                        .text_size(10.5)
                        .line_height(13.0)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                );
            }
        }

        let label_above = ny < 0.23;
        let box_w: f32 = if narrow { 88.0 } else { 132.0 };
        let cx_px = nx * stage_w;
        let cy_px = ny * stage_h;
        let top_y = cy_px - (if label_above { 20.0 + outer_side * 0.5 } else { outer_side * 0.5 });

        var node_wrap = kui_ui::div(ui)
            .absolute()
            .left(cx_px - box_w * 0.5)
            .top(top_y)
            .w(box_w)
            .opacity(node_op)
            .flex_col()
            .items_center()
            .gap(3.0);
        if label_above {
            node_wrap = node_wrap.child(label_box).child(node_tile);
        } else {
            node_wrap = node_wrap.child(node_tile).child(label_box);
        }
        canvas_box = canvas_box.child(node_wrap);
        idx += 1;
    }

    canvas_box
}

fn build_related_calls_list(
    ui: kui_ui::Ui&,
    nodes: const GraphNode[:],
    calls: const GraphCall[:],
    custom_data: bool,
    nid: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El, i64 {
    var rel_count: i64 = 0;
    var shown: i64 = 0;
    var list = kui_ui::div(ui)
        .w_full()
        .border_t_1()
        .border_b_1()
        .border_color(p.line)
        .flex_col();

    var ci = calls.len - 1;
    while ci >= 0 {
        let item = calls[ci];
        if bytes_eq(item.from, nid) || bytes_eq(item.to, nid) {
            rel_count += 1;
            if shown < 4 {
                let outgoing = bytes_eq(item.from, nid);
                let peer_id = if outgoing { item.to } else { item.from };
                let p_idx = find_node_idx_slice(nodes, peer_id);
                let peer_name = if p_idx >= 0 {
                    if custom_data {
                        nodes[p_idx].name
                    } else {
                        tr_graph_name(ui, nodes[p_idx].id, nodes[p_idx].name)
                    }
                } else {
                    peer_id
                };

                var r_buf: u8[..24] = [];
                match item.status {
                    Pending => { r_buf.append(kui::tr(ui, "Calling…", "调用中…")); },
                    Error => { r_buf.append(kui::tr(ui, "Failed", "失败")); },
                    NeedsYou => { r_buf.append(kui::tr(ui, "Needs you", "待确认")); },
                    Ok => {
                        if item.has_ms {
                            r_buf.append(str(item.ms, "ms"));
                        } else {
                            r_buf.append("OK");
                        }
                    },
                }
                let r_col = match item.status {
                    Pending => p.blue,
                    Error => p.red_ink,
                    NeedsYou => p.amber_ink,
                    Ok => p.muted,
                };

                var row = kui_ui::div(ui)
                    .w_full()
                    .h(28.0)
                    .flex_row()
                    .items_center()
                    .gap(6.0);
                if shown > 0 {
                    row = row.border_t_1().border_color(p.line_soft);
                }
                row = row
                    .child(kui::pro_icon(
                        ui,
                        if outgoing { kui::ProIcon.ArrowRight } else { kui::ProIcon.ArrowLeft },
                        11.0,
                        p.faint,
                    ))
                    .child(
                        kui_ui::text_el(ui, peer_name)
                            .text_size(11.5)
                            .font_medium()
                            .text_color(p.ink)
                            .whitespace_nowrap(),
                    )
                    .child(
                        kui_ui::text_el(ui, item.label)
                            .flex_1()
                            .min_w_0()
                            .text_size(11.5)
                            .text_color(p.muted)
                            .truncate(),
                    )
                    .child(
                        kui_ui::text_el(ui, r_buf)
                            .flex_none()
                            .text_size(11.5)
                            .text_color(r_col)
                            .whitespace_nowrap(),
                    );
                list = list.child(row);
                shown += 1;
            }
        }
        ci -= 1;
    }

    return list, rel_count;
}

fn build_node_dialog(
    ui: kui_ui::Ui&,
    base: u64,
    nodes: const GraphNode[:],
    calls: const GraphCall[:],
    custom_data: bool,
    node_idx: i64,
    modal_amt: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let node = nodes[node_idx];
    let disp_name = if custom_data {
        node.name
    } else {
        tr_graph_name(ui, node.id, node.name)
    };

    let pill_bg = match node.status {
        Working => p.accent_soft,
        Waiting => p.amber_soft,
        Error => p.red_soft,
        Done => p.green_soft,
        Idle => p.chip,
    };
    let pill_fg = match node.status {
        Working => p.blue,
        Waiting => p.amber_ink,
        Error => p.red_ink,
        Done => p.green_ink,
        Idle => p.muted,
    };

    var name_col = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .child(
            kui_ui::text_el(ui, disp_name)
                .text_size(13.5)
                .font_medium()
                .text_color(p.strong)
                .truncate(),
        );
    if node.detail.len > 0 {
        name_col = name_col.child(
            kui_ui::text_el(ui, node.detail)
                .text_size(11.5)
                .text_color(p.muted)
                .truncate(),
        );
    }

    // Bare 26px glyph directly in header row (NO 30x30 bordered box — exact Rust parity)
    var top_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(render_node_glyph(ui, node, 26.0, p, true))
        .child(name_col);

    if node.kind == GraphNodeKind.Agent {
        var pill = kui_ui::div(ui)
            .h(19.0)
            .px_pad(6.0)
            .rounded(4.0)
            .bg(pill_bg)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(4.0);
        if node.status == GraphNodeStatus.Done {
            pill = pill.child(kui::pro_check_draw(ui, dlg_chk_eid(base, node.id), true, 12.0, false, p.green));
        }
        pill = pill.child(kui::pro_swap_label(
            ui,
            dlg_st_eid(base, node.id),
            status_label(ui, node.status),
            11.0,
            pill_fg,
            true,
        ));
        top_row = top_row.child(pill);
    }

    top_row = top_row.child(build_close_icon_btn(
        ui,
        modal_close_eid(base),
        kui::tr(ui, "Close inspector", "关闭节点详情"),
        24.0,
        p,
        rm,
    ));

    // `.id_u64(modal_dlg_eid(base))` ensures clicking blank space inside the modal does NOT hit scrim!
    var card = kui_ui::div(ui)
        .id_u64(modal_dlg_eid(base))
        .role(kgpui::Role.Dialog)
        .aria_label(disp_name)
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .p(12.0)
        .flex_col()
        .gap(9.0)
        .child(top_row);

    if node.doing.len > 0 {
        card = card.child(
            kui_ui::text_el(ui, node.doing)
                .text_size(12.0)
                .line_height(17.0)
                .text_color(p.text),
        );
    }

    if node.status == GraphNodeStatus.Waiting && node.has_ask && node.ask.len > 0 {
        card = card
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .p(8.0)
                    .rounded(7.0)
                    .bg(p.amber_soft)
                    .child(
                        kui_ui::text_el(ui, node.ask)
                            .text_size(12.0)
                            .line_height(17.0)
                            .text_color(p.amber_ink),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_end()
                    .gap(6.0)
                    .child(build_small_action_btn(
                        ui,
                        modal_decline_eid(base),
                        kui::tr(ui, "Decline", "拒绝"),
                        false,
                        kui::ProIcon.Close,
                        false,
                        p,
                        rm,
                    ))
                    .child(build_small_action_btn(
                        ui,
                        modal_approve_eid(base),
                        kui::tr(ui, "Approve", "批准"),
                        true,
                        kui::ProIcon.Check,
                        true,
                        p,
                        rm,
                    )),
            );
    }

    let rel_list, rel_count = build_related_calls_list(ui, nodes, calls, custom_data, node.id, p);
    if rel_count > 0 {
        card = card.child(rel_list);
    }

    var foot = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .child(rolling_number_el(
            ui,
            dlg_calls_eid(base, node.id),
            rel_count,
            0,
            "",
            str(" ", kui::tr(ui, "recent calls", "次近期调用")),
            11.5,
            false,
            p.muted,
        ));
    if node.cost > 0.0 {
        foot = foot.child(rolling_number_el(
            ui,
            dlg_cost_eid(base, node.id),
            node.cost,
            2,
            "$",
            "",
            11.5,
            true,
            p.ink,
        ));
    }
    card = card.child(foot);

    let dlg_w: f32 = min(316.0, max(220.0, ui.viewport_w - 32.0));
    let vtx_key: i64 = kui_ui::eid_hash(node.id) as i64;
    let body = kui::pro_view_transition(ui, modal_vtx_eid(base), vtx_key, card);
    let lift_wrap = kui_ui::div(ui)
        .w(dlg_w)
        .relative()
        .top(8.0 * (1.0 - modal_amt))
        .opacity(modal_amt)
        .flex_col()
        .child(body);

    let scrim_a: f32 = (if p.dark { 0.45 } else { 0.20 }) * modal_amt;
    kui_ui::div(ui)
        .id_u64(modal_scrim_eid(base))
        .absolute()
        .inset_0()
        .overlay()
        .z_index(20)
        .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_a))
        .flex_row()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(lift_wrap)
}

fn legend_streak_item(ui: kui_ui::Ui&, p: kui::ProPalette, label_txt: const u8[:], col: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(5.0)
        .flex_none()
        .child(
            kui_ui::div(ui)
                .w(18.0)
                .h(2.5)
                .rounded_full()
                .bg_gradient(col.with_alpha(0.0), col, 0.0),
        )
        .child(
            kui_ui::text_el(ui, label_txt)
                .text_size(11.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        )
}

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    boot_at: f64,
    stage_w: f32,
    stage_h: f32,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    if !rm { ui.request_animation_frame(); }
    let elapsed = max(0.0, (kui_ui::now_secs() - boot_at) as f32);
    let cyc = elapsed / 1.2;
    let phase: f32 = if rm { 0.35 } else { cyc - floor(cyc) };

    let left_w = min(140.0, max(72.0, stage_w * 0.35));
    let right_w = min(220.0, max(96.0, stage_w * 0.48));
    let body_h = min(440.0, max(240.0, stage_h));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading agent graph", "正在加载智能体调用拓扑"))
        .busy(true)
        .w_full()
        .max_w(960.0)
        .p(12.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .id_u64(loading_eid(base))
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, left_w, 18.0, 5.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, right_w, 16.0, 5.0, phase + 0.14)),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(stage_eid(base))
                .w_full()
                .child(kui::pro_skeleton_bar_shimmer(ui, stage_w, body_h, 10.0, phase + 0.24).w_full()),
        )
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .max_w(960.0)
        .p(12.0)
        .flex_col()
        .child(
            kui::pro_empty_state(
                ui,
                kui::ProIcon.Activity,
                kui::tr(ui, "No network nodes active", "网络中暂无活跃节点"),
                kui::tr(
                    ui,
                    "Connect agents and tools to visualize live call pulses, link traffic, and pending approvals.",
                    "连接智能体与外部工具后，即可实时查看调用光脉冲、链路热度与待确认状态。",
                ),
            )
            .id_u64(empty_eid(base))
            .shadow(pro_card_shadow_token(p.dark)),
        )
}

fn build_header(
    ui: kui_ui::Ui&,
    base: u64,
    title_str: const u8[:],
    stats: GraphStats,
    cpm: i64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var hdr_left = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(7.0)
        .child(kui_ui::svg_el(ui, NETWORK_MARK_SVG, 16.0, 16.0, p.blue))
        .child(
            kui_ui::text_el(ui, title_str)
                .text_size(13.5)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap(),
        );

    if stats.wait_cnt > 0 {
        let wait_lbl = str(stats.wait_cnt, " ", kui::tr(ui, "needs you", "待确认"));
        let wait_inner = kui_ui::div(ui)
            .h(22.0)
            .px_pad(7.0)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Clock, 12.0, p.amber_ink))
            .child(
                kui_ui::text_el(ui, wait_lbl)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.amber_ink)
                    .whitespace_nowrap(),
            );
        hdr_left = hdr_left.child(build_tactile_btn(
            ui,
            wait_chip_eid(base),
            wait_lbl,
            5.0,
            p.amber_soft,
            p.amber.opacity(0.24),
            kgpui::transparent_black(),
            p.amber.opacity(0.45),
            false,
            wait_inner,
            p,
            rm,
        ));
    }

    if stats.err_cnt > 0 {
        let err_lbl = str(stats.err_cnt, " ", kui::tr(ui, "failed", "失败"));
        let err_inner = kui_ui::div(ui)
            .h(22.0)
            .px_pad(7.0)
            .flex_row()
            .items_center()
            .gap(4.0)
            .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 12.0, p.red_ink))
            .child(
                kui_ui::text_el(ui, err_lbl)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.red_ink)
                    .whitespace_nowrap(),
            );
        hdr_left = hdr_left.child(build_tactile_btn(
            ui,
            err_chip_eid(base),
            err_lbl,
            5.0,
            p.red_soft,
            p.red.opacity(0.24),
            kgpui::transparent_black(),
            p.red.opacity(0.45),
            false,
            err_inner,
            p,
            rm,
        ));
    }

    let burst_btn = build_small_action_btn(
        ui,
        burst_btn_eid(base),
        kui::tr(ui, "Send burst", "发送调用簇"),
        true,
        kui::ProIcon.Bolt,
        false,
        p,
        rm,
    );

    let agents_stat = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(3.5)
        .flex_none()
        .child(
            kui_ui::text_el(ui, str(stats.agent_cnt))
                .text_size(12.0)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "agents", "个智能体"))
                .text_size(12.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );

    let tools_stat = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(3.5)
        .flex_none()
        .child(
            kui_ui::text_el(ui, str(stats.tool_cnt))
                .text_size(12.0)
                .font_medium()
                .text_color(p.strong)
                .whitespace_nowrap(),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "tools", "个工具"))
                .text_size(12.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );

    let cpm_stat = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(3.5)
        .flex_none()
        .child(rolling_number_el(
            ui,
            cpm_eid(base),
            cpm,
            0,
            "",
            "",
            12.0,
            true,
            p.strong,
        ))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "calls/min", "次调用/分"))
                .text_size(12.0)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );

    let cost_stat = rolling_number_el(
        ui,
        total_cost_eid(base),
        stats.total_cost,
        2,
        "$",
        "",
        12.0,
        true,
        p.strong,
    );

    let hdr_right = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(12.0)
        .child(burst_btn)
        .child(agents_stat)
        .child(tools_stat)
        .child(cpm_stat)
        .child(cost_stat);

    kui_ui::div(ui)
        .w_full()
        .mb(14.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(hdr_left)
        .child(hdr_right)
}

// --- Main Render Entrypoint ---

fn render(g: AgentGraph&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(g.id_str());
    let now = kui_ui::now_secs();

    let title_str = if g.has_custom_title {
        g.title_buf
    } else {
        buf96(kui::tr(ui, "Agent graph", "智能体调用拓扑"))
    };

    // Measure actual stage width via ui.bounds_of(...) so narrow < 540px works cleanly on 390px mobile
    let measured_stage = ui.bounds_of(stage_eid(base)).size.width;
    let measured_root = ui.bounds_of(base).size.width;
    let vp_changed = abs(ui.viewport_w - g.last_vp_w) > 0.5;
    g.last_vp_w = ui.viewport_w;
    let est_root = min(960.0, max(200.0, ui.viewport_w));
    let est_stage = max(180.0, est_root - 26.0);
    var stage_w: f32 = est_stage;
    if measured_stage > 20.0 && !vp_changed {
        stage_w = measured_stage;
    } else if measured_root > 40.0 && !vp_changed {
        stage_w = max(180.0, measured_root - 26.0);
    }
    if measured_stage <= 20.0 && !g.is_empty() {
        ui.request_animation_frame();
    }
    g.measured_width = stage_w;
    let narrow = stage_w < 540.0;
    let stage_h: f32 = if g.has_fixed_height {
        g.fixed_height
    } else if narrow {
        kui_ui::clampf(stage_w * 1.05, 380.0, 500.0)
    } else {
        kui_ui::clampf(stage_w * 0.60, 390.0, 486.0)
    };

    // Loading & empty override states
    if g.loading {
        return build_loading_view(ui, base, g.boot_at, stage_w, stage_h, p, rm);
    }
    if g.is_empty() {
        return build_empty_view(ui, base, title_str, p);
    }

    // --- Same-Frame Input Handling (BEFORE computing stats, canvas, nodes, or modal) ---

    // 1. Keyboard Escape closes open inspector modal
    if g.has_selected && ui.key_pressed_named("Escape") {
        g.select_node("");
        ui.set_focus(base, true);
    }

    // 2. Modal controls (Close, Scrim, Approve, Decline)
    if was_activated(ui, modal_close_eid(base)) || ui.was_clicked(modal_scrim_eid(base)) {
        if g.has_selected {
            g.select_node("");
            ui.set_focus(base, false);
        }
    }
    if g.has_selected && was_activated(ui, modal_approve_eid(base)) {
        let target = g.selected_id;
        g.approve_node(target, true, zh, rm);
        ui.set_focus(base, false);
    } else if g.has_selected && was_activated(ui, modal_decline_eid(base)) {
        let target = g.selected_id;
        g.decline_node(target, zh, rm);
        ui.set_focus(base, false);
    }

    // 3. Header controls ("Send burst", "N needs you", "N failed")
    if was_activated(ui, burst_btn_eid(base)) {
        g.trigger_call_burst(rm);
    }
    let pre_stats = compute_graph_stats(g.nodes);
    if was_activated(ui, wait_chip_eid(base)) && pre_stats.first_wait_idx >= 0 {
        let wid = g.nodes[pre_stats.first_wait_idx].id;
        g.select_node(wid);
    }
    if was_activated(ui, err_chip_eid(base)) && pre_stats.first_err_idx >= 0 {
        let eid_str = g.nodes[pre_stats.first_err_idx].id;
        g.select_node(eid_str);
    }

    // 4. Node clicks & hover across all nodes
    let clicked_idx, hovered_idx = poll_node_interactions(g.nodes, ui, base);
    if clicked_idx >= 0 && clicked_idx < g.nodes.len {
        let cid = g.nodes[clicked_idx].id;
        g.select_node(cid);
    }
    if hovered_idx >= 0 && hovered_idx < g.nodes.len {
        g.has_hovered = true;
        g.hovered_id = g.nodes[hovered_idx].id;
    } else {
        g.has_hovered = false;
        g.hovered_id.resize(0);
    }

    // 5. Step live traffic simulation & schedule animation frames when active
    if g.step_simulation(rm) {
        ui.request_animation_frame();
    }

    // --- Recompute fresh same-frame stats, positions & visuals ---

    let stats = compute_graph_stats(g.nodes);
    let coords = resolve_node_positions(g.nodes);
    let has_focus = g.has_hovered || g.has_selected;
    let focus_id = if g.has_hovered {
        g.hovered_id
    } else if g.has_selected {
        g.selected_id
    } else {
        buf48("")
    };

    let elapsed_s = max(0.0, (now - g.boot_at) as f32);
    let breathe: f32 = if rm { 0.5 } else { 0.5 + 0.5 * (sin((elapsed_s as f64) * 2.2) as f32) };

    // Lead-centered Gaussian ambient glow (dynamically follows lead node resolved coordinates)
    var lead_x: f32 = 0.50;
    var lead_y: f32 = 0.50;
    if stats.lead_idx >= 0 && stats.lead_idx < coords.len {
        lead_x = coords[stats.lead_idx].x;
        lead_y = coords[stats.lead_idx].y;
    }
    let glow_w = min(stage_w * 0.54, 360.0);
    let glow_h = min(stage_h * 0.74, 340.0);
    let ambient_glow = kui_ui::radial_glow_el(
        ui,
        glow_w,
        glow_h,
        p.blue.opacity(if p.dark { 0.14 } else { 0.10 }),
    )
    .absolute()
    .left(lead_x * stage_w - glow_w * 0.5)
    .top(lead_y * stage_h - glow_h * 0.5);

    let net_canvas = build_network_canvas(
        ui,
        base,
        g.nodes,
        g.edges,
        g.pulses,
        g.ripples,
        coords,
        has_focus,
        focus_id,
        stage_w,
        stage_h,
        now,
        p,
        rm,
    );

    var stage_box = kui_ui::div(ui)
        .id_u64(stage_eid(base))
        .w_full()
        .h(stage_h)
        .relative()
        .child(ambient_glow)
        .child(net_canvas);

    stage_box = append_node_tiles(
        ui,
        stage_box,
        base,
        g.nodes,
        g.edges,
        coords,
        g.custom_data,
        has_focus,
        focus_id,
        g.has_selected,
        g.selected_id,
        stage_w,
        stage_h,
        narrow,
        breathe,
        p,
        rm,
    );

    let legend = kui_ui::div(ui)
        .w_full()
        .pb(10.0)
        .px_pad(12.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_center()
        .gap(16.0)
        .child(legend_streak_item(ui, p, kui::tr(ui, "Call", "发起调用"), p.blue))
        .child(legend_streak_item(ui, p, kui::tr(ui, "Answer", "返回响应"), p.green))
        .child(legend_streak_item(ui, p, kui::tr(ui, "Needs you", "待你确认"), p.amber))
        .child(legend_streak_item(ui, p, kui::tr(ui, "Failed", "调用失败"), p.red));

    let stage_card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .rounded(12.0)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .overflow_hidden()
        .flex_col()
        .child(stage_box)
        .child(legend);

    let header = build_header(ui, base, title_str, stats, g.calls_per_minute(), p, rm);

    // Transparent responsive root (`w_full().max_w(960.0)`, NO `.h_full().bg(p.page)`)
    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(title_str)
        .w_full()
        .max_w(960.0)
        .p(12.0)
        .relative()
        .flex_col()
        .child(header)
        .child(stage_card);

    // Animated modal presence (always sample pro_phase so enter/exit transitions animate cleanly)
    let modal_amt = kui::pro_phase(ui, modal_pres_eid(base), g.has_selected, 0.20, 0.16);
    if g.has_selected || modal_amt > 0.005 {
        let target_id = if g.has_selected {
            g.selected_id
        } else if g.has_last_selected {
            g.last_selected_id
        } else {
            buf48("")
        };
        let dlg_idx = find_node_idx(g, target_id);
        if dlg_idx >= 0 {
            root = root.child(build_node_dialog(
                ui,
                base,
                g.nodes,
                g.calls,
                g.custom_data,
                dlg_idx,
                modal_amt,
                p,
                rm,
            ));
        }
    }

    // Floating auto-dismissing toast (auto-dismisses cleanly even when auto_traffic == false!)
    if g.toast_msg.len > 0 && g.toast_timer.started >= 0.0 {
        root = root.child(
            kui::pro_timed_toast(ui, toast_eid(base), g.toast_timer, g.toast_msg)
                .overlay()
                .z_index(30),
        );
    }

    root
}

// --- Session-Isolated Preview Demo (previews[16] + begin_demo) ---

var previews: AgentGraph[16] = [AgentGraph {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-graph"); }
    buf48(str("agent-graph-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let ag .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        ag = new(sid);
    }
    ag.render(ui)
}
