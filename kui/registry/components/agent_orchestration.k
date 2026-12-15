// AgentOrchestration — Multi-agent orchestration tree canvas, live trace waterfall,
// token ledger, and floating span inspector.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/agent_orchestration.rs.

namespace kui_agent_orchestration;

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
import foundation.theme;
import primitives.control;
import primitives.clipboard;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const LAYERS_SVG: const u8[:] = "<path d=\"M8.64298 3.14559L6.93816 3.93362C4.31272 5.14719 3 5.75397 3 6.75C3 7.74603 4.31272 8.35281 6.93817 9.56638L8.64298 10.3544C10.2952 11.1181 11.1214 11.5 12 11.5C12.8786 11.5 13.7048 11.1181 15.357 10.3544L17.0618 9.56638C19.6873 8.35281 21 7.74603 21 6.75C21 5.75397 19.6873 5.14719 17.0618 3.93362L15.357 3.14559C13.7048 2.38186 12.8786 2 12 2C11.1214 2 10.2952 2.38186 8.64298 3.14559Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20.788 11.0972C20.9293 11.2959 21 11.5031 21 11.7309C21 12.7127 19.6873 13.3109 17.0618 14.5072L15.357 15.284C13.7048 16.0368 12.8786 16.4133 12 16.4133C11.1214 16.4133 10.2952 16.0368 8.64298 15.284L6.93817 14.5072C4.31272 13.3109 3 12.7127 3 11.7309C3 11.5031 3.07067 11.2959 3.212 11.0972\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20.3767 16.2661C20.7922 16.5971 21 16.927 21 17.3176C21 18.2995 19.6873 18.8976 17.0618 20.0939L15.357 20.8707C13.7048 21.6236 12.8786 22 12 22C11.1214 22 10.2952 21.6236 8.64298 20.8707L6.93817 20.0939C4.31272 18.8976 3 18.2995 3 17.3176C3 16.927 3.20778 16.5971 3.62334 16.2661\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const STOP_SQUARE_SVG: const u8[:] = "<path d=\"M4 12C4 8.72077 4 7.08116 4.81382 5.91891C5.1149 5.48891 5.48891 5.1149 5.91891 4.81382C7.08116 4 8.72077 4 12 4C15.2792 4 16.9188 4 18.0811 4.81382C18.5111 5.1149 18.8851 5.48891 19.1862 5.91891C20 7.08116 20 8.72077 20 12C20 15.2792 20 16.9188 19.1862 18.0811C18.8851 18.5111 18.5111 18.8851 18.0811 19.1862C16.9188 20 15.2792 20 12 20C8.72077 20 7.08116 20 5.91891 19.1862C5.48891 18.8851 5.1149 18.5111 4.81382 18.0811C4 16.9188 4 15.2792 4 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
const FIT_VIEW_SVG: const u8[:] = "<path d=\"M3 4V20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M21 4V20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M15.6216 9L16.5002 9.87868C17.5002 10.8787 18.0002 11.3787 18.0002 12C18.0002 12.6213 17.5002 13.1213 16.5002 14.1213L15.6216 15M8.37892 9L7.50024 9.87868C6.50024 10.8787 6.00024 11.3787 6.00024 12C6.00024 12.6213 6.50024 13.1213 7.50024 14.1213L8.37892 15M6.37892 12H17.6216\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const LOCATE_PIN_SVG: const u8[:] = "<path d=\"M13.6177 21.367C13.1841 21.773 12.6044 22 12.0011 22C11.3978 22 10.8182 21.773 10.3845 21.367C6.41302 17.626 1.09076 13.4469 3.68627 7.37966C5.08963 4.09916 8.45834 2 12.0011 2C15.5439 2 18.9126 4.09916 20.316 7.37966C22.9082 13.4393 17.599 17.6389 13.6177 21.367Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M15.5 11C15.5 12.933 13.933 14.5 12 14.5C10.067 14.5 8.5 12.933 8.5 11C8.5 9.067 10.067 7.5 12 7.5C13.933 7.5 15.5 9.067 15.5 11Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
const DASHED_RING_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8\" stroke=\"currentColor\" stroke-width=\"2.2\" stroke-dasharray=\"3 3.3\"></circle>";

const CARD_W: f32 = 240.0;
const CARD_H: f32 = 110.0;

// --- Public Domain Enums ---

enum AoAgentStatus {
    Queued,
    Running,
    Waiting,
    Done,
    Failed,
    Stopped,
}

enum AoSpanKind {
    Agent,
    Llm,
    Tool,
}

enum AoRunTab {
    Trace,
    TokensAndCost,
    Events,
}

enum AoInspectorTab {
    Tasks,
    Context,
    Payloads,
}

enum AoRunAction {
    Start,
    Pause,
    Resume,
    Stop,
    Restart,
}

enum AoEventKind {
    Start,
    Handoff,
    Tool,
    Approval,
    Error,
    Retry,
    Done,
}

enum AgentOrchestrationEventKind {
    Navigate,
    SelectAgent,
    Resolve,
    RunControl,
    SwitchProject,
    SwitchRun,
}

enum DragKind {
    None,
    CanvasPan,
    ResizeRunPanel,
}

// --- Public Data Records ---

struct AoTask {
    id: u8[..24] = [],
    title: u8[..80] = [],
    tool_id: u8[..16] = [],
    tool_label: u8[..24] = [],
    result: u8[..48] = [],
    status: AoAgentStatus = AoAgentStatus.Queued,
    start_ms: i64 = 0,
    duration_ms: i64 = 0,
    tokens: i64 = 0,
}

struct AoContextItem {
    name: u8[..48] = [],
    meta: u8[..40] = [],
    icon: kui::ProIcon = kui::ProIcon.PageDoc,
}

struct AoAgent {
    id: u8[..32] = [],
    parent: u8[..32] = [], // empty = root (None)
    name: u8[..40] = [],
    role: u8[..24] = [],
    task: u8[..96] = [],
    model: u8[..32] = [],
    maker: u8[..16] = [],
    tools: u8[..16][..4] = [],
    status: AoAgentStatus = AoAgentStatus.Queued,
    start_ms: i64 = -1, // < 0 = None
    end_ms: i64 = -1,   // < 0 = None
    tokens_in: i64 = 0,
    tokens_out: i64 = 0,
    tokens_cached: i64 = 0,
    cost: f64 = 0.0,
    ask: u8[..96] = [],       // empty = None
    error: u8[..128] = [],    // empty = None
    retry_of: u8[..32] = [],  // empty = None
    prompt_input: u8[..176] = [],
    tool_payload: u8[..192] = [],
    output_preview: u8[..160] = [],
    tasks: AoTask[..6] = [],
    context: AoContextItem[..4] = [],
}

fn total_tokens(a: const AoAgent&) -> i64 {
    max(0, a.tokens_in) + max(0, a.tokens_out)
}

struct AoEvent {
    id: u8[..24] = [],
    at_ms: i64 = 0,
    agent_id: u8[..32] = [],
    agent_name: u8[..40] = [],
    kind: AoEventKind = AoEventKind.Start,
    text: u8[..128] = [],
}

struct AgentOrchestrationEvent {
    kind: AgentOrchestrationEventKind = AgentOrchestrationEventKind.SelectAgent,
    text: u8[..48] = [],
    has_agent: bool = false,
    approved: bool = false,
    run_action: AoRunAction = AoRunAction.Start,
}

struct PositionedAgent {
    index: i64 = 0,
    depth: i64 = 0,
    x: f32 = 0.0,
    y: f32 = 0.0,
}

struct ConnectorLink {
    pts: kgpui::Point[..4] = [],
    muted: bool = false,
    flowing: bool = false,
    faded: bool = false,
}

struct JunctionDot {
    x: f32 = 0.0,
    y: f32 = 0.0,
    faded: bool = false,
}

// --- Screen State ---

struct AgentOrchestrationScreen {
    id_str: const u8[:] = "agent-orchestration",
    shell: kui::AppShell = kui::AppShell {
        id_str: "agent-orchestration-shell",
        layout: kui::AppShellLayout.Inset,
        side_cards: false,
        has_work_area: false,
        panel_open: false,
        active_nav: 0,
        ..
    },
    unframed: bool = false,
    project: u8[..48] = [],
    run_id: u8[..32] = [],
    agents: AoAgent[..24] = [],
    events: AoEvent[..32] = [],
    base_elapsed_ms: i64 = 95000,
    live: bool = true,
    paused: bool = false,
    stopped: bool = false,
    loading: bool = false,
    empty: bool = false,
    run_tab: AoRunTab = AoRunTab.Trace,
    run_panel_folded: bool = false,
    run_panel_height: f32 = 224.0,
    inspector_tab: AoInspectorTab = AoInspectorTab.Tasks,
    selected_agent: u8[..32] = [],
    last_selected_agent: u8[..32] = [],
    focused_agent_idx: i64 = 0,
    expanded_trace_agents: u8[..32][..24] = [],
    project_menu_open: bool = false,
    run_menu_open: bool = false,
    zoom: f32 = 0.70,
    pan_x: f32 = 24.0,
    pan_y: f32 = 42.0,
    pan_initialized: bool = false,
    drag_kind: DragKind = DragKind.None,
    drag_start_x: f32 = 0.0,
    drag_start_y: f32 = 0.0,
    drag_orig_pan_x: f32 = 0.0,
    drag_orig_pan_y: f32 = 0.0,
    drag_orig_h: f32 = 224.0,
    toast_msg: u8[..96] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    copied_key: u8[..48] = [],
    copied_at: f64 = -10.0,
    boot_at: f64 = -1.0,
    tick_origin: f64 = -1.0,
    measured_width: f32 = 920.0,
    measured_height: f32 = 620.0,
    emitted: AgentOrchestrationEvent[..16] = [],
}

// --- Fixed-Capacity Buffer Helpers ---

fn set16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 16) { dst.push(s[i]); } }
fn set24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set40(dst: u8[..40]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 40) { dst.push(s[i]); } }
fn set48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 48) { dst.push(s[i]); } }
fn set80(dst: u8[..80]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 80) { dst.push(s[i]); } }
fn set96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 96) { dst.push(s[i]); } }
fn set128(dst: u8[..128]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 128) { dst.push(s[i]); } }
fn set160(dst: u8[..160]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 160) { dst.push(s[i]); } }
fn set176(dst: u8[..176]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 176) { dst.push(s[i]); } }
fn set192(dst: u8[..192]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 192) { dst.push(s[i]); } }

fn buf16(s: const u8[:]) -> u8[..16] { var b: u8[..16] = []; set16(b, s); b }
fn buf32(s: const u8[:]) -> u8[..32] { var b: u8[..32] = []; set32(b, s); b }

fn to_ascii_upper(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    for i in 0..min(s.len, 32) {
        let b = s[i];
        out.push(if b >= 'a' && b <= 'z' { b - 32 } else { b });
    }
    out
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

// --- Constructors ---

fn ao_task(
    id: const u8[:],
    title: const u8[:],
    tool_id: const u8[:],
    tool_label: const u8[:],
    result: const u8[:],
    status: AoAgentStatus,
    start_ms: i64,
    duration_ms: i64,
    tokens: i64,
) -> AoTask {
    var t = AoTask { status: status, start_ms: start_ms, duration_ms: duration_ms, tokens: tokens, .. };
    set24(t.id, id);
    set80(t.title, title);
    set16(t.tool_id, tool_id);
    set24(t.tool_label, tool_label);
    set48(t.result, result);
    t
}

fn ao_context_item(name: const u8[:], meta: const u8[:], icon: kui::ProIcon) -> AoContextItem {
    var c = AoContextItem { icon: icon, .. };
    set48(c.name, name);
    set40(c.meta, meta);
    c
}

fn ao_event(
    id: const u8[:],
    at_ms: i64,
    agent_id: const u8[:],
    agent_name: const u8[:],
    kind: AoEventKind,
    text: const u8[:],
) -> AoEvent {
    var e = AoEvent { at_ms: at_ms, kind: kind, .. };
    set24(e.id, id);
    set32(e.agent_id, agent_id);
    set40(e.agent_name, agent_name);
    set128(e.text, text);
    e
}

fn make_agent(
    id: const u8[:],
    parent: const u8[:],
    name: const u8[:],
    role: const u8[:],
    task: const u8[:],
    model: const u8[:],
    maker: const u8[:],
    status: AoAgentStatus,
    start_ms: i64,
    end_ms: i64,
    tokens_in: i64,
    tokens_out: i64,
    tokens_cached: i64,
    cost: f64,
    prompt_input: const u8[:],
    tool_payload: const u8[:],
    output_preview: const u8[:],
) -> AoAgent {
    var a = AoAgent {
        status: status,
        start_ms: start_ms,
        end_ms: end_ms,
        tokens_in: tokens_in,
        tokens_out: tokens_out,
        tokens_cached: tokens_cached,
        cost: cost,
        ..
    };
    set32(a.id, id);
    set32(a.parent, parent);
    set40(a.name, name);
    set24(a.role, role);
    set96(a.task, task);
    set32(a.model, model);
    set16(a.maker, maker);
    set176(a.prompt_input, prompt_input);
    set192(a.tool_payload, tool_payload);
    set160(a.output_preview, output_preview);
    a
}

// --- Pure Layout, Cost, and Formatting Helpers (1:1 with Rust) ---

// Compute exact world-space (x, y) coordinates for any arbitrary parent-linked agent tree.
fn layout_agent_tree(agents: const AoAgent[:]) -> PositionedAgent[..24], f32, f32 {
    var ordered: PositionedAgent[..24] = [];
    let n = min(agents.len, 24);
    if n == 0 {
        return ordered, 0.0, 0.0;
    }

    var root_idx: i64 = 0;
    for i in 0..n {
        if agents[i].parent.len == 0 {
            root_idx = i;
            break;
        }
    }
    let root_id = agents[root_idx].id;

    var top_branches: i64[..24] = [];
    for i in 0..n {
        if i != root_idx && agents[i].parent.len > 0 && agents[i].parent == root_id {
            top_branches.push(i);
        }
    }

    var nodes: PositionedAgent[24] = [PositionedAgent {}; 24];
    var placed: bool[24] = [false; 24];
    var cursor_x: f32 = 0.0;
    var max_bottom: f32 = CARD_H;
    var first_col_cx: f32 = 0.0;
    var last_col_cx: f32 = 0.0;

    for bi in 0..top_branches.len {
        let branch_idx = top_branches[bi];
        let col_x = cursor_x;
        let col_cx = col_x + CARD_W * 0.5;
        if bi == 0 { first_col_cx = col_cx; }
        last_col_cx = col_cx;

        var stack_idx: i64[..48] = [];
        var stack_dep: i64[..48] = [];
        stack_idx.push(branch_idx);
        stack_dep.push(1);
        var row_slot: i64 = 0;
        var col_max_right = col_x + CARD_W;

        while stack_idx.len > 0 {
            let cur_idx = stack_idx[stack_idx.len - 1];
            let depth = stack_dep[stack_dep.len - 1];
            stack_idx.pop();
            stack_dep.pop();
            if cur_idx < 0 || cur_idx >= n || cur_idx == root_idx || placed[cur_idx] {
                continue;
            }
            let x = col_x + max(0, depth - 1) * 28.0;
            let y = 182.0 + (row_slot as f32) * 150.0;
            col_max_right = max(col_max_right, x + CARD_W);
            max_bottom = max(max_bottom, y + CARD_H);
            nodes[cur_idx] = PositionedAgent { index: cur_idx, depth: depth, x: x, y: y };
            placed[cur_idx] = true;
            row_slot += 1;

            let cur_id = agents[cur_idx].id;
            var children: i64[..24] = [];
            for ci in 0..n {
                if ci != cur_idx && !placed[ci] && agents[ci].parent.len > 0 && agents[ci].parent == cur_id {
                    children.push(ci);
                }
            }
            var k = children.len - 1;
            while k >= 0 {
                if stack_idx.len < 48 {
                    stack_idx.push(children[k]);
                    stack_dep.push(depth + 1);
                }
                k -= 1;
            }
        }
        cursor_x = col_max_right + 20.0;
    }

    let root_x: f32 = if top_branches.len == 0 {
        0.0
    } else {
        max(0.0, (first_col_cx + last_col_cx) * 0.5 - CARD_W * 0.5)
    };
    nodes[root_idx] = PositionedAgent { index: root_idx, depth: 0, x: root_x, y: 0.0 };
    placed[root_idx] = true;

    // Place any orphan nodes gracefully if present
    var fallback_y = max_bottom + 40.0;
    for i in 0..n {
        if !placed[i] {
            nodes[i] = PositionedAgent { index: i, depth: 1, x: 0.0, y: fallback_y };
            placed[i] = true;
            fallback_y += 150.0;
            max_bottom = max(max_bottom, fallback_y);
        }
    }

    // Order in pre-order traversal matching Trace & Tokens tables
    var dfs: i64[..48] = [];
    var visited: bool[24] = [false; 24];
    dfs.push(root_idx);
    while dfs.len > 0 {
        let idx = dfs[dfs.len - 1];
        dfs.pop();
        if idx < 0 || idx >= n || visited[idx] { continue; }
        visited[idx] = true;
        ordered.push(nodes[idx]);
        let pid = agents[idx].id;
        var children: i64[..24] = [];
        for ci in 0..n {
            if ci != idx && !visited[ci] && agents[ci].parent.len > 0 && agents[ci].parent == pid {
                children.push(ci);
            }
        }
        var k = children.len - 1;
        while k >= 0 {
            if dfs.len < 48 { dfs.push(children[k]); }
            k -= 1;
        }
    }
    for i in 0..n {
        if !visited[i] {
            ordered.push(nodes[i]);
        }
    }

    var world_w: f32 = CARD_W;
    for node in ordered {
        world_w = max(world_w, node.x + CARD_W);
    }
    return ordered, world_w, max_bottom;
}

// Recursively sum the branch cost (own + all descendants) of `agent_id`.
fn branch_cost(agents: const AoAgent[:], agent_id: const u8[:]) -> f64 {
    let n = min(agents.len, 24);
    var total: f64 = 0.0;
    var visited: bool[24] = [false; 24];
    var stack: i64[..24] = [];
    for i in 0..n {
        if agents[i].id == agent_id {
            stack.push(i);
            visited[i] = true;
            break;
        }
    }
    while stack.len > 0 {
        let cur = stack[stack.len - 1];
        stack.pop();
        total += agents[cur].cost;
        let cur_id = agents[cur].id;
        for i in 0..n {
            if !visited[i] && agents[i].parent.len > 0 && agents[i].parent == cur_id {
                visited[i] = true;
                if stack.len < 24 { stack.push(i); }
            }
        }
    }
    total
}

// Format milliseconds as `01:35` clock readout.
fn format_clock_ms(ms: i64) -> u8[..16] {
    var b: u8[..16] = [];
    let secs = max(0, ms) / 1000;
    let mins = secs / 60;
    let rem = secs % 60;
    if mins < 10 { b.push('0'); }
    format(b, mins, ":");
    if rem < 10 { b.push('0'); }
    format(b, rem);
    b
}

// Format duration in milliseconds (`"7.1s"`, `"41s"`, `"1m 35s"`).
fn format_duration_ms(ms: i64) -> u8[..24] {
    var b: u8[..24] = [];
    let m = max(0, ms);
    if m < 10000 {
        let tenths = round(m / 100.0) as i64;
        let whole = tenths / 10;
        let frac = tenths % 10;
        if frac == 0 {
            format(b, whole, "s");
        } else {
            format(b, whole, ".", frac, "s");
        }
        return b;
    }
    let secs = round(m / 1000.0) as i64;
    if secs < 60 {
        format(b, secs, "s");
    } else {
        let mins = secs / 60;
        let rem = secs % 60;
        if rem == 0 {
            format(b, mins, "m");
        } else {
            format(b, mins, "m ", rem, "s");
        }
    }
    b
}

// Format token counts compactly (`"579.2K"`, `"84.2K"`).
fn format_tokens_k(n: i64) -> u8[..24] {
    var b: u8[..24] = [];
    if n <= 0 {
        b.append("–");
        return b;
    }
    if n >= 1000000 {
        let t = round(n / 100000.0) as i64;
        format(b, t / 10, ".", t % 10, "M");
    } else if n >= 1000 {
        let t = round(n / 100.0) as i64;
        format(b, t / 10, ".", t % 10, "K");
    } else {
        format(b, n);
    }
    b
}

// Always format USD as `$0.00`..`$X.XX`.
fn format_usd(amount: f64) -> u8[..24] {
    var b: u8[..24] = [];
    let cents = round(max(0.0, amount) * 100.0) as i64;
    let d = cents / 100;
    let c = cents % 100;
    if c < 10 {
        format(b, "$", d, ".0", c);
    } else {
        format(b, "$", d, ".", c);
    }
    b
}

fn tool_icon(tool_id: const u8[:]) -> kui::ProIcon {
    if tool_id == "web" { return kui::ProIcon.Globe; }
    if tool_id == "fetch" { return kui::ProIcon.Link; }
    if tool_id == "code" { return kui::ProIcon.Code; }
    if tool_id == "sql" { return kui::ProIcon.Database; }
    if tool_id == "chart" { return kui::ProIcon.UsageChart; }
    if tool_id == "doc" { return kui::ProIcon.PageDoc; }
    if tool_id == "cite" { return kui::ProIcon.Note; }
    if tool_id == "delegate" { return kui::ProIcon.GitBranch; }
    kui::ProIcon.Bolt
}

// --- Default 17-Agent Market Research Dataset (Verbatim from Rust) ---

fn default_market_research_agents() -> AoAgent[..24] {
    var list: AoAgent[..24] = [];

    // 0: Orchestrator
    {
        var a = make_agent(
            "orchestrator", "", "Orchestrator", "Orchestrator",
            "Write the Q4 market report on European e-bike makers",
            "Opus 5.5", "claude", AoAgentStatus.Running, 0, -1,
            62800, 14200, 42000, 0.62,
            "Produce an executive-ready Q4 European e-bike market report covering unit sales, pricing tiers, annual filings, 2028 forecasts, and verified citations.",
            "{\n  \"tool\": \"spawn_branch\",\n  \"branches\": [\"researcher\", \"analyst\", \"writer\", \"fact-checker\", \"reviewer\"]\n}",
            "4/5 branches dispatched · Research & Analysis merged · awaiting Writer approval & Fact-checker retry",
        );
        a.tools.push(buf16("delegate")); a.tools.push(buf16("doc")); a.tools.push(buf16("cite"));
        a.tasks.push(ao_task("o-1", "Decompose brief into five workstreams", "delegate", "Planner", "5 branches scheduled", AoAgentStatus.Done, 400, 6800, 12400));
        a.tasks.push(ao_task("o-2", "Dispatch Research and Analysis in parallel", "delegate", "Handoff", "Researcher + Data analyst started", AoAgentStatus.Done, 7800, 5400, 18600));
        a.tasks.push(ao_task("o-3", "Merge findings into Writer & Fact-checker", "doc", "Workspace", "24 tables + 6 charts linked", AoAgentStatus.Done, 43000, 8200, 28400));
        a.tasks.push(ao_task("o-4", "Coordinate sign-off and final assembly", "cite", "Orchestrator", "Waiting on Writer & Claim check", AoAgentStatus.Running, 72000, 23000, 23200));
        a.context.push(ao_context_item("Q4 Research Brief.md", "4.2 KB · input", kui::ProIcon.PageDoc));
        a.context.push(ao_context_item("EU Maker Coverage List.csv", "12 makers · sheet", kui::ProIcon.Database));
        a.context.push(ao_context_item("Merged Findings Bundle", "18 sources · 6 charts", kui::ProIcon.Folder));
        list.push(a);
    }

    // 1: Researcher
    {
        var a = make_agent(
            "researcher", "orchestrator", "Researcher", "Research",
            "Find what each maker sold, at what price, and why",
            "Sonnet 5.5", "claude", AoAgentStatus.Done, 1200, 42200,
            48200, 9800, 24100, 0.27,
            "Collect 2025 unit volumes, retail pricing, and channel mix across the top 12 European e-bike manufacturers.",
            "{\n  \"tool\": \"delegate_subagents\",\n  \"targets\": [\"web-search\", \"competitor-scan\"]\n}",
            "Compiled 12-maker unit matrix (3.84M units) and 64-model retail price catalog.",
        );
        a.tools.push(buf16("web")); a.tools.push(buf16("delegate"));
        a.tasks.push(ao_task("r-1", "Spawn Web search and Competitor scan", "delegate", "Handoff", "2 sub-agents completed", AoAgentStatus.Done, 1800, 9400, 18200));
        a.tasks.push(ao_task("r-2", "Normalize OEM unit volumes & currencies", "web", "Synthesizer", "12 makers reconciled in EUR", AoAgentStatus.Done, 28000, 13500, 39800));
        a.context.push(ao_context_item("12-Maker Sales Matrix", "3.84M units · verified", kui::ProIcon.Database));
        a.context.push(ao_context_item("OEM Channel Notes.md", "9 retail networks", kui::ProIcon.PageDoc));
        list.push(a);
    }

    // 2: Web search
    {
        var a = make_agent(
            "web-search", "researcher", "Web search", "Research",
            "Find 2025 sales figures for the twelve largest makers",
            "Gemini 3.8 Flash", "gemini", AoAgentStatus.Done, 2500, 14500,
            24600, 4400, 8000, 0.02,
            "Query trade associations (CONEBI, ZIV, RAI) and press releases for 2025 unit shipments.",
            "{\n  \"tool\": \"web_search\",\n  \"queries\": [\"ZIV 2025 e-bike market share\", \"CONEBI European e-bike sales 2025\"]\n}",
            "Ranked 42 candidate URLs; top 18 trade bulletins forwarded to Page reader.",
        );
        a.tools.push(buf16("web"));
        a.tasks.push(ao_task("ws-1", "Search ZIV, CONEBI & BOVAG trade bulletins", "web", "Web search", "42 results ranked", AoAgentStatus.Done, 2800, 5600, 14200));
        a.tasks.push(ao_task("ws-2", "Filter primary disclosures for Page reader", "web", "Filter", "18 authoritative URLs", AoAgentStatus.Done, 8800, 5200, 14800));
        a.context.push(ao_context_item("18 Primary Source URLs", "ZIV · CONEBI · Accell", kui::ProIcon.Globe));
        list.push(a);
    }

    // 3: Page reader
    {
        var a = make_agent(
            "page-reader", "web-search", "Page reader", "Research",
            "Read the 18 best sources in full and pull the numbers",
            "Gemini 3.8 Flash", "gemini", AoAgentStatus.Done, 6200, 13300,
            38100, 5900, 16400, 0.04,
            "Fetch full HTML/PDF bodies of the 18 selected sources and extract exact unit tables.",
            "{\n  \"tool\": \"fetch_pages\",\n  \"concurrency\": 6,\n  \"urls_count\": 18\n}",
            "Extracted 94 cited figures across Germany, Netherlands, France, and Belgium.",
        );
        a.tools.push(buf16("fetch"));
        a.tasks.push(ao_task("pr-1", "Fetch 18 trade PDFs & press releases", "fetch", "Page reader", "18/18 fetched (0 errors)", AoAgentStatus.Done, 6400, 3800, 24000));
        a.tasks.push(ao_task("pr-2", "Extract unit shipment tables with quotes", "cite", "Extractor", "94 figures extracted", AoAgentStatus.Done, 10300, 2800, 20000));
        a.context.push(ao_context_item("Extracted Quotes.json", "94 verbatim citations", kui::ProIcon.Code));
        list.push(a);
    }

    // 4: Competitor scan
    {
        var a = make_agent(
            "competitor-scan", "researcher", "Competitor scan", "Research",
            "Compare price, range and channels across nine makers",
            "GPT-6 Mini", "openai", AoAgentStatus.Done, 3000, 39000,
            34800, 7200, 14000, 0.05,
            "Map commuter, trekking, and cargo specs plus DTC vs dealer share across 9 leading brands.",
            "{\n  \"tool\": \"compare_matrix\",\n  \"makers\": [\"Riese & Müller\", \"Cube\", \"Gazelle\", \"Canyon\", \"VanMoof\", \"Cowboy\", \"Kalkhoff\", \"Moustache\", \"Specialized\"]\n}",
            "Dealer networks still drive 74% of €3,200+ trekking volume; DTC leads urban lightweight.",
        );
        a.tools.push(buf16("web")); a.tools.push(buf16("code"));
        a.tasks.push(ao_task("cs-1", "Map dealer vs DTC channel split", "web", "Web search", "9 brands profiled", AoAgentStatus.Done, 3500, 16000, 21400));
        a.tasks.push(ao_task("cs-2", "Benchmark battery Wh & mid-drive motors", "code", "Python", "Bosch 68% share in €3k+ tier", AoAgentStatus.Done, 21000, 17200, 20600));
        a.context.push(ao_context_item("Channel Split Matrix", "9 OEMs · DTC vs IBD", kui::ProIcon.Database));
        list.push(a);
    }

    // 5: Pricing scraper
    {
        var a = make_agent(
            "pricing-scraper", "competitor-scan", "Pricing scraper", "Research",
            "Collect list prices for 64 models from the makers' shops",
            "Gemini 3.8 Flash", "gemini", AoAgentStatus.Done, 5200, 22200,
            29400, 4600, 11200, 0.03,
            "Scrape current EUR MSRP and promo discounts across 64 flagship 2025 e-bike SKUs.",
            "{\n  \"tool\": \"scrape_catalog\",\n  \"models\": 64,\n  \"region\": \"DE/NL/FR\"\n}",
            "Median MSRP €3,490 (-4.2% YoY); cargo tier median €5,190.",
        );
        a.tools.push(buf16("fetch")); a.tools.push(buf16("code"));
        a.tasks.push(ao_task("ps-1", "Crawl 64 product pages in DE/NL stores", "fetch", "Page reader", "64 SKUs parsed", AoAgentStatus.Done, 5600, 10400, 19800));
        a.tasks.push(ao_task("ps-2", "Compute MSRP quartiles by frame category", "code", "Python", "4 tier medians exported", AoAgentStatus.Done, 16200, 5600, 14200));
        a.context.push(ao_context_item("64_Model_Prices.csv", "EUR MSRP + promo delta", kui::ProIcon.Database));
        list.push(a);
    }

    // 6: Data analyst
    {
        var a = make_agent(
            "data-analyst", "orchestrator", "Data analyst", "Analysis",
            "Size the market and model its growth up to 2028",
            "GPT-6 Sol", "openai", AoAgentStatus.Done, 12800, 71800,
            64200, 13800, 31000, 0.31,
            "Reconcile top-down country registrations with bottom-up maker filings and project 2025–2028 CAGR.",
            "{\n  \"tool\": \"python_sandbox\",\n  \"script\": \"forecast_eu_ebike_2028.py\"\n}",
            "2025 EU27+UK market sized at €11.8B (5.42M units), 7.6% CAGR through 2028 (€14.7B).",
        );
        a.tools.push(buf16("sql")); a.tools.push(buf16("code")); a.tools.push(buf16("chart"));
        a.tasks.push(ao_task("da-1", "Coordinate Filings reader & Market sizing", "delegate", "Handoff", "7 annual reports + 14 countries", AoAgentStatus.Done, 13200, 18000, 26000));
        a.tasks.push(ao_task("da-2", "Run 2025–2028 base/bull/bear Monte Carlo", "code", "Python", "7.6% base CAGR (R²=0.94)", AoAgentStatus.Done, 48000, 14000, 31400));
        a.tasks.push(ao_task("da-3", "Validate margin recovery after inventory clear", "sql", "DuckDB", "Gross margin +210 bps in H2", AoAgentStatus.Done, 62500, 8800, 20600));
        a.context.push(ao_context_item("EU27_Forecast_2028.parquet", "3 scenarios · 14 countries", kui::ProIcon.Database));
        a.context.push(ao_context_item("6 Publication Charts", "SVG vector series", kui::ProIcon.UsageChart));
        list.push(a);
    }

    // 7: Filings reader
    {
        var a = make_agent(
            "filings-reader", "data-analyst", "Filings reader", "Analysis",
            "Pull revenue and margins from seven annual reports",
            "Sonnet 5.5", "claude", AoAgentStatus.Done, 13500, 33500,
            52000, 8400, 29500, 0.19,
            "Parse FY24/H1-25 IFRS segment tables from Accell, Pon.Bike, Pierer Mobility, Shimano EU, Bosch eBike, Giant EU, and Merida.",
            "{\n  \"tool\": \"pdf_tables\",\n  \"filings\": 7,\n  \"metrics\": [\"revenue_eur\", \"ebitda_margin\", \"inventory_days\"]\n}",
            "Extracted IFRS segment revenue and inventory-days trend across all 7 public filings.",
        );
        a.tools.push(buf16("doc")); a.tools.push(buf16("sql"));
        a.tasks.push(ao_task("fr-1", "Parse 7 IFRS annual & interim PDFs", "doc", "PDF parser", "31 financial tables", AoAgentStatus.Done, 14000, 11200, 38400));
        a.tasks.push(ao_task("fr-2", "Standardize EUR segment margins", "sql", "DuckDB", "7/7 issuers normalized", AoAgentStatus.Done, 25600, 7500, 22000));
        a.context.push(ao_context_item("IFRS_Segment_Margins.sql", "7 issuers · FY22–FY25", kui::ProIcon.Database));
        list.push(a);
    }

    // 8: Market sizing
    {
        var a = make_agent(
            "market-sizing", "data-analyst", "Market sizing", "Analysis",
            "Estimate the 2025 market size for each country",
            "GPT-6 Mini", "openai", AoAgentStatus.Done, 34000, 59000,
            26500, 5500, 12000, 0.04,
            "Combine national cycling federation counts with ASP tiers for DE, NL, FR, BE, AT, IT, CH, ES, DK, SE, PL, UK.",
            "{\n  \"tool\": \"python_sandbox\",\n  \"countries\": 12,\n  \"output\": \"country_tam_2025.json\"\n}",
            "DE leads at 2.05M units (€5.1B), followed by NL (0.71M) and FR (0.68M).",
        );
        a.tools.push(buf16("sql")); a.tools.push(buf16("code"));
        a.tasks.push(ao_task("ms-1", "Join federation unit series with country ASP", "sql", "DuckDB", "12 country rows built", AoAgentStatus.Done, 34600, 13400, 17200));
        a.tasks.push(ao_task("ms-2", "Cross-check import/export Eurostat CN 871160", "code", "Python", "Variance < 1.8%", AoAgentStatus.Done, 48500, 10100, 14800));
        a.context.push(ao_context_item("country_tam_2025.json", "12 European markets", kui::ProIcon.Code));
        list.push(a);
    }

    // 9: Chart builder
    {
        var a = make_agent(
            "chart-builder", "data-analyst", "Chart builder", "Analysis",
            "Draw the six charts for the report",
            "Sonnet 5.5", "claude", AoAgentStatus.Done, 59300, 70300,
            19200, 4800, 7400, 0.08,
            "Render 6 publication-grade charts: country TAM, OEM share, price vs battery Wh, channel mix, inventory days, and 2028 forecast.",
            "{\n  \"tool\": \"render_charts\",\n  \"count\": 6,\n  \"format\": \"svg\"\n}",
            "Rendered Fig 1–Fig 6 with consistent monochrome + accent palette.",
        );
        a.tools.push(buf16("chart")); a.tools.push(buf16("code"));
        a.tasks.push(ao_task("cb-1", "Generate Fig 1–3 (TAM, OEM share, pricing)", "chart", "Charting", "3 SVG figures exported", AoAgentStatus.Done, 59600, 5200, 12100));
        a.tasks.push(ao_task("cb-2", "Generate Fig 4–6 (channels, inventory, 2028)", "chart", "Charting", "3 SVG figures exported", AoAgentStatus.Done, 65000, 5000, 11900));
        a.context.push(ao_context_item("Figures 1–6 Bundle", "6 vector charts", kui::ProIcon.UsageChart));
        list.push(a);
    }

    // 10: Writer
    {
        var a = make_agent(
            "writer", "orchestrator", "Writer", "Writing",
            "Draft the report from the findings and the charts",
            "Opus 5.5", "claude", AoAgentStatus.Waiting, 44000, -1,
            46800, 11200, 22000, 0.34,
            "Synthesize executive summary and 6 analytical chapters with inline source citations and embedded Fig 1–6.",
            "{\n  \"tool\": \"request_approval\",\n  \"scope\": \"research/Q4-EU-Ebike-Report.md\",\n  \"notify\": \"#product-strategy\"\n}",
            "Executive summary & section structure ready · waiting for permission to write shared report file.",
        );
        set96(a.ask, "Publish draft to shared Research folder and notify #product-strategy?");
        a.tools.push(buf16("doc")); a.tools.push(buf16("cite")); a.tools.push(buf16("delegate"));
        a.tasks.push(ao_task("w-1", "Generate six-section report architecture", "delegate", "Outline", "6 sections + exec summary", AoAgentStatus.Done, 44500, 7700, 14600));
        a.tasks.push(ao_task("w-2", "Draft Executive Summary & key takeaways", "doc", "Document", "1,120 words · 19 citations", AoAgentStatus.Done, 53000, 21000, 28400));
        a.tasks.push(ao_task("w-3", "Confirm shared folder write permission", "cite", "Approval", "Awaiting operator decision", AoAgentStatus.Waiting, 75000, 20000, 15000));
        a.context.push(ao_context_item("Executive Summary Draft.md", "1,120 words", kui::ProIcon.PageDoc));
        a.context.push(ao_context_item("Citation Ledger", "94 source anchors", kui::ProIcon.Note));
        list.push(a);
    }

    // 11: Outline
    {
        var a = make_agent(
            "outline", "writer", "Outline", "Writing",
            "Outline six sections and the executive summary",
            "Sonnet 5.5", "claude", AoAgentStatus.Done, 44500, 52200,
            12400, 2600, 6200, 0.05,
            "Structure a 6-part institutional market report mapping every chart and table to a thesis claim.",
            "{\n  \"tool\": \"write_outline\",\n  \"sections\": 6\n}",
            "1. Demand Reset · 2. Maker Share · 3. Pricing Tiers · 4. Retail vs DTC · 5. Margin Recovery · 6. 2028 Outlook.",
        );
        a.tools.push(buf16("doc"));
        a.tasks.push(ao_task("ol-1", "Structure 6 chapters & chart placements", "doc", "Outliner", "Outline approved by Writer", AoAgentStatus.Done, 44800, 7200, 15000));
        a.context.push(ao_context_item("Report_Outline_v1.md", "6 sections · 6 figures", kui::ProIcon.PageDoc));
        list.push(a);
    }

    // 12: Section drafter
    {
        var a = make_agent(
            "section-drafter", "writer", "Section drafter", "Writing",
            "Write sections 1–6 with a citation for every number",
            "Sonnet 5.5", "claude", AoAgentStatus.Queued, -1, -1,
            0, 0, 0, 0.0,
            "Queued behind Writer's folder permission check to write full sections 1–6.",
            "{\n  \"status\": \"queued\",\n  \"blocked_by\": \"writer\"\n}",
            "Waiting for Writer approval before streaming sections 1–6.",
        );
        a.tools.push(buf16("doc")); a.tools.push(buf16("cite"));
        a.tasks.push(ao_task("sd-1", "Draft chapters 1–6 with inline citations", "doc", "Document", "Queued on Writer", AoAgentStatus.Queued, 0, 0, 0));
        a.context.push(ao_context_item("Report_Outline_v1.md", "Upstream blueprint", kui::ProIcon.PageDoc));
        list.push(a);
    }

    // 13: Fact-checker
    {
        var a = make_agent(
            "fact-checker", "orchestrator", "Fact-checker", "Review",
            "Check every number and quote in the findings",
            "Sonnet 5.5", "claude", AoAgentStatus.Running, 72000, -1,
            14200, 3400, 6800, 0.09,
            "Cross-verify all 58 quantitative claims and direct quotes against primary PDFs and trade releases.",
            "{\n  \"tool\": \"verify_claims\",\n  \"total_claims\": 58,\n  \"verified_so_far\": 49\n}",
            "49/58 claims verified; retrying remaining 9 after upstream rate limit.",
        );
        a.tools.push(buf16("fetch")); a.tools.push(buf16("cite")); a.tools.push(buf16("delegate"));
        a.tasks.push(ao_task("fc-1", "Extract 58 numerical assertions from draft", "cite", "Extractor", "58 claims indexed", AoAgentStatus.Done, 72400, 4200, 7800));
        a.tasks.push(ao_task("fc-2", "Supervise source-check batch & backoff retry", "delegate", "Retry supervisor", "49/58 verified", AoAgentStatus.Running, 77000, 18000, 9800));
        a.context.push(ao_context_item("Claim_Audit_Log.json", "49/58 verified", kui::ProIcon.Shield));
        list.push(a);
    }

    // 14: Claim check
    {
        var a = make_agent(
            "claim-check", "fact-checker", "Claim check", "Review",
            "Check 58 claims against their sources",
            "GPT-6 Mini", "openai", AoAgentStatus.Failed, 73000, 81500,
            6400, 1100, 2000, 0.03,
            "Verify claims 1..58 against cached source snapshots and live archive endpoints.",
            "{\n  \"tool\": \"verify_source_batch\",\n  \"batch_size\": 58,\n  \"failed_at\": 42\n}",
            "41 claims confirmed; aborted on claim #42 with HTTP 429 Too Many Requests.",
        );
        set128(a.error, "HTTP 429 rate limit on ZIV archive endpoint after verifying 41 of 58 claims.");
        a.tools.push(buf16("fetch")); a.tools.push(buf16("cite"));
        a.tasks.push(ao_task("cc-1", "Verify claims 1–41 against primary filings", "cite", "Verifier", "41 matched verbatim", AoAgentStatus.Done, 73200, 5600, 5400));
        a.tasks.push(ao_task("cc-2", "Fetch ZIV archive table for claims 42–58", "fetch", "Page reader", "429 Too Many Requests", AoAgentStatus.Failed, 79000, 2500, 2100));
        a.context.push(ao_context_item("Failed Batch #42–58", "17 claims remaining", kui::ProIcon.AlertTriangle));
        list.push(a);
    }

    // 15: Claim check · retry
    {
        var a = make_agent(
            "claim-check-retry", "fact-checker", "Claim check · retry", "Review · retry",
            "Check the 17 claims that are left, with backoff",
            "GPT-6 Mini", "openai", AoAgentStatus.Running, 83000, -1,
            2200, 500, 1100, 0.01,
            "Verify remaining claims 42..58 with 600ms exponential backoff and local PDF cache fallback.",
            "{\n  \"tool\": \"verify_source_batch\",\n  \"claims\": \"42..58\",\n  \"backoff_ms\": 600\n}",
            "8 of 17 remaining claims verified (0 discrepancies found so far).",
        );
        set32(a.retry_of, "claim-check");
        a.tools.push(buf16("fetch")); a.tools.push(buf16("cite")); a.tools.push(buf16("code"));
        a.tasks.push(ao_task("ccr-1", "Verify claims 42–49 from cached PDFs", "cite", "Verifier", "8/17 verified", AoAgentStatus.Done, 83400, 5800, 1600));
        a.tasks.push(ao_task("ccr-2", "Verify claims 50–58 with 600ms backoff", "fetch", "Page reader", "Checking claim 51/58…", AoAgentStatus.Running, 89400, 5600, 1100));
        a.context.push(ao_context_item("Retry Policy", "Exponential backoff · 600ms", kui::ProIcon.Refresh));
        list.push(a);
    }

    // 16: Reviewer
    {
        var a = make_agent(
            "reviewer", "orchestrator", "Reviewer", "Review",
            "Read the draft end to end and sign it off",
            "Opus 5.5", "claude", AoAgentStatus.Queued, -1, -1,
            0, 0, 0, 0.0,
            "Perform final editorial and numerical consistency sign-off once Writer and Fact-checker complete.",
            "{\n  \"status\": \"queued\",\n  \"depends_on\": [\"writer\", \"fact-checker\"]\n}",
            "Queued until all six report sections and 58 claim checks complete.",
        );
        a.tools.push(buf16("doc"));
        a.tasks.push(ao_task("rv-1", "End-to-end coherence & executive sign-off", "doc", "Editorial review", "Queued", AoAgentStatus.Queued, 0, 0, 0));
        a.context.push(ao_context_item("Sign-off Rubric.md", "Accuracy · tone · citations", kui::ProIcon.Shield));
        list.push(a);
    }

    list
}

fn default_market_research_events() -> AoEvent[..32] {
    var list: AoEvent[..32] = [];
    list.push(ao_event("ev-1", 0, "orchestrator", "Orchestrator", AoEventKind.Start, "Started run_8f3a2c on Market research"));
    list.push(ao_event("ev-2", 1200, "researcher", "Researcher", AoEventKind.Handoff, "Orchestrator delegated European OEM sales & pricing scan"));
    list.push(ao_event("ev-3", 12800, "data-analyst", "Data analyst", AoEventKind.Handoff, "Orchestrator delegated 2025–2028 market sizing & IFRS margin model"));
    list.push(ao_event("ev-4", 13300, "page-reader", "Page reader", AoEventKind.Done, "Extracted 94 unit figures from 18 primary trade bulletins"));
    list.push(ao_event("ev-5", 33500, "filings-reader", "Filings reader", AoEventKind.Tool, "Parsed segment revenue & inventory days across 7 annual reports"));
    list.push(ao_event("ev-6", 42200, "researcher", "Researcher", AoEventKind.Done, "Completed 12-maker unit matrix and 64-model retail price catalog"));
    list.push(ao_event("ev-7", 44000, "writer", "Writer", AoEventKind.Handoff, "Orchestrator handed merged tables & 6 charts to Writer"));
    list.push(ao_event("ev-8", 70300, "chart-builder", "Chart builder", AoEventKind.Done, "Rendered Figures 1–6 in publication vector format"));
    list.push(ao_event("ev-9", 71800, "data-analyst", "Data analyst", AoEventKind.Done, "Sized 2025 EU market at €11.8B (7.6% CAGR through 2028)"));
    list.push(ao_event("ev-10", 75000, "writer", "Writer", AoEventKind.Approval, "Waiting for approval: Publish draft to shared Research folder?"));
    list.push(ao_event("ev-11", 81500, "claim-check", "Claim check", AoEventKind.Error, "HTTP 429 rate limit on ZIV archive endpoint at claim 42/58"));
    list.push(ao_event("ev-12", 83000, "claim-check-retry", "Claim check · retry", AoEventKind.Retry, "Fact-checker spawned backoff retry for remaining 17 claims"));
    list
}

// --- Screen Constructor & All 14 Builders / Accessors ---

fn new(id: const u8[:] = "agent-orchestration") -> AgentOrchestrationScreen {
    var s = AgentOrchestrationScreen {
        id_str: id,
        shell: kui::AppShell {
            id_str: "agent-orchestration-shell",
            layout: kui::AppShellLayout.Inset,
            side_cards: false,
            has_work_area: false,
            panel_open: false,
            active_nav: 0,
            ..
        },
        agents: default_market_research_agents(),
        events: default_market_research_events(),
        ..
    };
    set48(s.project, "Market research");
    set32(s.run_id, "run_8f3a2c");
    s
}

fn standalone(s: AgentOrchestrationScreen) -> AgentOrchestrationScreen {
    AgentOrchestrationScreen { unframed: true, ..s }
}

fn with_project(s: AgentOrchestrationScreen, project: const u8[:]) -> AgentOrchestrationScreen {
    var o = s;
    set48(o.project, project);
    o
}

fn with_run_id(s: AgentOrchestrationScreen, run_id: const u8[:]) -> AgentOrchestrationScreen {
    var o = s;
    set32(o.run_id, run_id);
    o
}

fn with_agents(s: AgentOrchestrationScreen, agents: const AoAgent[:]) -> AgentOrchestrationScreen {
    var o = s;
    o.agents.clear();
    for i in 0..min(agents.len, 24) {
        o.agents.push(agents[i]);
    }
    o.focused_agent_idx = 0;
    o.selected_agent.clear();
    o.last_selected_agent.clear();
    o.expanded_trace_agents.clear();
    o.pan_initialized = false;
    o
}

fn with_events(s: AgentOrchestrationScreen, events: const AoEvent[:]) -> AgentOrchestrationScreen {
    var o = s;
    o.events.clear();
    for i in 0..min(events.len, 32) {
        o.events.push(events[i]);
    }
    o
}

fn with_elapsed_ms(s: AgentOrchestrationScreen, elapsed_ms: i64) -> AgentOrchestrationScreen {
    AgentOrchestrationScreen { base_elapsed_ms: max(0, elapsed_ms), ..s }
}

fn with_live(s: AgentOrchestrationScreen, live: bool) -> AgentOrchestrationScreen {
    AgentOrchestrationScreen { live: live, paused: !live, ..s }
}

fn with_default_tab(s: AgentOrchestrationScreen, tab: AoRunTab) -> AgentOrchestrationScreen {
    AgentOrchestrationScreen { run_tab: tab, ..s }
}

fn with_selected_agent(s: AgentOrchestrationScreen, agent_id: const u8[:]) -> AgentOrchestrationScreen {
    var o = s;
    if agent_id.len > 0 {
        set32(o.selected_agent, agent_id);
        set32(o.last_selected_agent, agent_id);
    } else {
        o.selected_agent.clear();
    }
    o
}

fn with_loading(s: AgentOrchestrationScreen, loading: bool) -> AgentOrchestrationScreen {
    AgentOrchestrationScreen { loading: loading, ..s }
}

fn with_empty(s: AgentOrchestrationScreen, empty: bool) -> AgentOrchestrationScreen {
    AgentOrchestrationScreen { empty: empty, ..s }
}

fn set_loading(s: AgentOrchestrationScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AgentOrchestrationScreen&, empty: bool) {
    s.empty = empty;
}

fn selected_agent_id(s: const AgentOrchestrationScreen&) -> const u8[:] {
    s.selected_agent
}

// --- Core State & Logic Methods ---

fn is_flowing(s: const AgentOrchestrationScreen&) -> bool {
    s.live && !s.paused && !s.stopped && !s.loading && !s.empty
}

fn current_elapsed_ms(s: const AgentOrchestrationScreen&) -> i64 {
    if s.empty { return 0; }
    if s.tick_origin >= 0.0 && s.is_flowing() {
        let delta = max(0, floor((kui_ui::now_secs() - s.tick_origin) * 1000.0) as i64);
        return s.base_elapsed_ms + delta;
    }
    s.base_elapsed_ms
}

fn emit(
    s: AgentOrchestrationScreen&,
    kind: AgentOrchestrationEventKind,
    text: const u8[:] = "",
    has_agent: bool = false,
    approved: bool = false,
    run_action: AoRunAction = AoRunAction.Start,
) {
    if s.emitted.len >= 16 { return; }
    var ev = AgentOrchestrationEvent {
        kind: kind,
        has_agent: has_agent,
        approved: approved,
        run_action: run_action,
        ..
    };
    set48(ev.text, text);
    s.emitted.push(ev);
}

fn push_toast(s: AgentOrchestrationScreen&, msg: const u8[:]) {
    set96(s.toast_msg, msg);
    s.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs(), paused: 0.0, hover_start: -1.0 };
}

fn find_agent_idx(s: const AgentOrchestrationScreen&, agent_id: const u8[:]) -> i64 {
    if agent_id.len == 0 { return -1; }
    for i in 0..s.agents.len {
        if s.agents[i].id == agent_id { return i; }
    }
    -1
}

fn is_trace_expanded(s: const AgentOrchestrationScreen&, agent_id: const u8[:]) -> bool {
    for eid in s.expanded_trace_agents {
        if eid == agent_id { return true; }
    }
    false
}

fn toggle_trace_expanded(s: AgentOrchestrationScreen&, agent_id: const u8[:]) {
    for i in 0..s.expanded_trace_agents.len {
        if s.expanded_trace_agents[i] == agent_id {
            for j in (i + 1)..s.expanded_trace_agents.len {
                s.expanded_trace_agents[j - 1] = s.expanded_trace_agents[j];
            }
            s.expanded_trace_agents.pop();
            return;
        }
    }
    if s.expanded_trace_agents.len < 24 {
        s.expanded_trace_agents.push(buf32(agent_id));
    }
}

fn open_agent(s: AgentOrchestrationScreen&, agent_id: const u8[:]) {
    let ordered, _, _ = layout_agent_tree(s.agents);
    for pos_idx in 0..ordered.len {
        if s.agents[ordered[pos_idx].index].id == agent_id {
            s.focused_agent_idx = pos_idx;
            let node = ordered[pos_idx];
            let vw = s.measured_width;
            let visible_w: f32 = if vw >= 640.0 { max(240.0, vw - 408.0) } else { vw };
            let card_right = s.pan_x + (node.x + CARD_W) * s.zoom;
            let card_left = s.pan_x + node.x * s.zoom;
            if card_right > visible_w - 16.0 {
                s.pan_x -= card_right - (visible_w - 28.0);
            }
            if card_left < 16.0 {
                s.pan_x += 24.0 - card_left;
            }
            break;
        }
    }
    set32(s.selected_agent, agent_id);
    set32(s.last_selected_agent, agent_id);
    s.emit(AgentOrchestrationEventKind.SelectAgent, agent_id, true);
}

fn close_agent(s: AgentOrchestrationScreen&) {
    if s.selected_agent.len > 0 {
        s.selected_agent.clear();
        s.emit(AgentOrchestrationEventKind.SelectAgent, "", false);
    }
}

// Generic approval / rejection handler working on ANY waiting agent in ANY tree.
fn resolve_waiting_agent(s: AgentOrchestrationScreen&, agent_id: const u8[:], approve: bool) {
    let now_ms = s.current_elapsed_ms();
    var agent_name: u8[..40] = [];
    set40(agent_name, "Agent");

    for i in 0..s.agents.len {
        if s.agents[i].id == agent_id {
            set40(agent_name, s.agents[i].name);
            if approve {
                s.agents[i].status = AoAgentStatus.Running;
                s.agents[i].ask.clear();
                for ti in 0..s.agents[i].tasks.len {
                    if s.agents[i].tasks[ti].status == AoAgentStatus.Waiting {
                        s.agents[i].tasks[ti].status = AoAgentStatus.Done;
                        set48(s.agents[i].tasks[ti].result, "Approved by operator");
                    }
                }
            } else {
                s.agents[i].status = AoAgentStatus.Stopped;
                s.agents[i].end_ms = now_ms;
                s.agents[i].ask.clear();
            }
        } else if s.agents[i].parent.len > 0 && s.agents[i].parent == agent_id && s.agents[i].status == AoAgentStatus.Queued {
            if approve {
                s.agents[i].status = AoAgentStatus.Running;
                s.agents[i].start_ms = now_ms;
            } else {
                s.agents[i].status = AoAgentStatus.Stopped;
            }
        }
    }

    var text: u8[..128] = [];
    if approve {
        format(text, "Approved ", agent_name, " — resumed downstream drafter");
    } else {
        format(text, "Rejected ", agent_name, " — stopped branch");
    }

    if s.events.len < 32 {
        var ev_id: u8[..24] = [];
        format(ev_id, "ev-res-", s.events.len + 1);
        let kind = if approve { AoEventKind.Handoff } else { AoEventKind.Done };
        s.events.push(ao_event(ev_id, now_ms, agent_id, agent_name, kind, text));
    }

    s.push_toast(text);
    s.emit(AgentOrchestrationEventKind.Resolve, agent_id, true, approve);
}

fn handle_run_action(s: AgentOrchestrationScreen&, action: AoRunAction, chinese: bool = false) {
    match action {
        Start => {
            s.empty = false;
            s.stopped = false;
            s.paused = false;
            s.live = true;
            s.base_elapsed_ms = 95000;
            s.tick_origin = kui_ui::now_secs();
        },
        Pause => {
            s.base_elapsed_ms = s.current_elapsed_ms();
            s.tick_origin = -1.0;
            s.paused = true;
        },
        Resume => {
            s.paused = false;
            s.live = true;
            s.tick_origin = kui_ui::now_secs();
        },
        Stop => {
            let now = s.current_elapsed_ms();
            s.base_elapsed_ms = now;
            s.tick_origin = -1.0;
            s.stopped = true;
            s.live = false;
            for i in 0..s.agents.len {
                let st = s.agents[i].status;
                if st == AoAgentStatus.Running || st == AoAgentStatus.Waiting || st == AoAgentStatus.Queued {
                    s.agents[i].status = AoAgentStatus.Stopped;
                    if s.agents[i].start_ms >= 0 && s.agents[i].end_ms < 0 {
                        s.agents[i].end_ms = now;
                    }
                }
            }
            s.push_toast(if chinese { "已停止运行" } else { "Run stopped" });
        },
        Restart => {
            s.agents = default_market_research_agents();
            s.events = default_market_research_events();
            s.stopped = false;
            s.paused = false;
            s.live = true;
            s.base_elapsed_ms = 95000;
            s.tick_origin = kui_ui::now_secs();
            s.push_toast(if chinese { "正在重新运行编排" } else { "Replaying orchestration" });
        },
    }
    s.emit(AgentOrchestrationEventKind.RunControl, "", false, false, action);
}

fn fit_to_view(s: AgentOrchestrationScreen&) {
    let _, world_w, world_h = layout_agent_tree(s.agents);
    let vw = s.measured_width;
    let panel_offset: f32 = if s.selected_agent.len > 0 && vw >= 640.0 { 398.0 } else { 0.0 };
    let avail_w = max(220.0, vw - panel_offset - 48.0);
    let run_h: f32 = if s.run_panel_folded { 44.0 } else { s.run_panel_height };
    let avail_h = max(180.0, s.measured_height - run_h - 88.0);
    let fit_z = kui_ui::clampf(min(avail_w / max(1.0, world_w), avail_h / max(1.0, world_h)), 0.45, 1.0);
    s.zoom = round(fit_z * 20.0) / 20.0;
    s.pan_x = max(16.0, (avail_w - world_w * s.zoom) * 0.5 + 20.0);
    s.pan_y = 44.0;
}

fn jump_next_running(s: AgentOrchestrationScreen&) {
    let ordered, _, _ = layout_agent_tree(s.agents);
    if ordered.len == 0 { return; }
    let n = ordered.len;
    for offset in 1..(n + 1) {
        let cand = (s.focused_agent_idx + offset) % n;
        let ag .= s.agents[ordered[cand].index];
        if ag.status == AoAgentStatus.Running || ag.status == AoAgentStatus.Waiting {
            s.focused_agent_idx = cand;
            let node = ordered[cand];
            let vw = s.measured_width;
            let run_h: f32 = if s.run_panel_folded { 44.0 } else { s.run_panel_height };
            let vh = max(220.0, s.measured_height - run_h);
            s.pan_x = vw * 0.5 - (node.x + CARD_W * 0.5) * s.zoom;
            s.pan_y = max(36.0, vh * 0.45 - (node.y + CARD_H * 0.5) * s.zoom);
            let target_id = buf32(ag.id);
            s.open_agent(target_id);
            return;
        }
    }
}

fn is_in_selected_lineage(s: const AgentOrchestrationScreen&, agent_idx: i64) -> bool {
    if s.selected_agent.len == 0 { return true; }
    if agent_idx < 0 || agent_idx >= s.agents.len { return false; }
    let target .= s.agents[agent_idx];
    if target.id == s.selected_agent { return true; }

    // Check if `target` is a descendant of `selected_agent`
    var cur_p = target.parent;
    for _step in 0..24 {
        if cur_p.len == 0 { break; }
        if cur_p == s.selected_agent { return true; }
        let pidx = s.find_agent_idx(cur_p);
        if pidx < 0 { break; }
        cur_p = s.agents[pidx].parent;
    }

    // Check if `target` is an ancestor of `selected_agent`
    let sidx = s.find_agent_idx(s.selected_agent);
    if sidx < 0 { return false; }
    var anc_p = s.agents[sidx].parent;
    for _step in 0..24 {
        if anc_p.len == 0 { break; }
        if anc_p == target.id { return true; }
        let pidx = s.find_agent_idx(anc_p);
        if pidx < 0 { break; }
        anc_p = s.agents[pidx].parent;
    }
    false
}

fn visible_event_indices(s: const AgentOrchestrationScreen&, now_ms: i64) -> i64[..32] {
    var out: i64[..32] = [];
    if s.empty { return out; }
    for i in 0..s.events.len {
        if s.events[i].at_ms <= now_ms {
            out.push(i);
        }
    }
    out
}

// --- Input & Interaction Update ---

fn handle_keys(s: AgentOrchestrationScreen&, ui: kui_ui::Ui&) {
    if s.shell.cmd_open || s.shell.mobile_side_open { return; }
    var has_text = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput { has_text = true; break; }
    }
    let ordered, _, _ = layout_agent_tree(s.agents);

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown && ev.kind != kui_ui::UiEventKind.TextInput { continue; }
        let k = ui.event_key_name(ev);
        if has_text && ev.kind == kui_ui::UiEventKind.KeyDown && k.len == 1 && !ev.alt && !ev.ctrl && !ev.meta {
            continue;
        }
        let cp = ev.codepoint;

        if ev.alt && ev.kind == kui_ui::UiEventKind.KeyDown {
            let step: f32 = if ev.shift { 72.0 } else { 28.0 };
            if k == "Left" || k == "ArrowLeft" || k == "left" { s.pan_x += step; continue; }
            if k == "Right" || k == "ArrowRight" || k == "right" { s.pan_x -= step; continue; }
            if k == "Up" || k == "ArrowUp" || k == "up" { s.pan_y += step; continue; }
            if k == "Down" || k == "ArrowDown" || k == "down" { s.pan_y -= step; continue; }
            continue;
        }

        if k == "Escape" || k == "escape" {
            if s.project_menu_open || s.run_menu_open {
                s.project_menu_open = false;
                s.run_menu_open = false;
            } else {
                s.close_agent();
            }
            continue;
        }

        if ev.ctrl || ev.meta || ordered.len == 0 { continue; }

        if k == "Down" || k == "ArrowDown" || k == "down" || k == "j" || k == "J" || cp == 106 || cp == 74 {
            let next = min(ordered.len - 1, s.focused_agent_idx + 1);
            s.focused_agent_idx = next;
            if s.selected_agent.len > 0 {
                let id = buf32(s.agents[ordered[next].index].id);
                s.open_agent(id);
            }
        } else if k == "Up" || k == "ArrowUp" || k == "up" || k == "k" || k == "K" || cp == 107 || cp == 75 {
            let prev = max(0, s.focused_agent_idx - 1);
            s.focused_agent_idx = prev;
            if s.selected_agent.len > 0 {
                let id = buf32(s.agents[ordered[prev].index].id);
                s.open_agent(id);
            }
        } else if k == "Home" || k == "home" {
            s.focused_agent_idx = 0;
        } else if k == "End" || k == "end" {
            s.focused_agent_idx = ordered.len - 1;
        } else if (k == "Enter" || k == "Return" || k == "enter" || k == "Space" || k == "space" || k == " " || cp == 32) && ui.clicked_eid == 0 {
            let fi = min(max(0, s.focused_agent_idx), ordered.len - 1);
            let id = buf32(s.agents[ordered[fi].index].id);
            s.open_agent(id);
        } else if k == "+" || k == "=" || cp == 43 || cp == 61 {
            s.zoom = kui_ui::clampf(s.zoom + 0.10, 0.45, 1.25);
        } else if k == "-" || cp == 45 {
            s.zoom = kui_ui::clampf(s.zoom - 0.10, 0.45, 1.25);
        } else if (k == "1" && ev.shift) || k == "!" || cp == 33 {
            s.fit_to_view();
        }
    }
}

fn handle_pointer(s: AgentOrchestrationScreen&, ui: kui_ui::Ui&, base: u64) {
    if s.shell.cmd_open || s.shell.mobile_side_open { return; }
    let grip_id = key(base, "run-grip");
    let vp_id = key(base, "canvas-vp");
    let grip_b = ui.bounds_of(grip_id);
    let vp_b = ui.bounds_of(vp_id);
    let insp_b = ui.bounds_of(key(base, "ao-inspector"));
    let proj_b = ui.bounds_of(key(base, "proj-menu-card"));
    let runm_b = ui.bounds_of(key(base, "run-menu-card"));
    let top_bar_open_menus = s.project_menu_open || s.run_menu_open;
    let narrow_sheet = s.selected_agent.len > 0 && s.measured_width < 640.0;

    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
            let pt = kui_ui::point(ev.x, ev.y);
            let hit_grip = ui.is_pressed(grip_id) || ui.was_clicked(grip_id) || ui.double_clicked_eid == grip_id
                || (!narrow_sheet && !top_bar_open_menus && grip_b.contains(pt));
            if hit_grip {
                if ev.clicks >= 2 || ui.double_clicked_eid == grip_id {
                    s.run_panel_folded = false;
                    s.run_panel_height = 224.0;
                    s.drag_kind = DragKind.None;
                } else {
                    s.run_panel_folded = false;
                    s.drag_kind = DragKind.ResizeRunPanel;
                    s.drag_start_y = ev.y;
                    s.drag_orig_h = s.run_panel_height;
                }
                continue;
            }
            let hit_vp = ui.is_pressed(vp_id) || ui.was_clicked(vp_id)
                || (ui.clicked_eid == 0 && ui.pressed_eid == 0 && !narrow_sheet && vp_b.contains(pt)
                    && !(s.selected_agent.len > 0 && insp_b.contains(pt))
                    && !(s.project_menu_open && proj_b.contains(pt))
                    && !(s.run_menu_open && runm_b.contains(pt)));
            if hit_vp {
                s.project_menu_open = false;
                s.run_menu_open = false;
                s.drag_kind = DragKind.CanvasPan;
                s.drag_start_x = ev.x;
                s.drag_start_y = ev.y;
                s.drag_orig_pan_x = s.pan_x;
                s.drag_orig_pan_y = s.pan_y;
            }
        } else if ev.kind == kui_ui::UiEventKind.MouseMove || ev.kind == kui_ui::UiEventKind.MouseUp {
            if s.drag_kind == DragKind.CanvasPan {
                s.pan_x = s.drag_orig_pan_x + (ev.x - s.drag_start_x);
                s.pan_y = s.drag_orig_pan_y + (ev.y - s.drag_start_y);
                if ev.kind == kui_ui::UiEventKind.MouseUp || ev.cancelled {
                    s.drag_kind = DragKind.None;
                }
            } else if s.drag_kind == DragKind.ResizeRunPanel {
                let dy = ev.y - s.drag_start_y;
                s.run_panel_height = kui_ui::clampf(s.drag_orig_h - dy, 132.0, 420.0);
                if ev.kind == kui_ui::UiEventKind.MouseUp || ev.cancelled {
                    s.drag_kind = DragKind.None;
                }
            }
        } else if ev.kind == kui_ui::UiEventKind.MouseWheel {
            let pt = if ev.x != 0.0 || ev.y != 0.0 { kui_ui::point(ev.x, ev.y) } else { ui.mouse_pos };
            if vp_b.contains(pt)
                && !(s.selected_agent.len > 0 && insp_b.contains(pt))
                && !(s.project_menu_open && proj_b.contains(pt))
                && !(s.run_menu_open && runm_b.contains(pt))
            {
                if ev.meta || ev.ctrl {
                    let next_z = kui_ui::clampf(s.zoom + ev.dy * 0.036, 0.45, 1.25);
                    s.zoom = round(next_z * 100.0) / 100.0;
                } else {
                    s.pan_x += ev.dx * 18.0;
                    s.pan_y += ev.dy * 18.0;
                }
            }
        }
    }
    if !ui.mouse_down_left {
        s.drag_kind = DragKind.None;
    }
}

fn update(s: AgentOrchestrationScreen&, ui: kui_ui::Ui&, base: u64) {
    s.emitted.clear();
    if s.boot_at < 0.0 {
        s.boot_at = kui_ui::now_secs();
    }
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;

    s.handle_pointer(ui, base);
    s.handle_keys(ui);

    // Top bar dropdown triggers
    if ui.was_clicked(key(base, "crumb-project")) {
        s.project_menu_open = !s.project_menu_open;
        s.run_menu_open = false;
    }
    if ui.was_clicked(key(base, "crumb-run")) {
        s.run_menu_open = !s.run_menu_open;
        s.project_menu_open = false;
    }

    // Project menu options
    let projects: const u8[:][3] = [
        "Market research",
        "Competitor pricing Q4",
        "Customer onboarding",
    ];
    for pi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "proj-opt"), pi)) {
            set48(s.project, projects[pi]);
            s.project_menu_open = false;
            s.emit(AgentOrchestrationEventKind.SwitchProject, projects[pi]);
        }
    }

    // Run menu options & actions
    let run_ids: const u8[:][3] = ["run_8f3a2c", "run_7d19b0", "run_6c04e1"];
    for ri in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "run-opt"), ri)) {
            set32(s.run_id, run_ids[ri]);
            s.run_menu_open = false;
            s.emit(AgentOrchestrationEventKind.SwitchRun, run_ids[ri]);
        }
    }
    if ui.was_clicked(key(base, "run-copy-id")) {
        let _ = kui::clipboard_write(ui, s.run_id);
        s.run_menu_open = false;
        var msg: u8[..64] = [];
        format(msg, "Copied ", s.run_id);
        s.push_toast(msg);
    }
    if ui.was_clicked(key(base, "run-download")) {
        s.run_menu_open = false;
        if zh {
            s.push_toast("已导出追踪文件");
        } else {
            var msg: u8[..64] = [];
            format(msg, "Exported ", s.run_id, ".json");
            s.push_toast(msg);
        }
    }

    // Run playback buttons
    if ui.was_clicked(key(base, "top-start")) || ui.was_clicked(key(base, "empty-start-btn")) {
        s.handle_run_action(AoRunAction.Start, zh);
    }
    if ui.was_clicked(key(base, "top-restart")) {
        s.handle_run_action(AoRunAction.Restart, zh);
    }
    if ui.was_clicked(key(base, "top-pause")) {
        s.handle_run_action(if s.paused { AoRunAction.Resume } else { AoRunAction.Pause }, zh);
    }
    if ui.was_clicked(key(base, "top-stop")) {
        s.handle_run_action(AoRunAction.Stop, zh);
    }

    // Floating zoom toolbar buttons
    if ui.was_clicked(key(base, "tb-next-running")) { s.jump_next_running(); }
    if ui.was_clicked(key(base, "tb-fit")) { s.fit_to_view(); }
    if ui.was_clicked(key(base, "tb-zoom-out")) { s.zoom = kui_ui::clampf(s.zoom - 0.10, 0.45, 1.25); }
    if ui.was_clicked(key(base, "tb-zoom-in")) { s.zoom = kui_ui::clampf(s.zoom + 0.10, 0.45, 1.25); }
    if ui.was_clicked(key(base, "tb-zoom-pct")) {
        s.zoom = if abs(s.zoom - 1.0) < 0.03 { 0.70 } else { 1.0 };
    }

    // Bottom Run Panel tabs & fold
    let run_tabs: AoRunTab[3] = [AoRunTab.Trace, AoRunTab.TokensAndCost, AoRunTab.Events];
    for ti in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "run-tab"), ti)) {
            if s.run_tab != run_tabs[ti] {
                ui.state_of(key(base, "run-panel-fold")).scroll_y = 0.0;
            }
            s.run_tab = run_tabs[ti];
            s.run_panel_folded = false;
        }
    }
    if ui.was_clicked(key(base, "run-fold")) {
        s.run_panel_folded = !s.run_panel_folded;
    }

    // Inspector close, scrim, tabs, approval, retry jump, context links, payload copy
    if ui.was_clicked(key(base, "insp-close")) || ui.was_clicked(key(base, "sheet-scrim")) {
        s.close_agent();
    }
    let insp_tabs: AoInspectorTab[3] = [AoInspectorTab.Tasks, AoInspectorTab.Context, AoInspectorTab.Payloads];
    for ti in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "insp-tab"), ti)) {
            if s.inspector_tab != insp_tabs[ti] {
                ui.state_of(key(base, "insp-scroll")).scroll_y = 0.0;
            }
            s.inspector_tab = insp_tabs[ti];
        }
    }

    let sel_idx = s.find_agent_idx(s.selected_agent);
    if sel_idx >= 0 {
        let sel_id = buf32(s.agents[sel_idx].id);
        if ui.was_clicked(key(base, "btn-approve")) {
            s.resolve_waiting_agent(sel_id, true);
        } else if ui.was_clicked(key(base, "btn-reject")) {
            s.resolve_waiting_agent(sel_id, false);
        }
        if ui.was_clicked(key(base, "jump-retry")) {
            for ci in 0..s.agents.len {
                if s.agents[ci].retry_of.len > 0 && s.agents[ci].retry_of == sel_id {
                    let rt_id = buf32(s.agents[ci].id);
                    s.open_agent(rt_id);
                    break;
                }
            }
        }
        if ui.was_clicked(key(base, "ctx-parent")) && s.agents[sel_idx].parent.len > 0 {
            let pid = buf32(s.agents[sel_idx].parent);
            s.open_agent(pid);
        }
        for ci in 0..s.agents.len {
            if s.agents[ci].parent.len > 0 && s.agents[ci].parent == sel_id {
                if ui.was_clicked(kui_ui::eid_child(key(base, "ctx-child"), s.agents[ci].id)) {
                    let cid = buf32(s.agents[ci].id);
                    s.open_agent(cid);
                    break;
                }
            }
        }
        if ui.was_clicked(key(base, "cp-prompt")) {
            let _ = kui::clipboard_write(ui, s.agents[sel_idx].prompt_input);
            s.copied_key.clear();
            format(s.copied_key, sel_id, ":prompt");
            s.copied_at = kui_ui::now_secs();
        } else if ui.was_clicked(key(base, "cp-tool")) {
            let _ = kui::clipboard_write(ui, s.agents[sel_idx].tool_payload);
            s.copied_key.clear();
            format(s.copied_key, sel_id, ":tool");
            s.copied_at = kui_ui::now_secs();
        } else if ui.was_clicked(key(base, "cp-out")) {
            let _ = kui::clipboard_write(ui, s.agents[sel_idx].output_preview);
            s.copied_key.clear();
            format(s.copied_key, sel_id, ":out");
            s.copied_at = kui_ui::now_secs();
        }
    }

    // Canvas cards, Trace chevrons & rows, Trace sub-spans, Cost rows
    for i in 0..s.agents.len {
        let aid = buf32(s.agents[i].id);
        if ui.was_clicked(kui_ui::eid_child(key(base, "tr-chev"), aid)) {
            s.toggle_trace_expanded(aid);
            return;
        }
        if ui.was_clicked(kui_ui::eid_child(key(base, "card"), aid))
            || ui.was_clicked(kui_ui::eid_child(key(base, "tr-row"), aid))
            || ui.was_clicked(kui_ui::eid_child(key(base, "cost-row"), aid))
        {
            s.open_agent(aid);
            return;
        }
        let llm_base = kui_ui::eid_child(key(base, "sp-llm"), aid);
        let tool_base = kui_ui::eid_child(key(base, "sp-tool"), aid);
        for ti in 0..s.agents[i].tasks.len {
            let tid = s.agents[i].tasks[ti].id;
            if ui.was_clicked(kui_ui::eid_child(llm_base, tid))
                || ui.was_clicked(kui_ui::eid_child(tool_base, tid))
            {
                s.open_agent(aid);
                s.inspector_tab = AoInspectorTab.Payloads;
                return;
            }
        }
    }

    // Events tab rows (rendered newest-first)
    let now_ms = s.current_elapsed_ms();
    let vis_idxs = s.visible_event_indices(now_ms);
    for ei in 0..vis_idxs.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "ev-row"), ei)) {
            let ev_idx = vis_idxs[vis_idxs.len - 1 - ei];
            let aid = buf32(s.events[ev_idx].agent_id);
            s.open_agent(aid);
            return;
        }
    }
}

// --- Visual Primitives ---

fn render_ring(
    ui: kui_ui::Ui&,
    frac: f32,
    size_px: f32,
    stroke: f32,
    fg: kgpui::Hsla,
    track: kgpui::Hsla,
    start_rad: f32 = -1.5707963,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let c = size_px * 0.5;
    let r = max(1.5, size_px * 0.5 - stroke * 0.65);
    pb.add_circle(c, c, r, 20);
    pb.stroke_into(dl, stroke, track, true);
    let f = kui_ui::clamp01(frac);
    if f > 0.005 {
        pb.reset();
        pb.add_arc(c, c, r, start_rad, start_rad + f * TAU, 20);
        pb.stroke_into(dl, stroke, fg, true);
    }
    kui_ui::canvas_el(ui, size_px, size_px, dl.vertices)
}

fn render_skel_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, radius: f32, skel_phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let alpha: f32 = if ui.reduced_motion || kui::disabled_motion() {
        0.55
    } else {
        0.42 + 0.28 * abs(sin(skel_phase * TAU))
    };
    kui_ui::div(ui).w(max(4.0, w_px)).h(max(4.0, h_px)).rounded(radius).bg(p.chip_hover.opacity(alpha))
}

fn render_maker_mark(
    ui: kui_ui::Ui&,
    maker: const u8[:],
    seed: const u8[:],
    side: f32,
    working: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let radius = kui_ui::clampf(round(side * 0.28), 5.0, 8.0);
    let icon_side = kui_ui::clampf(round(side * 0.56), 11.0, 16.0);
    let art = kui::pro_app_artwork(maker);
    if art.len > 0 {
        return kui_ui::div(ui)
            .size(side).flex_none().rounded(radius).bg(p.card).border_1().border_color(p.line)
            .flex_row().items_center().justify_center()
            .child(kui_ui::svg_el(ui, art, icon_side, 24.0, p.ink));
    }
    let bm, has_bm = kui::infer_app_brand(maker);
    if has_bm {
        return kui_ui::div(ui)
            .size(side).flex_none().rounded(radius).bg(p.card).border_1().border_color(p.line)
            .flex_row().items_center().justify_center()
            .child(kui::brand_mark_el(ui, bm, icon_side, p.ink));
    }
    kui::agent_avatar(ui, seed, side, p.blue, working)
}

fn render_status_chip(
    ui: kui_ui::Ui&,
    status: AoAgentStatus,
    flowing: bool,
    anim_ms: f32,
    scale: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bg = match status {
        Running => if p.dark { kgpui::hsla(212.0 / 360.0, 1.0, 0.50, 0.23) } else { kgpui::hsla(205.0 / 360.0, 1.0, 0.48, 0.10) },
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        Queued => p.chip,
        Stopped => p.chip,
    };
    let fg = match status {
        Running => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        Queued => p.muted,
        Stopped => p.muted,
    };
    let word = match status {
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Queued => kui::tr(ui, "Queued", "排队中"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
    };

    let h = kui_ui::clampf(20.0 * scale, 15.0, 20.0);
    let fs = kui_ui::clampf(11.0 * scale, 9.0, 11.0);
    let ic_side = kui_ui::clampf(11.0 * scale, 8.5, 11.0);
    let reduced = ui.reduced_motion || kui::disabled_motion();

    let glyph = match status {
        Running => {
            let spin_pct: f32 = if flowing && !reduced {
                0.28 + 0.45 * abs(sin(anim_ms / 900.0))
            } else {
                0.35
            };
            let spin_ang: f32 = if flowing && !reduced {
                -(PI as f32) * 0.5 + (anim_ms / 1100.0) * TAU
            } else {
                -(PI as f32) * 0.5
            };
            render_ring(ui, spin_pct, ic_side, 1.6, fg, fg.opacity(0.22), spin_ang)
        },
        Waiting => kui::pro_icon(ui, kui::ProIcon.Clock, ic_side, fg),
        Done => kui::pro_icon(ui, kui::ProIcon.Check, ic_side, fg),
        Failed => kui::pro_icon(ui, kui::ProIcon.AlertTriangle, ic_side, fg),
        Queued => kui::pro_svg(ui, DASHED_RING_SVG, ic_side, 24.0, fg),
        Stopped => kui::pro_svg(ui, STOP_SQUARE_SVG, ic_side, 24.0, fg),
    };

    kui_ui::div(ui)
        .h(h)
        .px_pad(kui_ui::clampf(5.5 * scale, 4.0, 6.0))
        .flex_none()
        .rounded(kui_ui::clampf(5.0 * scale, 4.0, 5.0))
        .bg(bg)
        .flex_row()
        .items_center()
        .gap(kui_ui::clampf(4.0 * scale, 2.5, 4.0))
        .child(glyph)
        .child(kui_ui::text_el(ui, word).text_size(fs).font_medium().text_color(fg).whitespace_nowrap())
}

// --- Backdrop Canvas (Dot Grid + Rounded Orthogonal Links + 6-Slice Flow Pulse + Junction Dots) ---

fn sample_polyline(pts: const kgpui::Point[:], seg_lens: const f32[:], total_len: f32, dist: f32) -> kgpui::Point {
    var rem = kui_ui::clampf(dist, 0.0, total_len);
    for si in 0..seg_lens.len {
        let sl = seg_lens[si];
        if rem <= sl || si + 1 == seg_lens.len {
            let t: f32 = if sl > 0.001 { kui_ui::clamp01(rem / sl) } else { 0.0 };
            return kui_ui::point(
                pts[si].x + (pts[si + 1].x - pts[si].x) * t,
                pts[si].y + (pts[si + 1].y - pts[si].y) * t,
            );
        }
        rem -= sl;
    }
    pts[0]
}

fn render_backdrop_canvas(
    s: const AgentOrchestrationScreen&,
    ui: kui_ui::Ui&,
    ordered: const PositionedAgent[:],
    cw: f32,
    ch: f32,
    anim_ms: f32,
    flowing: bool,
    reduced: bool,
    panel_open: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    if cw <= 4.0 || ch <= 4.0 {
        return kui_ui::canvas_el(ui, max(1.0, cw), max(1.0, ch), dl.vertices).absolute().inset_0();
    }

    let zoom = s.zoom;
    let pan_x = s.pan_x;
    let pan_y = s.pan_y;

    let dot_color = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };
    let link_rest_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.17) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) };
    let link_flow_base_c = if p.dark { p.blue.opacity(0.42) } else { kui_ui::rgb(0x83c7fe) };
    let link_muted_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };
    let flow_c = if p.dark { kui_ui::rgb(0x90cdfe) } else { kui_ui::rgb(0x0070d6) };

    // 1. Paint panned/zoomed dot-grid background directly as triangles
    let step = kui_ui::clampf(20.0 * zoom, 12.0, 32.0);
    let off_x = pan_x - floor(pan_x / step) * step;
    let off_y = pan_y - floor(pan_y / step) * step;
    let dot_rgba = kui_ui::to_rgba(dot_color);
    let dot_start = dl.begin_tris();
    var gx = off_x;
    while gx < cw {
        var gy = off_y;
        while gy < ch {
            let x1 = gx + 1.5;
            let y1 = gy + 1.5;
            dl.emit_tri(gx, gy, x1, gy, x1, y1, dot_rgba);
            dl.emit_tri(gx, gy, x1, y1, gx, y1, dot_rgba);
            gy += step;
        }
        gx += step;
    }
    dl.end_tris(dot_start);

    if s.empty {
        return kui_ui::canvas_el(ui, cw, ch, dl.vertices).absolute().inset_0();
    }

    // Build connector polylines + junction dots in world space
    var links: ConnectorLink[..32] = [];
    var dots: JunctionDot[..24] = [];

    for pi in 0..ordered.len {
        let parent_pos = ordered[pi];
        let parent_ag .= s.agents[parent_pos.index];
        var child_ords: i64[..24] = [];
        for ci in 0..ordered.len {
            let cag .= s.agents[ordered[ci].index];
            if cag.parent.len > 0 && cag.parent == parent_ag.id {
                child_ords.push(ci);
            }
        }
        if child_ords.len == 0 { continue; }

        let parent_faded = panel_open && !s.is_in_selected_lineage(parent_pos.index);
        if parent_pos.depth == 0 {
            let sx = parent_pos.x + CARD_W * 0.5;
            let sy = parent_pos.y + CARD_H;
            let mid_y: f32 = 131.0;
            if dots.len < 24 {
                dots.push(JunctionDot { x: sx, y: sy, faded: parent_faded });
            }
            for ci in child_ords {
                let ch_pos = ordered[ci];
                let ch_ag .= s.agents[ch_pos.index];
                let tx = ch_pos.x + CARD_W * 0.5;
                let ty = ch_pos.y;
                var lnk = ConnectorLink {
                    muted: ch_ag.status == AoAgentStatus.Queued || ch_ag.status == AoAgentStatus.Stopped,
                    flowing: ch_ag.status == AoAgentStatus.Running && flowing && !reduced,
                    faded: panel_open && !s.is_in_selected_lineage(ch_pos.index),
                    ..
                };
                lnk.pts.push(kui_ui::point(sx, sy));
                lnk.pts.push(kui_ui::point(sx, mid_y));
                lnk.pts.push(kui_ui::point(tx, mid_y));
                lnk.pts.push(kui_ui::point(tx, ty));
                if links.len < 32 { links.push(lnk); }
            }
        } else {
            let sx = parent_pos.x + 18.0;
            let sy = parent_pos.y + CARD_H;
            if dots.len < 24 {
                dots.push(JunctionDot { x: sx, y: sy, faded: parent_faded });
            }
            for ci in child_ords {
                let ch_pos = ordered[ci];
                let ch_ag .= s.agents[ch_pos.index];
                let tx = ch_pos.x;
                let ty = ch_pos.y + 24.0;
                var lnk = ConnectorLink {
                    muted: ch_ag.status == AoAgentStatus.Queued || ch_ag.status == AoAgentStatus.Stopped,
                    flowing: ch_ag.status == AoAgentStatus.Running && flowing && !reduced,
                    faded: panel_open && !s.is_in_selected_lineage(ch_pos.index),
                    ..
                };
                lnk.pts.push(kui_ui::point(sx, sy));
                lnk.pts.push(kui_ui::point(sx, ty));
                lnk.pts.push(kui_ui::point(tx, ty));
                if links.len < 32 { links.push(lnk); }
            }
        }
    }

    // 2. Paint rounded orthogonal connector links + 6-slice traveling pulse
    let corner_r = 9.0 * zoom;
    let flow_phase = (anim_ms / 1350.0) - floor(anim_ms / 1350.0);
    var pb = kui_ui::PathBuilder { .. };

    for lnk in links {
        let stroke_c = if s.loading || lnk.muted {
            link_muted_c
        } else if lnk.flowing {
            link_flow_base_c
        } else {
            link_rest_c
        };
        let final_c = if lnk.faded && !s.loading {
            stroke_c.opacity(stroke_c.a * 0.35)
        } else {
            stroke_c
        };

        var spts: kgpui::Point[..4] = [];
        for wp in lnk.pts {
            spts.push(kui_ui::point(pan_x + wp.x * zoom, pan_y + wp.y * zoom));
        }
        if spts.len < 2 { continue; }

        pb.reset();
        pb.move_to(spts[0]);
        for wi in 0..(spts.len - 2) {
            let p0 = spts[wi];
            let p1 = spts[wi + 1];
            let p2 = spts[wi + 2];
            let d1 = max(0.001, sqrt((p1.x - p0.x) * (p1.x - p0.x) + (p1.y - p0.y) * (p1.y - p0.y)));
            let d2 = max(0.001, sqrt((p2.x - p1.x) * (p2.x - p1.x) + (p2.y - p1.y) * (p2.y - p1.y)));
            let r = min(corner_r, min(d1 * 0.45, d2 * 0.45));
            if r > 0.8 {
                let in_x = p1.x - (p1.x - p0.x) / d1 * r;
                let in_y = p1.y - (p1.y - p0.y) / d1 * r;
                let out_x = p1.x + (p2.x - p1.x) / d2 * r;
                let out_y = p1.y + (p2.y - p1.y) / d2 * r;
                pb.line_to(kui_ui::point(in_x, in_y));
                pb.quad_to(p1, kui_ui::point(out_x, out_y));
            } else {
                pb.line_to(p1);
            }
        }
        pb.line_to(spts[spts.len - 1]);
        pb.stroke_into(dl, 1.5, final_c, true);

        // 6-slice traveling flow pulse toward running agents (1350ms cycle)
        if lnk.flowing && !s.loading {
            var seg_lens: f32[..4] = [];
            var total_len: f32 = 0.0;
            for si in 0..(spts.len - 1) {
                let dx = spts[si + 1].x - spts[si].x;
                let dy = spts[si + 1].y - spts[si].y;
                let sl = sqrt(dx * dx + dy * dy);
                seg_lens.push(sl);
                total_len += sl;
            }
            if total_len > 6.0 {
                let pulse_len = kui_ui::clampf(total_len * 0.34, 22.0, 72.0);
                let head_d = -pulse_len * 0.2 + (total_len + pulse_len * 1.2) * flow_phase;
                let tail_d = head_d - pulse_len;
                for k in 0..6 {
                    let d0 = tail_d + (k / 6.0) * pulse_len;
                    let d1 = tail_d + ((k + 1) / 6.0) * pulse_len;
                    if d1 <= 0.0 || d0 >= total_len { continue; }
                    let tk: f32 = (k + 1) / 6.0;
                    let alpha = tk * tk * 0.92;
                    pb.reset();
                    pb.move_to(sample_polyline(spts, seg_lens, total_len, d0));
                    pb.line_to(sample_polyline(spts, seg_lens, total_len, d1));
                    pb.stroke_into(dl, 2.2, flow_c.opacity(alpha), true);
                }
            }
        }
    }

    // 3. Paint junction circles
    let dot_r = kui_ui::clampf(3.5 * zoom, 2.5, 4.0);
    let inner_r = max(1.0, dot_r - 1.5);
    for d in dots {
        let sx = pan_x + d.x * zoom;
        let sy = pan_y + d.y * zoom;
        let sc = if s.loading {
            link_muted_c
        } else if d.faded {
            link_rest_c.opacity(link_rest_c.a * 0.35)
        } else {
            link_rest_c
        };
        pb.reset();
        pb.add_circle(sx, sy, dot_r, 14);
        pb.fill_into(dl, sc);
        pb.reset();
        pb.add_circle(sx, sy, inner_r, 14);
        pb.fill_into(dl, p.card);
    }

    kui_ui::canvas_el(ui, cw, ch, dl.vertices).absolute().inset_0()
}

// --- Canvas Area + Floating Chrome (Top Path Bar, Zoom Toolbar, Popovers, Inspector, Toast) ---

fn render_canvas_area(
    s: AgentOrchestrationScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    ordered: const PositionedAgent[:],
    world_w: f32,
    vw: f32,
    canvas_h: f32,
    now_ms: i64,
    anim_ms: f32,
    skel_phase: f32,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let reduced = ui.reduced_motion || kui::disabled_motion();
    let flowing = s.is_flowing();
    let panel_open = s.selected_agent.len > 0 && !s.loading && !s.empty;

    // Auto-center initial pan once viewport width is measured
    if !s.pan_initialized && vw > 100.0 && ordered.len > 0 {
        s.pan_x = max(18.0, (vw - world_w * s.zoom) * 0.5);
        s.pan_y = 42.0;
        s.pan_initialized = true;
    }

    let backdrop = s.render_backdrop_canvas(ui, ordered, vw, canvas_h, anim_ms, flowing, reduced, panel_open, p);
    let vp_cursor = if s.drag_kind == DragKind.CanvasPan {
        kgpui::CursorStyle.ClosedHand
    } else {
        kgpui::CursorStyle.OpenHand
    };

    var viewport = kui_ui::div(ui)
        .id_u64(key(base, "canvas-vp"))
        .relative()
        .size_full()
        .bg(p.panel)
        .overflow_hidden()
        .cursor(vp_cursor)
        .child(backdrop);

    // Empty state or positioned agent cards / skeletons
    if s.empty && !s.loading {
        let start_btn, _ = kui::pro_btn_icon(
            ui, "ao-empty-start-dummy", kui::ProIcon.Play,
            kui::tr(ui, "Start run", "启动运行"), kui::ProBtnStyle.Primary, 28.0,
        );
        viewport = viewport.child(
            kui_ui::div(ui)
                .absolute().inset_0().flex_col().items_center().justify_center().p(24.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col().items_center().gap(12.0)
                        .child(
                            kui_ui::div(ui)
                                .size(40.0).rounded(10.0).bg(p.chip).border_1().border_color(p.line)
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.GitBranch, 18.0, p.muted))
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Start the run", "启动多智能体编排"))
                                .text_size(14.0).font_medium().text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(
                                ui,
                                "Watch the orchestrator delegate research, analysis, writing, and fact-checking live.",
                                "实时观察主控智能体分发调研、建模分析、报告撰写与事实核查任务。",
                            ))
                            .max_w(300.0).text_size(12.5).line_height(18.0).text_color(p.muted).text_center()
                        )
                        .child(start_btn.id_u64(key(base, "empty-start-btn")))
                )
        );
    } else {
        let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.04) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.028) };
        let zoom = s.zoom;
        let pan_x = s.pan_x;
        let pan_y = s.pan_y;

        for ord_i in 0..ordered.len {
            let pos = ordered[ord_i];
            let ag .= s.agents[pos.index];
            let sx = pan_x + pos.x * zoom;
            let sy = pan_y + pos.y * zoom;
            let cw = CARD_W * zoom;
            let ch = CARD_H * zoom;
            let role_h = kui_ui::clampf(16.0 * zoom, 13.0, 16.0);
            let role_gap = kui_ui::clampf(5.0 * zoom, 3.0, 6.0);

            if s.loading {
                let pad_c = kui_ui::clampf(10.0 * zoom, 7.0, 12.0);
                viewport = viewport.child(
                    kui_ui::div(ui)
                        .absolute().left(sx).top(sy - role_h - role_gap).w(cw)
                        .flex_col().gap(role_gap)
                        .child(render_skel_bar(ui, max(36.0, 54.0 * zoom), role_h * 0.78, 4.0, skel_phase, p))
                        .child(
                            kui_ui::div(ui)
                                .w(cw).h(ch).p(pad_c).rounded(kui_ui::clampf(10.0 * zoom, 7.0, 10.0))
                                .bg(p.card).border_1().border_color(p.line).overflow_hidden()
                                .flex_col().justify_between()
                                .child(
                                    kui_ui::div(ui).flex_row().items_center().gap(6.0 * zoom)
                                        .child(render_skel_bar(ui, max(15.0, 22.0 * zoom), max(15.0, 22.0 * zoom), 5.0, skel_phase, p))
                                        .child(render_skel_bar(ui, max(52.0, 86.0 * zoom), max(8.0, 11.0 * zoom), 4.0, skel_phase, p))
                                )
                                .child(render_skel_bar(ui, max(96.0, 160.0 * zoom), max(7.0, 9.0 * zoom), 3.0, skel_phase, p))
                                .child(render_skel_bar(ui, max(40.0, cw - pad_c * 2.0), max(19.0, 28.0 * zoom), 6.0, skel_phase, p))
                        )
                );
                continue;
            }

            let is_selected = s.selected_agent.len > 0 && s.selected_agent == ag.id;
            let in_lineage = s.is_in_selected_lineage(pos.index);
            let is_muted_status = ag.status == AoAgentStatus.Queued || ag.status == AoAgentStatus.Stopped;
            let card_alpha: f32 = if panel_open && !in_lineage {
                if is_muted_status { 0.28 } else { 0.38 }
            } else if is_muted_status {
                0.62
            } else {
                1.0
            };

            let b_cost = branch_cost(s.agents, ag.id);
            let has_dur = ag.start_ms >= 0;
            let dur_str = if has_dur {
                let end = max(ag.start_ms, if ag.end_ms >= 0 { ag.end_ms } else { now_ms });
                format_duration_ms(end - ag.start_ms)
            } else {
                var empty_d: u8[..24] = [];
                empty_d
            };

            // Tool tiles stack (max 3)
            var tool_row = kui_ui::div(ui).flex_none().flex_row().items_center();
            let t_lim = min(3, ag.tools.len);
            let t_side = kui_ui::clampf(19.0 * zoom, 14.0, 20.0);
            for ti in 0..t_lim {
                var tile = kui_ui::div(ui)
                    .size(t_side).flex_none().rounded(kui_ui::clampf(5.0 * zoom, 3.5, 5.0))
                    .bg(p.card).border_1().border_color(p.line)
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, tool_icon(ag.tools[ti]), kui_ui::clampf(10.5 * zoom, 8.0, 11.0), p.text));
                if ti > 0 { tile = tile.ml(-4.0 * zoom); }
                tool_row = tool_row.child(tile);
            }

            var cost_time_el = kui_ui::div(ui).flex_none();
            if b_cost > 0.001 {
                let cost_txt = format_usd(b_cost);
                let ct_fs = kui_ui::clampf(11.5 * zoom, 9.0, 12.0);
                cost_time_el = kui_ui::div(ui).flex_none().flex_row().items_center().gap(3.0 * zoom)
                    .child(kui_ui::text_el(ui, cost_txt).text_size(ct_fs).font_medium().text_color(p.ink).whitespace_nowrap());
                if has_dur {
                    var dur_lbl: u8[..32] = [];
                    format(dur_lbl, "· ", dur_str);
                    cost_time_el = cost_time_el.child(
                        kui_ui::text_el(ui, dur_lbl).text_size(ct_fs).text_color(p.muted).whitespace_nowrap()
                    );
                }
            }

            let border_c = if is_selected {
                p.blue
            } else if ord_i == s.focused_agent_idx {
                p.line_strong
            } else {
                p.line
            };
            var aria: u8[..96] = [];
            format(aria, ag.name, ", ", ag.role);

            let card_inner = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(key(base, "card"), ag.id))
                .role(kgpui::Role.Button)
                .aria_label(aria)
                .tab_index(if ord_i == 0 { 0 } else { -1 })
                .selected(is_selected)
                .w(cw).h(ch)
                .px_pad(kui_ui::clampf(11.0 * zoom, 8.0, 12.0))
                .pt(kui_ui::clampf(10.0 * zoom, 7.0, 11.0))
                .pb(kui_ui::clampf(5.0 * zoom, 3.5, 5.0))
                .rounded(kui_ui::clampf(10.0 * zoom, 7.5, 10.0))
                .bg(p.card)
                .border_1().border_color(border_c)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .overflow_hidden()
                .flex_col().justify_between()
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w_full().min_w_0().flex_row().items_center().gap(kui_ui::clampf(7.0 * zoom, 4.5, 8.0))
                        .child(render_maker_mark(ui, ag.maker, ag.id, kui_ui::clampf(23.0 * zoom, 16.0, 24.0), ag.status == AoAgentStatus.Running && flowing, p))
                        .child(
                            kui_ui::text_el(ui, ag.name)
                                .flex_1().min_w_0()
                                .text_size(kui_ui::clampf(13.0 * zoom, 9.5, 13.0))
                                .font_medium().text_color(p.strong).truncate()
                        )
                        .child(render_status_chip(ui, ag.status, flowing, anim_ms, zoom, p))
                )
                .child(
                    kui_ui::text_el(ui, ag.task)
                        .w_full().min_w_0()
                        .text_size(kui_ui::clampf(12.0 * zoom, 9.0, 12.5))
                        .text_color(p.text).truncate()
                )
                .child(
                    kui_ui::div(ui)
                        .w_full().h(kui_ui::clampf(33.0 * zoom, 22.0, 35.0))
                        .px_pad(kui_ui::clampf(7.0 * zoom, 5.0, 8.0))
                        .rounded(kui_ui::clampf(7.0 * zoom, 5.0, 7.0))
                        .bg(well_bg)
                        .flex_row().items_center().gap(kui_ui::clampf(6.0 * zoom, 4.0, 8.0))
                        .child(tool_row)
                        .child(
                            kui_ui::text_el(ui, ag.model)
                                .flex_1().min_w_0()
                                .text_size(kui_ui::clampf(11.5 * zoom, 8.5, 12.0))
                                .text_color(p.muted).truncate()
                        )
                        .child(cost_time_el)
                );

            let role_upper = to_ascii_upper(ag.role);
            let role_pill = kui_ui::div(ui)
                .h(role_h).px_pad(kui_ui::clampf(5.5 * zoom, 4.0, 6.0))
                .rounded(4.5).bg(p.chip)
                .flex_row().items_center()
                .child(
                    kui_ui::text_el(ui, role_upper)
                        .text_size(kui_ui::clampf(9.5 * zoom, 8.0, 10.0))
                        .font_medium().text_color(p.muted).whitespace_nowrap()
                );

            viewport = viewport.child(
                kui_ui::div(ui)
                    .absolute().left(sx).top(sy - role_h - role_gap)
                    .opacity(card_alpha)
                    .flex_col().items_start().gap(role_gap)
                    .child(role_pill)
                    .child(card_inner)
            );
        }
    }

    // Floating Top Path Bar & Run Controls
    let mobile_shell = !s.unframed && ui.viewport_w < 680.0;
    let top_right_inset: f32 = if panel_open && !narrow { 406.0 } else { 10.0 };
    let env_badge = if s.empty {
        kui::tr(ui, "READY", "就绪")
    } else if s.stopped {
        kui::tr(ui, "STOPPED", "已停止")
    } else if s.paused {
        kui::tr(ui, "PAUSED", "已暂停")
    } else {
        kui::tr(ui, "LIVE", "实时")
    };

    var run_crumb = kui_ui::div(ui)
        .id_u64(key(base, "crumb-run"))
        .role(kgpui::Role.Button).aria_label(s.run_id).tab_index(0)
        .h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::text_el(ui, s.run_id).font_mono().text_size(12.0).text_color(p.ink).whitespace_nowrap());
    if !narrow {
        run_crumb = run_crumb.child(
            kui_ui::div(ui).h(16.0).px_pad(5.0).rounded(4.0).bg(p.chip)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, env_badge).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap())
        );
    }
    run_crumb = run_crumb.child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.faint));

    let path_bar = kui_ui::div(ui)
        .id_u64(key(base, "path-bar-box"))
        .h(28.0).rounded(7.0).bg(p.card).border_1().border_color(p.line)
        .flex_none().flex_row().items_center()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "crumb-project"))
                .role(kgpui::Role.Button).aria_label(s.project).tab_index(0)
                .h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, s.project).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.faint))
        )
        .child(kui_ui::text_el(ui, "/").px_pad(2.0).text_size(13.0).text_color(p.faint).whitespace_nowrap())
        .child(run_crumb);

    var controls = kui_ui::div(ui).id_u64(key(base, "controls-box")).flex_none().flex_row().items_center().gap(6.0);
    if s.empty {
        let btn, _ = kui::pro_btn_icon(
            ui, "ao-top-start-dummy", kui::ProIcon.Play,
            kui::tr(ui, "Start run", "启动运行"), kui::ProBtnStyle.Primary, 28.0,
        );
        controls = controls.child(btn.id_u64(key(base, "top-start")));
    } else if s.stopped {
        let btn, _ = kui::pro_btn_icon(
            ui, "ao-top-restart-dummy", kui::ProIcon.Refresh,
            kui::tr(ui, "Run again", "重新运行"), kui::ProBtnStyle.Secondary, 28.0,
        );
        controls = controls.child(btn.id_u64(key(base, "top-restart")));
    } else {
        let pause_lbl = if s.paused { kui::tr(ui, "Resume", "继续") } else { kui::tr(ui, "Pause run", "暂停运行") };
        let pause_ic = if s.paused { kui::ProIcon.Play } else { kui::ProIcon.Pause };
        let stop_lbl = kui::tr(ui, "Stop", "停止");

        var pause_btn = kui_ui::div(ui)
            .id_u64(key(base, "top-pause"))
            .role(kgpui::Role.Button).aria_label(pause_lbl).tab_index(0)
            .h(28.0).px_pad(if narrow { 7.0 } else { 9.0 }).rounded(7.0)
            .bg(p.card).border_1().border_color(p.line).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(5.0)
            .child(kui::pro_icon(ui, pause_ic, 13.0, p.muted));
        if !narrow {
            pause_btn = pause_btn.child(kui_ui::text_el(ui, pause_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());
        }

        var stop_btn = kui_ui::div(ui)
            .id_u64(key(base, "top-stop"))
            .role(kgpui::Role.Button).aria_label(stop_lbl).tab_index(0)
            .h(28.0).px_pad(if narrow { 7.0 } else { 9.0 }).rounded(7.0)
            .bg(p.card).border_1().border_color(p.line).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(5.0)
            .child(kui::pro_svg(ui, STOP_SQUARE_SVG, 13.0, 24.0, p.muted));
        if !narrow {
            stop_btn = stop_btn.child(kui_ui::text_el(ui, stop_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());
        }
        controls = controls.child(pause_btn).child(stop_btn);
    }

    var top_bar = kui_ui::div(ui)
        .id_u64(key(base, "top-bar"))
        .absolute().top(10.0).left(10.0).right(top_right_inset)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(path_bar)
        .child(controls);
    if mobile_shell {
        top_bar = top_bar.pl(44.0);
    }

    // Bottom Floating Zoom Toolbar
    let zoom_pct = round(s.zoom * 100.0) as i64;
    var z_str: u8[..16] = [];
    format(z_str, zoom_pct, " %");
    let tb_center_x: f32 = if panel_open && !narrow {
        max(12.0, (vw - 398.0) * 0.5 - 88.0)
    } else {
        max(12.0, vw * 0.5 - (if narrow { 62.0 } else { 88.0 }))
    };

    var toolbar = kui_ui::div(ui)
        .id_u64(key(base, "toolbar-box"))
        .absolute().bottom(14.0).left(tb_center_x)
        .p(4.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong).shadow_sm()
        .flex_row().items_center().gap(2.0)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "tb-next-running"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Go to the next running agent", "跳转到下一个运行中的智能体"))
                .tab_index(0)
                .size(28.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_svg(ui, LOCATE_PIN_SVG, 15.0, 24.0, p.muted))
        )
        .child(kui_ui::div(ui).ml(4.0).mr(4.0).w(1.0).h(16.0).bg(p.line_strong))
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "tb-fit"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Fit to view", "适应视图"))
                .tab_index(0)
                .size(28.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_svg(ui, FIT_VIEW_SVG, 15.0, 24.0, p.muted))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "tb-zoom-out"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Zoom out", "缩小"))
                .tab_index(0)
                .size(28.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Minus, 14.5, p.muted))
        );
    if !narrow {
        toolbar = toolbar.child(
            kui_ui::div(ui)
                .id_u64(key(base, "tb-zoom-pct"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Reset zoom to 100%", "重置缩放为 100%"))
                .tab_index(0)
                .w(44.0).h(28.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, z_str).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );
    }
    toolbar = toolbar.child(
        kui_ui::div(ui)
            .id_u64(key(base, "tb-zoom-in"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Zoom in", "放大"))
            .tab_index(0)
            .size(28.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.5, p.muted))
    );

    var area = kui_ui::div(ui)
        .relative().flex_1().min_h_0().w_full().overflow_hidden()
        .child(viewport)
        .child(top_bar);
    if !s.empty {
        area = area.child(toolbar);
    }

    // Project dropdown popover (pro_phase presence)
    {
        let pm_amt = kui::pro_phase(ui, key(base, "proj-menu-pres"), s.project_menu_open, 0.16, 0.12);
        if s.project_menu_open || pm_amt > 0.001 {
            let projects: const u8[:][3] = [
                "Market research",
                "Competitor pricing Q4",
                "Customer onboarding",
            ];
            var proj_card = kui_ui::div(ui)
                .id_u64(key(base, "proj-menu-card"))
                .w(220.0).p(4.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
                .flex_col().gap(1.0);
            for pi in 0..3 {
                let active = s.project == projects[pi];
                var opt = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "proj-opt"), pi))
                    .role(kgpui::Role.MenuItem).aria_label(projects[pi]).tab_index(0)
                    .h(30.0).px_pad(10.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center().justify_between()
                    .child(
                        kui_ui::text_el(ui, projects[pi])
                            .text_size(13.0)
                            .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                            .text_color(if active { p.ink } else { p.text })
                    );
                if active { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
                proj_card = proj_card.child(opt);
            }
            area = area.child(
                kui_ui::div(ui)
                    .absolute().overlay().z_index(26)
                    .top(42.0 - 6.0 * (1.0 - pm_amt))
                    .left(if mobile_shell { 54.0 } else { 10.0 })
                    .opacity(pm_amt)
                    .child(proj_card)
            );
        }
    }

    // Run dropdown popover (pro_phase presence)
    {
        let rm_amt = kui::pro_phase(ui, key(base, "run-menu-pres"), s.run_menu_open, 0.16, 0.12);
        if s.run_menu_open || rm_amt > 0.001 {
            let run_ids: const u8[:][3] = ["run_8f3a2c", "run_7d19b0", "run_6c04e1"];
            let run_subs: const u8[:][3] = ["Live · $2.17", "14m ago · $1.84", "2h ago · $2.40"];
            var run_card = kui_ui::div(ui)
                .id_u64(key(base, "run-menu-card"))
                .w(244.0).p(4.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
                .flex_col().gap(1.0);
            for ri in 0..3 {
                let active = s.run_id == run_ids[ri];
                var right_meta = kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui_ui::text_el(ui, run_subs[ri]).text_size(11.5).text_color(p.muted).whitespace_nowrap());
                if active { right_meta = right_meta.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
                run_card = run_card.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(key(base, "run-opt"), ri))
                        .role(kgpui::Role.MenuItem).aria_label(run_ids[ri]).tab_index(0)
                        .h(32.0).px_pad(10.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, run_ids[ri]).font_mono().text_size(12.0).text_color(p.ink).whitespace_nowrap())
                        .child(right_meta)
                );
            }
            run_card = run_card
                .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "run-copy-id"))
                        .role(kgpui::Role.MenuItem)
                        .aria_label(kui::tr(ui, "Copy run ID", "复制运行 ID"))
                        .tab_index(0)
                        .h(30.0).px_pad(10.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().gap(8.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Copy, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Copy run ID", "复制运行 ID")).text_size(13.0).text_color(p.text))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "run-download"))
                        .role(kgpui::Role.MenuItem)
                        .aria_label(kui::tr(ui, "Download trace", "下载追踪日志"))
                        .tab_index(0)
                        .h(30.0).px_pad(10.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().gap(8.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Download, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Download trace", "下载追踪日志")).text_size(13.0).text_color(p.text))
                );
            let run_left = min(max(10.0, vw - 254.0), if mobile_shell { 130.0 } else { 124.0 });
            area = area.child(
                kui_ui::div(ui)
                    .absolute().overlay().z_index(26)
                    .top(42.0 - 6.0 * (1.0 - rm_amt))
                    .left(run_left)
                    .opacity(rm_amt)
                    .child(run_card)
            );
        }
    }

    // Floating Right Agent Inspector (desktop 388px) or Bottom Sheet (mobile < 640px, 360px tall)
    {
        let insp_amt = kui::pro_phase(ui, key(base, "ao-insp-pres"), panel_open, 0.22, 0.16);
        let active_id: const u8[:] = if s.selected_agent.len > 0 { s.selected_agent } else { s.last_selected_agent };
        let ag_idx = s.find_agent_idx(active_id);
        if (panel_open || insp_amt > 0.001) && ag_idx >= 0 {
            let panel_card = s.render_agent_inspector(ui, base, ag_idx, now_ms, anim_ms, p);
            if narrow {
                var scrim = kui_ui::div(ui)
                    .absolute().inset_0()
                    .bg(kgpui::hsla(0.0, 0.0, 0.0, (if p.dark { 0.45 } else { 0.16 }) * insp_amt));
                if panel_open {
                    scrim = scrim.id_u64(key(base, "sheet-scrim"));
                }
                area = area.child(
                    kui_ui::div(ui)
                        .absolute().overlay().z_index(22).inset_0()
                        .child(scrim)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(key(base, "ao-inspector"))
                                .absolute().left(8.0).right(8.0)
                                .bottom(8.0 - 14.0 * (1.0 - insp_amt))
                                .h(360.0)
                                .opacity(insp_amt)
                                .child(panel_card)
                        )
                );
            } else {
                area = area.child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "ao-inspector"))
                        .absolute().overlay().z_index(22)
                        .top(10.0)
                        .right(10.0 - 14.0 * (1.0 - insp_amt))
                        .bottom(10.0)
                        .w(388.0)
                        .opacity(insp_amt)
                        .child(panel_card)
                );
            }
        }
    }

    // Timed dark-pill toast banner (2.6s)
    if s.toast_msg.len > 0 {
        area = area.child(
            kui::pro_timed_toast(ui, key(base, "ao-toast"), s.toast_timer, s.toast_msg).overlay().z_index(28)
        );
    }

    area
}

// --- Agent / Span Inspector Card ---

fn render_payload_box(
    ui: kui_ui::Ui&,
    btn_id: u64,
    heading: const u8[:],
    body: const u8[:],
    is_cp: bool,
    well_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let cp_color = if is_cp { p.green_ink } else { p.muted };
    let cp_lbl = if is_cp { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy", "复制") };
    kui_ui::div(ui)
        .w_full().flex_col().gap(6.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, heading).text_size(10.5).font_medium().text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .id_u64(btn_id)
                        .role(kgpui::Role.Button).aria_label(cp_lbl).tab_index(0)
                        .h(20.0).px_pad(6.0).rounded(5.0).hover_bg(p.chip).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, if is_cp { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 11.0, cp_color))
                        .child(kui_ui::text_el(ui, cp_lbl).text_size(11.5).text_color(cp_color).whitespace_nowrap())
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full().px_pad(12.0).py_pad(10.0).rounded(8.0).bg(well_bg)
                .child(
                    kui_ui::text_el(ui, body)
                        .w_full().font_mono().text_size(11.5).line_height(17.5).text_color(p.text)
                )
        )
}

fn render_agent_inspector(
    s: const AgentOrchestrationScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    ag_idx: i64,
    now_ms: i64,
    anim_ms: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ag .= s.agents[ag_idx];
    let flowing = s.is_flowing();
    let b_cost = branch_cost(s.agents, ag.id);

    let dur_str: u8[..24] = if ag.start_ms >= 0 {
        let end = max(ag.start_ms, if ag.end_ms >= 0 { ag.end_ms } else { now_ms });
        format_duration_ms(end - ag.start_ms)
    } else {
        var dash: u8[..24] = [];
        dash.append("–");
        dash
    };

    let parent_idx = if ag.parent.len > 0 { s.find_agent_idx(ag.parent) } else { -1 };
    var child_idxs: i64[..24] = [];
    var retry_idx: i64 = -1;
    for i in 0..s.agents.len {
        if s.agents[i].parent.len > 0 && s.agents[i].parent == ag.id {
            child_idxs.push(i);
        }
        if retry_idx < 0 && s.agents[i].retry_of.len > 0 && s.agents[i].retry_of == ag.id {
            retry_idx = i;
        }
    }

    let ctx_cnt = ag.context.len + child_idxs.len + (if parent_idx >= 0 { 1 } else { 0 });
    let tab_counts: i64[3] = [ag.tasks.len, ctx_cnt, ag.tools.len];
    let tab_labels: const u8[:][3] = [
        kui::tr(ui, "Tasks", "任务"),
        kui::tr(ui, "Context", "上下文"),
        kui::tr(ui, "Tools & I/O", "工具与载荷"),
    ];
    let act_ti: i64 = match s.inspector_tab { Tasks => 0, Context => 1, Payloads => 2 };
    let insp_tabs_id = key(base, "insp-tabs");

    var tabs_row = kui_ui::div(ui)
        .id_u64(insp_tabs_id)
        .role(kgpui::Role.TabList)
        .relative().w_full().px_pad(10.0).pb(8.0).border_b_1().border_color(p.line)
        .flex_none().flex_row().items_center().gap(2.0)
        .child(kui::pro_pill_indicator(
            ui, insp_tabs_id, kui_ui::eid_index(key(base, "insp-tab"), act_ti),
            6.0, p.chip, kgpui::transparent_black(), false,
        ));
    for ti in 0..3 {
        let active = ti == act_ti;
        var cnt_s: u8[..12] = [];
        format(cnt_s, tab_counts[ti]);
        var tab = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(key(base, "insp-tab"), ti))
            .role(kgpui::Role.Tab).aria_label(tab_labels[ti]).tab_index(0).selected(active)
            .relative().h(28.0).px_pad(9.0).rounded(6.0).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(6.0)
            .child(
                kui_ui::text_el(ui, tab_labels[ti])
                    .text_size(12.5)
                    .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                    .text_color(if active { p.ink } else { p.muted })
                    .whitespace_nowrap()
            )
            .child(kui_ui::text_el(ui, cnt_s).text_size(11.5).text_color(p.faint).whitespace_nowrap());
        if !active { tab = tab.hover_bg(p.hover); }
        tabs_row = tabs_row.child(tab);
    }

    let well_bg = kui_ui::rgb(if p.dark { 0x151518 } else { 0xf6f6f7 });
    var body_content = kui_ui::div(ui).w_full().flex_col().gap(14.0);

    match s.inspector_tab {
        Tasks => {
            body_content = body_content.child(
                kui_ui::text_el(ui, ag.task).w_full().text_size(13.0).line_height(20.0).text_color(p.ink)
            );

            // Waiting human-in-the-loop approval banner
            if ag.status == AoAgentStatus.Waiting && ag.ask.len > 0 {
                let rej_btn, _ = kui::pro_btn(ui, "ao-rej-dummy", kui::tr(ui, "Reject", "拒绝"), kui::ProBtnStyle.Secondary, 28.0);
                let app_btn, _ = kui::pro_btn_icon(ui, "ao-app-dummy", kui::ProIcon.Check, kui::tr(ui, "Approve", "批准继续"), kui::ProBtnStyle.Primary, 28.0);
                body_content = body_content.child(
                    kui_ui::div(ui)
                        .w_full().p(12.0).rounded(8.0).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.30))
                        .flex_col().gap(10.0)
                        .child(
                            kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Clock, 15.0, p.amber_ink))
                                .child(kui_ui::text_el(ui, ag.ask).flex_1().min_w_0().text_size(12.5).line_height(19.0).text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui).w_full().flex_row().justify_end().gap(6.0)
                                .child(rej_btn.id_u64(key(base, "btn-reject")))
                                .child(app_btn.id_u64(key(base, "btn-approve")))
                        )
                );
            }

            // Failed error banner + jump to retry branch
            if ag.status == AoAgentStatus.Failed && ag.error.len > 0 {
                var err_box = kui_ui::div(ui)
                    .w_full().p(11.0).rounded(8.0).bg(p.red_soft).border_1().border_color(p.red.opacity(0.30))
                    .flex_col().gap(8.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 15.0, p.red_ink))
                            .child(kui_ui::text_el(ui, ag.error).flex_1().min_w_0().text_size(12.5).line_height(18.0).text_color(p.red_ink))
                    );
                if retry_idx >= 0 {
                    var open_lbl: u8[..64] = [];
                    format(open_lbl, kui::tr(ui, "Open", "查看"), " ", s.agents[retry_idx].name);
                    err_box = err_box.child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "jump-retry"))
                            .role(kgpui::Role.Button).aria_label(open_lbl).tab_index(0)
                            .h(24.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                            .flex_row().items_center().gap(5.0)
                            .child(kui_ui::text_el(ui, open_lbl).text_size(12.0).font_medium().text_color(p.ink))
                            .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 12.0, p.muted))
                    );
                }
                body_content = body_content.child(err_box);
            }

            // 2x2 Stats box
            let tok_str = format_tokens_k(ag.total_tokens());
            let own_str: u8[..24] = if ag.cost > 0.001 { format_usd(ag.cost) } else { var d: u8[..24] = []; d.append("–"); d };
            let br_str: u8[..24] = if b_cost > 0.001 { format_usd(b_cost) } else { var d: u8[..24] = []; d.append("–"); d };
            body_content = body_content.child(
                kui_ui::div(ui)
                    .w_full().rounded(8.0).border_1().border_color(p.line_strong).flex_col()
                    .child(
                        kui_ui::div(ui).w_full().flex_row().border_b_1().border_color(p.line)
                            .child(
                                kui_ui::div(ui).flex_1().px_pad(12.0).py_pad(9.0).border_r_1().border_color(p.line).flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "DURATION", "耗时")).text_size(10.5).font_medium().text_color(p.muted))
                                    .child(kui_ui::text_el(ui, dur_str).text_size(15.0).font_medium().text_color(p.ink))
                            )
                            .child(
                                kui_ui::div(ui).flex_1().px_pad(12.0).py_pad(9.0).flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "TOKENS", "TOKEN")).text_size(10.5).font_medium().text_color(p.muted))
                                    .child(kui_ui::text_el(ui, tok_str).text_size(15.0).font_medium().text_color(p.ink))
                            )
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_row()
                            .child(
                                kui_ui::div(ui).flex_1().px_pad(12.0).py_pad(9.0).border_r_1().border_color(p.line).flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "OWN COST", "自身费用")).text_size(10.5).font_medium().text_color(p.muted))
                                    .child(kui_ui::text_el(ui, own_str).text_size(15.0).font_medium().text_color(p.ink))
                            )
                            .child(
                                kui_ui::div(ui).flex_1().px_pad(12.0).py_pad(9.0).flex_col().gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "BRANCH COST", "分支总计")).text_size(10.5).font_medium().text_color(p.muted))
                                    .child(kui_ui::text_el(ui, br_str).text_size(15.0).font_medium().text_color(p.ink))
                            )
                    )
            );

            // Tasks progress bar + checklist
            var done_cnt: i64 = 0;
            for t in ag.tasks {
                if t.status == AoAgentStatus.Done { done_cnt += 1; }
            }
            let task_prog: f32 = if ag.tasks.len == 0 { 0.0 } else { (done_cnt as f32) / ag.tasks.len };
            var tasks_hdr: u8[..48] = [];
            format(tasks_hdr, kui::tr(ui, "TASKS", "执行步骤"), " · ", done_cnt, " / ", ag.tasks.len);

            var todo_list = kui_ui::div(ui).w_full().flex_col();
            for ti in 0..ag.tasks.len {
                let t .= ag.tasks[ti];
                let check_el = match t.status {
                    Done => kui_ui::div(ui).size(16.0).rounded_full().bg(p.muted).flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, p.card)),
                    Running => {
                        let reduced_m = ui.reduced_motion || kui::disabled_motion();
                        let sp_pct: f32 = if flowing && !reduced_m { 0.28 + 0.45 * abs(sin(anim_ms / 900.0)) } else { 0.38 };
                        let sp_ang: f32 = if flowing && !reduced_m { -(PI as f32) * 0.5 + (anim_ms / 1100.0) * TAU } else { -(PI as f32) * 0.5 };
                        render_ring(ui, sp_pct, 16.0, 1.8, p.blue, p.line_strong, sp_ang)
                    },
                    Failed => kui_ui::div(ui).size(16.0).rounded_full().bg(p.red).flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, kui_ui::rgb(0xffffff))),
                    Waiting => kui_ui::div(ui).size(16.0).rounded_full().bg(p.amber_soft).flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Clock, 11.0, p.amber_ink)),
                    _ => kui_ui::div(ui).size(16.0).rounded_full().border_1().border_color(p.line_strong),
                };
                let t_dur: u8[..24] = if t.duration_ms > 0 { format_duration_ms(t.duration_ms) } else { var d: u8[..24] = []; d.append("–"); d };
                let t_tok = format_tokens_k(t.tokens);
                let meta_col = if t.status == AoAgentStatus.Failed { p.red_ink } else { p.muted };

                var trow = kui_ui::div(ui)
                    .w_full().py_pad(9.0).flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).pt(2.0).flex_none().child(check_el))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, t.title).text_size(13.0).text_color(p.ink).truncate())
                            .child(
                                kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0)
                                    .child(kui::pro_icon(ui, tool_icon(t.tool_id), 11.0, p.muted))
                                    .child(kui_ui::text_el(ui, t.tool_label).text_size(12.0).text_color(meta_col).whitespace_nowrap())
                                    .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(meta_col))
                                    .child(kui_ui::text_el(ui, t.result).flex_1().min_w_0().text_size(12.0).text_color(meta_col).truncate())
                            )
                    )
                    .child(
                        kui_ui::div(ui).flex_none().flex_col().items_end()
                            .child(kui_ui::text_el(ui, t_dur).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, t_tok).text_size(11.5).text_color(p.faint).whitespace_nowrap())
                    );
                if ti + 1 < ag.tasks.len { trow = trow.border_b_1().border_color(p.line); }
                todo_list = todo_list.child(trow);
            }

            var tasks_sec = kui_ui::div(ui).w_full().flex_col().gap(6.0)
                .child(kui_ui::text_el(ui, tasks_hdr).text_size(10.5).font_medium().text_color(p.muted));
            if ag.tasks.len > 0 {
                tasks_sec = tasks_sec.child(kui::pro_spring_bar_keyed(
                    ui, kui_ui::eid_child(key(base, "insp-task-prog"), ag.id),
                    task_prog, p.green, p.chip, 4.0, 2.0,
                ));
            }
            body_content = body_content.child(tasks_sec.child(todo_list));
        },
        Context => {
            if parent_idx >= 0 {
                let par .= s.agents[parent_idx];
                body_content = body_content.child(
                    kui_ui::div(ui).w_full().flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "STARTED BY", "上级智能体")).text_size(10.5).font_medium().text_color(p.muted))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(key(base, "ctx-parent"))
                                .role(kgpui::Role.Button).aria_label(par.name).tab_index(0)
                                .w_full().h(34.0).px_pad(8.0).rounded(7.0).bg(p.chip).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                .flex_row().items_center().gap(8.0)
                                .child(render_maker_mark(ui, par.maker, par.id, 20.0, false, p))
                                .child(kui_ui::text_el(ui, par.name).flex_1().min_w_0().text_size(13.0).text_color(p.ink).truncate())
                                .child(kui_ui::text_el(ui, par.model).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        )
                );
            }

            if child_idxs.len > 0 {
                var list = kui_ui::div(ui).w_full().flex_col().gap(3.0);
                for cidx in child_idxs {
                    let ch .= s.agents[cidx];
                    list = list.child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_child(key(base, "ctx-child"), ch.id))
                            .role(kgpui::Role.Button).aria_label(ch.name).tab_index(0)
                            .w_full().h(34.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                            .flex_row().items_center().gap(8.0)
                            .child(render_maker_mark(ui, ch.maker, ch.id, 20.0, ch.status == AoAgentStatus.Running && flowing, p))
                            .child(kui_ui::text_el(ui, ch.name).flex_1().min_w_0().text_size(13.0).text_color(p.ink).truncate())
                            .child(render_status_chip(ui, ch.status, flowing, anim_ms, 0.92, p))
                    );
                }
                body_content = body_content.child(
                    kui_ui::div(ui).w_full().flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "SUB-AGENTS SPAWNED", "派生的子智能体")).text_size(10.5).font_medium().text_color(p.muted))
                        .child(list)
                );
            }

            var ctx_rows = kui_ui::div(ui).w_full().flex_col().gap(4.0);
            for item in ag.context {
                ctx_rows = ctx_rows.child(
                    kui_ui::div(ui)
                        .w_full().h(34.0).px_pad(8.0).rounded(7.0).bg(well_bg)
                        .flex_row().items_center().gap(8.0)
                        .child(kui::pro_icon(ui, item.icon, 14.0, p.muted))
                        .child(kui_ui::text_el(ui, item.name).flex_1().min_w_0().text_size(12.5).text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, item.meta).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                );
            }
            body_content = body_content.child(
                kui_ui::div(ui).w_full().flex_col().gap(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "CONTEXT & ARTIFACTS", "上下文与产物")).text_size(10.5).font_medium().text_color(p.muted))
                    .child(ctx_rows)
            );
        },
        Payloads => {
            let copy_active = s.copied_key.len > 0 && (kui_ui::now_secs() - s.copied_at) < 1.8;
            var tool_chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
            for tid in ag.tools {
                tool_chips = tool_chips.child(
                    kui_ui::div(ui).h(24.0).px_pad(8.0).rounded(6.0).bg(p.chip)
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, tool_icon(tid), 12.0, p.muted))
                        .child(kui_ui::text_el(ui, tid).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                );
            }

            var k_prompt: u8[..48] = []; format(k_prompt, ag.id, ":prompt");
            var k_tool: u8[..48] = []; format(k_tool, ag.id, ":tool");
            var k_out: u8[..48] = []; format(k_out, ag.id, ":out");

            body_content = body_content
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "BOUND TOOLS", "关联工具")).text_size(10.5).font_medium().text_color(p.muted))
                        .child(tool_chips)
                )
                .child(render_payload_box(ui, key(base, "cp-prompt"), kui::tr(ui, "PROMPT / INPUT", "提示词输入"), ag.prompt_input, copy_active && s.copied_key == k_prompt, well_bg, p))
                .child(render_payload_box(ui, key(base, "cp-tool"), kui::tr(ui, "TOOL CALL PAYLOAD", "工具调用载荷"), ag.tool_payload, copy_active && s.copied_key == k_tool, well_bg, p))
                .child(render_payload_box(ui, key(base, "cp-out"), kui::tr(ui, "OUTPUT", "输出摘要"), ag.output_preview, copy_active && s.copied_key == k_out, well_bg, p));
        },
    }

    let vtx_key = ((kui_ui::eid_hash(ag.id) & 0xFFFFF) as i64) * 4 + act_ti;
    let body_el = kui::pro_view_transition(ui, key(base, "ao-insp-vtx"), vtx_key, body_content).flex_none();

    let cached_s = format_tokens_k(ag.tokens_cached);
    var sub_s: u8[..96] = [];
    format(sub_s, ag.role, " · ", ag.model, " · ", cached_s, " cached");

    kui_ui::div(ui)
        .size_full().rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().overflow_hidden().flex_col()
        .child(
            kui_ui::div(ui)
                .w_full().h(56.0).pl(12.0).pr(8.0).flex_none()
                .flex_row().items_center().gap(10.0)
                .child(render_maker_mark(ui, ag.maker, ag.id, 30.0, ag.status == AoAgentStatus.Running && flowing, p))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col()
                        .child(kui_ui::text_el(ui, ag.name).text_size(13.0).font_medium().text_color(p.strong).truncate())
                        .child(kui_ui::text_el(ui, sub_s).text_size(12.0).text_color(p.muted).truncate())
                )
                .child(render_status_chip(ui, ag.status, flowing, anim_ms, 1.0, p))
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "insp-close"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Close agent panel", "关闭详情面板"))
                        .tab_index(0)
                        .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.5, p.muted))
                )
        )
        .child(tabs_row)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "insp-scroll"))
                .flex_1().min_h_0().w_full().overflow_y_scroll().p(14.0).flex_col()
                .child(body_el)
        )
}

// --- Bottom Resizable Run Panel (Trace Waterfall / Tokens & Cost / Events) ---

fn render_trace_tab(
    s: const AgentOrchestrationScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    ordered: const PositionedAgent[:],
    vw: f32,
    now_ms: i64,
    anim_ms: f32,
    reduced: bool,
    flowing: bool,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let range_ms = max(120000, now_ms + 25000);
    let name_w: f32 = if narrow { 136.0 } else { 248.0 };
    let len_w: f32 = if narrow { 48.0 } else { 62.0 };
    let col_gap: f32 = if narrow { 8.0 } else { 14.0 };
    let track_w = max(40.0, vw - 20.0 - name_w - len_w - col_gap * 2.0);
    let step_ms: i64 = if track_w < 220.0 { 45000 } else if range_ms <= 150000 { 15000 } else { 30000 };
    let tick_n = range_ms / step_ms;

    // Axis ticks positioned absolutely at v_ms / range_ms
    var ticks_el = kui_ui::div(ui).relative().flex_1().h_full().min_w_0();
    for i in 0..tick_n {
        let v_ms = i * step_ms;
        if v_ms > range_ms { break; }
        let frac = kui_ui::clamp01((v_ms as f32) / range_ms);
        let lbl: u8[..24] = if v_ms == 0 {
            var z: u8[..24] = []; z.append("0s"); z
        } else {
            format_duration_ms(v_ms)
        };
        ticks_el = ticks_el.child(
            kui_ui::text_el(ui, lbl)
                .absolute().top(6.0).left(frac * track_w).pl(4.0)
                .text_size(11.0).text_color(p.muted).whitespace_nowrap()
        );
    }

    let axis = kui_ui::div(ui)
        .w_full().h(28.0).px_pad(10.0).border_b_1().border_color(p.line)
        .flex_none().flex_row().items_center().gap(col_gap)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "AGENT · CALL", "智能体 · 调用"))
                .w(name_w).flex_none().pl(6.0).text_size(10.5).font_medium().text_color(p.muted).whitespace_nowrap()
        )
        .child(ticks_el)
        .child(kui_ui::div(ui).w(len_w).flex_none());

    // Vertical hairline grid + live blue `now` cursor
    var grid_track = kui_ui::div(ui).relative().flex_1().h_full().min_w_0();
    for i in 0..(tick_n + 1) {
        let frac = kui_ui::clamp01(((i * step_ms) as f32) / range_ms);
        grid_track = grid_track.child(
            kui_ui::div(ui).absolute().top(0.0).bottom(0.0).left(frac * track_w).w(1.0).bg(p.ink.opacity(0.045))
        );
    }
    let now_frac = kui_ui::clamp01((now_ms as f32) / range_ms);
    grid_track = grid_track.child(
        kui_ui::div(ui)
            .id_u64(key(base, "trace-now-cursor"))
            .absolute().top(0.0).bottom(0.0).left(now_frac * track_w).w(1.0).bg(p.blue.opacity(0.55))
    );

    let grid_overlay = kui_ui::div(ui)
        .absolute().inset_0().px_pad(10.0).flex_row().gap(col_gap)
        .child(kui_ui::div(ui).w(name_w).flex_none())
        .child(grid_track)
        .child(kui_ui::div(ui).w(len_w).flex_none());

    var rows_wrap = kui_ui::div(ui).relative().w_full().pt(3.0).pb(8.0).flex_col().child(grid_overlay);
    let sheen_frac = ((anim_ms / 1500.0) - floor(anim_ms / 1500.0)) * 0.85;

    for pos in ordered {
        let ag .= s.agents[pos.index];
        let is_open = s.selected_agent.len > 0 && s.selected_agent == ag.id;
        let is_expanded = s.is_trace_expanded(ag.id);
        let has_spans = ag.tasks.len > 0 && ag.start_ms >= 0;
        let indent = (min(pos.depth, if narrow { 2 } else { 5 }) as f32) * (if narrow { 8.0 } else { 14.0 });

        let dur_label: u8[..24] = if ag.start_ms >= 0 {
            let end = max(ag.start_ms, if ag.end_ms >= 0 { ag.end_ms } else { now_ms });
            format_duration_ms(end - ag.start_ms)
        } else {
            var d: u8[..24] = [];
            match ag.status {
                Queued => { d.append(kui::tr(ui, "Queued", "排队中")); },
                Stopped => { d.append(kui::tr(ui, "Stopped", "已停止")); },
                _ => { d.append("–"); },
            }
            d
        };

        var track_el = kui_ui::div(ui).relative().flex_1().h_full().min_w_0();
        if ag.start_ms >= 0 {
            let st = ag.start_ms;
            let end = max(st + 200, if ag.end_ms >= 0 { ag.end_ms } else { now_ms });
            let s_frac = kui_ui::clampf((st as f32) / range_ms, 0.0, 0.99);
            let d_frac = kui_ui::clampf(((end - st) as f32) / range_ms, 0.006, max(0.006, 1.0 - s_frac));
            let bar_w = max(3.0, d_frac * track_w);
            let ag_dur = max(1.0, (end - st) as f32);

            let bar_bg = if ag.status == AoAgentStatus.Failed {
                p.red_soft
            } else if ag.status == AoAgentStatus.Waiting {
                p.amber_soft
            } else {
                p.ink.opacity(if p.dark { 0.08 } else { 0.05 })
            };
            let bar_edge = if is_open {
                p.blue
            } else if ag.status == AoAgentStatus.Failed {
                p.red.opacity(0.40)
            } else if ag.status == AoAgentStatus.Waiting {
                p.amber.opacity(0.36)
            } else {
                p.ink.opacity(0.14)
            };

            var bar = kui_ui::div(ui)
                .absolute().top(9.0).left(s_frac * track_w).w(bar_w).h(10.0)
                .rounded(3.5).overflow_hidden().bg(bar_bg).border_1().border_color(bar_edge);

            // Real per-task LLM (purple) & Tool (cyan/red) sub-bars at exact relative offsets
            for task in ag.tasks {
                if task.duration_ms <= 0 || task.start_ms < st { continue; }
                let rel_s = kui_ui::clampf((task.start_ms - st) / ag_dur, 0.0, 0.96);
                let rel_w = kui_ui::clampf(task.duration_ms / ag_dur, 0.03, 1.0 - rel_s);
                let llm_w = rel_w * 0.42;
                let tool_w = rel_w * 0.52;
                let tool_s = min(0.98, rel_s + llm_w + 0.02);
                let tool_fw = min(tool_w, max(0.0, 0.98 - rel_s));

                bar = bar
                    .child(
                        kui_ui::div(ui)
                            .absolute().top(2.0).bottom(2.0)
                            .left(rel_s * bar_w).w(max(1.0, llm_w * bar_w))
                            .rounded(1.5).bg(p.purple.opacity(0.55))
                    )
                    .child(
                        kui_ui::div(ui)
                            .absolute().top(2.0).bottom(2.0)
                            .left(tool_s * bar_w).w(max(1.0, tool_fw * bar_w))
                            .rounded(1.5)
                            .bg(if task.status == AoAgentStatus.Failed { p.red.opacity(0.65) } else { p.cyan.opacity(0.55) })
                    );
            }

            // Moving running sheen (1500ms period)
            if ag.status == AoAgentStatus.Running && flowing && !reduced {
                bar = bar.child(
                    kui_ui::div(ui)
                        .absolute().top(0.0).bottom(0.0)
                        .left(sheen_frac * bar_w).w(24.0)
                        .bg(p.card.opacity(0.40))
                );
            }
            track_el = track_el.child(bar);
        }

        let chev_btn = if has_spans {
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(key(base, "tr-chev"), ag.id))
                .role(kgpui::Role.Button).aria_label(ag.name).tab_index(-1).expanded(is_expanded)
                .w(16.0).h(18.0).flex_none().rounded(4.0).hover_bg(p.chip).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, if is_expanded { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 11.0, p.faint))
        } else {
            kui_ui::div(ui).w(16.0).h(18.0).flex_none()
        };

        var name_col = kui_ui::div(ui)
            .w(name_w).flex_none().min_w_0().pl(indent)
            .flex_row().items_center().gap(6.0)
            .child(chev_btn);
        if !narrow {
            name_col = name_col.child(render_maker_mark(ui, ag.maker, ag.id, 18.0, ag.status == AoAgentStatus.Running && flowing, p));
        }
        name_col = name_col.child(kui_ui::text_el(ui, ag.name).flex_1().min_w_0().text_size(13.0).font_medium().text_color(p.strong).truncate());
        if ag.status == AoAgentStatus.Running {
            let sp_pct: f32 = if flowing && !reduced { 0.28 + 0.45 * abs(sin(anim_ms / 900.0)) } else { 0.35 };
            let sp_ang: f32 = if flowing && !reduced { -(PI as f32) * 0.5 + (anim_ms / 1100.0) * TAU } else { -(PI as f32) * 0.5 };
            name_col = name_col.child(render_ring(ui, sp_pct, 11.0, 1.6, p.blue, p.blue.opacity(0.22), sp_ang));
        } else if ag.status == AoAgentStatus.Waiting {
            name_col = name_col.child(kui::pro_icon(ui, kui::ProIcon.Clock, 11.0, p.amber_ink));
        } else if ag.status == AoAgentStatus.Failed {
            name_col = name_col.child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 11.0, p.red_ink));
        }

        var row_el = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(key(base, "tr-row"), ag.id))
            .role(kgpui::Role.Row).aria_label(ag.name).tab_index(0).selected(is_open)
            .w_full().h(28.0).flex_none().px_pad(10.0)
            .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(col_gap)
            .child(name_col)
            .child(track_el)
            .child(kui_ui::text_el(ui, dur_label).w(len_w).flex_none().text_size(12.0).text_color(p.muted).text_right().whitespace_nowrap());
        if is_open { row_el = row_el.bg(p.blue.opacity(0.08)); }
        rows_wrap = rows_wrap.child(row_el);

        // Expanded child LLM + Tool call sub-spans (animated with pro_fold)
        var non_zero_tasks: i64 = 0;
        for t in ag.tasks { if t.duration_ms > 0 { non_zero_tasks += 1; } }
        if non_zero_tasks > 0 {
            let fold_amt = kui::pro_phase(ui, kui_ui::eid_child(key(base, "tr-fold-ph"), ag.id), is_expanded, 0.22, 0.18);
            if is_expanded || fold_amt > 0.001 {
                let llm_base = kui_ui::eid_child(key(base, "sp-llm"), ag.id);
                let tool_base = kui_ui::eid_child(key(base, "sp-tool"), ag.id);
                var sub_rows = kui_ui::div(ui).w_full().flex_col();
                for task in ag.tasks {
                    if task.duration_ms <= 0 { continue; }
                    let llm_dur = (task.duration_ms * 42) / 100;
                    let tool_dur = max(0, task.duration_ms - llm_dur);

                    for sub_k in 0..2 {
                        let sp_kind = if sub_k == 0 { AoSpanKind.Llm } else { AoSpanKind.Tool };
                        let sp_title: const u8[:] = if sub_k == 0 { ag.model } else { task.tool_label };
                        let sp_detail: const u8[:] = if sub_k == 0 { task.title } else { task.result };
                        let sp_s = if sub_k == 0 { task.start_ms } else { task.start_ms + llm_dur };
                        let sp_d = if sub_k == 0 { llm_dur } else { tool_dur };
                        let sp_st = if sub_k == 0 { AoAgentStatus.Done } else { task.status };
                        let sp_eid = kui_ui::eid_child(if sub_k == 0 { llm_base } else { tool_base }, task.id);

                        let sw_c = if sp_st == AoAgentStatus.Failed { p.red } else if sp_kind == AoSpanKind.Llm { p.purple } else { p.cyan };
                        let bg_c = if sp_st == AoAgentStatus.Failed { p.red_soft } else if sp_kind == AoSpanKind.Llm { p.purple.opacity(0.14) } else { p.cyan.opacity(0.12) };
                        let ed_c = if sp_st == AoAgentStatus.Failed { p.red.opacity(0.40) } else if sp_kind == AoSpanKind.Llm { p.purple.opacity(0.36) } else { p.cyan.opacity(0.34) };
                        let sf = kui_ui::clampf((sp_s as f32) / range_ms, 0.0, 0.99);
                        let df = kui_ui::clampf((sp_d as f32) / range_ms, 0.005, 1.0 - sf);
                        let sp_dur_s = format_duration_ms(sp_d);

                        var sp_name = kui_ui::div(ui)
                            .w(name_w).flex_none().min_w_0().pl(indent + 22.0)
                            .flex_row().items_center().gap(6.0)
                            .child(kui_ui::div(ui).size(8.0).flex_none().rounded(2.0).bg(sw_c))
                            .child(kui_ui::text_el(ui, sp_title).flex_none().text_size(12.5).text_color(p.ink).whitespace_nowrap());
                        if !narrow {
                            sp_name = sp_name.child(kui_ui::text_el(ui, sp_detail).flex_1().min_w_0().text_size(11.5).text_color(p.muted).truncate());
                        }

                        sub_rows = sub_rows.child(
                            kui_ui::div(ui)
                                .id_u64(sp_eid)
                                .role(kgpui::Role.Row).aria_label(sp_title).tab_index(0)
                                .w_full().h(26.0).flex_none().px_pad(10.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                .flex_row().items_center().gap(col_gap)
                                .child(sp_name)
                                .child(
                                    kui_ui::div(ui).relative().flex_1().h_full().min_w_0()
                                        .child(
                                            kui_ui::div(ui)
                                                .absolute().top(6.0).left(sf * track_w).w(max(3.0, df * track_w)).h(14.0)
                                                .rounded(4.0).bg(bg_c).border_1().border_color(ed_c)
                                        )
                                )
                                .child(kui_ui::text_el(ui, sp_dur_s).w(len_w).flex_none().text_size(11.5).text_color(p.muted).text_right().whitespace_nowrap())
                        );
                    }
                }
                let est_h = (non_zero_tasks * 2) as f32 * 26.0;
                rows_wrap = rows_wrap.child(kui::pro_fold(
                    ui, kui_ui::eid_child(key(base, "tr-fold"), ag.id), fold_amt, est_h, sub_rows,
                ));
            }
        }
    }

    kui_ui::div(ui).w_full().flex_col().child(axis).child(rows_wrap)
}

fn render_cost_tab(
    s: const AgentOrchestrationScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    ordered: const PositionedAgent[:],
    flowing: bool,
    total_cost: f64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var header = kui_ui::div(ui)
        .w_full().h(28.0).px_pad(14.0).border_b_1().border_color(p.line)
        .flex_none().flex_row().items_center().gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "AGENT", "智能体")).flex_1().min_w_0().text_size(10.5).font_medium().text_color(p.muted));
    if !narrow {
        header = header.child(kui_ui::text_el(ui, kui::tr(ui, "MODEL", "模型")).w(112.0).flex_none().text_size(10.5).font_medium().text_color(p.muted));
    }
    header = header
        .child(kui_ui::text_el(ui, kui::tr(ui, "IN", "输入")).w(64.0).flex_none().text_right().text_size(10.5).font_medium().text_color(p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "OUT", "输出")).w(64.0).flex_none().text_right().text_size(10.5).font_medium().text_color(p.muted));
    if !narrow {
        header = header.child(kui_ui::text_el(ui, kui::tr(ui, "CACHED", "缓存")).w(68.0).flex_none().text_right().text_size(10.5).font_medium().text_color(p.muted));
    }
    header = header.child(kui_ui::text_el(ui, kui::tr(ui, "COST", "自身费用")).w(64.0).flex_none().text_right().text_size(10.5).font_medium().text_color(p.muted));
    if !narrow {
        header = header
            .child(kui_ui::text_el(ui, kui::tr(ui, "SHARE", "占比")).w(86.0).flex_none().text_size(10.5).font_medium().text_color(p.muted))
            .child(kui_ui::text_el(ui, kui::tr(ui, "BRANCH", "分支总计")).w(68.0).flex_none().text_right().text_size(10.5).font_medium().text_color(p.muted));
    }

    var rows = kui_ui::div(ui).w_full().flex_none().flex_col();
    var sum_in: i64 = 0;
    var sum_out: i64 = 0;
    var sum_cached: i64 = 0;

    for pos in ordered {
        let ag .= s.agents[pos.index];
        sum_in += ag.tokens_in;
        sum_out += ag.tokens_out;
        sum_cached += ag.tokens_cached;

        var has_children = false;
        for c in s.agents {
            if c.parent.len > 0 && c.parent == ag.id { has_children = true; break; }
        }
        let b_cost = branch_cost(s.agents, ag.id);
        let share: f32 = if total_cost > 0.001 { (ag.cost / total_cost) as f32 } else { 0.0 };
        let indent = (min(pos.depth, if narrow { 2 } else { 4 }) as f32) * 14.0;

        let in_s = format_tokens_k(ag.tokens_in);
        let out_s = format_tokens_k(ag.tokens_out);
        let cached_s = format_tokens_k(ag.tokens_cached);
        let own_s: u8[..24] = if ag.cost > 0.001 { format_usd(ag.cost) } else { var d: u8[..24] = []; d.append("–"); d };
        let br_s: u8[..24] = if has_children && b_cost > 0.001 { format_usd(b_cost) } else { var d: u8[..24] = []; d.append("–"); d };

        var row = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(key(base, "cost-row"), ag.id))
            .role(kgpui::Role.Row).aria_label(ag.name).tab_index(0)
            .w_full().h(30.0).flex_none().px_pad(14.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(8.0)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().pl(indent).flex_row().items_center().gap(7.0)
                    .child(render_maker_mark(ui, ag.maker, ag.id, 18.0, ag.status == AoAgentStatus.Running && flowing, p))
                    .child(kui_ui::text_el(ui, ag.name).flex_1().min_w_0().text_size(12.5).text_color(p.ink).truncate())
            );
        if !narrow {
            row = row.child(kui_ui::text_el(ui, ag.model).w(112.0).flex_none().text_size(12.5).text_color(p.muted).truncate());
        }
        row = row
            .child(kui_ui::text_el(ui, in_s).w(64.0).flex_none().text_right().text_size(12.5).text_color(p.text))
            .child(kui_ui::text_el(ui, out_s).w(64.0).flex_none().text_right().text_size(12.5).text_color(p.text));
        if !narrow {
            row = row.child(kui_ui::text_el(ui, cached_s).w(68.0).flex_none().text_right().text_size(12.5).text_color(p.text));
        }
        row = row.child(kui_ui::text_el(ui, own_s).w(64.0).flex_none().text_right().text_size(12.5).font_medium().text_color(p.ink));
        if !narrow {
            let share_bar = if share > 0.005 { kui_ui::clampf(share, 0.03, 1.0) } else { 0.0 };
            row = row
                .child(
                    kui_ui::div(ui).w(86.0).flex_none().px_pad(4.0)
                        .child(kui::pro_spring_bar_keyed(
                            ui, kui_ui::eid_child(key(base, "cost-share"), ag.id),
                            share_bar, p.muted, p.chip, 6.0, 3.0,
                        ))
                )
                .child(kui_ui::text_el(ui, br_s).w(68.0).flex_none().text_right().text_size(12.5).text_color(p.muted));
        }
        rows = rows.child(row);
    }

    let tot_in = format_tokens_k(sum_in);
    let tot_out = format_tokens_k(sum_out);
    let tot_cached = format_tokens_k(sum_cached);
    let tot_cost_s = format_usd(total_cost);

    var footer = kui_ui::div(ui)
        .w_full().h(32.0).px_pad(14.0).border_t_1().border_color(p.line)
        .flex_none().flex_row().items_center().gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Total", "合计")).flex_1().text_size(12.5).font_medium().text_color(p.ink));
    if !narrow {
        footer = footer.child(kui_ui::div(ui).w(112.0).flex_none());
    }
    footer = footer
        .child(kui_ui::text_el(ui, tot_in).w(64.0).flex_none().text_right().text_size(12.5).font_medium().text_color(p.ink))
        .child(kui_ui::text_el(ui, tot_out).w(64.0).flex_none().text_right().text_size(12.5).font_medium().text_color(p.ink));
    if !narrow {
        footer = footer.child(kui_ui::text_el(ui, tot_cached).w(68.0).flex_none().text_right().text_size(12.5).font_medium().text_color(p.ink));
    }
    footer = footer.child(kui_ui::text_el(ui, tot_cost_s).w(64.0).flex_none().text_right().text_size(12.5).font_medium().text_color(p.ink));
    if !narrow {
        footer = footer
            .child(kui_ui::div(ui).w(86.0).flex_none())
            .child(kui_ui::div(ui).w(68.0).flex_none());
    }

    kui_ui::div(ui).w_full().flex_col().child(header).child(rows).child(footer)
}

fn render_events_tab(
    s: const AgentOrchestrationScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    vis_idxs: const i64[:],
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var list = kui_ui::div(ui).w_full().px_pad(6.0).py_pad(4.0).flex_col().gap(1.0);
    for ei in 0..vis_idxs.len {
        let ev .= s.events[vis_idxs[vis_idxs.len - 1 - ei]];
        let ic = match ev.kind {
            Error => kui::ProIcon.AlertTriangle,
            Approval => kui::ProIcon.Clock,
            Retry => kui::ProIcon.Refresh,
            Handoff => kui::ProIcon.GitBranch,
            Tool => kui::ProIcon.Bolt,
            Done => kui::ProIcon.Check,
            Start => kui::ProIcon.Play,
        };
        let tag_lbl = match ev.kind {
            Error => kui::tr(ui, "error", "错误"),
            Approval => kui::tr(ui, "approval", "待确认"),
            Retry => kui::tr(ui, "retry", "重试"),
            Handoff => kui::tr(ui, "handoff", "委派"),
            Tool => kui::tr(ui, "tool", "工具"),
            Done => kui::tr(ui, "done", "完成"),
            Start => kui::tr(ui, "start", "启动"),
        };
        let tag_bg = match ev.kind {
            Error => p.red_soft,
            Approval => p.amber_soft,
            _ => p.chip,
        };
        let tag_fg = match ev.kind {
            Error => p.red_ink,
            Approval => p.amber_ink,
            _ => p.muted,
        };

        let clk = format_clock_ms(ev.at_ms);
        var row = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(key(base, "ev-row"), ei))
            .role(kgpui::Role.Button).aria_label(ev.agent_name).tab_index(0)
            .w_full().h(32.0).flex_none().px_pad(8.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(10.0)
            .child(kui_ui::text_el(ui, clk).w(42.0).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(kui::pro_icon(ui, ic, 14.0, tag_fg));
        if !narrow {
            row = row.child(kui_ui::text_el(ui, ev.agent_name).w(136.0).flex_none().text_size(13.0).font_medium().text_color(p.strong).truncate());
        }
        row = row.child(kui_ui::text_el(ui, ev.text).flex_1().min_w_0().text_size(13.0).text_color(p.text).truncate());
        if !narrow {
            row = row.child(
                kui_ui::div(ui).h(18.0).px_pad(6.0).flex_none().rounded(4.0).bg(tag_bg)
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, tag_lbl).text_size(11.0).text_color(tag_fg).whitespace_nowrap())
            );
        }
        list = list.child(row);
    }
    list
}

fn render_run_skel_rows(ui: kui_ui::Ui&, skel_phase: f32, p: kui::ProPalette) -> kui_ui::El {
    var skel_rows = kui_ui::div(ui).w_full().p(10.0).flex_col().gap(8.0);
    let mid_w: f32[5] = [180.0, 236.0, 292.0, 180.0, 236.0];
    for i in 0..5 {
        let bar_l = render_skel_bar(ui, 130.0 + i * 14.0, 12.0, 4.0, skel_phase, p);
        let bar_m = kui_ui::div(ui).flex_1().child(render_skel_bar(ui, mid_w[i], 10.0, 4.0, skel_phase, p));
        let bar_r = render_skel_bar(ui, 42.0, 12.0, 4.0, skel_phase, p);
        let row = kui_ui::div(ui).w_full().h(22.0).flex_row().items_center().gap(14.0)
            .child(bar_l).child(bar_m).child(bar_r);
        skel_rows = skel_rows.child(row);
    }
    skel_rows
}

fn render_run_panel(
    s: const AgentOrchestrationScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    ordered: const PositionedAgent[:],
    vw: f32,
    now_ms: i64,
    anim_ms: f32,
    skel_phase: f32,
    narrow: bool,
    fold_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let reduced = ui.reduced_motion || kui::disabled_motion();
    let flowing = s.is_flowing();
    let total_agents = s.agents.len;
    var done_agents: i64 = 0;
    var total_tokens: i64 = 0;
    var total_cost: f64 = 0.0;
    for a in s.agents {
        if a.status == AoAgentStatus.Done { done_agents += 1; }
        total_tokens += a.total_tokens();
        total_cost += a.cost;
    }

    let vis_idxs = s.visible_event_indices(now_ms);
    var error_count: i64 = 0;
    for idx in vis_idxs {
        if s.events[idx].kind == AoEventKind.Error { error_count += 1; }
    }

    let body_h = max(80.0, s.run_panel_height - 44.0);

    // 5px top resize handle
    let grip = kui_ui::div(ui)
        .id_u64(key(base, "run-grip"))
        .w_full().h(5.0).flex_none()
        .cursor(kgpui::CursorStyle.ResizeRow)
        .hover_bg(p.line_strong);

    // Header tabs with spring pill indicator
    let tab_labels: const u8[:][3] = [
        kui::tr(ui, "Trace", "调用追踪"),
        kui::tr(ui, "Tokens & cost", "用量与费用"),
        kui::tr(ui, "Events", "事件流"),
    ];
    let act_ti: i64 = match s.run_tab { Trace => 0, TokensAndCost => 1, Events => 2 };
    let tabs_bar_id = key(base, "run-tabs");

    var tabs_bar = kui_ui::div(ui)
        .id_u64(tabs_bar_id)
        .role(kgpui::Role.TabList)
        .relative().flex_none().flex_row().items_center().gap(2.0)
        .child(kui::pro_pill_indicator(
            ui, tabs_bar_id, kui_ui::eid_index(key(base, "run-tab"), act_ti),
            6.0, p.chip, kgpui::transparent_black(), false,
        ));
    for ti in 0..3 {
        let active = ti == act_ti;
        let ic_col = if active { p.ink } else { p.muted };
        let lead = if ti == 0 {
            kui::pro_svg(ui, LAYERS_SVG, 14.0, 24.0, ic_col)
        } else if ti == 1 {
            kui::pro_icon(ui, kui::ProIcon.Coins, 14.0, ic_col)
        } else {
            kui::pro_icon(ui, kui::ProIcon.Tasks, 14.0, ic_col)
        };
        var tab = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(key(base, "run-tab"), ti))
            .role(kgpui::Role.Tab).aria_label(tab_labels[ti]).tab_index(0).selected(active)
            .relative().h(28.0).px_pad(8.0).rounded(6.0).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(6.0)
            .child(lead);
        if !active { tab = tab.hover_bg(p.hover); }
        if !narrow {
            tab = tab.child(kui_ui::text_el(ui, tab_labels[ti]).text_size(13.0).text_color(ic_col).whitespace_nowrap());
        }
        if ti == 2 && error_count > 0 {
            var err_s: u8[..12] = [];
            format(err_s, error_count);
            tab = tab.child(
                kui_ui::div(ui).min_w(16.0).h(16.0).px_pad(4.0).rounded(4.0).bg(p.red_soft)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, err_s).text_size(11.0).text_color(p.red_ink).whitespace_nowrap())
            );
        }
        tabs_bar = tabs_bar.child(tab);
    }

    // Header summary metrics
    let done_frac: f32 = if total_agents > 0 && !s.empty { (done_agents as f32) / total_agents } else { 0.0 };
    var summary_bar = kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().justify_end();
    if s.loading {
        summary_bar = summary_bar.gap(14.0)
            .child(render_skel_bar(ui, 48.0, 12.0, 4.0, skel_phase, p))
            .child(render_skel_bar(ui, 46.0, 12.0, 4.0, skel_phase, p))
            .child(render_skel_bar(ui, 52.0, 12.0, 4.0, skel_phase, p))
            .child(render_skel_bar(ui, 38.0, 12.0, 4.0, skel_phase, p));
    } else {
        var frac_s: u8[..24] = [];
        format(frac_s, if s.empty { 0 } else { done_agents }, " / ", total_agents);
        let clk_s = format_clock_ms(now_ms);
        let tok_s: u8[..24] = if s.empty { var d: u8[..24] = []; d.append("–"); d } else { format_tokens_k(total_tokens) };
        let cost_s = format_usd(if s.empty { 0.0 } else { total_cost });

        var clk_group = kui_ui::div(ui).flex_row().items_center().gap(5.0);
        if !narrow { clk_group = clk_group.child(kui::pro_icon(ui, kui::ProIcon.Clock, 13.0, p.faint)); }
        clk_group = clk_group.child(kui_ui::text_el(ui, clk_s).text_size(12.0).text_color(p.muted).whitespace_nowrap());

        summary_bar = summary_bar.gap(if narrow { 10.0 } else { 16.0 })
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(render_ring(ui, done_frac, 13.0, 2.2, p.muted, p.line_strong))
                    .child(kui_ui::text_el(ui, frac_s).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            )
            .child(clk_group);
        if !narrow {
            summary_bar = summary_bar.child(
                kui_ui::div(ui).flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 13.0, p.faint))
                    .child(kui_ui::text_el(ui, tok_s).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            );
        }
        summary_bar = summary_bar.child(
            kui_ui::text_el(ui, cost_s).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap()
        );
    }

    var head = kui_ui::div(ui)
        .w_full().h(39.0).pl(10.0).pr(8.0).flex_none()
        .flex_row().items_center().gap(8.0)
        .child(tabs_bar)
        .child(summary_bar)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "run-fold"))
                .role(kgpui::Role.Button)
                .aria_label(if s.run_panel_folded { kui::tr(ui, "Expand run panel", "展开运行面板") } else { kui::tr(ui, "Fold run panel", "折叠运行面板") })
                .tab_index(0)
                .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, if s.run_panel_folded { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.5, p.muted))
        );
    if !s.run_panel_folded {
        head = head.border_b_1().border_color(p.line);
    }

    var panel = kui_ui::div(ui)
        .w_full().flex_none().bg(p.panel).border_t_1().border_color(p.line_strong)
        .flex_col().overflow_hidden()
        .child(grip)
        .child(head);

    if !s.run_panel_folded || fold_amt > 0.001 {
        let body = if s.empty && !s.loading {
            kui_ui::div(ui).w_full().py_pad(12.0).px_pad(16.0).child(
                kui::pro_empty_state(
                    ui, kui::ProIcon.Activity,
                    kui::tr(ui, "Run hasn't started", "运行尚未开始"),
                    kui::tr(
                        ui,
                        "Click Start run to watch spans, token usage, and handoff events stream in.",
                        "点击“启动运行”即可实时查看调用时序图、Token 明细与事件流。",
                    ),
                )
            )
        } else if s.loading {
            render_run_skel_rows(ui, skel_phase, p)
        } else {
            let tab_body = match s.run_tab {
                Trace => s.render_trace_tab(ui, base, ordered, vw, now_ms, anim_ms, reduced, flowing, narrow, p),
                TokensAndCost => s.render_cost_tab(ui, base, ordered, flowing, total_cost, narrow, p),
                Events => s.render_events_tab(ui, base, vis_idxs, narrow, p),
            };
            let vtx_k = act_ti * 2 + (if s.empty { 1 } else { 0 });
            kui::pro_view_transition(ui, key(base, "ao-run-tab-vtx"), vtx_k, tab_body).flex_none()
        };

        let scroll_el = kui_ui::div(ui)
            .w_full().h(body_h).overflow_y_scroll().flex_col()
            .child(body.flex_none());
        panel = panel.child(kui::pro_fold(ui, key(base, "run-panel-fold"), fold_amt, body_h, scroll_el));
    }

    panel
}

// --- Page & Full AppShell Assembly ---

fn render_page(s: AgentOrchestrationScreen&, ui: kui_ui::Ui&, base: u64, est_w: f32, est_h: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let reduced = ui.reduced_motion || kui::disabled_motion();
    if s.boot_at < 0.0 { s.boot_at = kui_ui::now_secs(); }
    let anim_ms = max(0.0, ((kui_ui::now_secs() - s.boot_at) * 1000.0) as f32);
    let skel_phase = (anim_ms / 1600.0) - floor(anim_ms / 1600.0);

    if s.is_flowing() && s.tick_origin < 0.0 {
        s.tick_origin = kui_ui::now_secs();
    }
    if (s.is_flowing() || s.loading) && !reduced {
        ui.request_animation_frame();
    }
    if s.copied_key.len > 0 && (kui_ui::now_secs() - s.copied_at) < 1.8 && !reduced {
        ui.request_animation_frame();
    }

    // Track exact measured viewport size
    let vw = max(200.0, est_w);
    let vh = max(240.0, est_h);
    s.measured_width = vw;
    s.measured_height = vh;

    let now_ms = s.current_elapsed_ms();
    let ordered, world_w, _ = layout_agent_tree(s.agents);
    let narrow = vw < 640.0;

    let fold_amt = kui::pro_phase(ui, key(base, "run-panel-fold-ph"), !s.run_panel_folded, 0.24, 0.20);
    let body_h = max(80.0, s.run_panel_height - 44.0);
    let eff_run_h = 44.0 + body_h * fold_amt;
    let canvas_h = max(120.0, vh - eff_run_h);

    let canvas_area = s.render_canvas_area(ui, base, ordered, world_w, vw, canvas_h, now_ms, anim_ms, skel_phase, narrow, p);
    let run_panel = s.render_run_panel(ui, base, ordered, vw, now_ms, anim_ms, skel_phase, narrow, fold_amt, p);

    kui_ui::div(ui)
        .id_u64(key(base, "root"))
        .relative().size_full().min_h_0().bg(p.panel).flex_col().overflow_hidden()
        .child(canvas_area)
        .child(run_panel)
}

fn render(s: AgentOrchestrationScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    if s.unframed {
        return s.render_page(ui, base, ui.viewport_w, ui.viewport_h);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.layout = kui::AppShellLayout.Inset;
    s.shell.side_cards = false;
    s.shell.has_work_area = false;
    s.shell.panel_open = false;

    let inset_x: f32 = if side_w == 0.0 { 18.0 } else { 10.0 };
    let page_w = max(200.0, ui.viewport_w - side_w - inset_x);
    let page_h = max(240.0, ui.viewport_h - 18.0);
    let page = s.render_page(ui, base, page_w, page_h);

    let items: kui::ShellNavItem[7] = [
        kui::ShellNavItem { id: "orchestrations", label: kui::tr(ui, "Orchestrations", "编排流程"), icon: kui::ProIcon.GitBranch },
        kui::ShellNavItem { id: "runs", label: kui::tr(ui, "Runs", "运行记录"), icon: kui::ProIcon.Play, badge: "3" },
        kui::ShellNavItem { id: "agents", label: kui::tr(ui, "Agents", "智能体"), icon: kui::ProIcon.Users },
        kui::ShellNavItem { id: "traces", label: kui::tr(ui, "Traces", "调用追踪"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "datasets", label: kui::tr(ui, "Datasets", "数据集"), icon: kui::ProIcon.Database },
        kui::ShellNavItem { id: "knowledge", label: kui::tr(ui, "Knowledge", "知识库"), icon: kui::ProIcon.PageDoc },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 5 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Workspace", "工作区"), start_idx: 5, count: 2 },
    ];

    var panel = kui_ui::div(ui);
    let prev_nav = s.shell.active_nav;
    let root = s.shell.app_shell_page(
        ui, page, true, shell_base, "Northwind", "Alex Morgan", "alex@northwind.ai",
        items, groups, panel.idx, 0.0,
    );
    let nav = s.shell.active_nav;
    if nav != prev_nav || ui.was_clicked(kui_ui::eid_index(shell_base, 100 + nav)) {
        if nav >= 0 && nav < items.len {
            s.emit(AgentOrchestrationEventKind.Navigate, items[nav].label);
        }
    }
    root
}

var previews: AgentOrchestrationScreen[24] = [AgentOrchestrationScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-orchestration:preview") {
        s = new("agent-orchestration");
    }
    s.render(ui)
}
