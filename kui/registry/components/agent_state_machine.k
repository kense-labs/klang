// AgentStateMachine — Finite-state machine diagram of an autonomous agent with pulses and rolling counts.
// 1:1 source-level, visual, layout, animation, and keyboard/interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_state_machine.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_state_machine;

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

const MAX_STATES: i64 = 32;
const MAX_TRANSITIONS: i64 = 48;
const MAX_TOOLS_PER_STATE: i64 = 8;
const MAX_EVENTS: i64 = 16;
const MAX_GEOM_PTS: i64 = 16;

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_state_machine:slot0",  "demo:agent_state_machine:slot1",
    "demo:agent_state_machine:slot2",  "demo:agent_state_machine:slot3",
    "demo:agent_state_machine:slot4",  "demo:agent_state_machine:slot5",
    "demo:agent_state_machine:slot6",  "demo:agent_state_machine:slot7",
    "demo:agent_state_machine:slot8",  "demo:agent_state_machine:slot9",
    "demo:agent_state_machine:slot10", "demo:agent_state_machine:slot11",
    "demo:agent_state_machine:slot12", "demo:agent_state_machine:slot13",
    "demo:agent_state_machine:slot14", "demo:agent_state_machine:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_state_machine.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "sm-card") }
fn stage_eid(base: u64) -> u64 { eid_key(base, "sm-stage") }
fn arrows_canvas_eid(base: u64) -> u64 { eid_key(base, "sm-arrows") }
fn loading_eid(base: u64) -> u64 { eid_key(base, "sm-loading") }
fn empty_eid(base: u64) -> u64 { eid_key(base, "sm-empty") }
fn tot_tx_eid(base: u64) -> u64 { eid_key(base, "sm-tot-tx") }
fn hdr_status_eid(base: u64) -> u64 { eid_key(base, "sm-hdr-badge") }
fn hdr_chk_eid(base: u64) -> u64 { eid_key(base, "sm-hdr-chk") }
fn hdr_st_eid(base: u64) -> u64 { eid_key(base, "sm-hdr-st") }
fn scrim_eid(base: u64) -> u64 { eid_key(base, "sm-scrim") }
fn state_dialog_eid(base: u64) -> u64 { eid_key(base, "sm-sdlg") }
fn tx_dialog_eid(base: u64) -> u64 { eid_key(base, "sm-tdlg") }
fn close_state_dlg_eid(base: u64) -> u64 { eid_key(base, "sm-close-sdlg") }
fn close_tx_dlg_eid(base: u64) -> u64 { eid_key(base, "sm-close-tdlg") }
fn reject_eid(base: u64) -> u64 { eid_key(base, "sm-w-rej") }
fn approve_eid(base: u64) -> u64 { eid_key(base, "sm-w-app") }
fn fire_tx_btn_eid(base: u64) -> u64 { eid_key(base, "sm-fire-tx") }
fn modal_pres_eid(base: u64) -> u64 { eid_key(base, "sm-modal-pres") }
fn modal_vtx_eid(base: u64) -> u64 { eid_key(base, "sm-modal-vtx") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "sm-toast") }

fn state_card_eid(base: u64, state_id: const u8[:]) -> u64 { eid_key(base, str("sm-st-", state_id)) }
fn state_op_eid(base: u64, state_id: const u8[:]) -> u64 { eid_key(base, str("sm-st-op-", state_id)) }
fn state_fchk_eid(base: u64, state_id: const u8[:]) -> u64 { eid_key(base, str("sm-fchk-", state_id)) }
fn state_dlg_fchk_eid(base: u64, state_id: const u8[:]) -> u64 { eid_key(base, str("sm-sdlg-fchk-", state_id)) }
fn state_exit_eid(base: u64, tx_id: const u8[:]) -> u64 { eid_key(base, str("sm-exit-", tx_id)) }
fn state_exit_cnt_eid(base: u64, tx_id: const u8[:]) -> u64 { eid_key(base, str("sm-ex-cnt-", tx_id)) }
fn tx_pill_eid(base: u64, tx_id: const u8[:]) -> u64 { eid_key(base, str("sm-cnt-", tx_id)) }
fn tx_rnum_eid(base: u64, tx_id: const u8[:]) -> u64 { eid_key(base, str("sm-rnum-", tx_id)) }
fn tx_vis_eid(base: u64, tx_id: const u8[:]) -> u64 { eid_key(base, str("sm-tx-vis-", tx_id)) }
fn tx_spt_eid(base: u64, tx_id: const u8[:]) -> u64 { eid_key(base, str("sm-tx-spt-", tx_id)) }
fn tx_dlg_cnt_eid(base: u64, tx_id: const u8[:]) -> u64 { eid_key(base, str("sm-tdlg-cnt-", tx_id)) }

// --- UTF-8 Safe Bounded Buffer & String Helpers ---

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

fn buf40(src: const u8[:]) -> u8[..40] {
    var out: u8[..40] = [];
    let n = utf8_clip(src, 40);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf56(src: const u8[:]) -> u8[..56] {
    var out: u8[..56] = [];
    let n = utf8_clip(src, 56);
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

// --- Public Types & Builders (1:1 Rust Parity with agent_state_machine.rs) ---

// Semantic kind of a `MachineState` inside `AgentStateMachine`.
enum MachineStateKind {
    Normal,
    Waiting,
    Error,
    Final,
}

fn state_badge_label(ui: const kui_ui::Ui&, kind: MachineStateKind, is_cur: bool) -> const u8[:] {
    match kind {
        Waiting => kui::tr(ui, "Needs approval", "等待批准"),
        Error => kui::tr(ui, "Error", "异常状态"),
        Final => if is_cur { kui::tr(ui, "Completed", "已完成") } else { kui::tr(ui, "Final state", "终止状态") },
        Normal => if is_cur { kui::tr(ui, "Current state", "当前状态") } else { kui::tr(ui, "Visited", "已访问") },
    }
}

// One state vertex in `AgentStateMachine`.
struct MachineState {
    id: u8[..40] = [],
    label: u8[..56] = [],
    kind: MachineStateKind = MachineStateKind.Normal,
    description: u8[..160] = [],
    has_color: bool = false,
    color: kgpui::Hsla = kgpui::Hsla { .. },
    tools: u8[..24][..8] = [],
    dwell_ms: i64 = 0,
    visits: i64 = 0,
    col: i64 = 0,
    row: i64 = 0,
}

fn state_new(id: const u8[:], label: const u8[:], col: i64, row: i64) -> MachineState {
    MachineState {
        id: buf40(id),
        label: buf56(label),
        kind: MachineStateKind.Normal,
        description: [],
        has_color: false,
        color: kgpui::transparent_black(),
        tools: [],
        dwell_ms: 0,
        visits: 0,
        col: max(0, col),
        row: max(0, row),
    }
}

fn state(id: const u8[:], label: const u8[:], col: i64, row: i64) -> MachineState {
    state_new(id, label, col, row)
}

fn with_kind(st: MachineState, kind: MachineStateKind) -> MachineState {
    var out = st;
    out.kind = kind;
    out
}

fn with_description(st: MachineState, description: const u8[:]) -> MachineState {
    var out = st;
    out.description = buf160(description);
    out
}

fn with_color(st: MachineState, color: kgpui::Hsla) -> MachineState {
    var out = st;
    out.has_color = true;
    out.color = color;
    out
}

fn with_color_hex(st: MachineState, hex: u32) -> MachineState {
    with_color(st, kui_ui::rgb(hex))
}

fn with_tools(st: MachineState, tools: const u8[:][:]) -> MachineState {
    var out = st;
    out.tools.resize(0);
    var idx: i64 = 0;
    while idx < tools.len && out.tools.len < MAX_TOOLS_PER_STATE {
        if tools[idx].len > 0 {
            out.tools.push(buf24(tools[idx]));
        }
        idx += 1;
    }
    out
}

fn with_tool(st: MachineState, tool: const u8[:]) -> MachineState {
    var out = st;
    if tool.len > 0 && out.tools.len < MAX_TOOLS_PER_STATE {
        out.tools.push(buf24(tool));
    }
    out
}

fn with_metrics(st: MachineState, dwell_ms: i64, visits: i64) -> MachineState {
    var out = st;
    out.dwell_ms = max(0, dwell_ms);
    out.visits = max(0, visits);
    out
}

// Directed transition edge between two states in `AgentStateMachine`.
struct MachineTransition {
    id: u8[..40] = [],
    from: u8[..40] = [],
    to: u8[..40] = [],
    label: u8[..56] = [],
    count: i64 = 0,
    detail: u8[..160] = [],
}

fn transition_new(
    id: const u8[:],
    from: const u8[:],
    to: const u8[:],
    label: const u8[:],
    count: i64,
) -> MachineTransition {
    MachineTransition {
        id: buf40(id),
        from: buf40(from),
        to: buf40(to),
        label: buf56(label),
        count: max(0, count),
        detail: [],
    }
}

fn transition(
    id: const u8[:],
    from: const u8[:],
    to: const u8[:],
    label: const u8[:],
    count: i64,
) -> MachineTransition {
    transition_new(id, from, to, label, count)
}

fn with_detail(tx: MachineTransition, detail: const u8[:]) -> MachineTransition {
    var out = tx;
    out.detail = buf160(detail);
    out
}

// Typed events emitted by `AgentStateMachine` (1:1 payloads with Rust).
enum AgentStateMachineEvent {
    StateSelected {
        state_id: u8[..40],
    },
    TransitionSelected {
        transition_id: u8[..40],
    },
    Transitioned {
        transition_id: u8[..40],
        from: u8[..40],
        to: u8[..40],
    },
    Approved {
        state_id: u8[..40],
        approved: bool,
    },
}

enum MachineInspect {
    None,
    State,
    Transition,
}

// --- Formatting, Localization & Provider Helpers (1:1 Rust Parity) ---

fn format_dwell_ms(ms_in: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let ms = max(0, ms_in);
    let secs = ms / 1000;
    if secs >= 60 {
        let mins = secs / 60;
        let rem = secs % 60;
        out.append(str(mins, "m "));
        if rem < 10 { out.push('0'); }
        out.append(str(rem, "s"));
    } else if ms >= 1000 {
        let tenths = (ms % 1000) / 100;
        if secs < 10 && tenths > 0 {
            out.append(str(secs, ".", tenths, "s"));
        } else {
            out.append(str(secs, "s"));
        }
    } else {
        out.append(str(ms, "ms"));
    }
    out
}

fn format_count(n_in: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let val = max(0, n_in);
    if val >= 10000 {
        out.append(str(val / 1000, "K"));
    } else if val >= 1000 {
        let hi = val / 1000;
        let lo = val % 1000;
        out.append(str(hi, ","));
        if lo < 100 { out.push('0'); }
        if lo < 10 { out.push('0'); }
        out.append(str(lo));
    } else {
        out.append(str(val));
    }
    out
}

fn infer_provider_key(model: const u8[:]) -> const u8[:] {
    if contains_ci_local(model, "claude")
        || contains_ci_local(model, "opus")
        || contains_ci_local(model, "sonnet")
        || contains_ci_local(model, "haiku")
        || contains_ci_local(model, "anthropic")
    {
        return "claude";
    }
    if contains_ci_local(model, "gemini") {
        return "gemini";
    }
    "openai"
}

fn provider_brand_mark(model: const u8[:]) -> kui::BrandMark {
    let key = infer_provider_key(model);
    if key == "claude" { return kui::BrandMark.Claude; }
    if key == "gemini" { return kui::BrandMark.Gemini; }
    let bm, has_bm = kui::infer_app_brand(model);
    if has_bm { return bm; }
    kui::BrandMark.OpenAi
}

fn tr_sm_state(ui: const kui_ui::Ui&, id: const u8[:], fallback: const u8[:]) -> const u8[:] {
    if id == "planning" { return kui::tr(ui, "Planning", "任务规划"); }
    if id == "calling-tool" { return kui::tr(ui, "Calling tool", "调用工具"); }
    if id == "reading-results" { return kui::tr(ui, "Reading results", "读取结果"); }
    if id == "writing-answer" { return kui::tr(ui, "Writing answer", "撰写回答"); }
    if id == "recalling" { return kui::tr(ui, "Recalling memory", "检索记忆"); }
    if id == "waiting" { return kui::tr(ui, "Waiting for you", "等待确认"); }
    if id == "testing" { return kui::tr(ui, "Running tests", "执行测试"); }
    if id == "done" { return kui::tr(ui, "Done", "已完成"); }
    if id == "delegating" { return kui::tr(ui, "Delegating", "委派子智能体"); }
    if id == "fixing-error" { return kui::tr(ui, "Fixing error", "修复异常"); }
    if id == "searching" { return kui::tr(ui, "Searching", "检索上下文"); }
    if id == "coding" { return kui::tr(ui, "Coding", "编写补丁"); }
    fallback
}

fn resolve_state_label(
    ui: const kui_ui::Ui&,
    custom_data: bool,
    st_id: const u8[:],
    st_label: const u8[:],
) -> const u8[:] {
    if custom_data { return st_label; }
    tr_sm_state(ui, st_id, st_label)
}

// --- Lookup Helpers ---

fn find_state_idx(states: const MachineState[:], target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < states.len {
        if bytes_eq(states[idx].id, target_id) { return idx; }
        idx += 1;
    }
    -1
}

fn find_transition_idx(transitions: const MachineTransition[:], target_id: const u8[:]) -> i64 {
    if target_id.len == 0 { return -1; }
    var idx: i64 = 0;
    while idx < transitions.len {
        if bytes_eq(transitions[idx].id, target_id) { return idx; }
        idx += 1;
    }
    -1
}

// --- Default 10-State, 15-Transition Canonical State Machine (1:1 Rust Parity) ---

fn default_machine_states() -> MachineState[..32] {
    var out: MachineState[..32] = [];
    let t_linear: (const u8[:])[1] = ["Linear"];
    let t_gh_not: (const u8[:])[2] = ["GitHub", "Notion"];
    let t_github: (const u8[:])[1] = ["GitHub"];
    let t_notion: (const u8[:])[1] = ["Notion"];
    let t_slack: (const u8[:])[1] = ["Slack"];
    let t_lin_gh: (const u8[:])[2] = ["Linear", "GitHub"];

    // Row 0: Primary reasoning & tool spine
    out.push(
        state_new("planning", "Planning", 0, 0)
            .with_color_hex(0x8b5cf6)
            .with_tools(t_linear)
            .with_metrics(4200, 2)
            .with_description(
                "Decomposes the prompt into concrete tool queries, memory lookups, and verification steps.",
            ),
    );
    out.push(
        state_new("calling-tool", "Calling tool", 1, 0)
            .with_color_hex(0x0ea5e9)
            .with_tools(t_gh_not)
            .with_metrics(6400, 3)
            .with_description(
                "Executes typed MCP and repository calls with automatic backoff on rate limits.",
            ),
    );
    out.push(
        state_new("reading-results", "Reading results", 2, 0)
            .with_color_hex(0x3b82f6)
            .with_tools(t_github)
            .with_metrics(5100, 3)
            .with_description(
                "Parses structured tool payloads, diffs candidate edits, and checks citations.",
            ),
    );
    out.push(
        state_new("writing-answer", "Writing answer", 3, 0)
            .with_color_hex(0x6366f1)
            .with_metrics(8900, 1)
            .with_description(
                "Synthesizes the final grounded response with inline diff summaries and next steps.",
            ),
    );

    // Row 1: Memory, human approval gate, verification, and terminal state
    out.push(
        state_new("recalling", "Recalling memory", 0, 1)
            .with_color_hex(0x06b6d4)
            .with_tools(t_notion)
            .with_metrics(1800, 1)
            .with_description(
                "Retrieves workspace conventions, prior incident notes, and user preferences.",
            ),
    );
    out.push(
        state_new("waiting", "Waiting for you", 1, 1)
            .with_kind(MachineStateKind.Waiting)
            .with_tools(t_slack)
            .with_metrics(0, 0)
            .with_description(
                "Pauses before destructive schema migrations or external pushes so a human can approve.",
            ),
    );
    out.push(
        state_new("testing", "Running tests", 2, 1)
            .with_color_hex(0x14b8a6)
            .with_tools(t_github)
            .with_metrics(7800, 2)
            .with_description(
                "Runs unit, integration, and type-check suites against the candidate patch.",
            ),
    );
    out.push(
        state_new("done", "Done", 3, 1)
            .with_kind(MachineStateKind.Final)
            .with_metrics(0, 0)
            .with_description("All checks passed and final answer delivered to the thread."),
    );

    // Row 2: Sub-agent delegation & automated error recovery
    out.push(
        state_new("delegating", "Delegating", 1, 2)
            .with_color_hex(0xa855f7)
            .with_tools(t_lin_gh)
            .with_metrics(5400, 1)
            .with_description(
                "Spawns a specialist sub-agent for isolated benchmark or migration verification.",
            ),
    );
    out.push(
        state_new("fixing-error", "Fixing error", 2, 2)
            .with_kind(MachineStateKind.Error)
            .with_tools(t_github)
            .with_metrics(3200, 1)
            .with_description(
                "Inspects failing assertion tracebacks and patches edge-case regressions before re-testing.",
            ),
    );
    out
}

fn default_machine_transitions() -> MachineTransition[..48] {
    var out: MachineTransition[..48] = [];
    out.push(
        transition_new("t-plan-call", "planning", "calling-tool", "invoke tool", 2)
            .with_detail("Moves from plan synthesis into external tool execution."),
    );
    out.push(
        transition_new("t-plan-recall", "planning", "recalling", "check memory", 1)
            .with_detail("Looks up prior workspace rules before issuing external queries."),
    );
    out.push(
        transition_new("t-recall-call", "recalling", "calling-tool", "context loaded", 1)
            .with_detail("Applies recalled workspace constraints to tool parameters."),
    );
    out.push(
        transition_new("t-recall-delegate", "recalling", "delegating", "parallelize", 1)
            .with_detail("Hands off isolated verification scope to a specialist sub-agent."),
    );
    out.push(
        transition_new("t-call-retry", "calling-tool", "calling-tool", "timeout, retry", 1)
            .with_detail("Retries transient 429/504 tool response with exponential backoff."),
    );
    out.push(
        transition_new("t-call-wait", "calling-tool", "waiting", "needs approval", 0)
            .with_detail("Production write detected; pauses for explicit human sign-off."),
    );
    out.push(
        transition_new("t-call-read", "calling-tool", "reading-results", "payload ready", 3)
            .with_detail("Streams structured tool output into the context window."),
    );
    out.push(
        transition_new("t-read-write", "reading-results", "writing-answer", "ready to reply", 1)
            .with_detail("Context is complete; begins drafting the grounded final answer."),
    );
    out.push(
        transition_new("t-read-test", "reading-results", "testing", "verify patch", 1)
            .with_detail("Triggers automated test suite on candidate code changes."),
    );
    out.push(
        transition_new("t-wait-test", "waiting", "testing", "approved", 0)
            .with_detail("Operator approved gated action; proceeds into verification."),
    );
    out.push(
        transition_new("t-delegate-test", "delegating", "testing", "sub-agent done", 1)
            .with_detail("Specialist sub-agent returned patch; runs full test suite."),
    );
    out.push(
        transition_new("t-test-fix", "testing", "fixing-error", "assertion failed", 1)
            .with_detail("Edge-case test failed; enters targeted repair branch."),
    );
    out.push(
        transition_new("t-fix-test", "fixing-error", "testing", "re-run suite", 1)
            .with_detail("Applies fix and re-runs affected test targets."),
    );
    out.push(
        transition_new("t-test-done", "testing", "done", "all green", 0)
            .with_detail("Every suite passed with zero warnings; completes run."),
    );
    out.push(
        transition_new("t-write-done", "writing-answer", "done", "delivered", 0)
            .with_detail("Final answer streamed and persisted to conversation."),
    );
    out
}

fn default_state_machine() -> MachineState[..32], MachineTransition[..48] {
    return default_machine_states(), default_machine_transitions();
}

// --- Main AgentStateMachine State Struct ---

struct AgentStateMachine {
    id_buf: u8[..40] = [],
    agent_name: u8[..48] = [],
    agent_model: u8[..48] = [],
    states: MachineState[..32] = [],
    transitions: MachineTransition[..48] = [],
    current: u8[..40] = [],
    custom_data: bool = false,
    entered_current_at: f64 = 0.0,
    hovered_state_id: u8[..40] = [],
    hovered_tx_id: u8[..40] = [],
    inspect_kind: MachineInspect = MachineInspect.None,
    inspect_id: u8[..40] = [],
    last_inspect_kind: MachineInspect = MachineInspect.None,
    last_inspect_id: u8[..40] = [],
    has_pulse: bool = false,
    pulse_tx_id: u8[..40] = [],
    pulse_started: f64 = -10.0,
    pulse_duration: f32 = 0.85,
    demo_step: i64 = 0,
    toast_kind: i64 = 0, // 0=none, 1=approved, 2=rejected
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    loading: bool = false,
    empty: bool = false,
    boot_secs: f64 = 0.0,
    measured_width: f32 = 806.0,
    event_log: AgentStateMachineEvent[..16] = [],
}

fn id_str(sm: const AgentStateMachine&) -> const u8[:] {
    if sm.id_buf.len > 0 { return sm.id_buf; }
    "atlas-sm"
}

fn push_event(sm: AgentStateMachine&, ev: AgentStateMachineEvent) {
    if sm.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < sm.event_log.len {
            sm.event_log[idx] = sm.event_log[idx + 1];
            idx += 1;
        }
        sm.event_log.resize(MAX_EVENTS - 1);
    }
    sm.event_log.push(ev);
}

// --- Public Constructor, Builders & Domain Methods (1:1 Rust Parity) ---

// Create a live `AgentStateMachine` for "Atlas" (`Claude Opus 5.5`) across 10 canonical states.
fn new(id: const u8[:] = "atlas-sm") -> AgentStateMachine {
    let clean_id = if id.len > 0 { id } else { "atlas-sm" };
    let now = kui_ui::now_secs();
    let states, transitions = default_state_machine();
    AgentStateMachine {
        id_buf: buf40(clean_id),
        agent_name: buf48("Atlas"),
        agent_model: buf48("Claude Opus 5.5"),
        states: states,
        transitions: transitions,
        current: buf40("reading-results"),
        custom_data: false,
        entered_current_at: now,
        hovered_state_id: [],
        hovered_tx_id: [],
        inspect_kind: MachineInspect.None,
        inspect_id: [],
        last_inspect_kind: MachineInspect.None,
        last_inspect_id: [],
        has_pulse: true,
        pulse_tx_id: buf40("t-call-read"),
        pulse_started: now,
        pulse_duration: 0.85,
        demo_step: 0,
        toast_kind: 0,
        toast_timer: kui::ProToastTimer {},
        loading: false,
        empty: false,
        boot_secs: now,
        measured_width: 806.0,
        event_log: [],
    }
}

fn with_agent(sm: AgentStateMachine, name: const u8[:], model: const u8[:]) -> AgentStateMachine {
    var out = sm;
    out.agent_name = buf48(name);
    out.agent_model = buf48(model);
    out
}

fn with_states(sm: AgentStateMachine, states: const MachineState[:]) -> AgentStateMachine {
    var out = sm;
    out.custom_data = true;
    out.states.resize(0);
    if states.len == 0 {
        out.empty = true;
    } else {
        let n = min(states.len, MAX_STATES);
        var idx: i64 = 0;
        while idx < n {
            out.states.push(states[idx]);
            idx += 1;
        }
        if find_state_idx(out.states, out.current) < 0 {
            out.current = out.states[0].id;
        }
    }
    out.has_pulse = false;
    out.pulse_tx_id.resize(0);
    out
}

fn with_transitions(sm: AgentStateMachine, transitions: const MachineTransition[:]) -> AgentStateMachine {
    var out = sm;
    out.custom_data = true;
    out.transitions.resize(0);
    let n = min(transitions.len, MAX_TRANSITIONS);
    var idx: i64 = 0;
    while idx < n {
        out.transitions.push(transitions[idx]);
        idx += 1;
    }
    out.has_pulse = false;
    out.pulse_tx_id.resize(0);
    out
}

fn with_current(sm: AgentStateMachine, state_id: const u8[:]) -> AgentStateMachine {
    var out = sm;
    if find_state_idx(out.states, state_id) >= 0 {
        out.current = buf40(state_id);
    }
    out
}

fn with_loading(sm: AgentStateMachine, loading: bool) -> AgentStateMachine {
    var out = sm;
    out.loading = loading;
    out
}

fn with_empty(sm: AgentStateMachine, empty: bool) -> AgentStateMachine {
    var out = sm;
    out.empty = empty;
    out
}

fn current_state_id(sm: const AgentStateMachine&) -> const u8[:] {
    sm.current
}

fn total_transitions(sm: const AgentStateMachine&) -> i64 {
    var sum: i64 = 0;
    var idx: i64 = 0;
    while idx < sm.transitions.len {
        sum += sm.transitions[idx].count;
        idx += 1;
    }
    sum
}

fn set_loading(sm: AgentStateMachine&, loading: bool) {
    sm.loading = loading;
}

fn is_loading(sm: const AgentStateMachine&) -> bool {
    sm.loading
}

fn set_empty(sm: AgentStateMachine&, empty: bool) {
    sm.empty = empty;
}

fn is_empty(sm: const AgentStateMachine&) -> bool {
    sm.empty || sm.states.len == 0
}

fn events(sm: const AgentStateMachine&) -> const AgentStateMachineEvent[:] {
    sm.event_log
}

fn clear_events(sm: AgentStateMachine&) {
    sm.event_log.resize(0);
}

// Traverse a specific transition by `transition_id`, rolling up counts/visits/dwell and animating a pulse.
fn fire_transition(sm: AgentStateMachine&, transition_id: const u8[:], reduced: bool = false) {
    let tid = buf40(transition_id);
    let tx_idx = find_transition_idx(sm.transitions, tid);
    if tx_idx < 0 { return; }

    let now = kui_ui::now_secs();
    let raw_ms = ((now - sm.entered_current_at) * 1000.0) as i64;
    let added_ms = max(0, min(raw_ms, 30000));

    let from_id = sm.transitions[tx_idx].from;
    let to_id = sm.transitions[tx_idx].to;
    sm.transitions[tx_idx].count += 1;

    let prev_idx = find_state_idx(sm.states, from_id);
    if prev_idx >= 0 {
        sm.states[prev_idx].dwell_ms += added_ms;
    }
    let next_idx = find_state_idx(sm.states, to_id);
    if next_idx >= 0 {
        sm.states[next_idx].visits += 1;
        sm.states[next_idx].dwell_ms += 1200;
    }

    sm.current = to_id;
    sm.entered_current_at = now;
    if !(reduced || kui::disabled_motion()) {
        sm.has_pulse = true;
        sm.pulse_tx_id = tid;
        sm.pulse_started = now;
        sm.pulse_duration = 0.78;
    } else {
        sm.has_pulse = false;
        sm.pulse_tx_id.resize(0);
    }

    push_event(sm, AgentStateMachineEvent.Transitioned {
        transition_id: tid,
        from: from_id,
        to: to_id,
    });
}

// Step the state machine along its next demonstration transition (14-step canonical script, never clobbers custom data).
fn step_demo_transition(sm: AgentStateMachine&, reduced: bool = false) {
    let script: (const u8[:])[14] = [
        "t-read-test",
        "t-test-fix",
        "t-fix-test",
        "t-test-done",
        "t-plan-recall",
        "t-recall-delegate",
        "t-delegate-test",
        "t-plan-call",
        "t-call-retry",
        "t-call-wait",
        "t-wait-test",
        "t-call-read",
        "t-read-write",
        "t-write-done",
    ];
    if bytes_eq(sm.current, "done") && !sm.custom_data {
        let states, transitions = default_state_machine();
        sm.states = states;
        sm.transitions = transitions;
        sm.current = buf40("planning");
        sm.entered_current_at = kui_ui::now_secs();
        sm.demo_step = 4;
        sm.has_pulse = false;
        sm.pulse_tx_id.resize(0);
        return;
    }

    var found = false;
    var candidate: u8[..40] = [];
    let start = if sm.demo_step >= 0 { sm.demo_step % 14 } else { 0 };
    var offset: i64 = 0;
    while offset < 14 {
        let s_idx = (start + offset) % 14;
        let tid = script[s_idx];
        var ti: i64 = 0;
        while ti < sm.transitions.len {
            if bytes_eq(sm.transitions[ti].id, tid) && bytes_eq(sm.transitions[ti].from, sm.current) {
                candidate = sm.transitions[ti].id;
                found = true;
                break;
            }
            ti += 1;
        }
        if found { break; }
        offset += 1;
    }
    if !found {
        var ti: i64 = 0;
        while ti < sm.transitions.len {
            if bytes_eq(sm.transitions[ti].from, sm.current) {
                candidate = sm.transitions[ti].id;
                found = true;
                break;
            }
            ti += 1;
        }
    }

    sm.demo_step += 1;
    if found {
        sm.fire_transition(candidate, reduced);
    }
}

// Approve or reject a `Waiting` state gate and transition onward.
fn resolve_waiting_state(sm: AgentStateMachine&, approved: bool, reduced: bool = false) {
    let waiting_id = sm.current;
    sm.inspect_kind = MachineInspect.None;
    sm.inspect_id.resize(0);
    let now = kui_ui::now_secs();

    if approved {
        var found_tx = false;
        var out_tx_id: u8[..40] = [];
        var ti: i64 = 0;
        while ti < sm.transitions.len {
            if bytes_eq(sm.transitions[ti].from, waiting_id) {
                out_tx_id = sm.transitions[ti].id;
                found_tx = true;
                break;
            }
            ti += 1;
        }
        if found_tx {
            sm.fire_transition(out_tx_id, reduced);
        }
        sm.toast_kind = 1;
        sm.toast_timer = kui::ProToastTimer {
            started: now,
            paused: 0.0,
            hover_start: -1.0,
        };
    } else {
        if sm.states.len > 0 {
            sm.current = sm.states[0].id;
            sm.entered_current_at = now;
        }
        sm.has_pulse = false;
        sm.pulse_tx_id.resize(0);
        sm.toast_kind = 2;
        sm.toast_timer = kui::ProToastTimer {
            started: now,
            paused: 0.0,
            hover_start: -1.0,
        };
    }

    push_event(sm, AgentStateMachineEvent.Approved {
        state_id: waiting_id,
        approved: approved,
    });
}

// --- Exact Transition Geometry, Arrowhead & 10-Step Comet Pulse (1:1 Rust Parity) ---

struct StateRect {
    x: f32 = 0.0,
    y: f32 = 0.0,
    w: f32 = 0.0,
    h: f32 = 0.0,
}

struct TxGeom {
    tx_idx: i64 = 0,
    pts: kgpui::Point[..16] = [],
    dir_x: f32 = 1.0,
    dir_y: f32 = 0.0,
    pill_x: f32 = 0.0,
    pill_y: f32 = 0.0,
}

fn has_same_row_backward_transition(
    states: const MachineState[:],
    transitions: const MachineTransition[:],
) -> bool {
    var ti: i64 = 0;
    while ti < transitions.len {
        let i0 = find_state_idx(states, transitions[ti].from);
        let i1 = find_state_idx(states, transitions[ti].to);
        if i0 >= 0 && i1 >= 0 {
            if states[i0].row == states[i1].row && states[i1].col < states[i0].col {
                return true;
            }
        }
        ti += 1;
    }
    false
}

// Compute polyline, arrowhead unit direction, and count pill center for:
//   1) self-retry top loop
//   2) same-row forward right (`x1 > x0`)
//   3) same-row backward loop underneath (`x1 < x0`)
//   4) downward vertical / elbow (`y1 > y0`)
//   5) upward vertical / elbow (`y1 < y0`)
fn compute_transition_geometry(
    r0: StateRect,
    r1: StateRect,
    spine_bottom: f32,
    idx: i64,
) -> TxGeom {
    var g = TxGeom { tx_idx: idx };
    let x0 = r0.x;
    let y0 = r0.y;
    let w0 = r0.w;
    let h0 = r0.h;
    let x1 = r1.x;
    let y1 = r1.y;
    let w1 = r1.w;
    let h1 = r1.h;

    // 1) Self-retry loop on top of the state card
    if abs(x0 - x1) < 1.0 && abs(y0 - y1) < 1.0 {
        let right_x = x0 + w0 * 0.68;
        let left_x = x0 + w0 * 0.32;
        let top_y = max(8.0, y0 - 26.0);
        g.pts.push(kui_ui::point(right_x, y0));
        g.pts.push(kui_ui::point(right_x, top_y + 5.0));
        g.pts.push(kui_ui::point(right_x - 5.0, top_y));
        g.pts.push(kui_ui::point(left_x + 5.0, top_y));
        g.pts.push(kui_ui::point(left_x, top_y + 5.0));
        g.pts.push(kui_ui::point(left_x, y0 - 2.0));
        g.dir_x = 0.0;
        g.dir_y = 1.0;
        g.pill_x = (left_x + right_x) * 0.5;
        g.pill_y = top_y;
        return g;
    }

    // 2) Same row forward arrow right (`x1 > x0`)
    if abs(y0 - y1) < 2.0 && x1 > x0 {
        let sy = y0 + h0 * 0.5;
        let sx = x0 + w0;
        let ex = x1 - 2.0;
        var k: i64 = 0;
        while k <= 12 {
            let t = (k as f32) / 12.0;
            g.pts.push(kui_ui::point(sx + (ex - sx) * t, sy));
            k += 1;
        }
        g.dir_x = 1.0;
        g.dir_y = 0.0;
        g.pill_x = (sx + ex) * 0.5;
        g.pill_y = sy;
        return g;
    }

    // 3) Same row backward loop underneath (`x1 < x0`)
    if abs(y0 - y1) < 2.0 && x1 < x0 {
        let start_x = x0 + w0 * 0.36;
        let end_x = x1 + w1 * 0.64;
        let lane_offset: f32 = 24.0 + (idx % 2) * 14.0;
        let base_bottom = max(spine_bottom, y0 + h0);
        let under_y = base_bottom + lane_offset;
        g.pts.push(kui_ui::point(start_x, y0 + h0));
        g.pts.push(kui_ui::point(start_x, under_y - 5.0));
        g.pts.push(kui_ui::point(start_x - 5.0, under_y));
        g.pts.push(kui_ui::point(end_x + 5.0, under_y));
        g.pts.push(kui_ui::point(end_x, under_y - 5.0));
        g.pts.push(kui_ui::point(end_x, y1 + h1 + 2.0));
        g.dir_x = 0.0;
        g.dir_y = -1.0;
        g.pill_x = (start_x + end_x) * 0.5;
        g.pill_y = under_y;
        return g;
    }

    // 4) Downward vertical or elbow transition (`y1 > y0`)
    if y1 > y0 {
        let sy = y0 + h0;
        if abs(x0 - x1) < 2.0 {
            let lane_frac: f32 = if y0 > 80.0 { 0.36 } else { 0.52 };
            let sx = x0 + w0 * lane_frac;
            let ey = y1 - 2.0;
            g.pts.push(kui_ui::point(sx, sy));
            g.pts.push(kui_ui::point(sx, (sy + ey) * 0.5));
            g.pts.push(kui_ui::point(sx, ey));
            g.dir_x = 0.0;
            g.dir_y = 1.0;
            g.pill_x = sx;
            g.pill_y = (sy + ey) * 0.5;
            return g;
        }
        let sx = x0 + w0 * 0.5;
        let ey = y1 + h1 * 0.5;
        if x1 > x0 {
            let ex = x1 - 2.0;
            g.pts.push(kui_ui::point(sx, sy));
            g.pts.push(kui_ui::point(sx, ey - 6.0));
            g.pts.push(kui_ui::point(sx + 6.0, ey));
            g.pts.push(kui_ui::point(ex, ey));
            g.dir_x = 1.0;
            g.dir_y = 0.0;
            g.pill_x = (sx + ex) * 0.5;
            g.pill_y = ey;
            return g;
        }
        let ex = x1 + w1 + 2.0;
        g.pts.push(kui_ui::point(sx, sy));
        g.pts.push(kui_ui::point(sx, ey - 6.0));
        g.pts.push(kui_ui::point(sx - 6.0, ey));
        g.pts.push(kui_ui::point(ex, ey));
        g.dir_x = -1.0;
        g.dir_y = 0.0;
        g.pill_x = (sx + ex) * 0.5;
        g.pill_y = ey;
        return g;
    }

    // 5) Upward return transition from lower row (`y1 < y0`)
    if abs(x0 - x1) < 2.0 {
        let sx = x0 + w0 * 0.68;
        let sy = y0;
        let ey = y1 + h1 + 2.0;
        g.pts.push(kui_ui::point(sx, sy));
        g.pts.push(kui_ui::point(sx, (sy + ey) * 0.5));
        g.pts.push(kui_ui::point(sx, ey));
        g.dir_x = 0.0;
        g.dir_y = -1.0;
        g.pill_x = sx;
        g.pill_y = (sy + ey) * 0.5;
        return g;
    }
    let sx = x0 + w0;
    let sy = y0 + h0 * 0.5;
    let ex = x1 + w1 * 0.28;
    let ey = y1 + h1 + 2.0;
    g.pts.push(kui_ui::point(sx, sy));
    g.pts.push(kui_ui::point(ex - 6.0, sy));
    g.pts.push(kui_ui::point(ex, sy - 6.0));
    g.pts.push(kui_ui::point(ex, ey));
    g.dir_x = 0.0;
    g.dir_y = -1.0;
    g.pill_x = (sx + ex) * 0.5;
    g.pill_y = sy;
    g
}

fn paint_arrowhead(
    dl: kui_ui::DrawList&,
    tip_x: f32,
    tip_y: f32,
    dir_x: f32,
    dir_y: f32,
    size_px: f32,
    col: kgpui::Hsla,
) {
    let len = max(0.0001, sqrt(dir_x * dir_x + dir_y * dir_y));
    let ux = dir_x / len;
    let uy = dir_y / len;
    let nx = -uy;
    let ny = ux;
    let bx = tip_x - ux * size_px * 1.25;
    let by = tip_y - uy * size_px * 1.25;
    let hw = size_px * 0.78;

    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(tip_x, tip_y));
    pb.line_to(kui_ui::point(bx + nx * hw, by + ny * hw));
    pb.line_to(kui_ui::point(bx - nx * hw, by - ny * hw));
    pb.close();
    pb.fill_into(dl, col);
}

fn sample_arc_point(
    pts: const kgpui::Point[:],
    dists: const f32[:],
    total: f32,
    s_in: f32,
) -> kgpui::Point {
    if pts.len == 0 { return kui_ui::point(0.0, 0.0); }
    if pts.len < 2 { return pts[0]; }
    let s = kui_ui::clampf(s_in, 0.0, total);
    var seg_idx: i64 = 0;
    while seg_idx + 1 < pts.len - 1 && dists[seg_idx + 1] < s {
        seg_idx += 1;
    }
    let seg_len = max(0.0001, dists[seg_idx + 1] - dists[seg_idx]);
    let frac = kui_ui::clamp01((s - dists[seg_idx]) / seg_len);
    kui_ui::point(
        pts[seg_idx].x + (pts[seg_idx + 1].x - pts[seg_idx].x) * frac,
        pts[seg_idx].y + (pts[seg_idx + 1].y - pts[seg_idx].y) * frac,
    )
}

// 10-step tapered arc-length comet tail + 6.4px glowing dot head (1:1 port of Rust `paint_tx_pulse`).
fn paint_tx_pulse(
    dl: kui_ui::DrawList&,
    pts: const kgpui::Point[:],
    u: f32,
    color: kgpui::Hsla,
) {
    if pts.len < 2 { return; }
    var dists: f32[..16] = [];
    dists.push(0.0);
    var total: f32 = 0.0;
    var wi: i64 = 0;
    while wi + 1 < pts.len && dists.len < MAX_GEOM_PTS {
        let dx = pts[wi + 1].x - pts[wi].x;
        let dy = pts[wi + 1].y - pts[wi].y;
        total += sqrt(dx * dx + dy * dy);
        dists.push(total);
        wi += 1;
    }
    if total < 1.0 { return; }

    let head_s = kui_ui::clamp01(u) * total;
    let tail_len = kui_ui::clampf(total * 0.32, 12.0, 38.0);
    let steps_f: f32 = 10.0;
    let steps: i64 = 10;
    var k: i64 = 0;
    while k < steps {
        let s0 = head_s - tail_len * ((k + 1) / steps_f);
        let s1 = head_s - tail_len * (k / steps_f);
        if s1 > 0.0 {
            let alpha = 1.0 - (k / steps_f);
            let p0 = sample_arc_point(pts, dists, total, max(0.0, s0));
            let p1 = sample_arc_point(pts, dists, total, s1);
            var seg = kui_ui::PathBuilder { .. };
            seg.move_to(p0);
            seg.line_to(p1);
            seg.stroke_into(dl, 2.4 + 0.8 * alpha, color.opacity(alpha * alpha), true);
        }
        k += 1;
    }

    let hp = sample_arc_point(pts, dists, total, head_s);
    var dot = kui_ui::PathBuilder { .. };
    dot.add_circle(hp.x, hp.y, 3.2, 14);
    dot.fill_into(dl, color);
}

// --- Elevation, Rolling Count, Tactile Control & State Mark Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn build_rolling_count_el(
    ui: kui_ui::Ui&,
    eid: u64,
    value: i64,
    suffix: const u8[:],
    fs: f32,
    medium: bool,
    col: kgpui::Hsla,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, eid, value);
    let disp = max(0, round(shown) as i64);
    let txt = str(format_count(disp), suffix);
    var el = kui_ui::text_el(ui, txt)
        .text_size(fs)
        .text_color(col)
        .whitespace_nowrap();
    if medium { el = el.font_medium(); }
    if abs(dy) > 0.01 {
        el = el.relative().top(dy);
    }
    el
}

fn build_tactile_el(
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
    full_width: bool = false,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), is_sel, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .justify_center()
        .child(content);
    if full_width { inner = inner.w_full(); }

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
        .justify_center()
        .child(inner);
    if full_width { btn = btn.w_full(); }
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_pro_small_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    primary: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let bg_rest = if primary { p.primary } else { p.card };
    let bg_hov = if primary {
        kui::pro_mix_color(p.primary, p.on_primary, 0.12)
    } else {
        p.chip_hover
    };
    let fg_c = if primary { p.on_primary } else { p.ink };
    let bdr_c = if primary { kgpui::transparent_black() } else { p.line_strong };

    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let face_bg = kui::pro_mix_color(bg_rest, bg_hov, hov);
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var content = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        content = content.child(kui::pro_icon(ui, icon, 13.0, fg_c).flex_none());
    }
    content = content.child(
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
        .px_pad(9.0)
        .rounded(7.0)
        .bg(face_bg)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(content);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    btn
}

fn build_pro_close_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let face_bg = kui::pro_mix_color(kgpui::transparent_black(), p.hover, hov);
    let fg = kui::pro_mix_color(p.muted, p.ink, hov * 0.75);
    let dy: f32 = if rm { 0.0 } else { 0.4 * prs };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .tab_index(0)
        .size(24.0)
        .rounded(7.0)
        .bg(face_bg)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::div(ui)
                .relative()
                .top(dy)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, fg)),
        )
}

fn render_state_mark(
    ui: kui_ui::Ui&,
    chk_eid: u64,
    st: const MachineState&,
    is_cur: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    match st.kind {
        Final => {
            if is_cur || st.visits > 0 {
                return kui::pro_check_draw(ui, chk_eid, true, 14.0, false, p.green);
            }
            // Bullseye concentric target mark when unreached
            kui_ui::div(ui)
                .size(13.0)
                .flex_none()
                .rounded_full()
                .border_2()
                .border_color(p.muted)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::div(ui).size(5.0).rounded_full().bg(p.muted))
        },
        Waiting => kui_ui::div(ui).size(10.0).flex_none().rounded_full().bg(p.amber),
        Error => kui_ui::div(ui).size(10.0).flex_none().rounded_full().bg(p.red),
        Normal => {
            let col = if st.has_color { st.color } else { p.blue };
            kui_ui::div(ui).size(9.0).flex_none().rounded_full().bg(col)
        },
    }
}

fn metric_pair(ui: kui_ui::Ui&, label: const u8[:], value: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .flex_col()
        .gap(2.0)
        .child(kui_ui::text_el(ui, label).text_size(11.0).text_color(p.muted))
        .child(kui_ui::text_el(ui, value).text_size(13.0).font_medium().text_color(p.ink))
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe: slices + while loops, never local `e`) ---

fn build_loading_card(
    ui: kui_ui::Ui&,
    base: u64,
    aria: const u8[:],
    inner_w: f32,
    boot_secs: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let elapsed_ms = max(0.0, (kui_ui::now_secs() - boot_secs) as f32) * 1000.0;
    let phase = fract(elapsed_ms / 1200.0);
    if !rm {
        ui.request_animation_frame();
    }
    let left_w = min(180.0, max(96.0, inner_w * 0.44));
    let right_w = min(160.0, max(88.0, inner_w * 0.40));
    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(aria)
        .busy(true)
        .w_full()
        .max_w(940.0)
        .p(20.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .gap(20.0)
        .child(
            kui_ui::div(ui)
                .id_u64(loading_eid(base))
                .w_full()
                .flex_row()
                .flex_wrap()
                .justify_between()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, left_w, 20.0, 6.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, right_w, 20.0, 6.0, phase)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 740.0, 260.0, 10.0, phase).w_full());

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn build_empty_card(
    ui: kui_ui::Ui&,
    base: u64,
    aria: const u8[:],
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
                .child(kui::pro_icon(ui, kui::ProIcon.GitBranch, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No states defined", "未定义状态节点"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Provide states and transitions to inspect dwell times, retry loops, and live state changes.",
                    "定义状态节点与迁移条件后，即可实时查看状态驻留耗时、重试环路与跳转脉冲。",
                ),
            )
            .max_w(340.0)
            .text_size(13.0)
            .line_height(19.0)
            .text_color(p.muted)
            .text_center(),
        );

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(aria)
        .w_full()
        .max_w(940.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(empty_box);

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

fn paint_arrows_and_pulses(
    states: const MachineState[:],
    transitions: const MachineTransition[:],
    rects: const StateRect[:],
    geoms: const TxGeom[:],
    tx_vis: const f32[:],
    tx_spot: const f32[:],
    has_pulse_u: bool,
    pulse_tx_id: const u8[:],
    pulse_u: f32,
    p: kui::ProPalette,
    dl: kui_ui::DrawList&,
) {
    // Start dot -> first state entry arrow
    if states.len > 0 && rects.len > 0 {
        let fx = rects[0].x;
        let fy = rects[0].y;
        let fh = rects[0].h;
        let sy = fy + fh * 0.5;
        let sx0 = max(6.0, fx - 22.0);
        let sx1 = fx - 2.0;

        var dot_pb = kui_ui::PathBuilder { .. };
        dot_pb.add_circle(sx0, sy, 4.5, 14);
        dot_pb.fill_into(dl, p.ink.opacity(0.75));

        var line_pb = kui_ui::PathBuilder { .. };
        line_pb.move_to(kui_ui::point(sx0 + 4.5, sy));
        line_pb.line_to(kui_ui::point(sx1, sy));
        line_pb.stroke_into(dl, 1.5, p.ink.opacity(0.55), true);

        paint_arrowhead(dl, sx1, sy, 1.0, 0.0, 5.0, p.ink.opacity(0.70));
    }

    var gi: i64 = 0;
    while gi < geoms.len {
        let g = geoms[gi];
        let ti = g.tx_idx;
        if g.pts.len >= 2 && ti >= 0 && ti < transitions.len {
            let tx = transitions[ti];
            let vis = if gi < tx_vis.len { tx_vis[gi] } else { 1.0 };
            let spot = if gi < tx_spot.len { tx_spot[gi] } else { 0.0 };
            let is_pulsing = has_pulse_u && bytes_eq(pulse_tx_id, tx.id);

            let rest_col = if tx.count > 0 {
                p.ink.opacity((if p.dark { 0.42 } else { 0.34 }) * vis)
            } else {
                p.line_strong.opacity(0.85 * vis)
            };
            let base_col = if is_pulsing {
                p.blue.opacity(0.85)
            } else {
                kui::pro_mix_color(rest_col, p.blue.opacity(0.82), spot * 0.72)
            };
            let stroke_w: f32 = if is_pulsing { 1.9 } else { 1.4 + 0.45 * spot };

            var pb = kui_ui::PathBuilder { .. };
            var pi: i64 = 0;
            while pi < g.pts.len {
                if pi == 0 {
                    pb.move_to(g.pts[pi]);
                } else {
                    pb.line_to(g.pts[pi]);
                }
                pi += 1;
            }
            pb.stroke_into(dl, stroke_w, base_col, true);

            let last_pt = g.pts[g.pts.len - 1];
            paint_arrowhead(dl, last_pt.x, last_pt.y, g.dir_x, g.dir_y, 5.0, base_col);

            if is_pulsing {
                paint_tx_pulse(dl, g.pts, pulse_u, p.blue);
            }
        }
        gi += 1;
    }
}

fn build_mini_tools_strip(
    ui: kui_ui::Ui&,
    st: const MachineState&,
    sw: f32,
) -> kui_ui::El {
    var strip = kui_ui::div(ui).flex_none().flex_row().items_center();
    if sw >= 108.0 && st.tools.len > 0 {
        let count = min(st.tools.len, 2);
        var ti: i64 = 0;
        while ti < count {
            var wrap = kui_ui::div(ui).flex_none().child(kui::pro_app_tile(ui, st.tools[ti], 14.0));
            if ti > 0 {
                wrap = wrap.ml(-4.0);
            }
            strip = strip.child(wrap);
            ti += 1;
        }
    }
    strip
}

fn add_state_cards(
    ui: kui_ui::Ui&,
    base: u64,
    stage_in: kui_ui::El,
    states: const MachineState[:],
    rects: const StateRect[:],
    state_ops: const f32[:],
    current_id: const u8[:],
    inspect_kind: MachineInspect,
    inspect_id: const u8[:],
    live_dwell_extra: i64,
    breathe: f32,
    custom_data: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var stage = stage_in;
    var si: i64 = 0;
    while si < states.len && si < rects.len {
        let st = states[si];
        let r = rects[si];
        let is_cur = bytes_eq(current_id, st.id);
        let st_op = if si < state_ops.len { state_ops[si] } else { 1.0 };
        let disp_lbl = resolve_state_label(ui, custom_data, st.id, st.label);

        let total_ms = if is_cur && st.kind != MachineStateKind.Final {
            st.dwell_ms + live_dwell_extra
        } else {
            st.dwell_ms
        };
        let meta_txt = if st.visits == 0 && !is_cur {
            str(kui::tr(ui, "Not reached", "未到达"))
        } else {
            str(format_dwell_ms(total_ms), " · ", format_count(max(1, st.visits)), "×")
        };

        let card_bg = if st.kind == MachineStateKind.Waiting && is_cur {
            p.amber_soft
        } else if st.kind == MachineStateKind.Final && is_cur {
            p.green_soft
        } else if is_cur {
            if p.dark { kui_ui::rgb(0x1b2434) } else { kui_ui::rgb(0xf2f7ff) }
        } else {
            p.card
        };
        let card_bdr = if st.kind == MachineStateKind.Waiting {
            if is_cur { p.amber } else { p.amber.opacity(0.55) }
        } else if st.kind == MachineStateKind.Final && is_cur {
            p.green
        } else if is_cur {
            p.blue
        } else {
            p.line_strong.opacity(0.85)
        };
        let hov_bdr = if is_cur { p.blue } else { p.ink.opacity(0.35) };
        let hov_bg = kui::pro_mix_color(card_bg, p.hover, 0.70);
        let is_inspected = inspect_kind == MachineInspect.State && bytes_eq(inspect_id, st.id);

        let inner = kui_ui::div(ui)
            .w(r.w)
            .h(r.h)
            .px_pad(9.0)
            .py_pad(7.0)
            .flex_col()
            .justify_between()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .min_w_0()
                    .child(render_state_mark(ui, state_fchk_eid(base, st.id), st, is_cur, p))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .child(
                                kui_ui::text_el(ui, disp_lbl)
                                    .text_size(12.0)
                                    .font_medium()
                                    .text_color(p.strong)
                                    .truncate(),
                            ),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(4.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .child(
                                kui_ui::text_el(ui, meta_txt)
                                    .text_size(10.5)
                                    .text_color(if st.visits == 0 && !is_cur { p.faint } else { p.muted })
                                    .truncate(),
                            ),
                    )
                    .child(build_mini_tools_strip(ui, st, r.w)),
            );

        let glow_alpha: f32 = if is_cur && !rm { 0.14 + 0.12 * breathe } else { 0.0 };
        var card = build_tactile_el(
            ui,
            state_card_eid(base, st.id),
            str(disp_lbl, ": ", meta_txt),
            9.0,
            card_bg,
            hov_bg,
            card_bdr,
            hov_bdr,
            is_inspected,
            inner,
            p,
            rm,
        )
        .absolute()
        .left(r.x)
        .top(r.y)
        .w(r.w)
        .h(r.h)
        .opacity(st_op);

        if glow_alpha > 0.01 {
            card = card.shadow_md();
        }
        stage = stage.child(card);
        si += 1;
    }
    stage
}

fn add_count_pills(
    ui: kui_ui::Ui&,
    base: u64,
    stage_in: kui_ui::El,
    transitions: const MachineTransition[:],
    geoms: const TxGeom[:],
    tx_vis: const f32[:],
    inspect_kind: MachineInspect,
    inspect_id: const u8[:],
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var stage = stage_in;
    let pill_bg = if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xffffff) };
    let pill_hov = kui::pro_mix_color(pill_bg, p.chip_hover, 0.65);

    var gi: i64 = 0;
    while gi < geoms.len {
        let g = geoms[gi];
        let ti = g.tx_idx;
        if ti >= 0 && ti < transitions.len {
            let tx = transitions[ti];
            let vis = if gi < tx_vis.len { tx_vis[gi] } else { 1.0 };
            let text_col = if tx.count > 0 { p.ink } else { p.faint };
            let is_sel = inspect_kind == MachineInspect.Transition && bytes_eq(inspect_id, tx.id);

            let inner = kui_ui::div(ui)
                .h(19.0)
                .px_pad(5.5)
                .flex_row()
                .items_center()
                .justify_center()
                .child(build_rolling_count_el(
                    ui,
                    tx_rnum_eid(base, tx.id),
                    tx.count,
                    "×",
                    10.5,
                    true,
                    text_col,
                ));

            let pill = build_tactile_el(
                ui,
                tx_pill_eid(base, tx.id),
                str(tx.label, ": ", format_count(tx.count), "×"),
                999.0,
                pill_bg,
                pill_hov,
                p.line_strong,
                p.blue,
                is_sel,
                inner,
                p,
                rm,
            )
            .absolute()
            .left(g.pill_x - 14.0)
            .top(g.pill_y - 9.5)
            .opacity(vis);

            stage = stage.child(pill);
        }
        gi += 1;
    }
    stage
}

fn build_state_tools_row(
    ui: kui_ui::Ui&,
    st: const MachineState&,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(5.0);
    var ti: i64 = 0;
    while ti < st.tools.len {
        let tool_name = st.tools[ti];
        row = row.child(
            kui_ui::div(ui)
                .h(22.0)
                .pl(4.0)
                .pr(7.0)
                .rounded(6.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::pro_app_tile(ui, tool_name, 14.0))
                .child(
                    kui_ui::text_el(ui, tool_name)
                        .text_size(11.5)
                        .text_color(p.text)
                        .whitespace_nowrap(),
                ),
        );
        ti += 1;
    }
    row
}

fn build_state_exits_box(
    ui: kui_ui::Ui&,
    base: u64,
    state_id: const u8[:],
    states: const MachineState[:],
    transitions: const MachineTransition[:],
    custom_data: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El, bool {
    var box = kui_ui::div(ui)
        .w_full()
        .pt(8.0)
        .border_t_1()
        .border_color(p.line)
        .flex_col()
        .gap(5.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Exit transitions & reasons", "退出条件与跳转次数"))
                .text_size(11.0)
                .font_medium()
                .text_color(p.muted),
        );
    var has_any = false;
    var ti: i64 = 0;
    while ti < transitions.len {
        let tx = transitions[ti];
        if bytes_eq(tx.from, state_id) {
            has_any = true;
            let to_si = find_state_idx(states, tx.to);
            let to_lbl: const u8[:] = if to_si >= 0 {
                resolve_state_label(ui, custom_data, states[to_si].id, states[to_si].label)
            } else {
                tx.to
            };
            let row_inner = kui_ui::div(ui)
                .w_full()
                .h(28.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::text_el(ui, tx.label)
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                )
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 11.0, p.muted).flex_none())
                .child(
                    kui_ui::text_el(ui, to_lbl)
                        .text_size(12.0)
                        .text_color(p.text)
                        .truncate(),
                )
                .child(kui_ui::div(ui).flex_1())
                .child(build_rolling_count_el(
                    ui,
                    state_exit_cnt_eid(base, tx.id),
                    tx.count,
                    "×",
                    12.0,
                    true,
                    p.muted,
                ));

            let btn = build_tactile_el(
                ui,
                state_exit_eid(base, tx.id),
                str(tx.label, " -> ", to_lbl),
                6.0,
                p.subtle,
                p.hover,
                kgpui::transparent_black(),
                p.line_strong,
                false,
                row_inner,
                p,
                rm,
                true,
            );
            box = box.child(btn);
        }
        ti += 1;
    }
    return box, has_any;
}

fn build_state_dialog(
    ui: kui_ui::Ui&,
    base: u64,
    st: const MachineState&,
    states: const MachineState[:],
    transitions: const MachineTransition[:],
    current_id: const u8[:],
    live_dwell_extra: i64,
    custom_data: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let is_cur = bytes_eq(current_id, st.id);
    let disp_lbl = resolve_state_label(ui, custom_data, st.id, st.label);
    let total_ms = if is_cur && st.kind != MachineStateKind.Final {
        st.dwell_ms + live_dwell_extra
    } else {
        st.dwell_ms
    };

    let close_btn = build_pro_close_btn(
        ui,
        close_state_dlg_eid(base),
        kui::tr(ui, "Close state inspector", "关闭状态检查器"),
        p,
        rm,
    );
    let badge_bg = if st.kind == MachineStateKind.Waiting {
        p.amber_soft
    } else if is_cur {
        p.accent_soft
    } else {
        p.chip
    };
    let badge_fg = if st.kind == MachineStateKind.Waiting {
        p.amber_ink
    } else if is_cur {
        p.blue
    } else {
        p.muted
    };

    // Explicit `.id_u64(state_dialog_eid(base))` captures hits inside dialog so blank-space clicks
    // NEVER bubble up to `scrim_eid` and dismiss the modal!
    var dialog = kui_ui::div(ui)
        .id_u64(state_dialog_eid(base))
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
                .gap(8.0)
                .child(render_state_mark(ui, state_dlg_fchk_eid(base, st.id), st, is_cur, p))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .child(
                            kui_ui::text_el(ui, disp_lbl)
                                .text_size(14.0)
                                .font_medium()
                                .text_color(p.strong)
                                .truncate(),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .h(19.0)
                        .px_pad(6.0)
                        .rounded(4.0)
                        .bg(badge_bg)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .child(
                            kui_ui::text_el(ui, state_badge_label(ui, st.kind, is_cur))
                                .text_size(11.0)
                                .font_medium()
                                .text_color(badge_fg)
                                .whitespace_nowrap(),
                        ),
                )
                .child(close_btn),
        );

    if st.description.len > 0 {
        dialog = dialog.child(
            kui_ui::text_el(ui, st.description)
                .text_size(12.0)
                .line_height(17.0)
                .text_color(p.text),
        );
    }

    dialog = dialog.child(
        kui_ui::div(ui)
            .w_full()
            .py_pad(8.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(12.0)
            .child(metric_pair(
                ui,
                kui::tr(ui, "Dwell time", "驻留耗时"),
                format_dwell_ms(total_ms),
                p,
            ))
            .child(metric_pair(
                ui,
                kui::tr(ui, "Entries", "进入次数"),
                str(format_count(st.visits), "×"),
                p,
            )),
    );

    if st.tools.len > 0 {
        dialog = dialog.child(build_state_tools_row(ui, st, p));
    }

    let exits_box, has_exits = build_state_exits_box(
        ui,
        base,
        st.id,
        states,
        transitions,
        custom_data,
        p,
        rm,
    );
    if has_exits {
        dialog = dialog.child(exits_box);
    }

    if st.kind == MachineStateKind.Waiting {
        dialog = dialog.child(
            kui_ui::div(ui)
                .w_full()
                .pt(8.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .justify_end()
                .gap(6.0)
                .child(build_pro_small_btn(
                    ui,
                    reject_eid(base),
                    kui::tr(ui, "Reject", "拒绝"),
                    false,
                    kui::ProIcon.Close,
                    false,
                    p,
                    rm,
                ))
                .child(build_pro_small_btn(
                    ui,
                    approve_eid(base),
                    kui::tr(ui, "Approve", "批准继续"),
                    true,
                    kui::ProIcon.Check,
                    true,
                    p,
                    rm,
                )),
        );
    }

    dialog
}

fn build_transition_dialog(
    ui: kui_ui::Ui&,
    base: u64,
    tx: const MachineTransition&,
    states: const MachineState[:],
    custom_data: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let from_si = find_state_idx(states, tx.from);
    let to_si = find_state_idx(states, tx.to);
    let from_lbl: const u8[:] = if from_si >= 0 {
        resolve_state_label(ui, custom_data, states[from_si].id, states[from_si].label)
    } else {
        tx.from
    };
    let to_lbl: const u8[:] = if to_si >= 0 {
        resolve_state_label(ui, custom_data, states[to_si].id, states[to_si].label)
    } else {
        tx.to
    };

    let close_btn = build_pro_close_btn(
        ui,
        close_tx_dlg_eid(base),
        kui::tr(ui, "Close transition card", "关闭迁移详情"),
        p,
        rm,
    );

    // Explicit `.id_u64(tx_dialog_eid(base))` captures blank interior clicks cleanly!
    var dialog = kui_ui::div(ui)
        .id_u64(tx_dialog_eid(base))
        .role(kgpui::Role.Dialog)
        .aria_label(tx.label)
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
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, tx.label)
                        .text_size(13.5)
                        .font_medium()
                        .text_color(p.strong)
                        .truncate(),
                )
                .child(close_btn),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::text_el(ui, from_lbl)
                        .text_size(12.0)
                        .text_color(p.text)
                        .whitespace_nowrap(),
                )
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 12.0, p.muted).flex_none())
                .child(
                    kui_ui::text_el(ui, to_lbl)
                        .text_size(12.0)
                        .text_color(p.text)
                        .whitespace_nowrap(),
                )
                .child(kui_ui::div(ui).flex_1())
                .child(build_rolling_count_el(
                    ui,
                    tx_dlg_cnt_eid(base, tx.id),
                    tx.count,
                    str("× ", kui::tr(ui, "taken", "次触发")),
                    12.0,
                    true,
                    p.ink,
                )),
        );

    if tx.detail.len > 0 {
        dialog = dialog.child(
            kui_ui::text_el(ui, tx.detail)
                .text_size(12.0)
                .line_height(17.0)
                .text_color(p.muted),
        );
    }

    dialog.child(
        kui_ui::div(ui)
            .w_full()
            .pt(6.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .justify_end()
            .child(build_pro_small_btn(
                ui,
                fire_tx_btn_eid(base),
                kui::tr(ui, "Traverse now", "立即触发迁移"),
                true,
                kui::ProIcon.Play,
                true,
                p,
                rm,
            )),
    )
}

fn build_toast_layer(
    ui: kui_ui::Ui&,
    base: u64,
    sm: AgentStateMachine&,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El, bool {
    if sm.toast_kind <= 0 {
        return kui_ui::div(ui).absolute(), false;
    }
    let msg: const u8[:] = if sm.toast_kind == 1 {
        kui::tr(ui, "Approved — resuming state machine", "已批准，状态机继续运行")
    } else {
        kui::tr(ui, "Rejected — returned to Planning", "已拒绝，已回退至规划状态")
    };
    let tid = toast_eid(base);

    if !rm {
        let now = kui_ui::now_secs();
        let hover = ui.is_hovered(tid);
        let eff_paused = sm.toast_timer.paused + (if !hover && sm.toast_timer.hover_start >= 0.0 {
            now - sm.toast_timer.hover_start
        } else {
            0.0
        });
        let eff_now = if hover && sm.toast_timer.hover_start >= 0.0 {
            sm.toast_timer.hover_start
        } else {
            now
        };
        let eff_age = max(0.0, (eff_now - sm.toast_timer.started - eff_paused) as f32);
        if eff_age >= 2.60 {
            sm.toast_kind = 0;
            return kui_ui::div(ui).absolute(), false;
        }
        return kui::pro_timed_toast(ui, tid, sm.toast_timer, msg), true;
    }

    // Reduced-motion mode: render static toast at full opacity with ZERO RAF.
    let age = max(0.0, (kui_ui::now_secs() - sm.toast_timer.started) as f32);
    if age >= 2.60 {
        sm.toast_kind = 0;
        return kui_ui::div(ui).absolute(), false;
    }
    let static_toast = kui_ui::div(ui)
        .id_u64(tid)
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

// --- Pre-Render Pointer & Keyboard Interaction Pass (Zero 1-Frame Stale Updates) ---

fn set_focus_target(ui: kui_ui::Ui&, target: u64, keyboard: bool) {
    ui.focused_eid = target;
    ui.focus_visible = keyboard;
    ui.kg_state.focus = target as i64;
    ui.kg_state.keyboard = keyboard;
}

fn handle_state_keyboard_nav(sm: const AgentStateMachine&, ui: kui_ui::Ui&, base: u64) {
    if sm.states.len == 0 { return; }
    let key_next = ui.key_pressed_named("Right") || ui.key_pressed_named("Down");
    let key_prev = ui.key_pressed_named("Left") || ui.key_pressed_named("Up");
    let key_home = ui.key_pressed_named("Home");
    let key_end = ui.key_pressed_named("End");
    if !key_next && !key_prev && !key_home && !key_end { return; }

    var focused_si: i64 = -1;
    var si: i64 = 0;
    while si < sm.states.len {
        if ui.is_focused(state_card_eid(base, sm.states[si].id)) {
            focused_si = si;
            break;
        }
        si += 1;
    }
    let card_focused = ui.is_focused(card_eid(base));
    if focused_si < 0 && !card_focused { return; }

    var next_si: i64 = 0;
    if key_home {
        next_si = 0;
    } else if key_end {
        next_si = sm.states.len - 1;
    } else if key_next {
        next_si = if focused_si < 0 { 0 } else { (focused_si + 1) % sm.states.len };
    } else {
        next_si = if focused_si <= 0 { sm.states.len - 1 } else { focused_si - 1 };
    }
    set_focus_target(ui, state_card_eid(base, sm.states[next_si].id), true);
}

fn handle_interactions(sm: AgentStateMachine&, ui: kui_ui::Ui&, base: u64, rm: bool) {
    let key_escape = ui.key_pressed_named("Escape") || ui.key_pressed_named("escape");

    if sm.inspect_kind != MachineInspect.None {
        if key_escape {
            sm.inspect_kind = MachineInspect.None;
            sm.inspect_id.resize(0);
            set_focus_target(ui, card_eid(base), true);
            sm.hovered_state_id.resize(0);
            sm.hovered_tx_id.resize(0);
            return;
        }
        let via_kb = ui.key_press_eid != 0;
        if sm.inspect_kind == MachineInspect.State {
            if ui.was_clicked(close_state_dlg_eid(base)) || ui.was_clicked(scrim_eid(base)) {
                sm.inspect_kind = MachineInspect.None;
                sm.inspect_id.resize(0);
                set_focus_target(ui, card_eid(base), via_kb);
            } else if ui.was_clicked(reject_eid(base)) {
                sm.resolve_waiting_state(false, rm);
                set_focus_target(ui, card_eid(base), via_kb);
            } else if ui.was_clicked(approve_eid(base)) {
                sm.resolve_waiting_state(true, rm);
                set_focus_target(ui, card_eid(base), via_kb);
            } else {
                // Check clickable exit transition rows inside the state inspector dialog
                var ti: i64 = 0;
                while ti < sm.transitions.len {
                    if bytes_eq(sm.transitions[ti].from, sm.inspect_id) {
                        let tid = sm.transitions[ti].id;
                        if ui.was_clicked(state_exit_eid(base, tid)) {
                            sm.inspect_kind = MachineInspect.None;
                            sm.inspect_id.resize(0);
                            sm.fire_transition(tid, rm);
                            set_focus_target(ui, card_eid(base), via_kb);
                            break;
                        }
                    }
                    ti += 1;
                }
            }
        } else if sm.inspect_kind == MachineInspect.Transition {
            if ui.was_clicked(close_tx_dlg_eid(base)) || ui.was_clicked(scrim_eid(base)) {
                sm.inspect_kind = MachineInspect.None;
                sm.inspect_id.resize(0);
                set_focus_target(ui, card_eid(base), via_kb);
            } else if ui.was_clicked(fire_tx_btn_eid(base)) {
                let tid = sm.inspect_id;
                sm.inspect_kind = MachineInspect.None;
                sm.inspect_id.resize(0);
                sm.fire_transition(tid, rm);
                set_focus_target(ui, card_eid(base), via_kb);
            }
        }
        sm.hovered_state_id.resize(0);
        sm.hovered_tx_id.resize(0);
        return;
    }

    // Arrow / Home / End focus traversal across state cards
    handle_state_keyboard_nav(sm, ui, base);

    // Transition count pill clicks (checked first since pills sit visually above cards/arrows)
    var ti: i64 = 0;
    while ti < sm.transitions.len {
        let tid = sm.transitions[ti].id;
        if ui.was_clicked(tx_pill_eid(base, tid)) {
            sm.inspect_kind = MachineInspect.Transition;
            sm.inspect_id = tid;
            sm.last_inspect_kind = MachineInspect.Transition;
            sm.last_inspect_id = tid;
            push_event(sm, AgentStateMachineEvent.TransitionSelected { transition_id: tid });
            break;
        }
        ti += 1;
    }

    // State card clicks
    if sm.inspect_kind == MachineInspect.None {
        var si: i64 = 0;
        while si < sm.states.len {
            let sid = sm.states[si].id;
            if ui.was_clicked(state_card_eid(base, sid)) {
                sm.inspect_kind = MachineInspect.State;
                sm.inspect_id = sid;
                sm.last_inspect_kind = MachineInspect.State;
                sm.last_inspect_id = sid;
                push_event(sm, AgentStateMachineEvent.StateSelected { state_id: sid });
                break;
            }
            si += 1;
        }
    }

    // Live hover detection for state cards and transition count pills
    var next_hov_st: u8[..40] = [];
    var next_hov_tx: u8[..40] = [];
    if sm.inspect_kind == MachineInspect.None {
        var hsi: i64 = 0;
        while hsi < sm.states.len {
            if ui.is_hovered(state_card_eid(base, sm.states[hsi].id)) {
                next_hov_st = sm.states[hsi].id;
            }
            hsi += 1;
        }
        var hti: i64 = 0;
        while hti < sm.transitions.len {
            if ui.is_hovered(tx_pill_eid(base, sm.transitions[hti].id)) {
                next_hov_tx = sm.transitions[hti].id;
            }
            hti += 1;
        }
    }
    sm.hovered_state_id = next_hov_st;
    sm.hovered_tx_id = next_hov_tx;
}

fn state_incident_to_focus(
    sid: const u8[:],
    transitions: const MachineTransition[:],
    focus_tx_id: const u8[:],
    focus_state_id: const u8[:],
) -> bool {
    if focus_tx_id.len > 0 {
        var ti: i64 = 0;
        while ti < transitions.len {
            if bytes_eq(transitions[ti].id, focus_tx_id)
                && (bytes_eq(transitions[ti].from, sid) || bytes_eq(transitions[ti].to, sid))
            {
                return true;
            }
            ti += 1;
        }
        return false;
    }
    if focus_state_id.len > 0 {
        if bytes_eq(focus_state_id, sid) { return true; }
        var ti: i64 = 0;
        while ti < transitions.len {
            if (bytes_eq(transitions[ti].from, focus_state_id) && bytes_eq(transitions[ti].to, sid))
                || (bytes_eq(transitions[ti].to, focus_state_id) && bytes_eq(transitions[ti].from, sid))
            {
                return true;
            }
            ti += 1;
        }
        return false;
    }
    true
}

// --- Main Render Entry Point ---

fn render(sm: AgentStateMachine&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(sm.id_str());
    let root_aria = str(sm.agent_name, " state machine");

    // Measure laid-out card width (responsive `w_full().max_w(940.0)`, never clamps min to 560px!)
    let measured = ui.bounds_of(card_eid(base)).size.width;
    let container_w: f32 = if measured > 20.0 {
        sm.measured_width = measured;
        measured
    } else if ui.viewport_w > 20.0 {
        let est_pad: f32 = if ui.viewport_w < 520.0 { 32.0 } else { 0.0 };
        min(940.0, max(280.0, ui.viewport_w - est_pad))
    } else {
        sm.measured_width
    };
    let inner_w = max(280.0, container_w - 40.0);

    if sm.loading {
        return build_loading_card(ui, base, root_aria, inner_w, sm.boot_secs, p, rm);
    }

    if sm.empty || sm.states.len == 0 {
        return build_empty_card(ui, base, root_aria, p);
    }

    // Process pointer clicks, keyboard navigation, Escape, and live hover BEFORE rendering (zero 1-frame lag).
    handle_interactions(sm, ui, base, rm);

    if sm.states.len == 0 {
        return build_empty_card(ui, base, root_aria, p);
    }

    let now = kui_ui::now_secs();
    let elapsed_ms = max(0.0, (now - sm.boot_secs) as f32) * 1000.0;
    let live_dwell_extra = max(0, ((now - sm.entered_current_at) * 1000.0) as i64);

    // Expire active transition pulse once elapsed >= duration (0.85s initial / 0.78s fired)
    if sm.has_pulse {
        let pulse_age = (now - sm.pulse_started) as f32;
        if pulse_age >= sm.pulse_duration || pulse_age < 0.0 {
            sm.has_pulse = false;
            sm.pulse_tx_id.resize(0);
        }
    }

    var cur_idx = find_state_idx(sm.states, sm.current);
    if cur_idx < 0 {
        cur_idx = 0;
        sm.current = sm.states[0].id;
    }
    let cur_st = sm.states[cur_idx];
    let cur_kind = cur_st.kind;
    let cur_lbl = resolve_state_label(ui, sm.custom_data, cur_st.id, cur_st.label);
    let is_terminal = cur_kind == MachineStateKind.Final;

    // Gate continuous RAF strictly on non-terminal live dwell/breathe or active pulse when !reduced
    if (!is_terminal || sm.has_pulse) && !rm {
        ui.request_animation_frame();
    }

    // Dynamic grid extents & responsive geometry (exact Rust `rs:990-1027`)
    var max_col: i64 = 1;
    var max_row: i64 = 0;
    var gi: i64 = 0;
    while gi < sm.states.len {
        if sm.states[gi].col > max_col { max_col = sm.states[gi].col; }
        if sm.states[gi].row > max_row { max_row = sm.states[gi].row; }
        gi += 1;
    }

    let start_lead: f32 = if inner_w < 560.0 { 20.0 } else { 30.0 };
    let usable_w = max(240.0, inner_w - start_lead - 6.0);
    let cols_f = (max_col + 1) as f32;
    let min_gap: f32 = if inner_w < 560.0 { 14.0 } else { 28.0 };
    let card_w = kui_ui::clampf((usable_w - min_gap * (cols_f - 1.0)) / cols_f, 88.0, 158.0);
    let col_gap: f32 = if max_col > 0 {
        kui_ui::clampf((usable_w - card_w * cols_f) / max_col, 12.0, 44.0)
    } else {
        24.0
    };
    let card_h: f32 = 56.0;
    let top_loop_room: f32 = 40.0;
    let row_pitch: f32 = 96.0;
    let has_spine_under = has_same_row_backward_transition(sm.states, sm.transitions);
    let bottom_loop_room: f32 = if has_spine_under { 48.0 } else { 14.0 };
    let stage_h = top_loop_room + max_row * row_pitch + card_h + bottom_loop_room;
    let content_w = start_lead + cols_f * card_w + max_col * col_gap + 20.0;
    let canvas_w = max(inner_w, content_w);

    var rects: StateRect[>..] = [];
    var ri: i64 = 0;
    while ri < sm.states.len {
        let sx = start_lead + sm.states[ri].col * (card_w + col_gap);
        let sy = top_loop_room + sm.states[ri].row * row_pitch;
        rects.push(StateRect { x: sx, y: sy, w: card_w, h: card_h });
        ri += 1;
    }

    // Header (1:1 Rust `rs:1043-1140` — no extra Step button!)
    let hdr_bg = match cur_kind {
        Waiting => p.amber_soft,
        Final => p.green_soft,
        Error => p.red_soft,
        Normal => p.accent_soft,
    };
    let hdr_fg = match cur_kind {
        Waiting => p.amber_ink,
        Final => p.green_ink,
        Error => p.red_ink,
        Normal => p.blue,
    };
    let hdr_prefix: const u8[:] = match cur_kind {
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Final => kui::tr(ui, "Finished", "已完成"),
        Error => kui::tr(ui, "Error", "异常"),
        Normal => kui::tr(ui, "Running", "运行中"),
    };
    let hdr_seed = str(sm.agent_model, " ", sm.agent_name);
    let total_tx = sm.total_transitions();
    let status_text = str(hdr_prefix, " · ", cur_lbl);

    let status_lead = if cur_kind == MachineStateKind.Final {
        kui::pro_check_draw(ui, hdr_chk_eid(base), true, 12.5, false, p.green)
    } else {
        kui_ui::div(ui).size(6.0).rounded_full().bg(hdr_fg).flex_none()
    };

    let header = kui_ui::div(ui)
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
                .child(kui::agent_avatar(
                    ui,
                    hdr_seed,
                    24.0,
                    p.blue,
                    cur_kind != MachineStateKind.Final,
                ))
                .child(
                    kui_ui::text_el(ui, sm.agent_name)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(kui::brand_mark_el(ui, provider_brand_mark(sm.agent_model), 12.0, p.ink))
                        .child(
                            kui_ui::text_el(ui, sm.agent_model)
                                .text_size(12.5)
                                .text_color(p.muted)
                                .whitespace_nowrap(),
                        ),
                ),
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(10.0)
                .child(build_rolling_count_el(
                    ui,
                    tot_tx_eid(base),
                    total_tx,
                    str(" ", kui::tr(ui, "transitions", "次迁移")),
                    12.0,
                    false,
                    p.muted,
                ))
                .child(
                    kui_ui::div(ui)
                        .id_u64(hdr_status_eid(base))
                        .role(kgpui::Role.Status)
                        .aria_label(status_text)
                        .h(22.0)
                        .px_pad(8.0)
                        .rounded(5.0)
                        .bg(hdr_bg)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(status_lead)
                        .child(kui::pro_swap_label(
                            ui,
                            hdr_st_eid(base),
                            status_text,
                            11.5,
                            hdr_fg,
                            true,
                        )),
                ),
        );

    // Precompute transition polylines & spring spotlight weights
    let spine_bottom = top_loop_room + card_h;
    var geoms: TxGeom[>..] = [];
    var ti: i64 = 0;
    while ti < sm.transitions.len {
        let i0 = find_state_idx(sm.states, sm.transitions[ti].from);
        let i1 = find_state_idx(sm.states, sm.transitions[ti].to);
        if i0 >= 0 && i1 >= 0 {
            geoms.push(compute_transition_geometry(rects[i0], rects[i1], spine_bottom, ti));
        }
        ti += 1;
    }

    var focus_state_id = sm.hovered_state_id;
    if focus_state_id.len == 0 && sm.inspect_kind == MachineInspect.State {
        focus_state_id = sm.inspect_id;
    }
    var focus_tx_id = sm.hovered_tx_id;
    if focus_tx_id.len == 0 && sm.inspect_kind == MachineInspect.Transition {
        focus_tx_id = sm.inspect_id;
    }

    var tx_vis: f32[>..] = [];
    var tx_spot: f32[>..] = [];
    var wi: i64 = 0;
    while wi < geoms.len {
        let tx = sm.transitions[geoms[wi].tx_idx];
        let incident = if focus_tx_id.len > 0 {
            bytes_eq(tx.id, focus_tx_id)
        } else if focus_state_id.len > 0 {
            bytes_eq(tx.from, focus_state_id) || bytes_eq(tx.to, focus_state_id)
        } else {
            true
        };
        let spotlighted = (focus_tx_id.len > 0 || focus_state_id.len > 0) && incident;
        let vis = kui_ui::clamp01(kui::pro_spring_f32(
            ui,
            tx_vis_eid(base, tx.id),
            if incident { 1.0 } else { 0.22 },
            0.22,
        ));
        let spot = kui_ui::clamp01(kui::pro_spring_f32(
            ui,
            tx_spt_eid(base, tx.id),
            if spotlighted { 1.0 } else { 0.0 },
            0.22,
        ));
        tx_vis.push(vis);
        tx_spot.push(spot);
        wi += 1;
    }

    var state_ops: f32[>..] = [];
    var soi: i64 = 0;
    while soi < sm.states.len {
        let inc = state_incident_to_focus(sm.states[soi].id, sm.transitions, focus_tx_id, focus_state_id);
        let op = kui_ui::clamp01(kui::pro_spring_f32(
            ui,
            state_op_eid(base, sm.states[soi].id),
            if inc { 1.0 } else { 0.32 },
            0.22,
        ));
        state_ops.push(op);
        soi += 1;
    }

    // Active pulse progress (disabled under reduced motion)
    let has_pulse_u = sm.has_pulse && !rm && sm.pulse_duration > 0.001;
    let pulse_u: f32 = if has_pulse_u {
        kui::pro_ease(kui_ui::clamp01(((now - sm.pulse_started) as f32) / sm.pulse_duration))
    } else {
        0.0
    };

    // Paint vector arrows, arrowheads & tapered 10-step comet tail pulse
    var arrows_dl = kui_ui::DrawList { .. };
    paint_arrows_and_pulses(
        sm.states,
        sm.transitions,
        rects,
        geoms,
        tx_vis,
        tx_spot,
        has_pulse_u,
        sm.pulse_tx_id,
        pulse_u,
        p,
        arrows_dl,
    );

    let arrows_canvas = kui_ui::canvas_el(ui, canvas_w, stage_h, arrows_dl.vertices)
        .id_u64(arrows_canvas_eid(base))
        .absolute()
        .top(0.0)
        .left(0.0);

    var stage = kui_ui::div(ui)
        .id_u64(stage_eid(base))
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "State transition graph", "状态迁移图"))
        .w_full()
        .h(stage_h)
        .relative()
        .child(arrows_canvas);

    let breathe: f32 = if rm { 0.5 } else { 0.5 + 0.5 * sin((elapsed_ms / 1000.0) * 2.8) };
    stage = add_state_cards(
        ui,
        base,
        stage,
        sm.states,
        rects,
        state_ops,
        sm.current,
        sm.inspect_kind,
        sm.inspect_id,
        live_dwell_extra,
        breathe,
        sm.custom_data,
        p,
        rm,
    );
    stage = add_count_pills(
        ui,
        base,
        stage,
        sm.transitions,
        geoms,
        tx_vis,
        sm.inspect_kind,
        sm.inspect_id,
        p,
        rm,
    );

    // Root card (`w_full().max_w(940.0) p(20) gap(12) rounded(14) pro_card_shadow`)
    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .role(kgpui::Role.Region)
        .aria_label(root_aria)
        .tab_index(0)
        .focus_ring(p.focus)
        .w_full()
        .max_w(940.0)
        .p(20.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .relative()
        .overflow_hidden()
        .flex_col()
        .gap(12.0)
        .child(header)
        .child(stage);

    // Animated modal presence (`pro_presence` 0.20/0.16 + `pro_view_transition`, matching Rust `rs:1587-1640`)
    if sm.inspect_kind != MachineInspect.None {
        sm.last_inspect_kind = sm.inspect_kind;
        sm.last_inspect_id = sm.inspect_id;
    }
    let modal_open = sm.inspect_kind != MachineInspect.None;
    let amt = kui::pro_phase(ui, modal_pres_eid(base), modal_open, 0.20, 0.16);
    if modal_open || amt > 0.003 {
        let shown_kind = if modal_open { sm.inspect_kind } else { sm.last_inspect_kind };
        let shown_id = if modal_open { sm.inspect_id } else { sm.last_inspect_id };
        let max_dlg_w = max(220.0, container_w - 32.0);

        var has_dlg = false;
        var dlg_w: f32 = 344.0;
        var vtx_key: i64 = 0;
        var modal_card = kui_ui::div(ui);

        if shown_kind == MachineInspect.State {
            let si = find_state_idx(sm.states, shown_id);
            if si >= 0 {
                has_dlg = true;
                dlg_w = min(344.0, max_dlg_w);
                vtx_key = kui_ui::eid_hash(str("st-", shown_id)) as! i64;
                modal_card = build_state_dialog(
                    ui,
                    base,
                    sm.states[si],
                    sm.states,
                    sm.transitions,
                    sm.current,
                    live_dwell_extra,
                    sm.custom_data,
                    p,
                    rm,
                );
            }
        } else if shown_kind == MachineInspect.Transition {
            let ti = find_transition_idx(sm.transitions, shown_id);
            if ti >= 0 {
                has_dlg = true;
                dlg_w = min(320.0, max_dlg_w);
                vtx_key = kui_ui::eid_hash(str("tx-", shown_id)) as! i64;
                modal_card = build_transition_dialog(
                    ui,
                    base,
                    sm.transitions[ti],
                    sm.states,
                    sm.custom_data,
                    p,
                    rm,
                );
            }
        }

        if has_dlg {
            let vtx = kui::pro_view_transition(ui, modal_vtx_eid(base), vtx_key, modal_card);
            let card_wrap = kui_ui::div(ui)
                .w(dlg_w)
                .relative()
                .top(8.0 * (1.0 - amt))
                .opacity(amt)
                .flex_col()
                .child(vtx);

            let scrim_alpha: f32 = (if p.dark { 0.46 } else { 0.20 }) * amt;
            var scrim = kui_ui::div(ui)
                .absolute()
                .inset_0()
                .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_alpha))
                .flex_row()
                .items_center()
                .justify_center()
                .p(16.0)
                .child(card_wrap);
            if modal_open {
                scrim = scrim.id_u64(scrim_eid(base));
            }
            card = card.child(scrim);
        }
    }

    // Floating timed toast banner (`pro_timed_toast`)
    let toast_el, has_toast = build_toast_layer(ui, base, sm, p, rm);
    if has_toast {
        card = card.child(toast_el);
    }

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_row()
        .justify_center()
        .child(card)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `kui_ui::begin_demo`) ---

var previews: AgentStateMachine[16] = [AgentStateMachine {}; 16];

fn preview_slot_id(slot: i64) -> u8[..40] {
    if slot == 0 { return buf40("agent-state-machine"); }
    buf40(str("agent-state-machine-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let sm .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        sm = new(sid);
    }
    sm.render(ui)
}
