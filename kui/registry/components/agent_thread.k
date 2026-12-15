// AgentThread — Orchestrator conversation thread with collapsible tool runs, inline task cards,
// inline approvals with live edit notes, decision dock, approval policy & model pickers,
// real Editor composer with voice recording & attachments, and right-hand multi-tab work area.
// Direct 1:1 pure-K source-to-source port of upstream KUI `registry/src/components/agent_thread.rs`.

namespace kui_agent_thread;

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
import primitives.family;
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
const THREAD_DOC_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
const THREAD_SHEET_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
const THREAD_CODE_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.4\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";

// --- Public Domain Types (1:1 parity with Rust agent_thread.rs) ---

enum ThreadConnection {
    Online,
    Offline,
    Reconnecting,
}

enum UserMessageStatus {
    Sent,
    Queued,
    Sending,
    Failed,
}

enum ApprovalPolicy {
    RequestApproval,
    AutoSafe,
    FullAutonomy,
}

enum ThreadToolStatus {
    Running,
    Done,
    Failed,
    Stopped,
}

enum ThreadRingTone {
    Amber,
    Orange,
    Teal,
    Green,
    Blue,
}

enum ApprovalOutcome {
    None,
    Approved,
    Edited { edited_note: u8[..96] },
    Skipped,
}

struct ThreadAttachment {
    name: u8[..48] = [],
    size_label: u8[..24] = [],
    progress: f32 = 1.0,
    failed: bool = false,
}

struct ThreadToolCall {
    id: u8[..16] = [],
    label: u8[..72] = [],
    icon: kui::ProIcon = kui::ProIcon.Terminal,
    status: ThreadToolStatus = ThreadToolStatus.Done,
    duration_label: u8[..16] = [],
    has_error: bool = false,
    error: u8[..48] = [],
}

struct ThreadTaskCard {
    id: u8[..24] = [],
    title: u8[..48] = [],
    status_text: u8[..64] = [],
    done_steps: i64 = 0,
    total_steps: i64 = 0,
    ring_tone: ThreadRingTone = ThreadRingTone.Amber,
    done: bool = false,
}

struct ThreadFact {
    label: u8[..24] = [],
    value: u8[..48] = [],
}

struct ThreadApprovalCard {
    id: u8[..24] = [],
    title: u8[..64] = [],
    summary: u8[..112] = [],
    has_app: bool = false,
    app: u8[..24] = [],
    facts: ThreadFact[..4] = [],
    outcome: ApprovalOutcome = ApprovalOutcome.None,
}

enum ThreadPart {
    Text { text: u8[..256] },
    Tools {
        id: u8[..24],
        summary_label: u8[..48],
        calls: ThreadToolCall[..4],
    },
    Task { card: ThreadTaskCard },
    Artifacts { names: u8[..40][..4] },
    Asked {
        id: u8[..24],
        question: u8[..96],
        answered: bool,
    },
    Approval { card: ThreadApprovalCard },
    Error {
        text: u8[..128],
        retryable: bool,
    },
}

enum ThreadMessage {
    User {
        id: u8[..24],
        has_context_note: bool,
        context_note: u8[..96],
        text: u8[..256],
        attachments: ThreadAttachment[..4],
        status: UserMessageStatus,
    },
    Agent {
        id: u8[..24],
        at: u8[..24],
        parts: ThreadPart[..5],
        streaming: bool,
        stopped: bool,
    },
}

struct DecisionOption {
    id: u8[..24] = [],
    title: u8[..48] = [],
    summary: u8[..80] = [],
    recommended: bool = false,
}

struct ThreadDecision {
    id: u8[..32] = [],
    task_title: u8[..64] = [],
    task_id: u8[..32] = [],
    question: u8[..96] = [],
    options: DecisionOption[..5] = [],
    facts: ThreadFact[..4] = [],
    is_approval: bool = false,
}

struct ThreadModelOption {
    id: u8[..24] = [],
    name: u8[..40] = [],
    provider: u8[..24] = [],
}

enum AgentThreadEvent {
    Navigate { label: u8[..48] },
    Send {
        text: u8[..256],
        attachments: ThreadAttachment[..4],
    },
    Stop,
    Retry { id: u8[..24] },
    Reconnect,
    Decide {
        decision_id: u8[..32],
        answer: u8[..96],
    },
    Later { decision_id: u8[..32] },
    ApprovalAction {
        approval_id: u8[..32],
        outcome: ApprovalOutcome,
    },
    OpenTask { task_id: u8[..32] },
    ShowInTasks { task_id: u8[..32] },
    OpenArtifact { name: u8[..48] },
    OpenInbox {
        has_item: bool,
        item_id: u8[..32],
    },
}

enum DockState {
    Hidden,
    Expanded,
    Minimized,
}

enum ComposerPopover {
    None,
    AddMenu,
    ApprovalMenu,
    ModelMenu,
}

enum WorkPaneTab {
    Task { id: u8[..32] },
    Artifact { name: u8[..48] },
}

struct TaskStepRecord {
    label: const u8[:],
    done: bool,
}

struct TaskDetailRecord {
    id: const u8[:],
    title: const u8[:],
    project: const u8[:],
    started: const u8[:],
    status_text: const u8[:],
    ring_tone: ThreadRingTone,
    goal: const u8[:],
    has_ask: bool,
    ask_question: const u8[:],
    step_count: i64,
    steps: TaskStepRecord[4],
    hist_count: i64,
    history: (const u8[:])[2],
    art_count: i64,
    artifacts: (const u8[:])[2],
}

struct AgentThreadScreen {
    id_str: const u8[:] = "agent-thread",
    shell: kui::AppShell = kui::AppShell { id_str: "agent-thread-shell", .. },
    standalone: bool = false,
    messages: ThreadMessage[..16] = [],
    decisions: ThreadDecision[..8] = [],
    dock_state: DockState = DockState.Hidden,
    dock_index: i64 = 0,
    dock_focus_row: i64 = 0,
    expanded_tools: u8[..24][..16] = [],
    work_tabs: WorkPaneTab[..8] = [],
    active_work_tab: i64 = 0,
    running_count: i64 = 9,
    needs_count: i64 = 5,
    connection: ThreadConnection = ThreadConnection.Online,
    last_connection: ThreadConnection = ThreadConnection.Offline,
    show_away_card: bool = false,
    show_jump_pill: bool = false,
    attachments: ThreadAttachment[..6] = [],
    approval_policy: ApprovalPolicy = ApprovalPolicy.RequestApproval,
    models: ThreadModelOption[..6] = [],
    selected_model: i64 = 0,
    active_popover: ComposerPopover = ComposerPopover.None,
    last_popover: ComposerPopover = ComposerPopover.AddMenu,
    last_dock_expanded: bool = false,
    recording: bool = false,
    recording_started: f64 = -1.0,
    editing_approval_id: u8[..24] = [],
    composer_editor: kui::Editor = kui::Editor { id: 0, .. },
    custom_answer_editor: kui::Editor = kui::Editor { id: 0, .. },
    inline_edit_editor: kui::Editor = kui::Editor { id: 0, .. },
    editors_init: bool = false,
    editor_focused: bool = false,
    composer_was_focused: bool = false,
    stream_active: bool = false,
    stream_msg_id: u8[..24] = [],
    stream_target: u8[..256] = [],
    stream_started_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
    boot_at: f64 = 0.0,
    measured_width: f32 = 980.0,
    mobile_panel_open: bool = false,
    scroll_to_bottom_pending: bool = false,
    scroll_clamp_pending: bool = false,
    next_msg_seq: i64 = 6,
    events: AgentThreadEvent[..16] = [],
}

// --- Fixed-capacity UTF-8 buffer & string helpers ---

fn copy_utf8_len(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn set16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 16); if n > 0 { dst.append(s[0..n]); } }
fn set24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 24); if n > 0 { dst.append(s[0..n]); } }
fn set32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 32); if n > 0 { dst.append(s[0..n]); } }
fn set40(dst: u8[..40]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 40); if n > 0 { dst.append(s[0..n]); } }
fn set48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 48); if n > 0 { dst.append(s[0..n]); } }
fn set64(dst: u8[..64]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 64); if n > 0 { dst.append(s[0..n]); } }
fn set72(dst: u8[..72]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 72); if n > 0 { dst.append(s[0..n]); } }
fn set80(dst: u8[..80]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 80); if n > 0 { dst.append(s[0..n]); } }
fn set96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 96); if n > 0 { dst.append(s[0..n]); } }
fn set112(dst: u8[..112]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 112); if n > 0 { dst.append(s[0..n]); } }
fn set128(dst: u8[..128]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 128); if n > 0 { dst.append(s[0..n]); } }
fn set256(dst: u8[..256]&, s: const u8[:]) { dst.clear(); let n = copy_utf8_len(s, 256); if n > 0 { dst.append(s[0..n]); } }

fn buf16(s: const u8[:]) -> u8[..16] { var b: u8[..16] = []; set16(b, s); b }
fn buf24(s: const u8[:]) -> u8[..24] { var b: u8[..24] = []; set24(b, s); b }
fn buf32(s: const u8[:]) -> u8[..32] { var b: u8[..32] = []; set32(b, s); b }
fn buf40(s: const u8[:]) -> u8[..40] { var b: u8[..40] = []; set40(b, s); b }
fn buf48(s: const u8[:]) -> u8[..48] { var b: u8[..48] = []; set48(b, s); b }
fn buf64(s: const u8[:]) -> u8[..64] { var b: u8[..64] = []; set64(b, s); b }
fn buf72(s: const u8[:]) -> u8[..72] { var b: u8[..72] = []; set72(b, s); b }
fn buf80(s: const u8[:]) -> u8[..80] { var b: u8[..80] = []; set80(b, s); b }
fn buf96(s: const u8[:]) -> u8[..96] { var b: u8[..96] = []; set96(b, s); b }
fn buf112(s: const u8[:]) -> u8[..112] { var b: u8[..112] = []; set112(b, s); b }
fn buf128(s: const u8[:]) -> u8[..128] { var b: u8[..128] = []; set128(b, s); b }
fn buf256(s: const u8[:]) -> u8[..256] { var b: u8[..256] = []; set256(b, s); b }

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n') { b -= 1; }
    s[a..b]
}

fn ends_with_ci(s: const u8[:], suf: const u8[:]) -> bool {
    if suf.len > s.len { return false; }
    let off = s.len - suf.len;
    for i in 0..suf.len {
        var c = s[off + i];
        if c >= 'A' && c <= 'Z' { c = c + 32; }
        if c != suf[i] { return false; }
    }
    true
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn policy_label(ui: kui_ui::Ui&, pol: ApprovalPolicy) -> const u8[:] {
    match pol {
        RequestApproval => kui::tr(ui, "Request approval", "关键操作需审批"),
        AutoSafe => kui::tr(ui, "Auto-approve reads", "只读操作自动批准"),
        FullAutonomy => kui::tr(ui, "Full autonomy", "全自动执行"),
    }
}

fn ring_tone_color(tone: ThreadRingTone, p: kui::ProPalette) -> kgpui::Hsla {
    match tone {
        Amber => p.amber,
        Orange => p.orange,
        Teal => p.teal,
        Green => p.green,
        Blue => p.blue,
    }
}

fn thread_file_svg(name: const u8[:]) -> const u8[:] {
    let t = trim_ws(name);
    if ends_with_ci(t, ".csv") || ends_with_ci(t, ".xlsx") {
        return THREAD_SHEET_SVG;
    }
    if ends_with_ci(t, ".json") || ends_with_ci(t, ".ts") || ends_with_ci(t, ".toml") {
        return THREAD_CODE_SVG;
    }
    THREAD_DOC_SVG
}

fn thread_file_tint(name: const u8[:], p: kui::ProPalette) -> kgpui::Hsla {
    let t = trim_ws(name);
    if ends_with_ci(t, ".csv") || ends_with_ci(t, ".xlsx") {
        return p.green;
    }
    if ends_with_ci(t, ".json") || ends_with_ci(t, ".ts") || ends_with_ci(t, ".toml") {
        return p.orange;
    }
    p.blue
}

// --- Constructors & Value Helpers ---

fn attachment_ready(name: const u8[:], size_label: const u8[:]) -> ThreadAttachment {
    ThreadAttachment {
        name: buf48(name),
        size_label: buf24(size_label),
        progress: 1.0,
        failed: false,
    }
}

fn tool_call_done(
    id: const u8[:],
    label: const u8[:],
    icon: kui::ProIcon,
    duration_label: const u8[:],
) -> ThreadToolCall {
    ThreadToolCall {
        id: buf16(id),
        label: buf72(label),
        icon: icon,
        status: ThreadToolStatus.Done,
        duration_label: buf16(duration_label),
        has_error: false,
        error: [],
    }
}

fn progress(card: const ThreadTaskCard&) -> f32 {
    if card.done { return 1.0; }
    if card.total_steps <= 0 { return 0.0; }
    kui_ui::clamp01((card.done_steps as f32) / card.total_steps)
}

fn make_task_card(
    id: const u8[:],
    title: const u8[:],
    status_text: const u8[:],
    done_steps: i64,
    total_steps: i64,
    ring_tone: ThreadRingTone,
    done: bool,
) -> ThreadTaskCard {
    ThreadTaskCard {
        id: buf24(id),
        title: buf48(title),
        status_text: buf64(status_text),
        done_steps: done_steps,
        total_steps: total_steps,
        ring_tone: ring_tone,
        done: done,
    }
}

fn make_fact(label: const u8[:], value: const u8[:]) -> ThreadFact {
    ThreadFact { label: buf24(label), value: buf48(value) }
}

fn approval_edited(note: const u8[:]) -> ApprovalOutcome {
    ApprovalOutcome.Edited { edited_note: buf96(note) }
}

fn approval_outcome_eq(a: ApprovalOutcome, b: ApprovalOutcome) -> bool {
    match a {
        None => match b { None => true, _ => false },
        Approved => match b { Approved => true, _ => false },
        Skipped => match b { Skipped => true, _ => false },
        Edited ea => match b {
            Edited eb => ea.edited_note == eb.edited_note,
            _ => false,
        },
    }
}

fn decision_option(
    id: const u8[:],
    title: const u8[:],
    summary: const u8[:],
    recommended: bool,
) -> DecisionOption {
    DecisionOption {
        id: buf24(id),
        title: buf48(title),
        summary: buf80(summary),
        recommended: recommended,
    }
}

fn model_option(id: const u8[:], name: const u8[:], provider: const u8[:]) -> ThreadModelOption {
    ThreadModelOption {
        id: buf24(id),
        name: buf40(name),
        provider: buf24(provider),
    }
}

fn user_message(
    id: const u8[:],
    text: const u8[:],
    status: UserMessageStatus = UserMessageStatus.Sent,
    context_note: const u8[:] = "",
) -> ThreadMessage {
    ThreadMessage.User {
        id: buf24(id),
        has_context_note: context_note.len > 0,
        context_note: buf96(context_note),
        text: buf256(text),
        attachments: [],
        status: status,
    }
}

// --- Static Task Detail Records (Exact 1:1 with Rust `task_detail_by_id`) ---

fn task_detail_by_id(id: const u8[:]) -> TaskDetailRecord {
    if id == "migration" {
        return TaskDetailRecord {
            id: "migration",
            title: "API migration",
            project: "Platform",
            started: "Fri, Oct 31",
            status_text: "Moving our own apps",
            ring_tone: ThreadRingTone.Orange,
            goal: "Migrate internal services and partner webhooks off legacy v1 routes onto typed v2 endpoints.",
            has_ask: true,
            ask_question: "When should we sunset the legacy v1 endpoints?",
            step_count: 4,
            steps: [
                TaskStepRecord { label: "Inventory remaining v1 callers", done: true },
                TaskStepRecord { label: "Move our own apps onto v2", done: false },
                TaskStepRecord { label: "Pick the v1 sunset date", done: false },
                TaskStepRecord { label: "Send partner deprecation notice", done: false },
            ],
            hist_count: 2,
            history: [
                "Moving 6 internal workers onto v2 endpoints",
                "Exported v1-caller-audit.csv across last 14 days",
            ],
            art_count: 2,
            artifacts: ["v1-caller-audit.csv", "deprecation-notice.md"],
        };
    }
    if id == "ingest" {
        return TaskDetailRecord {
            id: "ingest",
            title: "Ingest pipeline",
            project: "Northwind",
            started: "Mon, Nov 3",
            status_text: "Picking a queue",
            ring_tone: ThreadRingTone.Amber,
            goal: "Take in Northwind's order events and keep a day of them to replay after a bad deploy.",
            has_ask: true,
            ask_question: "Which queue should the ingest service use?",
            step_count: 4,
            steps: [
                TaskStepRecord { label: "Draft the event schema", done: true },
                TaskStepRecord { label: "Load test at 20k a minute", done: true },
                TaskStepRecord { label: "Pick a queue", done: false },
                TaskStepRecord { label: "Deploy to staging", done: false },
            ],
            hist_count: 2,
            history: [
                "Passed load test at 20k events/min (p95 84 ms)",
                "Wrote ingest-design.md and event-schema.json",
            ],
            art_count: 2,
            artifacts: ["load-test-results.csv", "ingest-design.md"],
        };
    }
    TaskDetailRecord {
        id: "dashboard",
        title: "Client dashboard",
        project: "Northwind",
        started: "Mon, Nov 3",
        status_text: "Drawing the empty states",
        ring_tone: ThreadRingTone.Amber,
        goal: "Give Northwind account leads a live dashboard for event throughput, retry rates, and SLA health.",
        has_ask: true,
        ask_question: "Which empty state layout fits first-time workspaces?",
        step_count: 3,
        steps: [
            TaskStepRecord { label: "Map metrics and query latency", done: true },
            TaskStepRecord { label: "Draw the empty states", done: false },
            TaskStepRecord { label: "Wire live customer filters", done: false },
            TaskStepRecord { label: "", done: false },
        ],
        hist_count: 2,
        history: [
            "Drafting three candidate empty states for first-run workspaces",
            "Verified dashboard query p95 under 45 ms",
        ],
        art_count: 1,
        artifacts: ["ingest-design.md", ""],
    }
}

// --- Sample Data (Exact 1:1 with Rust `sample_thread_messages` & `sample_thread_decisions`) ---

fn sample_thread_messages() -> ThreadMessage[..16] {
    var msgs: ThreadMessage[..16] = [];

    msgs.push(user_message(
        "m1",
        "Morning. Northwind first this week – the ingest pipeline, the client dashboard and the weekly update. Keep the API migration moving on the side.",
    ));

    var tg1_calls: ThreadToolCall[..4] = [];
    tg1_calls.push(tool_call_done("t1-1", "Read Northwind Q4 priorities and backlog", kui::ProIcon.PageDoc, "0.6s"));
    tg1_calls.push(tool_call_done("t1-2", "Created 4 tasks across Northwind and Platform", kui::ProIcon.Tasks, "0.9s"));
    tg1_calls.push(tool_call_done("t1-3", "Dispatched background workers in parallel", kui::ProIcon.Thread, "2.1s"));

    var m2_parts: ThreadPart[..5] = [];
    m2_parts.push(ThreadPart.Tools {
        id: buf24("tg-1"),
        summary_label: buf48("Ran 3 tools · 2.1s"),
        calls: tg1_calls,
    });
    m2_parts.push(ThreadPart.Text {
        text: buf256("On it. I split it into four tasks and started them side by side – you'll only hear from me when something needs a decision."),
    });
    m2_parts.push(ThreadPart.Task {
        card: make_task_card("dashboard", "Client dashboard", "Drawing the empty states", 1, 3, ThreadRingTone.Amber, false),
    });
    m2_parts.push(ThreadPart.Task {
        card: make_task_card("migration", "API migration", "Moving our own apps", 1, 4, ThreadRingTone.Orange, false),
    });
    msgs.push(ThreadMessage.Agent {
        id: buf24("m2"),
        at: buf24("5:21 AM"),
        parts: m2_parts,
        streaming: false,
        stopped: false,
    });

    msgs.push(user_message("m3", "How did the ingest load test go?"));

    var tg2_calls: ThreadToolCall[..4] = [];
    tg2_calls.push(tool_call_done("t2-1", "Queried Northwind ingest load-test telemetry", kui::ProIcon.Search, "0.5s"));
    tg2_calls.push(tool_call_done("t2-2", "Exported load-test-results.csv and ingest-design.md", kui::ProIcon.PageDoc, "1.1s"));

    var m4_arts: u8[..40][..4] = [];
    m4_arts.push(buf40("load-test-results.csv"));
    m4_arts.push(buf40("ingest-design.md"));

    var m4_parts: ThreadPart[..5] = [];
    m4_parts.push(ThreadPart.Tools {
        id: buf24("tg-2"),
        summary_label: buf48("Ran 2 tools · 1.1s"),
        calls: tg2_calls,
    });
    m4_parts.push(ThreadPart.Text {
        text: buf256("It passed at 20k events a minute: p95 stayed under 100 ms and errors at 0.02%. Past 30k it starts to fall behind – well above Northwind's bursts."),
    });
    m4_parts.push(ThreadPart.Artifacts { names: m4_arts });
    msgs.push(ThreadMessage.Agent {
        id: buf24("m4"),
        at: buf24("8:01 AM"),
        parts: m4_parts,
        streaming: false,
        stopped: false,
    });

    msgs.push(user_message(
        "m5",
        "Good. Get ingest onto staging today – and tell me what you need from me.",
    ));

    msgs
}

fn sample_thread_decisions() -> ThreadDecision[..8] {
    var decs: ThreadDecision[..8] = [];

    var d0 = ThreadDecision {
        id: buf32("ingest-queue"),
        task_title: buf64("Ingest pipeline · Northwind"),
        task_id: buf32("ingest"),
        question: buf96("Which queue should the ingest service use?"),
        is_approval: false,
        ..
    };
    d0.options.push(decision_option("kafka", "Kafka", "24h replay log, partitioned by workspace id", true));
    d0.options.push(decision_option("sqs", "AWS SQS + S3 archive", "Zero broker ops, replay via S3 batch re-drive", false));
    d0.options.push(decision_option("redis", "Redis Streams", "Sub-10ms p95, memory-bounded retention", false));
    decs.push(d0);

    var d1 = ThreadDecision {
        id: buf32("staging-deploy"),
        task_title: buf64("Ingest pipeline · Staging rollout"),
        task_id: buf32("ingest"),
        question: buf96("Deploy ingest-service v0.4.2 to staging-us-east?"),
        is_approval: true,
        ..
    };
    d1.facts.push(make_fact("Service", "ingest-service v0.4.2"));
    d1.facts.push(make_fact("Target", "staging-us-east (10% canary)"));
    d1.facts.push(make_fact("Replay", "24 hours retained"));
    decs.push(d1);

    decs
}

// --- Screen Constructor, Builders & Runtime Methods ---

fn new(id: const u8[:] = "agent-thread") -> AgentThreadScreen {
    var sh = kui::app_shell_new("agent-thread-shell", kui::AppShellLayout.Inset);
    sh.preset = kui::AppShellPreset.Agent;
    sh.active_nav = 0; // Thread
    sh.side_cards = false;
    sh.has_work_area = true;
    sh.panel_open = false; // Work panel CLOSED by default, matching Rust `with_work_area(true, false)`
    sh.panel_width = 340.0;

    var tabs: WorkPaneTab[..8] = [];
    tabs.push(WorkPaneTab.Artifact { name: buf48("load-test-results.csv") });

    AgentThreadScreen {
        id_str: id,
        shell: sh,
        standalone: false,
        messages: sample_thread_messages(),
        decisions: sample_thread_decisions(),
        dock_state: DockState.Hidden,
        dock_index: 0,
        dock_focus_row: 0,
        expanded_tools: [],
        work_tabs: tabs,
        active_work_tab: 0,
        running_count: 9,
        needs_count: 5,
        connection: ThreadConnection.Online,
        last_connection: ThreadConnection.Offline,
        show_away_card: false,
        show_jump_pill: false,
        attachments: [],
        approval_policy: ApprovalPolicy.RequestApproval,
        models: [],
        selected_model: 0,
        active_popover: ComposerPopover.None,
        last_popover: ComposerPopover.AddMenu,
        last_dock_expanded: false,
        recording: false,
        recording_started: -1.0,
        editing_approval_id: [],
        composer_editor: kui::Editor { id: 0, mode: kui::InputMode.InlineMulti, .. },
        custom_answer_editor: kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
        inline_edit_editor: kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
        editors_init: false,
        editor_focused: false,
        composer_was_focused: false,
        stream_active: false,
        stream_msg_id: [],
        stream_target: [],
        stream_started_at: 0.0,
        loading: false,
        empty: false,
        boot_at: kui_ui::now_secs(),
        measured_width: 980.0,
        mobile_panel_open: false,
        scroll_to_bottom_pending: false,
        scroll_clamp_pending: false,
        next_msg_seq: 6,
        events: [],
    }
}

fn with_standalone(s: AgentThreadScreen, standalone: bool) -> AgentThreadScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn with_messages(s: AgentThreadScreen, messages: const ThreadMessage[:]) -> AgentThreadScreen {
    var out = s;
    out.messages.clear();
    for i in 0..min(messages.len, 16) {
        out.messages.push(messages[i]);
    }
    out.next_msg_seq = out.messages.len + 1;
    out
}

fn with_decisions(s: AgentThreadScreen, decisions: const ThreadDecision[:]) -> AgentThreadScreen {
    var out = s;
    out.decisions.clear();
    for i in 0..min(decisions.len, 8) {
        out.decisions.push(decisions[i]);
    }
    out.dock_index = 0;
    out
}

fn with_dock_open(s: AgentThreadScreen, open: bool) -> AgentThreadScreen {
    var out = s;
    out.dock_state = if open && out.decisions.len > 0 { DockState.Expanded } else { DockState.Hidden };
    out
}

fn with_running_counts(s: AgentThreadScreen, running: i64, needs: i64) -> AgentThreadScreen {
    var out = s;
    out.running_count = running;
    out.needs_count = needs;
    out
}

fn with_connection(s: AgentThreadScreen, connection: ThreadConnection) -> AgentThreadScreen {
    var out = s;
    out.connection = connection;
    out
}

fn with_away_card(s: AgentThreadScreen, show: bool) -> AgentThreadScreen {
    var out = s;
    out.show_away_card = show;
    out
}

fn with_models(s: AgentThreadScreen, models: const ThreadModelOption[:]) -> AgentThreadScreen {
    var out = s;
    out.models.clear();
    for i in 0..min(models.len, 6) {
        out.models.push(models[i]);
    }
    out.selected_model = 0;
    out
}

fn with_loading(s: AgentThreadScreen, loading: bool) -> AgentThreadScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: AgentThreadScreen, empty: bool) -> AgentThreadScreen {
    var out = s;
    out.empty = empty;
    out
}

fn emit(s: AgentThreadScreen&, ev: AgentThreadEvent) {
    if s.events.len >= 16 {
        var next: AgentThreadEvent[..16] = [];
        for i in 1..s.events.len { next.push(s.events[i]); }
        s.events = next;
    }
    s.events.push(ev);
}

fn push_message(s: AgentThreadScreen&, msg: ThreadMessage) {
    if s.messages.len >= 16 {
        var next: ThreadMessage[..16] = [];
        for i in 1..s.messages.len { next.push(s.messages[i]); }
        s.messages = next;
    }
    s.messages.push(msg);
}

fn set_loading(s: AgentThreadScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AgentThreadScreen&, empty: bool) {
    s.empty = empty;
}

fn set_connection(s: AgentThreadScreen&, connection: ThreadConnection) {
    s.connection = connection;
    if connection == ThreadConnection.Online {
        for i in 0..s.messages.len {
            let m = s.messages[i];
            match m {
                User u => {
                    if u.status == UserMessageStatus.Queued {
                        s.messages[i] = ThreadMessage.User {
                            id: u.id,
                            has_context_note: u.has_context_note,
                            context_note: u.context_note,
                            text: u.text,
                            attachments: u.attachments,
                            status: UserMessageStatus.Sent,
                        };
                        s.emit(AgentThreadEvent.Send {
                            text: u.text,
                            attachments: [],
                        });
                    }
                },
                _ => {},
            }
        }
    }
}

fn is_streaming(s: const AgentThreadScreen&) -> bool {
    if s.stream_active { return true; }
    for i in 0..s.messages.len {
        match s.messages[i] {
            Agent a => { if a.streaming { return true; } },
            _ => {},
        }
    }
    false
}

fn is_tool_expanded(s: const AgentThreadScreen&, group_id: const u8[:]) -> bool {
    for i in 0..s.expanded_tools.len {
        if s.expanded_tools[i] == group_id { return true; }
    }
    false
}

fn toggle_tool_group(s: AgentThreadScreen&, group_id: const u8[:]) {
    var found: i64 = -1;
    for i in 0..s.expanded_tools.len {
        if s.expanded_tools[i] == group_id {
            found = i;
            break;
        }
    }
    if found >= 0 {
        var next: u8[..24][..16] = [];
        for i in 0..s.expanded_tools.len {
            if i != found { next.push(s.expanded_tools[i]); }
        }
        s.expanded_tools = next;
    } else if s.expanded_tools.len < 16 {
        s.expanded_tools.push(buf24(group_id));
    }
}

fn send_prompt(s: AgentThreadScreen&, raw_text: const u8[:]) -> bool {
    if s.loading { return false; }
    let trimmed = trim_ws(raw_text);
    if trimmed.len == 0 && s.attachments.len == 0 {
        return false;
    }

    var sent_atts: ThreadAttachment[..4] = [];
    for i in 0..s.attachments.len {
        if !s.attachments[i].failed && sent_atts.len < 4 {
            sent_atts.push(s.attachments[i]);
        }
    }
    s.attachments.clear();

    let msg_text: u8[..256] = if trimmed.len == 0 {
        buf256("Attached workspace files")
    } else {
        buf256(trimmed)
    };

    var uid_buf: u8[..24] = [];
    format(uid_buf, "u-", s.next_msg_seq);
    s.next_msg_seq += 1;

    let status = if s.connection == ThreadConnection.Offline {
        UserMessageStatus.Queued
    } else {
        UserMessageStatus.Sent
    };

    s.empty = false;
    s.push_message(ThreadMessage.User {
        id: uid_buf,
        has_context_note: false,
        context_note: [],
        text: msg_text,
        attachments: sent_atts,
        status: status,
    });

    if status == UserMessageStatus.Sent {
        s.emit(AgentThreadEvent.Send {
            text: msg_text,
            attachments: sent_atts,
        });

        let seq = s.next_msg_seq;
        s.next_msg_seq += 1;
        var reply_id: u8[..24] = [];
        format(reply_id, "a-", seq);
        var tg_id: u8[..24] = [];
        format(tg_id, "tg-live-", seq);
        var appr_id: u8[..24] = [];
        format(appr_id, "appr-", seq);

        let target_reply = "Staged the ingest consumer deployment (`v0.4.2`) against staging-us-east. Before flipping traffic, confirm which queue backend and rollout approval to apply.";

        var live_calls: ThreadToolCall[..4] = [];
        live_calls.push(tool_call_done(
            "tc-l1",
            "Validated staging-us-east manifest and replay cursor",
            kui::ProIcon.Terminal,
            "0.4s",
        ));
        live_calls.push(tool_call_done(
            "tc-l2",
            "Prepared deployment approval gate",
            kui::ProIcon.Shield,
            "0.8s",
        ));

        var appr_facts: ThreadFact[..4] = [];
        appr_facts.push(make_fact("Target", "staging-us-east"));
        appr_facts.push(make_fact("Replay", "24h window"));

        var reply_parts: ThreadPart[..5] = [];
        reply_parts.push(ThreadPart.Tools {
            id: tg_id,
            summary_label: buf48("Ran 2 tools · 0.8s"),
            calls: live_calls,
        });
        reply_parts.push(ThreadPart.Text { text: [] });
        reply_parts.push(ThreadPart.Approval {
            card: ThreadApprovalCard {
                id: appr_id,
                title: buf64("Deploy ingest-service v0.4.2 to staging"),
                summary: buf112("Applies 24h replay retention and routes 10% canary order traffic."),
                has_app: true,
                app: buf24("GitHub"),
                facts: appr_facts,
                outcome: ApprovalOutcome.None,
            },
        });

        s.push_message(ThreadMessage.Agent {
            id: reply_id,
            at: buf24("Just now"),
            parts: reply_parts,
            streaming: true,
            stopped: false,
        });

        s.stream_active = true;
        s.stream_msg_id = reply_id;
        set256(s.stream_target, target_reply);
        s.stream_started_at = kui_ui::now_secs();
    }

    s.scroll_to_bottom_pending = true;
    true
}

fn stop_streaming(s: AgentThreadScreen&) {
    s.stream_active = false;
    s.stream_msg_id.clear();
    for i in 0..s.messages.len {
        let m = s.messages[i];
        match m {
            Agent a => {
                if a.streaming {
                    s.messages[i] = ThreadMessage.Agent {
                        id: a.id,
                        at: a.at,
                        parts: a.parts,
                        streaming: false,
                        stopped: true,
                    };
                }
            },
            _ => {},
        }
    }
    s.scroll_to_bottom_pending = true;
    s.emit(AgentThreadEvent.Stop);
}

fn answer_docked_decision(s: AgentThreadScreen&, answer_label: const u8[:]) {
    if s.dock_index < 0 || s.dock_index >= s.decisions.len { return; }
    let trimmed = trim_ws(answer_label);
    if trimmed.len == 0 { return; }

    let removed = s.decisions[s.dock_index];
    var next_decs: ThreadDecision[..8] = [];
    for i in 0..s.decisions.len {
        if i != s.dock_index { next_decs.push(s.decisions[i]); }
    }
    s.decisions = next_decs;
    if s.needs_count > 0 { s.needs_count -= 1; }

    // Mark matching inline Asked part as answered
    for mi in 0..s.messages.len {
        let m = s.messages[mi];
        match m {
            Agent a => {
                var parts = a.parts;
                var changed = false;
                for pi in 0..parts.len {
                    let pt = parts[pi];
                    match pt {
                        Asked ak => {
                            if ak.id == removed.id && !ak.answered {
                                parts[pi] = ThreadPart.Asked {
                                    id: ak.id,
                                    question: ak.question,
                                    answered: true,
                                };
                                changed = true;
                            }
                        },
                        _ => {},
                    }
                }
                if changed {
                    s.messages[mi] = ThreadMessage.Agent {
                        id: a.id,
                        at: a.at,
                        parts: parts,
                        streaming: a.streaming,
                        stopped: a.stopped,
                    };
                }
            },
            _ => {},
        }
    }

    var uid_buf: u8[..24] = [];
    format(uid_buf, "u-ans-", s.next_msg_seq);
    s.next_msg_seq += 1;

    var note_buf: u8[..96] = [];
    let note_str: u8[>..] = str("Answered: ", removed.question);
    set96(note_buf, note_str);

    s.push_message(ThreadMessage.User {
        id: uid_buf,
        has_context_note: true,
        context_note: note_buf,
        text: buf256(trimmed),
        attachments: [],
        status: UserMessageStatus.Sent,
    });

    if s.decisions.len == 0 {
        s.dock_state = DockState.Hidden;
        s.dock_index = 0;
    } else if s.dock_index >= s.decisions.len {
        s.dock_index = s.decisions.len - 1;
    }
    s.dock_focus_row = 0;
    s.scroll_to_bottom_pending = true;

    s.emit(AgentThreadEvent.Decide {
        decision_id: removed.id,
        answer: buf96(trimmed),
    });
}

fn resolve_inline_approval(s: AgentThreadScreen&, approval_id: const u8[:], outcome: ApprovalOutcome) {
    var found = false;
    var found_id: u8[..32] = [];
    for mi in 0..s.messages.len {
        let m = s.messages[mi];
        match m {
            Agent a => {
                var parts = a.parts;
                var changed = false;
                for pi in 0..parts.len {
                    let pt = parts[pi];
                    match pt {
                        Approval ap => {
                            if ap.card.id == approval_id {
                                var c = ap.card;
                                c.outcome = outcome;
                                parts[pi] = ThreadPart.Approval { card: c };
                                found = true;
                                set32(found_id, c.id);
                                changed = true;
                            }
                        },
                        _ => {},
                    }
                }
                if changed {
                    s.messages[mi] = ThreadMessage.Agent {
                        id: a.id,
                        at: a.at,
                        parts: parts,
                        streaming: a.streaming,
                        stopped: a.stopped,
                    };
                }
            },
            _ => {},
        }
    }
    if found {
        s.editing_approval_id.clear();
        s.emit(AgentThreadEvent.ApprovalAction {
            approval_id: found_id,
            outcome: outcome,
        });
    }
}

fn open_task_in_panel(s: AgentThreadScreen&, task_id: const u8[:]) {
    let tid = buf32(task_id);
    var pos: i64 = -1;
    for i in 0..s.work_tabs.len {
        match s.work_tabs[i] {
            Task _ => { pos = i; break; },
            _ => {},
        }
    }
    if pos >= 0 {
        s.work_tabs[pos] = WorkPaneTab.Task { id: tid };
        s.active_work_tab = pos;
    } else {
        var next: WorkPaneTab[..8] = [];
        next.push(WorkPaneTab.Task { id: tid });
        for i in 0..s.work_tabs.len {
            if next.len < 8 { next.push(s.work_tabs[i]); }
        }
        s.work_tabs = next;
        s.active_work_tab = 0;
    }
    s.mobile_panel_open = true;
    s.shell.panel_open = true;
    s.emit(AgentThreadEvent.OpenTask { task_id: tid });
}

fn open_artifact_in_panel(s: AgentThreadScreen&, name: const u8[:]) {
    let fname = buf48(name);
    var pos: i64 = -1;
    for i in 0..s.work_tabs.len {
        match s.work_tabs[i] {
            Artifact a => {
                if a.name == fname { pos = i; break; }
            },
            _ => {},
        }
    }
    if pos >= 0 {
        s.active_work_tab = pos;
    } else {
        if s.work_tabs.len < 8 {
            s.work_tabs.push(WorkPaneTab.Artifact { name: fname });
            s.active_work_tab = s.work_tabs.len - 1;
        } else {
            s.work_tabs[7] = WorkPaneTab.Artifact { name: fname };
            s.active_work_tab = 7;
        }
    }
    s.mobile_panel_open = true;
    s.shell.panel_open = true;
    s.emit(AgentThreadEvent.OpenArtifact { name: fname });
}

fn close_work_tab(s: AgentThreadScreen&, idx: i64) {
    if idx < 0 || idx >= s.work_tabs.len { return; }
    var next: WorkPaneTab[..8] = [];
    for i in 0..s.work_tabs.len {
        if i != idx { next.push(s.work_tabs[i]); }
    }
    s.work_tabs = next;
    if s.work_tabs.len == 0 {
        s.active_work_tab = 0;
        s.mobile_panel_open = false;
        s.shell.panel_open = false;
    } else if s.active_work_tab >= s.work_tabs.len {
        s.active_work_tab = s.work_tabs.len - 1;
    }
}

fn advance_stream(s: AgentThreadScreen&, ui: kui_ui::Ui&, reduced: bool) {
    if !s.stream_active { return; }
    let elapsed_ms: f32 = max(0.0, ((kui_ui::now_secs() - s.stream_started_at) * 1000.0) as f32);
    let ratio: f32 = if reduced { 1.0 } else { kui_ui::clampf(elapsed_ms / 880.0, 0.05, 1.0) };

    // Count UTF-8 codepoints in stream_target and take ceil(total * ratio) codepoints
    var total_chars: i64 = 0;
    var off: i64 = 0;
    while off < s.stream_target.len {
        let _, nxt = kui_ui::utf8_next(s.stream_target, off);
        off = nxt;
        total_chars += 1;
    }
    let raw_take = ceil(total_chars * ratio) as i64;
    let take_n = min(total_chars, max(0, raw_take));

    var byte_end: i64 = 0;
    var taken: i64 = 0;
    while byte_end < s.stream_target.len && taken < take_n {
        let _, nxt = kui_ui::utf8_next(s.stream_target, byte_end);
        byte_end = nxt;
        taken += 1;
    }
    let prefix = buf256(s.stream_target[0..byte_end]);
    let done_now = ratio >= 0.999;

    for mi in 0..s.messages.len {
        let m = s.messages[mi];
        match m {
            Agent a => {
                if a.id == s.stream_msg_id {
                    var parts = a.parts;
                    for pi in 0..parts.len {
                        match parts[pi] {
                            Text _ => {
                                parts[pi] = ThreadPart.Text { text: prefix };
                            },
                            _ => {},
                        }
                    }
                    s.messages[mi] = ThreadMessage.Agent {
                        id: a.id,
                        at: a.at,
                        parts: parts,
                        streaming: if done_now { false } else { a.streaming },
                        stopped: a.stopped,
                    };
                }
            },
            _ => {},
        }
    }

    if done_now {
        s.stream_active = false;
        s.stream_msg_id.clear();
        if s.decisions.len > 0 && s.dock_state == DockState.Hidden {
            s.dock_state = DockState.Expanded;
        }
    } else {
        ui.request_animation_frame();
    }
}

// --- Element ID helpers (exported for tests) ---

fn msg_part_eid(base: u64, tag: const u8[:], msg_id: const u8[:], part_idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(key(base, tag), msg_id), part_idx)
}

fn artifact_pill_eid(base: u64, msg_id: const u8[:], part_idx: i64, art_idx: i64) -> u64 {
    kui_ui::eid_index(msg_part_eid(base, "tart", msg_id, part_idx), art_idx)
}

fn retry_msg_eid(base: u64, msg_id: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "retry"), msg_id)
}

fn tools_toggle_eid(base: u64, gid: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "tools"), gid)
}

// --- Input Processing (Editors, Keyboard Shortcuts, Clicks) ---

fn ensure_editors(s: AgentThreadScreen&, base: u64) {
    if !s.editors_init {
        s.editors_init = true;
        s.composer_editor = kui::Editor {
            id: key(base, "composer-editor"),
            mode: kui::InputMode.InlineMulti,
            placeholder: "Ask for anything…",
            ..
        };
        s.custom_answer_editor = kui::Editor {
            id: key(base, "custom-answer-editor"),
            mode: kui::InputMode.Single,
            placeholder: "Something else…",
            ..
        };
        s.inline_edit_editor = kui::Editor {
            id: key(base, "inline-edit-editor"),
            mode: kui::InputMode.Single,
            placeholder: "Adjust parameters before approving…",
            ..
        };
    }
}

fn process_composer_editor_input(s: AgentThreadScreen&, ui: kui_ui::Ui&) {
    if !ui.is_focused(s.composer_editor.id) { return; }

    var has_return = false;
    var has_escape = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Return" || k == "Enter" { has_return = true; }
            if k == "Escape" { has_escape = true; }
        }
    }

    if !has_return && !has_escape {
        let _ = kui::edit_input(s.composer_editor, ui);
        return;
    }

    // Handle events in chronological order so Enter submits, Shift+Enter inserts newline,
    // Escape cancels recording / stops streaming, and TextInput works in the same frame.
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput {
            if ev.codepoint >= 32 {
                var cp: u8[..256] = [];
                kui::append_utf8(cp, ev.codepoint);
                kui::insert_text(s.composer_editor, cp);
            } else {
                let raw = ui.event_key_name(ev);
                var off: i64 = 0;
                while off < raw.len {
                    let cp_v, nxt = kui_ui::utf8_next(raw, off);
                    off = nxt;
                    if cp_v >= 32 {
                        var cp: u8[..256] = [];
                        kui::append_utf8(cp, cp_v);
                        kui::insert_text(s.composer_editor, cp);
                    }
                }
            }
        } else if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Return" || k == "Enter" {
                if ev.shift {
                    if s.composer_editor.value.len < 256 {
                        kui::insert_text(s.composer_editor, "\n");
                    }
                } else if !ev.ctrl && !ev.meta {
                    let val = buf256(s.composer_editor.value);
                    if s.send_prompt(val) {
                        kui::set_text(s.composer_editor, "");
                    }
                }
            } else if k == "Escape" {
                if s.active_popover != ComposerPopover.None {
                    s.active_popover = ComposerPopover.None;
                } else if s.recording {
                    s.recording = false;
                    s.recording_started = -1.0;
                } else if s.is_streaming() {
                    s.stop_streaming();
                }
            } else if k == "Backspace" {
                if s.composer_editor.select_all {
                    kui::editor_replace(s.composer_editor, 0, s.composer_editor.value.len, "");
                } else if s.composer_editor.cursor > 0 {
                    let prev = kui::previous_char(s.composer_editor.value, s.composer_editor.cursor);
                    kui::editor_replace(s.composer_editor, prev, s.composer_editor.cursor, "");
                }
            } else if k == "Delete" {
                if s.composer_editor.select_all {
                    kui::editor_replace(s.composer_editor, 0, s.composer_editor.value.len, "");
                } else if s.composer_editor.cursor < s.composer_editor.value.len {
                    let nxt = kui::following_char(s.composer_editor.value, s.composer_editor.cursor);
                    kui::editor_replace(s.composer_editor, s.composer_editor.cursor, nxt, "");
                }
            }
        }
    }
}

fn process_single_editor_event(ed: kui::Editor&, ui: kui_ui::Ui&) -> kui::EditEvent {
    if !ui.is_focused(ed.id) { return kui::EditEvent.None; }
    var enter_alias = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev) == "Enter" {
            enter_alias = true;
        }
    }
    let out = kui::edit_input(ed, ui);
    if out == kui::EditEvent.None && enter_alias {
        return kui::EditEvent.Submitted;
    }
    out
}

fn handle_keys(s: AgentThreadScreen&, ui: kui_ui::Ui&, base: u64) {
    if s.editor_focused { return; }
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open {
        return;
    }

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        if ev.meta || ev.ctrl { continue; }
        let k = ui.event_key_name(ev);

        if k == "/" {
            s.active_popover = ComposerPopover.None;
            ui.set_focus(s.composer_editor.id, false);
            return;
        }
        if k == "End" {
            s.show_jump_pill = false;
            s.scroll_to_bottom_pending = true;
            return;
        }
        if k == "Escape" {
            if s.active_popover != ComposerPopover.None {
                s.active_popover = ComposerPopover.None;
                return;
            }
            if s.dock_state == DockState.Expanded && s.dock_index >= 0 && s.dock_index < s.decisions.len {
                let did = s.decisions[s.dock_index].id;
                s.dock_state = DockState.Minimized;
                s.emit(AgentThreadEvent.Later { decision_id: did });
                return;
            }
            if s.is_streaming() {
                s.stop_streaming();
                return;
            }
            if s.mobile_panel_open && (s.standalone || ui.viewport_w < 860.0 || s.measured_width < 560.0) {
                s.mobile_panel_open = false;
                if ui.viewport_w < 860.0 { s.shell.panel_open = false; }
                return;
            }
            return;
        }

        if s.dock_state == DockState.Expanded && s.dock_index >= 0 && s.dock_index < s.decisions.len {
            let dec = s.decisions[s.dock_index];
            if dec.is_approval {
                if k == "1" {
                    s.answer_docked_decision("Approved");
                    return;
                }
                if k == "2" {
                    s.answer_docked_decision("Approved with edits");
                    return;
                }
                if k == "3" {
                    s.dock_state = DockState.Minimized;
                    s.emit(AgentThreadEvent.Later { decision_id: dec.id });
                    return;
                }
            } else {
                let opt_len = dec.options.len;
                var digit: i64 = -1;
                if k == "1" { digit = 0; }
                else if k == "2" { digit = 1; }
                else if k == "3" { digit = 2; }
                else if k == "4" { digit = 3; }
                else if k == "5" { digit = 4; }

                if digit >= 0 {
                    if digit < opt_len {
                        s.answer_docked_decision(dec.options[digit].title);
                    } else if digit == opt_len {
                        ui.set_focus(s.custom_answer_editor.id, false);
                    }
                    return;
                }
                if k == "Down" || k == "ArrowDown" {
                    if opt_len > 0 {
                        s.dock_focus_row = (s.dock_focus_row + 1) % opt_len;
                    }
                    return;
                }
                if k == "Up" || k == "ArrowUp" {
                    if opt_len > 0 {
                        s.dock_focus_row = (s.dock_focus_row + opt_len - 1) % opt_len;
                    }
                    return;
                }
                if (k == "Return" || k == "Enter") && ui.clicked_eid == 0 {
                    if s.dock_focus_row >= 0 && s.dock_focus_row < opt_len {
                        s.answer_docked_decision(dec.options[s.dock_focus_row].title);
                    }
                    return;
                }
            }
        }
    }
    let _ = base;
}

fn update(s: AgentThreadScreen&, ui: kui_ui::Ui&, base: u64) {
    s.events.clear();
    s.ensure_editors(base);

    let comp_foc = ui.is_focused(s.composer_editor.id);
    let cust_foc = ui.is_focused(s.custom_answer_editor.id);
    let edit_foc = ui.is_focused(s.inline_edit_editor.id);
    if comp_foc && !s.composer_was_focused {
        s.active_popover = ComposerPopover.None;
    }
    s.composer_was_focused = comp_foc;
    s.editor_focused = comp_foc || cust_foc || edit_foc;

    // 1. Focused editor inputs
    if comp_foc {
        s.process_composer_editor_input(ui);
    } else if cust_foc {
        let cev = process_single_editor_event(s.custom_answer_editor, ui);
        match cev {
            Submitted => {
                let val = buf96(trim_ws(s.custom_answer_editor.value));
                if val.len > 0 {
                    s.answer_docked_decision(val);
                    kui::set_text(s.custom_answer_editor, "");
                }
            },
            Cancelled => {
                if s.dock_index >= 0 && s.dock_index < s.decisions.len {
                    let did = s.decisions[s.dock_index].id;
                    s.dock_state = DockState.Minimized;
                    s.emit(AgentThreadEvent.Later { decision_id: did });
                    ui.set_focus(base, false);
                }
            },
            _ => {},
        }
    } else if edit_foc {
        let eev = process_single_editor_event(s.inline_edit_editor, ui);
        match eev {
            Submitted => {
                if s.editing_approval_id.len > 0 {
                    let aid = s.editing_approval_id;
                    let note = buf96(trim_ws(s.inline_edit_editor.value));
                    s.resolve_inline_approval(aid, approval_edited(note));
                    kui::set_text(s.inline_edit_editor, "");
                }
            },
            Cancelled => {
                s.editing_approval_id.clear();
                ui.set_focus(base, false);
            },
            _ => {},
        }
    }

    // 2. Screen-level keyboard shortcuts when no editor is focused
    s.handle_keys(ui, base);

    // 3. Header controls
    if ui.was_clicked(key(base, "head-running")) {
        s.emit(AgentThreadEvent.Navigate { label: buf48("Tasks") });
    }
    if ui.was_clicked(key(base, "head-needs")) {
        if s.decisions.len > 0 {
            s.dock_state = DockState.Expanded;
        } else {
            s.emit(AgentThreadEvent.OpenInbox { has_item: false, item_id: [] });
            s.emit(AgentThreadEvent.Navigate { label: buf48("Inbox") });
        }
    }

    // 4. Connection banner retry
    if ui.was_clicked(key(base, "banner-retry")) {
        s.set_connection(ThreadConnection.Online);
        s.emit(AgentThreadEvent.Reconnect);
    }

    // 5. Empty state CTA
    if ui.was_clicked(key(base, "empty-start-chat")) {
        s.empty = false;
        ui.set_focus(s.composer_editor.id, false);
        s.emit(AgentThreadEvent.Navigate { label: buf48("New chat") });
    }

    // 6. Away card actions
    if ui.was_clicked(key(base, "away-ingest")) { s.open_task_in_panel("ingest"); }
    if ui.was_clicked(key(base, "away-weekly")) { s.open_task_in_panel("weekly"); }
    if ui.was_clicked(key(base, "away-open-inbox")) {
        s.emit(AgentThreadEvent.OpenInbox { has_item: false, item_id: [] });
        s.emit(AgentThreadEvent.Navigate { label: buf48("Inbox") });
    }
    if ui.was_clicked(key(base, "away-mark-read")) {
        s.show_away_card = false;
    }

    // 7. Jump-to-latest pill
    if ui.was_clicked(key(base, "jump-latest")) {
        s.show_jump_pill = false;
        s.scroll_to_bottom_pending = true;
    }

    // 8. Message & part interactions
    for mi in 0..s.messages.len {
        let m = s.messages[mi];
        match m {
            User u => {
                if u.status == UserMessageStatus.Failed && ui.was_clicked(retry_msg_eid(base, u.id)) {
                    s.messages[mi] = ThreadMessage.User {
                        id: u.id,
                        has_context_note: u.has_context_note,
                        context_note: u.context_note,
                        text: u.text,
                        attachments: u.attachments,
                        status: UserMessageStatus.Sent,
                    };
                    s.emit(AgentThreadEvent.Retry { id: u.id });
                }
            },
            Agent a => {
                for pi in 0..a.parts.len {
                    let pt = a.parts[pi];
                    match pt {
                        Tools tg => {
                            if ui.was_clicked(tools_toggle_eid(base, tg.id)) {
                                s.toggle_tool_group(tg.id);
                            }
                        },
                        Task tc => {
                            if ui.was_clicked(msg_part_eid(base, "tcard", a.id, pi))
                                || ui.was_clicked(msg_part_eid(base, "tcard-open", a.id, pi))
                            {
                                s.open_task_in_panel(tc.card.id);
                            }
                        },
                        Artifacts arts => {
                            for ai in 0..arts.names.len {
                                if ui.was_clicked(artifact_pill_eid(base, a.id, pi, ai)) {
                                    s.open_artifact_in_panel(arts.names[ai]);
                                }
                            }
                        },
                        Asked ak => {
                            if !ak.answered && ui.was_clicked(msg_part_eid(base, "asked", a.id, pi)) {
                                var pos: i64 = -1;
                                for di in 0..s.decisions.len {
                                    if s.decisions[di].id == ak.id { pos = di; break; }
                                }
                                if pos >= 0 {
                                    s.dock_index = pos;
                                    s.dock_state = DockState.Expanded;
                                } else {
                                    s.emit(AgentThreadEvent.OpenInbox { has_item: true, item_id: buf32(ak.id) });
                                }
                            }
                        },
                        Approval ap => {
                            let is_pending = match ap.card.outcome { None => true, _ => false };
                            if is_pending {
                                if ui.was_clicked(msg_part_eid(base, "appr-ok", a.id, pi)) {
                                    s.resolve_inline_approval(ap.card.id, ApprovalOutcome.Approved);
                                } else if ui.was_clicked(msg_part_eid(base, "appr-skip", a.id, pi)) {
                                    s.resolve_inline_approval(ap.card.id, ApprovalOutcome.Skipped);
                                } else if ui.was_clicked(msg_part_eid(base, "appr-edit", a.id, pi)) {
                                    s.editing_approval_id = ap.card.id;
                                    s.scroll_to_bottom_pending = true;
                                    ui.set_focus(s.inline_edit_editor.id, false);
                                } else if ui.was_clicked(msg_part_eid(base, "appr-save", a.id, pi)) {
                                    let note = buf96(trim_ws(s.inline_edit_editor.value));
                                    s.resolve_inline_approval(ap.card.id, approval_edited(note));
                                    kui::set_text(s.inline_edit_editor, "");
                                }
                            }
                        },
                        Error er => {
                            if er.retryable && ui.was_clicked(msg_part_eid(base, "err-retry", a.id, pi)) {
                                s.emit(AgentThreadEvent.Retry { id: a.id });
                            }
                        },
                        _ => {},
                    }
                }
            },
        }
    }

    // 9. Decision dock interactions
    if ui.was_clicked(key(base, "dock-show-btn")) {
        s.dock_state = DockState.Expanded;
    }
    if s.decisions.len > 0 && s.dock_state == DockState.Expanded {
        if s.dock_index >= s.decisions.len { s.dock_index = s.decisions.len - 1; }
        let dec = s.decisions[s.dock_index];
        if ui.was_clicked(key(base, "dock-prev")) {
            let n = max(1, s.decisions.len);
            s.dock_index = (s.dock_index + n - 1) % n;
            s.dock_focus_row = 0;
        } else if ui.was_clicked(key(base, "dock-next")) {
            let n = max(1, s.decisions.len);
            s.dock_index = (s.dock_index + 1) % n;
            s.dock_focus_row = 0;
        } else if ui.was_clicked(key(base, "dock-later")) {
            s.dock_state = DockState.Minimized;
            s.emit(AgentThreadEvent.Later { decision_id: dec.id });
        } else if dec.is_approval {
            if ui.was_clicked(key(base, "dock-appr-skip")) {
                s.dock_state = DockState.Minimized;
                s.emit(AgentThreadEvent.Later { decision_id: dec.id });
            } else if ui.was_clicked(key(base, "dock-appr-edit")) {
                s.answer_docked_decision("Approved with rollout cap");
            } else if ui.was_clicked(key(base, "dock-appr-ok")) {
                s.answer_docked_decision("Approved");
            }
        } else {
            for oi in 0..dec.options.len {
                if ui.was_clicked(kui_ui::eid_index(key(base, "dock-opt"), oi)) {
                    s.answer_docked_decision(dec.options[oi].title);
                    break;
                }
            }
            if ui.was_clicked(key(base, "dock-custom-send")) {
                let val = buf96(trim_ws(s.custom_answer_editor.value));
                if val.len > 0 {
                    s.answer_docked_decision(val);
                    kui::set_text(s.custom_answer_editor, "");
                }
            }
        }
    }

    // 10. Staged attachments removal
    for ai in 0..s.attachments.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "rm-att"), ai)) {
            var next: ThreadAttachment[..6] = [];
            for j in 0..s.attachments.len {
                if j != ai { next.push(s.attachments[j]); }
            }
            s.attachments = next;
            break;
        }
    }

    // 11. Composer popovers & menu items
    var pop_handled = false;
    if s.active_popover == ComposerPopover.AddMenu {
        if ui.was_clicked(key(base, "add-file-item")) {
            if s.attachments.len < 6 {
                s.attachments.push(attachment_ready("staging-config.toml", "14 KB"));
            }
            s.active_popover = ComposerPopover.None;
            pop_handled = true;
        }
        let app_names: (const u8[:])[4] = ["Gmail", "Google Drive", "Slack", "Linear"];
        for pi in 0..4 {
            if ui.was_clicked(kui_ui::eid_index(key(base, "add-app"), pi)) {
                if s.attachments.len < 6 {
                    let lbl: u8[>..] = str(app_names[pi], " context");
                    s.attachments.push(attachment_ready(lbl, "Connected"));
                }
                s.active_popover = ComposerPopover.None;
                pop_handled = true;
            }
        }
    } else if s.active_popover == ComposerPopover.ApprovalMenu {
        let pols: ApprovalPolicy[3] = [
            ApprovalPolicy.RequestApproval,
            ApprovalPolicy.AutoSafe,
            ApprovalPolicy.FullAutonomy,
        ];
        for ai in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(key(base, "pol-opt"), ai)) {
                s.approval_policy = pols[ai];
                s.active_popover = ComposerPopover.None;
                pop_handled = true;
            }
        }
    } else if s.active_popover == ComposerPopover.ModelMenu {
        for mi in 0..s.models.len {
            if ui.was_clicked(kui_ui::eid_index(key(base, "mdl-opt"), mi)) {
                s.selected_model = mi;
                s.active_popover = ComposerPopover.None;
                pop_handled = true;
            }
        }
    }

    // Composer toolbar toggles
    if ui.was_clicked(key(base, "composer-plus")) {
        s.active_popover = if s.active_popover == ComposerPopover.AddMenu {
            ComposerPopover.None
        } else {
            ComposerPopover.AddMenu
        };
        pop_handled = true;
    } else if ui.was_clicked(key(base, "composer-approval")) {
        s.active_popover = if s.active_popover == ComposerPopover.ApprovalMenu {
            ComposerPopover.None
        } else {
            ComposerPopover.ApprovalMenu
        };
        pop_handled = true;
    } else if ui.was_clicked(key(base, "composer-model-btn")) {
        s.active_popover = if s.active_popover == ComposerPopover.ModelMenu {
            ComposerPopover.None
        } else {
            ComposerPopover.ModelMenu
        };
        pop_handled = true;
    } else if !pop_handled && s.active_popover != ComposerPopover.None && ui.clicked_eid != 0 {
        // Click outside popover dismisses it
        if ui.clicked_eid != key(base, "add-menu")
            && ui.clicked_eid != key(base, "approval-menu")
            && ui.clicked_eid != key(base, "model-menu")
        {
            s.active_popover = ComposerPopover.None;
        }
    }

    // 12. Voice recording & Send / Stop controls
    if ui.was_clicked(key(base, "composer-mic")) {
        s.recording = true;
        s.recording_started = kui_ui::now_secs();
    } else if ui.was_clicked(key(base, "voice-cancel")) {
        s.recording = false;
        s.recording_started = -1.0;
    } else if ui.was_clicked(key(base, "voice-commit")) {
        s.recording = false;
        s.recording_started = -1.0;
        kui::set_text(s.composer_editor, "Use Kafka with 24-hour retention and ship staging first.");
    } else if ui.was_clicked(key(base, "composer-stop")) {
        s.stop_streaming();
    } else if ui.was_clicked(key(base, "composer-send")) {
        let val = buf256(s.composer_editor.value);
        if s.send_prompt(val) {
            kui::set_text(s.composer_editor, "");
        }
    }

    // 13. Work panel & mobile work sheet interactions
    if ui.was_clicked(key(base, "close-mobile-work")) || ui.was_clicked(key(base, "mobile-work-scrim")) {
        s.mobile_panel_open = false;
        if ui.viewport_w < 860.0 { s.shell.panel_open = false; }
    }
    for ti in 0..s.work_tabs.len {
        if ui.was_clicked(kui_ui::eid_index(key(base, "wtab-close"), ti)) {
            s.close_work_tab(ti);
            break;
        }
        if ui.was_clicked(kui_ui::eid_index(key(base, "wtab"), ti)) {
            s.active_work_tab = ti;
        }
    }
    if ui.was_clicked(key(base, "tp-decide-btn")) {
        if s.decisions.len > 0 {
            s.dock_state = DockState.Expanded;
        } else {
            s.emit(AgentThreadEvent.OpenInbox { has_item: false, item_id: [] });
        }
    }
    if s.work_tabs.len > 0 {
        let cur_idx = min(s.active_work_tab, s.work_tabs.len - 1);
        match s.work_tabs[cur_idx] {
            Task t => {
                let rec = task_detail_by_id(t.id);
                for ai in 0..rec.art_count {
                    if ui.was_clicked(kui_ui::eid_index(key(base, "tp-art"), ai)) {
                        s.open_artifact_in_panel(rec.artifacts[ai]);
                    }
                }
                if ui.was_clicked(key(base, "tp-show-in-tasks")) {
                    s.emit(AgentThreadEvent.ShowInTasks { task_id: buf32(rec.id) });
                    s.emit(AgentThreadEvent.Navigate { label: buf48("Tasks") });
                }
            },
            _ => {},
        }
    }
}

// --- Shared Micro-Widgets ---

fn thread_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    style_kind: kui::ProBtnStyle,
    height_px: f32 = 26.0,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let small = height_px <= 29.0;
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap());
    if bc.a > 0.001 { el = el.border_1().border_color(bc); }
    el
}

fn thread_btn_icon(
    ui: kui_ui::Ui&,
    eid: u64,
    icon: kui::ProIcon,
    label: const u8[:],
    style_kind: kui::ProBtnStyle,
    height_px: f32 = 26.0,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let small = height_px <= 29.0;
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let isz: f32 = if small { 13.0 } else { 14.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, icon, isz, fg_c))
        .child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap());
    if bc.a > 0.001 { el = el.border_1().border_color(bc); }
    el
}

fn thread_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    icon: kui::ProIcon,
    label: const u8[:],
    size_px: f32 = 28.0,
    active: bool = false,
) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .size(size_px)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(if active { p.select } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui::pro_icon(ui, icon, max(13.0, size_px * 0.52), if active { p.ink } else { p.muted }))
}

fn skel_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, radius: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let wave: f32 = 0.5 + 0.5 * sin(phase * 6.2831853);
    let alpha: f32 = if p.dark { 0.05 + 0.05 * wave } else { 0.035 + 0.04 * wave };
    let col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, alpha) } else { kgpui::hsla(0.0, 0.0, 0.0, alpha) };
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(radius).bg(col)
}

// Bare 16x16 3x3 mirrored purple pixel mark with live wave when streaming.
fn orchestrator_pixel_mark(ui: kui_ui::Ui&, color: kgpui::Hsla, busy: bool, elapsed_ms: f32, reduced: bool) -> kui_ui::El {
    let cells = kui::agent_pixel_cells("Orchestrator");
    var grid = kui_ui::div(ui)
        .size(16.0)
        .flex_none()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(1.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let i = r * 3 + c;
            let on = cells[i];
            let alpha: f32 = if busy && !reduced {
                let phase = ((elapsed_ms + kui::AGENT_WAVE_MS[i]) / 1200.0) * 6.2831853;
                let wave = 0.55 + 0.45 * cos(phase);
                if on { wave } else { 0.16 * wave }
            } else if on {
                1.0
            } else {
                0.0
            };
            row = row.child(
                kui_ui::div(ui)
                    .size(3.0)
                    .rounded(0.75)
                    .bg(color.opacity(alpha)),
            );
        }
        grid = grid.child(row);
    }
    grid
}

fn thread_pie_ring(ui: kui_ui::Ui&, progress_v: f32, side: f32, color: kgpui::Hsla, done: bool) -> kui_ui::El {
    let pct = kui_ui::clamp01(progress_v);
    if done {
        return kui_ui::div(ui)
            .relative()
            .size(side)
            .flex_none()
            .child(kui::pro_progress_ring(ui, 1.0, side, color, 1.5))
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 9.0, color)),
            );
    }
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = side * 0.5;
    let cy = side * 0.5;
    let outer_r = (side - 1.6) * 0.5;
    pb.add_circle(cx, cy, outer_r, 24);
    pb.stroke_into(dl, 1.45, color, true);
    if pct > 0.005 {
        let inner_r = max(1.5, side * 0.5 - 3.0);
        let raw_steps = (ceil(24.0 * pct) as i64);
        let steps = if raw_steps < 3 { 3 } else { raw_steps };
        pb.reset();
        pb.move_to(kui_ui::point(cx, cy));
        for i in 0..(steps + 1) {
            let frac = ((i as f32) / steps) * pct;
            let a = frac * 6.2831853 - 1.5707963;
            pb.line_to(kui_ui::point(cx + inner_r * cos(a), cy + inner_r * sin(a)));
        }
        pb.close();
        pb.fill_into(dl, color);
    }
    kui_ui::div(ui)
        .size(side)
        .flex_none()
        .child(kui_ui::canvas_el(ui, side, side, dl.vertices))
}

fn render_inline_multi_editor(
    ui: kui_ui::Ui&,
    ed: const kui::Editor&,
    placeholder: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    let empty = ed.value.len == 0;
    let focused = ui.is_focused(ed.id);
    let size: f32 = 13.5;
    let lh: f32 = 19.0;

    var box_el = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(kgpui::Role.TextInput)
        .aria_label(placeholder)
        .tab_index(0)
        .relative()
        .w_full()
        .h(40.0)
        .overflow_hidden()
        .cursor_text()
        .flex_col()
        .pt(1.0);

    if focused && ed.select_all && !empty {
        box_el = box_el.child(kui_ui::div(ui).absolute().inset_0().rounded(4.0).bg(p.accent_soft));
    }

    if empty {
        box_el = box_el.child(
            kui_ui::text_el(ui, placeholder)
                .text_size(size)
                .line_height(lh)
                .text_color(p.muted)
                .whitespace_nowrap(),
        );
        if focused {
            box_el = box_el.child(
                kui_ui::div(ui).absolute().top(2.0).left(0.0).w(1.3).h(16.5).bg(p.ink),
            );
        }
        return box_el;
    }

    // Render explicit newline-delimited lines and compute exact caret position
    let cur_pos = min(ed.cursor, ed.value.len);
    var line_start: i64 = 0;
    var line_idx: i64 = 0;
    var caret_line: i64 = 0;
    var caret_x: f32 = 0.0;
    var caret_found = false;

    for i in 0..(ed.value.len + 1) {
        let is_end = i == ed.value.len;
        let is_nl = !is_end && ed.value[i] == '\n';
        if is_nl || is_end {
            let seg = ed.value[line_start..i];
            if !caret_found && cur_pos >= line_start && cur_pos <= i {
                caret_line = line_idx;
                caret_x = kui_ui::measure_text_width(ed.value[line_start..cur_pos], size);
                caret_found = true;
            }
            box_el = box_el.child(
                kui_ui::text_el(ui, seg)
                    .w_full()
                    .h(lh)
                    .flex_none()
                    .text_size(size)
                    .line_height(lh)
                    .text_color(p.ink),
            );
            line_start = i + 1;
            line_idx += 1;
        }
    }

    if focused && !ed.select_all {
        let cy = 1.0 + caret_line * lh + 1.0;
        box_el = box_el.child(
            kui_ui::div(ui).absolute().top(cy).left(caret_x).w(1.3).h(16.5).bg(p.ink),
        );
    }
    box_el
}

// --- Section Renderers ---

fn render_away_card(s: const AgentThreadScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let wait_bg = if p.dark {
        kgpui::hsla(25.0 / 360.0, 1.0, 0.49, 0.145)
    } else {
        kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.16)
    };
    let tids: (const u8[:])[2] = ["away-ingest", "away-weekly"];
    let names: (const u8[:])[2] = ["Ingest pipeline", "Weekly update"];
    let notes: (const u8[:])[2] = ["Which queue should ingest use?", "Ready to send to 14 recipients"];

    var card = kui_ui::div(ui)
        .p(10.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .px_pad(6.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "While you were away", "你离开期间")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "2 done · 3 need you", "2 项完成 · 3 项待确认")).text_size(12.0).text_color(p.muted)),
        );

    for i in 0..2 {
        card = card.child(
            kui_ui::div(ui)
                .id_u64(key(base, tids[i]))
                .role(kgpui::Role.Button)
                .aria_label(names[i])
                .tab_index(0)
                .h(32.0)
                .px_pad(6.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(p.amber))
                .child(kui_ui::text_el(ui, names[i]).flex_none().text_size(13.0).text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, notes[i]).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .px_pad(6.0)
                        .h(18.0)
                        .flex_none()
                        .rounded(4.0)
                        .bg(wait_bg)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待确认")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap()),
                ),
        );
    }

    card = card.child(
        kui_ui::div(ui)
            .px_pad(4.0)
            .pt(2.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(thread_btn(ui, key(base, "away-open-inbox"), kui::tr(ui, "Open Inbox", "打开收件箱"), kui::ProBtnStyle.Ghost, 26.0))
            .child(thread_btn(ui, key(base, "away-mark-read"), kui::tr(ui, "Mark as read", "标为已读"), kui::ProBtnStyle.Ghost, 26.0)),
    );
    let _ = s;
    card
}

fn render_part(
    s: const AgentThreadScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    part: ThreadPart,
    msg_id: const u8[:],
    part_idx: i64,
    streaming: bool,
    tight_top: bool,
    elapsed_ms: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    match part {
        Text tx => {
            let caret_alpha: f32 = if reduced {
                0.45
            } else {
                0.20 + 0.45 * abs(cos((elapsed_ms / 1100.0) * 6.2831853))
            };
            var wrap = kui_ui::div(ui)
                .w_full()
                .flex_row()
                .flex_wrap()
                .items_center()
                .child(
                    kui_ui::text_el(ui, tx.text)
                        .text_size(14.0)
                        .line_height(22.4)
                        .text_color(p.ink),
                );
            if streaming {
                wrap = wrap.child(
                    kui_ui::div(ui)
                        .ml(3.0)
                        .w(2.0)
                        .h(14.0)
                        .flex_none()
                        .rounded(1.0)
                        .bg(p.ink.opacity(caret_alpha)),
                );
            }
            wrap
        },
        Tools tg => {
            let is_open = s.is_tool_expanded(tg.id);
            var any_failed = false;
            var any_running = false;
            for ci in 0..tg.calls.len {
                if tg.calls[ci].status == ThreadToolStatus.Failed { any_failed = true; }
                if tg.calls[ci].status == ThreadToolStatus.Running { any_running = true; }
            }
            let lead_color = if any_failed { p.red } else if any_running { p.muted } else { p.green };
            let lead_icon = if any_failed {
                kui::ProIcon.AlertTriangle
            } else if any_running {
                kui::ProIcon.Refresh
            } else {
                kui::ProIcon.Check
            };
            let chev = if is_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight };

            var grp = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .items_start()
                .child(
                    kui_ui::div(ui)
                        .id_u64(tools_toggle_eid(base, tg.id))
                        .role(kgpui::Role.Button)
                        .aria_label(tg.summary_label)
                        .expanded(is_open)
                        .tab_index(0)
                        .ml(-8.0)
                        .h(28.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, lead_icon, 14.0, lead_color))
                        .child(kui_ui::text_el(ui, tg.summary_label).text_size(13.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui::pro_icon(ui, chev, 12.0, p.faint)),
                );

            let fold_amt = kui::pro_phase(ui, kui_ui::eid_child(key(base, "tools-fold"), tg.id), is_open, 0.22, 0.18);
            if is_open || fold_amt > 0.001 {
                var list = kui_ui::div(ui)
                    .w_full()
                    .pt(2.0)
                    .ml(6.0)
                    .pl(12.0)
                    .border_l_1()
                    .border_color(p.line)
                    .flex_col();
                for ci in 0..tg.calls.len {
                    let call = tg.calls[ci];
                    let st_ic = match call.status {
                        Done => kui::ProIcon.Check,
                        Failed => kui::ProIcon.AlertTriangle,
                        Running => kui::ProIcon.Refresh,
                        Stopped => kui::ProIcon.Minus,
                    };
                    let st_c = match call.status {
                        Done => p.green,
                        Failed => p.red,
                        Running => p.blue,
                        Stopped => p.faint,
                    };
                    list = list.child(
                        kui_ui::div(ui)
                            .h(28.0)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(kui::pro_icon(ui, st_ic, 12.0, st_c))
                            .child(kui::pro_icon(ui, call.icon, 13.0, p.faint))
                            .child(
                                kui_ui::text_el(ui, call.label)
                                    .flex_1()
                                    .min_w_0()
                                    .truncate()
                                    .text_size(13.0)
                                    .text_color(if call.status == ThreadToolStatus.Running { p.ink } else { p.text }),
                            )
                            .child(
                                kui_ui::text_el(ui, call.duration_label)
                                    .flex_none()
                                    .text_size(12.0)
                                    .text_color(p.faint)
                                    .whitespace_nowrap(),
                            ),
                    );
                }
                let est_h: f32 = tg.calls.len * 28.0 + 4.0;
                grp = grp.child(kui::pro_fold(
                    ui,
                    kui_ui::eid_child(key(base, "tools-fold-body"), tg.id),
                    fold_amt,
                    est_h,
                    list,
                ));
            }
            grp
        },
        Task tc => {
            let c = tc.card;
            let ring_c = if c.done { p.green } else { ring_tone_color(c.ring_tone, p) };
            var card_el = kui_ui::div(ui)
                .id_u64(msg_part_eid(base, "tcard", msg_id, part_idx))
                .role(kgpui::Role.Button)
                .aria_label(c.title)
                .tab_index(0)
                .w_full()
                .min_h(52.0)
                .pl(12.0)
                .pr(8.0)
                .py_pad(8.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(12.0)
                .cursor_pointer()
                .child(thread_pie_ring(ui, c.progress(), 14.0, ring_c, c.done))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(kui_ui::text_el(ui, c.title).text_size(13.0).font_medium().line_height(20.0).text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, c.status_text).text_size(12.0).line_height(16.0).text_color(p.muted).truncate()),
                );
            if c.total_steps > 0 {
                let ratio_s: u8[>..] = str(c.done_steps, " / ", c.total_steps);
                card_el = card_el.child(
                    kui_ui::text_el(ui, ratio_s).flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap(),
                );
            }
            card_el = card_el.child(thread_btn(
                ui,
                msg_part_eid(base, "tcard-open", msg_id, part_idx),
                kui::tr(ui, "Open", "打开"),
                kui::ProBtnStyle.Ghost,
                26.0,
            ));
            if tight_top { card_el = card_el.mt(-4.0); }
            card_el
        },
        Artifacts arts => {
            var row = kui_ui::div(ui)
                .mt(-2.0)
                .flex_row()
                .flex_wrap()
                .gap(6.0);
            for ai in 0..arts.names.len {
                let fname = arts.names[ai];
                row = row.child(
                    kui_ui::div(ui)
                        .id_u64(artifact_pill_eid(base, msg_id, part_idx, ai))
                        .role(kgpui::Role.Button)
                        .aria_label(fname)
                        .tab_index(0)
                        .h(26.0)
                        .pl(7.0)
                        .pr(9.0)
                        .rounded(6.0)
                        .bg(p.chip)
                        .hover_bg(p.chip_hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .cursor_pointer()
                        .child(kui::pro_svg(ui, thread_file_svg(fname), 12.0, 12.0, thread_file_tint(fname, p)))
                        .child(kui_ui::text_el(ui, fname).text_size(12.0).text_color(p.ink).whitespace_nowrap()),
                );
            }
            row
        },
        Asked ak => {
            let dot_c = if ak.answered { p.green } else { p.amber };
            let state_lbl = if ak.answered {
                kui::tr(ui, "· answered below", "· 已在下方回答")
            } else {
                kui::tr(ui, "· waiting", "· 等待确认")
            };
            let q_txt: u8[>..] = str(kui::tr(ui, "Asked", "询问"), ": ", ak.question);
            kui_ui::div(ui)
                .id_u64(msg_part_eid(base, "asked", msg_id, part_idx))
                .role(kgpui::Role.Button)
                .aria_label(q_txt)
                .tab_index(0)
                .min_h(28.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(kui_ui::div(ui).ml(4.0).mr(4.0).size(6.0).flex_none().rounded_full().bg(dot_c))
                .child(kui_ui::text_el(ui, q_txt).min_w_0().truncate().text_size(13.0).text_color(p.text))
                .child(kui_ui::text_el(ui, state_lbl).flex_none().text_size(13.0).text_color(p.faint).whitespace_nowrap())
        },
        Approval ap => {
            let c = ap.card;
            let is_editing = s.editing_approval_id.len > 0 && s.editing_approval_id == c.id;

            var top_row = kui_ui::div(ui).flex_row().items_center().gap(10.0);
            if c.has_app && c.app.len > 0 {
                top_row = top_row.child(kui::pro_app_tile(ui, c.app, 26.0));
            }
            top_row = top_row.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .child(kui_ui::text_el(ui, c.title).text_size(13.0).font_medium().text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, c.summary).text_size(12.0).text_color(p.muted)),
            );

            var box_el = kui_ui::div(ui)
                .w_full()
                .p(12.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(10.0)
                .child(top_row);

            if c.facts.len > 0 {
                var frow = kui_ui::div(ui)
                    .px_pad(8.0)
                    .py_pad(6.0)
                    .rounded(8.0)
                    .bg(p.chip)
                    .flex_row()
                    .flex_wrap()
                    .gap(14.0);
                for fi in 0..c.facts.len {
                    let k_lbl: u8[>..] = str(c.facts[fi].label, ":");
                    frow = frow.child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .child(kui_ui::text_el(ui, k_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, c.facts[fi].value).text_size(12.0).text_color(p.ink).whitespace_nowrap()),
                    );
                }
                box_el = box_el.child(frow);
            }

            match c.outcome {
                Approved => {
                    box_el = box_el.child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green_ink))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Approved", "已批准")).text_size(12.5).font_medium().text_color(p.green_ink)),
                    );
                },
                Edited ed => {
                    let lbl: u8[>..] = if ed.edited_note.len == 0 {
                        str(kui::tr(ui, "Approved with edits", "修改后已批准"))
                    } else {
                        str(kui::tr(ui, "Edited", "已修改"), ": ", ed.edited_note)
                    };
                    box_el = box_el.child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.blue))
                            .child(kui_ui::text_el(ui, lbl).text_size(12.5).font_medium().text_color(p.blue)),
                    );
                },
                Skipped => {
                    box_el = box_el.child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Minus, 13.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Skipped", "已跳过")).text_size(12.5).font_medium().text_color(p.muted)),
                    );
                },
                None => {
                    var foot_col = kui_ui::div(ui).w_full().flex_col();
                    let edit_amt = kui::pro_phase(ui, msg_part_eid(base, "appr-edit-fold", msg_id, part_idx), is_editing, 0.20, 0.16);
                    if is_editing || edit_amt > 0.001 {
                        let ph = kui::tr(ui, "Adjust parameters before approving…", "审批前调整参数…");
                        var edit_inner = kui_ui::div(ui)
                            .h(32.0)
                            .px_pad(8.0)
                            .rounded(7.0)
                            .bg(p.panel)
                            .border_1()
                            .border_color(p.line_strong)
                            .flex_row()
                            .items_center()
                            .gap(8.0);
                        if is_editing {
                            edit_inner = edit_inner.child(
                                kui::input_line(ui, s.inline_edit_editor, ph, 12.5, 26.0, p.ink, p.muted, p.accent_soft),
                            );
                        } else {
                            edit_inner = edit_inner.child(kui_ui::div(ui).flex_1().min_w_0());
                        }
                        edit_inner = edit_inner.child(thread_btn(
                            ui,
                            msg_part_eid(base, "appr-save", msg_id, part_idx),
                            kui::tr(ui, "Save & approve", "保存并批准"),
                            kui::ProBtnStyle.Primary,
                            24.0,
                        ));
                        let edit_wrap = kui_ui::div(ui).w_full().pb(8.0).child(edit_inner);
                        foot_col = foot_col.child(kui::pro_fold(
                            ui,
                            msg_part_eid(base, "appr-edit-fold-body", msg_id, part_idx),
                            edit_amt,
                            40.0,
                            edit_wrap,
                        ));
                    }
                    foot_col = foot_col.child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .justify_end()
                            .gap(6.0)
                            .child(thread_btn(
                                ui,
                                msg_part_eid(base, "appr-skip", msg_id, part_idx),
                                kui::tr(ui, "Skip", "跳过"),
                                kui::ProBtnStyle.Ghost,
                                26.0,
                            ))
                            .child(thread_btn(
                                ui,
                                msg_part_eid(base, "appr-edit", msg_id, part_idx),
                                kui::tr(ui, "Edit", "编辑"),
                                kui::ProBtnStyle.Secondary,
                                26.0,
                            ))
                            .child(thread_btn_icon(
                                ui,
                                msg_part_eid(base, "appr-ok", msg_id, part_idx),
                                kui::ProIcon.Check,
                                kui::tr(ui, "Approve", "批准"),
                                kui::ProBtnStyle.Primary,
                                26.0,
                            )),
                    );
                    box_el = box_el.child(foot_col);
                },
            }
            box_el
        },
        Error er => {
            var row = kui_ui::div(ui)
                .min_h(28.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 14.0, p.red))
                .child(kui_ui::text_el(ui, er.text).flex_1().min_w_0().text_size(13.0).text_color(p.text));
            if er.retryable {
                row = row.child(thread_btn(
                    ui,
                    msg_part_eid(base, "err-retry", msg_id, part_idx),
                    kui::tr(ui, "Retry", "重试"),
                    kui::ProBtnStyle.Secondary,
                    26.0,
                ));
            }
            row
        },
    }
}

fn render_message(
    s: const AgentThreadScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    msg: ThreadMessage,
    col_w: f32,
    narrow: bool,
    elapsed_ms: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    match msg {
        User u => {
            let max_pct: f32 = if narrow { 0.88 } else { 0.80 };
            let max_bubble_w = max(140.0, col_w * max_pct);
            let dimmed = u.status == UserMessageStatus.Queued || u.status == UserMessageStatus.Sending;

            var col = kui_ui::div(ui)
                .w_full()
                .flex_col()
                .items_end()
                .gap(6.0);

            if u.has_context_note && u.context_note.len > 0 {
                col = col.child(
                    kui_ui::text_el(ui, u.context_note)
                        .max_w(max_bubble_w)
                        .mr(4.0)
                        .text_size(12.0)
                        .text_color(p.muted)
                        .truncate(),
                );
            }

            if u.attachments.len > 0 {
                var att_row = kui_ui::div(ui)
                    .max_w(max_bubble_w)
                    .flex_row()
                    .flex_wrap()
                    .justify_end()
                    .gap(6.0);
                for ai in 0..u.attachments.len {
                    att_row = att_row.child(
                        kui_ui::div(ui)
                            .h(30.0)
                            .px_pad(9.0)
                            .rounded(8.0)
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 12.0, p.muted))
                            .child(kui_ui::text_el(ui, u.attachments[ai].name).text_size(12.0).text_color(p.ink).whitespace_nowrap()),
                    );
                }
                col = col.child(att_row);
            }

            var bubble = kui_ui::div(ui)
                .max_w(max_bubble_w)
                .px_pad(14.0)
                .py_pad(8.0)
                .rounded(16.0)
                .bg(p.chip)
                .child(kui_ui::text_el(ui, u.text).text_size(14.0).line_height(22.0).text_color(p.ink));
            if dimmed { bubble = bubble.opacity(0.55); }
            col = col.child(bubble);

            if u.status == UserMessageStatus.Queued {
                col = col.child(
                    kui_ui::div(ui)
                        .mr(4.0)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Clock, 12.0, p.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Waiting to send", "等待发送")).text_size(12.0).text_color(p.muted)),
                );
            } else if u.status == UserMessageStatus.Failed {
                col = col.child(
                    kui_ui::div(ui)
                        .mr(4.0)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Not sent", "发送失败")).text_size(12.0).text_color(p.red_ink))
                        .child(thread_btn(
                            ui,
                            retry_msg_eid(base, u.id),
                            kui::tr(ui, "Retry", "重试"),
                            kui::ProBtnStyle.Ghost,
                            24.0,
                        )),
                );
            }
            col
        },
        Agent a => {
            var agent_col = kui_ui::div(ui)
                .w_full()
                .min_w_0()
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .h(22.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(orchestrator_pixel_mark(ui, p.purple, a.streaming, elapsed_ms, reduced))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Orchestrator", "协调器")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, a.at).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
                );

            var prev_was_task = false;
            for pi in 0..a.parts.len {
                let is_task = match a.parts[pi] { Task _ => true, _ => false };
                let part_el = render_part(
                    s, ui, base, a.parts[pi], a.id, pi, a.streaming,
                    prev_was_task && is_task, elapsed_ms, reduced, p,
                );
                prev_was_task = is_task;
                agent_col = agent_col.child(part_el);
            }

            if a.stopped {
                agent_col = agent_col.child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui_ui::div(ui).size(7.0).flex_none().rounded(1.5).bg(p.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Stopped", "已停止")).text_size(12.0).text_color(p.muted)),
                );
            }
            agent_col
        },
    }
}

fn render_dock(s: const AgentThreadScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El, f32, bool {
    if s.decisions.len == 0 || s.loading {
        return kui_ui::div(ui), 0.0, false;
    }
    let render_expanded = match s.dock_state {
        Expanded => true,
        Minimized => false,
        Hidden => s.last_dock_expanded,
    };

    if !render_expanded {
        let count = s.decisions.len;
        let lbl: u8[>..] = if count == 1 {
            str(kui::tr(ui, "1 decision waiting", "1 项决定待确认"))
        } else {
            str(count, " ", kui::tr(ui, "decisions waiting", "项决定待确认"))
        };
        let min_pill = kui_ui::div(ui)
            .h(36.0)
            .pl(14.0)
            .pr(8.0)
            .rounded(14.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(p.amber))
            .child(kui_ui::text_el(ui, lbl).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.muted))
            .child(thread_btn(ui, key(base, "dock-show-btn"), kui::tr(ui, "Show", "展开"), kui::ProBtnStyle.Ghost, 26.0));
        return kui::pro_view_transition(ui, key(base, "dock-mode-vtx"), 1, min_pill), 44.0, true;
    }

    let idx = min(max(0, s.dock_index), s.decisions.len - 1);
    let dec = s.decisions[idx];
    let total = s.decisions.len;
    let cur_num = idx + 1;
    let custom_val = trim_ws(s.custom_answer_editor.value);

    var head_row = kui_ui::div(ui)
        .h(24.0)
        .px_pad(4.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui_ui::text_el(ui, dec.task_title).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.muted));

    if total > 1 {
        let of_txt: u8[>..] = str(cur_num, " of ", total);
        head_row = head_row.child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(thread_icon_btn(ui, key(base, "dock-prev"), kui::ProIcon.ChevronLeft, kui::tr(ui, "Previous decision", "上一项"), 22.0, false))
                .child(kui_ui::text_el(ui, of_txt).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(thread_icon_btn(ui, key(base, "dock-next"), kui::ProIcon.ChevronRight, kui::tr(ui, "Next decision", "下一项"), 22.0, false)),
        );
    }
    head_row = head_row.child(thread_btn(ui, key(base, "dock-later"), kui::tr(ui, "Later", "稍后"), kui::ProBtnStyle.Ghost, 24.0));

    var dec_body = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::text_el(ui, dec.question)
                .px_pad(4.0)
                .text_size(14.0)
                .font_medium()
                .line_height(20.0)
                .text_color(p.ink),
        );

    if dec.facts.len > 0 {
        var facts_col = kui_ui::div(ui).px_pad(4.0).flex_col().gap(2.0);
        for fi in 0..dec.facts.len {
            facts_col = facts_col.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui_ui::text_el(ui, dec.facts[fi].label).w(72.0).flex_none().text_size(13.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, dec.facts[fi].value).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink)),
            );
        }
        dec_body = dec_body.child(facts_col);
    }

    if dec.is_approval {
        dec_body = dec_body.child(
            kui_ui::div(ui)
                .px_pad(4.0)
                .pt(4.0)
                .flex_row()
                .items_center()
                .justify_end()
                .gap(6.0)
                .child(thread_btn(ui, key(base, "dock-appr-skip"), kui::tr(ui, "Skip", "跳过"), kui::ProBtnStyle.Ghost, 26.0))
                .child(thread_btn(ui, key(base, "dock-appr-edit"), kui::tr(ui, "Edit", "编辑"), kui::ProBtnStyle.Secondary, 26.0))
                .child(thread_btn_icon(ui, key(base, "dock-appr-ok"), kui::ProIcon.Check, kui::tr(ui, "Approve", "批准"), kui::ProBtnStyle.Primary, 26.0)),
        );
    } else {
        var list = kui_ui::div(ui).w_full().flex_col().gap(2.0);
        for oi in 0..dec.options.len {
            let opt = dec.options[oi];
            let focused_row = oi == s.dock_focus_row;
            let num_s: u8[>..] = str(oi + 1);
            var text_col = kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(kui_ui::text_el(ui, opt.title).text_size(13.0).font_medium().text_color(p.ink).truncate());
            if opt.summary.len > 0 {
                text_col = text_col.child(kui_ui::text_el(ui, opt.summary).text_size(12.0).text_color(p.muted).truncate());
            }
            var row = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "dock-opt"), oi))
                .role(kgpui::Role.ListBoxOption)
                .aria_label(opt.title)
                .selected(focused_row)
                .tab_index(0)
                .min_h(38.0)
                .pl(4.0)
                .pr(8.0)
                .py_pad(4.0)
                .rounded(8.0)
                .when(focused_row) { it.bg(p.hover) }
                .hover_bg(p.chip)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(10.0)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .size(22.0)
                        .flex_none()
                        .rounded(6.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::text_el(ui, num_s).text_size(12.0).font_medium().text_color(p.muted)),
                )
                .child(text_col);
            if opt.recommended {
                row = row.child(
                    kui_ui::div(ui)
                        .px_pad(6.0)
                        .h(18.0)
                        .flex_none()
                        .rounded(4.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Recommended", "推荐")).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap()),
                );
            }
            list = list.child(row);
        }

        // Custom "Something else…" row
        let next_num: u8[>..] = str(dec.options.len + 1);
        let cust_ph = kui::tr(ui, "Something else…", "输入其他回答…");
        var custom_row = kui_ui::div(ui)
            .min_h(36.0)
            .px_pad(4.0)
            .rounded(8.0)
            .hover_bg(p.hover)
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .size(22.0)
                    .flex_none()
                    .rounded(6.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::text_el(ui, next_num).text_size(12.0).font_medium().text_color(p.muted)),
            );
        if s.dock_state == DockState.Expanded {
            custom_row = custom_row.child(
                kui::input_line(ui, s.custom_answer_editor, cust_ph, 13.0, 28.0, p.ink, p.muted, p.accent_soft),
            );
        } else {
            custom_row = custom_row.child(
                kui_ui::text_el(ui, cust_ph).flex_1().min_w_0().text_size(13.0).text_color(p.muted).truncate(),
            );
        }
        if custom_val.len > 0 {
            custom_row = custom_row.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "dock-custom-send"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Send custom answer", "发送自定义回答"))
                    .tab_index(0)
                    .size(24.0)
                    .flex_none()
                    .rounded_full()
                    .bg(p.primary)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 13.0, p.on_primary)),
            );
        }
        list = list.child(custom_row);
        dec_body = dec_body.child(list);
    }

    let dec_vtx_key = (kui_ui::eid_child(kui_ui::eid_index(base, idx), dec.id) & 0x7FFFFFFF) as i64;
    let card = kui_ui::div(ui)
        .w_full()
        .p(10.0)
        .pb(8.0)
        .rounded(16.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .flex_col()
        .gap(6.0)
        .child(head_row)
        .child(kui::pro_view_transition(ui, key(base, "dock-dec-vtx"), dec_vtx_key, dec_body));

    let est_h: f32 = if dec.is_approval {
        136.0 + dec.facts.len * 20.0
    } else {
        116.0 + dec.options.len * 42.0
    };
    return kui::pro_view_transition(ui, key(base, "dock-mode-vtx"), 2, card), est_h, true;
}

fn render_popover_menu(
    s: const AgentThreadScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    pop: ComposerPopover,
    interactive: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    match pop {
        ApprovalMenu => {
            var menu = kui_ui::div(ui)
                .when(interactive) { it.id_u64(key(base, "approval-menu")) }
                .role(kgpui::Role.ListBox)
                .w(256.0)
                .p(5.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批外部操作？"))
                        .px_pad(8.0)
                        .py_pad(4.0)
                        .text_size(11.5)
                        .text_color(p.muted),
                );
            let pols: ApprovalPolicy[3] = [
                ApprovalPolicy.RequestApproval,
                ApprovalPolicy.AutoSafe,
                ApprovalPolicy.FullAutonomy,
            ];
            let titles: (const u8[:])[3] = [
                kui::tr(ui, "Request approval", "关键操作需审批"),
                kui::tr(ui, "Auto-approve reads", "只读操作自动批准"),
                kui::tr(ui, "Full autonomy", "全自动执行"),
            ];
            let descs: (const u8[:])[3] = [
                kui::tr(ui, "Ask before writes or deploys", "写入或部署前请求确认"),
                kui::tr(ui, "Run queries without pausing", "安全查询无需暂停"),
                kui::tr(ui, "Execute without prompts", "无需确认直接执行"),
            ];
            for ai in 0..3 {
                let selected = s.approval_policy == pols[ai];
                let alert = ai == 2;
                var row = kui_ui::div(ui)
                    .when(interactive) { it.id_u64(kui_ui::eid_index(key(base, "pol-opt"), ai)) }
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(titles[ai])
                    .selected(selected)
                    .tab_index(0)
                    .px_pad(8.0)
                    .py_pad(6.0)
                    .rounded(7.0)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_start()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, titles[ai])
                                    .text_size(13.0)
                                    .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                    .text_color(if alert { p.red_ink } else { p.ink }),
                            )
                            .child(kui_ui::text_el(ui, descs[ai]).text_size(12.0).text_color(p.muted)),
                    );
                if selected {
                    row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
                }
                menu = menu.child(row);
            }
            menu
        },
        ModelMenu => {
            var menu = kui_ui::div(ui)
                .when(interactive) { it.id_u64(key(base, "model-menu")) }
                .role(kgpui::Role.ListBox)
                .w(220.0)
                .p(5.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(2.0);
            for mi in 0..s.models.len {
                let mdl = s.models[mi];
                let chosen = mi == s.selected_model;
                var row = kui_ui::div(ui)
                    .when(interactive) { it.id_u64(kui_ui::eid_index(key(base, "mdl-opt"), mi)) }
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(mdl.name)
                    .selected(chosen)
                    .tab_index(0)
                    .h(32.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(kui::pro_app_tile(ui, mdl.provider, 18.0))
                    .child(kui_ui::text_el(ui, mdl.name).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink));
                if chosen {
                    row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
                }
                menu = menu.child(row);
            }
            menu
        },
        _ => {
            var menu = kui_ui::div(ui)
                .when(interactive) { it.id_u64(key(base, "add-menu")) }
                .role(kgpui::Role.Menu)
                .w(236.0)
                .p(5.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话"))
                        .px_pad(8.0)
                        .py_pad(4.0)
                        .text_size(11.5)
                        .text_color(p.muted),
                )
                .child(
                    kui_ui::div(ui)
                        .when(interactive) { it.id_u64(key(base, "add-file-item")) }
                        .role(kgpui::Role.MenuItem)
                        .aria_label(kui::tr(ui, "Attach file", "上传文件"))
                        .tab_index(0)
                        .h(32.0)
                        .px_pad(8.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .gap(9.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Paperclip, 15.0, p.muted))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Attach file", "上传文件")).text_size(13.0).text_color(p.ink)),
                )
                .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line));

            let apps: (const u8[:])[4] = ["Gmail", "Google Drive", "Slack", "Linear"];
            for pi in 0..4 {
                menu = menu.child(
                    kui_ui::div(ui)
                        .when(interactive) { it.id_u64(kui_ui::eid_index(key(base, "add-app"), pi)) }
                        .role(kgpui::Role.MenuItem)
                        .aria_label(apps[pi])
                        .tab_index(0)
                        .h(32.0)
                        .px_pad(8.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .gap(9.0)
                        .cursor_pointer()
                        .child(kui::pro_app_tile(ui, apps[pi], 18.0))
                        .child(kui_ui::text_el(ui, apps[pi]).text_size(13.0).text_color(p.ink)),
                );
            }
            menu
        },
    }
}

fn render_footer(
    s: const AgentThreadScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    side_pad: f32,
    elapsed_ms: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let streaming = s.is_streaming();
    let draft = trim_ws(s.composer_editor.value);
    let can_send = !s.loading && (draft.len > 0 || s.attachments.len > 0);

    var foot_col = kui_ui::div(ui)
        .w_full()
        .max_w(680.0)
        .relative()
        .flex_col();

    // 1. Decision dock (pro_fold)
    let dock_visible = s.decisions.len > 0 && !s.loading && s.dock_state != DockState.Hidden;
    let dock_amt = kui::pro_phase(ui, key(base, "dock-fold"), dock_visible, 0.24, 0.20);
    if dock_visible || dock_amt > 0.001 {
        let dock_el, dock_est, has_dock = render_dock(s, ui, base, p);
        if has_dock {
            let wrap = kui_ui::div(ui).w_full().pb(8.0).child(dock_el);
            foot_col = foot_col.child(kui::pro_fold(ui, key(base, "dock-fold-body"), dock_amt, dock_est + 8.0, wrap));
        }
    }

    // 2. Staged attachments strip
    if s.attachments.len > 0 {
        var att_bar = kui_ui::div(ui).pb(8.0).flex_row().flex_wrap().gap(6.0);
        for ai in 0..s.attachments.len {
            let att = s.attachments[ai];
            att_bar = att_bar.child(
                kui_ui::div(ui)
                    .h(36.0)
                    .pl(8.0)
                    .pr(6.0)
                    .rounded(10.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .size(24.0)
                            .flex_none()
                            .rounded(6.0)
                            .bg(p.chip)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.muted)),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .child(kui_ui::text_el(ui, att.name).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, att.size_label).text_size(11.0).text_color(p.muted).whitespace_nowrap()),
                    )
                    .child(thread_icon_btn(
                        ui,
                        kui_ui::eid_index(key(base, "rm-att"), ai),
                        kui::ProIcon.Close,
                        kui::tr(ui, "Remove attachment", "移除附件"),
                        22.0,
                        false,
                    )),
            );
        }
        foot_col = foot_col.child(att_bar);
    }

    // 3. Floating composer popovers (NEVER push layout flow: h(0) anchor + absolute().overlay().bottom(8))
    let pop = if s.active_popover != ComposerPopover.None { s.active_popover } else { s.last_popover };
    let pop_open = s.active_popover != ComposerPopover.None;
    let pop_right = pop == ComposerPopover.ModelMenu;
    let pop_amt = kui::pro_phase(ui, key(base, "composer-pop-pres"), pop_open, 0.16, 0.12);
    if pop_open || pop_amt > 0.001 {
        let pop_key: i64 = match pop { AddMenu => 1, ApprovalMenu => 2, ModelMenu => 3, None => 0 };
        let menu_el = render_popover_menu(s, ui, base, pop, pop_open, p);
        let animated_pop = kui_ui::div(ui)
            .mb(-6.0 * (1.0 - pop_amt))
            .opacity(pop_amt)
            .child(kui::pro_view_transition(ui, key(base, "composer-pop-vtx"), pop_key, menu_el));
        var anchored = kui_ui::div(ui)
            .absolute()
            .overlay()
            .z_index(20)
            .bottom(8.0)
            .child(animated_pop);
        if pop_right { anchored = anchored.right(0.0); } else { anchored = anchored.left(0.0); }
        foot_col = foot_col.child(kui_ui::div(ui).relative().w_full().h(0.0).child(anchored));
    }

    // 4. Composer right controls (Voice recording vs Model + Mic + Stop/Send)
    var right_controls = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    if s.recording {
        let rec_s: i64 = if s.recording_started >= 0.0 {
            max(0, (kui_ui::now_secs() - s.recording_started) as i64)
        } else {
            0
        };
        let timer_txt: u8[>..] = if rec_s < 10 {
            str("0:0", rec_s)
        } else {
            str("0:", rec_s)
        };
        var bars = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(2.0);
        for bi in 0..12 {
            let bh: f32 = if reduced {
                8.0
            } else {
                4.0 + 12.0 * abs(sin(elapsed_ms / 180.0 + bi * 0.7))
            };
            bars = bars.child(kui_ui::div(ui).w(2.0).h(bh).rounded(1.0).bg(p.blue));
        }
        right_controls = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(p.red))
            .child(bars)
            .child(kui_ui::text_el(ui, timer_txt).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(thread_icon_btn(ui, key(base, "voice-cancel"), kui::ProIcon.Close, kui::tr(ui, "Discard recording", "放弃录音"), 28.0, false))
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "voice-commit"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Use transcript", "使用语音转写"))
                    .tab_index(0)
                    .size(28.0)
                    .flex_none()
                    .rounded(8.0)
                    .bg(p.primary)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.on_primary)),
            );
    } else {
        if s.models.len > 0 {
            let midx = min(max(0, s.selected_model), s.models.len - 1);
            let cur_mdl = s.models[midx];
            right_controls = right_controls.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "composer-model-btn"))
                    .role(kgpui::Role.Button)
                    .aria_label(cur_mdl.name)
                    .tab_index(0)
                    .h(28.0)
                    .px_pad(8.0)
                    .rounded(8.0)
                    .when(s.active_popover == ComposerPopover.ModelMenu) { it.bg(p.hover) }
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(kui::pro_app_tile(ui, cur_mdl.provider, 16.0))
                    .child(kui_ui::text_el(ui, cur_mdl.name).text_size(12.5).text_color(p.ink).whitespace_nowrap())
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.muted)),
            );
        }
        right_controls = right_controls.child(thread_icon_btn(
            ui,
            key(base, "composer-mic"),
            kui::ProIcon.Mic,
            kui::tr(ui, "Dictate voice note", "语音输入"),
            28.0,
            false,
        ));
        if streaming {
            right_controls = right_controls.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "composer-stop"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Stop answer", "停止生成"))
                    .tab_index(0)
                    .size(28.0)
                    .flex_none()
                    .rounded(8.0)
                    .bg(p.chip_hover)
                    .hover_bg(p.line_strong)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui_ui::div(ui).size(9.0).rounded(2.0).bg(p.ink)),
            );
        } else {
            right_controls = right_controls.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "composer-send"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Send message", "发送消息"))
                    .tab_index(0)
                    .size(28.0)
                    .ml(2.0)
                    .flex_none()
                    .rounded(8.0)
                    .bg(if can_send { p.primary } else { p.chip })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .when(can_send) { it.cursor_pointer() }
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, if can_send { p.on_primary } else { p.faint })),
            );
        }
    }

    // 5. Composer box
    let is_alert_pol = s.approval_policy == ApprovalPolicy.FullAutonomy;
    let pol_fg = if is_alert_pol { p.red_ink } else { p.muted };
    let comp_ph = kui::tr(ui, "Ask for anything…", "输入任何指令或问题…");

    let composer_box = kui_ui::div(ui)
        .w_full()
        .pt(12.0)
        .pb(10.0)
        .px_pad(10.0)
        .rounded(16.0)
        .bg(p.card)
        .border_1()
        .border_color(if s.editor_focused { p.line_strong } else { p.line })
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(4.0)
                .h(40.0)
                .child(render_inline_multi_editor(ui, s.composer_editor, comp_ph, p)),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(28.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(thread_icon_btn(
                            ui,
                            key(base, "composer-plus"),
                            kui::ProIcon.Plus,
                            kui::tr(ui, "Add attachment or app", "添加附件或连接应用"),
                            28.0,
                            s.active_popover == ComposerPopover.AddMenu,
                        ))
                        .child(
                            kui_ui::div(ui)
                                .id_u64(key(base, "composer-approval"))
                                .role(kgpui::Role.Button)
                                .aria_label(policy_label(ui, s.approval_policy))
                                .tab_index(0)
                                .h(28.0)
                                .pl(8.0)
                                .pr(10.0)
                                .rounded(8.0)
                                .when(s.active_popover == ComposerPopover.ApprovalMenu) { it.bg(p.hover) }
                                .hover_bg(p.hover)
                                .focus_ring(p.focus)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .cursor_pointer()
                                .child(kui::pro_svg(ui, HAND_APPROVAL_SVG, 15.0, 68.155, pol_fg))
                                .child(kui_ui::text_el(ui, policy_label(ui, s.approval_policy)).text_size(13.0).text_color(pol_fg).whitespace_nowrap()),
                        ),
                )
                .child(right_controls),
        );

    foot_col = foot_col.child(composer_box);

    kui_ui::div(ui)
        .w_full()
        .flex_none()
        .px_pad(side_pad)
        .pt(4.0)
        .pb(if side_pad < 16.0 { 10.0 } else { 20.0 })
        .flex_row()
        .justify_center()
        .child(foot_col)
}

fn render_loading_stream(ui: kui_ui::Ui&, side_pad: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .max_w(680.0 + side_pad * 2.0)
        .px_pad(side_pad)
        .pt(36.0)
        .pb(28.0)
        .flex_col()
        .gap(24.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_end()
                .child(skel_bar(ui, 290.0, 42.0, 16.0, phase, p)),
        )
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(skel_bar(ui, 16.0, 16.0, 4.0, phase, p))
                        .child(skel_bar(ui, 86.0, 12.0, 4.0, phase + 0.05, p)),
                )
                .child(skel_bar(ui, 124.0, 14.0, 6.0, phase + 0.1, p))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(skel_bar(ui, 420.0, 13.0, 4.0, phase + 0.15, p))
                        .child(skel_bar(ui, 260.0, 13.0, 4.0, phase + 0.2, p)),
                )
                .child(skel_bar(ui, 420.0, 52.0, 10.0, phase + 0.25, p))
                .child(skel_bar(ui, 420.0, 52.0, 10.0, phase + 0.3, p)),
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .justify_end()
                .child(skel_bar(ui, 196.0, 34.0, 16.0, phase + 0.35, p)),
        )
}

// --- Work Panel Renderers (Task Detail & Artifact Preview) ---

fn render_task_work_pane(ui: kui_ui::Ui&, base: u64, rec: TaskDetailRecord, p: kui::ProPalette) -> kui_ui::El {
    var done_n: i64 = 0;
    for si in 0..rec.step_count {
        if rec.steps[si].done { done_n += 1; }
    }
    let total_n = rec.step_count;
    let pct: f32 = if total_n <= 0 { 0.0 } else { (done_n as f32) / total_n };
    let ring_c = ring_tone_color(rec.ring_tone, p);

    var col = kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .flex_col()
        .gap(18.0)
        .child(kui_ui::text_el(ui, rec.goal).text_size(13.0).line_height(20.0).text_color(p.text));

    if rec.has_ask && rec.ask_question.len > 0 {
        let wait_bg = if p.dark {
            kgpui::hsla(25.0 / 360.0, 1.0, 0.49, 0.145)
        } else {
            kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.16)
        };
        col = col.child(
            kui_ui::div(ui)
                .p(10.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(3.0)
                        .child(
                            kui_ui::div(ui)
                                .px_pad(6.0)
                                .h(18.0)
                                .w(68.0)
                                .rounded(4.0)
                                .bg(wait_bg)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待确认")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap()),
                        )
                        .child(kui_ui::text_el(ui, rec.ask_question).text_size(13.0).line_height(19.0).text_color(p.ink)),
                )
                .child(thread_btn(ui, key(base, "tp-decide-btn"), kui::tr(ui, "Decide", "去决定"), kui::ProBtnStyle.Primary, 26.0)),
        );
    }

    let ratio_sp: u8[>..] = str(done_n, " / ", total_n);
    col = col.child(
        kui_ui::div(ui)
            .flex_col()
            .gap(2.0)
            .child(
                kui_ui::div(ui)
                    .min_h(28.0)
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Status", "状态")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(thread_pie_ring(ui, pct, 14.0, ring_c, false))
                            .child(kui_ui::text_el(ui, rec.status_text).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
                            .child(kui_ui::text_el(ui, ratio_sp).flex_none().text_size(12.5).text_color(p.faint).whitespace_nowrap()),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .min_h(28.0)
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Project", "项目")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, rec.project).text_size(13.0).text_color(p.ink)),
            )
            .child(
                kui_ui::div(ui)
                    .min_h(28.0)
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Started", "开始于")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, rec.started).text_size(13.0).text_color(p.ink)),
            )
            .child(
                kui_ui::div(ui)
                    .min_h(28.0)
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Worker", "执行代理")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::agent_avatar(ui, "Orchestrator", 18.0, p.purple, true))
                            .child(kui_ui::text_el(ui, "Orchestrator").text_size(13.0).text_color(p.ink)),
                    ),
            ),
    );

    var first_undone: i64 = -1;
    for si in 0..rec.step_count {
        if !rec.steps[si].done { first_undone = si; break; }
    }
    let tray_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.022) };
    let ratio_compact: u8[>..] = str(done_n, "/", total_n);

    var steps_box = kui_ui::div(ui)
        .px_pad(10.0)
        .py_pad(6.0)
        .rounded(10.0)
        .bg(tray_bg)
        .flex_col();
    for si in 0..rec.step_count {
        let st = rec.steps[si];
        let active = si == first_undone;
        let dot_el = if st.done {
            kui_ui::div(ui)
                .size(15.0)
                .flex_none()
                .rounded_full()
                .bg(p.blue)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, kgpui::white()))
        } else if active {
            kui_ui::div(ui)
                .size(15.0)
                .flex_none()
                .rounded_full()
                .bg(p.blue.opacity(0.18))
                .border_1()
                .border_color(p.blue)
        } else {
            kui_ui::div(ui)
                .size(15.0)
                .flex_none()
                .rounded_full()
                .border_1()
                .border_color(p.line_strong)
        };
        steps_box = steps_box.child(
            kui_ui::div(ui)
                .min_h(28.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(dot_el)
                .child(kui_ui::text_el(ui, st.label).flex_1().min_w_0().truncate().text_size(13.0).text_color(if active { p.ink } else { p.muted })),
        );
    }

    col = col.child(
        kui_ui::div(ui)
            .flex_col()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Steps", "步骤")).text_size(12.0).font_medium().text_color(p.muted))
                    .child(kui_ui::text_el(ui, ratio_compact).text_size(11.5).text_color(p.faint)),
            )
            .child(kui::pro_spring_bar_keyed(ui, key(base, "tp-steps-prog"), pct, ring_c, p.line_soft, 5.0, 2.5))
            .child(steps_box),
    );

    if rec.hist_count > 0 {
        var hist = kui_ui::div(ui)
            .flex_col()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "What happened so far", "进展记录")).text_size(12.0).font_medium().text_color(p.muted));
        for hi in 0..rec.hist_count {
            hist = hist.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_start()
                    .gap(8.0)
                    .child(kui_ui::div(ui).mt(8.0).ml(4.0).size(4.0).flex_none().rounded_full().bg(p.faint))
                    .child(kui_ui::text_el(ui, rec.history[hi]).flex_1().min_w_0().text_size(13.0).line_height(19.0).text_color(if hi == 0 { p.ink } else { p.text })),
            );
        }
        col = col.child(hist);
    }

    if rec.art_count > 0 {
        var arts_row = kui_ui::div(ui).flex_row().flex_wrap().gap(6.0);
        for ai in 0..rec.art_count {
            let aname = rec.artifacts[ai];
            arts_row = arts_row.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "tp-art"), ai))
                    .role(kgpui::Role.Button)
                    .aria_label(aname)
                    .tab_index(0)
                    .h(26.0)
                    .pl(7.0)
                    .pr(9.0)
                    .rounded(6.0)
                    .bg(p.chip)
                    .hover_bg(p.chip_hover)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(kui::pro_svg(ui, thread_file_svg(aname), 12.0, 12.0, thread_file_tint(aname, p)))
                    .child(kui_ui::text_el(ui, aname).text_size(12.0).text_color(p.ink).whitespace_nowrap()),
            );
        }
        col = col.child(
            kui_ui::div(ui)
                .flex_col()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Artifacts", "产物")).text_size(12.0).font_medium().text_color(p.muted))
                .child(arts_row),
        );
    }

    col = col.child(
        kui_ui::div(ui)
            .flex_row()
            .justify_end()
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "tp-show-in-tasks"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Show in Tasks", "在任务列表中查看"))
                    .tab_index(0)
                    .h(28.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .hover_bg(p.chip)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Show in Tasks", "在任务列表中查看")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.faint)),
            ),
    );
    col
}

fn render_artifact_work_pane(ui: kui_ui::Ui&, name: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let is_csv = ends_with_ci(trim_ws(name), ".csv");
    var pane = kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .size(28.0)
                        .flex_none()
                        .rounded(7.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_svg(ui, thread_file_svg(name), 14.0, 12.0, thread_file_tint(name, p))),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(kui_ui::text_el(ui, name).text_size(13.0).font_medium().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, "Updated at 8:01 AM · Northwind").text_size(12.0).text_color(p.muted)),
                ),
        );

    if is_csv {
        let r0: (const u8[:])[4] = ["Rate / min", "p50", "p95", "Errors"];
        let r1: (const u8[:])[4] = ["10,000", "18 ms", "42 ms", "0.00%"];
        let r2: (const u8[:])[4] = ["20,000", "31 ms", "84 ms", "0.02%"];
        let r3: (const u8[:])[4] = ["30,000", "64 ms", "178 ms", "0.19%"];
        let r4: (const u8[:])[4] = ["40,000", "112 ms", "340 ms", "1.14%"];
        var tbl = kui_ui::div(ui)
            .w_full()
            .rounded(8.0)
            .border_1()
            .border_color(p.line)
            .overflow_hidden()
            .flex_col();
        for ri in 0..5 {
            var row = kui_ui::div(ui).w_full().h(28.0).px_pad(8.0).flex_row().items_center();
            if ri == 0 { row = row.bg(p.chip); } else { row = row.border_t_1().border_color(p.line_soft); }
            for ci in 0..4 {
                let cell = if ri == 0 { r0[ci] } else if ri == 1 { r1[ci] } else if ri == 2 { r2[ci] } else if ri == 3 { r3[ci] } else { r4[ci] };
                var tc = kui_ui::text_el(ui, cell)
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .text_size(12.0)
                    .text_color(if ri == 0 { p.muted } else if ci == 0 { p.ink } else { p.text });
                if ri == 0 { tc = tc.font_medium(); }
                row = row.child(tc);
            }
            tbl = tbl.child(row);
        }
        pane = pane.child(tbl);
    } else {
        pane = pane
            .child(kui_ui::text_el(ui, "Northwind Ingest — Design & Replay Plan").text_size(15.0).font_medium().text_color(p.ink))
            .child(
                kui_ui::text_el(
                    ui,
                    "Order webhook receivers validate signatures at the edge and append versioned JSON envelopes into a 24-hour replay buffer. At 20,000 events/min, p95 stays at 84 ms with 0.02% transient retries.",
                )
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.text),
            );
    }
    pane
}

fn render_work_panel_body(
    s: const AgentThreadScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El, u8[..48], kui::ProIcon {
    if s.loading {
        let skel = kui_ui::div(ui)
            .w_full()
            .p(14.0)
            .flex_col()
            .gap(14.0)
            .child(skel_bar(ui, 210.0, 13.0, 4.0, skel_phase, p))
            .child(skel_bar(ui, 165.0, 13.0, 4.0, skel_phase + 0.1, p))
            .child(skel_bar(ui, 260.0, 96.0, 10.0, skel_phase + 0.2, p));
        return skel, buf48(kui::tr(ui, "Artifacts", "工作产物")), kui::ProIcon.PageDoc;
    }

    let cur_idx = if s.work_tabs.len > 0 { min(max(0, s.active_work_tab), s.work_tabs.len - 1) } else { 0 };
    let cur_tab: WorkPaneTab = if s.work_tabs.len > 0 {
        s.work_tabs[cur_idx]
    } else {
        WorkPaneTab.Artifact { name: buf48("load-test-results.csv") }
    };

    var full = kui_ui::div(ui).w_full().flex_col();

    if s.work_tabs.len > 1 {
        let strip_id = key(base, "wtab-strip");
        let sel_id = kui_ui::eid_index(key(base, "wtab-wrap"), cur_idx);
        var strip = kui_ui::div(ui)
            .id_u64(strip_id)
            .relative()
            .px_pad(12.0)
            .py_pad(6.0)
            .border_b_1()
            .border_color(p.line_soft)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(4.0)
            .child(kui::pro_pill_indicator(ui, strip_id, sel_id, 6.0, p.chip, kgpui::transparent_black(), false));

        for ti in 0..s.work_tabs.len {
            let is_cur = ti == cur_idx;
            var lbl: u8[..48] = [];
            var ic = kui::ProIcon.PageDoc;
            match s.work_tabs[ti] {
                Task t => {
                    set48(lbl, task_detail_by_id(t.id).title);
                    ic = kui::ProIcon.Tasks;
                },
                Artifact a => {
                    lbl = a.name;
                    ic = kui::ProIcon.PageDoc;
                },
            }
            strip = strip.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "wtab-wrap"), ti))
                    .relative()
                    .h(26.0)
                    .pl(7.0)
                    .pr(4.0)
                    .rounded(6.0)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(key(base, "wtab"), ti))
                            .role(kgpui::Role.Tab)
                            .aria_label(lbl)
                            .selected(is_cur)
                            .tab_index(0)
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, ic, 12.0, p.muted))
                            .child(
                                kui_ui::text_el(ui, lbl)
                                    .max_w(110.0)
                                    .truncate()
                                    .text_size(12.0)
                                    .font_weight(if is_cur { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                                    .text_color(if is_cur { p.ink } else { p.muted })
                                    .whitespace_nowrap(),
                            ),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(key(base, "wtab-close"), ti))
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Close tab", "关闭标签页"))
                            .tab_index(0)
                            .size(16.0)
                            .flex_none()
                            .rounded(4.0)
                            .hover_bg(p.hover)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.faint)),
                    ),
            );
        }
        full = full.child(strip);
    }

    match cur_tab {
        Task t => {
            let rec = task_detail_by_id(t.id);
            let pane_key = (kui_ui::eid_child(key(base, "vtx-task"), t.id) & 0x7FFFFFFF) as i64;
            let pane = render_task_work_pane(ui, base, rec, p);
            full = full.child(kui::pro_view_transition(ui, key(base, "work-pane-vtx"), pane_key, pane));
            return full, buf48(rec.title), kui::ProIcon.Tasks;
        },
        Artifact a => {
            let pane_key = (kui_ui::eid_child(key(base, "vtx-art"), a.name) & 0x7FFFFFFF) as i64;
            let pane = render_artifact_work_pane(ui, a.name, p);
            full = full.child(kui::pro_view_transition(ui, key(base, "work-pane-vtx"), pane_key, pane));
            return full, a.name, kui::ProIcon.PageDoc;
        },
    }
}

// --- Inner Thread Page Renderer ---

fn render_page(s: AgentThreadScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32, p: kui::ProPalette) -> kui_ui::El {
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    s.advance_stream(ui, reduced);

    let elapsed_s: f32 = max(0.0, (kui_ui::now_secs() - s.boot_at) as f32);
    let elapsed_ms: f32 = elapsed_s * 1000.0;
    let skel_phase: f32 = if reduced { 0.0 } else { elapsed_s * 0.75 };
    if (s.loading || s.recording || s.is_streaming()) && !reduced {
        ui.request_animation_frame();
    }

    s.measured_width = page_w;
    let narrow = page_w < 560.0;
    let side_pad: f32 = if narrow { 12.0 } else { 24.0 };
    let col_w = max(200.0, min(680.0, page_w - side_pad * 2.0));
    let panel_open = !s.standalone && s.shell.panel_open && ui.viewport_w >= 860.0;

    // Remember last active states for smooth exit transitions
    if s.connection != ThreadConnection.Online {
        s.last_connection = s.connection;
    }
    if s.active_popover != ComposerPopover.None {
        s.last_popover = s.active_popover;
    }
    if s.dock_state != DockState.Hidden {
        s.last_dock_expanded = s.dock_state == DockState.Expanded;
    }

    // Handle pending scroll-to-bottom on thread-scroll container
    let scroll_eid = key(base, "thread-scroll");
    if s.scroll_to_bottom_pending {
        s.scroll_to_bottom_pending = false;
        s.scroll_clamp_pending = true;
        ui.state_of(scroll_eid).scroll_y = 100000.0;
    } else if s.scroll_clamp_pending {
        s.scroll_clamp_pending = false;
        let col_h = ui.bounds_of(key(base, "thread-col")).size.height;
        let view_h = ui.bounds_of(scroll_eid).size.height;
        if col_h > 0.0 && view_h > 0.0 {
            let max_s = max(0.0, col_h - view_h);
            let rst .= ui.state_of(scroll_eid);
            if rst.scroll_y > max_s { rst.scroll_y = max_s; }
        }
    }

    // 1. Top floating summary header ("9 running · 5 need you")
    let show_head = !panel_open && !s.loading;
    var head_el = kui_ui::div(ui);
    if show_head {
        let run_s: u8[>..] = str(s.running_count);
        let needs_s: u8[>..] = str(s.needs_count);
        let run_aria: u8[>..] = str(s.running_count, " tasks running");
        let needs_aria: u8[>..] = str(s.needs_count, " questions waiting");
        head_el = kui_ui::div(ui)
            .w_full()
            .h(48.0)
            .pl(if !s.standalone && ui.viewport_w < 680.0 { 44.0 } else { 20.0 })
            .pr(if s.standalone { 14.0 } else { 48.0 })
            .flex_none()
            .flex_row()
            .items_center()
            .justify_end()
            .gap(2.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "head-running"))
                    .role(kgpui::Role.Button)
                    .aria_label(run_aria)
                    .tab_index(0)
                    .h(28.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .hover_bg(p.chip)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(kui_ui::div(ui).size(8.0).flex_none().rounded_full().border_1().border_color(p.teal))
                    .child(kui_ui::text_el(ui, run_s).text_size(12.0).text_color(p.text).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, kui::tr(ui, "running", "运行中")).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
            )
            .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "head-needs"))
                    .role(kgpui::Role.Button)
                    .aria_label(needs_aria)
                    .tab_index(0)
                    .h(28.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .hover_bg(p.chip)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(p.amber))
                    .child(kui_ui::text_el(ui, needs_s).text_size(12.0).text_color(p.text).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, kui::tr(ui, "need you", "待你确认")).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
            );
    }

    // 2. Connection status banner (pro_fold)
    let conn_open = s.connection != ThreadConnection.Online;
    let conn_amt = kui::pro_phase(ui, key(base, "conn-banner-fold"), conn_open, 0.22, 0.18);
    var has_banner = false;
    var conn_banner = kui_ui::div(ui);
    if conn_open || conn_amt > 0.001 {
        has_banner = true;
        let banner_conn = if conn_open { s.connection } else { s.last_connection };
        let banner_txt = match banner_conn {
            Offline => kui::tr(ui, "Offline – messages wait to send", "离线中——消息将在恢复连接后发送"),
            Reconnecting => kui::tr(ui, "Reconnecting… 5s", "正在重连… 5s"),
            Online => "",
        };
        let banner_inner = kui_ui::div(ui)
            .w_full()
            .pt(6.0)
            .flex_row()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .h(32.0)
                    .pl(12.0)
                    .pr(5.0)
                    .rounded_full()
                    .bg(p.chip)
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 13.0, p.muted))
                    .child(kui_ui::text_el(ui, banner_txt).text_size(12.5).text_color(p.text).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .when(conn_open) { it.id_u64(key(base, "banner-retry")) }
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Retry now", "立即重试"))
                            .tab_index(0)
                            .h(24.0)
                            .px_pad(9.0)
                            .rounded_full()
                            .bg(p.card)
                            .border_1()
                            .border_color(p.line)
                            .hover_bg(p.hover)
                            .flex_row()
                            .items_center()
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Retry now", "立即重试")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap()),
                    ),
            );
        conn_banner = kui::pro_fold(ui, key(base, "conn-banner-fold-body"), conn_amt, 38.0, banner_inner);
    }

    // 3. Scrollable conversation stream (Loading -> Empty -> Live Messages)
    var scroll_area = kui_ui::div(ui);
    if s.loading {
        scroll_area = kui_ui::div(ui)
            .id_u64(scroll_eid)
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .items_center()
            .child(render_loading_stream(ui, side_pad, skel_phase, p));
    } else if s.empty {
        let empty_box = kui_ui::div(ui)
            .w_full()
            .max_w(420.0)
            .p(28.0)
            .flex_col()
            .items_center()
            .justify_center()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .size(40.0)
                    .rounded(10.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Thread, 18.0, p.muted)),
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, "No chats yet", "暂无对话")).text_size(14.0).font_medium().text_color(p.ink))
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Ask the orchestrator to kick off tasks, check staging metrics, or summarize progress.",
                        "向协调器布置任务、查询预发指标或汇总近期进展。",
                    ),
                )
                .max_w(320.0)
                .text_size(12.5)
                .line_height(18.0)
                .text_color(p.muted)
                .text_center(),
            )
            .child(
                kui_ui::div(ui)
                    .mt(4.0)
                    .child(thread_btn(ui, key(base, "empty-start-chat"), kui::tr(ui, "Start a chat", "开始对话"), kui::ProBtnStyle.Primary, 32.0)),
            );
        scroll_area = kui_ui::div(ui)
            .id_u64(scroll_eid)
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .flex_col()
            .items_center()
            .justify_center()
            .child(empty_box);
    } else {
        var col = kui_ui::div(ui)
            .id_u64(key(base, "thread-col"))
            .w_full()
            .max_w(680.0 + side_pad * 2.0)
            .px_pad(side_pad)
            .pt(if show_head { 10.0 } else { 24.0 })
            .pb(28.0)
            .flex_none()
            .flex_col();

        let away_amt = kui::pro_phase(ui, key(base, "away-card-fold"), s.show_away_card, 0.24, 0.20);
        if s.show_away_card || away_amt > 0.001 {
            let away_wrap = kui_ui::div(ui)
                .w_full()
                .pb(24.0)
                .flex_col()
                .gap(20.0)
                .child(render_away_card(s, ui, base, p))
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(kui_ui::div(ui).flex_1().h(1.0).bg(p.line))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "While away", "离开期间更新")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::div(ui).flex_1().h(1.0).bg(p.line)),
                );
            col = col.child(kui::pro_fold(ui, key(base, "away-card-fold-body"), away_amt, 172.0, away_wrap));
        }

        var msgs_col = kui_ui::div(ui).w_full().flex_col().gap(24.0);
        for mi in 0..s.messages.len {
            msgs_col = msgs_col.child(render_message(s, ui, base, s.messages[mi], col_w, narrow, elapsed_ms, reduced, p));
        }
        col = col.child(msgs_col);

        var scroll_wrap = kui_ui::div(ui)
            .relative()
            .flex_1()
            .min_h_0()
            .w_full()
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .id_u64(scroll_eid)
                    .flex_1()
                    .min_h_0()
                    .w_full()
                    .overflow_y_scroll()
                    .flex_col()
                    .items_center()
                    .child(col),
            );

        // Floating "Jump to latest" pill (pro_phase)
        let jump_amt = kui::pro_phase(ui, key(base, "jump-pill-pres"), s.show_jump_pill, 0.18, 0.14);
        if s.show_jump_pill || jump_amt > 0.001 {
            let jump_btn = kui_ui::div(ui)
                .when(s.show_jump_pill) { it.id_u64(key(base, "jump-latest")) }
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Jump to latest", "跳至最新"))
                .tab_index(0)
                .h(32.0)
                .pl(12.0)
                .pr(10.0)
                .rounded_full()
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_sm()
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(p.blue))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Jump to latest", "跳至最新")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 13.0, p.muted));
            scroll_wrap = scroll_wrap.child(
                kui_ui::div(ui)
                    .absolute()
                    .bottom(12.0)
                    .left(0.0)
                    .right(0.0)
                    .flex_row()
                    .justify_center()
                    .child(kui_ui::div(ui).mb(-6.0 * (1.0 - jump_amt)).opacity(jump_amt).child(jump_btn)),
            );
        }
        scroll_area = scroll_wrap;
    }

    let footer = render_footer(s, ui, base, side_pad, elapsed_ms, reduced, p);

    var page = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden();

    if show_head { page = page.child(head_el); }
    if has_banner { page = page.child(conn_banner); }
    page = page.child(scroll_area).child(footer);

    // 4. Mobile / standalone slide-over work sheet (scrim strictly non-interactive while closing!)
    if s.standalone || ui.viewport_w < 860.0 || narrow {
        let sheet_open = s.mobile_panel_open && (s.loading || s.work_tabs.len > 0);
        let sheet_amt = kui::pro_phase(ui, key(base, "mobile-work-pres"), sheet_open, 0.22, 0.16);
        if sheet_open || sheet_amt > 0.001 {
            let panel_body, panel_title, panel_icon = render_work_panel_body(s, ui, base, skel_phase, p);
            let base_alpha: f32 = if p.dark { 0.50 } else { 0.22 };
            let close_btn = thread_icon_btn(
                ui,
                key(base, "close-mobile-work"),
                kui::ProIcon.Close,
                kui::tr(ui, "Close panel", "关闭面板"),
                28.0,
                false,
            );
            let sheet_card = kui_ui::div(ui)
                .when(sheet_open) { it.id_u64(key(base, "mobile-work-card")) }
                .mr(-28.0 * (1.0 - sheet_amt))
                .opacity(sheet_amt)
                .w(min(340.0, max(200.0, page_w * 0.92)))
                .h_full()
                .bg(p.panel)
                .border_l_1()
                .border_color(p.line_strong)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(44.0)
                        .px_pad(12.0)
                        .border_b_1()
                        .border_color(p.line)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .h(28.0)
                                .px_pad(8.0)
                                .rounded(7.0)
                                .bg(p.chip)
                                .min_w_0()
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(kui::pro_icon(ui, panel_icon, 13.0, p.muted))
                                .child(kui_ui::text_el(ui, panel_title).text_size(12.5).font_medium().text_color(p.ink).truncate()),
                        )
                        .child(close_btn),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "mobile-work-scroll"))
                        .flex_1()
                        .min_h_0()
                        .w_full()
                        .overflow_y_scroll()
                        .child(panel_body),
                );
            var scrim_el = kui_ui::div(ui)
                .absolute()
                .overlay()
                .z_index(25)
                .inset_0()
                .bg(kgpui::hsla(0.0, 0.0, 0.0, base_alpha * sheet_amt))
                .flex_row()
                .justify_end()
                .child(sheet_card);
            if sheet_open {
                scrim_el = scrim_el.id_u64(key(base, "mobile-work-scrim"));
            }
            page = page.child(scrim_el);
        }
    }

    page
}

// --- Top-Level Screen Render (AppShell + Inspector Panel) ---

fn render(s: AgentThreadScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w, p);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.has_work_area = true;
    let was_open = s.shell.panel_open;

    // On mobile (< 860), clicking AppShell's reopen-panel button opens the slide-over sheet
    if ui.viewport_w < 860.0 && ui.was_clicked(key(shell_base, "reopen-panel")) {
        if s.work_tabs.len == 0 {
            s.work_tabs.push(WorkPaneTab.Artifact { name: buf48("load-test-results.csv") });
            s.active_work_tab = 0;
        }
        s.mobile_panel_open = true;
    }

    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if was_open && !s.shell.panel_open {
        s.mobile_panel_open = false;
    }
    if !was_open && s.shell.panel_open && s.work_tabs.len == 0 {
        s.work_tabs.push(WorkPaneTab.Artifact { name: buf48("load-test-results.csv") });
        s.active_work_tab = 0;
    }
    if was_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    let inset: f32 = if side_w == 0.0 { 18.0 } else if s.shell.panel_open && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let page_w = max(1.0, ui.viewport_w - side_w - insp_w - inset);
    let page = s.render_page(ui, base, page_w, p);

    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let skel_phase: f32 = if reduced { 0.0 } else { max(0.0, (kui_ui::now_secs() - s.boot_at) as f32) * 0.75 };

    var panel = kui_ui::div(ui);
    if insp_w > 1.0 && ui.viewport_w >= 860.0 {
        let panel_body, panel_title, panel_icon = render_work_panel_body(s, ui, base, skel_phase, p);
        panel = s.shell.inspector_panel(ui, shell_base, panel_title, panel_icon, panel_body);
    }

    let items: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "thread", label: kui::tr(ui, "Thread", "会话"), icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "inbox", label: kui::tr(ui, "Inbox", "收件箱"), icon: kui::ProIcon.Inbox, badge: "5" },
        kui::ShellNavItem { id: "tasks", label: kui::tr(ui, "Tasks", "任务"), icon: kui::ProIcon.Tasks },
        kui::ShellNavItem { id: "memory", label: kui::tr(ui, "Memory", "记忆"), icon: kui::ProIcon.Memory },
        kui::ShellNavItem { id: "schedules", label: kui::tr(ui, "Schedules", "定时计划"), icon: kui::ProIcon.Calendar },
        kui::ShellNavItem { id: "activity", label: kui::tr(ui, "Activity", "活动记录"), icon: kui::ProIcon.Activity },
        kui::ShellNavItem { id: "usage", label: kui::tr(ui, "Usage", "用量统计"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "permissions", label: kui::tr(ui, "Permissions", "权限策略"), icon: kui::ProIcon.Shield },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 4 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Workspace", "工作区"), start_idx: 4, count: 5 },
    ];

    let prev_nav = s.shell.active_nav;
    let root = s.shell.app_shell_page(
        ui, page, true, shell_base, "Fieldwork", "Alex Morgan", "alex@fieldwork.co",
        items, groups, panel.idx, insp_w,
    );
    let nav = s.shell.active_nav;
    if nav != prev_nav || ui.was_clicked(kui_ui::eid_index(shell_base, 100 + nav)) {
        let names: (const u8[:])[9] = [
            "Thread", "Inbox", "Tasks", "Memory",
            "Schedules", "Activity", "Usage", "Permissions", "Settings",
        ];
        if nav >= 0 && nav < names.len {
            s.emit(AgentThreadEvent.Navigate { label: buf48(names[nav]) });
        }
    }
    root
}

var previews: AgentThreadScreen[24] = [AgentThreadScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-thread:preview") {
        s = new("agent-thread");
    }
    s.render(ui)
}
