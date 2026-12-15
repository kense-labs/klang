// AgentTasks — Project-grouped agent task list with progress rings, decision badges,
// real inline task creation, keyboard tree navigation, and multi-tab task/artifact inspector.
// Direct 1:1 pure-K source-to-source port of upstream KUI `registry/src/components/agent_tasks.rs`.

namespace kui_agent_tasks;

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
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const FILE_DOC_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
const FILE_SHEET_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
const FILE_CODE_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.5\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
const FILE_FOLDER_SVG: const u8[:] = "<path d=\"M1.4 3.1c0-.72.58-1.3 1.3-1.3h1.72c.38 0 .73.19.94.5l.6.9h3.34c.72 0 1.3.58 1.3 1.3V6H1.4Z\" fill=\"currentColor\"></path><path d=\"M1 6.95C.86 6.3 1.36 5.7 2.02 5.7h7.96c.66 0 1.16.6 1.02 1.25l-.5 2.4a1.3 1.3 0 0 1-1.27 1.05H2.77A1.3 1.3 0 0 1 1.5 9.35Z\" fill=\"currentColor\" opacity=\"0.45\"></path>";
const FILE_IMAGE_SVG: const u8[:] = "<rect x=\"1.5\" y=\"2\" width=\"9\" height=\"8\" rx=\"1.3\" fill=\"currentColor\" opacity=\"0.45\"></rect><circle cx=\"4.3\" cy=\"4.7\" r=\"1\" fill=\"currentColor\"></circle><path d=\"M2.2 9.2l2.6-2.7 1.9 1.8 1.4-1.3 1.7 2.2Z\" fill=\"currentColor\"></path>";

enum TaskStatus {
    Planning,
    Running,
    Paused,
    Done,
    Cancelled,
}

enum TaskTab {
    Active,
    Done,
}

enum TaskGroupBy {
    Project,
    Status,
}

enum TaskAskKind {
    Decision,
    Pick,
    Approval,
    Question,
}

enum TaskRingTone {
    Amber,
    Teal,
    Orange,
    Green,
    Blue,
    Muted,
}

enum TaskArtifactKind {
    Doc,
    Sheet,
    Code,
    Folder,
    Image,
}

enum AgentTasksEventKind {
    Navigate,
    SelectTask,
    CreateTask,
    OpenInbox,
    OpenArtifact,
    StepToggled,
    StatusChanged,
    Approved,
}

struct AgentTasksEvent {
    kind: AgentTasksEventKind = AgentTasksEventKind.SelectTask,
    task_id: u8[..32] = [],
    text: u8[..96] = [],
    item_id: u8[..32] = [],
    step_index: i64 = 0,
    done: bool = false,
    status: TaskStatus = TaskStatus.Running,
}

struct TaskStep {
    label: u8[..80] = [],
    done: bool = false,
}

struct TaskAsk {
    id: u8[..32] = [],
    question: u8[..128] = [],
    kind: TaskAskKind = TaskAskKind.Decision,
}

struct TaskDecided {
    question: u8[..96] = [],
    answer: u8[..64] = [],
    at: u8[..24] = [],
}

struct SheetRow {
    cells: u8[..24][..4] = [],
}

struct TaskArtifact {
    name: u8[..48] = [],
    kind: TaskArtifactKind = TaskArtifactKind.Doc,
    updated: u8[..48] = [],
    heading: u8[..64] = [],
    body: u8[..512] = [],
    table: SheetRow[..6] = [],
}

struct AgentTask {
    id: u8[..32] = [],
    title: u8[..96] = [],
    project: u8[..32] = [],
    status: TaskStatus = TaskStatus.Running,
    status_text: u8[..64] = [],
    ring_tone: TaskRingTone = TaskRingTone.Teal,
    steps: TaskStep[..8] = [],
    artifacts: u8[..48][..6] = [],
    asks: TaskAsk[..4] = [],
    updated_label: u8[..16] = [],
    has_done_label: bool = false,
    done_label: u8[..24] = [],
    goal: u8[..192] = [],
    started: u8[..24] = [],
    history: u8[..128][..8] = [],
    decided: TaskDecided[..4] = [],
    has_agent: bool = false,
    agent: u8[..32] = [],
    apps: u8[..24][..4] = [],
}

struct InspectorTab {
    is_artifact: bool = false,
    name: u8[..48] = [],
}

struct TreeTarget {
    is_group: bool = false,
    key: u8[..48] = [],
}

struct VisibleGroup {
    name: u8[..48] = [],
    task_idxs: i64[..24] = [],
}

struct AgentTasksScreen {
    id_str: const u8[:] = "agent-tasks",
    workspace: u8[..48] = [],
    shell: kui::AppShell = kui::AppShell { id_str: "agent-tasks-shell", .. },
    standalone: bool = false,
    tasks: AgentTask[..24] = [],
    projects: u8[..32][..12] = [],
    artifacts: TaskArtifact[..6] = [],
    tab: TaskTab = TaskTab.Active,
    group_by: TaskGroupBy = TaskGroupBy.Project,
    selected_id: u8[..32] = [],
    folded_groups: u8[..48][..12] = [],
    inspector_tabs: InspectorTab[..8] = [],
    active_inspector_tab: i64 = 0,
    show_agents_drawer: bool = false,
    new_open: bool = false,
    new_project: u8[..32] = [],
    project_menu_open: bool = false,
    new_editor: kui::Editor = kui::Editor { id: 0, .. },
    editor_init: bool = false,
    editor_focused: bool = false,
    loading: bool = false,
    empty: bool = false,
    tree_cursor: TreeTarget = TreeTarget {},
    has_tree_cursor: bool = false,
    kb_nav: bool = false,
    fresh_task_id: u8[..32] = [],
    fresh_task_at: f64 = -10.0,
    boot_at: f64 = 0.0,
    measured_width: f32 = 920.0,
    mobile_sheet_open: bool = false,
    announcement: u8[..96] = [],
    next_task_seq: i64 = 12,
    events: AgentTasksEvent[..8] = [],
}

// --- Fixed-capacity string buffer helpers ---

fn set16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 16) { dst.push(s[i]); } }
fn set24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 48) { dst.push(s[i]); } }
fn set64(dst: u8[..64]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 64) { dst.push(s[i]); } }
fn set80(dst: u8[..80]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 80) { dst.push(s[i]); } }
fn set96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 96) { dst.push(s[i]); } }
fn set128(dst: u8[..128]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 128) { dst.push(s[i]); } }
fn set192(dst: u8[..192]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 192) { dst.push(s[i]); } }
fn set512(dst: u8[..512]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 512) { dst.push(s[i]); } }

fn buf24(s: const u8[:]) -> u8[..24] { var b: u8[..24] = []; set24(b, s); b }
fn buf32(s: const u8[:]) -> u8[..32] { var b: u8[..32] = []; set32(b, s); b }
fn buf48(s: const u8[:]) -> u8[..48] { var b: u8[..48] = []; set48(b, s); b }
fn buf128(s: const u8[:]) -> u8[..128] { var b: u8[..128] = []; set128(b, s); b }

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

fn has_dot(s: const u8[:]) -> bool {
    for b in s { if b == '.' { return true; } }
    false
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

// --- Domain Helpers & Constructors ---

fn task_step(label: const u8[:], done: bool) -> TaskStep {
    var st = TaskStep { done: done, .. };
    set80(st.label, label);
    st
}

fn task_ask(id: const u8[:], question: const u8[:], kind: TaskAskKind) -> TaskAsk {
    var a = TaskAsk { kind: kind, .. };
    set32(a.id, id);
    set128(a.question, question);
    a
}

fn task_decided(question: const u8[:], answer: const u8[:], at: const u8[:]) -> TaskDecided {
    var d = TaskDecided { .. };
    set96(d.question, question);
    set64(d.answer, answer);
    set24(d.at, at);
    d
}

fn artifact_kind_from_filename(name: const u8[:]) -> TaskArtifactKind {
    let t = trim_ws(name);
    if ends_with_ci(t, ".csv") || ends_with_ci(t, ".xlsx") || ends_with_ci(t, ".tsv") {
        return TaskArtifactKind.Sheet;
    }
    if ends_with_ci(t, ".json") || ends_with_ci(t, ".ts") || ends_with_ci(t, ".rs")
        || ends_with_ci(t, ".sql") || ends_with_ci(t, ".py") || ends_with_ci(t, ".k")
    {
        return TaskArtifactKind.Code;
    }
    if ends_with_ci(t, ".png") || ends_with_ci(t, ".jpg") || ends_with_ci(t, ".svg") || ends_with_ci(t, ".webp") {
        return TaskArtifactKind.Image;
    }
    if !has_dot(t) {
        return TaskArtifactKind.Folder;
    }
    TaskArtifactKind.Doc
}

fn artifact_color(kind: TaskArtifactKind, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Doc => p.blue,
        Sheet => p.green,
        Code => p.orange,
        Folder => p.amber,
        Image => p.pink,
    }
}

fn artifact_svg(kind: TaskArtifactKind) -> const u8[:] {
    match kind {
        Doc => FILE_DOC_SVG,
        Sheet => FILE_SHEET_SVG,
        Code => FILE_CODE_SVG,
        Folder => FILE_FOLDER_SVG,
        Image => FILE_IMAGE_SVG,
    }
}

fn ring_tone_color(tone: TaskRingTone, p: kui::ProPalette) -> kgpui::Hsla {
    match tone {
        Amber => p.amber,
        Teal => p.teal,
        Orange => p.orange,
        Green => p.green,
        Blue => p.blue,
        Muted => p.muted,
    }
}

fn is_done(t: const AgentTask&) -> bool {
    t.status == TaskStatus.Done || t.status == TaskStatus.Cancelled || t.has_done_label
}

fn needs_count(t: const AgentTask&) -> i64 {
    if t.is_done() { return 0; }
    t.asks.len
}

fn step_counts(t: const AgentTask&) -> i64, i64 {
    var done: i64 = 0;
    for s in t.steps {
        if s.done { done += 1; }
    }
    return done, t.steps.len;
}

fn progress(t: const AgentTask&) -> f32 {
    if t.is_done() { return 1.0; }
    let done, total = t.step_counts();
    if total == 0 { return 0.0; }
    kui_ui::clamp01((done as f32) / total)
}

fn push_history_front(t: AgentTask&, line: const u8[:]) {
    var next: u8[..128][..8] = [];
    next.push(buf128(line));
    for i in 0..t.history.len {
        if next.len >= 8 { break; }
        next.push(t.history[i]);
    }
    t.history = next;
}

fn push_decided_front(t: AgentTask&, dec: TaskDecided) {
    var next: TaskDecided[..4] = [];
    next.push(dec);
    for i in 0..t.decided.len {
        if next.len >= 4 { break; }
        next.push(t.decided[i]);
    }
    t.decided = next;
}

// --- Sample Data (Exact 1:1 port of Rust `sample_tasks()` & `sample_artifacts()`) ---

fn make_task(
    id: const u8[:], title: const u8[:], project: const u8[:],
    status: TaskStatus, status_text: const u8[:], tone: TaskRingTone,
    updated: const u8[:], done_lbl: const u8[:], goal: const u8[:], started: const u8[:],
) -> AgentTask {
    var t = AgentTask { status: status, ring_tone: tone, .. };
    set32(t.id, id);
    set96(t.title, title);
    set32(t.project, project);
    set64(t.status_text, status_text);
    set16(t.updated_label, updated);
    if done_lbl.len > 0 {
        t.has_done_label = true;
        set24(t.done_label, done_lbl);
    }
    set192(t.goal, goal);
    set24(t.started, started);
    t
}

fn sample_tasks() -> AgentTask[..24] {
    var list: AgentTask[..24] = [];

    var t0 = make_task(
        "ingest", "Ingest pipeline", "Northwind", TaskStatus.Running,
        "Picking a queue", TaskRingTone.Amber, "4m", "",
        "Take in Northwind's order events and keep a day of them to replay after a bad deploy.",
        "Mon, Nov 3",
    );
    t0.steps.push(task_step("Draft the event schema", true));
    t0.steps.push(task_step("Load test at 20k a minute", true));
    t0.steps.push(task_step("Pick a queue", false));
    t0.steps.push(task_step("Deploy to staging", false));
    t0.artifacts.push(buf48("ingest-design.md"));
    t0.artifacts.push(buf48("load-test-results.csv"));
    t0.artifacts.push(buf48("event-schema.json"));
    t0.artifacts.push(buf48("staging"));
    t0.asks.push(task_ask("ingest-queue", "Which queue should the ingest service use?", TaskAskKind.Decision));
    t0.history.push(buf128("Asked you which queue to use"));
    t0.history.push(buf128("Load test passed at 20k events a minute"));
    t0.history.push(buf128("Wrote the design doc and the event schema"));
    t0.decided.push(task_decided("Which format for the events?", "JSON with a version field", "3 days ago"));
    list.push(t0);

    var t1 = make_task(
        "dashboard", "Client dashboard", "Northwind", TaskStatus.Running,
        "Choosing an empty state", TaskRingTone.Amber, "18m", "",
        "Give Northwind account leads a single live dashboard for throughput, errors, and SLA drift.",
        "Mon, Nov 3",
    );
    t1.steps.push(task_step("Map metrics and query latency", true));
    t1.steps.push(task_step("Choose the first-run empty state", false));
    t1.steps.push(task_step("Wire live customer filters", false));
    t1.artifacts.push(buf48("dashboard-spec.md"));
    t1.artifacts.push(buf48("empty-states.png"));
    t1.artifacts.push(buf48("metrics-query.sql"));
    t1.asks.push(task_ask("dash-empty", "Which empty state layout fits first-time workspaces?", TaskAskKind.Pick));
    t1.history.push(buf128("Prepared three wireframe candidates for the empty state"));
    t1.history.push(buf128("Verified query p95 under 45 ms on staging replica"));
    list.push(t1);

    var t2 = make_task(
        "weekly", "Weekly update", "Northwind", TaskStatus.Running,
        "Ready to send", TaskRingTone.Teal, "42m", "",
        "Compile Friday's Northwind delivery recap from merged changes and support metrics.",
        "Tue, Nov 4",
    );
    t2.steps.push(task_step("Collect shipped PRs and incident notes", true));
    t2.steps.push(task_step("Draft executive summary", true));
    t2.steps.push(task_step("Send to Northwind stakeholders", false));
    t2.artifacts.push(buf48("weekly-update-nov.md"));
    t2.asks.push(task_ask("weekly-send", "Send the Northwind weekly update to 14 stakeholders?", TaskAskKind.Approval));
    t2.history.push(buf128("Drafted weekly-update-nov.md and staged recipient list"));
    t2.history.push(buf128("Pulled 11 merged PRs and 0 Sev-1 incidents"));
    list.push(t2);

    var t3 = make_task(
        "onboarding", "Onboarding emails", "Northwind", TaskStatus.Running,
        "Writing the draft", TaskRingTone.Teal, "12m", "",
        "Shorten time-to-first-pipeline for new Northwind workspaces with targeted walkthrough emails.",
        "Tue, Nov 4",
    );
    t3.steps.push(task_step("Audit activation drop-off funnel", true));
    t3.steps.push(task_step("Write 3-part onboarding sequence", false));
    t3.steps.push(task_step("Configure transactional triggers", false));
    t3.artifacts.push(buf48("onboarding-sequence.md"));
    t3.history.push(buf128("Writing email 2 of 3 around webhook verification"));
    t3.history.push(buf128("Identified API key setup as primary day-1 stall point"));
    list.push(t3);

    var t4 = make_task(
        "webhooks", "Billing webhooks", "Platform", TaskStatus.Running,
        "Deploying to staging", TaskRingTone.Teal, "6m", "",
        "Guarantee exactly-once invoice webhook handling across retries and secret rotations.",
        "Mon, Nov 3",
    );
    t4.steps.push(task_step("Add idempotency key store", true));
    t4.steps.push(task_step("Replay Stripe invoice fixtures", true));
    t4.steps.push(task_step("Verify signature rotation", true));
    t4.steps.push(task_step("Deploy to staging", false));
    t4.artifacts.push(buf48("webhook-retry.ts"));
    t4.artifacts.push(buf48("stripe-events.json"));
    t4.history.push(buf128("Rolling out billing-webhooks build #418 to staging"));
    t4.history.push(buf128("Passed 240 duplicate-delivery replay checks"));
    list.push(t4);

    var t5 = make_task(
        "migration", "API migration", "Platform", TaskStatus.Running,
        "Deciding the v1 end date", TaskRingTone.Amber, "3h", "",
        "Migrate internal and partner traffic off v1 REST routes onto typed v2 endpoints.",
        "Fri, Oct 31",
    );
    t5.steps.push(task_step("Inventory remaining v1 callers", true));
    t5.steps.push(task_step("Move internal services to v2", true));
    t5.steps.push(task_step("Pick the v1 sunset date", false));
    t5.steps.push(task_step("Send deprecation notice", false));
    t5.artifacts.push(buf48("v1-caller-audit.csv"));
    t5.artifacts.push(buf48("deprecation-notice.md"));
    t5.asks.push(task_ask("v1-sunset", "When should we sunset the legacy v1 endpoints?", TaskAskKind.Decision));
    t5.history.push(buf128("Asked you to choose between 30-day and 60-day sunset windows"));
    t5.history.push(buf128("Moved all 6 internal workers onto v2"));
    list.push(t5);

    var t6 = make_task(
        "triage", "Support triage", "Platform", TaskStatus.Running,
        "Rolling out to all queues", TaskRingTone.Teal, "25m", "",
        "Auto-classify incoming billing, auth, and SDK tickets with 96%+ precision.",
        "Mon, Nov 3",
    );
    t6.steps.push(task_step("Backtest classifier on 500 tickets", true));
    t6.steps.push(task_step("Enable shadow tagging in Slack", true));
    t6.steps.push(task_step("Roll out live routing to all queues", false));
    t6.artifacts.push(buf48("triage-rules.json"));
    t6.artifacts.push(buf48("queue-routing.md"));
    t6.history.push(buf128("Enabled live routing on enterprise and billing queues"));
    t6.history.push(buf128("Shadow run hit 97.4% agreement with human leads"));
    list.push(t6);

    var t7 = make_task(
        "launch", "Launch post", "Evalkit", TaskStatus.Running,
        "Picking the tone", TaskRingTone.Orange, "1h", "",
        "Write the Evalkit 2.0 release post with reproducible latency and accuracy numbers.",
        "Tue, Nov 4",
    );
    t7.steps.push(task_step("Gather benchmark charts and snippets", true));
    t7.steps.push(task_step("Pick the opening angle", false));
    t7.steps.push(task_step("Write full announcement draft", false));
    t7.steps.push(task_step("Prepare changelog and social copy", false));
    t7.artifacts.push(buf48("launch-draft.md"));
    t7.artifacts.push(buf48("eval-chart.png"));
    t7.asks.push(task_ask("launch-tone", "Should the launch post lead with benchmark numbers or developer workflow?", TaskAskKind.Decision));
    t7.history.push(buf128("Asked you which opening angle to lead with"));
    t7.history.push(buf128("Exported eval-chart.png from latest suite run"));
    list.push(t7);

    var t8 = make_task(
        "benchmarks", "Benchmark suite", "Evalkit", TaskStatus.Running,
        "Running the evals", TaskRingTone.Teal, "2m", "",
        "Run deterministic accuracy and latency evaluations across three candidate models.",
        "Tue, Nov 4",
    );
    t8.steps.push(task_step("Freeze 1,200-prompt golden dataset", true));
    t8.steps.push(task_step("Provision isolated runner pool", true));
    t8.steps.push(task_step("Score tool-calling accuracy", true));
    t8.steps.push(task_step("Run multi-turn latency pass", false));
    t8.steps.push(task_step("Publish comparison report", false));
    t8.artifacts.push(buf48("eval-results.csv"));
    t8.history.push(buf128("Running multi-turn latency pass (780 / 1,200 prompts)"));
    t8.history.push(buf128("Tool-calling accuracy finished at 94.8%"));
    list.push(t8);

    var t9 = make_task(
        "sso-audit", "SAML session audit", "Platform", TaskStatus.Done,
        "Verified 0 token leaks", TaskRingTone.Green, "1d", "Tue",
        "Verify SAML assertion expiry and refresh-token revocation across multi-workspace accounts.",
        "Mon, Nov 3",
    );
    t9.steps.push(task_step("Trace refresh rotation paths", true));
    t9.steps.push(task_step("Add revocation integration tests", true));
    t9.steps.push(task_step("Ship audit summary", true));
    t9.artifacts.push(buf48("saml-audit.md"));
    t9.history.push(buf128("Completed audit and merged 14 revocation tests"));
    t9.decided.push(task_decided("Enforce strict 8h max session TTL?", "Yes, for enterprise workspaces", "2 days ago"));
    list.push(t9);

    var t10 = make_task(
        "schema-v2", "Order schema v2", "Northwind", TaskStatus.Done,
        "Merged and tagged", TaskRingTone.Green, "2d", "Mon",
        "Define versioned order event envelopes before starting the ingest pipeline.",
        "Fri, Oct 31",
    );
    t10.steps.push(task_step("Draft backward-compatible fields", true));
    t10.steps.push(task_step("Validate replay fixtures", true));
    t10.artifacts.push(buf48("event-schema.json"));
    t10.history.push(buf128("Published event-schema.json v2.0"));
    list.push(t10);

    list
}

fn make_sheet_row(c0: const u8[:], c1: const u8[:], c2: const u8[:], c3: const u8[:]) -> SheetRow {
    var r = SheetRow { .. };
    r.cells.push(buf24(c0));
    r.cells.push(buf24(c1));
    r.cells.push(buf24(c2));
    r.cells.push(buf24(c3));
    r
}

fn sample_artifacts() -> TaskArtifact[..6] {
    var list: TaskArtifact[..6] = [];

    var a0 = TaskArtifact { kind: TaskArtifactKind.Doc, .. };
    set48(a0.name, "ingest-design.md");
    set48(a0.updated, "Updated 4m ago · Northwind");
    set64(a0.heading, "Northwind Order Ingest — Architecture");
    set512(a0.body, "Incoming order webhooks land on stateless edge receivers, validate HMAC signatures, and append versioned envelopes into a 24-hour replayable log.\n\n• Sustained target: 20,000 events/min with p95 < 100 ms\n• Dead-letter isolation after 5 exponential retries\n• Zero-downtime consumer replay by timestamp cursor");
    list.push(a0);

    var a1 = TaskArtifact { kind: TaskArtifactKind.Sheet, .. };
    set48(a1.name, "load-test-results.csv");
    set48(a1.updated, "Updated 14m ago · 4 runs");
    set64(a1.heading, "load-test-results.csv");
    a1.table.push(make_sheet_row("Rate / min", "p50", "p95", "Errors"));
    a1.table.push(make_sheet_row("10,000", "18 ms", "42 ms", "0.00%"));
    a1.table.push(make_sheet_row("20,000", "31 ms", "84 ms", "0.02%"));
    a1.table.push(make_sheet_row("30,000", "64 ms", "178 ms", "0.19%"));
    list.push(a1);

    var a2 = TaskArtifact { kind: TaskArtifactKind.Code, .. };
    set48(a2.name, "event-schema.json");
    set48(a2.updated, "Updated 3d ago · JSON Schema");
    set64(a2.heading, "event-schema.json");
    set512(a2.body, "{\n  \"version\": 2,\n  \"event_id\": \"ord_01jc8q9z\",\n  \"workspace\": \"northwind\",\n  \"occurred_at\": \"2026-11-05T08:00:00Z\",\n  \"payload\": {\n    \"order_id\": \"NW-88412\",\n    \"total_cents\": 14800\n  }\n}");
    list.push(a2);

    var a3 = TaskArtifact { kind: TaskArtifactKind.Folder, .. };
    set48(a3.name, "staging");
    set48(a3.updated, "Folder · 3 items");
    set64(a3.heading, "staging/");
    set512(a3.body, "• deploy-manifest.yaml (2.4 KB)\n• consumer-env.toml (1.1 KB)\n• smoke-replay.sh (890 B)");
    list.push(a3);

    list
}

// --- Constructors & Builders ---

fn new(id: const u8[:] = "agent-tasks") -> AgentTasksScreen {
    var sh = kui::AppShell {
        id_str: "agent-tasks-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Agent,
        active_nav: 2, // Tasks
        side_cards: false,
        has_work_area: true,
        panel_open: true,
        panel_width: 340.0,
        sidebar_width: 248.0,
        ..
    };
    var s = AgentTasksScreen {
        id_str: id,
        shell: sh,
        tasks: sample_tasks(),
        artifacts: sample_artifacts(),
        tab: TaskTab.Active,
        group_by: TaskGroupBy.Project,
        has_tree_cursor: true,
        boot_at: kui_ui::now_secs(),
        next_task_seq: 12,
        ..
    };
    set48(s.workspace, "Fieldwork");
    s.projects.push(buf32("Northwind"));
    s.projects.push(buf32("Platform"));
    s.projects.push(buf32("Evalkit"));
    set32(s.selected_id, "ingest");
    set32(s.new_project, "Northwind");
    s.inspector_tabs.push(InspectorTab { is_artifact: false, .. });
    s.tree_cursor.is_group = false;
    set48(s.tree_cursor.key, "ingest");
    s
}

fn with_standalone(s: AgentTasksScreen, standalone: bool) -> AgentTasksScreen {
    AgentTasksScreen { standalone: standalone, ..s }
}

fn with_workspace(s: AgentTasksScreen, ws: const u8[:]) -> AgentTasksScreen {
    var out = s;
    set48(out.workspace, ws);
    out
}

fn with_tasks(s: AgentTasksScreen, tasks: AgentTask[..24]) -> AgentTasksScreen {
    var out = s;
    out.tasks = tasks;
    out.next_task_seq = out.tasks.len + 1;
    var found = false;
    for t in out.tasks {
        if t.id == out.selected_id { found = true; break; }
    }
    if !found {
        out.selected_id.clear();
        if out.tasks.len > 0 { set32(out.selected_id, out.tasks[0].id); }
    }
    out
}

fn with_projects(s: AgentTasksScreen, projects: const u8[:][:]) -> AgentTasksScreen {
    var out = s;
    out.projects.clear();
    for p in projects {
        if out.projects.len < 12 { out.projects.push(buf32(p)); }
    }
    if out.projects.len > 0 { set32(out.new_project, out.projects[0]); }
    out
}

fn with_tab(s: AgentTasksScreen, tab: TaskTab) -> AgentTasksScreen {
    AgentTasksScreen { tab: tab, ..s }
}

fn with_group_by(s: AgentTasksScreen, gb: TaskGroupBy) -> AgentTasksScreen {
    AgentTasksScreen { group_by: gb, ..s }
}

fn with_selected(s: AgentTasksScreen, sel: const u8[:]) -> AgentTasksScreen {
    var out = s;
    set32(out.selected_id, sel);
    out
}

fn with_loading(s: AgentTasksScreen, loading: bool) -> AgentTasksScreen {
    AgentTasksScreen { loading: loading, ..s }
}

fn with_empty(s: AgentTasksScreen, empty: bool) -> AgentTasksScreen {
    var out = AgentTasksScreen { empty: empty, ..s };
    if empty { out.selected_id.clear(); }
    out
}

// --- Event & Query Helpers ---

fn emit(
    s: AgentTasksScreen&,
    kind: AgentTasksEventKind,
    task_id: const u8[:] = "",
    text: const u8[:] = "",
    item_id: const u8[:] = "",
    step_index: i64 = 0,
    done: bool = false,
    status: TaskStatus = TaskStatus.Running,
) {
    if s.events.len >= 8 { return; }
    var ev = AgentTasksEvent { kind: kind, step_index: step_index, done: done, status: status, .. };
    set32(ev.task_id, task_id);
    set96(ev.text, text);
    set32(ev.item_id, item_id);
    s.events.push(ev);
}

fn find_task_idx(s: const AgentTasksScreen&, task_id: const u8[:]) -> i64 {
    for i in 0..s.tasks.len {
        if s.tasks[i].id == task_id { return i; }
    }
    -1
}

fn is_group_folded(s: const AgentTasksScreen&, name: const u8[:]) -> bool {
    for g in s.folded_groups {
        if g == name { return true; }
    }
    false
}

fn unfold_group(s: AgentTasksScreen&, name: const u8[:]) {
    var kept: u8[..48][..12] = [];
    for g in s.folded_groups {
        if g != name { kept.push(g); }
    }
    s.folded_groups = kept;
}

fn fold_group(s: AgentTasksScreen&, name: const u8[:]) {
    if !s.is_group_folded(name) && s.folded_groups.len < 12 {
        s.folded_groups.push(buf48(name));
    }
}

fn toggle_group(s: AgentTasksScreen&, name: const u8[:]) {
    if s.is_group_folded(name) { s.unfold_group(name); }
    else { s.fold_group(name); }
}

fn active_task_count(s: const AgentTasksScreen&) -> i64 {
    if s.empty { return 0; }
    var n: i64 = 0;
    for t in s.tasks {
        if !t.is_done() { n += 1; }
    }
    n
}

fn total_needs_count(s: const AgentTasksScreen&) -> i64 {
    if s.empty { return 0; }
    var n: i64 = 0;
    for t in s.tasks { n += t.needs_count(); }
    n
}

fn visible_groups(s: const AgentTasksScreen&) -> VisibleGroup[..12] {
    var out: VisibleGroup[..12] = [];
    if s.empty { return out; }
    let want_done = s.tab == TaskTab.Done;
    if s.group_by == TaskGroupBy.Project {
        var ordered: u8[..32][..12] = s.projects;
        for t in s.tasks {
            if t.is_done() == want_done {
                var seen = false;
                for p in ordered { if p == t.project { seen = true; break; } }
                if !seen && ordered.len < 12 { ordered.push(t.project); }
            }
        }
        for proj in ordered {
            var grp = VisibleGroup { .. };
            set48(grp.name, proj);
            for i in 0..s.tasks.len {
                if s.tasks[i].is_done() == want_done && s.tasks[i].project == proj {
                    grp.task_idxs.push(i);
                }
            }
            if grp.task_idxs.len > 0 && out.len < 12 { out.push(grp); }
        }
        return out;
    }

    if want_done {
        var grp = VisibleGroup { .. };
        set48(grp.name, "Done");
        for i in 0..s.tasks.len {
            if s.tasks[i].is_done() { grp.task_idxs.push(i); }
        }
        if grp.task_idxs.len > 0 { out.push(grp); }
        return out;
    }

    var running = VisibleGroup { .. };
    set48(running.name, "Running");
    var waiting = VisibleGroup { .. };
    set48(waiting.name, "Waiting on you");
    var queued = VisibleGroup { .. };
    set48(queued.name, "Queued");

    for i in 0..s.tasks.len {
        let t = s.tasks[i];
        if t.is_done() { continue; }
        if t.needs_count() > 0 {
            waiting.task_idxs.push(i);
        } else if t.status == TaskStatus.Planning || t.status == TaskStatus.Paused {
            queued.task_idxs.push(i);
        } else {
            running.task_idxs.push(i);
        }
    }
    if running.task_idxs.len > 0 { out.push(running); }
    if waiting.task_idxs.len > 0 { out.push(waiting); }
    if queued.task_idxs.len > 0 { out.push(queued); }
    out
}

// --- Runtime State Mutators (1:1 with Rust `AgentTasksScreen`) ---

fn set_loading(s: AgentTasksScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AgentTasksScreen&, empty: bool) {
    s.empty = empty;
    if empty {
        s.selected_id.clear();
    } else if s.selected_id.len == 0 && s.tasks.len > 0 {
        set32(s.selected_id, s.tasks[0].id);
    }
}

fn set_tab(s: AgentTasksScreen&, tab: TaskTab) {
    if s.tab == tab { return; }
    s.tab = tab;
    let groups = s.visible_groups();
    var first_id: u8[..32] = [];
    if groups.len > 0 && groups[0].task_idxs.len > 0 {
        set32(first_id, s.tasks[groups[0].task_idxs[0]].id);
    }
    let want_done = tab == TaskTab.Done;
    var still_visible = false;
    if s.selected_id.len > 0 {
        let idx = s.find_task_idx(s.selected_id);
        if idx >= 0 && s.tasks[idx].is_done() == want_done {
            still_visible = true;
        }
    }
    if !still_visible {
        s.selected_id = first_id;
        s.inspector_tabs.clear();
        s.inspector_tabs.push(InspectorTab { is_artifact: false, .. });
        s.active_inspector_tab = 0;
    }
}

fn set_group_by(s: AgentTasksScreen&, gb: TaskGroupBy) {
    if s.group_by == gb { return; }
    s.group_by = gb;
    s.folded_groups.clear();
}

fn select_task(s: AgentTasksScreen&, id: const u8[:]) {
    set32(s.selected_id, id);
    s.has_tree_cursor = true;
    s.tree_cursor.is_group = false;
    set48(s.tree_cursor.key, id);
    s.active_inspector_tab = 0;
    s.show_agents_drawer = false;
    s.mobile_sheet_open = true;
    s.shell.panel_open = true;
    s.emit(AgentTasksEventKind.SelectTask, id);
}

// Create a new planning task at the top of `project` with real caller/typed title.
fn create_task(s: AgentTasksScreen&, title: const u8[:], project: const u8[:]) -> bool {
    let trimmed = trim_ws(title);
    if trimmed.len == 0 { return false; }
    let proj = if project.len > 0 { project } else if s.projects.len > 0 { s.projects[0] } else { "Northwind" };

    var proj_known = false;
    for p in s.projects {
        if p == proj { proj_known = true; break; }
    }
    if !proj_known && s.projects.len < 12 {
        s.projects.push(buf32(proj));
    }

    var new_id: u8[..32] = [];
    format(new_id, "task-", s.next_task_seq);
    s.next_task_seq += 1;

    var task = make_task(
        new_id, trimmed, proj, TaskStatus.Planning,
        "Planning the steps", TaskRingTone.Muted, "now", "",
        trimmed, "Just now",
    );
    task.steps.push(task_step("Scope project context and inputs", false));
    task.steps.push(task_step("Draft execution plan", false));
    task.steps.push(task_step("Deliver verified output", false));
    task.history.push(buf128("Created task and queued orchestrator planning"));
    task.has_agent = true;
    set32(task.agent, "Orchestrator");

    // Insert at head of `tasks` (index 0), preserving all existing tasks up to capacity 24.
    var next_list: AgentTask[..24] = [];
    next_list.push(task);
    for i in 0..s.tasks.len {
        if next_list.len >= 24 { break; }
        next_list.push(s.tasks[i]);
    }
    s.tasks = next_list;

    s.empty = false;
    s.tab = TaskTab.Active;
    s.unfold_group(proj);
    set32(s.selected_id, new_id);
    s.has_tree_cursor = true;
    s.tree_cursor.is_group = false;
    set48(s.tree_cursor.key, new_id);
    s.inspector_tabs.clear();
    s.inspector_tabs.push(InspectorTab { is_artifact: false, .. });
    s.active_inspector_tab = 0;
    set32(s.fresh_task_id, new_id);
    s.fresh_task_at = kui_ui::now_secs();
    s.announcement.clear();
    s.announcement.append("Task created in ");
    for i in 0..min(proj.len, 64) { s.announcement.push(proj[i]); }
    s.shell.panel_open = true;
    s.mobile_sheet_open = true;
    s.emit(AgentTasksEventKind.CreateTask, new_id, trimmed, proj);
    true
}

fn toggle_step(s: AgentTasksScreen&, task_id: const u8[:], step_index: i64) {
    let idx = s.find_task_idx(task_id);
    if idx < 0 || step_index < 0 || step_index >= s.tasks[idx].steps.len { return; }
    s.tasks[idx].steps[step_index].done = !s.tasks[idx].steps[step_index].done;
    let done_now = s.tasks[idx].steps[step_index].done;
    s.emit(AgentTasksEventKind.StepToggled, task_id, "", "", step_index, done_now);
}

fn pause_or_resume_task(s: AgentTasksScreen&, task_id: const u8[:]) {
    let idx = s.find_task_idx(task_id);
    if idx < 0 || s.tasks[idx].is_done() { return; }
    let next_st = if s.tasks[idx].status == TaskStatus.Paused { TaskStatus.Running } else { TaskStatus.Paused };
    s.tasks[idx].status = next_st;
    if next_st == TaskStatus.Paused {
        s.tasks[idx].push_history_front("Paused by you");
    } else {
        s.tasks[idx].push_history_front("Resumed execution");
    }
    s.emit(AgentTasksEventKind.StatusChanged, task_id, "", "", 0, false, next_st);
}

fn cancel_task(s: AgentTasksScreen&, task_id: const u8[:]) {
    let idx = s.find_task_idx(task_id);
    if idx < 0 || s.tasks[idx].is_done() { return; }
    s.tasks[idx].status = TaskStatus.Cancelled;
    set64(s.tasks[idx].status_text, "Cancelled");
    s.tasks[idx].has_done_label = true;
    set24(s.tasks[idx].done_label, "Cancelled");
    s.tasks[idx].asks.clear();
    s.tasks[idx].push_history_front("Cancelled by you");
    s.emit(AgentTasksEventKind.StatusChanged, task_id, "", "", 0, false, TaskStatus.Cancelled);
}

fn approve_task(s: AgentTasksScreen&, task_id: const u8[:]) {
    let idx = s.find_task_idx(task_id);
    if idx < 0 || s.tasks[idx].asks.len == 0 { return; }
    let ask = s.tasks[idx].asks[0];
    var rem: TaskAsk[..4] = [];
    for i in 1..s.tasks[idx].asks.len { rem.push(s.tasks[idx].asks[i]); }
    s.tasks[idx].asks = rem;
    s.tasks[idx].push_decided_front(task_decided(ask.question, "Approved", "Just now"));
    for si in 0..s.tasks[idx].steps.len {
        if !s.tasks[idx].steps[si].done {
            s.tasks[idx].steps[si].done = true;
            break;
        }
    }
    var all_done = s.tasks[idx].steps.len > 0;
    for st in s.tasks[idx].steps {
        if !st.done { all_done = false; break; }
    }
    if all_done {
        s.tasks[idx].status = TaskStatus.Done;
        s.tasks[idx].has_done_label = true;
        set24(s.tasks[idx].done_label, "Now");
        s.tasks[idx].ring_tone = TaskRingTone.Green;
    }
    s.tasks[idx].push_history_front("Approved by you");
    s.emit(AgentTasksEventKind.Approved, task_id, "", ask.id);
}

fn open_artifact_tab(s: AgentTasksScreen&, task_id: const u8[:], name: const u8[:]) {
    var pos: i64 = -1;
    for i in 0..s.inspector_tabs.len {
        if s.inspector_tabs[i].is_artifact && s.inspector_tabs[i].name == name {
            pos = i;
            break;
        }
    }
    if pos >= 0 {
        s.active_inspector_tab = pos;
    } else if s.inspector_tabs.len < 8 {
        var tab = InspectorTab { is_artifact: true, .. };
        set48(tab.name, name);
        s.inspector_tabs.push(tab);
        s.active_inspector_tab = s.inspector_tabs.len - 1;
    }
    s.mobile_sheet_open = true;
    s.shell.panel_open = true;
    s.emit(AgentTasksEventKind.OpenArtifact, task_id, name);
}

fn close_inspector_tab(s: AgentTasksScreen&, idx: i64) {
    if idx == 0 && s.inspector_tabs.len == 1 {
        s.mobile_sheet_open = false;
        s.shell.panel_open = false;
        return;
    }
    if idx > 0 && idx < s.inspector_tabs.len {
        var next: InspectorTab[..8] = [];
        for i in 0..s.inspector_tabs.len {
            if i != idx { next.push(s.inspector_tabs[i]); }
        }
        s.inspector_tabs = next;
        if s.active_inspector_tab >= s.inspector_tabs.len {
            s.active_inspector_tab = max(0, s.inspector_tabs.len - 1);
        }
    }
}

// --- Tree Keyboard Navigation ---

fn flat_tree_items(s: const AgentTasksScreen&) -> TreeTarget[..36] {
    var items: TreeTarget[..36] = [];
    let groups = s.visible_groups();
    for g in groups {
        if items.len < 36 {
            items.push(TreeTarget { is_group: true, key: g.name });
        }
        if !s.is_group_folded(g.name) {
            for tidx in g.task_idxs {
                if items.len < 36 && tidx >= 0 && tidx < s.tasks.len {
                    var tt = TreeTarget { is_group: false, .. };
                    set48(tt.key, s.tasks[tidx].id);
                    items.push(tt);
                }
            }
        }
    }
    items
}

fn move_row_selection(s: AgentTasksScreen&, delta: i64) {
    var ids: u8[..32][..24] = [];
    let groups = s.visible_groups();
    for g in groups {
        if s.is_group_folded(g.name) { continue; }
        for tidx in g.task_idxs {
            if tidx >= 0 && tidx < s.tasks.len && ids.len < 24 {
                ids.push(s.tasks[tidx].id);
            }
        }
    }
    if ids.len == 0 { return; }
    var cur: i64 = 0;
    for i in 0..ids.len {
        if ids[i] == s.selected_id { cur = i; break; }
    }
    let next = max(0, min(ids.len - 1, cur + delta));
    s.kb_nav = true;
    s.select_task(ids[next]);
}

fn move_tree_cursor(s: AgentTasksScreen&, delta: i64, jump_edge: i32) {
    let items = s.flat_tree_items();
    if items.len == 0 { return; }
    var next_idx: i64 = 0;
    if jump_edge < 0 {
        next_idx = 0;
    } else if jump_edge > 0 {
        next_idx = items.len - 1;
    } else {
        var cur: i64 = 0;
        if s.has_tree_cursor {
            for i in 0..items.len {
                if items[i].is_group == s.tree_cursor.is_group && items[i].key == s.tree_cursor.key {
                    cur = i;
                    break;
                }
            }
        }
        next_idx = max(0, min(items.len - 1, cur + delta));
    }
    let target = items[next_idx];
    s.kb_nav = true;
    if !target.is_group {
        set32(s.selected_id, target.key);
        s.emit(AgentTasksEventKind.SelectTask, target.key);
    }
    s.tree_cursor = target;
    s.has_tree_cursor = true;
}

fn handle_keys(s: AgentTasksScreen&, ui: kui_ui::Ui&) {
    if s.editor_focused { return; }
    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        if ev.ctrl || ev.meta { continue; }
        let k = ui.event_key_name(ev);
        if k == "j" {
            s.move_row_selection(1);
        } else if k == "k" {
            s.move_row_selection(-1);
        } else if k == "Down" || k == "ArrowDown" {
            s.move_tree_cursor(1, 0);
        } else if k == "Up" || k == "ArrowUp" {
            s.move_tree_cursor(-1, 0);
        } else if k == "Home" {
            s.move_tree_cursor(0, -1);
        } else if k == "End" {
            s.move_tree_cursor(0, 1);
        } else if k == "c" || k == "n" {
            s.new_open = true;
            s.project_menu_open = false;
            ui.set_focus(s.new_editor.id, false);
        } else if k == "Escape" {
            if s.project_menu_open {
                s.project_menu_open = false;
            } else if s.new_open {
                s.new_open = false;
            } else if s.mobile_sheet_open {
                s.mobile_sheet_open = false;
            }
        } else if k == "Return" || k == "Enter" || k == " " || k == "Space" {
            if s.has_tree_cursor {
                if s.tree_cursor.is_group {
                    s.toggle_group(s.tree_cursor.key);
                } else {
                    s.select_task(s.tree_cursor.key);
                }
            }
        } else if k == "Left" || k == "ArrowLeft" {
            if s.has_tree_cursor {
                if s.tree_cursor.is_group {
                    s.fold_group(s.tree_cursor.key);
                } else {
                    let tidx = s.find_task_idx(s.tree_cursor.key);
                    if tidx >= 0 {
                        let t = s.tasks[tidx];
                        var grp: u8[..48] = [];
                        if s.group_by == TaskGroupBy.Project {
                            set48(grp, t.project);
                        } else if t.is_done() {
                            set48(grp, "Done");
                        } else if t.needs_count() > 0 {
                            set48(grp, "Waiting on you");
                        } else if t.status == TaskStatus.Planning || t.status == TaskStatus.Paused {
                            set48(grp, "Queued");
                        } else {
                            set48(grp, "Running");
                        }
                        s.kb_nav = true;
                        s.tree_cursor = TreeTarget { is_group: true, key: grp };
                    }
                }
            }
        } else if k == "Right" || k == "ArrowRight" {
            if s.has_tree_cursor && s.tree_cursor.is_group {
                if s.is_group_folded(s.tree_cursor.key) {
                    s.unfold_group(s.tree_cursor.key);
                } else {
                    s.move_tree_cursor(1, 0);
                }
            }
        } else if (k == "Backspace" || k == "Delete") && s.active_inspector_tab > 0 {
            s.close_inspector_tab(s.active_inspector_tab);
        }
    }
}

// --- Visual Primitives (Exact Rust Metrics & Canvas Paths) ---

fn skel_bar(ui: kui_ui::Ui&, w: f32, h: f32, r: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let wave = 0.5 + 0.5 * sin(phase * TAU);
    let alpha: f32 = if p.dark { 0.05 + 0.04 * wave } else { 0.04 + 0.04 * wave };
    let col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, alpha) } else { kgpui::hsla(0.0, 0.0, 0.0, alpha) };
    kui_ui::div(ui).w(w).h(h).rounded(r).bg(col).flex_none()
}

fn spring_bar(ui: kui_ui::Ui&, id: u64, frac: f32, h: f32, r: f32, track: kgpui::Hsla, fill: kgpui::Hsla) -> kui_ui::El {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(id);
    let target = kui_ui::clamp01(frac);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, 0.24, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    kui_ui::div(ui)
        .w_full()
        .h(h)
        .rounded(r)
        .bg(track)
        .overflow_hidden()
        .child(kui_ui::div(ui).w_pct(kui_ui::clamp01(v)).h_full().rounded(r).bg(fill))
}

fn task_pie_ring(ui: kui_ui::Ui&, prog: f32, side: f32, color: kgpui::Hsla, status: TaskStatus) -> kui_ui::El {
    let pct = kui_ui::clamp01(prog);
    if status == TaskStatus.Cancelled {
        return kui_ui::div(ui)
            .relative().size(side).flex_none().flex_row().items_center().justify_center()
            .child(kui::pro_progress_ring(ui, 1.0, side, color, 1.5))
            .child(
                kui_ui::div(ui).absolute().inset_0().flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Minus, 9.0, color)),
            );
    }
    if status == TaskStatus.Done {
        return kui_ui::div(ui)
            .relative().size(side).flex_none().flex_row().items_center().justify_center()
            .child(kui::pro_progress_ring(ui, 1.0, side, color, 1.5))
            .child(
                kui_ui::div(ui).absolute().inset_0().flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 9.0, color)),
            );
    }
    if status == TaskStatus.Planning && pct <= 0.005 {
        var dl = kui_ui::DrawList { .. };
        var pb = kui_ui::PathBuilder { .. };
        let cx = side * 0.5;
        let cy = side * 0.5;
        let r = max(1.5, (side - 1.5) * 0.5);
        for seg in 0..8 {
            let a0: f32 = (seg / 8.0) as f32 * TAU;
            let a1: f32 = a0 + 0.45;
            let mid: f32 = (a0 + a1) * 0.5;
            pb.reset();
            pb.move_to(kui_ui::point(cx + r * cos(a0), cy + r * sin(a0)));
            pb.line_to(kui_ui::point(cx + r * cos(mid), cy + r * sin(mid)));
            pb.line_to(kui_ui::point(cx + r * cos(a1), cy + r * sin(a1)));
            pb.stroke_into(dl, 1.4, color, true);
        }
        return kui_ui::canvas_el(ui, side, side, dl.vertices);
    }

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = side * 0.5;
    let cy = side * 0.5;
    let outer_r = max(1.5, (side - 1.5) * 0.5);
    pb.add_circle(cx, cy, outer_r, 24);
    pb.stroke_into(dl, 1.45, color, true);
    if pct > 0.005 {
        let inner_r = max(1.5, side * 0.5 - 3.0);
        let steps = max(3, ceil(24.0 * pct) as i64);
        pb.reset();
        pb.move_to(kui_ui::point(cx, cy));
        for i in 0..(steps + 1) {
            let frac: f32 = (i as f32) / steps * pct;
            let a: f32 = frac * TAU - PI * 0.5;
            pb.line_to(kui_ui::point(cx + inner_r * cos(a), cy + inner_r * sin(a)));
        }
        pb.close();
        pb.fill_into(dl, color);
    }
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn localized_group_label(ui: const kui_ui::Ui&, raw: const u8[:]) -> const u8[:] {
    if raw == "Running" { return kui::tr(ui, "Running", "运行中"); }
    if raw == "Waiting on you" { return kui::tr(ui, "Waiting on you", "待你确认"); }
    if raw == "Queued" { return kui::tr(ui, "Queued", "排队中"); }
    if raw == "Done" { return kui::tr(ui, "Done", "已完成"); }
    raw
}

// --- Sub-Renderers ---

fn render_loading_list(ui: kui_ui::Ui&, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    var wrap = kui_ui::div(ui).w_full().p(8.0).pb(24.0).flex_col().gap(12.0);
    let g0_t: f32[3] = [118.0, 132.0, 106.0];
    let g0_s: f32[3] = [104.0, 148.0, 92.0];
    let g1_t: f32[2] = [124.0, 98.0];
    let g1_s: f32[2] = [130.0, 142.0];

    for gi in 0..2 {
        var grp = kui_ui::div(ui).w_full().flex_col().gap(2.0).child(
            kui_ui::div(ui).h(32.0).px_pad(10.0).flex_row().items_center().gap(8.0)
                .child(skel_bar(ui, 14.0, 14.0, 4.0, phase, p))
                .child(skel_bar(ui, if gi == 0 { 76.0 } else { 64.0 }, 12.0, 4.0, phase, p))
        );
        let n = if gi == 0 { 3 } else { 2 };
        for ri in 0..n {
            let tw = if gi == 0 { g0_t[ri] } else { g1_t[ri] };
            let sw = if gi == 0 { g0_s[ri] } else { g1_s[ri] };
            grp = grp.child(
                kui_ui::div(ui).w_full().h(40.0).px_pad(12.0).flex_row().items_center().gap(12.0)
                    .child(skel_bar(ui, 14.0, 14.0, 7.0, phase, p))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(10.0)
                            .child(skel_bar(ui, tw, 12.0, 4.0, phase, p))
                            .child(skel_bar(ui, sw, 11.0, 4.0, phase + 0.15, p))
                    )
                    .child(skel_bar(ui, 24.0, 11.0, 4.0, phase + 0.25, p))
                    .child(skel_bar(ui, 24.0, 11.0, 4.0, phase + 0.30, p))
            );
        }
        wrap = wrap.child(grp);
    }
    wrap
}

fn render_loading_inspector(ui: kui_ui::Ui&, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let prop_w: f32[3] = [110.0, 92.0, 104.0];
    var props = kui_ui::div(ui).mt(4.0).flex_col().gap(8.0);
    for wv in prop_w {
        props = props.child(
            kui_ui::div(ui).h(26.0).flex_row().items_center().gap(16.0)
                .child(skel_bar(ui, 52.0, 11.0, 4.0, phase, p))
                .child(skel_bar(ui, wv, 12.0, 4.0, phase + 0.15, p))
        );
    }
    kui_ui::div(ui).w_full().p(14.0).flex_col().gap(16.0)
        .child(
            kui_ui::div(ui).flex_col().gap(7.0)
                .child(skel_bar(ui, 240.0, 12.0, 4.0, phase, p))
                .child(skel_bar(ui, 185.0, 12.0, 4.0, phase + 0.10, p))
        )
        .child(props)
        .child(skel_bar(ui, 260.0, 92.0, 10.0, phase + 0.20, p))
        .child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(skel_bar(ui, 210.0, 11.0, 4.0, phase + 0.25, p))
                .child(skel_bar(ui, 190.0, 11.0, 4.0, phase + 0.30, p))
        )
}

fn render_new_composer(s: AgentTasksScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let proj_btn_id = key(base, "new-project-btn");
    let create_btn_id = key(base, "new-create-btn");
    let ph = kui::tr(ui, "Describe a task for the orchestrator…", "描述交由协调器执行的任务…");

    let trimmed = trim_ws(s.new_editor.value);
    let can_create = trimmed.len > 0;

    let input_el = kui::input_line(
        ui,
        s.new_editor,
        ph,
        13.0,
        30.0,
        p.ink,
        p.muted,
        p.accent_soft,
    );

    var create_btn = kui_ui::div(ui)
        .id_u64(create_btn_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Create", "创建"))
        .tab_index(0)
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(p.primary.opacity(if can_create { 1.0 } else { 0.40 }))
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Create", "创建")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap());
    if can_create {
        create_btn = create_btn.cursor_pointer();
    }

    var bar = kui_ui::div(ui)
        .relative()
        .ml(8.0)
        .mr(8.0)
        .mt(8.0)
        .pl(12.0)
        .pr(6.0)
        .py_pad(8.0)
        .min_h(48.0)
        .rounded(8.0)
        .bg(p.card)
        .border_1()
        .border_color(if s.editor_focused { p.line_strong } else { p.line })
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(task_pie_ring(ui, 0.0, 14.0, p.muted, TaskStatus.Planning))
        .child(input_el)
        .child(
            kui_ui::div(ui)
                .id_u64(proj_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(s.new_project)
                .tab_index(0)
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .hover_bg(p.hover)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Folder, 13.0, p.muted))
                .child(kui_ui::text_el(ui, s.new_project).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.faint))
        )
        .child(create_btn);

    let menu_amt = kui::pro_phase(ui, key(base, "proj-menu-pres"), s.project_menu_open, 0.16, 0.12);
    if s.project_menu_open || menu_amt > 0.001 {
        var menu = kui_ui::div(ui)
            .id_u64(key(base, "project-menu"))
            .role(kgpui::Role.Menu)
            .mt(-5.0 * (1.0 - menu_amt))
            .opacity(menu_amt)
            .w(176.0)
            .p(4.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(1.0);
        for pi in 0..s.projects.len {
            let proj = s.projects[pi];
            let chosen = proj == s.new_project;
            var opt_lbl = kui_ui::text_el(ui, proj).flex_1().min_w_0().text_size(13.0).text_color(if chosen { p.ink } else { p.text }).truncate();
            if chosen { opt_lbl = opt_lbl.font_medium(); }
            var item = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "proj-opt"), pi))
                .role(kgpui::Role.MenuItem)
                .tab_index(0)
                .h(30.0)
                .px_pad(9.0)
                .rounded(7.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Folder, 14.0, p.muted))
                .child(opt_lbl);
            if chosen {
                item = item.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink));
            }
            menu = menu.child(item);
        }
        bar = bar.child(
            kui_ui::div(ui).absolute().overlay().z_index(24).top(44.0).right(68.0).child(menu)
        );
    }
    bar
}

fn render_task_row(
    s: const AgentTasksScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    task: const AgentTask&,
    narrow: bool,
    is_fresh: bool,
    fresh_alpha: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let selected = s.selected_id == task.id;
    let row_focused = s.kb_nav && s.has_tree_cursor && !s.tree_cursor.is_group && s.tree_cursor.key == task.id;
    let done = task.is_done();
    let done_n, total_n = task.step_counts();
    let art_n = task.artifacts.len;
    let needs_n = task.needs_count();
    let prog = task.progress();

    var status_words: u8[..96] = [];
    if task.has_done_label {
        status_words.append(kui::tr(ui, "Done", "已完成"));
        status_words.append(" · ");
        status_words.append(task.done_label);
    } else if task.status == TaskStatus.Paused {
        status_words.append(kui::tr(ui, "Paused", "已暂停"));
        status_words.append(" · ");
        status_words.append(task.status_text);
    } else {
        status_words.append(task.status_text);
    }

    let ring_color = if task.status == TaskStatus.Cancelled {
        p.muted
    } else if done {
        p.green
    } else {
        ring_tone_color(task.ring_tone, p)
    };
    let ring_status = if task.status == TaskStatus.Cancelled {
        TaskStatus.Cancelled
    } else if done {
        TaskStatus.Done
    } else {
        task.status
    };

    let wait_bg = if p.dark {
        kgpui::hsla(25.0 / 360.0, 1.0, 0.49, 0.145)
    } else {
        kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.16)
    };

    let row_h: f32 = (if narrow { 52.0 } else { 40.0 }) * (if is_fresh { max(0.25, fresh_alpha) } else { 1.0 });
    let row_id = kui_ui::eid_child(key(base, "row"), task.id);

    let main_col = if narrow {
        kui_ui::div(ui)
            .flex_1().min_w_0().flex_col()
            .child(kui_ui::text_el(ui, task.title).text_size(13.0).text_color(if done { p.text } else { p.ink }).truncate())
            .child(kui_ui::text_el(ui, status_words).text_size(12.0).text_color(p.muted).truncate())
    } else {
        kui_ui::div(ui)
            .flex_1().min_w_0().flex_row().items_center().gap(10.0)
            .child(kui_ui::text_el(ui, task.title).flex_none().max_w(210.0).text_size(13.0).text_color(if done { p.text } else { p.ink }).truncate())
            .child(kui_ui::text_el(ui, status_words).flex_1().min_w_0().text_size(13.0).text_color(p.muted).truncate())
    };

    var row = kui_ui::div(ui)
        .id_u64(row_id)
        .role(kgpui::Role.ListBoxOption)
        .aria_label(task.title)
        .selected(selected)
        .tab_index(0)
        .w_full()
        .h(row_h)
        .px_pad(if narrow { 10.0 } else { 12.0 })
        .rounded(8.0)
        .bg(if selected { p.chip } else { kgpui::transparent_black() })
        .hover_bg(if selected { p.chip } else { p.hover })
        .flex_row()
        .items_center()
        .gap(if narrow { 10.0 } else { 12.0 })
        .cursor_pointer()
        .child(task_pie_ring(ui, prog, 14.0, ring_color, ring_status))
        .child(main_col);

    if row_focused {
        row = row.border_1().border_color(p.focus);
    }
    if is_fresh {
        row = row.opacity(fresh_alpha);
    }

    if needs_n > 0 {
        var badge_txt: u8[..48] = [];
        badge_txt.append(kui::tr(ui, "Needs you", "待你确认"));
        if needs_n > 1 {
            format(badge_txt, " · ", needs_n);
        }
        row = row.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(key(base, "needs"), task.id))
                .role(kgpui::Role.Button)
                .aria_label(badge_txt)
                .tab_index(0)
                .px_pad(6.0)
                .h(18.0)
                .rounded(4.0)
                .bg(wait_bg)
                .flex_none()
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, badge_txt).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap())
        );
    }

    if !narrow && total_n > 0 {
        var ratio: u8[..24] = [];
        format(ratio, done_n, "/", total_n);
        row = row.child(
            kui_ui::div(ui)
                .flex_none().flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).w(40.0).child(spring_bar(ui, kui_ui::eid_child(key(base, "row-prog"), task.id), prog, 4.0, 2.0, p.line_soft, ring_color)))
                .child(kui_ui::text_el(ui, ratio).w(28.0).text_size(12.0).text_color(p.faint).text_right().whitespace_nowrap())
        );
    }

    if !narrow && art_n > 0 {
        var art_s: u8[..16] = [];
        format(art_s, art_n);
        row = row.child(
            kui_ui::div(ui)
                .w(34.0).flex_none().flex_row().items_center().justify_end().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.faint))
                .child(kui_ui::text_el(ui, art_s).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        );
    }

    row.child(
        kui_ui::div(ui)
            .w(28.0).flex_none().flex_row().justify_end()
            .child(kui_ui::text_el(ui, task.updated_label).text_size(12.0).text_color(p.muted).whitespace_nowrap())
    )
}

fn render_artifact_pane(s: const AgentTasksScreen&, ui: kui_ui::Ui&, base: u64, name: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let kind = artifact_kind_from_filename(name);
    var found_idx: i64 = -1;
    for i in 0..s.artifacts.len {
        if s.artifacts[i].name == name { found_idx = i; break; }
    }
    let updated: const u8[:] = if found_idx >= 0 { s.artifacts[found_idx].updated } else { "Updated 4m ago" };

    let back_btn = kui_ui::div(ui)
        .id_u64(key(base, "art-back-task"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Task", "返回任务"))
        .tab_index(0)
        .h(26.0)
        .px_pad(8.0)
        .rounded(7.0)
        .hover_bg(p.hover)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 13.0, p.text))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Task", "返回任务")).text_size(12.5).font_medium().text_color(p.text).whitespace_nowrap());

    var pane = kui_ui::div(ui).w_full().p(14.0).flex_col().gap(14.0).child(
        kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0)
            .child(
                kui_ui::div(ui).size(28.0).flex_none().rounded(7.0).bg(p.chip)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::svg_el(ui, artifact_svg(kind), 14.0, 12.0, artifact_color(kind, p)))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col()
                    .child(kui_ui::text_el(ui, name).text_size(13.0).font_medium().text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, updated).text_size(12.0).text_color(p.muted).truncate())
            )
            .child(back_btn)
    );

    if found_idx >= 0 {
        let art = s.artifacts[found_idx];
        if art.table.len > 0 {
            var tbl = kui_ui::div(ui).w_full().rounded(8.0).border_1().border_color(p.line).overflow_hidden().flex_col();
            for ri in 0..art.table.len {
                var r_el = kui_ui::div(ui).w_full().h(28.0).px_pad(8.0).flex_row().items_center();
                if ri == 0 { r_el = r_el.bg(p.chip); }
                else { r_el = r_el.border_t_1().border_color(p.line_soft); }
                for ci in 0..art.table[ri].cells.len {
                    var cell = kui_ui::text_el(ui, art.table[ri].cells[ci])
                        .flex_1().min_w_0().truncate().text_size(12.0)
                        .text_color(if ri == 0 { p.muted } else if ci == 0 { p.ink } else { p.text });
                    if ri == 0 { cell = cell.font_medium(); }
                    r_el = r_el.child(cell);
                }
                tbl = tbl.child(r_el);
            }
            pane = pane.child(tbl);
        } else if kind == TaskArtifactKind.Code {
            pane = pane.child(
                kui_ui::div(ui).w_full().p(12.0).rounded(10.0).bg(p.chip)
                    .child(kui_ui::text_el(ui, art.body).font_mono().text_size(12.0).line_height(19.0).text_color(p.ink))
            );
        } else {
            pane = pane
                .child(kui_ui::text_el(ui, art.heading).text_size(15.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, art.body).text_size(13.0).line_height(20.0).text_color(p.text));
        }
    } else {
        var fallback: u8[..128] = [];
        fallback.append("Generated workspace artifact `");
        for i in 0..min(name.len, 48) { fallback.push(name[i]); }
        fallback.append("` ready for review.");
        pane = pane.child(
            kui_ui::div(ui).w_full().p(12.0).rounded(10.0).bg(p.chip)
                .child(kui_ui::text_el(ui, fallback).text_size(12.5).line_height(19.0).text_color(p.text))
        );
    }
    pane
}

fn render_task_detail(s: const AgentTasksScreen&, ui: kui_ui::Ui&, base: u64, task: const AgentTask&, p: kui::ProPalette) -> kui_ui::El {
    let done = task.is_done();
    let done_n, total_n = task.step_counts();
    let prog = task.progress();
    let ring_color = if task.status == TaskStatus.Cancelled { p.muted } else if done { p.green } else { ring_tone_color(task.ring_tone, p) };
    let ring_status = if task.status == TaskStatus.Cancelled { TaskStatus.Cancelled } else if done { TaskStatus.Done } else { task.status };
    let wait_bg = if p.dark { kgpui::hsla(25.0 / 360.0, 1.0, 0.49, 0.145) } else { kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.16) };

    var col = kui_ui::div(ui).w_full().p(14.0).pb(18.0).flex_col().gap(20.0)
        .child(kui_ui::text_el(ui, task.goal).text_size(13.0).line_height(20.0).text_color(p.text));

    // Needs you decision card
    if !done && task.asks.len > 0 {
        let first_ask = task.asks[0];
        let ask_count = task.asks.len;
        var waiting_lbl: u8[..48] = [];
        if ask_count == 1 {
            waiting_lbl.append(kui::tr(ui, "1 decision waiting", "1 项待决定"));
        } else {
            format(waiting_lbl, ask_count, " ", kui::tr(ui, "decisions waiting", "项待决定"));
        }
        let is_approval = first_ask.kind == TaskAskKind.Approval;
        let cta = if is_approval {
            kui_ui::div(ui)
                .id_u64(key(base, "panel-approve-btn"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Approve", "批准"))
                .tab_index(0)
                .h(28.0).px_pad(9.0).rounded(7.0).bg(p.primary)
                .flex_none().flex_row().items_center().gap(5.0).cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.on_primary))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
        } else {
            kui_ui::div(ui)
                .id_u64(key(base, "panel-decide-btn"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Decide", "去决定"))
                .tab_index(0)
                .h(28.0).px_pad(10.0).rounded(7.0).bg(p.primary)
                .flex_none().flex_row().items_center().cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Decide", "去决定")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
        };
        col = col.child(
            kui_ui::div(ui).w_full().p(10.0).pr(8.0).rounded(10.0).bg(p.card).border_1().border_color(p.line)
                .flex_row().items_center().gap(12.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(3.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                                .child(
                                    kui_ui::div(ui).px_pad(6.0).h(18.0).rounded(4.0).bg(wait_bg).flex_none().flex_row().items_center()
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待你确认")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap())
                                )
                                .child(kui_ui::text_el(ui, waiting_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        )
                        .child(kui_ui::text_el(ui, first_ask.question).text_size(13.0).line_height(19.0).text_color(p.ink))
                )
                .child(cta)
        );
    }

    // Properties
    var status_label: u8[..96] = [];
    if task.status == TaskStatus.Cancelled {
        status_label.append(kui::tr(ui, "Cancelled", "已取消"));
    } else if task.has_done_label {
        status_label.append(kui::tr(ui, "Done", "已完成"));
        status_label.append(" · ");
        status_label.append(task.done_label);
    } else if task.status == TaskStatus.Paused {
        status_label.append(kui::tr(ui, "Paused", "已暂停"));
    } else {
        status_label.append(task.status_text);
    }

    var status_val = kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0)
        .child(task_pie_ring(ui, prog, 14.0, ring_color, ring_status))
        .child(kui_ui::text_el(ui, status_label).text_size(13.0).text_color(p.ink).truncate());
    if total_n > 0 {
        var frac_s: u8[..24] = [];
        format(frac_s, done_n, " / ", total_n);
        status_val = status_val.child(kui_ui::text_el(ui, frac_s).text_size(13.0).text_color(p.faint).whitespace_nowrap());
    }

    var props = kui_ui::div(ui).w_full().flex_col().gap(2.0)
        .child(
            kui_ui::div(ui).w_full().min_h(28.0).flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Status", "状态")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                .child(status_val)
        )
        .child(
            kui_ui::div(ui).w_full().min_h(28.0).flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Project", "项目")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, task.project).flex_1().min_w_0().text_size(13.0).text_color(p.ink).truncate())
        )
        .child(
            kui_ui::div(ui).w_full().min_h(28.0).flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Started", "开始于")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, task.started).flex_1().min_w_0().text_size(13.0).text_color(p.ink).truncate())
        );

    if task.has_agent {
        props = props.child(
            kui_ui::div(ui).w_full().min_h(28.0).flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Agent", "代理")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0)
                        .child(kui::agent_avatar(ui, task.agent, 18.0, p.purple, !done && task.status == TaskStatus.Running))
                        .child(kui_ui::text_el(ui, task.agent).text_size(13.0).text_color(p.ink).truncate())
                )
        );
    }

    if task.apps.len > 0 {
        var apps_row = kui_ui::div(ui).flex_row().items_center().gap(5.0);
        for app in task.apps {
            apps_row = apps_row.child(kui::pro_app_tile(ui, app, 18.0));
        }
        props = props.child(
            kui_ui::div(ui).w_full().min_h(28.0).flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Apps", "连接应用")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                .child(apps_row)
        );
    }
    col = col.child(props);

    // Steps section
    if task.steps.len > 0 {
        var first_undone: i64 = -1;
        for si in 0..task.steps.len {
            if !task.steps[si].done { first_undone = si; break; }
        }
        let has_ask = task.needs_count() > 0;
        let tray_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.022) };
        var steps_box = kui_ui::div(ui).w_full().px_pad(10.0).py_pad(6.0).rounded(10.0).bg(tray_bg).flex_col();

        for si in 0..task.steps.len {
            let st_item = task.steps[si];
            let is_active = si == first_undone && !done;
            let is_you = is_active && has_ask;
            let is_now = is_active && !has_ask;
            let is_last = si + 1 == task.steps.len;

            let mark = if st_item.done {
                kui_ui::div(ui).size(15.0).flex_none().rounded_full().bg(p.blue).flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, kgpui::white()))
            } else if is_you {
                kui_ui::div(ui).size(15.0).flex_none().rounded_full().bg(p.orange.opacity(0.18)).border_1().border_color(p.orange)
            } else if is_now {
                kui_ui::div(ui).size(15.0).flex_none().rounded_full().bg(p.blue.opacity(0.18)).border_1().border_color(p.blue)
            } else {
                kui_ui::div(ui).size(15.0).flex_none().rounded_full().border_1().border_color(p.line_strong)
            };

            var row_el = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(kui_ui::eid_child(key(base, "step"), task.id), si))
                .role(kgpui::Role.CheckBox)
                .aria_label(st_item.label)
                .checked(st_item.done)
                .tab_index(0)
                .relative()
                .w_full()
                .min_h(28.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .cursor_pointer();
            if !is_last {
                row_el = row_el.child(kui_ui::div(ui).absolute().left(7.0).top(21.0).bottom(-7.0).w(1.0).bg(p.line));
            }
            row_el = row_el
                .child(mark)
                .child(kui_ui::text_el(ui, st_item.label).flex_1().min_w_0().truncate().text_size(13.0).text_color(if is_active { p.ink } else { p.muted }));
            if is_you {
                row_el = row_el.child(
                    kui_ui::div(ui).size(18.0).flex_none().rounded(4.0).bg(wait_bg).flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 12.0, p.amber_ink))
                );
            }
            steps_box = steps_box.child(row_el);
        }

        var pct_s: u8[..32] = [];
        let pct_num = round(prog * 100.0) as i64;
        format(pct_s, done_n, "/", total_n, " · ", pct_num, "%");
        col = col.child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Steps", "步骤")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, pct_s).text_size(11.5).text_color(p.faint))
                )
                .child(spring_bar(ui, key(base, "insp-task-prog"), prog, 5.0, 2.5, p.line_soft, ring_color))
                .child(steps_box)
        );
    }

    // What happened so far
    if task.history.len > 0 {
        var hlist = kui_ui::div(ui).w_full().flex_col().gap(4.0);
        for hi in 0..task.history.len {
            hlist = hlist.child(
                kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                    .child(kui_ui::div(ui).mt(8.0).ml(4.0).size(4.0).flex_none().rounded_full().bg(p.faint))
                    .child(kui_ui::text_el(ui, task.history[hi]).flex_1().min_w_0().text_size(13.0).line_height(20.0).text_color(if hi == 0 { p.ink } else { p.text }))
            );
        }
        col = col.child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "What happened so far", "进展记录")).text_size(12.0).font_medium().text_color(p.muted))
                .child(hlist)
        );
    }

    // Artifacts
    if task.artifacts.len > 0 {
        var cnt_s: u8[..16] = [];
        format(cnt_s, task.artifacts.len);
        var chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for ai in 0..task.artifacts.len {
            let aname = task.artifacts[ai];
            let kind = artifact_kind_from_filename(aname);
            chips = chips.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(kui_ui::eid_child(key(base, "art"), task.id), ai))
                    .role(kgpui::Role.Button)
                    .aria_label(aname)
                    .tab_index(0)
                    .h(26.0).pl(7.0).pr(9.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).focus_ring(p.focus)
                    .flex_row().items_center().gap(6.0).cursor_pointer()
                    .child(kui_ui::svg_el(ui, artifact_svg(kind), 12.0, 12.0, artifact_color(kind, p)))
                    .child(kui_ui::text_el(ui, aname).text_size(12.0).text_color(p.ink).whitespace_nowrap())
            );
        }
        col = col.child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Artifacts", "产物")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, cnt_s).text_size(12.0).font_medium().text_color(p.faint))
                )
                .child(chips)
        );
    }

    // Decided
    if task.decided.len > 0 {
        var dbox = kui_ui::div(ui).w_full().px_pad(10.0).py_pad(2.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col();
        for di in 0..task.decided.len {
            let dec = task.decided[di];
            var sub: u8[..96] = [];
            sub.append(dec.answer);
            sub.append(" · ");
            sub.append(dec.at);
            var drow = kui_ui::div(ui).w_full().py_pad(8.0).flex_row().items_center().gap(10.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green))
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col()
                        .child(kui_ui::text_el(ui, dec.question).text_size(13.0).line_height(19.0).text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, sub).text_size(12.0).line_height(16.0).text_color(p.muted).truncate())
                );
            if di > 0 { drow = drow.border_t_1().border_color(p.line_soft); }
            dbox = dbox.child(drow);
        }
        col = col.child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Decided", "已确认决策")).text_size(12.0).font_medium().text_color(p.muted))
                .child(dbox)
        );
    }

    // Background agents drawer + "Show agents" toggle
    let pause_lbl = if task.status == TaskStatus.Paused { kui::tr(ui, "Resume", "继续") } else { kui::tr(ui, "Pause", "暂停") };
    let pause_ic = if task.status == TaskStatus.Paused { kui::ProIcon.Play } else { kui::ProIcon.Pause };

    var drawer_top = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(7.0).min_w_0()
                .child(kui::agent_avatar(ui, "Orchestrator", 20.0, p.purple, !done && task.status == TaskStatus.Running))
                .child(kui_ui::text_el(ui, "Orchestrator + 2 workers").text_size(12.5).font_medium().text_color(p.ink).truncate())
        );
    if !done {
        drawer_top = drawer_top.child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "task-pause-btn"))
                        .role(kgpui::Role.Button).aria_label(pause_lbl).tab_index(0)
                        .h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, pause_ic, 12.0, p.text))
                        .child(kui_ui::text_el(ui, pause_lbl).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "task-cancel-btn"))
                        .role(kgpui::Role.Button).aria_label(kui::tr(ui, "Cancel", "取消任务")).tab_index(0)
                        .h(26.0).px_pad(8.0).rounded(6.0).bg(p.red_soft).hover_bg(p.red.opacity(0.22)).border_1().border_color(p.red.opacity(0.28)).cursor_pointer()
                        .flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.red_ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消任务")).text_size(12.0).font_medium().text_color(p.red_ink).whitespace_nowrap())
                )
        );
    }

    let drawer_card = kui_ui::div(ui).w_full().pb(12.0).child(
        kui_ui::div(ui).w_full().p(10.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(8.0)
            .child(drawer_top)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui::pro_app_tile(ui, "GitHub", 20.0))
                    .child(kui::pro_app_tile(ui, "Linear", 20.0))
                    .child(kui::pro_app_tile(ui, "Slack", 20.0))
            )
    );
    let drawer_amt = kui::pro_phase(ui, key(base, "agents-drawer-fold"), s.show_agents_drawer, 0.24, 0.20);
    var drawer_sec = kui_ui::div(ui).w_full().flex_col();
    if s.show_agents_drawer || drawer_amt > 0.001 {
        drawer_sec = drawer_sec.child(kui::pro_fold(ui, key(base, "agents-drawer-body"), drawer_amt, 94.0, drawer_card));
    }
    drawer_sec = drawer_sec.child(
        kui_ui::div(ui).w_full().flex_row().items_center().justify_end().child(
            kui_ui::div(ui)
                .id_u64(key(base, "show-agents-link"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Show agents", "查看代理"))
                .tab_index(0)
                .h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.chip).cursor_pointer()
                .flex_row().items_center().gap(4.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Show agents", "查看代理")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                .child(kui::pro_icon(ui, if s.show_agents_drawer { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 12.0, p.faint))
        )
    );
    col.child(drawer_sec)
}

fn render_inspector_body(s: const AgentTasksScreen&, ui: kui_ui::Ui&, base: u64, phase: f32, p: kui::ProPalette) -> kui_ui::El, u8[..96], kui::ProIcon {
    var title_buf: u8[..96] = [];
    if s.loading {
        set96(title_buf, kui::tr(ui, "Loading…", "加载中…"));
        return render_loading_inspector(ui, phase, p), title_buf, kui::ProIcon.Tasks;
    }

    let tidx = if s.selected_id.len > 0 { s.find_task_idx(s.selected_id) } else { -1 };
    if tidx < 0 {
        set96(title_buf, kui::tr(ui, "Task", "任务"));
        let empty_el = kui_ui::div(ui).w_full().min_h(240.0).p(24.0).flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Nothing open", "未打开任何任务")).text_size(13.0).text_color(p.faint));
        return empty_el, title_buf, kui::ProIcon.Tasks;
    }

    let task = s.tasks[tidx];
    var wrap = kui_ui::div(ui).w_full().flex_col();

    if s.inspector_tabs.len > 1 {
        let strip_id = key(base, "itab-strip");
        let active_tab_id = kui_ui::eid_index(key(base, "itab-wrap"), s.active_inspector_tab);
        var tab_bar = kui_ui::div(ui)
            .id_u64(strip_id)
            .relative().w_full().px_pad(12.0).py_pad(6.0).border_b_1().border_color(p.line_soft)
            .flex_row().flex_wrap().items_center().gap(4.0)
            .child(kui::pro_pill_indicator(ui, strip_id, active_tab_id, 6.0, p.chip, kgpui::transparent_black(), false));

        for ti in 0..s.inspector_tabs.len {
            let pane = s.inspector_tabs[ti];
            let is_cur = ti == s.active_inspector_tab;
            let lbl: const u8[:] = if pane.is_artifact { pane.name } else { task.title };
            let ic = if pane.is_artifact { kui::ProIcon.PageDoc } else { kui::ProIcon.Tasks };
            var lbl_el = kui_ui::text_el(ui, lbl).max_w(110.0).truncate().text_size(12.0).text_color(if is_cur { p.ink } else { p.muted });
            if is_cur { lbl_el = lbl_el.font_medium(); }

            var pill = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "itab-wrap"), ti))
                .relative().h(26.0).pl(7.0).pr(5.0).rounded(6.0)
                .flex_row().items_center().gap(5.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(key(base, "itab"), ti))
                        .role(kgpui::Role.Tab).selected(is_cur).tab_index(0)
                        .flex_row().items_center().gap(5.0).cursor_pointer()
                        .child(kui::pro_icon(ui, ic, 12.0, p.muted))
                        .child(lbl_el)
                );
            if ti > 0 {
                pill = pill.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(key(base, "itab-x"), ti))
                        .role(kgpui::Role.Button).aria_label("Close tab").tab_index(0)
                        .size(16.0).rounded(4.0).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.faint))
                );
            }
            tab_bar = tab_bar.child(pill);
        }
        wrap = wrap.child(tab_bar);
    }

    let act_idx = if s.active_inspector_tab >= 0 && s.active_inspector_tab < s.inspector_tabs.len { s.active_inspector_tab } else { 0 };
    let active_pane = s.inspector_tabs[act_idx];
    if active_pane.is_artifact {
        set96(title_buf, active_pane.name);
        let vtx_key = (kui_ui::eid_child(kui_ui::eid_hash(task.id), active_pane.name)) as i64;
        let art_body = s.render_artifact_pane(ui, base, active_pane.name, p);
        wrap = wrap.child(kui::pro_view_transition(ui, key(base, "task-insp-vtx"), vtx_key, art_body));
        return wrap, title_buf, kui::ProIcon.PageDoc;
    }

    set96(title_buf, task.title);
    let vtx_key = (kui_ui::eid_hash(task.id)) as i64;
    let detail_body = s.render_task_detail(ui, base, task, p);
    wrap = wrap.child(kui::pro_view_transition(ui, key(base, "task-insp-vtx"), vtx_key, detail_body));
    return wrap, title_buf, kui::ProIcon.Tasks;
}

// --- Frame Input Processing (All interactions run before building frame elements) ---

fn update(s: AgentTasksScreen&, ui: kui_ui::Ui&, base: u64) {
    s.events.clear();
    if !s.editor_init {
        s.editor_init = true;
        s.new_editor = kui::Editor {
            id: key(base, "new-editor"),
            mode: kui::InputMode.InlineSingle,
            ..
        };
    }

    // Track composer focus and process real text input / Enter / Escape.
    s.editor_focused = s.new_open && ui.is_focused(s.new_editor.id);
    if s.new_open && s.editor_focused {
        let ed_ev = s.new_editor.edit_input(ui);
        match ed_ev {
            Submitted => {
                if s.create_task(s.new_editor.value, s.new_project) {
                    s.new_editor.set_text("");
                }
            },
            Cancelled => {
                s.new_open = false;
                s.project_menu_open = false;
                ui.clear_focus();
                s.editor_focused = false;
            },
            _ => {},
        }
    }

    // Screen-level keyboard shortcuts when composer is not focused.
    s.handle_keys(ui);

    // Header tabs & grouping
    if ui.was_clicked(key(base, "tab-active")) { s.set_tab(TaskTab.Active); }
    if ui.was_clicked(key(base, "tab-done")) { s.set_tab(TaskTab.Done); }
    if ui.was_clicked(key(base, "grp-by-project")) { s.set_group_by(TaskGroupBy.Project); }
    if ui.was_clicked(key(base, "grp-by-status")) { s.set_group_by(TaskGroupBy.Status); }
    if ui.was_clicked(key(base, "head-new-task")) {
        s.new_open = !s.new_open;
        s.project_menu_open = false;
        if s.new_open { ui.set_focus(s.new_editor.id, false); }
    }
    if ui.was_clicked(key(base, "empty-new-cta")) {
        s.new_open = true;
        s.project_menu_open = false;
        ui.set_focus(s.new_editor.id, false);
    }

    // New-task composer controls
    if s.new_open {
        if ui.was_clicked(key(base, "new-project-btn")) {
            s.project_menu_open = !s.project_menu_open;
        }
        if ui.was_clicked(key(base, "new-create-btn")) {
            if s.create_task(s.new_editor.value, s.new_project) {
                s.new_editor.set_text("");
            }
        }
        if s.project_menu_open {
            for pi in 0..s.projects.len {
                if ui.was_clicked(kui_ui::eid_index(key(base, "proj-opt"), pi)) {
                    s.new_project = s.projects[pi];
                    s.project_menu_open = false;
                }
            }
        }
    }

    // Group header fold toggles
    let groups = s.visible_groups();
    for gi in 0..groups.len {
        if ui.was_clicked(kui_ui::eid_child(key(base, "ghead"), groups[gi].name)) {
            s.kb_nav = false;
            s.toggle_group(groups[gi].name);
        }
    }

    // Task row & "Needs you" clicks (badge stops propagation to row)
    for i in 0..s.tasks.len {
        let tid = s.tasks[i].id;
        let needs_hit = ui.was_clicked(kui_ui::eid_child(key(base, "needs"), tid));
        if needs_hit && s.tasks[i].asks.len > 0 {
            let aid = s.tasks[i].asks[0].id;
            s.emit(AgentTasksEventKind.OpenInbox, tid, "", aid);
            s.emit(AgentTasksEventKind.Navigate, "", "Inbox");
        } else if ui.was_clicked(kui_ui::eid_child(key(base, "row"), tid)) {
            s.kb_nav = false;
            s.select_task(tid);
        }
    }

    // Mobile sheet dismissal
    if ui.was_clicked(key(base, "close-mobile-sheet")) || ui.was_clicked(key(base, "mobile-task-scrim")) {
        s.mobile_sheet_open = false;
    }

    // Inspector interactions
    let sel_idx = if s.selected_id.len > 0 { s.find_task_idx(s.selected_id) } else { -1 };
    if sel_idx >= 0 {
        let tid = s.tasks[sel_idx].id;
        if ui.was_clicked(key(base, "art-back-task")) {
            s.active_inspector_tab = 0;
        }
        for ti in 0..s.inspector_tabs.len {
            if ti > 0 && ui.was_clicked(kui_ui::eid_index(key(base, "itab-x"), ti)) {
                s.close_inspector_tab(ti);
                break;
            }
            if ui.was_clicked(kui_ui::eid_index(key(base, "itab"), ti)) {
                s.active_inspector_tab = ti;
            }
        }
        if ui.was_clicked(key(base, "panel-approve-btn")) {
            s.approve_task(tid);
        }
        if ui.was_clicked(key(base, "panel-decide-btn")) && s.tasks[sel_idx].asks.len > 0 {
            let aid = s.tasks[sel_idx].asks[0].id;
            s.emit(AgentTasksEventKind.OpenInbox, tid, "", aid);
            s.emit(AgentTasksEventKind.Navigate, "", "Inbox");
        }
        for si in 0..s.tasks[sel_idx].steps.len {
            if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(key(base, "step"), tid), si)) {
                s.toggle_step(tid, si);
            }
        }
        for ai in 0..s.tasks[sel_idx].artifacts.len {
            if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(key(base, "art"), tid), ai)) {
                let aname = s.tasks[sel_idx].artifacts[ai];
                s.open_artifact_tab(tid, aname);
            }
        }
        if ui.was_clicked(key(base, "task-pause-btn")) {
            s.pause_or_resume_task(tid);
        }
        if ui.was_clicked(key(base, "task-cancel-btn")) {
            s.cancel_task(tid);
        }
        if ui.was_clicked(key(base, "show-agents-link")) {
            s.show_agents_drawer = !s.show_agents_drawer;
            s.emit(AgentTasksEventKind.Navigate, "", "Agent Orchestration");
        }
    }
}

fn render_page(s: AgentTasksScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32, p: kui::ProPalette) -> kui_ui::El {
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let elapsed_s = max(0.0, (kui_ui::now_secs() - s.boot_at) as f32);
    let skel_phase: f32 = if reduced { 0.0 } else { elapsed_s * 0.75 };

    var fresh_alpha: f32 = 1.0;
    if s.fresh_task_id.len > 0 {
        let ms = max(0.0, ((kui_ui::now_secs() - s.fresh_task_at) * 1000.0) as f32);
        if !reduced && ms < 420.0 {
            ui.request_animation_frame();
            fresh_alpha = kui::pro_ease(ms / 420.0);
        } else {
            s.fresh_task_id.clear();
            fresh_alpha = 1.0;
        }
    }
    if s.loading && !reduced {
        ui.request_animation_frame();
    }

    s.measured_width = page_w;
    let narrow = page_w < 560.0;
    let tiny = page_w < 400.0;
    let panel_open = !s.standalone && s.shell.panel_open && ui.viewport_w >= 860.0;
    let active_n = s.active_task_count();

    let tab_strip_id = key(base, "task-tab-strip");
    let tab_active_id = key(base, "tab-active");
    let tab_done_id = key(base, "tab-done");
    let tab_sel_id = if s.tab == TaskTab.Active { tab_active_id } else { tab_done_id };

    let grp_strip_id = key(base, "grp-by-strip");
    let grp_proj_id = key(base, "grp-by-project");
    let grp_stat_id = key(base, "grp-by-status");
    let grp_sel_id = if s.group_by == TaskGroupBy.Project { grp_proj_id } else { grp_stat_id };

    var title_row = kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Tasks", "任务")).text_size(13.0).font_medium().text_color(p.ink));
    if !s.loading {
        var nbuf: u8[..16] = [];
        format(nbuf, active_n);
        title_row = title_row.child(kui_ui::text_el(ui, nbuf).text_size(13.0).text_color(p.faint));
    }

    let tabs_el = kui_ui::div(ui)
        .id_u64(tab_strip_id)
        .relative().flex_none().flex_row().items_center().gap(2.0)
        .child(kui::pro_pill_indicator(ui, tab_strip_id, tab_sel_id, 6.0, p.chip, kgpui::transparent_black(), false))
        .child(
            kui_ui::div(ui)
                .id_u64(tab_active_id).role(kgpui::Role.Tab).aria_label(kui::tr(ui, "Active", "进行中")).selected(s.tab == TaskTab.Active).tab_index(0)
                .relative().h(28.0).px_pad(8.0).rounded(6.0)
                .when(s.tab != TaskTab.Active) { it.hover_bg(p.hover) }
                .focus_ring(p.focus).flex_row().items_center().cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Active", "进行中")).text_size(13.0).text_color(if s.tab == TaskTab.Active { p.ink } else { p.muted }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(tab_done_id).role(kgpui::Role.Tab).aria_label(kui::tr(ui, "Done", "已完成")).selected(s.tab == TaskTab.Done).tab_index(0)
                .relative().h(28.0).px_pad(8.0).rounded(6.0)
                .when(s.tab != TaskTab.Done) { it.hover_bg(p.hover) }
                .focus_ring(p.focus).flex_row().items_center().cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Done", "已完成")).text_size(13.0).text_color(if s.tab == TaskTab.Done { p.ink } else { p.muted }).whitespace_nowrap())
        );

    var right_controls = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
    if !tiny {
        var gp_lbl = kui_ui::text_el(ui, kui::tr(ui, "Project", "按项目")).text_size(12.0).text_color(if s.group_by == TaskGroupBy.Project { p.ink } else { p.muted }).whitespace_nowrap();
        if s.group_by == TaskGroupBy.Project { gp_lbl = gp_lbl.font_medium(); }
        var gs_lbl = kui_ui::text_el(ui, kui::tr(ui, "Status", "按状态")).text_size(12.0).text_color(if s.group_by == TaskGroupBy.Status { p.ink } else { p.muted }).whitespace_nowrap();
        if s.group_by == TaskGroupBy.Status { gs_lbl = gs_lbl.font_medium(); }

        right_controls = right_controls.child(
            kui_ui::div(ui)
                .id_u64(grp_strip_id)
                .relative().h(28.0).p(2.0).rounded(7.0).bg(p.chip)
                .flex_row().items_center().gap(2.0)
                .child(kui::pro_pill_indicator(ui, grp_strip_id, grp_sel_id, 5.0, p.card, p.line, true))
                .child(
                    kui_ui::div(ui)
                        .id_u64(grp_proj_id).role(kgpui::Role.Tab).aria_label(kui::tr(ui, "Project", "按项目")).selected(s.group_by == TaskGroupBy.Project).tab_index(0)
                        .relative().h(24.0).px_pad(8.0).rounded(5.0)
                        .when(s.group_by != TaskGroupBy.Project) { it.hover_bg(p.hover) }
                        .focus_ring(p.focus).flex_row().items_center().cursor_pointer()
                        .child(gp_lbl)
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(grp_stat_id).role(kgpui::Role.Tab).aria_label(kui::tr(ui, "Status", "按状态")).selected(s.group_by == TaskGroupBy.Status).tab_index(0)
                        .relative().h(24.0).px_pad(8.0).rounded(5.0)
                        .when(s.group_by != TaskGroupBy.Status) { it.hover_bg(p.hover) }
                        .focus_ring(p.focus).flex_row().items_center().cursor_pointer()
                        .child(gs_lbl)
                )
        );
    }

    var new_btn = kui_ui::div(ui)
        .id_u64(key(base, "head-new-task"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "New task", "新建任务"))
        .tab_index(0)
        .h(28.0)
        .pl(if tiny { 7.0 } else { 8.0 })
        .pr(if tiny { 7.0 } else { 10.0 })
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted));
    if !tiny {
        new_btn = new_btn.child(kui_ui::text_el(ui, kui::tr(ui, "New task", "新建任务")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    }
    right_controls = right_controls.child(new_btn);

    let panel_toggle_visible = !s.standalone && ui.viewport_w >= 860.0 && !s.shell.panel_open;
    let header = kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .pl(if !s.standalone && ui.viewport_w < 680.0 { 44.0 } else { 20.0 })
        .pr(if panel_toggle_visible { 48.0 } else { 12.0 })
        .border_b_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(if narrow { 8.0 } else { 12.0 })
        .child(title_row)
        .child(tabs_el)
        .child(kui_ui::div(ui).flex_1().min_w_0())
        .child(right_controls);

    // Composer fold
    let comp_amt = kui::pro_phase(ui, key(base, "new-task-fold"), s.new_open, 0.24, 0.20);
    var has_composer = false;
    var comp_wrap = kui_ui::div(ui);
    if s.new_open || comp_amt > 0.001 {
        has_composer = true;
        let comp_el = kui_ui::div(ui).w_full().pb(2.0).flex_col().child(s.render_new_composer(ui, base, p));
        comp_wrap = kui::pro_fold(ui, key(base, "new-task-fold-body"), comp_amt, 58.0, comp_el);
    }

    // Body scroll area
    var body_scroll = kui_ui::div(ui)
        .id_u64(key(base, "scroll"))
        .flex_1()
        .min_h_0()
        .w_full()
        .overflow_y_scroll()
        .flex_col();

    if s.loading {
        body_scroll = body_scroll.child(render_loading_list(ui, skel_phase, p));
    } else {
        let groups = s.visible_groups();
        let tab_k: i64 = if s.tab == TaskTab.Active { 1 } else { 2 };
        let grp_k: i64 = if s.group_by == TaskGroupBy.Project { 10 } else { 20 };
        let emp_k: i64 = if groups.len == 0 { 100 } else { 0 };
        let vtx_key = tab_k + grp_k + emp_k;

        if groups.len == 0 {
            var empty_card = kui_ui::div(ui).w_full().flex_1().p(28.0).flex_col().items_center().justify_center().gap(10.0)
                .child(
                    kui_ui::div(ui).size(40.0).rounded(10.0).bg(p.chip).flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, if s.tab == TaskTab.Active { kui::ProIcon.Tasks } else { kui::ProIcon.Check }, 18.0, p.muted))
                )
                .child(kui_ui::text_el(ui, if s.tab == TaskTab.Active { kui::tr(ui, "No active tasks", "暂无进行中的任务") } else { kui::tr(ui, "Nothing done yet", "尚无已完成任务") }).text_size(14.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, if s.tab == TaskTab.Active {
                    kui::tr(ui, "Describe what you want built or checked and the orchestrator will break it into steps.", "描述你希望构建或核查的目标，协调器会自动拆分为可执行步骤。")
                } else {
                    kui::tr(ui, "Completed tasks and their artifacts will appear here once finished.", "已完成的任务及其产物会在完成后归档于此。")
                }).max_w(320.0).text_size(12.5).line_height(18.0).text_color(p.muted).text_center());
            if s.tab == TaskTab.Active {
                empty_card = empty_card.child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "empty-new-cta"))
                        .role(kgpui::Role.Button).aria_label(kui::tr(ui, "New task", "新建任务")).tab_index(0)
                        .mt(4.0).h(32.0).px_pad(12.0).rounded(7.0).bg(p.primary).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "New task", "新建任务")).text_size(13.0).font_medium().text_color(p.on_primary).whitespace_nowrap())
                );
            }
            body_scroll = body_scroll.items_center().justify_center().child(
                kui::pro_view_transition(ui, key(base, "tasks-view-vtx"), vtx_key, empty_card)
            );
        } else {
            var tree = kui_ui::div(ui).w_full().p(8.0).pb(24.0).flex_col().gap(12.0);
            for g in groups {
                let folded = s.is_group_folded(g.name);
                let count = g.task_idxs.len;
                let grp_focused = s.kb_nav && s.has_tree_cursor && s.tree_cursor.is_group && s.tree_cursor.key == g.name;
                let grp_icon = if s.group_by == TaskGroupBy.Project { kui::ProIcon.Folder } else { kui::ProIcon.Tasks };
                let disp_name = localized_group_label(ui, g.name);
                var cnt_s: u8[..16] = [];
                format(cnt_s, count);

                var ghead = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(key(base, "ghead"), g.name))
                    .role(kgpui::Role.Button)
                    .aria_label(disp_name)
                    .expanded(!folded)
                    .tab_index(0)
                    .w_full()
                    .h(32.0)
                    .pl(8.0)
                    .pr(12.0)
                    .rounded(8.0)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::div(ui).w(16.0).flex_none().flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, if folded { kui::ProIcon.ChevronRight } else { kui::ProIcon.ChevronDown }, 14.0, p.faint))
                    )
                    .child(kui::pro_icon(ui, grp_icon, 14.0, p.text))
                    .child(kui_ui::text_el(ui, disp_name).text_size(13.0).font_medium().text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, cnt_s).text_size(12.0).text_color(p.faint));
                if grp_focused { ghead = ghead.border_1().border_color(p.focus); }

                var grp_el = kui_ui::div(ui).w_full().flex_col().child(ghead);
                let fold_amt = kui::pro_phase(ui, kui_ui::eid_child(key(base, "gfold"), g.name), !folded, 0.24, 0.20);
                if !folded || fold_amt > 0.001 {
                    var rows = kui_ui::div(ui).w_full().flex_col();
                    for tidx in g.task_idxs {
                        if tidx >= 0 && tidx < s.tasks.len {
                            let is_fresh = s.fresh_task_id.len > 0 && s.tasks[tidx].id == s.fresh_task_id;
                            rows = rows.child(s.render_task_row(ui, base, s.tasks[tidx], narrow, is_fresh, fresh_alpha, p));
                        }
                    }
                    let est_h: f32 = count * (if narrow { 52.0 } else { 40.0 });
                    grp_el = grp_el.child(kui::pro_fold(ui, kui_ui::eid_child(key(base, "gfold-body"), g.name), fold_amt, est_h, rows));
                }
                tree = tree.child(grp_el);
            }
            body_scroll = body_scroll.child(
                kui::pro_view_transition(ui, key(base, "tasks-view-vtx"), vtx_key, tree)
            );
        }
    }

    var page = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden()
        .child(header);
    if has_composer {
        page = page.child(comp_wrap);
    }
    page = page.child(body_scroll);

    // Responsive mobile / standalone inspector slide-over sheet
    if s.standalone || ui.viewport_w < 860.0 || narrow {
        let sheet_amt = kui::pro_phase(ui, key(base, "mobile-sheet-pres"), s.mobile_sheet_open, 0.22, 0.16);
        if s.mobile_sheet_open || sheet_amt > 0.001 {
            let insp_body, insp_title, insp_icon = s.render_inspector_body(ui, base, skel_phase, p);
            let base_alpha: f32 = if p.dark { 0.50 } else { 0.22 };
            let close_btn = kui_ui::div(ui)
                .id_u64(key(base, "close-mobile-sheet"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Close task", "关闭任务面板"))
                .tab_index(0)
                .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 15.0, p.muted));

            let sheet_card = kui_ui::div(ui)
                .id_u64(key(base, "mobile-sheet-card"))
                .mr(-28.0 * (1.0 - sheet_amt))
                .opacity(sheet_amt)
                .w(min(330.0, ui.viewport_w * 0.92))
                .h_full()
                .bg(p.panel)
                .border_l_1()
                .border_color(p.line_strong)
                .flex_col()
                .child(
                    kui_ui::div(ui).w_full().h(44.0).px_pad(12.0).border_b_1().border_color(p.line)
                        .flex_none().flex_row().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(7.0).bg(p.chip).min_w_0()
                                .flex_row().items_center().gap(6.0)
                                .child(kui::pro_icon(ui, insp_icon, 13.0, p.muted))
                                .child(kui_ui::text_el(ui, insp_title).text_size(12.5).font_medium().text_color(p.ink).truncate())
                        )
                        .child(close_btn)
                )
                .child(
                    kui_ui::div(ui).id_u64(key(base, "mobile-sheet-scroll")).flex_1().min_h_0().w_full().overflow_y_scroll().child(insp_body)
                );

            var scrim_el = kui_ui::div(ui)
                .absolute().overlay().z_index(25).inset_0()
                .bg(kgpui::hsla(0.0, 0.0, 0.0, base_alpha * sheet_amt))
                .flex_row().justify_end()
                .child(sheet_card);
            if s.mobile_sheet_open { scrim_el = scrim_el.id_u64(key(base, "mobile-task-scrim")); }
            page = page.child(scrim_el);
        }
    }
    page
}

fn render(s: AgentTasksScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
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
    let insp_w = s.shell.page_panel_width(ui, shell_base);
    if was_open && !s.shell.panel_open {
        s.mobile_sheet_open = false;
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
        let insp_body, insp_title, insp_icon = s.render_inspector_body(ui, base, skel_phase, p);
        panel = s.shell.inspector_panel(ui, shell_base, insp_title, insp_icon, insp_body);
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
    let ws_name: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Fieldwork" };
    let root = s.shell.app_shell_page(
        ui, page, true, shell_base, ws_name, "Alex Morgan", "alex@fieldwork.co",
        items, groups, panel.idx, insp_w,
    );
    let nav = s.shell.active_nav;
    if nav != prev_nav || ui.was_clicked(kui_ui::eid_index(shell_base, 100 + nav)) {
        let names: const u8[:][9] = [
            "Thread", "Inbox", "Tasks", "Memory",
            "Schedules", "Activity", "Usage", "Permissions", "Settings",
        ];
        if nav >= 0 && nav < names.len {
            s.emit(AgentTasksEventKind.Navigate, "", names[nav]);
        }
    }
    root
}

var previews: AgentTasksScreen[24] = [AgentTasksScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-tasks:preview") {
        s = new("agent-tasks");
    }
    s.render(ui)
}
