// AgentTasks — Project-grouped agent task list with progress rings, decision badges,
// and synchronized multi-tab task & artifact inspector inside AppShell.
// Faithful pure-K source-to-source port of KUI registry/src/components/agent_tasks.rs.

namespace kui_agent_tasks;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

let FILE_DOC_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
let FILE_SHEET_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
let FILE_CODE_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.5\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
let FILE_FOLDER_SVG: const u8[:] = "<path d=\"M1.4 3.1c0-.72.58-1.3 1.3-1.3h1.72c.38 0 .73.19.94.5l.6.9h3.34c.72 0 1.3.58 1.3 1.3V6H1.4Z\" fill=\"currentColor\"></path><path d=\"M1 6.95C.86 6.3 1.36 5.7 2.02 5.7h7.96c.66 0 1.16.6 1.02 1.25l-.5 2.4a1.3 1.3 0 0 1-1.27 1.05H2.77A1.3 1.3 0 0 1 1.5 9.35Z\" fill=\"currentColor\" opacity=\"0.45\"></path>";
let FILE_IMAGE_SVG: const u8[:] = "<rect x=\"1.5\" y=\"2\" width=\"9\" height=\"8\" rx=\"1.3\" fill=\"currentColor\" opacity=\"0.45\"></rect><circle cx=\"4.3\" cy=\"4.7\" r=\"1\" fill=\"currentColor\"></circle><path d=\"M2.2 9.2l2.6-2.7 1.9 1.8 1.4-1.3 1.7 2.2Z\" fill=\"currentColor\"></path>";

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

fn artifact_kind_from_name(name: const u8[:]) -> TaskArtifactKind {
    let n = name.len;
    if n >= 4 && name[n - 4] == '.' && name[n - 3] == 'c' && name[n - 2] == 's' && name[n - 1] == 'v' {
        return TaskArtifactKind.Sheet;
    }
    if n >= 5 && name[n - 5] == '.' && name[n - 4] == 'j' && name[n - 3] == 's' && name[n - 2] == 'o' && name[n - 1] == 'n' {
        return TaskArtifactKind.Code;
    }
    if n >= 3 && name[n - 3] == '.' && name[n - 2] == 't' && name[n - 1] == 's' {
        return TaskArtifactKind.Code;
    }
    if n >= 4 && name[n - 4] == '.' && name[n - 3] == 's' && name[n - 2] == 'q' && name[n - 1] == 'l' {
        return TaskArtifactKind.Code;
    }
    if n >= 4 && name[n - 4] == '.' && name[n - 3] == 'p' && name[n - 2] == 'n' && name[n - 1] == 'g' {
        return TaskArtifactKind.Image;
    }
    var has_dot = false;
    for i in 0..n {
        if name[i] == '.' { has_dot = true; }
    }
    if !has_dot {
        return TaskArtifactKind.Folder;
    }
    TaskArtifactKind.Doc
}

fn artifact_kind_color(kind: TaskArtifactKind, p: kui::ProPalette) -> kgpui::Hsla {
    match kind {
        Doc => p.blue,
        Sheet => p.green,
        Code => p.orange,
        Folder => p.amber,
        Image => p.pink,
    }
}

fn artifact_kind_svg(kind: TaskArtifactKind) -> const u8[:] {
    match kind {
        Doc => FILE_DOC_SVG,
        Sheet => FILE_SHEET_SVG,
        Code => FILE_CODE_SVG,
        Folder => FILE_FOLDER_SVG,
        Image => FILE_IMAGE_SVG,
    }
}

struct TaskStep {
    label: const u8[:],
    done: bool,
}

struct TaskAsk {
    id: const u8[:],
    question: const u8[:],
    kind: TaskAskKind,
}

struct TaskDecided {
    question: const u8[:],
    answer: const u8[:],
    at: const u8[:],
}

struct AgentTask {
    id: const u8[:],
    title: const u8[:],
    project: const u8[:],
    project_idx: i64, // 0=Northwind, 1=Platform, 2=Evalkit
    status: TaskStatus,
    status_text: const u8[:],
    ring_tone: TaskRingTone,
    step_base: i64,
    step_count: i64,
    step_0: TaskStep,
    step_1: TaskStep,
    step_2: TaskStep,
    step_3: TaskStep,
    step_4: TaskStep,
    art_count: i64,
    art_0: const u8[:],
    art_1: const u8[:],
    art_2: const u8[:],
    art_3: const u8[:],
    has_ask: bool,
    ask: TaskAsk,
    updated_label: const u8[:],
    has_done_label: bool,
    done_label: const u8[:],
    goal: const u8[:],
    started: const u8[:],
    hist_count: i64,
    hist_0: const u8[:],
    hist_1: const u8[:],
    hist_2: const u8[:],
    has_decided: bool,
    decided: TaskDecided,
    has_agent: bool,
    agent: const u8[:],
}

fn project_name(idx: i64) -> const u8[:] {
    match idx {
        0 => "Northwind",
        1 => "Platform",
        _ => "Evalkit",
    }
}

fn draft_preset_title(idx: i64) -> const u8[:] {
    match idx {
        0 => "Audit webhook retry backoff for Northwind",
        1 => "Verify Postgres connection pool limits",
        _ => "Draft Q4 latency benchmark summary",
    }
}

fn sample_task(idx: i64, custom_proj: i64, custom_preset: i64) -> AgentTask {
    let empty_step = TaskStep { label: "", done: false };
    let empty_ask = TaskAsk { id: "", question: "", kind: TaskAskKind.Decision };
    let empty_dec = TaskDecided { question: "", answer: "", at: "" };
    match idx {
        0 => AgentTask {
            id: "ingest",
            title: "Ingest pipeline",
            project: "Northwind",
            project_idx: 0,
            status: TaskStatus.Running,
            status_text: "Picking a queue",
            ring_tone: TaskRingTone.Amber,
            step_base: 0,
            step_count: 4,
            step_0: TaskStep { label: "Draft the event schema", done: true },
            step_1: TaskStep { label: "Load test at 20k a minute", done: true },
            step_2: TaskStep { label: "Pick a queue", done: false },
            step_3: TaskStep { label: "Deploy to staging", done: false },
            step_4: empty_step,
            art_count: 4,
            art_0: "ingest-design.md",
            art_1: "load-test-results.csv",
            art_2: "event-schema.json",
            art_3: "staging",
            has_ask: true,
            ask: TaskAsk { id: "ingest-queue", question: "Which queue should the ingest service use?", kind: TaskAskKind.Decision },
            updated_label: "4m",
            has_done_label: false,
            done_label: "",
            goal: "Take in Northwind's order events and keep a day of them to replay after a bad deploy.",
            started: "Mon, Nov 3",
            hist_count: 3,
            hist_0: "Asked you which queue to use",
            hist_1: "Load test passed at 20k events a minute",
            hist_2: "Wrote the design doc and the event schema",
            has_decided: true,
            decided: TaskDecided { question: "Which format for the events?", answer: "JSON with a version field", at: "3 days ago" },
            has_agent: false,
            agent: "",
        },
        1 => AgentTask {
            id: "dashboard",
            title: "Client dashboard",
            project: "Northwind",
            project_idx: 0,
            status: TaskStatus.Running,
            status_text: "Choosing an empty state",
            ring_tone: TaskRingTone.Amber,
            step_base: 4,
            step_count: 3,
            step_0: TaskStep { label: "Map metrics and query latency", done: true },
            step_1: TaskStep { label: "Choose the first-run empty state", done: false },
            step_2: TaskStep { label: "Wire live customer filters", done: false },
            step_3: empty_step,
            step_4: empty_step,
            art_count: 3,
            art_0: "dashboard-spec.md",
            art_1: "empty-states.png",
            art_2: "metrics-query.sql",
            art_3: "",
            has_ask: true,
            ask: TaskAsk { id: "dash-empty", question: "Which empty state layout fits first-time workspaces?", kind: TaskAskKind.Pick },
            updated_label: "18m",
            has_done_label: false,
            done_label: "",
            goal: "Give Northwind account leads a single live dashboard for throughput, errors, and SLA drift.",
            started: "Mon, Nov 3",
            hist_count: 2,
            hist_0: "Prepared three wireframe candidates for the empty state",
            hist_1: "Verified query p95 under 45 ms on staging replica",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: false,
            agent: "",
        },
        2 => AgentTask {
            id: "weekly",
            title: "Weekly update",
            project: "Northwind",
            project_idx: 0,
            status: TaskStatus.Running,
            status_text: "Ready to send",
            ring_tone: TaskRingTone.Teal,
            step_base: 7,
            step_count: 3,
            step_0: TaskStep { label: "Collect shipped PRs and incident notes", done: true },
            step_1: TaskStep { label: "Draft executive summary", done: true },
            step_2: TaskStep { label: "Send to Northwind stakeholders", done: false },
            step_3: empty_step,
            step_4: empty_step,
            art_count: 1,
            art_0: "weekly-update-nov.md",
            art_1: "",
            art_2: "",
            art_3: "",
            has_ask: true,
            ask: TaskAsk { id: "weekly-send", question: "Send the Northwind weekly update to 14 stakeholders?", kind: TaskAskKind.Approval },
            updated_label: "42m",
            has_done_label: false,
            done_label: "",
            goal: "Compile Friday's Northwind delivery recap from merged changes and support metrics.",
            started: "Tue, Nov 4",
            hist_count: 2,
            hist_0: "Drafted weekly-update-nov.md and staged recipient list",
            hist_1: "Pulled 11 merged PRs and 0 Sev-1 incidents",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: false,
            agent: "",
        },
        3 => AgentTask {
            id: "onboarding",
            title: "Onboarding emails",
            project: "Northwind",
            project_idx: 0,
            status: TaskStatus.Running,
            status_text: "Writing the draft",
            ring_tone: TaskRingTone.Teal,
            step_base: 10,
            step_count: 3,
            step_0: TaskStep { label: "Audit activation drop-off funnel", done: true },
            step_1: TaskStep { label: "Write 3-part onboarding sequence", done: false },
            step_2: TaskStep { label: "Configure transactional triggers", done: false },
            step_3: empty_step,
            step_4: empty_step,
            art_count: 1,
            art_0: "onboarding-sequence.md",
            art_1: "",
            art_2: "",
            art_3: "",
            has_ask: false,
            ask: empty_ask,
            updated_label: "12m",
            has_done_label: false,
            done_label: "",
            goal: "Shorten time-to-first-pipeline for new Northwind workspaces with targeted walkthrough emails.",
            started: "Tue, Nov 4",
            hist_count: 2,
            hist_0: "Writing email 2 of 3 around webhook verification",
            hist_1: "Identified API key setup as primary day-1 stall point",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: false,
            agent: "",
        },
        4 => AgentTask {
            id: "webhooks",
            title: "Billing webhooks",
            project: "Platform",
            project_idx: 1,
            status: TaskStatus.Running,
            status_text: "Deploying to staging",
            ring_tone: TaskRingTone.Teal,
            step_base: 13,
            step_count: 4,
            step_0: TaskStep { label: "Add idempotency key store", done: true },
            step_1: TaskStep { label: "Replay Stripe invoice fixtures", done: true },
            step_2: TaskStep { label: "Verify signature rotation", done: true },
            step_3: TaskStep { label: "Deploy to staging", done: false },
            step_4: empty_step,
            art_count: 2,
            art_0: "webhook-retry.ts",
            art_1: "stripe-events.json",
            art_2: "",
            art_3: "",
            has_ask: false,
            ask: empty_ask,
            updated_label: "6m",
            has_done_label: false,
            done_label: "",
            goal: "Guarantee exactly-once invoice webhook handling across retries and secret rotations.",
            started: "Mon, Nov 3",
            hist_count: 2,
            hist_0: "Rolling out billing-webhooks build #418 to staging",
            hist_1: "Passed 240 duplicate-delivery replay checks",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: false,
            agent: "",
        },
        5 => AgentTask {
            id: "migration",
            title: "API migration",
            project: "Platform",
            project_idx: 1,
            status: TaskStatus.Running,
            status_text: "Deciding the v1 end date",
            ring_tone: TaskRingTone.Amber,
            step_base: 17,
            step_count: 4,
            step_0: TaskStep { label: "Inventory remaining v1 callers", done: true },
            step_1: TaskStep { label: "Move internal services to v2", done: true },
            step_2: TaskStep { label: "Pick the v1 sunset date", done: false },
            step_3: TaskStep { label: "Send deprecation notice", done: false },
            step_4: empty_step,
            art_count: 2,
            art_0: "v1-caller-audit.csv",
            art_1: "deprecation-notice.md",
            art_2: "",
            art_3: "",
            has_ask: true,
            ask: TaskAsk { id: "v1-sunset", question: "When should we sunset the legacy v1 endpoints?", kind: TaskAskKind.Decision },
            updated_label: "3h",
            has_done_label: false,
            done_label: "",
            goal: "Migrate internal and partner traffic off v1 REST routes onto typed v2 endpoints.",
            started: "Fri, Oct 31",
            hist_count: 2,
            hist_0: "Asked you to choose between 30-day and 60-day sunset windows",
            hist_1: "Moved all 6 internal workers onto v2",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: false,
            agent: "",
        },
        6 => AgentTask {
            id: "triage",
            title: "Support triage",
            project: "Platform",
            project_idx: 1,
            status: TaskStatus.Running,
            status_text: "Rolling out to all queues",
            ring_tone: TaskRingTone.Teal,
            step_base: 21,
            step_count: 3,
            step_0: TaskStep { label: "Backtest classifier on 500 tickets", done: true },
            step_1: TaskStep { label: "Enable shadow tagging in Slack", done: true },
            step_2: TaskStep { label: "Roll out live routing to all queues", done: false },
            step_3: empty_step,
            step_4: empty_step,
            art_count: 2,
            art_0: "triage-rules.json",
            art_1: "queue-routing.md",
            art_2: "",
            art_3: "",
            has_ask: false,
            ask: empty_ask,
            updated_label: "25m",
            has_done_label: false,
            done_label: "",
            goal: "Auto-classify incoming billing, auth, and SDK tickets with 96%+ precision.",
            started: "Mon, Nov 3",
            hist_count: 2,
            hist_0: "Enabled live routing on enterprise and billing queues",
            hist_1: "Shadow run hit 97.4% agreement with human leads",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: false,
            agent: "",
        },
        7 => AgentTask {
            id: "launch",
            title: "Launch post",
            project: "Evalkit",
            project_idx: 2,
            status: TaskStatus.Running,
            status_text: "Picking the tone",
            ring_tone: TaskRingTone.Orange,
            step_base: 24,
            step_count: 4,
            step_0: TaskStep { label: "Gather benchmark charts and snippets", done: true },
            step_1: TaskStep { label: "Pick the opening angle", done: false },
            step_2: TaskStep { label: "Write full announcement draft", done: false },
            step_3: TaskStep { label: "Prepare changelog and social copy", done: false },
            step_4: empty_step,
            art_count: 2,
            art_0: "launch-draft.md",
            art_1: "eval-chart.png",
            art_2: "",
            art_3: "",
            has_ask: true,
            ask: TaskAsk { id: "launch-tone", question: "Should the launch post lead with benchmark numbers or developer workflow?", kind: TaskAskKind.Decision },
            updated_label: "1h",
            has_done_label: false,
            done_label: "",
            goal: "Write the Evalkit 2.0 release post with reproducible latency and accuracy numbers.",
            started: "Tue, Nov 4",
            hist_count: 2,
            hist_0: "Asked you which opening angle to lead with",
            hist_1: "Exported eval-chart.png from latest suite run",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: false,
            agent: "",
        },
        8 => AgentTask {
            id: "benchmarks",
            title: "Benchmark suite",
            project: "Evalkit",
            project_idx: 2,
            status: TaskStatus.Running,
            status_text: "Running the evals",
            ring_tone: TaskRingTone.Teal,
            step_base: 28,
            step_count: 5,
            step_0: TaskStep { label: "Freeze 1,200-prompt golden dataset", done: true },
            step_1: TaskStep { label: "Provision isolated runner pool", done: true },
            step_2: TaskStep { label: "Score tool-calling accuracy", done: true },
            step_3: TaskStep { label: "Run multi-turn latency pass", done: false },
            step_4: TaskStep { label: "Publish comparison report", done: false },
            art_count: 1,
            art_0: "eval-results.csv",
            art_1: "",
            art_2: "",
            art_3: "",
            has_ask: false,
            ask: empty_ask,
            updated_label: "2m",
            has_done_label: false,
            done_label: "",
            goal: "Run deterministic accuracy and latency evaluations across three candidate models.",
            started: "Tue, Nov 4",
            hist_count: 2,
            hist_0: "Running multi-turn latency pass (780 / 1,200 prompts)",
            hist_1: "Tool-calling accuracy finished at 94.8%",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: false,
            agent: "",
        },
        9 => AgentTask {
            id: "sso-audit",
            title: "SAML session audit",
            project: "Platform",
            project_idx: 1,
            status: TaskStatus.Done,
            status_text: "Verified 0 token leaks",
            ring_tone: TaskRingTone.Green,
            step_base: 33,
            step_count: 3,
            step_0: TaskStep { label: "Trace refresh rotation paths", done: true },
            step_1: TaskStep { label: "Add revocation integration tests", done: true },
            step_2: TaskStep { label: "Ship audit summary", done: true },
            step_3: empty_step,
            step_4: empty_step,
            art_count: 1,
            art_0: "saml-audit.md",
            art_1: "",
            art_2: "",
            art_3: "",
            has_ask: false,
            ask: empty_ask,
            updated_label: "1d",
            has_done_label: true,
            done_label: "Tue",
            goal: "Verify SAML assertion expiry and refresh-token revocation across multi-workspace accounts.",
            started: "Mon, Nov 3",
            hist_count: 1,
            hist_0: "Completed audit and merged 14 revocation tests",
            hist_1: "",
            hist_2: "",
            has_decided: true,
            decided: TaskDecided { question: "Enforce strict 8h max session TTL?", answer: "Yes, for enterprise workspaces", at: "2 days ago" },
            has_agent: false,
            agent: "",
        },
        10 => AgentTask {
            id: "schema-v2",
            title: "Order schema v2",
            project: "Northwind",
            project_idx: 0,
            status: TaskStatus.Done,
            status_text: "Merged and tagged",
            ring_tone: TaskRingTone.Green,
            step_base: 36,
            step_count: 2,
            step_0: TaskStep { label: "Draft backward-compatible fields", done: true },
            step_1: TaskStep { label: "Validate replay fixtures", done: true },
            step_2: empty_step,
            step_3: empty_step,
            step_4: empty_step,
            art_count: 1,
            art_0: "event-schema.json",
            art_1: "",
            art_2: "",
            art_3: "",
            has_ask: false,
            ask: empty_ask,
            updated_label: "2d",
            has_done_label: true,
            done_label: "Mon",
            goal: "Define versioned order event envelopes before starting the ingest pipeline.",
            started: "Fri, Oct 31",
            hist_count: 1,
            hist_0: "Published event-schema.json v2.0",
            hist_1: "",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: false,
            agent: "",
        },
        _ => AgentTask {
            id: "task-12",
            title: draft_preset_title(custom_preset),
            project: project_name(custom_proj),
            project_idx: custom_proj,
            status: TaskStatus.Planning,
            status_text: "Planning the steps",
            ring_tone: TaskRingTone.Muted,
            step_base: 38,
            step_count: 3,
            step_0: TaskStep { label: "Scope project context and inputs", done: false },
            step_1: TaskStep { label: "Draft execution plan", done: false },
            step_2: TaskStep { label: "Deliver verified output", done: false },
            step_3: empty_step,
            step_4: empty_step,
            art_count: 0,
            art_0: "",
            art_1: "",
            art_2: "",
            art_3: "",
            has_ask: false,
            ask: empty_ask,
            updated_label: "now",
            has_done_label: false,
            done_label: "",
            goal: draft_preset_title(custom_preset),
            started: "Just now",
            hist_count: 1,
            hist_0: "Created task and queued orchestrator planning",
            hist_1: "",
            hist_2: "",
            has_decided: false,
            decided: empty_dec,
            has_agent: true,
            agent: "Orchestrator",
        },
    }
}

fn task_step_at(t: AgentTask, si: i64) -> TaskStep {
    match si {
        0 => t.step_0,
        1 => t.step_1,
        2 => t.step_2,
        3 => t.step_3,
        _ => t.step_4,
    }
}

fn task_art_at(t: AgentTask, ai: i64) -> const u8[:] {
    match ai {
        0 => t.art_0,
        1 => t.art_1,
        2 => t.art_2,
        _ => t.art_3,
    }
}

fn task_hist_at(t: AgentTask, hi: i64) -> const u8[:] {
    match hi {
        0 => t.hist_0,
        1 => t.hist_1,
        _ => t.hist_2,
    }
}

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if a[i] != b[i] { return false; }
    }
    true
}

struct State {
    id_str: const u8[:],
    tab: TaskTab = TaskTab.Active,
    group_by: TaskGroupBy = TaskGroupBy.Project,
    selected_idx: i64 = 0, // 0="ingest"
    active_inspector_tab: i64 = 0, // 0=Task, 1..4=artifact slots
    open_art_mask: i64 = 0,
    show_agents_drawer: bool = false,
    new_open: bool = false,
    new_project_idx: i64 = 0,
    project_menu_open: bool = false,
    custom_created: bool = false,
    custom_project_idx: i64 = 0,
    draft_preset: i64 = 0,
    folded_mask: i64 = 0,
    step_toggle_mask: i64 = 0,
    status_overrides: i64 = 0, // 2 bits per task: 0=default, 1=Paused, 2=Running, 3=Cancelled
    approved_mask: i64 = 0,
    panel_open: bool = true,
    active_nav: i64 = 2, // Tasks
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "agent-tasks") -> State {
    State {
        id_str: id,
        tab: TaskTab.Active,
        group_by: TaskGroupBy.Project,
        selected_idx: 0,
        active_inspector_tab: 0,
        open_art_mask: 0,
        show_agents_drawer: false,
        new_open: false,
        new_project_idx: 0,
        project_menu_open: false,
        custom_created: false,
        custom_project_idx: 0,
        draft_preset: 0,
        folded_mask: 0,
        step_toggle_mask: 0,
        status_overrides: 0,
        approved_mask: 0,
        panel_open: true,
        active_nav: 2,
        sidebar_open: true,
    }
}

fn task_effective_step_done(t: AgentTask, si: i64, toggle_mask: i64, approved: bool) -> bool {
    let base_done = task_step_at(t, si).done;
    let bit = (toggle_mask >> (t.step_base + si)) & 1;
    var done = if bit != 0 { !base_done } else { base_done };
    if approved && !base_done {
        var first_undone: i64 = -1;
        for k in 0..t.step_count {
            if first_undone < 0 && !task_step_at(t, k).done {
                first_undone = k;
            }
        }
        if si == first_undone {
            done = if bit != 0 { false } else { true };
        }
    }
    done
}

fn task_step_done_count(t: AgentTask, toggle_mask: i64, approved: bool) -> i64 {
    var c: i64 = 0;
    for si in 0..t.step_count {
        if task_effective_step_done(t, si, toggle_mask, approved) {
            c += 1;
        }
    }
    c
}

fn task_effective_status(t: AgentTask, idx: i64, status_overrides: i64, toggle_mask: i64, approved: bool) -> TaskStatus {
    let ov = (status_overrides >> (idx * 2)) & 3;
    if ov == 3 { return TaskStatus.Cancelled; }
    if ov == 1 { return TaskStatus.Paused; }
    if ov == 2 { return TaskStatus.Running; }
    if approved && t.step_count > 0 && task_step_done_count(t, toggle_mask, approved) == t.step_count {
        return TaskStatus.Done;
    }
    t.status
}

fn task_is_done(t: AgentTask, idx: i64, status_overrides: i64, toggle_mask: i64, approved: bool) -> bool {
    let st = task_effective_status(t, idx, status_overrides, toggle_mask, approved);
    match st {
        Done => true,
        Cancelled => true,
        _ => t.has_done_label,
    }
}

fn task_needs_count(t: AgentTask, idx: i64, status_overrides: i64, toggle_mask: i64, approved: bool) -> i64 {
    if task_is_done(t, idx, status_overrides, toggle_mask, approved) { return 0; }
    if approved { return 0; }
    if t.has_ask { 1 } else { 0 }
}

fn task_progress(t: AgentTask, idx: i64, status_overrides: i64, toggle_mask: i64, approved: bool) -> f32 {
    if task_is_done(t, idx, status_overrides, toggle_mask, approved) { return 1.0; }
    if t.step_count <= 0 { return 0.0; }
    let d = task_step_done_count(t, toggle_mask, approved);
    kui_ui::clamp01((d as f32) / t.step_count)
}

// Draw the 14x14 task status ring with outer circle and inner progress pie wedge.
fn task_pie_ring(ui: kui_ui::Ui&, progress: f32, side: f32, color: kgpui::Hsla, status: TaskStatus) -> kui_ui::El {
    let pct = kui_ui::clamp01(progress);
    let is_cancelled = match status { Cancelled => true, _ => false };
    let is_done = match status { Done => true, _ => false };
    let is_planning = match status { Planning => true, _ => false };

    if is_cancelled {
        return kui_ui::div(ui)
            .relative()
            .size(side)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_progress_ring(ui, 1.0, side, color))
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Minus, 9.0, color)),
            );
    }

    if is_done {
        return kui_ui::div(ui)
            .relative()
            .size(side)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_progress_ring(ui, 1.0, side, color))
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

    if is_planning && pct <= 0.005 {
        var dl = kui_ui::DrawList { .. };
        var pb = kui_ui::PathBuilder { .. };
        let cx = side * 0.5;
        let cy = side * 0.5;
        let r = (side - 1.5) * 0.5;
        if r > 1.0 {
            for seg in 0..8 {
                let a0 = (seg / 8.0) * 6.2831853;
                let a1 = a0 + 0.45;
                let mid = (a0 + a1) * 0.5;
                pb.reset();
                pb.move_to(kui_ui::point(cx + r * (cos(a0) as f32), cy + r * (sin(a0) as f32)));
                pb.line_to(kui_ui::point(cx + r * (cos(mid) as f32), cy + r * (sin(mid) as f32)));
                pb.line_to(kui_ui::point(cx + r * (cos(a1) as f32), cy + r * (sin(a1) as f32)));
                pb.stroke_into(dl, 1.4, color, true);
            }
        }
        return kui_ui::div(ui)
            .size(side)
            .flex_none()
            .child(kui_ui::canvas_el(ui, side, side, dl.vertices));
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
        let raw_steps = (24.0 * pct) as i64 + 1;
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

fn render_artifact_pane(st: State&, ui: kui_ui::Ui&, name: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let kind = artifact_kind_from_name(name);
    let kind_col = artifact_kind_color(kind, p);
    let kind_svg = artifact_kind_svg(kind);

    let is_ingest_doc = str_eq(name, "ingest-design.md");
    let is_load_csv = str_eq(name, "load-test-results.csv");
    let is_schema_json = str_eq(name, "event-schema.json");
    let is_staging = str_eq(name, "staging");

    let updated: const u8[:] = if is_ingest_doc {
        "Updated 4m ago · Northwind"
    } else if is_load_csv {
        "Updated 14m ago · 4 runs"
    } else if is_schema_json {
        "Updated 3d ago · JSON Schema"
    } else if is_staging {
        "Folder · 3 items"
    } else {
        "Updated 4m ago"
    };

    let back_btn, back_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-art-back-task"),
        kui::ProIcon.ChevronLeft,
        kui::tr(ui, "Task", "返回任务"),
        kui::ProBtnStyle.Ghost,
        26.0,
    );
    if back_hit {
        st.active_inspector_tab = 0;
    }

    var pane = kui_ui::div(ui)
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
                        .child(kui::pro_svg(ui, kind_svg, 14.0, 12.0, kind_col)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(kui_ui::text_el(ui, name).text_size(13.0).font_medium().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, updated).text_size(12.0).text_color(p.muted)),
                )
                .child(back_btn),
        );

    if is_load_csv {
        var tbl = kui_ui::div(ui)
            .rounded(8.0)
            .border_1()
            .border_color(p.line)
            .overflow_hidden()
            .flex_col();
        for ri in 0..4 {
            let c0: const u8[:] = match ri { 0 => "Rate / min", 1 => "10,000", 2 => "20,000", _ => "30,000" };
            let c1: const u8[:] = match ri { 0 => "p50", 1 => "18 ms", 2 => "31 ms", _ => "64 ms" };
            let c2: const u8[:] = match ri { 0 => "p95", 1 => "42 ms", 2 => "84 ms", _ => "178 ms" };
            let c3: const u8[:] = match ri { 0 => "Errors", 1 => "0.00%", 2 => "0.02%", _ => "0.19%" };
            let row_bg = if ri == 0 { p.chip } else { kgpui::transparent_black() };
            let col0 = if ri == 0 { p.muted } else { p.ink };
            let coln = if ri == 0 { p.muted } else { p.text };
            var t0 = kui_ui::text_el(ui, c0).flex_1().min_w_0().text_size(12.0).text_color(col0).truncate();
            var t1 = kui_ui::text_el(ui, c1).flex_1().min_w_0().text_size(12.0).text_color(coln).truncate();
            var t2 = kui_ui::text_el(ui, c2).flex_1().min_w_0().text_size(12.0).text_color(coln).truncate();
            var t3 = kui_ui::text_el(ui, c3).flex_1().min_w_0().text_size(12.0).text_color(coln).truncate();
            if ri == 0 {
                t0 = t0.font_medium();
                t1 = t1.font_medium();
                t2 = t2.font_medium();
                t3 = t3.font_medium();
            }
            var row_el = kui_ui::div(ui)
                .h(28.0)
                .px_pad(8.0)
                .bg(row_bg)
                .flex_row()
                .items_center()
                .child(t0)
                .child(t1)
                .child(t2)
                .child(t3);
            if ri > 0 {
                row_el = row_el.border_t_1().border_color(p.line_soft);
            }
            tbl = tbl.child(row_el);
        }
        pane = pane.child(tbl);
    } else if is_schema_json {
        let json_body: const u8[:] = "{\n  \"version\": 2,\n  \"event_id\": \"ord_01jc8q9z\",\n  \"workspace\": \"northwind\",\n  \"occurred_at\": \"2026-11-05T08:00:00Z\",\n  \"payload\": {\n    \"order_id\": \"NW-88412\",\n    \"total_cents\": 14800\n  }\n}";
        pane = pane.child(
            kui_ui::div(ui)
                .p(12.0)
                .rounded(10.0)
                .bg(p.chip)
                .child(kui_ui::text_el(ui, json_body).font_mono().text_size(11.5).line_height(18.5).text_color(p.ink)),
        );
    } else if is_ingest_doc {
        let body: const u8[:] = "Incoming order webhooks land on stateless edge receivers, validate HMAC signatures, and append versioned envelopes into a 24-hour replayable log.\n\n• Sustained target: 20,000 events/min with p95 < 100 ms\n• Dead-letter isolation after 5 exponential retries\n• Zero-downtime consumer replay by timestamp cursor";
        pane = pane
            .child(kui_ui::text_el(ui, "Northwind Order Ingest — Architecture").text_size(14.5).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, body).text_size(13.0).line_height(20.0).text_color(p.text));
    } else if is_staging {
        let body: const u8[:] = "• deploy-manifest.yaml (2.4 KB)\n• consumer-env.toml (1.1 KB)\n• smoke-replay.sh (890 B)";
        pane = pane
            .child(kui_ui::text_el(ui, "staging/").text_size(14.5).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, body).text_size(13.0).line_height(20.0).text_color(p.text));
    } else {
        let fallback_txt: u8[>..] = str("Generated workspace artifact `", name, "` ready for review.");
        pane = pane.child(
            kui_ui::div(ui)
                .p(12.0)
                .rounded(10.0)
                .bg(p.chip)
                .child(kui_ui::text_el(ui, fallback_txt).text_size(12.5).line_height(19.0).text_color(p.text)),
        );
    }

    pane
}

fn render_task_detail(st: State&, ui: kui_ui::Ui&, base: u64, t: AgentTask, task_idx: i64, p: kui::ProPalette) -> kui_ui::El {
    let approved = ((st.approved_mask >> task_idx) & 1) != 0;
    let eff_status = task_effective_status(t, task_idx, st.status_overrides, st.step_toggle_mask, approved);
    let is_done = task_is_done(t, task_idx, st.status_overrides, st.step_toggle_mask, approved);
    let is_cancelled = match eff_status { Cancelled => true, _ => false };
    let is_paused = match eff_status { Paused => true, _ => false };

    let done_n = task_step_done_count(t, st.step_toggle_mask, approved);
    let total_n = t.step_count;
    let prog = task_progress(t, task_idx, st.status_overrides, st.step_toggle_mask, approved);
    let ring_color = if is_cancelled {
        p.muted
    } else if is_done {
        p.green
    } else {
        ring_tone_color(t.ring_tone, p)
    };
    let ring_status = if is_cancelled {
        TaskStatus.Cancelled
    } else if is_done {
        TaskStatus.Done
    } else {
        eff_status
    };

    let wait_bg = if p.dark {
        kgpui::hsla(25.0 / 360.0, 1.0, 0.49, 0.145)
    } else {
        kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.16)
    };

    var col = kui_ui::div(ui)
        .p(14.0)
        .pb(18.0)
        .flex_col()
        .gap(18.0)
        .child(kui_ui::text_el(ui, t.goal).text_size(13.0).line_height(20.0).text_color(p.text));

    // Needs you decision / approval card
    let needs_n = task_needs_count(t, task_idx, st.status_overrides, st.step_toggle_mask, approved);
    if !is_done && needs_n > 0 {
        let is_approval = match t.ask.kind { Approval => true, _ => false };
        var act_el = kui_ui::div(ui);
        if is_approval {
            let b, hit = kui::pro_btn_icon(
                ui,
                str(st.id_str, "-panel-appr-", task_idx),
                kui::ProIcon.Check,
                kui::tr(ui, "Approve", "批准"),
                kui::ProBtnStyle.Primary,
                26.0,
            );
            if hit { st.approved_mask = st.approved_mask | (1 << task_idx); }
            act_el = b;
        } else {
            let b, hit = kui::pro_btn(
                ui,
                str(st.id_str, "-panel-dec-", task_idx),
                kui::tr(ui, "Decide", "去决定"),
                kui::ProBtnStyle.Primary,
                26.0,
            );
            if hit { st.approved_mask = st.approved_mask | (1 << task_idx); }
            act_el = b;
        }

        col = col.child(
            kui_ui::div(ui)
                .p(10.0)
                .pr(8.0)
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
                                .flex_row()
                                .items_center()
                                .gap(8.0)
                                .child(
                                    kui_ui::div(ui)
                                        .px_pad(6.0)
                                        .h(18.0)
                                        .rounded(4.0)
                                        .bg(wait_bg)
                                        .flex_none()
                                        .flex_row()
                                        .items_center()
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待你确认")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap()),
                                )
                                .child(kui_ui::text_el(ui, kui::tr(ui, "1 decision waiting", "1 项待决定")).text_size(12.0).text_color(p.muted)),
                        )
                        .child(kui_ui::text_el(ui, t.ask.question).text_size(13.0).line_height(19.0).text_color(p.ink)),
                )
                .child(act_el),
        );
    }

    // Properties list (Status, Project, Started + optional Agent)
    let done_word = kui::tr(ui, "Done", "已完成");
    let status_lbl: u8[>..] = if is_cancelled {
        str(kui::tr(ui, "Cancelled", "已取消"))
    } else if t.has_done_label {
        str(done_word, " · ", t.done_label)
    } else if is_done {
        str(done_word, " · Now")
    } else if is_paused {
        str(kui::tr(ui, "Paused", "已暂停"))
    } else {
        str(t.status_text)
    };

    var status_val = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(task_pie_ring(ui, prog, 14.0, ring_color, ring_status))
        .child(kui_ui::text_el(ui, status_lbl).text_size(13.0).text_color(p.ink).truncate());
    if total_n > 0 {
        let ratio_s: u8[>..] = str(done_n, " / ", total_n);
        status_val = status_val.child(
            kui_ui::text_el(ui, ratio_s).text_size(12.5).text_color(p.faint).whitespace_nowrap().flex_none(),
        );
    }

    var props = kui_ui::div(ui)
        .flex_col()
        .gap(2.0)
        .child(
            kui_ui::div(ui)
                .min_h(28.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Status", "状态")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                .child(status_val),
        )
        .child(
            kui_ui::div(ui)
                .min_h(28.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Project", "项目")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, t.project).flex_1().min_w_0().text_size(13.0).text_color(p.ink).truncate()),
        )
        .child(
            kui_ui::div(ui)
                .min_h(28.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Started", "开始于")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, t.started).flex_1().min_w_0().text_size(13.0).text_color(p.ink).truncate()),
        );

    if t.has_agent {
        props = props.child(
            kui_ui::div(ui)
                .min_h(28.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Agent", "代理")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_agent_avatar(ui, t.agent, 18.0))
                        .child(kui_ui::text_el(ui, t.agent).text_size(13.0).text_color(p.ink).truncate()),
                ),
        );
    }

    col = col.child(props);

    // Steps section
    if total_n > 0 {
        var first_undone: i64 = -1;
        for si in 0..total_n {
            if first_undone < 0 && !task_effective_step_done(t, si, st.step_toggle_mask, approved) {
                first_undone = si;
            }
        }
        let has_ask = needs_n > 0;
        let tray_bg = if p.dark {
            kgpui::hsla(0.0, 0.0, 1.0, 0.025)
        } else {
            kgpui::hsla(0.0, 0.0, 0.0, 0.022)
        };

        var steps_box = kui_ui::div(ui)
            .px_pad(10.0)
            .py_pad(6.0)
            .rounded(10.0)
            .bg(tray_bg)
            .flex_col();

        for si in 0..total_n {
            let step = task_step_at(t, si);
            let s_done = task_effective_step_done(t, si, st.step_toggle_mask, approved);
            let is_active = (si == first_undone) && !is_done;
            let is_you = is_active && has_ask;
            let is_now = is_active && !has_ask;
            let is_last = (si + 1) == total_n;

            let step_id = kui_ui::eid_index(base, 500 + task_idx * 8 + si);
            if ui.was_clicked(step_id) {
                let bit_pos = t.step_base + si;
                st.step_toggle_mask = st.step_toggle_mask ^ (1 << bit_pos);
            }

            let mark = if s_done {
                kui_ui::div(ui)
                    .size(15.0)
                    .flex_none()
                    .rounded_full()
                    .bg(p.blue)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, kui_ui::rgb(0xffffff)))
            } else if is_you {
                kui_ui::div(ui)
                    .size(15.0)
                    .flex_none()
                    .rounded_full()
                    .bg(p.orange.opacity(0.18))
                    .border_1()
                    .border_color(p.orange)
            } else if is_now {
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

            var row = kui_ui::div(ui)
                .id_u64(step_id)
                .role(kgpui::Role.CheckBox)
                .tab_index(0)
                .relative()
                .min_h(28.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .cursor_pointer();
            if !is_last {
                row = row.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(7.0)
                        .top(21.0)
                        .w(1.0)
                        .h(14.0)
                        .bg(p.line),
                );
            }
            row = row
                .child(mark)
                .child(kui_ui::text_el(ui, step.label).flex_1().min_w_0().truncate().text_size(13.0).text_color(if is_active { p.ink } else { p.muted }));
            if is_you {
                row = row.child(
                    kui_ui::div(ui)
                        .size(18.0)
                        .flex_none()
                        .rounded(4.0)
                        .bg(wait_bg)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 12.0, p.amber_ink)),
                );
            }
            steps_box = steps_box.child(row);
        }

        let pct_int: i64 = (done_n * 100 + total_n / 2) / total_n;
        let pct_txt: u8[>..] = str(done_n, "/", total_n, " · ", pct_int, "%");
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
                        .child(kui_ui::text_el(ui, pct_txt).text_size(11.5).text_color(p.faint)),
                )
                .child(kui::pro_spring_bar(ui, prog, ring_color, 5.0))
                .child(steps_box),
        );
    }

    // What happened so far
    var hist_list = kui_ui::div(ui).flex_col().gap(4.0);
    var has_any_hist = t.hist_count > 0;
    if is_cancelled {
        has_any_hist = true;
        hist_list = hist_list.child(
            kui_ui::div(ui)
                .flex_row()
                .items_start()
                .gap(8.0)
                .child(kui_ui::div(ui).mt(8.0).ml(4.0).size(4.0).flex_none().rounded_full().bg(p.faint))
                .child(kui_ui::text_el(ui, "Cancelled by you").flex_1().min_w_0().text_size(13.0).line_height(20.0).text_color(p.ink)),
        );
    } else if is_paused {
        has_any_hist = true;
        hist_list = hist_list.child(
            kui_ui::div(ui)
                .flex_row()
                .items_start()
                .gap(8.0)
                .child(kui_ui::div(ui).mt(8.0).ml(4.0).size(4.0).flex_none().rounded_full().bg(p.faint))
                .child(kui_ui::text_el(ui, "Paused by you").flex_1().min_w_0().text_size(13.0).line_height(20.0).text_color(p.ink)),
        );
    } else if approved && t.has_ask {
        has_any_hist = true;
        hist_list = hist_list.child(
            kui_ui::div(ui)
                .flex_row()
                .items_start()
                .gap(8.0)
                .child(kui_ui::div(ui).mt(8.0).ml(4.0).size(4.0).flex_none().rounded_full().bg(p.faint))
                .child(kui_ui::text_el(ui, "Approved by you").flex_1().min_w_0().text_size(13.0).line_height(20.0).text_color(p.ink)),
        );
    }
    let pushed_top = is_cancelled || is_paused || (approved && t.has_ask);
    for hi in 0..t.hist_count {
        let line = task_hist_at(t, hi);
        let txt_col = if hi == 0 && !pushed_top { p.ink } else { p.text };
        hist_list = hist_list.child(
            kui_ui::div(ui)
                .flex_row()
                .items_start()
                .gap(8.0)
                .child(kui_ui::div(ui).mt(8.0).ml(4.0).size(4.0).flex_none().rounded_full().bg(p.faint))
                .child(kui_ui::text_el(ui, line).flex_1().min_w_0().text_size(13.0).line_height(20.0).text_color(txt_col)),
        );
    }
    if has_any_hist {
        col = col.child(
            kui_ui::div(ui)
                .flex_col()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "What happened so far", "进展记录")).text_size(12.0).font_medium().text_color(p.muted))
                .child(hist_list),
        );
    }

    // Artifacts section
    if t.art_count > 0 {
        let art_n_txt: u8[>..] = str(t.art_count);
        var art_wrap = kui_ui::div(ui).flex_row().flex_wrap().gap(6.0);
        for ai in 0..t.art_count {
            let art_name = task_art_at(t, ai);
            let kind = artifact_kind_from_name(art_name);
            let kcol = artifact_kind_color(kind, p);
            let ksvg = artifact_kind_svg(kind);
            let art_id = kui_ui::eid_index(base, 650 + task_idx * 6 + ai);
            if ui.was_clicked(art_id) {
                st.open_art_mask = st.open_art_mask | (1 << ai);
                st.active_inspector_tab = ai + 1;
            }
            art_wrap = art_wrap.child(
                kui_ui::div(ui)
                    .id_u64(art_id)
                    .role(kgpui::Role.Button)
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
                    .child(kui::pro_svg(ui, ksvg, 12.0, 12.0, kcol))
                    .child(kui_ui::text_el(ui, art_name).text_size(12.0).text_color(p.ink).whitespace_nowrap()),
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
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Artifacts", "产物")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, art_n_txt).text_size(12.0).text_color(p.faint)),
                )
                .child(art_wrap),
        );
    }

    // Decided section
    let has_new_dec = approved && t.has_ask;
    if t.has_decided || has_new_dec {
        var dec_card = kui_ui::div(ui)
            .px_pad(10.0)
            .py_pad(2.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col();
        var dec_idx: i64 = 0;
        if has_new_dec {
            dec_card = dec_card.child(
                kui_ui::div(ui)
                    .py_pad(8.0)
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(kui_ui::text_el(ui, t.ask.question).text_size(13.0).line_height(19.0).text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, "Approved · Just now").text_size(12.0).line_height(16.0).text_color(p.muted)),
                    ),
            );
            dec_idx += 1;
        }
        if t.has_decided {
            let dec_sub: u8[>..] = str(t.decided.answer, " · ", t.decided.at);
            var dec_row = kui_ui::div(ui)
                .py_pad(8.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(kui_ui::text_el(ui, t.decided.question).text_size(13.0).line_height(19.0).text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, dec_sub).text_size(12.0).line_height(16.0).text_color(p.muted).truncate()),
                );
            if dec_idx > 0 {
                dec_row = dec_row.border_t_1().border_color(p.line_soft);
            }
            dec_card = dec_card.child(dec_row);
        }
        col = col.child(
            kui_ui::div(ui)
                .flex_col()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Decided", "已确认决策")).text_size(12.0).font_medium().text_color(p.muted))
                .child(dec_card),
        );
    }

    // Background agents drawer + "Show agents" toggle
    let toggle_agents_id = kui_ui::eid_index(base, 720);
    if ui.was_clicked(toggle_agents_id) {
        st.show_agents_drawer = !st.show_agents_drawer;
    }

    var agents_sec = kui_ui::div(ui).flex_col();
    if st.show_agents_drawer {
        let pause_lbl = if is_paused {
            kui::tr(ui, "Resume", "继续")
        } else {
            kui::tr(ui, "Pause", "暂停")
        };
        let pause_ic = if is_paused { kui::ProIcon.Play } else { kui::ProIcon.Pause };

        var drawer_head = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .min_w_0()
                    .child(kui::pro_agent_avatar(ui, "Orchestrator", 20.0))
                    .child(kui_ui::text_el(ui, "Orchestrator + 2 workers").text_size(12.5).font_medium().text_color(p.ink).truncate()),
            );
        if !is_done {
            let pause_btn, pause_hit = kui::pro_btn_icon(ui, str(st.id_str, "-pause-", task_idx), pause_ic, pause_lbl, kui::ProBtnStyle.Ghost, 26.0);
            let cancel_btn, cancel_hit = kui::pro_btn_icon(ui, str(st.id_str, "-cancel-", task_idx), kui::ProIcon.Close, kui::tr(ui, "Cancel", "取消任务"), kui::ProBtnStyle.Danger, 26.0);
            if pause_hit {
                let next_ov: i64 = if is_paused { 2 } else { 1 };
                let mask = ~(3 << (task_idx * 2));
                st.status_overrides = (st.status_overrides & mask) | (next_ov << (task_idx * 2));
            }
            if cancel_hit {
                let mask = ~(3 << (task_idx * 2));
                st.status_overrides = (st.status_overrides & mask) | (3 << (task_idx * 2));
            }
            drawer_head = drawer_head.child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(pause_btn)
                    .child(cancel_btn),
            );
        }

        agents_sec = agents_sec.child(
            kui_ui::div(ui)
                .pb(10.0)
                .child(
                    kui_ui::div(ui)
                        .p(10.0)
                        .rounded(10.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .flex_col()
                        .gap(8.0)
                        .child(drawer_head)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(kui::pro_app_tile(ui, "GitHub", 20.0))
                                .child(kui::pro_app_tile(ui, "Linear", 20.0))
                                .child(kui::pro_app_tile(ui, "Slack", 20.0)),
                        ),
                ),
        );
    }

    let chev_ic = if st.show_agents_drawer { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight };
    agents_sec = agents_sec.child(
        kui_ui::div(ui)
            .flex_row()
            .items_center()
            .justify_end()
            .child(
                kui_ui::div(ui)
                    .id_u64(toggle_agents_id)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .h(28.0)
                    .px_pad(8.0)
                    .rounded(6.0)
                    .hover_bg(p.chip)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Show agents", "查看代理")).text_size(12.0).text_color(p.faint))
                    .child(kui::pro_icon(ui, chev_ic, 12.0, p.faint)),
            ),
    );

    col = col.child(agents_sec);
    col
}

fn render_inspector_panel(st: State&, ui: kui_ui::Ui&, base: u64, insp_w: f32, p: kui::ProPalette) -> kui_ui::El {
    let t = sample_task(st.selected_idx, st.custom_project_idx, st.draft_preset);

    let insp_title: const u8[:] = if st.active_inspector_tab > 0 && st.active_inspector_tab <= t.art_count {
        task_art_at(t, st.active_inspector_tab - 1)
    } else {
        t.title
    };
    let insp_icon = if st.active_inspector_tab > 0 && st.active_inspector_tab <= t.art_count {
        kui::ProIcon.PageDoc
    } else {
        kui::ProIcon.Tasks
    };

    let close_btn, close_hit = kui::pro_icon_btn(ui, str(st.id_str, "-insp-close"), kui::ProIcon.Close, kui::tr(ui, "Close panel", "关闭面板"), 26.0, false);
    if close_hit {
        st.panel_open = false;
    }

    let insp_head = kui_ui::div(ui)
        .h(48.0)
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
                .child(kui::pro_icon(ui, insp_icon, 13.0, p.muted))
                .child(kui_ui::text_el(ui, insp_title).text_size(12.5).font_medium().text_color(p.ink).truncate()),
        )
        .child(close_btn);

    var open_count: i64 = 0;
    for ai in 0..t.art_count {
        if ((st.open_art_mask >> ai) & 1) != 0 {
            open_count += 1;
        }
    }

    var body_wrap = kui_ui::div(ui).flex_col();

    if open_count > 0 {
        let task_tab_id = kui_ui::eid_index(base, 740);
        if ui.was_clicked(task_tab_id) {
            st.active_inspector_tab = 0;
        }
        let is_task_cur = st.active_inspector_tab == 0;
        var t_lbl = kui_ui::text_el(ui, t.title).text_size(12.0).text_color(if is_task_cur { p.ink } else { p.muted }).truncate();
        if is_task_cur { t_lbl = t_lbl.font_medium(); }

        var tab_bar = kui_ui::div(ui)
            .px_pad(12.0)
            .py_pad(6.0)
            .border_b_1()
            .border_color(p.line_soft)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(4.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(task_tab_id)
                    .role(kgpui::Role.Tab)
                    .tab_index(0)
                    .h(26.0)
                    .px_pad(7.0)
                    .rounded(6.0)
                    .bg(if is_task_cur { p.chip } else { kgpui::transparent_black() })
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Tasks, 12.0, p.muted))
                    .child(t_lbl),
            );

        for ai in 0..t.art_count {
            if ((st.open_art_mask >> ai) & 1) != 0 {
                let art_name = task_art_at(t, ai);
                let is_cur = st.active_inspector_tab == (ai + 1);
                let atab_id = kui_ui::eid_index(base, 742 + ai * 2);
                let aclose_id = kui_ui::eid_index(base, 743 + ai * 2);
                if ui.was_clicked(aclose_id) {
                    st.open_art_mask = st.open_art_mask & (~(1 << ai));
                    if st.active_inspector_tab == (ai + 1) {
                        st.active_inspector_tab = 0;
                    }
                } else if ui.was_clicked(atab_id) {
                    st.active_inspector_tab = ai + 1;
                }
                var a_lbl = kui_ui::text_el(ui, art_name).text_size(12.0).text_color(if is_cur { p.ink } else { p.muted }).truncate();
                if is_cur { a_lbl = a_lbl.font_medium(); }
                tab_bar = tab_bar.child(
                    kui_ui::div(ui)
                        .h(26.0)
                        .pl(7.0)
                        .pr(4.0)
                        .rounded(6.0)
                        .bg(if is_cur { p.chip } else { kgpui::transparent_black() })
                        .flex_row()
                        .items_center()
                        .gap(4.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(atab_id)
                                .role(kgpui::Role.Tab)
                                .tab_index(0)
                                .flex_row()
                                .items_center()
                                .gap(5.0)
                                .cursor_pointer()
                                .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 12.0, p.muted))
                                .child(a_lbl),
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(aclose_id)
                                .role(kgpui::Role.Button)
                                .tab_index(0)
                                .size(16.0)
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
        }
        body_wrap = body_wrap.child(tab_bar);
    }

    var show_art = false;
    var art_idx: i64 = 0;
    if st.active_inspector_tab > 0 && st.active_inspector_tab <= t.art_count {
        art_idx = st.active_inspector_tab - 1;
        if ((st.open_art_mask >> art_idx) & 1) != 0 {
            show_art = true;
        }
    }
    if show_art {
        body_wrap = body_wrap.child(render_artifact_pane(st, ui, task_art_at(t, art_idx), p));
    } else {
        body_wrap = body_wrap.child(render_task_detail(st, ui, base, t, st.selected_idx, p));
    }

    kui_ui::div(ui)
        .w(insp_w)
        .flex_none()
        .h_full()
        .bg(p.panel)
        .border_l_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(insp_head)
        .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(body_wrap))
}

fn render_task_row(st: State&, ui: kui_ui::Ui&, base: u64, t: AgentTask, task_idx: i64, narrow: bool, p: kui::ProPalette) -> kui_ui::El {
    let selected = st.selected_idx == task_idx;
    let approved = ((st.approved_mask >> task_idx) & 1) != 0;
    let eff_status = task_effective_status(t, task_idx, st.status_overrides, st.step_toggle_mask, approved);
    let is_done = task_is_done(t, task_idx, st.status_overrides, st.step_toggle_mask, approved);
    let is_cancelled = match eff_status { Cancelled => true, _ => false };
    let is_paused = match eff_status { Paused => true, _ => false };

    let done_n = task_step_done_count(t, st.step_toggle_mask, approved);
    let total_n = t.step_count;
    let art_n = t.art_count;
    let needs_n = task_needs_count(t, task_idx, st.status_overrides, st.step_toggle_mask, approved);
    let prog = task_progress(t, task_idx, st.status_overrides, st.step_toggle_mask, approved);

    let done_word = kui::tr(ui, "Done", "已完成");
    let paused_word = kui::tr(ui, "Paused", "已暂停");
    let status_words: u8[>..] = if is_cancelled {
        str(kui::tr(ui, "Cancelled", "已取消"))
    } else if t.has_done_label {
        str(done_word, " · ", t.done_label)
    } else if is_done {
        str(done_word, " · Now")
    } else if is_paused {
        str(paused_word, " · ", t.status_text)
    } else {
        str(t.status_text)
    };

    let ring_color = if is_cancelled {
        p.muted
    } else if is_done {
        p.green
    } else {
        ring_tone_color(t.ring_tone, p)
    };
    let ring_status = if is_cancelled {
        TaskStatus.Cancelled
    } else if is_done {
        TaskStatus.Done
    } else {
        eff_status
    };

    let wait_bg = if p.dark {
        kgpui::hsla(25.0 / 360.0, 1.0, 0.49, 0.145)
    } else {
        kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.16)
    };

    let row_id = kui_ui::eid_index(base, 200 + task_idx);
    if ui.was_clicked(row_id) {
        if st.selected_idx != task_idx {
            st.selected_idx = task_idx;
            st.active_inspector_tab = 0;
            st.open_art_mask = 0;
            st.show_agents_drawer = false;
        }
        st.panel_open = true;
    }

    let main_col = if narrow {
        kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_col()
            .child(kui_ui::text_el(ui, t.title).text_size(13.0).text_color(if is_done { p.text } else { p.ink }).truncate())
            .child(kui_ui::text_el(ui, status_words).text_size(12.0).text_color(p.muted).truncate())
    } else {
        kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(kui_ui::text_el(ui, t.title).flex_none().max_w(195.0).text_size(13.0).text_color(if is_done { p.text } else { p.ink }).truncate())
            .child(kui_ui::text_el(ui, status_words).flex_1().min_w_0().text_size(13.0).text_color(p.muted).truncate())
    };

    var row = kui_ui::div(ui)
        .id_u64(row_id)
        .role(kgpui::Role.ListBoxOption)
        .tab_index(0)
        .h(if narrow { 52.0 } else { 40.0 })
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

    if needs_n > 0 {
        row = row.child(
            kui_ui::div(ui)
                .px_pad(6.0)
                .h(18.0)
                .rounded(4.0)
                .bg(wait_bg)
                .flex_none()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待你确认")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap()),
        );
    }

    if !narrow && total_n > 0 {
        let ratio_s: u8[>..] = str(done_n, "/", total_n);
        row = row.child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::div(ui).w(40.0).child(kui::pro_spring_bar(ui, prog, ring_color, 4.0)))
                .child(kui_ui::text_el(ui, ratio_s).w(28.0).text_size(12.0).text_color(p.faint).whitespace_nowrap()),
        );
    }

    if !narrow && art_n > 0 {
        let art_s: u8[>..] = str(art_n);
        row = row.child(
            kui_ui::div(ui)
                .w(32.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_end()
                .gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.faint))
                .child(kui_ui::text_el(ui, art_s).text_size(12.0).text_color(p.faint)),
        );
    }

    row = row.child(
        kui_ui::div(ui)
            .w(28.0)
            .flex_none()
            .flex_row()
            .justify_end()
            .child(kui_ui::text_el(ui, t.updated_label).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
    );
    row
}

fn render_new_composer(st: State&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let cycle_draft_id = kui_ui::eid_index(base, 120);
    let proj_btn_id = kui_ui::eid_index(base, 121);

    if ui.was_clicked(cycle_draft_id) {
        st.draft_preset = (st.draft_preset + 1) % 3;
    }
    if ui.was_clicked(proj_btn_id) {
        st.project_menu_open = !st.project_menu_open;
    }

    let create_btn, create_hit = kui::pro_btn(ui, str(st.id_str, "-new-create"), kui::tr(ui, "Create", "创建"), kui::ProBtnStyle.Primary, 28.0);
    if create_hit {
        st.custom_created = true;
        st.custom_project_idx = st.new_project_idx;
        st.tab = TaskTab.Active;
        st.selected_idx = 11;
        st.active_inspector_tab = 0;
        st.open_art_mask = 0;
        st.panel_open = true;
        st.new_open = false;
        st.project_menu_open = false;
        st.folded_mask = st.folded_mask & (~(1 << st.new_project_idx));
    }

    let proj_lbl = project_name(st.new_project_idx);
    let draft_lbl = draft_preset_title(st.draft_preset);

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
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(task_pie_ring(ui, 0.0, 14.0, p.muted, TaskStatus.Planning))
        .child(
            kui_ui::div(ui)
                .id_u64(cycle_draft_id)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .flex_1()
                .min_w_0()
                .h(30.0)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, draft_lbl).text_size(13.0).text_color(p.ink).truncate()),
        )
        .child(
            kui_ui::div(ui)
                .id_u64(proj_btn_id)
                .role(kgpui::Role.Button)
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
                .child(kui_ui::text_el(ui, proj_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.faint)),
        )
        .child(create_btn);

    if st.project_menu_open {
        var menu = kui_ui::div(ui)
            .w(176.0)
            .p(4.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(1.0);
        for pi in 0..3 {
            let opt_id = kui_ui::eid_index(base, 130 + pi);
            let chosen = st.new_project_idx == pi;
            if ui.was_clicked(opt_id) {
                st.new_project_idx = pi;
                st.project_menu_open = false;
            }
            var opt_lbl = kui_ui::text_el(ui, project_name(pi)).flex_1().min_w_0().text_size(13.0).text_color(if chosen { p.ink } else { p.text }).truncate();
            if chosen { opt_lbl = opt_lbl.font_medium(); }
            var item = kui_ui::div(ui)
                .id_u64(opt_id)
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
            kui_ui::div(ui)
                .absolute()
                .top(44.0)
                .right(68.0)
                .child(menu),
        );
    }

    bar
}

fn render_group_section(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    gi: i64,
    grp_label: const u8[:],
    grp_icon: kui::ProIcon,
    task_idxs: i64[12],
    count: i64,
    narrow: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let folded = ((st.folded_mask >> gi) & 1) != 0;
    let ghead_id = kui_ui::eid_index(base, 160 + gi);
    if ui.was_clicked(ghead_id) {
        st.folded_mask = st.folded_mask ^ (1 << gi);
    }

    let chev_ic = if folded { kui::ProIcon.ChevronRight } else { kui::ProIcon.ChevronDown };
    let cnt_txt: u8[>..] = str(count);
    var grp_el = kui_ui::div(ui)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .id_u64(ghead_id)
                .role(kgpui::Role.Button)
                .tab_index(0)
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
                    kui_ui::div(ui)
                        .w(16.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, chev_ic, 14.0, p.faint)),
                )
                .child(kui::pro_icon(ui, grp_icon, 14.0, p.text))
                .child(kui_ui::text_el(ui, grp_label).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, cnt_txt).text_size(12.0).text_color(p.faint)),
        );

    if !folded {
        var rows = kui_ui::div(ui).flex_col();
        for k in 0..count {
            let tidx = task_idxs[k];
            let task = sample_task(tidx, st.custom_project_idx, st.draft_preset);
            rows = rows.child(render_task_row(st, ui, base, task, tidx, narrow, p));
        }
        grp_el = grp_el.child(rows);
    }
    grp_el
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let total_tasks: i64 = if st.custom_created { 12 } else { 11 };

    let insp_w: f32 = if ui.viewport_w >= 1040.0 { 340.0 } else { 300.0 };
    let show_insp = st.panel_open && ui.viewport_w >= 760.0;
    let approx_page_w = ui.viewport_w - (if st.sidebar_open { 216.0 } else { 0.0 }) - (if show_insp { insp_w } else { 0.0 });
    let narrow = approx_page_w < 480.0;
    let tiny = approx_page_w < 340.0;

    // Count active tasks
    var active_n: i64 = 0;
    for i in 0..total_tasks {
        let t = sample_task(i, st.custom_project_idx, st.draft_preset);
        let appr = ((st.approved_mask >> i) & 1) != 0;
        if !task_is_done(t, i, st.status_overrides, st.step_toggle_mask, appr) {
            active_n += 1;
        }
    }

    let tab_active_id = kui_ui::eid_index(base, 10);
    let tab_done_id = kui_ui::eid_index(base, 11);
    let grp_proj_id = kui_ui::eid_index(base, 12);
    let grp_stat_id = kui_ui::eid_index(base, 13);
    let new_btn_id = kui_ui::eid_index(base, 14);

    if ui.was_clicked(tab_active_id) {
        let was_done = match st.tab { Done => true, _ => false };
        if was_done {
            st.tab = TaskTab.Active;
            st.selected_idx = 0;
            st.active_inspector_tab = 0;
            st.open_art_mask = 0;
        }
    }
    if ui.was_clicked(tab_done_id) {
        let was_active = match st.tab { Active => true, _ => false };
        if was_active {
            st.tab = TaskTab.Done;
            st.selected_idx = 9;
            st.active_inspector_tab = 0;
            st.open_art_mask = 0;
        }
    }
    if ui.was_clicked(grp_proj_id) {
        st.group_by = TaskGroupBy.Project;
        st.folded_mask = 0;
    }
    if ui.was_clicked(grp_stat_id) {
        st.group_by = TaskGroupBy.Status;
        st.folded_mask = 0;
    }
    if ui.was_clicked(new_btn_id) {
        st.new_open = !st.new_open;
        st.project_menu_open = false;
    }

    let is_tab_active = match st.tab { Active => true, _ => false };
    let is_grp_proj = match st.group_by { Project => true, _ => false };
    let active_n_txt: u8[>..] = str(active_n);

    var header_right = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0);

    if !tiny {
        var gp_lbl = kui_ui::text_el(ui, kui::tr(ui, "Project", "按项目")).text_size(12.0).text_color(if is_grp_proj { p.ink } else { p.muted }).whitespace_nowrap();
        if is_grp_proj { gp_lbl = gp_lbl.font_medium(); }
        var gs_lbl = kui_ui::text_el(ui, kui::tr(ui, "Status", "按状态")).text_size(12.0).text_color(if !is_grp_proj { p.ink } else { p.muted }).whitespace_nowrap();
        if !is_grp_proj { gs_lbl = gs_lbl.font_medium(); }

        var gp_el = kui_ui::div(ui)
            .id_u64(grp_proj_id)
            .role(kgpui::Role.Tab)
            .tab_index(0)
            .h(24.0)
            .px_pad(8.0)
            .rounded(5.0)
            .bg(if is_grp_proj { p.card } else { kgpui::transparent_black() })
            .hover_bg(if is_grp_proj { p.card } else { p.hover })
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(gp_lbl);
        if is_grp_proj { gp_el = gp_el.border_1().border_color(p.line); }

        var gs_el = kui_ui::div(ui)
            .id_u64(grp_stat_id)
            .role(kgpui::Role.Tab)
            .tab_index(0)
            .h(24.0)
            .px_pad(8.0)
            .rounded(5.0)
            .bg(if !is_grp_proj { p.card } else { kgpui::transparent_black() })
            .hover_bg(if !is_grp_proj { p.card } else { p.hover })
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(gs_lbl);
        if !is_grp_proj { gs_el = gs_el.border_1().border_color(p.line); }

        header_right = header_right.child(
            kui_ui::div(ui)
                .h(28.0)
                .p(2.0)
                .rounded(7.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(gp_el)
                .child(gs_el),
        );
    }

    var new_btn = kui_ui::div(ui)
        .id_u64(new_btn_id)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(28.0)
        .pl(if tiny { 7.0 } else { 8.0 })
        .pr(if tiny { 7.0 } else { 10.0 })
        .rounded(6.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted));
    if !tiny {
        new_btn = new_btn.child(kui_ui::text_el(ui, kui::tr(ui, "New task", "新建任务")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    }
    header_right = header_right.child(new_btn);

    if !st.panel_open {
        let open_insp, open_hit = kui::pro_icon_btn(ui, str(st.id_str, "-open-insp"), kui::ProIcon.SidebarRight, kui::tr(ui, "Open inspector", "打开详情面板"), 28.0, false);
        if open_hit { st.panel_open = true; }
        header_right = header_right.child(open_insp);
    }

    let header = kui_ui::div(ui)
        .h(48.0)
        .pl(20.0)
        .pr(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(if narrow { 8.0 } else { 12.0 })
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(7.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Tasks", "任务")).text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, active_n_txt).text_size(13.0).text_color(p.faint)),
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(tab_active_id)
                        .role(kgpui::Role.Tab)
                        .tab_index(0)
                        .h(28.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .bg(if is_tab_active { p.chip } else { kgpui::transparent_black() })
                        .hover_bg(if is_tab_active { p.chip } else { p.hover })
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Active", "进行中")).text_size(13.0).text_color(if is_tab_active { p.ink } else { p.muted }).whitespace_nowrap()),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(tab_done_id)
                        .role(kgpui::Role.Tab)
                        .tab_index(0)
                        .h(28.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .bg(if !is_tab_active { p.chip } else { kgpui::transparent_black() })
                        .hover_bg(if !is_tab_active { p.chip } else { p.hover })
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Done", "已完成")).text_size(13.0).text_color(if !is_tab_active { p.ink } else { p.muted }).whitespace_nowrap()),
                ),
        )
        .child(kui_ui::div(ui).flex_1().min_w_0())
        .child(header_right);

    var tree = kui_ui::div(ui).p(8.0).pb(24.0).flex_col().gap(12.0);
    let want_done = !is_tab_active;

    if is_grp_proj {
        for pi in 0..3 {
            var idxs: i64[12] = [0; 12];
            var cnt: i64 = 0;
            if st.custom_created {
                let ct = sample_task(11, st.custom_project_idx, st.draft_preset);
                let cappr = ((st.approved_mask >> 11) & 1) != 0;
                if ct.project_idx == pi && task_is_done(ct, 11, st.status_overrides, st.step_toggle_mask, cappr) == want_done {
                    idxs[cnt] = 11;
                    cnt += 1;
                }
            }
            for i in 0..11 {
                let t = sample_task(i, st.custom_project_idx, st.draft_preset);
                let appr = ((st.approved_mask >> i) & 1) != 0;
                if t.project_idx == pi && task_is_done(t, i, st.status_overrides, st.step_toggle_mask, appr) == want_done {
                    idxs[cnt] = i;
                    cnt += 1;
                }
            }
            if cnt > 0 {
                tree = tree.child(render_group_section(st, ui, base, pi, project_name(pi), kui::ProIcon.Folder, idxs, cnt, narrow, p));
            }
        }
    } else {
        if want_done {
            var idxs: i64[12] = [0; 12];
            var cnt: i64 = 0;
            for i in 0..total_tasks {
                let t = sample_task(i, st.custom_project_idx, st.draft_preset);
                let appr = ((st.approved_mask >> i) & 1) != 0;
                if task_is_done(t, i, st.status_overrides, st.step_toggle_mask, appr) {
                    idxs[cnt] = i;
                    cnt += 1;
                }
            }
            if cnt > 0 {
                tree = tree.child(render_group_section(st, ui, base, 0, kui::tr(ui, "Done", "已完成"), kui::ProIcon.Tasks, idxs, cnt, narrow, p));
            }
        } else {
            var running: i64[12] = [0; 12];
            var run_c: i64 = 0;
            var waiting: i64[12] = [0; 12];
            var wait_c: i64 = 0;
            var queued: i64[12] = [0; 12];
            var q_c: i64 = 0;
            for i in 0..total_tasks {
                let t = sample_task(i, st.custom_project_idx, st.draft_preset);
                let appr = ((st.approved_mask >> i) & 1) != 0;
                if task_is_done(t, i, st.status_overrides, st.step_toggle_mask, appr) {
                    continue;
                }
                let eff = task_effective_status(t, i, st.status_overrides, st.step_toggle_mask, appr);
                let needs = task_needs_count(t, i, st.status_overrides, st.step_toggle_mask, appr);
                if needs > 0 {
                    waiting[wait_c] = i;
                    wait_c += 1;
                } else {
                    let is_q = match eff { Planning => true, Paused => true, _ => false };
                    if is_q {
                        queued[q_c] = i;
                        q_c += 1;
                    } else {
                        running[run_c] = i;
                        run_c += 1;
                    }
                }
            }
            if run_c > 0 {
                tree = tree.child(render_group_section(st, ui, base, 0, kui::tr(ui, "Running", "运行中"), kui::ProIcon.Tasks, running, run_c, narrow, p));
            }
            if wait_c > 0 {
                tree = tree.child(render_group_section(st, ui, base, 1, kui::tr(ui, "Waiting on you", "待你确认"), kui::ProIcon.Tasks, waiting, wait_c, narrow, p));
            }
            if q_c > 0 {
                tree = tree.child(render_group_section(st, ui, base, 2, kui::tr(ui, "Queued", "排队中"), kui::ProIcon.Tasks, queued, q_c, narrow, p));
            }
        }
    }

    var page = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h_full()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden()
        .child(header);
    if st.new_open {
        page = page.child(render_new_composer(st, ui, base, p));
    }
    page = page.child(
        kui_ui::div(ui)
            .flex_1()
            .min_h_0()
            .overflow_y_scroll()
            .child(tree),
    );

    var split = kui_ui::div(ui)
        .size_full()
        .flex_row()
        .overflow_hidden()
        .child(page);
    if show_insp {
        split = split.child(render_inspector_panel(st, ui, base, insp_w, p));
    }

    let nav_items: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "thread", label: kui::tr(ui, "Thread", "对话"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "inbox", label: kui::tr(ui, "Inbox", "收件箱"), icon: kui::ProIcon.Inbox, badge: "4" },
        kui::ShellNavItem { id: "tasks", label: kui::tr(ui, "Tasks", "任务"), icon: kui::ProIcon.Tasks, badge: "" },
        kui::ShellNavItem { id: "agents", label: kui::tr(ui, "Agents", "代理"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "memory", label: kui::tr(ui, "Memory", "记忆"), icon: kui::ProIcon.Memory, badge: "" },
        kui::ShellNavItem { id: "schedules", label: kui::tr(ui, "Schedules", "定时"), icon: kui::ProIcon.Calendar, badge: "" },
        kui::ShellNavItem { id: "activity", label: kui::tr(ui, "Activity", "动态"), icon: kui::ProIcon.Activity, badge: "" },
        kui::ShellNavItem { id: "usage", label: kui::tr(ui, "Usage", "用量"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "permissions", label: kui::tr(ui, "Permissions", "权限"), icon: kui::ProIcon.Shield, badge: "" },
    ];

    let shell_el, _ = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        "Fieldwork",
        nav_items,
        st.active_nav,
        st.sidebar_open,
        split,
        false,
    );
    shell_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid1 = kui_ui::eid_hash("demo:agent-tasks:1");
    let sid2 = kui_ui::eid_hash("demo:agent-tasks:2");
    let sid3 = kui_ui::eid_hash("demo:agent-tasks:3");
    let sid4 = kui_ui::eid_hash("demo:agent-tasks:4");

    var st = new("agent-tasks");
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v = r1.int_val;
            st.tab = if (v & 1) != 0 { TaskTab.Done } else { TaskTab.Active };
            st.group_by = if ((v >> 1) & 1) != 0 { TaskGroupBy.Status } else { TaskGroupBy.Project };
            st.selected_idx = (v >> 2) & 15;
            st.active_inspector_tab = (v >> 6) & 7;
            st.open_art_mask = (v >> 9) & 15;
            st.show_agents_drawer = ((v >> 13) & 1) != 0;
            st.new_open = ((v >> 14) & 1) != 0;
            st.new_project_idx = (v >> 15) & 3;
            st.project_menu_open = ((v >> 17) & 1) != 0;
            st.custom_created = ((v >> 18) & 1) != 0;
            st.custom_project_idx = (v >> 19) & 3;
            st.draft_preset = (v >> 21) & 3;
            st.folded_mask = (v >> 23) & 15;
            st.active_nav = (v >> 27) & 15;
            st.panel_open = ((v >> 31) & 1) != 0;
            st.sidebar_open = !r1.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            st.step_toggle_mask = r2.int_val;
        }
    }
    {
        let r3 .= ui.state_of(sid3);
        if r3.initialized {
            st.status_overrides = r3.int_val;
        }
    }
    {
        let r4 .= ui.state_of(sid4);
        if r4.initialized {
            st.approved_mask = r4.int_val;
        }
    }

    let out = st.render(ui);

    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        let t_bit: i64 = match st.tab { Done => 1, _ => 0 };
        let g_bit: i64 = match st.group_by { Status => 1, _ => 0 };
        let sh_bit: i64 = if st.show_agents_drawer { 1 } else { 0 };
        let no_bit: i64 = if st.new_open { 1 } else { 0 };
        let pm_bit: i64 = if st.project_menu_open { 1 } else { 0 };
        let cc_bit: i64 = if st.custom_created { 1 } else { 0 };
        let po_bit: i64 = if st.panel_open { 1 } else { 0 };
        w1.int_val = t_bit
            | (g_bit << 1)
            | ((st.selected_idx & 15) << 2)
            | ((st.active_inspector_tab & 7) << 6)
            | ((st.open_art_mask & 15) << 9)
            | (sh_bit << 13)
            | (no_bit << 14)
            | ((st.new_project_idx & 3) << 15)
            | (pm_bit << 17)
            | (cc_bit << 18)
            | ((st.custom_project_idx & 3) << 19)
            | ((st.draft_preset & 3) << 21)
            | ((st.folded_mask & 15) << 23)
            | ((st.active_nav & 15) << 27)
            | (po_bit << 31);
        w1.bool_val = !st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = st.step_toggle_mask;
    }
    {
        let w3 .= ui.state_of(sid3);
        w3.initialized = true;
        w3.int_val = st.status_overrides;
    }
    {
        let w4 .= ui.state_of(sid4);
        w4.initialized = true;
        w4.int_val = st.approved_mask;
    }

    out
}
