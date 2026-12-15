// AgentMonitor — Supervisory card for a working agent with tool time strip, approval gate, and fold bar.
// 1:1 source-level, visual, layout, motion, live clock/pause, keyboard, ARIA, and interaction pure-K port of upstream KUI:
//   - registry/src/components/agent_monitor.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_agent_monitor;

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

const MAX_STEPS: i64 = 32;
const MAX_EVENTS: i64 = 16;

// --- SVG Artwork Constants (1:1 with agent_monitor.rs:24-26) ---

let FOLD_IN_SVG: const u8[:] = "<path d=\"m5 3 3 3 3-3M5 13l3-3 3 3\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let FOLD_OUT_SVG: const u8[:] = "<path d=\"m5 6 3-3 3 3M5 10l3 3 3-3\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let EXT_LOG_SVG: const u8[:] = "<path d=\"M5.5 10.5 10.75 5.25M6 5h4.75v4.75\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:agent_monitor:slot0",  "demo:agent_monitor:slot1",
    "demo:agent_monitor:slot2",  "demo:agent_monitor:slot3",
    "demo:agent_monitor:slot4",  "demo:agent_monitor:slot5",
    "demo:agent_monitor:slot6",  "demo:agent_monitor:slot7",
    "demo:agent_monitor:slot8",  "demo:agent_monitor:slot9",
    "demo:agent_monitor:slot10", "demo:agent_monitor:slot11",
    "demo:agent_monitor:slot12", "demo:agent_monitor:slot13",
    "demo:agent_monitor:slot14", "demo:agent_monitor:slot15",
];

// --- ElementId Helpers (matching pro_eid(&self.id, ...) in agent_monitor.rs) ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "monitor-card") }
fn loading_card_eid(base: u64) -> u64 { eid_key(base, "monitor-loading") }
fn empty_card_eid(base: u64) -> u64 { eid_key(base, "monitor-empty") }
fn start_monitor_eid(base: u64) -> u64 { eid_key(base, "start-monitor") }
fn fold_shell_tx_eid(base: u64) -> u64 { eid_key(base, "fold-shell-tx") }
fn folded_bar_eid(base: u64) -> u64 { eid_key(base, "folded-bar") }
fn fold_away_eid(base: u64) -> u64 { eid_key(base, "fold-away-btn") }
fn run_cost_eid(base: u64) -> u64 { eid_key(base, "run-cost") }
fn fold_cost_eid(base: u64) -> u64 { eid_key(base, "fold-cost") }
fn hdr_status_eid(base: u64) -> u64 { eid_key(base, "hdr-status") }
fn hdr_done_chk_eid(base: u64) -> u64 { eid_key(base, "hdr-done-chk") }
fn hdr_state_lbl_eid(base: u64) -> u64 { eid_key(base, "hdr-state-lbl") }
fn fold_pill_lbl_eid(base: u64) -> u64 { eid_key(base, "fold-pill-lbl") }
fn well_tx_eid(base: u64) -> u64 { eid_key(base, "well-tx") }
fn ask_cmd_eid(base: u64) -> u64 { eid_key(base, "ask-cmd") }
fn well_done_chk_eid(base: u64) -> u64 { eid_key(base, "well-done-chk") }
fn well_add_eid(base: u64) -> u64 { eid_key(base, "well-add") }
fn well_rem_eid(base: u64) -> u64 { eid_key(base, "well-rem") }
fn well_shimmer_eid(base: u64) -> u64 { eid_key(base, "well-shimmer") }
fn time_strip_eid(base: u64) -> u64 { eid_key(base, "time-strip") }
fn waiting_stub_eid(base: u64) -> u64 { eid_key(base, "waiting-stub") }
fn overall_prog_eid(base: u64) -> u64 { eid_key(base, "overall-prog") }
fn card_body_phase_eid(base: u64) -> u64 { eid_key(base, "card-body-fold-phase") }
fn card_body_fold_eid(base: u64) -> u64 { eid_key(base, "card-body-fold") }
fn approve_btn_eid(base: u64) -> u64 { eid_key(base, "approve-btn") }
fn deny_btn_eid(base: u64) -> u64 { eid_key(base, "deny-btn") }
fn pause_btn_eid(base: u64) -> u64 { eid_key(base, "pause-btn") }
fn cancel_btn_eid(base: u64) -> u64 { eid_key(base, "cancel-btn") }
fn resume_btn_eid(base: u64) -> u64 { eid_key(base, "resume-btn") }
fn cancel_paused_btn_eid(base: u64) -> u64 { eid_key(base, "cancel-paused-btn") }
fn replay_btn_eid(base: u64) -> u64 { eid_key(base, "replay-run-btn") }
fn done_step_cnt_eid(base: u64) -> u64 { eid_key(base, "done-step-cnt") }
fn open_log_btn_eid(base: u64) -> u64 { eid_key(base, "open-log-btn") }
fn trace_log_phase_eid(base: u64) -> u64 { eid_key(base, "trace-log-phase") }
fn trace_log_fold_eid(base: u64) -> u64 { eid_key(base, "trace-log-fold") }
fn seg_eid(base: u64, step_id: const u8[:]) -> u64 { eid_key(base, str("seg-", step_id)) }
fn step_row_eid(base: u64, step_id: const u8[:]) -> u64 { eid_key(base, str("step-row-", step_id)) }
fn step_chk_eid(base: u64, step_id: const u8[:]) -> u64 { eid_key(base, str("st-chk-", step_id)) }
fn step_fold_phase_eid(base: u64, step_id: const u8[:]) -> u64 { eid_key(base, str("step-fold-phase-", step_id)) }
fn step_fold_eid(base: u64, step_id: const u8[:]) -> u64 { eid_key(base, str("step-fold-", step_id)) }
fn ftool_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("ftool-", idx)) }
fn ftool_lift_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("ftool-lift-", idx)) }
fn ftool_tip_phase_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("ftool-tip-phase-", idx)) }
fn ftool_tip_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("ftool-tip-", idx)) }

// --- UTF-8 Safe Bounded Buffer & Slice Helpers (libtcc -O2 Safe) ---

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

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

// --- Public Enums & Structs (1:1 Rust Parity) ---

enum MonitorState {
    Idle,
    Running,
    Waiting,
    Paused,
    Finished,
    Failed,
    Cancelled,
}

enum MonitorStepKind {
    Read,
    Search,
    Edit,
    Run,
    Think,
    Web,
}

enum MonitorStepState {
    Queued,
    Running,
    Done,
    Failed,
}

struct MonitoredAgent {
    name: u8[..64] = [],
    has_role: bool = false,
    role: u8[..96] = [],
    has_role_zh: bool = false,
    role_zh: u8[..96] = [],
    has_provider: bool = false,
    provider: u8[..48] = [],
}

struct MonitorStep {
    id: u8[..48] = [],
    label: u8[..96] = [],
    has_label_zh: bool = false,
    label_zh: u8[..96] = [],
    has_app: bool = false,
    app: u8[..48] = [],
    has_tool_name: bool = false,
    tool_name: u8[..48] = [],
    kind: MonitorStepKind = MonitorStepKind.Run,
    state: MonitorStepState = MonitorStepState.Done,
    took_ms: i64 = 1500,
    has_detail: bool = false,
    detail: u8[..160] = [],
    has_detail_zh: bool = false,
    detail_zh: u8[..160] = [],
    has_output: bool = false,
    output: u8[..160] = [],
}

struct MonitorAsk {
    title: u8[..96] = [],
    has_title_zh: bool = false,
    title_zh: u8[..96] = [],
    command: u8[..160] = [],
    has_app: bool = false,
    app: u8[..48] = [],
}

struct MonitorOutcome {
    has_diff: bool = false,
    added: i64 = 0,
    removed: i64 = 0,
    files: i64 = 0,
    has_note: bool = false,
    note: u8[..96] = [],
    has_note_zh: bool = false,
    note_zh: u8[..96] = [],
}

enum AgentMonitorEvent {
    Approved { ask: MonitorAsk },
    Denied { ask: MonitorAsk },
    Paused,
    Resumed,
    Cancelled,
    Retried,
    OpenLog,
    FoldChanged { folded: bool },
    StepInspected {
        has_id: bool,
        step_id: u8[..48],
    },
}

struct AgentMonitor {
    id_buf: u8[..64] = [],
    state: MonitorState = MonitorState.Waiting,
    agent: MonitoredAgent = MonitoredAgent {},
    steps: MonitorStep[..32] = [],
    has_ask: bool = true,
    ask: MonitorAsk = MonitorAsk {},
    has_outcome: bool = true,
    outcome: MonitorOutcome = MonitorOutcome {},
    has_error: bool = false,
    error_msg: u8[..160] = [],
    base_cost: f64 = 0.042,
    base_elapsed_secs: i64 = 8,
    folded: bool = false,
    log_open: bool = false,
    has_open_step: bool = false,
    open_step_id: u8[..48] = [],
    has_hovered_step: bool = false,
    hovered_step_id: u8[..48] = [],
    hovered_folded_tool: i64 = -1,
    loading: bool = false,
    empty: bool = false,
    started_at: f64 = 0.0,
    paused_accum_secs: f32 = 0.0,
    has_paused_since: bool = false,
    paused_since: f64 = 0.0,
    event_log: AgentMonitorEvent[..16] = [],
}

// --- MonitoredAgent Builders & Helpers ---

fn agent_new(name: const u8[:]) -> MonitoredAgent {
    MonitoredAgent {
        name: buf64(name),
        has_role: false,
        role: [],
        has_role_zh: false,
        role_zh: [],
        has_provider: false,
        provider: [],
    }
}

fn with_role(ag: MonitoredAgent, role: const u8[:], role_zh: const u8[:] = "") -> MonitoredAgent {
    var out = ag;
    out.has_role = role.len > 0;
    out.role = buf96(role);
    out.has_role_zh = role_zh.len > 0;
    out.role_zh = buf96(role_zh);
    out
}

fn with_provider(ag: MonitoredAgent, provider: const u8[:]) -> MonitoredAgent {
    var out = ag;
    out.has_provider = provider.len > 0;
    out.provider = buf48(provider);
    out
}

fn agent_display_role(ag: const MonitoredAgent&, zh: bool) -> const u8[:], bool {
    if !ag.has_role { return "", false; }
    if zh && ag.has_role_zh { return ag.role_zh, true; }
    return ag.role, true;
}

// --- MonitorStep Builders & Helpers ---

fn step_new(id: const u8[:], label: const u8[:], state: MonitorStepState) -> MonitorStep {
    MonitorStep {
        id: buf48(id),
        label: buf96(label),
        has_label_zh: false,
        label_zh: [],
        has_app: false,
        app: [],
        has_tool_name: false,
        tool_name: [],
        kind: MonitorStepKind.Run,
        state: state,
        took_ms: 1500,
        has_detail: false,
        detail: [],
        has_detail_zh: false,
        detail_zh: [],
        has_output: false,
        output: [],
    }
}

fn with_label_zh(st: MonitorStep, label_zh: const u8[:]) -> MonitorStep {
    var out = st;
    out.has_label_zh = label_zh.len > 0;
    out.label_zh = buf96(label_zh);
    out
}

fn with_app(st: MonitorStep, app: const u8[:], tool_name: const u8[:]) -> MonitorStep {
    var out = st;
    out.has_app = app.len > 0;
    out.app = buf48(app);
    out.has_tool_name = tool_name.len > 0;
    out.tool_name = buf48(tool_name);
    out
}

fn with_kind(st: MonitorStep, kind: MonitorStepKind) -> MonitorStep {
    var out = st;
    out.kind = kind;
    out
}

fn with_took_ms(st: MonitorStep, took_ms: i64) -> MonitorStep {
    var out = st;
    out.took_ms = max(0, took_ms);
    out
}

fn with_io_details(
    st: MonitorStep,
    detail: const u8[:],
    detail_zh: const u8[:],
    output: const u8[:],
) -> MonitorStep {
    var out = st;
    out.has_detail = detail.len > 0;
    out.detail = buf160(detail);
    out.has_detail_zh = detail_zh.len > 0;
    out.detail_zh = buf160(detail_zh);
    out.has_output = output.len > 0;
    out.output = buf160(output);
    out
}

fn step_display_label(st: const MonitorStep&, zh: bool) -> const u8[:] {
    if zh && st.has_label_zh { return st.label_zh; }
    st.label
}

fn step_display_detail(st: const MonitorStep&, zh: bool) -> const u8[:], bool {
    if !st.has_detail { return "", false; }
    if zh && st.has_detail_zh { return st.detail_zh, true; }
    return st.detail, true;
}

fn step_dedup_key(st: const MonitorStep&) -> const u8[:] {
    if st.has_app && st.app.len > 0 { return st.app; }
    st.id
}

// --- MonitorAsk Builders & Helpers ---

fn ask_new(title: const u8[:], command: const u8[:]) -> MonitorAsk {
    MonitorAsk {
        title: buf96(title),
        has_title_zh: false,
        title_zh: [],
        command: buf160(command),
        has_app: false,
        app: [],
    }
}

fn with_title_zh(ak: MonitorAsk, title_zh: const u8[:]) -> MonitorAsk {
    var out = ak;
    out.has_title_zh = title_zh.len > 0;
    out.title_zh = buf96(title_zh);
    out
}

fn with_app(ak: MonitorAsk, app: const u8[:]) -> MonitorAsk {
    var out = ak;
    out.has_app = app.len > 0;
    out.app = buf48(app);
    out
}

fn ask_display_title(ak: const MonitorAsk&, zh: bool) -> const u8[:] {
    if zh && ak.has_title_zh { return ak.title_zh; }
    ak.title
}

// --- MonitorOutcome Builders & Helpers ---

fn outcome_new(note: const u8[:], note_zh: const u8[:] = "") -> MonitorOutcome {
    MonitorOutcome {
        has_diff: false,
        added: 0,
        removed: 0,
        files: 0,
        has_note: note.len > 0,
        note: buf96(note),
        has_note_zh: note_zh.len > 0,
        note_zh: buf96(note_zh),
    }
}

fn with_diff(oc: MonitorOutcome, added: i64, removed: i64, files: i64) -> MonitorOutcome {
    var out = oc;
    out.has_diff = true;
    out.added = max(0, added);
    out.removed = max(0, removed);
    out.files = max(0, files);
    out
}

fn outcome_display_note(oc: const MonitorOutcome&, zh: bool) -> const u8[:], bool {
    if !oc.has_note { return "", false; }
    if zh && oc.has_note_zh { return oc.note_zh, true; }
    return oc.note, true;
}

// --- Public Compact Formatters (1:1 Rust Parity with Proper Rounding) ---

// Format milliseconds into compact step timing ("1.8s", "1.9s", "19s", "1:04").
fn format_step_duration(ms: i64) -> u8[..24] {
    var out: u8[..24] = [];
    let clamped = if ms < 0 { 0 } else { ms };
    if clamped < 10000 {
        let tenths = (clamped + 50) / 100;
        let whole = tenths / 10;
        let frac = tenths % 10;
        out.append(str(whole, ".", frac, "s"));
    } else if clamped < 60000 {
        out.append(str(clamped / 1000, "s"));
    } else {
        let secs = clamped / 1000;
        let mins = secs / 60;
        let rem = secs % 60;
        if rem < 10 {
            out.append(str(mins, ":0", rem));
        } else {
            out.append(str(mins, ":", rem));
        }
    }
    out
}

// Format elapsed seconds into a tabular `m:ss` live clock ("0:08", "1:24").
fn format_live_clock(secs: i64) -> u8[..24] {
    var out: u8[..24] = [];
    let clamped = if secs < 0 { 0 } else { secs };
    let mins = clamped / 60;
    let rem = clamped % 60;
    if rem < 10 {
        out.append(str(mins, ":0", rem));
    } else {
        out.append(str(mins, ":", rem));
    }
    out
}

fn format_cost_usd(cost: f64, decimals: i64) -> u8[..24] {
    var out: u8[..24] = [];
    let clamped = if cost < 0.0 { 0.0 } else { cost };
    if decimals == 2 {
        let cents = floor(clamped * 100.0 + 0.5) as i64;
        let dollars = cents / 100;
        let rem = cents % 100;
        if rem < 10 {
            out.append(str("$", dollars, ".0", rem));
        } else {
            out.append(str("$", dollars, ".", rem));
        }
    } else {
        let mills = floor(clamped * 1000.0 + 0.5) as i64;
        let dollars = mills / 1000;
        let rem = mills % 1000;
        if rem < 10 {
            out.append(str("$", dollars, ".00", rem));
        } else if rem < 100 {
            out.append(str("$", dollars, ".0", rem));
        } else {
            out.append(str("$", dollars, ".", rem));
        }
    }
    out
}

// --- State Visual Mappers (1:1 with agent_monitor.rs:71-118) ---

fn state_to_i64(st: MonitorState) -> i64 {
    match st {
        Idle => 0,
        Running => 1,
        Waiting => 2,
        Paused => 3,
        Finished => 4,
        Failed => 5,
        Cancelled => 6,
    }
}

fn state_pill_label(ui: const kui_ui::Ui&, st: MonitorState) -> const u8[:] {
    match st {
        Idle => kui::tr(ui, "Idle", "空闲"),
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待审批"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
        Finished => kui::tr(ui, "Finished", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Cancelled => kui::tr(ui, "Cancelled", "已取消"),
    }
}

fn state_pill_colors(st: MonitorState, p: kui::ProPalette) -> kgpui::Hsla, kgpui::Hsla {
    match st {
        Running => { return p.accent_soft, p.accent_info; },
        Waiting => { return p.amber_soft, p.amber_ink; },
        Finished => { return p.green_soft, p.green_ink; },
        Failed => { return p.red_soft, p.red_ink; },
        _ => { return p.chip, p.muted; },
    }
}

fn step_kind_icon(kind: MonitorStepKind) -> kui::ProIcon {
    match kind {
        Read => kui::ProIcon.PageDoc,
        Search => kui::ProIcon.Search,
        Edit => kui::ProIcon.Code,
        Run => kui::ProIcon.Terminal,
        Think => kui::ProIcon.Sparkles,
        Web => kui::ProIcon.Globe,
    }
}

// --- Default Dataset (1:1 with agent_monitor.rs:2047-2103) ---

fn default_steps() -> MonitorStep[..32] {
    var list: MonitorStep[..32] = [];
    list.push(
        step_new("issues", "Collected 14 issues", MonitorStepState.Done)
            .with_label_zh("收集 14 个里程碑问题")
            .with_app("linear", "Linear")
            .with_kind(MonitorStepKind.Read)
            .with_took_ms(1800)
            .with_io_details(
                "Queried closed milestone issues tagged for web-app v3.2.",
                "查询 web-app v3.2 里程碑下已关闭的全部问题单。",
                "linear issues list --milestone v3.2 -> 14 closed",
            ),
    );
    list.push(
        step_new("diff", "Compared v3.1…main", MonitorStepState.Done)
            .with_label_zh("比对 v3.1…main 提交差异")
            .with_app("github", "GitHub")
            .with_kind(MonitorStepKind.Search)
            .with_took_ms(2400)
            .with_io_details(
                "Inspected 28 merged commits and verified CI checks on main.",
                "检查 28 次合入提交并核验主干 CI 状态。",
                "gh api repos/kense/web-app/compare/v3.1.0...main -> +142 -28",
            ),
    );
    list.push(
        step_new("notes", "Drafted release notes", MonitorStepState.Done)
            .with_label_zh("撰写版本发布说明")
            .with_app("notion", "Notion")
            .with_kind(MonitorStepKind.Edit)
            .with_took_ms(3100)
            .with_io_details(
                "Grouped highlights, breaking changes, and contributor credits into RELEASE.md.",
                "将核心特性、变更项与贡献者整理生成 RELEASE.md。",
                "notion page export release-v3-2 -> RELEASE.md (64 lines)",
            ),
    );
    list.push(
        step_new("ship", "Publishing release v3.2.0", MonitorStepState.Queued)
            .with_label_zh("发布正式版 v3.2.0")
            .with_app("github", "GitHub")
            .with_kind(MonitorStepKind.Run)
            .with_took_ms(2100)
            .with_io_details(
                "Created annotated tag v3.2.0 and uploaded signed release artifacts.",
                "创建签名标签 v3.2.0 并上传构建产物。",
                "gh release create v3.2.0 --latest -> https://github.com/kense/web-app/releases/v3.2.0",
            ),
    );
    list.push(
        step_new("announce", "Posted ship note to #releases", MonitorStepState.Queued)
            .with_label_zh("向 #releases 频道同步上线通知")
            .with_app("slack", "Slack")
            .with_kind(MonitorStepKind.Web)
            .with_took_ms(1200)
            .with_io_details(
                "Notified engineering and support channels with the v3.2 changelog link.",
                "向研发与支持频道发送 v3.2 更新日志摘要。",
                "slack chat.postMessage #releases -> ts 1732409812.0042",
            ),
    );
    list
}

// --- Deduplicated Folded Tool Collection (Latest Step Replaces Earlier Same-App Step) ---

fn collect_folded_tools(items: const MonitorStep[:]) -> MonitorStep[..32] {
    var used: MonitorStep[..32] = [];
    var idx: i64 = 0;
    while idx < items.len {
        let st = items[idx];
        if st.state == MonitorStepState.Done || st.state == MonitorStepState.Running {
            let key = step_dedup_key(st);
            var found_pos: i64 = -1;
            var pos: i64 = 0;
            while pos < used.len {
                if bytes_eq(step_dedup_key(used[pos]), key) {
                    found_pos = pos;
                    break;
                }
                pos += 1;
            }
            if found_pos >= 0 {
                used[found_pos] = st;
            } else if used.len < MAX_STEPS {
                used.push(st);
            }
        }
        idx += 1;
    }
    used
}

// --- Internal Event Queue Helper ---

fn push_event(am: AgentMonitor&, ev: AgentMonitorEvent) {
    if am.event_log.len >= MAX_EVENTS {
        var shift: i64 = 0;
        while shift + 1 < am.event_log.len {
            am.event_log[shift] = am.event_log[shift + 1];
            shift += 1;
        }
        am.event_log.resize(MAX_EVENTS - 1);
    }
    am.event_log.push(ev);
}

// --- Public Constructor, Builders, Getters & Mutators (1:1 Rust Parity) ---

fn monitor_new(id: const u8[:] = "release-monitor") -> AgentMonitor {
    let clean_id = if id.len > 0 { id } else { "release-monitor" };
    AgentMonitor {
        id_buf: buf64(clean_id),
        state: MonitorState.Waiting,
        agent: agent_new("Claude Opus 5.5")
            .with_role("Release agent · web-app v3.2", "发布智能体 · web-app v3.2")
            .with_provider("claude"),
        steps: default_steps(),
        has_ask: true,
        ask: ask_new(
            "Ready to ship release",
            "gh release create v3.2.0 --latest --notes-file RELEASE.md",
        )
            .with_title_zh("准备发布正式版本")
            .with_app("github"),
        has_outcome: true,
        outcome: outcome_new(
            "v3.2.0 is live · 14 changes shipped",
            "v3.2.0 已上线 · 共交付 14 项变更",
        )
            .with_diff(142, 28, 6),
        has_error: false,
        error_msg: [],
        base_cost: 0.042,
        base_elapsed_secs: 8,
        folded: false,
        log_open: false,
        has_open_step: false,
        open_step_id: [],
        has_hovered_step: false,
        hovered_step_id: [],
        hovered_folded_tool: -1,
        loading: false,
        empty: false,
        started_at: kui_ui::now_secs(),
        paused_accum_secs: 0.0,
        has_paused_since: false,
        paused_since: 0.0,
        event_log: [],
    }
}

fn new(id: const u8[:] = "release-monitor") -> AgentMonitor {
    monitor_new(id)
}

fn with_state(am: AgentMonitor, st: MonitorState) -> AgentMonitor {
    var out = am;
    out.state = st;
    if st == MonitorState.Paused {
        out.has_paused_since = true;
        out.paused_since = out.started_at;
    } else {
        out.has_paused_since = false;
    }
    out
}

fn with_agent(am: AgentMonitor, ag: MonitoredAgent) -> AgentMonitor {
    var out = am;
    out.agent = ag;
    out
}

fn with_steps(am: AgentMonitor, items: const MonitorStep[:]) -> AgentMonitor {
    var out = am;
    out.steps.resize(0);
    let n = min(items.len, MAX_STEPS);
    var idx: i64 = 0;
    while idx < n {
        out.steps.push(items[idx]);
        idx += 1;
    }
    out
}

fn with_ask(am: AgentMonitor, ak: MonitorAsk) -> AgentMonitor {
    var out = am;
    out.has_ask = true;
    out.ask = ak;
    out
}

fn without_ask(am: AgentMonitor) -> AgentMonitor {
    var out = am;
    out.has_ask = false;
    out.ask = MonitorAsk {};
    out
}

fn with_outcome(am: AgentMonitor, oc: MonitorOutcome) -> AgentMonitor {
    var out = am;
    out.has_outcome = true;
    out.outcome = oc;
    out
}

fn without_outcome(am: AgentMonitor) -> AgentMonitor {
    var out = am;
    out.has_outcome = false;
    out.outcome = MonitorOutcome {};
    out
}

fn with_error(am: AgentMonitor, err: const u8[:]) -> AgentMonitor {
    var out = am;
    out.has_error = err.len > 0;
    out.error_msg = buf160(err);
    out
}

fn with_cost(am: AgentMonitor, cost: f64) -> AgentMonitor {
    var out = am;
    out.base_cost = if cost < 0.0 { 0.0 } else { cost };
    out
}

fn with_default_folded(am: AgentMonitor, folded: bool) -> AgentMonitor {
    var out = am;
    out.folded = folded;
    out
}

fn with_loading(am: AgentMonitor, loading: bool) -> AgentMonitor {
    var out = am;
    out.loading = loading;
    out
}

fn with_empty(am: AgentMonitor, empty: bool) -> AgentMonitor {
    var out = am;
    out.empty = empty;
    out
}

fn id_str(am: const AgentMonitor&) -> const u8[:] {
    if am.id_buf.len > 0 { return am.id_buf; }
    "release-monitor"
}

fn state(am: const AgentMonitor&) -> MonitorState {
    am.state
}

fn is_folded(am: const AgentMonitor&) -> bool {
    am.folded
}

fn is_log_open(am: const AgentMonitor&) -> bool {
    am.log_open
}

fn is_loading(am: const AgentMonitor&) -> bool {
    am.loading
}

fn is_empty(am: const AgentMonitor&) -> bool {
    am.empty
}

fn steps(am: const AgentMonitor&) -> const MonitorStep[:] {
    am.steps
}

fn open_step(am: const AgentMonitor&) -> const u8[:], bool {
    if am.has_open_step { return am.open_step_id, true; }
    return "", false;
}

fn events(am: const AgentMonitor&) -> const AgentMonitorEvent[:] {
    am.event_log
}

fn clear_events(am: AgentMonitor&) {
    am.event_log.resize(0);
}

fn set_folded(am: AgentMonitor&, folded: bool) {
    if am.folded != folded {
        am.folded = folded;
        if !folded {
            am.hovered_folded_tool = -1;
        }
        push_event(am, AgentMonitorEvent.FoldChanged { folded: folded });
    }
}

// Approve the pending `MonitorAsk`, executing the gated step and advancing the run dynamically.
fn approve(am: AgentMonitor&) -> bool {
    if am.state != MonitorState.Waiting {
        return false;
    }
    let ask_val = if am.has_ask {
        am.ask
    } else {
        ask_new("Approved action", "gh release create v3.2.0")
    };
    var idx: i64 = 0;
    while idx < am.steps.len {
        if am.steps[idx].state == MonitorStepState.Running {
            am.steps[idx].state = MonitorStepState.Done;
        }
        idx += 1;
    }
    var found_queued = false;
    var q_idx: i64 = 0;
    while q_idx < am.steps.len {
        if am.steps[q_idx].state == MonitorStepState.Queued {
            am.steps[q_idx].state = MonitorStepState.Running;
            found_queued = true;
            break;
        }
        q_idx += 1;
    }
    if found_queued {
        am.state = MonitorState.Running;
    } else {
        am.state = MonitorState.Finished;
    }
    am.base_cost += 0.014;
    push_event(am, AgentMonitorEvent.Approved { ask: ask_val });
    true
}

// Deny the pending `MonitorAsk`, halting the gated command safely.
fn deny(am: AgentMonitor&) -> bool {
    if am.state != MonitorState.Waiting {
        return false;
    }
    let ask_val = if am.has_ask {
        am.ask
    } else {
        ask_new("Declined action", "gh release create v3.2.0")
    };
    am.state = MonitorState.Cancelled;
    am.has_paused_since = false;
    push_event(am, AgentMonitorEvent.Denied { ask: ask_val });
    true
}

// Pause a running agent, freezing the live clock without resetting it.
fn pause(am: AgentMonitor&) {
    if am.state == MonitorState.Running {
        am.state = MonitorState.Paused;
        am.has_paused_since = true;
        am.paused_since = kui_ui::now_secs();
        push_event(am, AgentMonitorEvent.Paused);
    }
}

// Resume a paused agent, accumulating the paused duration so elapsed continues smoothly.
fn resume(am: AgentMonitor&) {
    if am.state == MonitorState.Paused {
        if am.has_paused_since {
            let delta = max(0.0, (kui_ui::now_secs() - am.paused_since) as f32);
            am.paused_accum_secs += delta;
            am.has_paused_since = false;
        }
        am.state = MonitorState.Running;
        push_event(am, AgentMonitorEvent.Resumed);
    }
}

// Cancel an active, paused, or waiting run.
fn cancel(am: AgentMonitor&) {
    if am.state == MonitorState.Running
        || am.state == MonitorState.Paused
        || am.state == MonitorState.Waiting
    {
        am.state = MonitorState.Cancelled;
        am.has_paused_since = false;
        push_event(am, AgentMonitorEvent.Cancelled);
    }
}

// Reset and replay the release run from Waiting.
fn retry_or_replay(am: AgentMonitor&) {
    am.steps = default_steps();
    am.state = MonitorState.Waiting;
    am.base_cost = 0.042;
    am.has_open_step = false;
    am.open_step_id.resize(0);
    am.started_at = kui_ui::now_secs();
    am.paused_accum_secs = 0.0;
    am.has_paused_since = false;
    am.paused_since = 0.0;
    push_event(am, AgentMonitorEvent.Retried);
}

fn toggle_step_inspected(am: AgentMonitor&, step_id: const u8[:]) {
    if am.has_open_step && bytes_eq(am.open_step_id, step_id) {
        am.has_open_step = false;
        am.open_step_id.resize(0);
        push_event(am, AgentMonitorEvent.StepInspected {
            has_id: false,
            step_id: [],
        });
    } else {
        am.has_open_step = true;
        am.open_step_id = buf48(step_id);
        push_event(am, AgentMonitorEvent.StepInspected {
            has_id: true,
            step_id: am.open_step_id,
        });
    }
}

fn toggle_log(am: AgentMonitor&) {
    am.log_open = !am.log_open;
    push_event(am, AgentMonitorEvent.OpenLog);
}

// Elapsed seconds with real paused clock accumulation (1:1 with agent_monitor.rs:699-714).
fn active_elapsed_secs(am: const AgentMonitor&, reduced: bool) -> f32 {
    if reduced {
        return am.base_elapsed_secs;
    }
    let now_s = kui_ui::now_secs();
    let raw = max(0.0, (now_s - am.started_at) as f32);
    let cur_paused: f32 = if am.has_paused_since {
        max(0.0, (now_s - am.paused_since) as f32)
    } else {
        0.0
    };
    let net = max(0.0, raw - am.paused_accum_secs - cur_paused);
    match am.state {
        Running => am.base_elapsed_secs + net,
        Waiting => am.base_elapsed_secs + net,
        Paused => am.base_elapsed_secs + net,
        Finished => 19.0,
        _ => am.base_elapsed_secs,
    }
}

// --- Shared Visual Primitives (1:1 with pro_chrome.rs) ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn build_action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    ico: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));

    var rest_bg = p.card;
    var hover_bg = p.chip_hover;
    var fg = p.ink;
    var bdr = p.line_strong;

    if style_kind == kui::ProBtnStyle.Primary {
        rest_bg = p.primary;
        hover_bg = kui::pro_mix_color(p.primary, p.on_primary, 0.12);
        fg = p.on_primary;
        bdr = kgpui::transparent_black();
    } else if style_kind == kui::ProBtnStyle.Ghost {
        rest_bg = kgpui::transparent_black();
        hover_bg = p.hover;
        fg = kui::pro_mix_color(p.text, p.ink, hov * 0.85);
        bdr = kgpui::transparent_black();
    } else if style_kind == kui::ProBtnStyle.Danger {
        rest_bg = p.red_soft;
        hover_bg = p.red.opacity(0.22);
        fg = p.red_ink;
        bdr = p.red.opacity(0.28);
    }

    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, hov);
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var inner = kui_ui::div(ui)
        .relative()
        .top(dy)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0);
    if has_icon {
        inner = inner.child(kui::pro_icon(ui, ico, 13.0, fg).flex_none());
    }
    inner = inner.child(
        kui_ui::text_el(ui, label)
            .text_size(12.5)
            .font_medium()
            .text_color(fg)
            .whitespace_nowrap(),
    );

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .flex_none()
        .rounded(7.0)
        .bg(bg_c)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus);
    if bdr.a > 0.001 {
        btn = btn.border_1().border_color(bdr);
    }
    btn.child(inner)
}

fn build_tactile_shell(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    force_hover: bool,
    full_w: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let is_hov = ui.is_hovered(eid) || force_hover;
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), is_hov);
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var shell = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .tab_index(0)
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if rest_border.a > 0.001 || hover_border.a > 0.001 || bdr_c.a > 0.001 {
        shell = shell.border_1().border_color(bdr_c);
    }
    var inner = kui_ui::div(ui).relative().top(dy);
    if full_w {
        inner = inner.w_full();
    }
    shell.child(inner.child(content))
}

fn render_step_mark(ui: kui_ui::Ui&, st: const MonitorStep&, side: f32, p: kui::ProPalette) -> kui_ui::El {
    if st.has_app && st.app.len > 0 {
        return kui::pro_app_tile(ui, st.app, side);
    }
    let rad = clamp(side * 0.28, 4.0, 6.0);
    let ico_sz = max(side * 0.62, 10.0);
    kui_ui::div(ui)
        .size(side)
        .flex_none()
        .rounded(rad)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, step_kind_icon(st.kind), ico_sz, p.muted))
}

fn render_agent_mark(
    ui: kui_ui::Ui&,
    ag: const MonitoredAgent&,
    side: f32,
    live_ticking: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    if ag.has_provider && ag.provider.len > 0 {
        return kui::pro_app_tile(ui, ag.provider, side);
    }
    let seed = str(ag.name, " claude");
    kui::agent_avatar(ui, seed, side, p.accent_info, live_ticking)
}

fn render_rolling_usd(
    ui: kui_ui::Ui&,
    eid: u64,
    cost: f64,
    decimals: i64,
    size_px: f32,
    color: kgpui::Hsla,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, eid, cost);
    let txt = format_cost_usd(shown, decimals);
    kui_ui::text_el(ui, txt)
        .relative()
        .top(dy)
        .flex_none()
        .text_size(size_px)
        .font_medium()
        .text_color(color)
        .whitespace_nowrap()
}

fn render_rolling_int(
    ui: kui_ui::Ui&,
    eid: u64,
    val: i64,
    prefix: const u8[:],
    suffix: const u8[:],
    size_px: f32,
    color: kgpui::Hsla,
    medium: bool,
) -> kui_ui::El {
    let shown, dy = kui::pro_rolling_value(ui, eid, val);
    let rounded = max(0, floor(shown + 0.5) as i64);
    var txt_el = kui_ui::text_el(ui, str(prefix, rounded, suffix))
        .relative()
        .top(dy)
        .flex_none()
        .text_size(size_px)
        .text_color(color)
        .whitespace_nowrap();
    if medium {
        txt_el = txt_el.font_medium();
    }
    txt_el
}

// --- Pre-Render Interaction Handling (Zero 1-Frame Lag + Native Keyboard) ---

fn handle_folded_interactions(am: AgentMonitor&, ui: kui_ui::Ui&, base: u64, key_activate: bool) {
    let used_tools = collect_folded_tools(am.steps);
    var hovered_idx: i64 = -1;
    var clicked_tool = false;
    var idx: i64 = 0;
    while idx < used_tools.len {
        let tid = ftool_eid(base, idx);
        if ui.is_hovered(tid) {
            hovered_idx = idx;
        }
        if ui.was_clicked(tid) {
            clicked_tool = true;
        }
        idx += 1;
    }
    am.hovered_folded_tool = hovered_idx;

    let bar_eid = folded_bar_eid(base);
    if ui.was_clicked(bar_eid) || clicked_tool || (ui.is_focused(bar_eid) && key_activate) {
        am.set_folded(false);
    }
}

fn handle_expanded_interactions(
    am: AgentMonitor&,
    ui: kui_ui::Ui&,
    base: u64,
    key_return: bool,
    key_space: bool,
    key_escape: bool,
) {
    let key_activate = key_return || key_space;
    var handled_key = false;

    // 1. Fold-away button
    let fold_eid = fold_away_eid(base);
    if ui.was_clicked(fold_eid) || (ui.is_focused(fold_eid) && key_activate) {
        am.set_folded(true);
        return;
    }

    // 2. Footer state-dependent action buttons (pointer clicks + focused keyboard activation)
    let cur_state = am.state;
    if cur_state == MonitorState.Waiting {
        let app_eid = approve_btn_eid(base);
        let den_eid = deny_btn_eid(base);
        if ui.was_clicked(app_eid) || (ui.is_focused(app_eid) && key_activate) {
            am.approve();
            handled_key = true;
        } else if ui.was_clicked(den_eid) || (ui.is_focused(den_eid) && key_activate) {
            am.deny();
            handled_key = true;
        }
    } else if cur_state == MonitorState.Running {
        let pau_eid = pause_btn_eid(base);
        let can_eid = cancel_btn_eid(base);
        if ui.was_clicked(pau_eid) || (ui.is_focused(pau_eid) && key_activate) {
            am.pause();
            handled_key = true;
        } else if ui.was_clicked(can_eid) || (ui.is_focused(can_eid) && key_activate) {
            am.cancel();
            handled_key = true;
        }
    } else if cur_state == MonitorState.Paused {
        let res_eid = resume_btn_eid(base);
        let can_p_eid = cancel_paused_btn_eid(base);
        if ui.was_clicked(res_eid) || (ui.is_focused(res_eid) && key_activate) {
            am.resume();
            handled_key = true;
        } else if ui.was_clicked(can_p_eid) || (ui.is_focused(can_p_eid) && key_activate) {
            am.cancel();
            handled_key = true;
        }
    } else {
        let rep_eid = replay_btn_eid(base);
        if ui.was_clicked(rep_eid) || (ui.is_focused(rep_eid) && key_activate) {
            am.retry_or_replay();
            handled_key = true;
        }
    }

    // 3. Log drawer toggle
    let log_eid = open_log_btn_eid(base);
    if ui.was_clicked(log_eid) || (ui.is_focused(log_eid) && key_activate) {
        am.toggle_log();
        handled_key = true;
    }

    // 4. Time-strip segments & completed step rows (click + keyboard activation + hover)
    var hov_found = false;
    var hov_buf: u8[..48] = [];
    var idx: i64 = 0;
    while idx < am.steps.len {
        let sid = am.steps[idx].id;
        let s_eid = seg_eid(base, sid);
        let r_eid = step_row_eid(base, sid);
        if ui.is_hovered(s_eid) || ui.is_hovered(r_eid) {
            hov_found = true;
            hov_buf = sid;
        }
        if ui.was_clicked(s_eid) || ui.was_clicked(r_eid) || (ui.is_focused(r_eid) && key_activate) {
            am.toggle_step_inspected(sid);
            handled_key = true;
        }
        idx += 1;
    }
    am.has_hovered_step = hov_found;
    if hov_found {
        am.hovered_step_id = hov_buf;
    } else {
        am.hovered_step_id.resize(0);
    }

    // 5. Card-level keyboard shortcuts (1:1 with agent_monitor.rs:1033-1051)
    if !handled_key {
        if key_return && am.state == MonitorState.Waiting {
            am.approve();
        } else if key_escape && am.has_open_step {
            am.has_open_step = false;
            am.open_step_id.resize(0);
            push_event(am, AgentMonitorEvent.StepInspected {
                has_id: false,
                step_id: [],
            });
        } else if key_escape && am.state == MonitorState.Waiting {
            am.deny();
        }
    }
}

// --- Modular UI Section Builders (libtcc -O2 Safe) ---

fn build_loading_view(
    ui: kui_ui::Ui&,
    base: u64,
    agent_name: const u8[:],
    card_bg: kgpui::Hsla,
    started_at: f64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    if !rm {
        ui.request_animation_frame();
    }
    let raw_phase = max(0.0, (kui_ui::now_secs() - started_at) as f32) * 0.9;
    let phase = raw_phase - floor(raw_phase);

    let bar1 = kui::pro_skeleton_bar_shimmer(ui, 220.0, 22.0, 6.0, phase).w_full().max_w(220.0);
    let bar2 = kui::pro_skeleton_bar_shimmer(ui, 340.0, 36.0, 8.0, phase + 0.15).w_full().max_w(340.0);
    let bar3 = kui::pro_skeleton_bar_shimmer(ui, 340.0, 6.0, 3.0, phase + 0.30).w_full().max_w(340.0);
    let bar4 = kui::pro_skeleton_bar_shimmer(ui, 300.0, 24.0, 6.0, phase + 0.45).w_full().max_w(300.0);

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(agent_name)
        .w_full()
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(loading_card_eid(base))
                .w_full()
                .max_w(384.0)
                .p(14.0)
                .rounded(14.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(10.0)
                .child(bar1)
                .child(bar2)
                .child(bar3)
                .child(bar4),
        )
}

fn build_empty_view(
    ui: kui_ui::Ui&,
    base: u64,
    agent_name: const u8[:],
    card_bg: kgpui::Hsla,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let cta_btn = build_action_btn(
        ui,
        start_monitor_eid(base),
        kui::tr(ui, "Load release run", "加载发布任务"),
        false,
        kui::ProIcon.Activity,
        kui::ProBtnStyle.Secondary,
        p,
        rm,
    );

    let empty_inner = kui_ui::div(ui)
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
                .child(kui::pro_icon(ui, kui::ProIcon.Activity, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No active agent run", "暂无运行中的智能体"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Attach an agent run to supervise its tools, cost, and command approvals.",
                    "绑定智能体任务即可监督工具耗时、实时账单与敏感命令审批。",
                ),
            )
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center(),
        )
        .child(kui_ui::div(ui).pt(4.0).child(cta_btn));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(agent_name)
        .w_full()
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .id_u64(empty_card_eid(base))
                .w_full()
                .max_w(384.0)
                .rounded(14.0)
                .bg(card_bg)
                .border_1()
                .border_color(p.line)
                .child(empty_inner),
        )
}

fn build_folded_tools_stack(
    ui: kui_ui::Ui&,
    base: u64,
    used_steps: const MonitorStep[:],
    cur_state: MonitorState,
    hovered_tool: i64,
    zh: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var stack = kui_ui::div(ui).flex_row().items_center().flex_none();
    let total_tools = used_steps.len;
    var idx: i64 = 0;
    while idx < total_tools {
        let st = used_steps[idx];
        let is_last = idx + 1 == total_tools;
        let hovered = hovered_tool == idx;
        let lift = kui::pro_spring_f32(
            ui,
            ftool_lift_eid(base, idx),
            if hovered { -3.0 } else { 0.0 },
            0.18,
        );
        let tip_amt = kui::pro_phase(ui, ftool_tip_phase_eid(base, idx), hovered, 0.20, 0.15);
        let mark = render_step_mark(ui, st, 22.0, p);
        let icon_opacity: f32 = if is_last || hovered || cur_state == MonitorState.Finished {
            1.0
        } else {
            0.68
        };

        var wrap = kui_ui::div(ui)
            .id_u64(ftool_eid(base, idx))
            .relative()
            .top(lift)
            .flex_none()
            .opacity(icon_opacity)
            .child(mark);
        if idx > 0 {
            wrap = wrap.ml(-5.0);
        }

        if hovered || tip_amt > 0.003 {
            let step_lbl = step_display_label(st, zh);
            let took_str = format_step_duration(st.took_ms);
            let dy = 5.0 * (1.0 - tip_amt);
            let tip_card = kui_ui::div(ui)
                .id_u64(ftool_tip_eid(base, idx))
                .relative()
                .top(dy)
                .opacity(tip_amt)
                .px_pad(8.5)
                .py_pad(5.0)
                .rounded(7.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(1.0)
                .child(
                    kui_ui::text_el(ui, step_lbl)
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.strong)
                        .whitespace_nowrap(),
                )
                .child(
                    kui_ui::text_el(ui, took_str)
                        .text_size(10.5)
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                );
            wrap = wrap.child(
                kui_ui::div(ui)
                    .absolute()
                    .bottom(30.0)
                    .left(-40.0)
                    .overlay()
                    .z_index(20)
                    .child(tip_card),
            );
        }

        stack = stack.child(wrap);
        idx += 1;
    }
    stack
}

fn build_folded_bar_view(
    ui: kui_ui::Ui&,
    am: const AgentMonitor&,
    base: u64,
    elapsed_s: f32,
    live_cost: f64,
    live_ticking: bool,
    card_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let lead_mark = render_agent_mark(ui, am.agent, 24.0, live_ticking, p);
    let used_steps = collect_folded_tools(am.steps);
    let tools_stack = build_folded_tools_stack(
        ui,
        base,
        used_steps,
        am.state,
        am.hovered_folded_tool,
        zh,
        p,
    );

    let pill_bg, pill_fg = state_pill_colors(am.state, p);
    let pill_lbl = state_pill_label(ui, am.state);
    let clock_str = format_live_clock(elapsed_s as i64);
    let aria_fold = str(
        am.agent.name,
        " – ",
        pill_lbl,
        " (",
        kui::tr(ui, "Click to expand", "点击展开监督卡片"),
        ")",
    );

    let bar_body = kui_ui::div(ui)
        .h(44.0)
        .pl(10.0)
        .pr(12.0)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(lead_mark)
        .child(
            kui_ui::text_el(ui, am.agent.name)
                .max_w(140.0)
                .truncate()
                .text_size(12.5)
                .font_medium()
                .text_color(p.strong),
        )
        .child(tools_stack)
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::text_el(ui, str(clock_str, " ·"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                )
                .child(render_rolling_usd(ui, fold_cost_eid(base), live_cost, 2, 12.0, p.ink)),
        )
        .child(
            kui_ui::div(ui)
                .h(22.0)
                .px_pad(7.0)
                .rounded(6.0)
                .bg(pill_bg)
                .flex_none()
                .flex_row()
                .items_center()
                .child(kui::pro_swap_label(ui, fold_pill_lbl_eid(base), pill_lbl, 11.5, pill_fg, true)),
        )
        .child(kui_ui::svg_el(ui, FOLD_OUT_SVG, 12.0, 16.0, p.muted).flex_none());

    let bar = build_tactile_shell(
        ui,
        folded_bar_eid(base),
        aria_fold,
        13.0,
        card_bg,
        p.subtle,
        p.line,
        p.line_strong,
        false,
        am.hovered_folded_tool >= 0,
        false,
        bar_body,
        p,
        rm,
    )
        .flex_none()
        .shadow(pro_card_shadow_token(p.dark));

    let transitioned = kui::pro_view_transition(
        ui,
        fold_shell_tx_eid(base),
        1,
        kui_ui::div(ui).w_full().flex_row().justify_center().child(bar),
    );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(am.agent.name)
        .w_full()
        .py_pad(24.0)
        .flex_col()
        .items_center()
        .child(transitioned)
}

fn build_well_section(
    ui: kui_ui::Ui&,
    am: const AgentMonitor&,
    base: u64,
    clock_str: const u8[:],
    lane_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var well_raw = kui_ui::div(ui).w_full();

    if am.state == MonitorState.Waiting {
        let ask_val = if am.has_ask {
            am.ask
        } else {
            ask_new("Ready to ship", "gh release create v3.2.0 --latest").with_app("github")
        };
        let ask_mark = if ask_val.has_app && ask_val.app.len > 0 {
            kui::pro_app_tile(ui, ask_val.app, 22.0)
        } else {
            kui_ui::div(ui)
                .size(22.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.logo_tile)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Terminal, 13.0, p.amber_ink))
        };
        let ask_title = ask_display_title(ask_val, zh);

        well_raw = kui_ui::div(ui)
            .w_full()
            .p(9.5)
            .rounded(9.0)
            .bg(p.amber_soft)
            .border_1()
            .border_color(p.amber.opacity(0.28))
            .flex_col()
            .gap(7.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .child(ask_mark)
                    .child(
                        kui_ui::text_el(ui, ask_title)
                            .flex_1()
                            .min_w_0()
                            .truncate()
                            .text_size(12.0)
                            .font_semibold()
                            .text_color(p.ink),
                    )
                    .child(
                        kui_ui::text_el(ui, clock_str)
                            .flex_none()
                            .text_size(11.5)
                            .text_color(p.amber_ink)
                            .whitespace_nowrap(),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .px_pad(8.5)
                    .py_pad(6.0)
                    .rounded(6.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .overflow_hidden()
                    .child(
                        kui_ui::text_el(ui, ask_val.command)
                            .id_u64(ask_cmd_eid(base))
                            .w_full()
                            .min_w_0()
                            .font_mono()
                            .truncate()
                            .text_size(11.0)
                            .text_color(p.ink),
                    ),
            );
    } else if am.state == MonitorState.Finished {
        let raw_note, has_note = outcome_display_note(am.outcome, zh);
        let note_str: const u8[:] = if am.has_outcome && has_note {
            raw_note
        } else {
            kui::tr(ui, "Run finished cleanly", "智能体任务已顺利完成")
        };

        var done_row = kui_ui::div(ui)
            .w_full()
            .h(36.0)
            .px_pad(10.0)
            .rounded(8.0)
            .bg(p.green_soft)
            .flex_row()
            .items_center()
            .gap(7.0)
            .child(kui::pro_check_draw(ui, well_done_chk_eid(base), true, 15.0, false, p.green))
            .child(
                kui_ui::text_el(ui, note_str)
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.ink),
            );

        if am.has_outcome && am.outcome.has_diff {
            done_row = done_row.child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(render_rolling_int(
                        ui,
                        well_add_eid(base),
                        am.outcome.added,
                        "+",
                        "",
                        11.5,
                        p.green_ink,
                        true,
                    ))
                    .child(render_rolling_int(
                        ui,
                        well_rem_eid(base),
                        am.outcome.removed,
                        "-",
                        "",
                        11.5,
                        p.red_ink,
                        true,
                    )),
            );
        }

        well_raw = done_row.child(
            kui_ui::text_el(ui, "19s")
                .flex_none()
                .text_size(11.5)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );
    } else if am.state == MonitorState.Failed || am.state == MonitorState.Cancelled {
        let is_fail = am.state == MonitorState.Failed;
        let msg: const u8[:] = if is_fail {
            if am.has_error && am.error_msg.len > 0 {
                am.error_msg
            } else {
                kui::tr(ui, "Command exited with status 1", "命令执行异常退出")
            }
        } else {
            kui::tr(ui, "Run stopped before shipping", "任务已在发布前终止")
        };

        well_raw = kui_ui::div(ui)
            .w_full()
            .h(36.0)
            .px_pad(10.0)
            .rounded(8.0)
            .bg(if is_fail { p.red_soft } else { lane_bg })
            .flex_row()
            .items_center()
            .gap(7.0)
            .child(
                kui_ui::div(ui)
                    .size(6.0)
                    .rounded(2.0)
                    .bg(if is_fail { p.red } else { p.muted })
                    .flex_none(),
            )
            .child(
                kui_ui::text_el(ui, msg)
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .text_size(12.0)
                    .text_color(if is_fail { p.red_ink } else { p.muted }),
            )
            .child(
                kui_ui::text_el(ui, clock_str)
                    .flex_none()
                    .text_size(11.5)
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            );
    } else {
        var active_idx: i64 = -1;
        var idx: i64 = 0;
        while idx < am.steps.len {
            if am.steps[idx].state == MonitorStepState.Running {
                active_idx = idx;
                break;
            }
            idx += 1;
        }
        if active_idx < 0 && am.steps.len > 0 {
            active_idx = am.steps.len - 1;
        }

        let shimmer_on = am.state == MonitorState.Running;
        var row = kui_ui::div(ui)
            .w_full()
            .h(36.0)
            .pl(7.0)
            .pr(10.0)
            .rounded(8.0)
            .bg(lane_bg)
            .flex_row()
            .items_center()
            .gap(8.0);

        if active_idx >= 0 {
            row = row.child(render_step_mark(ui, am.steps[active_idx], 22.0, p));
        }
        let task_lbl: const u8[:] = if active_idx >= 0 {
            step_display_label(am.steps[active_idx], zh)
        } else {
            kui::tr(ui, "Working…", "正在执行…")
        };

        let lbl_el = if shimmer_on {
            kui::pro_shimmer_text(
                ui,
                well_shimmer_eid(base),
                task_lbl,
                p.ink,
                p.accent_info,
                12.0,
                17.0,
            )
        } else {
            kui_ui::text_el(ui, task_lbl)
                .text_size(12.0)
                .line_height(17.0)
                .font_medium()
                .text_color(p.ink)
                .truncate()
        };

        well_raw = row
            .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(lbl_el))
            .child(
                kui_ui::text_el(ui, clock_str)
                    .flex_none()
                    .text_size(12.0)
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            );
    }

    kui::pro_view_transition(ui, well_tx_eid(base), state_to_i64(am.state), well_raw)
}

fn build_time_strip(
    ui: kui_ui::Ui&,
    am: const AgentMonitor&,
    base: u64,
    p: kui::ProPalette,
) -> kui_ui::El {
    var total_ms: f32 = 0.0;
    var idx: i64 = 0;
    while idx < am.steps.len {
        let st = am.steps[idx];
        if st.state != MonitorStepState.Queued {
            total_ms += max(400, st.took_ms);
        }
        idx += 1;
    }
    if total_ms < 1.0 {
        total_ms = 1.0;
    }

    let any_hover = am.has_hovered_step || am.has_open_step;
    var strip = kui_ui::div(ui)
        .id_u64(time_strip_eid(base))
        .role(kgpui::Role.Image)
        .aria_label(kui::tr(ui, "Step duration breakdown", "各步骤耗时占比条"))
        .w_full()
        .h(6.0)
        .flex_row()
        .items_center()
        .gap(2.5);

    var s_idx: i64 = 0;
    while s_idx < am.steps.len {
        let seg = am.steps[s_idx];
        if seg.state != MonitorStepState.Queued {
            let hot = (am.has_hovered_step && bytes_eq(am.hovered_step_id, seg.id))
                || (am.has_open_step && bytes_eq(am.open_step_id, seg.id));
            let frac = clamp(max(400, seg.took_ms) / total_ms, 0.08, 1.0);
            var base_col = p.ink.opacity(if hot { 0.42 } else { 0.14 });
            if am.state == MonitorState.Finished && seg.state != MonitorStepState.Failed {
                base_col = p.green.opacity(if hot { 0.72 } else { 0.36 });
            } else if seg.state == MonitorStepState.Running {
                base_col = p.blue.opacity(0.45);
            } else if seg.state == MonitorStepState.Failed {
                base_col = p.red.opacity(0.55);
            }
            let seg_el = kui_ui::div(ui)
                .id_u64(seg_eid(base, seg.id))
                .h_full()
                .w_pct(frac)
                .min_w(8.0)
                .rounded(3.0)
                .bg(base_col)
                .opacity(if any_hover && !hot { 0.38 } else { 1.0 })
                .cursor_pointer();
            strip = strip.child(seg_el);
        }
        s_idx += 1;
    }

    if am.state == MonitorState.Waiting {
        strip = strip.child(
            kui_ui::div(ui)
                .id_u64(waiting_stub_eid(base))
                .h_full()
                .w(14.0)
                .flex_none()
                .rounded(3.0)
                .bg(p.amber.opacity(0.75)),
        );
    }

    strip
}

fn build_fact_cell(
    ui: kui_ui::Ui&,
    lbl: const u8[:],
    val: const u8[:],
    val_col: kgpui::Hsla,
    lbl_col: kgpui::Hsla,
) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .px_pad(7.5)
        .py_pad(5.0)
        .flex_col()
        .gap(1.0)
        .child(
            kui_ui::text_el(ui, lbl)
                .truncate()
                .text_size(10.0)
                .text_color(lbl_col),
        )
        .child(
            kui_ui::text_el(ui, val)
                .truncate()
                .text_size(11.5)
                .font_medium()
                .text_color(val_col),
        )
}

fn build_completed_steps(
    ui: kui_ui::Ui&,
    am: const AgentMonitor&,
    base: u64,
    lane_bg: kgpui::Hsla,
    zh: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let any_hover = am.has_hovered_step || am.has_open_step;
    var list = kui_ui::div(ui).ml(-4.0).mr(-4.0).flex_col().gap(2.0);
    var ord: i64 = 0;
    var idx: i64 = 0;
    while idx < am.steps.len {
        let st = am.steps[idx];
        if st.state == MonitorStepState.Done || st.state == MonitorStepState.Failed {
            ord += 1;
            let is_open = am.has_open_step && bytes_eq(am.open_step_id, st.id);
            let is_hot = is_open || (am.has_hovered_step && bytes_eq(am.hovered_step_id, st.id));
            let lbl = step_display_label(st, zh);
            let dur = format_step_duration(st.took_ms);
            let failed = st.state == MonitorStepState.Failed;

            var row_inner = kui_ui::div(ui)
                .w_full()
                .h(28.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(render_step_mark(ui, st, 18.0, p))
                .child(
                    kui_ui::text_el(ui, lbl)
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(12.0)
                        .text_color(p.text),
                );
            if !failed {
                row_inner = row_inner.child(
                    kui::pro_check_draw(ui, step_chk_eid(base, st.id), true, 12.0, false, p.green),
                );
            }
            row_inner = row_inner.child(
                kui_ui::text_el(ui, dur)
                    .flex_none()
                    .text_size(12.0)
                    .text_color(if failed { p.red_ink } else { p.faint })
                    .whitespace_nowrap(),
            );

            let row = build_tactile_shell(
                ui,
                step_row_eid(base, st.id),
                str(lbl, " – ", dur),
                7.0,
                if is_open { lane_bg } else { kgpui::transparent_black() },
                lane_bg,
                kgpui::transparent_black(),
                if is_open { p.line } else { kgpui::transparent_black() },
                is_open,
                false,
                true,
                row_inner,
                p,
                rm,
            )
                .w_full()
                .expanded(is_open)
                .opacity(if any_hover && !is_hot { 0.44 } else { 1.0 });

            var entry = kui_ui::div(ui).w_full().flex_col().child(row);

            let fold_amt = kui::pro_phase(ui, step_fold_phase_eid(base, st.id), is_open, 0.24, 0.24);
            if is_open || fold_amt > 0.002 {
                let tool_str: const u8[:] = if st.has_tool_name && st.tool_name.len > 0 {
                    st.tool_name
                } else {
                    kui::tr(ui, "Agent tool", "内置工具")
                };
                let status_str: const u8[:] = if failed {
                    kui::tr(ui, "Failed", "失败")
                } else {
                    kui::tr(ui, "Done", "完成")
                };
                let raw_det, has_det = step_display_detail(st, zh);
                let det_txt: const u8[:] = if has_det {
                    raw_det
                } else {
                    kui::tr(ui, "Completed cleanly.", "步骤已执行完毕。")
                };

                var drawer_card = kui_ui::div(ui)
                    .w_full()
                    .p(10.0)
                    .rounded(9.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(7.0)
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .rounded(6.0)
                            .border_1()
                            .border_color(p.line)
                            .overflow_hidden()
                            .flex_row()
                            .child(build_fact_cell(ui, kui::tr(ui, "Tool", "工具"), tool_str, p.ink, p.muted))
                            .child(build_fact_cell(
                                ui,
                                kui::tr(ui, "State", "状态"),
                                status_str,
                                if failed { p.red_ink } else { p.ink },
                                p.muted,
                            ))
                            .child(build_fact_cell(ui, kui::tr(ui, "Took", "耗时"), dur, p.ink, p.muted))
                            .child(build_fact_cell(ui, kui::tr(ui, "Step", "序号"), str("#", ord), p.ink, p.muted)),
                    )
                    .child(
                        kui_ui::text_el(ui, det_txt)
                            .text_size(12.0)
                            .line_height(17.5)
                            .text_color(p.text),
                    );

                if st.has_output && st.output.len > 0 {
                    drawer_card = drawer_card.child(
                        kui_ui::div(ui)
                            .w_full()
                            .px_pad(8.0)
                            .py_pad(5.0)
                            .rounded(6.0)
                            .bg(lane_bg)
                            .overflow_hidden()
                            .child(
                                kui_ui::text_el(ui, st.output)
                                    .w_full()
                                    .min_w_0()
                                    .truncate()
                                    .text_size(11.0)
                                    .text_color(p.ink),
                            ),
                    );
                }

                let drawer_wrap = kui_ui::div(ui)
                    .w_full()
                    .px_pad(4.0)
                    .py_pad(4.0)
                    .flex_col()
                    .child(drawer_card);

                entry = entry.child(
                    kui::pro_fold(ui, step_fold_eid(base, st.id), fold_amt, 98.0, drawer_wrap),
                );
            }

            list = list.child(entry);
        }
        idx += 1;
    }
    list
}

fn build_footer(
    ui: kui_ui::Ui&,
    am: const AgentMonitor&,
    base: u64,
    done_n: i64,
    total_n: i64,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    var controls = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
    if am.state == MonitorState.Waiting {
        controls = controls
            .child(build_action_btn(
                ui,
                approve_btn_eid(base),
                kui::tr(ui, "Approve", "批准执行"),
                true,
                kui::ProIcon.Check,
                kui::ProBtnStyle.Primary,
                p,
                rm,
            ))
            .child(build_action_btn(
                ui,
                deny_btn_eid(base),
                kui::tr(ui, "Deny", "拒绝"),
                true,
                kui::ProIcon.Close,
                kui::ProBtnStyle.Secondary,
                p,
                rm,
            ));
    } else if am.state == MonitorState.Running {
        controls = kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(build_action_btn(
                ui,
                pause_btn_eid(base),
                kui::tr(ui, "Pause", "暂停"),
                true,
                kui::ProIcon.Pause,
                kui::ProBtnStyle.Secondary,
                p,
                rm,
            ))
            .child(build_action_btn(
                ui,
                cancel_btn_eid(base),
                kui::tr(ui, "Cancel", "取消"),
                true,
                kui::ProIcon.Close,
                kui::ProBtnStyle.Ghost,
                p,
                rm,
            ));
    } else if am.state == MonitorState.Paused {
        controls = kui_ui::div(ui)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(5.0)
            .child(build_action_btn(
                ui,
                resume_btn_eid(base),
                kui::tr(ui, "Resume", "继续"),
                true,
                kui::ProIcon.Play,
                kui::ProBtnStyle.Primary,
                p,
                rm,
            ))
            .child(build_action_btn(
                ui,
                cancel_paused_btn_eid(base),
                kui::tr(ui, "Cancel", "取消"),
                false,
                kui::ProIcon.Close,
                kui::ProBtnStyle.Secondary,
                p,
                rm,
            ));
    } else {
        controls = controls.child(build_action_btn(
            ui,
            replay_btn_eid(base),
            kui::tr(ui, "Replay run", "重新运行"),
            true,
            kui::ProIcon.Refresh,
            kui::ProBtnStyle.Secondary,
            p,
            rm,
        ));
    }

    let log_active = am.log_open;
    let log_inner = kui_ui::div(ui)
        .h(26.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .gap(3.5)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Log", "日志"))
                .text_size(12.0)
                .font_medium()
                .text_color(if log_active { p.ink } else { p.muted })
                .whitespace_nowrap(),
        )
        .child(kui_ui::svg_el(ui, EXT_LOG_SVG, 11.0, 16.0, p.muted).flex_none());

    let log_btn = build_tactile_shell(
        ui,
        open_log_btn_eid(base),
        kui::tr(ui, "Open full trace log", "打开完整追踪日志"),
        7.0,
        if log_active { p.chip } else { kgpui::transparent_black() },
        p.hover,
        kgpui::transparent_black(),
        if log_active { p.line } else { kgpui::transparent_black() },
        log_active,
        false,
        false,
        log_inner,
        p,
        rm,
    )
        .flex_none()
        .expanded(log_active);

    kui_ui::div(ui)
        .w_full()
        .pt(2.0)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(controls)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .flex_row()
                .justify_end()
                .child(render_rolling_int(
                    ui,
                    done_step_cnt_eid(base),
                    done_n,
                    "",
                    str("/", total_n),
                    11.0,
                    p.faint,
                    false,
                )),
        )
        .child(log_btn)
}

fn build_log_drawer(
    ui: kui_ui::Ui&,
    am: const AgentMonitor&,
    base: u64,
    lane_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let log_amt = kui::pro_phase(ui, trace_log_phase_eid(base), am.log_open, 0.24, 0.24);
    if !am.log_open && log_amt <= 0.002 {
        return kui_ui::div(ui), false;
    }

    var col = kui_ui::div(ui)
        .w_full()
        .p(9.0)
        .rounded(8.0)
        .bg(lane_bg)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(4.5);

    var idx: i64 = 0;
    while idx < am.steps.len {
        let st = am.steps[idx];
        if st.state != MonitorStepState.Queued {
            let dur = format_step_duration(st.took_ms);
            let line_txt: const u8[:] = if st.has_output && st.output.len > 0 {
                st.output
            } else {
                st.label
            };
            let failed = st.state == MonitorStepState.Failed;
            col = col.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .child(
                        kui_ui::text_el(ui, dur)
                            .w(34.0)
                            .flex_none()
                            .text_size(11.0)
                            .text_color(if failed { p.red_ink } else { p.muted })
                            .whitespace_nowrap(),
                    )
                    .child(
                        kui_ui::text_el(ui, line_txt)
                            .flex_1()
                            .min_w_0()
                            .truncate()
                            .text_size(11.0)
                            .text_color(p.ink),
                    ),
            );
        }
        idx += 1;
    }

    let folded = kui::pro_fold(ui, trace_log_fold_eid(base), log_amt, 104.0, col)
        .mt(-4.0 * (1.0 - log_amt));
    return folded, true;
}

// --- Main Render Entry Point ---

fn render(am: AgentMonitor&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(am.id_str());

    let card_bg = kui_ui::rgb(if p.dark { 0x1c1c1f } else { 0xffffff });
    let lane_bg = kui_ui::rgb(if p.dark { 0x161618 } else { 0xf4f4f5 });

    // 1. Loading skeleton state
    if am.loading {
        return build_loading_view(ui, base, am.agent.name, card_bg, am.started_at, p, rm);
    }

    let key_return = ui.key_pressed_named("Return")
        || ui.key_pressed_named("Enter")
        || ui.key_pressed_named("enter");
    let key_space = ui.key_pressed_named("Space")
        || ui.key_pressed_named(" ")
        || ui.key_pressed_named("space");
    let key_escape = ui.key_pressed_named("Escape") || ui.key_pressed_named("escape");
    let key_activate = key_return || key_space;

    // 2. Empty state (with pre-render "Load release run" CTA click handling)
    if am.empty {
        let start_eid = start_monitor_eid(base);
        if ui.was_clicked(start_eid) || (ui.is_focused(start_eid) && key_activate) {
            am.empty = false;
        } else {
            return build_empty_view(ui, base, am.agent.name, card_bg, p, rm);
        }
    }

    // 3. Pre-render pointer, hover, and keyboard interaction handling (zero 1-frame lag)
    if am.folded {
        handle_folded_interactions(am, ui, base, key_activate);
    } else {
        handle_expanded_interactions(am, ui, base, key_return, key_space, key_escape);
    }

    // 4. Live clock, auto-complete after 6.5s of net active execution, and RAF gating
    var elapsed_s = am.active_elapsed_secs(rm);
    if !rm && am.state == MonitorState.Running && elapsed_s > am.base_elapsed_secs + 6.5 {
        var idx: i64 = 0;
        while idx < am.steps.len {
            if am.steps[idx].state == MonitorStepState.Running
                || am.steps[idx].state == MonitorStepState.Queued
            {
                am.steps[idx].state = MonitorStepState.Done;
            }
            idx += 1;
        }
        am.state = MonitorState.Finished;
        elapsed_s = 19.0;
    }

    let live_ticking = am.state == MonitorState.Running || am.state == MonitorState.Waiting;
    if !rm && live_ticking {
        ui.request_animation_frame();
    }

    let live_cost: f64 = if am.state == MonitorState.Running {
        let delta: f64 = max(0.0, elapsed_s - am.base_elapsed_secs);
        am.base_cost + delta * 0.002
    } else {
        am.base_cost
    };

    // 5. Folded slim supervisory bar
    if am.folded {
        return build_folded_bar_view(
            ui,
            am,
            base,
            elapsed_s,
            live_cost,
            live_ticking,
            card_bg,
            zh,
            p,
            rm,
        );
    }

    // 6. Expanded supervisory card header
    let agent_mark = render_agent_mark(ui, am.agent, 26.0, live_ticking, p);
    let pill_bg, pill_fg = state_pill_colors(am.state, p);
    let pill_lbl = state_pill_label(ui, am.state);
    let breathe_alpha: f32 = if !rm && live_ticking {
        (0.55 + 0.45 * abs(sin((elapsed_s as f64) * 3.8))) as f32
    } else {
        1.0
    };

    let fold_away_btn = build_tactile_shell(
        ui,
        fold_away_eid(base),
        kui::tr(ui, "Fold away", "折叠为精简状态栏"),
        6.0,
        kgpui::transparent_black(),
        p.hover,
        kgpui::transparent_black(),
        kgpui::transparent_black(),
        false,
        false,
        false,
        kui_ui::div(ui)
            .size(24.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::svg_el(ui, FOLD_IN_SVG, 12.0, 16.0, p.muted)),
        p,
        rm,
    )
        .size(24.0)
        .flex_none();

    var ident_col = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .child(
            kui_ui::text_el(ui, am.agent.name)
                .truncate()
                .text_size(13.0)
                .line_height(16.0)
                .font_medium()
                .text_color(p.strong),
        );
    let role_str, has_role = agent_display_role(am.agent, zh);
    if has_role {
        ident_col = ident_col.child(
            kui_ui::text_el(ui, role_str)
                .truncate()
                .text_size(11.0)
                .line_height(14.0)
                .text_color(p.muted),
        );
    }

    let pill_indicator = if am.state == MonitorState.Finished {
        kui::pro_check_draw(ui, hdr_done_chk_eid(base), true, 12.0, false, p.green)
    } else {
        kui_ui::div(ui)
            .size(6.0)
            .rounded(2.0)
            .bg(pill_fg.opacity(breathe_alpha))
            .flex_none()
    };

    let top_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(agent_mark)
        .child(ident_col)
        .child(render_rolling_usd(ui, run_cost_eid(base), live_cost, 3, 11.5, p.ink))
        .child(
            kui_ui::div(ui)
                .id_u64(hdr_status_eid(base))
                .role(kgpui::Role.Status)
                .aria_label(pill_lbl)
                .h(20.0)
                .px_pad(6.5)
                .rounded(5.0)
                .bg(pill_bg)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(pill_indicator)
                .child(kui::pro_swap_label(ui, hdr_state_lbl_eid(base), pill_lbl, 11.0, pill_fg, true)),
        )
        .child(fold_away_btn);

    // 7. Well, time strip, overall progress spring bar, completed steps, footer, trace log
    let clock_str = format_live_clock(elapsed_s as i64);
    let well_section = build_well_section(ui, am, base, clock_str, lane_bg, zh, p);
    let strip_section = build_time_strip(ui, am, base, p);

    var done_n: i64 = 0;
    var cnt_idx: i64 = 0;
    while cnt_idx < am.steps.len {
        if am.steps[cnt_idx].state == MonitorStepState.Done {
            done_n += 1;
        }
        cnt_idx += 1;
    }
    let total_n = am.steps.len;
    let done_f: f32 = done_n;
    let total_f: f32 = max(1, total_n);
    let done_ratio: f32 = done_f / total_f;
    let prog_fill = if am.state == MonitorState.Finished {
        p.green
    } else if am.state == MonitorState.Waiting {
        p.amber
    } else {
        p.blue
    };
    let prog_bar = kui::pro_spring_bar_keyed(
        ui,
        overall_prog_eid(base),
        done_ratio,
        prog_fill,
        p.chip,
        3.0,
        1.5,
    );

    let steps_section = build_completed_steps(ui, am, base, lane_bg, zh, p, rm);
    let footer_section = build_footer(ui, am, base, done_n, total_n, p, rm);
    let log_drawer, show_log = build_log_drawer(ui, am, base, lane_bg, p);

    var body_col = kui_ui::div(ui)
        .w_full()
        .pt(10.0)
        .flex_col()
        .gap(10.0)
        .child(well_section)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(5.0)
                .child(strip_section)
                .child(prog_bar),
        )
        .child(steps_section)
        .child(footer_section);
    if show_log {
        body_col = body_col.child(log_drawer);
    }

    let body_amt = kui::pro_phase(ui, card_body_phase_eid(base), !am.folded, 0.24, 0.24);
    let expanded_body = kui::pro_fold(ui, card_body_fold_eid(base), body_amt, 260.0, body_col);

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(406.0)
        .p(15.0)
        .rounded(14.0)
        .bg(card_bg)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(top_row)
        .child(expanded_body);

    let transitioned = kui::pro_view_transition(
        ui,
        fold_shell_tx_eid(base),
        0,
        kui_ui::div(ui).w_full().flex_row().justify_center().child(card),
    );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(am.agent.name)
        .w_full()
        .py_pad(24.0)
        .flex_col()
        .items_center()
        .child(transitioned)
}

// --- Session-Isolated Preview Demo (`previews[16]` + `begin_demo`) ---

var previews: AgentMonitor[16] = [AgentMonitor {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("agent-monitor"); }
    buf48(str("agent-monitor-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let am .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        am = new(sid);
    }
    am.render(ui)
}
