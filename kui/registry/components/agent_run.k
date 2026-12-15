// AgentRun — Autonomous agent run detail view with live 5-step plan, grouped tool call traces,
// human-in-the-loop approval gate, 9-hunk inline memo diff reviewer, and tabbed deliverable
// viewers inside an inset AppShell workspace.
// 100% source-accurate pure-K port of KUI registry/src/components/agent_run.rs.

namespace kui_agent_run;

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
import primitives.pro_icons;
import primitives.brand_mark;
import primitives.clipboard;
import components.pro_chrome;
import components.app_shell;

const RUNS_PLAY_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M15.945 12.395c-.176.627-1.012 1.07-2.682 1.955-1.615.856-2.422 1.285-3.073 1.113-.269-.072-.514-.207-.712-.393C9 14.62 9 13.747 9 12s0-2.62.478-3.07c.198-.186.443-.321.712-.392.651-.173 1.458.256 3.073 1.112 1.67.886 2.506 1.329 2.682 1.955.073.259.073.531 0 .79Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

const STOP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M9.389 15.163c.504.337 1.207.337 2.611.337s2.107 0 2.611-.337a2 2 0 0 0 .552-.552c.337-.504.337-1.207.337-2.611s0-2.107-.337-2.611a2 2 0 0 0-.552-.552C14.107 8.5 13.404 8.5 12 8.5s-2.107 0-2.611.337a2 2 0 0 0-.552.552C8.5 9.893 8.5 10.596 8.5 12s0 2.107.337 2.611c.146.218.334.406.552.552Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

const BRAIN_AGENT_SVG: const u8[:] = "<path d=\"M7 4.5C5.343 4.5 4 5.843 4 7.5c0 .569.158 1.1.433 1.554C3.047 9.319 2 10.537 2 12s1.047 2.681 2.433 2.946M7 4.5C7 3.119 8.119 2 9.5 2S12 3.119 12 4.5v15c0 1.381-1.119 2.5-2.5 2.5S7 20.881 7 19.5c-1.657 0-3-1.343-3-3 0-.569.158-1.1.433-1.554M7 4.5c0 .818.393 1.544 1 2M4.433 14.946A3.01 3.01 0 0 1 6 13.671\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M17 19.5c1.657 0 3-1.343 3-3 0-.569-.158-1.1-.433-1.554C20.953 14.681 22 13.463 22 12s-1.047-2.682-2.433-2.947M17 19.5c0 1.381-1.119 2.5-2.5 2.5S12 20.881 12 19.5v-15C12 3.119 13.119 2 14.5 2S17 3.119 17 4.5c1.657 0 3 1.343 3 3 0 .569-.158 1.1-.433 1.553M17 19.5c0-.818-.393-1.544-1-2m3.567-8.447a3.01 3.01 0 0 1-1.567 1.276\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

const ACTIVITY_BOX_SVG: const u8[:] = "<path d=\"M4.318 19.682C3 18.364 3 16.243 3 12s0-6.364 1.318-7.682C5.636 3 7.757 3 12 3s6.364 0 7.682 1.318C21 5.636 21 7.757 21 12s0 6.364-1.318 7.682C18.364 21 16.243 21 12 21s-6.364 0-7.682-1.318Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"m7 14 2.793-2.793a1 1 0 0 1 1.414 0l1.586 1.586a1 1 0 0 0 1.414 0L17 10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

const BELL_HOOD_SVG: const u8[:] = "<path d=\"M20 18.501 18.349 7.934C17.86 4.806 15.166 2.5 12 2.5S6.14 4.806 5.651 7.934L4 18.501\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M20 18.5c0-1.657-3.582-3-8-3s-8 1.343-8 3 3.582 3 8 3 8-1.343 8-3Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M13 18.5h-2\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

const DIFF_SPARK_SVG: const u8[:] = "<path d=\"M8 1.75c.3 2.9 1.35 3.95 4.25 4.25-2.9.3-3.95 1.35-4.25 4.25C7.7 7.35 6.65 6.3 3.75 6 6.65 5.7 7.7 4.65 8 1.75Z\" fill=\"currentColor\"/><path d=\"M12.5 10.25c.15 1.25.6 1.7 1.75 1.75-1.15.15-1.6.6-1.75 1.75-.15-1.15-.6-1.6-1.75-1.75 1.15-.05 1.6-.5 1.75-1.75Z\" fill=\"currentColor\"/>";

const GDOC_TILE_SVG: const u8[:] = "<path d=\"M6 2h8.5L20 7.5V20a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2Z\" fill=\"currentColor\"/><path d=\"M14.5 2 20 7.5h-4a1.5 1.5 0 0 1-1.5-1.5Z\" fill=\"#A1C2FA\"/><path d=\"M8 11h8v1.4H8zm0 3h8v1.4H8zm0 3h5.5v1.4H8z\" fill=\"#ffffff\"/>";

const FILE_DOC_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" fill-opacity=\"0.45\"/><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"/><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"/>";

const FILE_SHEET_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" fill-opacity=\"0.45\"/><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"/><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"/><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"/><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"/><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"/>";

// --- Public Data Model (1:1 parity with agent_run.rs) ---

enum RunPhase {
    Running,
    Waiting,
    Done,
    Stopped,
}

enum RunStepStatus {
    Pending,
    Active,
    Waiting,
    Done,
    Failed,
    Skipped,
}

enum ApprovalRisk {
    Low,
    Medium,
    High,
}

enum ApprovalDecision {
    Pending,
    Approved,
    Denied,
}

struct RunToolCall {
    id: const u8[:] = "",
    app: const u8[:] = "",
    name: const u8[:] = "",
    summary: const u8[:] = "",
    duration: const u8[:] = "",
    done: bool = false,
    args: const u8[:] = "",
    result: const u8[:] = "",
}

struct ApprovalDetail {
    key: const u8[:] = "",
    value: const u8[:] = "",
}

struct RunApproval {
    present: bool = false,
    title: const u8[:] = "",
    description: const u8[:] = "",
    tool: const u8[:] = "",
    app: const u8[:] = "",
    risk: ApprovalRisk = ApprovalRisk.Medium,
    details: ApprovalDetail[..6] = [],
    decision: ApprovalDecision = ApprovalDecision.Pending,
}

struct RunStep {
    id: const u8[:] = "",
    title: const u8[:] = "",
    detail: const u8[:] = "",
    tool: const u8[:] = "",
    duration: const u8[:] = "",
    status: RunStepStatus = RunStepStatus.Pending,
    calls: RunToolCall[..6] = [],
    approval: RunApproval = RunApproval {},
}

enum DiffHunkState {
    Pending,
    Accepted,
    Rejected,
}

struct DraftToken {
    is_hunk: bool = false,
    plain: const u8[:] = "",
    index: i64 = 0,
    deleted: const u8[:] = "",
    inserted: const u8[:] = "",
    state: DiffHunkState = DiffHunkState.Pending,
}

fn token_plain(text: const u8[:]) -> DraftToken {
    DraftToken { is_hunk: false, plain: text }
}

fn token_hunk(index: i64, deleted: const u8[:], inserted: const u8[:], state: DiffHunkState = DiffHunkState.Pending) -> DraftToken {
    DraftToken { is_hunk: true, index: index, deleted: deleted, inserted: inserted, state: state }
}

struct RunDraft {
    label: const u8[:] = "",
    tokens: DraftToken[..32] = [],
}

fn pending_count(d: const RunDraft&) -> i64 {
    var cnt: i64 = 0;
    for tok in d.tokens {
        if tok.is_hunk && tok.state == DiffHunkState.Pending { cnt += 1; }
    }
    cnt
}

fn total_hunks(d: const RunDraft&) -> i64 {
    var cnt: i64 = 0;
    for tok in d.tokens {
        if tok.is_hunk { cnt += 1; }
    }
    cnt
}

fn accept_hunk(d: RunDraft&, index: i64) {
    for i in 0..d.tokens.len {
        if d.tokens[i].is_hunk && d.tokens[i].index == index {
            d.tokens[i].state = DiffHunkState.Accepted;
        }
    }
}

fn reject_hunk(d: RunDraft&, index: i64) {
    for i in 0..d.tokens.len {
        if d.tokens[i].is_hunk && d.tokens[i].index == index {
            d.tokens[i].state = DiffHunkState.Rejected;
        }
    }
}

fn accept_all(d: RunDraft&) {
    for i in 0..d.tokens.len {
        if d.tokens[i].is_hunk && d.tokens[i].state == DiffHunkState.Pending {
            d.tokens[i].state = DiffHunkState.Accepted;
        }
    }
}

fn reject_all(d: RunDraft&) {
    for i in 0..d.tokens.len {
        if d.tokens[i].is_hunk && d.tokens[i].state == DiffHunkState.Pending {
            d.tokens[i].state = DiffHunkState.Rejected;
        }
    }
}

fn reset_all(d: RunDraft&) {
    for i in 0..d.tokens.len {
        if d.tokens[i].is_hunk {
            d.tokens[i].state = DiffHunkState.Pending;
        }
    }
}

fn original_text(d: const RunDraft&) -> u8[>..] {
    var out: u8[>..] = [];
    for tok in d.tokens {
        if tok.is_hunk { out.append(tok.deleted); }
        else { out.append(tok.plain); }
    }
    out
}

fn suggested_text(d: const RunDraft&) -> u8[>..] {
    var out: u8[>..] = [];
    for tok in d.tokens {
        if tok.is_hunk { out.append(tok.inserted); }
        else { out.append(tok.plain); }
    }
    out
}

fn committed_text(d: const RunDraft&) -> u8[>..] {
    var out: u8[>..] = [];
    for tok in d.tokens {
        if !tok.is_hunk {
            out.append(tok.plain);
        } else if tok.state == DiffHunkState.Accepted {
            out.append(tok.inserted);
        } else {
            out.append(tok.deleted);
        }
    }
    out
}

enum RunFileKind {
    Document,
    Sheet,
    Image,
}

struct SheetRow {
    cells: const u8[:][..6] = [],
}

struct RunFileArtifact {
    name: const u8[:] = "",
    kind: RunFileKind = RunFileKind.Document,
    subtitle: const u8[:] = "",
    heading: const u8[:] = "",
    paragraphs: const u8[:][..6] = [],
    bullets: const u8[:][..6] = [],
    sheet_headers: const u8[:][..6] = [],
    sheet_rows: SheetRow[..8] = [],
}

enum AgentRunEventKind {
    Navigate,
    Approved,
    Denied,
    Stopped,
    Completed,
    FileOpened,
}

struct AgentRunEvent {
    kind: AgentRunEventKind = AgentRunEventKind.Navigate,
    payload: const u8[:] = "",
}

struct InspectorTab {
    is_file: bool = false,
    file_idx: i64 = 0,
}

fn tab_needs_input() -> InspectorTab { InspectorTab { is_file: false, file_idx: 0 } }
fn tab_file(idx: i64) -> InspectorTab { InspectorTab { is_file: true, file_idx: idx } }

// --- Run State Machine Free Functions (1:1 parity with agent_run.rs:333-412) ---

fn advance_run_step(steps: RunStep[:]) -> RunPhase {
    for i in 0..steps.len {
        if steps[i].status == RunStepStatus.Active {
            for ci in 0..steps[i].calls.len {
                steps[i].calls[ci].done = true;
            }
            steps[i].status = RunStepStatus.Done;
            break;
        }
    }

    var next_idx: i64 = -1;
    for i in 0..steps.len {
        if steps[i].status == RunStepStatus.Pending {
            next_idx = i;
            break;
        }
    }
    if next_idx < 0 {
        return RunPhase.Done;
    }

    if steps[next_idx].approval.present && steps[next_idx].approval.decision == ApprovalDecision.Pending {
        steps[next_idx].status = RunStepStatus.Waiting;
        return RunPhase.Waiting;
    }

    steps[next_idx].status = RunStepStatus.Active;
    if steps[next_idx].calls.len > 0 {
        steps[next_idx].calls[0].done = true;
    }
    RunPhase.Running
}

fn approve_waiting_step(steps: RunStep[:], step_id: const u8[:] = "") -> bool, const u8[:], RunPhase {
    var idx: i64 = -1;
    for i in 0..steps.len {
        if steps[i].status == RunStepStatus.Waiting && (step_id.len == 0 || steps[i].id == step_id) {
            idx = i;
            break;
        }
    }
    if idx < 0 {
        return false, "", RunPhase.Running;
    }
    let resolved_id = steps[idx].id;
    if steps[idx].approval.present {
        steps[idx].approval.decision = ApprovalDecision.Approved;
    }
    for ci in 0..steps[idx].calls.len {
        steps[idx].calls[ci].done = true;
    }
    steps[idx].status = RunStepStatus.Done;

    var next_idx: i64 = -1;
    for i in 0..steps.len {
        if steps[i].status == RunStepStatus.Pending {
            next_idx = i;
            break;
        }
    }
    if next_idx < 0 {
        return true, resolved_id, RunPhase.Done;
    }
    if steps[next_idx].approval.present && steps[next_idx].approval.decision == ApprovalDecision.Pending {
        steps[next_idx].status = RunStepStatus.Waiting;
        return true, resolved_id, RunPhase.Waiting;
    }
    steps[next_idx].status = RunStepStatus.Active;
    return true, resolved_id, RunPhase.Running;
}

fn deny_waiting_step(steps: RunStep[:], step_id: const u8[:] = "") -> bool, const u8[:] {
    var idx: i64 = -1;
    for i in 0..steps.len {
        if steps[i].status == RunStepStatus.Waiting && (step_id.len == 0 || steps[i].id == step_id) {
            idx = i;
            break;
        }
    }
    if idx < 0 {
        return false, "";
    }
    let resolved_id = steps[idx].id;
    if steps[idx].approval.present {
        steps[idx].approval.decision = ApprovalDecision.Denied;
    }
    steps[idx].status = RunStepStatus.Failed;
    return true, resolved_id;
}

// --- Canonical Default Data (1:1 verbatim from agent_run.rs:415-689) ---

fn default_run_steps() -> RunStep[..8] {
    var out: RunStep[..8] = [];
    out.push(RunStep {
        id: "step-1",
        title: "Pull Q3 revenue and churn",
        detail: "From Stripe, July to September",
        tool: "stripe.query",
        duration: "1.3s",
        status: RunStepStatus.Active,
        calls: [
            RunToolCall {
                id: "c1-rev",
                app: "stripe",
                name: "stripe.query",
                summary: "Revenue by month, Q3",
                duration: "700ms",
                done: true,
                args: "{\n  \"metric\": \"net_revenue\",\n  \"period\": \"2026-Q3\",\n  \"group_by\": \"month\"\n}",
                result: "{\n  \"jul\": \"$1.31M\",\n  \"aug\": \"$1.42M\",\n  \"sep\": \"$1.57M\",\n  \"q3_total\": \"$4.30M\",\n  \"yoy_growth\": \"21%\"\n}",
            },
            RunToolCall {
                id: "c1-churn",
                app: "stripe",
                name: "stripe.query",
                summary: "Customer churn, Q3",
                duration: "0.1s",
                done: false,
                args: "{\n  \"metric\": \"logo_churn\",\n  \"segment\": \"enterprise\",\n  \"period\": \"2026-Q3\"\n}",
                result: "{\n  \"churn_rate\": \"1.8%\",\n  \"new_enterprise_customers\": 6\n}",
            },
        ],
    });
    out.push(RunStep {
        id: "step-2",
        title: "Read last quarter's board memo",
        detail: "Keeps the structure the board knows",
        tool: "search",
        duration: "0.9s",
        status: RunStepStatus.Pending,
        calls: [
            RunToolCall {
                id: "c2-drive",
                app: "google drive",
                name: "drive.search",
                summary: "Board memo – Q2",
                duration: "480ms",
                done: false,
                args: "{\n  \"query\": \"Board memo Q2\",\n  \"folder\": \"Board Updates\"\n}",
                result: "{\n  \"file_id\": \"doc_q2_board\",\n  \"name\": \"Board memo – Q2\"\n}",
            },
            RunToolCall {
                id: "c2-doc",
                app: "gdoc",
                name: "docs.read",
                summary: "Outline and KPI baseline",
                duration: "420ms",
                done: false,
                args: "{\n  \"doc_id\": \"doc_q2_board\"\n}",
                result: "{\n  \"sections\": [\"Revenue\", \"Retention\", \"Q4 Outlook\"]\n}",
            },
        ],
    });
    out.push(RunStep {
        id: "step-3",
        title: "Update the memo draft",
        detail: "Revenue, churn and the Q4 outlook",
        tool: "docs.write",
        duration: "1.4s",
        status: RunStepStatus.Pending,
        calls: [
            RunToolCall {
                id: "c3-write",
                app: "gdoc",
                name: "docs.write",
                summary: "Rewrote Revenue & Q4 outlook section",
                duration: "860ms",
                done: false,
                args: "{\n  \"file\": \"board-memo-q3.md\",\n  \"section\": \"Revenue\"\n}",
                result: "{\n  \"hunks\": 9,\n  \"status\": \"draft_ready\"\n}",
            },
            RunToolCall {
                id: "c3-chart",
                app: "google drive",
                name: "sheets.export_chart",
                summary: "Exported churn-chart.png from q3-revenue.csv",
                duration: "540ms",
                done: false,
                args: "{\n  \"source\": \"q3-revenue.csv\",\n  \"target\": \"churn-chart.png\"\n}",
                result: "{\n  \"saved\": \"churn-chart.png\",\n  \"resolution\": \"1200x680\"\n}",
            },
        ],
    });
    out.push(RunStep {
        id: "step-4",
        title: "Send the draft to Maya",
        detail: "Needs your approval first",
        tool: "gmail.send",
        duration: "0.5s",
        status: RunStepStatus.Pending,
        calls: [
            RunToolCall {
                id: "c4-gmail",
                app: "gmail",
                name: "gmail.send",
                summary: "Email Q3 board memo draft to Maya Lin",
                duration: "520ms",
                done: false,
                args: "{\n  \"to\": \"maya@acme.com\",\n  \"subject\": \"Q3 board memo – draft for review\",\n  \"attachments\": [\"board-memo-q3.md\", \"churn-chart.png\"]\n}",
                result: "{\n  \"message_id\": \"msg_q3_9941\",\n  \"status\": \"sent\"\n}",
            },
        ],
        approval: RunApproval {
            present: true,
            title: "Send Q3 board memo draft to Maya",
            description: "Emails maya@acme.com with board-memo-q3.md attached",
            tool: "gmail.send",
            app: "gmail",
            risk: ApprovalRisk.Medium,
            details: [
                ApprovalDetail { key: "To", value: "Maya Lin <maya@acme.com>" },
                ApprovalDetail { key: "Subject", value: "Q3 board memo – draft for review" },
                ApprovalDetail { key: "Files", value: "board-memo-q3.md, churn-chart.png" },
            ],
            decision: ApprovalDecision.Pending,
        },
    });
    out.push(RunStep {
        id: "step-5",
        title: "Book a review with Maya",
        detail: "30 minutes before the board meeting",
        tool: "calendar.create",
        duration: "0.8s",
        status: RunStepStatus.Pending,
        calls: [
            RunToolCall {
                id: "c5-cal",
                app: "google calendar",
                name: "calendar.create",
                summary: "Hold 30m board memo review with Maya",
                duration: "780ms",
                done: false,
                args: "{\n  \"attendees\": [\"maya@acme.com\", \"alex@acme.com\"],\n  \"duration_min\": 30,\n  \"slot\": \"Thu 10:00 AM\"\n}",
                result: "{\n  \"event_id\": \"cal_8820\",\n  \"status\": \"confirmed\"\n}",
            },
        ],
    });
    out
}

fn default_run_draft() -> RunDraft {
    RunDraft {
        label: "Board memo – Q3 · Revenue",
        tokens: [
            token_plain("Revenue grew "),
            token_hunk(0, "18", "21"),
            token_plain("% in Q3 to $4."),
            token_hunk(1, "2M", "3M"),
            token_plain(", "),
            token_hunk(2, "mostly ", ""),
            token_plain("driven by "),
            token_hunk(3, "", "six "),
            token_plain("new enterprise customers. Churn "),
            token_hunk(4, "stayed flat at 2.", "fell to 1.8"),
            token_plain("%, and "),
            token_hunk(5, "we expect ", ""),
            token_plain("the pipeline "),
            token_hunk(6, "to carry into", "supports raising"),
            token_plain(" the Q4 "),
            token_hunk(7, "without changes to the plan", "target"),
            token_plain(" "),
            token_hunk(8, "", "by 5%"),
            token_plain("."),
        ],
    }
}

fn default_run_files() -> RunFileArtifact[..6] {
    var out: RunFileArtifact[..6] = [];
    out.push(RunFileArtifact {
        name: "board-memo-q3.md",
        kind: RunFileKind.Document,
        subtitle: "Markdown · Updated just now",
        heading: "Board memo – Q3",
        paragraphs: [
            "Revenue grew 21% in Q3 to $4.3M, driven by six new enterprise customers. Churn fell to 1.8%, and the pipeline supports raising the Q4 target by 5%.",
            "Net dollar retention reached 118% across annual cohorts following the shared-folders rollout.",
        ],
        bullets: [
            "Q3 net revenue: $4.30M (+21% YoY)",
            "Enterprise logo churn: 1.8% (-20 bps QoQ)",
            "Proposed Q4 ARR target increase: +5%",
        ],
    });
    out.push(RunFileArtifact {
        name: "q3-revenue.csv",
        kind: RunFileKind.Sheet,
        subtitle: "Spreadsheet · 4 rows × 4 columns",
        heading: "Q3 Revenue Breakdown",
        sheet_headers: ["Month", "Net Revenue", "New Logos", "Logo Churn"],
        sheet_rows: [
            SheetRow { cells: ["July", "$1,310,000", "1", "2.0%"] },
            SheetRow { cells: ["August", "$1,420,000", "2", "1.9%"] },
            SheetRow { cells: ["September", "$1,570,000", "3", "1.8%"] },
            SheetRow { cells: ["Q3 Total", "$4,300,000", "6", "1.8%"] },
        ],
    });
    out.push(RunFileArtifact {
        name: "churn-chart.png",
        kind: RunFileKind.Image,
        subtitle: "PNG Chart · 1200 × 680",
        heading: "Enterprise Logo Churn (Q1–Q3)",
        paragraphs: [
            "Quarterly enterprise churn trend exported from Stripe billing cohorts.",
        ],
    });
    out
}

// --- Screen Struct, Builders & Runtime API ---

struct AgentRunScreen {
    id_str: const u8[:] = "agent-run",
    shell: kui::AppShell = kui::AppShell {
        id_str: "agent-run-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Chat,
        active_nav: 2,
        side_cards: true,
        has_work_area: true,
        panel_open: true,
        panel_width: 316.0,
        sidebar_width: 272.0,
        ..
    },
    standalone: bool = false,
    workspace: const u8[:] = "Acme",
    user_name: const u8[:] = "Alex Morgan",
    user_email: const u8[:] = "alex@acme.ai",
    title: const u8[:] = "Prepare the Q3 board update",
    agent: const u8[:] = "Board prep",
    auto_run: bool = true,
    loading: bool = false,
    empty: bool = false,
    phase: RunPhase = RunPhase.Running,
    steps: RunStep[..8] = [],
    draft: RunDraft = RunDraft {},
    files: RunFileArtifact[..6] = [],
    selected_hunk: i64 = -1,
    last_selected_hunk: i64 = 0,
    collapsed_groups: const u8[:][..8] = [],
    expanded_calls: const u8[:][..16] = [],
    copied_key: u64 = 0,
    copied_at: f64 = -100.0,
    toast: kui::ProToastTimer = kui::ProToastTimer { started: -100.0 },
    toast_msg: const u8[:] = "",
    tabs: InspectorTab[..8] = [],
    active_tab: i64 = 0,
    sel_row: i64 = 0,
    sel_col: i64 = 1,
    options_open: bool = false,
    started_at: f64 = -1.0,
    elapsed_secs_frozen: i64 = -1,
    last_advanced_stage: i64 = 0,
    last_loader_title: const u8[:] = "",
    events: AgentRunEvent[..16] = [],
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn new(id: const u8[:] = "agent-run") -> AgentRunScreen {
    var sh = kui::app_shell_new("agent-run-shell", kui::AppShellLayout.Inset);
    kui::app_shell_apply_preset(sh, kui::AppShellPreset.Chat);
    sh = sh
        .app_shell_with_workspace("Acme")
        .app_shell_with_active(2)
        .app_shell_with_side_cards(true)
        .app_shell_with_work_area(true, true)
        .app_shell_with_panel_width(316.0);
    var init_tabs: InspectorTab[..8] = [];
    init_tabs.push(tab_needs_input());
    AgentRunScreen {
        id_str: id,
        shell: sh,
        steps: default_run_steps(),
        draft: default_run_draft(),
        files: default_run_files(),
        tabs: init_tabs,
        ..
    }
}

fn with_standalone(s: AgentRunScreen, standalone: bool) -> AgentRunScreen {
    AgentRunScreen { standalone: standalone, ..s }
}

fn with_title(s: AgentRunScreen, title: const u8[:]) -> AgentRunScreen {
    AgentRunScreen { title: title, ..s }
}

fn with_agent(s: AgentRunScreen, agent: const u8[:]) -> AgentRunScreen {
    AgentRunScreen { agent: agent, ..s }
}

fn with_workspace(s: AgentRunScreen, workspace: const u8[:]) -> AgentRunScreen {
    var out = s;
    out.workspace = workspace;
    out.shell = out.shell.app_shell_with_workspace(workspace);
    out
}

fn with_user(s: AgentRunScreen, name: const u8[:], email: const u8[:]) -> AgentRunScreen {
    AgentRunScreen { user_name: name, user_email: email, ..s }
}

fn with_steps(s: AgentRunScreen, steps: const RunStep[:]) -> AgentRunScreen {
    var out = s;
    out.steps.resize(0);
    let n = min(steps.len, 8);
    for i in 0..n { out.steps.push(steps[i]); }
    out
}

fn with_draft(s: AgentRunScreen, draft: RunDraft) -> AgentRunScreen {
    AgentRunScreen { draft: draft, ..s }
}

fn with_files(s: AgentRunScreen, files: const RunFileArtifact[:]) -> AgentRunScreen {
    var out = s;
    out.files.resize(0);
    let n = min(files.len, 6);
    for i in 0..n { out.files.push(files[i]); }
    out
}

fn with_auto_run(s: AgentRunScreen, auto_run: bool) -> AgentRunScreen {
    AgentRunScreen { auto_run: auto_run, ..s }
}

fn with_loading(s: AgentRunScreen, loading: bool) -> AgentRunScreen {
    AgentRunScreen { loading: loading, ..s }
}

fn with_empty(s: AgentRunScreen, empty: bool) -> AgentRunScreen {
    AgentRunScreen { empty: empty, ..s }
}

fn set_loading(s: AgentRunScreen&, loading: bool) {
    s.loading = loading;
}

fn set_empty(s: AgentRunScreen&, empty: bool) {
    s.empty = empty;
}

fn phase(s: const AgentRunScreen&) -> RunPhase {
    s.phase
}

fn emit(s: AgentRunScreen&, kind: AgentRunEventKind, payload: const u8[:] = "") {
    if s.events.len < 16 {
        s.events.push(AgentRunEvent { kind: kind, payload: payload });
    }
}

fn show_toast(s: AgentRunScreen&, message: const u8[:]) {
    s.toast = kui::ProToastTimer { started: kui_ui::now_secs(), paused: 0.0, hover_start: -1.0 };
    s.toast_msg = message;
}

fn current_elapsed_secs(s: const AgentRunScreen&) -> i64 {
    if s.elapsed_secs_frozen >= 0 {
        return s.elapsed_secs_frozen;
    }
    if s.started_at < 0.0 {
        return 1;
    }
    let dt = max(0.0, kui_ui::now_secs() - s.started_at);
    1 + (dt as i64)
}

fn ensure_needs_input_tab(s: AgentRunScreen&) {
    for t in s.tabs {
        if !t.is_file { return; }
    }
    if s.tabs.len < 8 {
        var next_tabs: InspectorTab[..8] = [];
        next_tabs.push(tab_needs_input());
        for t in s.tabs { next_tabs.push(t); }
        s.tabs = next_tabs;
    } else {
        s.tabs[0] = tab_needs_input();
    }
}

fn approve(s: AgentRunScreen&, step_id: const u8[:] = "") {
    let ok, resolved_id, next_phase = approve_waiting_step(s.steps, step_id);
    if !ok { return; }
    s.phase = next_phase;
    s.started_at = kui_ui::now_secs();
    s.last_advanced_stage = 0;
    if next_phase == RunPhase.Done {
        s.elapsed_secs_frozen = s.current_elapsed_secs();
        s.emit(AgentRunEventKind.Approved, resolved_id);
        s.emit(AgentRunEventKind.Completed, "");
    } else {
        s.elapsed_secs_frozen = -1;
        s.emit(AgentRunEventKind.Approved, resolved_id);
    }
}

fn deny(s: AgentRunScreen&, step_id: const u8[:] = "") {
    let ok, resolved_id = deny_waiting_step(s.steps, step_id);
    if !ok { return; }
    s.phase = RunPhase.Stopped;
    s.elapsed_secs_frozen = s.current_elapsed_secs();
    s.emit(AgentRunEventKind.Denied, resolved_id);
}

fn stop_run(s: AgentRunScreen&) {
    if s.phase == RunPhase.Done || s.phase == RunPhase.Stopped { return; }
    s.phase = RunPhase.Stopped;
    s.elapsed_secs_frozen = s.current_elapsed_secs();
    s.emit(AgentRunEventKind.Stopped, "");
}

fn restart_run(s: AgentRunScreen&) {
    s.steps = default_run_steps();
    s.phase = RunPhase.Running;
    s.started_at = kui_ui::now_secs();
    s.elapsed_secs_frozen = -1;
    s.last_advanced_stage = 0;
    s.options_open = false;
}

fn open_file_tab(s: AgentRunScreen&, file_index: i64) {
    if file_index < 0 || file_index >= s.files.len { return; }
    var found: i64 = -1;
    for i in 0..s.tabs.len {
        if s.tabs[i].is_file && s.tabs[i].file_idx == file_index {
            found = i;
            break;
        }
    }
    if found >= 0 {
        s.active_tab = found;
    } else if s.tabs.len < 8 {
        s.tabs.push(tab_file(file_index));
        s.active_tab = s.tabs.len - 1;
    } else {
        s.tabs[s.tabs.len - 1] = tab_file(file_index);
        s.active_tab = s.tabs.len - 1;
    }
    kui::app_shell_set_panel_open(s.shell, true);
    s.emit(AgentRunEventKind.FileOpened, s.files[file_index].name);
}

fn close_inspector_tab(s: AgentRunScreen&, tab_idx: i64) {
    if tab_idx < 0 || tab_idx >= s.tabs.len { return; }
    var next_tabs: InspectorTab[..8] = [];
    for i in 0..s.tabs.len {
        if i != tab_idx { next_tabs.push(s.tabs[i]); }
    }
    s.tabs = next_tabs;
    if s.tabs.len == 0 {
        s.tabs.push(tab_needs_input());
        s.active_tab = 0;
        kui::app_shell_set_panel_open(s.shell, false);
    } else if s.active_tab >= s.tabs.len {
        s.active_tab = s.tabs.len - 1;
    }
}

fn is_group_collapsed(s: const AgentRunScreen&, step_id: const u8[:]) -> bool {
    for g in s.collapsed_groups {
        if g == step_id { return true; }
    }
    false
}

fn toggle_group(s: AgentRunScreen&, step_id: const u8[:]) {
    var next: const u8[:][..8] = [];
    var removed = false;
    for g in s.collapsed_groups {
        if g == step_id { removed = true; }
        else { next.push(g); }
    }
    if !removed && next.len < 8 {
        next.push(step_id);
    }
    s.collapsed_groups = next;
}

fn is_call_expanded(s: const AgentRunScreen&, call_id: const u8[:]) -> bool {
    for c in s.expanded_calls {
        if c == call_id { return true; }
    }
    false
}

fn toggle_call(s: AgentRunScreen&, call_id: const u8[:]) {
    var next: const u8[:][..16] = [];
    var removed = false;
    for c in s.expanded_calls {
        if c == call_id { removed = true; }
        else { next.push(c); }
    }
    if !removed && next.len < 16 {
        next.push(call_id);
    }
    s.expanded_calls = next;
}

fn tick_auto_run(s: AgentRunScreen&, ui: kui_ui::Ui&) {
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
    }
    if !s.auto_run || s.loading || s.empty || s.phase != RunPhase.Running {
        return;
    }
    let elapsed_ms = max(0.0, (kui_ui::now_secs() - s.started_at) * 1000.0);
    let stage = floor(elapsed_ms / 1800.0) as i64;
    while s.last_advanced_stage < stage && s.phase == RunPhase.Running {
        s.last_advanced_stage += 1;
        let next = advance_run_step(s.steps);
        s.phase = next;
        if next == RunPhase.Waiting {
            s.elapsed_secs_frozen = s.current_elapsed_secs();
            s.active_tab = 0;
            ensure_needs_input_tab(s);
        } else if next == RunPhase.Done {
            s.elapsed_secs_frozen = s.current_elapsed_secs();
            s.emit(AgentRunEventKind.Completed, "");
        }
    }
    if s.phase == RunPhase.Running {
        ui.request_animation_frame();
    }
}

// --- Shared Micro-Helpers & Charts ---

fn render_run_app_tile(ui: kui_ui::Ui&, app: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    if app == "gdoc" {
        let radius = max(5.0, min(8.0, side * 0.30));
        let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line_strong };
        return kui_ui::div(ui)
            .size(side)
            .flex_none()
            .rounded(radius)
            .bg(p.logo_tile)
            .border_1()
            .border_color(bdr)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::svg_el(ui, GDOC_TILE_SVG, round(side * 0.62), 24.0, kui_ui::rgb(0x4285f4)));
    }
    kui::pro_app_tile(ui, app, side)
}

fn render_file_chip_glyph(ui: kui_ui::Ui&, kind: RunFileKind, side: f32, p: kui::ProPalette) -> kui_ui::El {
    match kind {
        Document => kui_ui::svg_el(ui, FILE_DOC_SVG, side, 12.0, p.blue),
        Sheet => kui_ui::svg_el(ui, FILE_SHEET_SVG, side, 12.0, p.green),
        Image => kui_ui::svg_el(ui, FILE_DOC_SVG, side, 12.0, p.pink),
    }
}

fn action_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    style_kind: kui::ProBtnStyle = kui::ProBtnStyle.Secondary,
    height_px: f32 = 28.0,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let small = height_px <= 29.0;
    let pad_x = if small { 9.0 } else { 12.0 };
    let fs = if small { 12.5 } else { 13.0 };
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

fn action_btn_icon(
    ui: kui_ui::Ui&,
    eid: u64,
    icon: kui::ProIcon,
    label: const u8[:],
    style_kind: kui::ProBtnStyle = kui::ProBtnStyle.Secondary,
    height_px: f32 = 28.0,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let small = height_px <= 29.0;
    let pad_x = if small { 9.0 } else { 12.0 };
    let fs = if small { 12.5 } else { 13.0 };
    let isz = if small { 13.0 } else { 14.0 };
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

fn icon_btn(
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

// Multi-series trend canvas matching pro_chrome.rs `ProTrendCanvas` (min..max scaling,
// compare baseline series at 0.28 alpha, vertical gradient area fill at fill_alpha -> 0,
// and 1.75px primary stroke).
fn render_trend_chart(
    ui: kui_ui::Ui&,
    values: const f32[:],
    compare: const f32[:],
    w_px: f32,
    h_px: f32,
    stroke_color: kgpui::Hsla,
    fill_alpha: f32 = 0.18,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let w = max(8.0, w_px);
    let h = max(8.0, h_px);
    if values.len < 2 {
        return kui_ui::canvas_el(ui, w, h, dl.vertices);
    }

    var min_v: f32 = values[0];
    var max_v: f32 = values[0];
    for v in values {
        if v < min_v { min_v = v; }
        if v > max_v { max_v = v; }
    }
    for v in compare {
        if v < min_v { min_v = v; }
        if v > max_v { max_v = v; }
    }
    let span = max(0.001, max_v - min_v);
    let pad_y: f32 = 4.0;
    let inner_h = max(1.0, h - 2.0 * pad_y);

    // 1. Comparison baseline polyline (1.25px, opacity 0.28)
    if compare.len >= 2 {
        let denom_c = max(1, compare.len - 1) as f32;
        for i in 0..compare.len {
            let x = (i / denom_c) * w;
            let ty = 1.0 - kui_ui::clamp01((compare[i] - min_v) / span);
            let y = pad_y + ty * inner_h;
            if i == 0 { pb.move_to(kui_ui::point(x, y)); }
            else { pb.line_to(kui_ui::point(x, y)); }
        }
        pb.stroke_into(dl, 1.25, stroke_color.opacity(0.28), true);
    }

    // 2. Vertical linear-gradient area fill (fill_alpha at curve -> 0.0 at bottom)
    let denom_v = max(1, values.len - 1) as f32;
    if fill_alpha > 0.001 {
        let rgba = kui_ui::to_rgba(stroke_color);
        let start_v = dl.begin_tris();
        for i in 0..(values.len - 1) {
            let x0 = (i / denom_v) * w;
            let y0 = pad_y + (1.0 - kui_ui::clamp01((values[i] - min_v) / span)) * inner_h;
            let x1 = ((i + 1) / denom_v) * w;
            let y1 = pad_y + (1.0 - kui_ui::clamp01((values[i + 1] - min_v) / span)) * inner_h;
            let a0 = fill_alpha * kui_ui::clamp01(1.0 - y0 / h);
            let a1 = fill_alpha * kui_ui::clamp01(1.0 - y1 / h);
            dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: rgba.r, g: rgba.g, b: rgba.b, a: a0 });
            dl.vertices.push(kui_ui::PathVertex { x: x1, y: y1, r: rgba.r, g: rgba.g, b: rgba.b, a: a1 });
            dl.vertices.push(kui_ui::PathVertex { x: x1, y: h,  r: rgba.r, g: rgba.g, b: rgba.b, a: 0.0 });
            dl.vertices.push(kui_ui::PathVertex { x: x0, y: y0, r: rgba.r, g: rgba.g, b: rgba.b, a: a0 });
            dl.vertices.push(kui_ui::PathVertex { x: x1, y: h,  r: rgba.r, g: rgba.g, b: rgba.b, a: 0.0 });
            dl.vertices.push(kui_ui::PathVertex { x: x0, y: h,  r: rgba.r, g: rgba.g, b: rgba.b, a: 0.0 });
        }
        dl.end_tris(start_v);
    }

    // 3. Primary series polyline (1.75px stroke)
    pb.reset();
    for i in 0..values.len {
        let x = (i / denom_v) * w;
        let ty = 1.0 - kui_ui::clamp01((values[i] - min_v) / span);
        let y = pad_y + ty * inner_h;
        if i == 0 { pb.move_to(kui_ui::point(x, y)); }
        else { pb.line_to(kui_ui::point(x, y)); }
    }
    pb.stroke_into(dl, 1.75, stroke_color, true);

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

// --- Input & Event Dispatch (runs before render so state updates take effect on the same frame) ---

fn handle_keys(s: AgentRunScreen&, ui: kui_ui::Ui&) {
    if !s.standalone && (s.shell.cmd_open || s.shell.ws_menu_open || s.shell.user_menu_open || s.shell.mobile_side_open) {
        return;
    }
    var has_text_input = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput { has_text_input = true; break; }
    }
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if (ev.meta || ev.ctrl) && (k == "Return" || k == "Enter") {
                if s.phase == RunPhase.Waiting {
                    s.approve("");
                    s.show_toast(kui::tr(ui, "Approved", "已批准"));
                }
                return;
            }
            if k == "Escape" {
                if s.options_open {
                    s.options_open = false;
                } else if s.selected_hunk >= 0 {
                    s.selected_hunk = -1;
                } else if s.phase == RunPhase.Waiting {
                    s.deny("");
                    s.show_toast(kui::tr(ui, "Denied · run stopped", "已拒绝 · 运行已停止"));
                }
                return;
            }
            if k == "Left" || k == "ArrowLeft" {
                if s.tabs.len > 1 {
                    s.active_tab = if s.active_tab > 0 { s.active_tab - 1 } else { s.tabs.len - 1 };
                }
                return;
            }
            if k == "Right" || k == "ArrowRight" {
                if s.tabs.len > 1 {
                    s.active_tab = (s.active_tab + 1) % s.tabs.len;
                }
                return;
            }
            if k == "Backspace" || k == "Delete" {
                if s.active_tab > 0 {
                    s.close_inspector_tab(s.active_tab);
                }
                return;
            }
            if !has_text_input && !ev.ctrl && !ev.meta {
                if (k == "y" || k == "Y") && s.selected_hunk >= 0 {
                    s.draft.accept_hunk(s.selected_hunk);
                    s.selected_hunk = -1;
                    return;
                }
                if (k == "n" || k == "N") && s.selected_hunk >= 0 {
                    s.draft.reject_hunk(s.selected_hunk);
                    s.selected_hunk = -1;
                    return;
                }
            }
        } else if ev.kind == kui_ui::UiEventKind.TextInput {
            let cp = ev.codepoint;
            if (cp == 121 || cp == 89) && s.selected_hunk >= 0 {
                s.draft.accept_hunk(s.selected_hunk);
                s.selected_hunk = -1;
                return;
            }
            if (cp == 110 || cp == 78) && s.selected_hunk >= 0 {
                s.draft.reject_hunk(s.selected_hunk);
                s.selected_hunk = -1;
                return;
            }
        }
    }
}

fn find_waiting_step_index(s: const AgentRunScreen&) -> i64 {
    for i in 0..s.steps.len {
        let st = s.steps[i];
        if st.status == RunStepStatus.Waiting || (st.approval.present && st.approval.decision != ApprovalDecision.Pending) {
            return i;
        }
    }
    -1
}

fn update(s: AgentRunScreen&, ui: kui_ui::Ui&, base: u64) {
    s.events.resize(0);
    s.tick_auto_run(ui);
    s.handle_keys(ui);

    // Top bar & empty CTA clicks
    if ui.was_clicked(key(base, "crumb-runs")) {
        s.emit(AgentRunEventKind.Navigate, "Runs");
    }
    if ui.was_clicked(key(base, "empty-new-run")) {
        s.emit(AgentRunEventKind.Navigate, "Chat");
    }
    if ui.was_clicked(key(base, "stop-run-btn")) {
        s.stop_run();
        s.show_toast(kui::tr(ui, "Run stopped", "运行已停止"));
    }
    if ui.was_clicked(key(base, "restart-run-btn")) {
        s.restart_run();
    }
    if ui.was_clicked(key(base, "run-more-btn")) {
        s.options_open = !s.options_open;
    }
    if ui.was_clicked(key(base, "opt-replay")) {
        s.restart_run();
    }
    if ui.was_clicked(key(base, "opt-skip-approval")) {
        while s.phase == RunPhase.Running {
            s.phase = advance_run_step(s.steps);
        }
        if s.phase == RunPhase.Waiting || s.phase == RunPhase.Done {
            s.elapsed_secs_frozen = s.current_elapsed_secs();
        }
        s.options_open = false;
        s.active_tab = 0;
        ensure_needs_input_tab(s);
        kui::app_shell_set_panel_open(s.shell, true);
    }
    if ui.was_clicked(key(base, "opt-open-panel")) {
        let open = kui::app_shell_is_panel_open(s.shell);
        kui::app_shell_set_panel_open(s.shell, !open);
        s.options_open = false;
    }
    if ui.was_clicked(key(base, "focus-approval-link")) {
        ensure_needs_input_tab(s);
        s.active_tab = 0;
        kui::app_shell_set_panel_open(s.shell, true);
    }

    // Activity group toggles, call card toggles, and clipboard copies
    let grp_base = key(base, "grp-head");
    let call_base = key(base, "rcall-head");
    let cpa_base = key(base, "cp-args");
    let cpr_base = key(base, "cp-res");
    for si in 0..s.steps.len {
        let step_id = s.steps[si].id;
        if ui.was_clicked(kui_ui::eid_child(grp_base, step_id)) {
            s.toggle_group(step_id);
        }
        for ci in 0..s.steps[si].calls.len {
            let cid = s.steps[si].calls[ci].id;
            if ui.was_clicked(kui_ui::eid_child(call_base, cid)) {
                s.toggle_call(cid);
            }
            let cpa_id = kui_ui::eid_child(cpa_base, cid);
            if ui.was_clicked(cpa_id) {
                let _ = kui::clipboard_write(ui, s.steps[si].calls[ci].args);
                s.copied_key = cpa_id;
                s.copied_at = kui_ui::now_secs();
                s.show_toast(kui::tr(ui, "Copied arguments", "已复制调用参数"));
            }
            let cpr_id = kui_ui::eid_child(cpr_base, cid);
            if ui.was_clicked(cpr_id) {
                let _ = kui::clipboard_write(ui, s.steps[si].calls[ci].result);
                s.copied_key = cpr_id;
                s.copied_at = kui_ui::now_secs();
                s.show_toast(kui::tr(ui, "Copied result", "已复制返回结果"));
            }
        }
    }

    // Approval card Approve / Deny clicks
    let w_idx = find_waiting_step_index(s);
    if w_idx >= 0 && s.steps[w_idx].approval.present && s.steps[w_idx].approval.decision == ApprovalDecision.Pending {
        let w_step_id = s.steps[w_idx].id;
        if ui.was_clicked(key(base, "ask-deny")) {
            s.deny(w_step_id);
            s.show_toast(kui::tr(ui, "Denied · run stopped", "已拒绝 · 运行已停止"));
        } else if ui.was_clicked(key(base, "ask-approve")) {
            s.approve(w_step_id);
            s.show_toast(kui::tr(ui, "Approved · continuing run", "已批准 · 继续运行"));
        }
    }

    // Inline draft diff hunk clicks & review actions
    let hunk_base = key(base, "hunk");
    for tok in s.draft.tokens {
        if tok.is_hunk && tok.state == DiffHunkState.Pending {
            let hid = kui_ui::eid_index(hunk_base, tok.index);
            if ui.was_clicked(hid) {
                s.selected_hunk = if s.selected_hunk == tok.index { -1 } else { tok.index };
                if s.selected_hunk >= 0 {
                    s.last_selected_hunk = s.selected_hunk;
                }
            }
        }
    }
    if ui.was_clicked(key(base, "hunk-rej")) {
        let target_h = if s.selected_hunk >= 0 { s.selected_hunk } else { s.last_selected_hunk };
        s.draft.reject_hunk(target_h);
        s.selected_hunk = -1;
    }
    if ui.was_clicked(key(base, "hunk-acc")) {
        let target_h = if s.selected_hunk >= 0 { s.selected_hunk } else { s.last_selected_hunk };
        s.draft.accept_hunk(target_h);
        s.selected_hunk = -1;
    }
    if ui.was_clicked(key(base, "dfc-reject-all")) {
        s.draft.reject_all();
        s.selected_hunk = -1;
        s.show_toast(kui::tr(ui, "Rejected all changes", "已拒绝全部修改"));
    }
    if ui.was_clicked(key(base, "dfc-accept-all")) {
        s.draft.accept_all();
        s.selected_hunk = -1;
        s.show_toast(kui::tr(ui, "Accepted all changes", "已接受全部修改"));
    }
    if ui.was_clicked(key(base, "dfc-undo")) {
        s.draft.reset_all();
        s.selected_hunk = -1;
    }

    // Deliverable file chips
    let fchip_base = key(base, "fchip");
    for fi in 0..s.files.len {
        if ui.was_clicked(kui_ui::eid_index(fchip_base, fi)) {
            s.open_file_tab(fi);
        }
    }

    // Inspector tab switching & closing
    let itab_base = key(base, "itab");
    let itab_x_base = key(base, "itab-x");
    for ti in 0..s.tabs.len {
        if ui.was_clicked(kui_ui::eid_index(itab_x_base, ti)) {
            s.close_inspector_tab(ti);
            break;
        }
        if ui.was_clicked(kui_ui::eid_index(itab_base, ti)) {
            s.active_tab = ti;
        }
    }

    // Spreadsheet cell selection
    let cur_tab_idx = if s.tabs.len > 0 { min(s.active_tab, s.tabs.len - 1) } else { 0 };
    if s.tabs.len > 0 && s.tabs[cur_tab_idx].is_file {
        let fi = s.tabs[cur_tab_idx].file_idx;
        if fi >= 0 && fi < s.files.len && s.files[fi].kind == RunFileKind.Sheet {
            let cell_base = key(base, "cell");
            for ri in 0..s.files[fi].sheet_rows.len {
                for ci in 0..s.files[fi].sheet_rows[ri].cells.len {
                    if ui.was_clicked(kui_ui::eid_index(cell_base, ri * 8 + ci)) {
                        s.sel_row = ri;
                        s.sel_col = ci;
                    }
                }
            }
        }
    }
}

// --- Sub-Renderers (1:1 parity with agent_run.rs) ---

fn render_call_card(
    s: const AgentRunScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    call: const RunToolCall&,
    spin_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_open = s.is_call_expanded(call.id);
    let head_id = kui_ui::eid_child(key(base, "rcall-head"), call.id);
    let fold_id = kui_ui::eid_child(key(base, "rcall-fold"), call.id);
    let phase_id = kui_ui::eid_child(key(base, "rcall-phase"), call.id);
    let cpa_id = kui_ui::eid_child(key(base, "cp-args"), call.id);
    let cpr_id = kui_ui::eid_child(key(base, "cp-res"), call.id);

    let now = kui_ui::now_secs();
    let args_copied = s.copied_key == cpa_id && (now - s.copied_at) < 1.6;
    let res_copied = s.copied_key == cpr_id && (now - s.copied_at) < 1.6;
    if args_copied || res_copied {
        ui.request_animation_frame();
    }

    let status_mark = if call.done {
        kui::pro_check_draw(ui, kui_ui::eid_child(key(base, "rcall-chk"), call.id), true, 14.0, false, p.blue)
    } else {
        kui::pro_progress_ring(ui, 0.30 + 0.55 * spin_phase, 14.0, p.blue, 1.6)
    };

    let head = kui_ui::div(ui)
        .id_u64(head_id)
        .role(kgpui::Role.Button)
        .aria_label(str(call.name, " — ", call.summary))
        .tab_index(0)
        .expanded(is_open)
        .min_h(42.0)
        .px_pad(12.0)
        .flex_row()
        .items_center()
        .gap(9.0)
        .cursor_pointer()
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .child(render_run_app_tile(ui, call.app, 20.0, p))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(8.0)
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, call.name)
                        .flex_none()
                        .whitespace_nowrap()
                        .font_mono()
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.strong)
                )
                .child(
                    kui_ui::text_el(ui, call.summary)
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(12.5)
                        .text_color(p.text)
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(status_mark)
                .child(kui_ui::text_el(ui, call.duration).whitespace_nowrap().text_size(12.0).text_color(p.muted))
        )
        .child(kui::pro_icon(ui, if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted));

    var card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(key(base, "rcall"), call.id))
        .w_full()
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(head);

    let amt = kui::pro_phase(ui, phase_id, is_open, 0.24, 0.24);
    if is_open || amt > 0.002 {
        let code_bg = if p.dark { kui_ui::rgb(0x212123) } else { kui_ui::rgb(0xfafafa) };
        let detail_body = kui_ui::div(ui)
            .w_full()
            .px_pad(12.0)
            .pt(10.0)
            .pb(12.0)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_col()
                    .gap(4.0)
                    .child(
                        kui_ui::div(ui)
                            .h(24.0)
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "ARGUMENTS", "调用参数")).text_size(10.5).font_medium().text_color(p.muted))
                            .child(icon_btn(ui, cpa_id, if args_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, kui::tr(ui, "Copy arguments", "复制参数"), 24.0, args_copied))
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .p(9.0)
                            .rounded(8.0)
                            .bg(code_bg)
                            .border_1()
                            .border_color(p.line)
                            .child(kui_ui::text_el(ui, call.args).font_mono().text_size(11.5).line_height(18.0).text_color(p.text))
                    )
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_col()
                    .gap(4.0)
                    .child(
                        kui_ui::div(ui)
                            .h(24.0)
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "RESULT", "返回结果")).text_size(10.5).font_medium().text_color(p.muted))
                            .child(icon_btn(ui, cpr_id, if res_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, kui::tr(ui, "Copy result", "复制结果"), 24.0, res_copied))
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .p(9.0)
                            .rounded(8.0)
                            .bg(code_bg)
                            .border_1()
                            .border_color(p.line)
                            .child(kui_ui::text_el(ui, call.result).font_mono().text_size(11.5).line_height(18.0).text_color(p.text))
                    )
            );
        card = card.child(kui::pro_fold(ui, fold_id, amt, 196.0, detail_body).id_u64(kui_ui::eid_child(fold_id, "wrap")));
    }

    card
}

fn append_split_words(
    ui: kui_ui::Ui&,
    flow: kui_ui::El,
    txt: const u8[:],
    color: kgpui::Hsla,
) -> kui_ui::El {
    var out = flow;
    var start: i64 = 0;
    var i: i64 = 0;
    while i < txt.len {
        if txt[i] == ' ' {
            let word = txt[start..(i + 1)];
            out = out.child(
                kui_ui::text_el(ui, word)
                    .text_size(12.5)
                    .line_height(21.0)
                    .text_color(color)
                    .whitespace_nowrap()
            );
            start = i + 1;
        }
        i += 1;
    }
    if start < txt.len {
        out = out.child(
            kui_ui::text_el(ui, txt[start..txt.len])
                .text_size(12.5)
                .line_height(21.0)
                .text_color(color)
                .whitespace_nowrap()
        );
    }
    out
}

fn render_draft_card(s: const AgentRunScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let pending_n = s.draft.pending_count();
    let frame_del = if p.dark { kgpui::hsla(4.0 / 360.0, 1.0, 0.69, 0.16) } else { kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.10) };
    let frame_add = if p.dark { kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.16) } else { kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.13) };

    // Word-wrapped inline diff tokens with true strikethrough on deleted spans
    let hunk_base = key(base, "hunk");
    let strike_base = key(base, "hunk-strike");
    var flow = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(2.0);
    for tok in s.draft.tokens {
        if !tok.is_hunk {
            flow = append_split_words(ui, flow, tok.plain, p.ink);
        } else {
            let h_idx = tok.index;
            let is_sel = s.selected_hunk == h_idx;
            match tok.state {
                Accepted => {
                    if tok.inserted.len > 0 {
                        flow = append_split_words(ui, flow, tok.inserted, p.ink);
                    }
                },
                Rejected => {
                    if tok.deleted.len > 0 {
                        flow = append_split_words(ui, flow, tok.deleted, p.ink);
                    }
                },
                Pending => {
                    let hid = kui_ui::eid_index(hunk_base, h_idx);
                    var hbox = kui_ui::div(ui)
                        .id_u64(hid)
                        .role(kgpui::Role.Button)
                        .aria_label(str("Review suggestion ", h_idx + 1))
                        .tab_index(0)
                        .rounded(4.0)
                        .focus_ring(p.focus)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(3.0)
                        .cursor_pointer();
                    if is_sel { hbox = hbox.border_1().border_color(p.focus); }
                    if tok.deleted.len > 0 {
                        let del_el = kui_ui::div(ui)
                            .relative()
                            .px_pad(3.0)
                            .rounded(4.0)
                            .bg(frame_del)
                            .flex_row()
                            .items_center()
                            .child(
                                kui_ui::text_el(ui, tok.deleted)
                                    .text_size(12.5)
                                    .line_height(20.0)
                                    .text_color(p.red_ink)
                                    .whitespace_nowrap()
                            )
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(kui_ui::eid_index(strike_base, h_idx))
                                    .absolute()
                                    .left(2.0)
                                    .right(2.0)
                                    .top(10.0)
                                    .h(1.0)
                                    .bg(p.red_ink.opacity(0.85))
                            );
                        hbox = hbox.child(del_el);
                    }
                    if tok.inserted.len > 0 {
                        let add_el = kui_ui::div(ui)
                            .px_pad(3.0)
                            .rounded(4.0)
                            .bg(frame_add)
                            .flex_row()
                            .items_center()
                            .child(
                                kui_ui::text_el(ui, tok.inserted)
                                    .text_size(12.5)
                                    .line_height(20.0)
                                    .text_color(p.ink)
                                    .whitespace_nowrap()
                            );
                        hbox = hbox.child(add_el);
                    }
                    flow = flow.child(hbox);
                },
            }
        }
    }

    // Check whether selected hunk is still Pending
    var sel_open = false;
    if s.selected_hunk >= 0 {
        for tok in s.draft.tokens {
            if tok.is_hunk && tok.index == s.selected_hunk && tok.state == DiffHunkState.Pending {
                sel_open = true;
                break;
            }
        }
    }
    let bar_h_idx = if sel_open { s.selected_hunk } else { s.last_selected_hunk };
    let sel_amt = kui::pro_phase(ui, key(base, "hunk-bar-phase"), sel_open, 0.22, 0.18);

    var card_body = kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .pb(16.0)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .mb(8.0)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::svg_el(ui, DIFF_SPARK_SVG, 14.0, 16.0, p.blue))
                .child(kui_ui::text_el(ui, s.draft.label).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.text))
        )
        .child(flow);

    if sel_open || sel_amt > 0.002 {
        let bar_box = kui_ui::div(ui)
            .w_full()
            .p(5.0)
            .rounded(8.0)
            .bg(p.subtle)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(6.0)
            .child(kui_ui::text_el(ui, str(kui::tr(ui, "Change", "修改"), " #", bar_h_idx + 1)).pl(4.0).text_size(11.5).text_color(p.muted).whitespace_nowrap())
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(action_btn(ui, key(base, "hunk-rej"), kui::tr(ui, "Reject (N)", "拒绝 (N)"), kui::ProBtnStyle.Secondary, 28.0))
                    .child(action_btn_icon(ui, key(base, "hunk-acc"), kui::ProIcon.Check, kui::tr(ui, "Accept (Y)", "接受 (Y)"), kui::ProBtnStyle.Primary, 28.0))
            );
        let sel_inner = kui_ui::div(ui)
            .w_full()
            .pt(10.0)
            .flex_col()
            .child(kui::pro_view_transition(ui, key(base, "hunk-bar-vtx"), bar_h_idx, bar_box));
        let hbf_id = key(base, "hunk-bar-fold");
        card_body = card_body.child(kui::pro_fold(ui, hbf_id, sel_amt, 48.0, sel_inner).id_u64(kui_ui::eid_child(hbf_id, "wrap")));
    }

    // Footer with rolling pending badge + Reject all / Accept all vs Reviewed + Undo
    let rolled_pending, roll_dy = kui::pro_rolling_value(ui, key(base, "dfc-pending-roll"), pending_n);
    let shown_pending = max(0, round(rolled_pending) as i64);

    let foot_raw = if pending_n > 0 {
        kui_ui::div(ui)
            .w_full()
            .min_h(44.0)
            .pl(14.0)
            .pr(8.0)
            .py_pad(8.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .min_w(20.0)
                    .h(20.0)
                    .px_pad(6.0)
                    .rounded(5.0)
                    .bg(p.chip)
                    .overflow_hidden()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(
                        kui_ui::text_el(ui, str(shown_pending))
                            .relative()
                            .top(roll_dy)
                            .text_size(12.0)
                            .font_medium()
                            .text_color(p.ink)
                    )
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(action_btn(ui, key(base, "dfc-reject-all"), kui::tr(ui, "Reject all", "全部拒绝"), kui::ProBtnStyle.Secondary, 28.0))
                    .child(action_btn(ui, key(base, "dfc-accept-all"), kui::tr(ui, "Accept all", "全部接受"), kui::ProBtnStyle.Primary, 28.0))
            )
    } else {
        kui_ui::div(ui)
            .w_full()
            .min_h(44.0)
            .pl(14.0)
            .pr(8.0)
            .py_pad(8.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green_ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "All changes reviewed", "已审阅全部修改")).text_size(12.5).font_medium().text_color(p.green_ink))
            )
            .child(action_btn_icon(ui, key(base, "dfc-undo"), kui::ProIcon.Undo, kui::tr(ui, "Undo", "撤销"), kui::ProBtnStyle.Secondary, 28.0))
    };

    let foot_el = kui::pro_view_transition(ui, key(base, "dfc-foot-vtx"), if pending_n > 0 { 1 } else { 0 }, foot_raw);

    kui_ui::div(ui)
        .w_full()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_col()
        .child(card_body)
        .child(foot_el)
}

fn render_file_viewer(s: const AgentRunScreen&, ui: kui_ui::Ui&, base: u64, file_idx: i64, chart_w: f32, p: kui::ProPalette) -> kui_ui::El {
    if file_idx < 0 || file_idx >= s.files.len {
        return kui_ui::div(ui);
    }
    let file .= s.files[file_idx];

    let head = kui_ui::div(ui)
        .w_full()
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
                .child(render_file_chip_glyph(ui, file.kind, 14.0, p))
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(kui_ui::text_el(ui, file.name).truncate().text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, file.subtitle).truncate().text_size(11.5).text_color(p.muted))
        );

    var content = kui_ui::div(ui);
    match file.kind {
        Document => {
            var doc_card = kui_ui::div(ui)
                .w_full()
                .p(14.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(10.0)
                .child(kui_ui::text_el(ui, file.heading).text_size(16.0).font_medium().text_color(p.ink));
            for para in file.paragraphs {
                doc_card = doc_card.child(kui_ui::text_el(ui, para).text_size(12.5).line_height(19.0).text_color(p.text));
            }
            if file.bullets.len > 0 {
                var blist = kui_ui::div(ui).w_full().pt(2.0).flex_col().gap(4.0);
                for b in file.bullets {
                    blist = blist.child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .gap(8.0)
                            .child(kui_ui::text_el(ui, "•").flex_none().text_size(12.5).line_height(18.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, b).flex_1().min_w_0().text_size(12.5).line_height(18.0).text_color(p.ink))
                    );
                }
                doc_card = doc_card.child(blist);
            }
            content = doc_card;
        },
        Sheet => {
            let sr = if file.sheet_rows.len > 0 { max(0, min(s.sel_row, file.sheet_rows.len - 1)) } else { 0 };
            let col_cnt = if file.sheet_rows.len > 0 { file.sheet_rows[sr].cells.len } else { 0 };
            let sc = if col_cnt > 0 { max(0, min(s.sel_col, col_cnt - 1)) } else { 0 };
            let col_letters: const u8[:][6] = ["A", "B", "C", "D", "E", "F"];
            let col_lbl = col_letters[min(sc, 5)];
            let cur_val: const u8[:] = if file.sheet_rows.len > 0 && col_cnt > 0 { file.sheet_rows[sr].cells[sc] } else { "" };

            var hdr_row = kui_ui::div(ui)
                .w_full()
                .h(24.0)
                .bg(p.subtle)
                .border_b_1()
                .border_color(p.line)
                .flex_row();
            for h in file.sheet_headers {
                hdr_row = hdr_row.child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .px_pad(6.0)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, h).truncate().text_size(11.0).font_medium().text_color(p.muted))
                );
            }

            let grid_surface = key(base, "sheet-grid");
            let cell_base = key(base, "cell");
            let sel_cell_eid = kui_ui::eid_index(cell_base, sr * 8 + sc);
            let cell_pill_ready = ui.bounds_of(grid_surface).size.width >= 1.0 && ui.bounds_of(sel_cell_eid).size.height >= 1.0;

            var grid = kui_ui::div(ui)
                .id_u64(grid_surface)
                .relative()
                .w_full()
                .flex_col()
                .child(kui::pro_pill_indicator(ui, grid_surface, sel_cell_eid, 0.0, p.accent_soft, p.blue, false));

            for ri in 0..file.sheet_rows.len {
                let is_total = ri + 1 == file.sheet_rows.len;
                var row_el = kui_ui::div(ui)
                    .w_full()
                    .h(26.0)
                    .border_b_1()
                    .border_color(p.line_soft)
                    .flex_row();
                for ci in 0..file.sheet_rows[ri].cells.len {
                    let cid = kui_ui::eid_index(cell_base, ri * 8 + ci);
                    let chosen = ri == sr && ci == sc;
                    var cell = kui_ui::div(ui)
                        .id_u64(cid)
                        .role(kgpui::Role.Cell)
                        .tab_index(0)
                        .selected(chosen)
                        .relative()
                        .flex_1()
                        .min_w_0()
                        .h_full()
                        .px_pad(6.0)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .focus_ring(p.focus);
                    if chosen && !cell_pill_ready {
                        cell = cell.bg(p.accent_soft).border_1().border_color(p.blue);
                    } else if !chosen {
                        cell = cell.hover_bg(p.hover);
                    }
                    var txt = kui_ui::text_el(ui, file.sheet_rows[ri].cells[ci]).truncate().text_size(11.5).text_color(p.ink);
                    if is_total { txt = txt.font_medium(); }
                    row_el = row_el.child(cell.child(txt));
                }
                grid = grid.child(row_el);
            }

            content = kui_ui::div(ui)
                .w_full()
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .overflow_hidden()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(28.0)
                        .px_pad(8.0)
                        .border_b_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, str(col_lbl, sr + 1)).w(36.0).flex_none().font_mono().text_size(11.5).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "fx").flex_none().text_size(11.5).text_color(p.faint))
                        .child(kui_ui::text_el(ui, cur_val).flex_1().min_w_0().truncate().text_size(11.5).text_color(p.ink))
                )
                .child(hdr_row)
                .child(grid)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(26.0)
                        .px_pad(10.0)
                        .flex_row()
                        .items_center()
                        .justify_end()
                        .gap(12.0)
                        .child(kui_ui::text_el(ui, "Sum $4.30M").text_size(11.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, "Avg $1.43M").text_size(11.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, "Count 4").text_size(11.0).text_color(p.muted).whitespace_nowrap())
                );
        },
        Image => {
            let primary: f32[8] = [2.4, 2.3, 2.2, 2.1, 2.0, 2.0, 1.9, 1.8];
            let compare: f32[8] = [2.2, 2.2, 2.1, 2.1, 2.0, 2.0, 2.0, 2.0];
            var img_card = kui_ui::div(ui)
                .w_full()
                .p(14.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(10.0)
                .child(kui_ui::text_el(ui, file.heading).text_size(13.0).font_medium().text_color(p.ink))
                .child(render_trend_chart(ui, primary, compare, max(120.0, chart_w), 118.0, p.pink, 0.18));
            for para in file.paragraphs {
                img_card = img_card.child(kui_ui::text_el(ui, para).text_size(12.0).line_height(18.0).text_color(p.muted));
            }
            content = img_card;
        },
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(14.0)
        .child(head)
        .child(content)
}

fn render_inspector_body(
    s: const AgentRunScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    panel_w: f32,
    skel_phase: f32,
    p: kui::ProPalette,
) -> const u8[:], i64, kui::ProIcon, kui_ui::El {
    let frame_bg = kgpui::hsla(0.0, 0.0, if p.dark { 1.0 } else { 0.0 }, if p.dark { 0.03 } else { 0.02 });
    let w_idx = find_waiting_step_index(s);

    var pending_approvals: i64 = 0;
    for st in s.steps {
        if st.status == RunStepStatus.Waiting && st.approval.present && st.approval.decision == ApprovalDecision.Pending {
            pending_approvals += 1;
        }
    }

    let active_idx = if s.tabs.len > 0 { min(s.active_tab, s.tabs.len - 1) } else { 0 };
    let cur_tab = if s.tabs.len > 0 { s.tabs[active_idx] } else { tab_needs_input() };

    var panel_title: const u8[:] = kui::tr(ui, "Needs your input", "需要你确认");
    var panel_badge_count: i64 = 0;
    var panel_icon = kui::ProIcon.Lock;
    if cur_tab.is_file {
        if cur_tab.file_idx >= 0 && cur_tab.file_idx < s.files.len {
            let f .= s.files[cur_tab.file_idx];
            panel_title = f.name;
            panel_icon = match f.kind {
                Sheet => kui::ProIcon.ClipboardDoc,
                Image => kui::ProIcon.Eye,
                Document => kui::ProIcon.PageDoc,
            };
        } else {
            panel_title = "Artifact";
            panel_icon = kui::ProIcon.PageDoc;
        }
    } else {
        panel_badge_count = pending_approvals;
    }

    if s.loading {
        let skel_body = kui_ui::div(ui)
            .w_full()
            .p(14.0)
            .flex_col()
            .gap(20.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .p(14.0)
                    .rounded(12.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 12.0, 4.0, skel_phase))
                            .child(kui::pro_skeleton_bar_shimmer(ui, 62.0, 18.0, 5.0, skel_phase))
                    )
                    .child(kui::pro_skeleton_bar_shimmer(ui, 210.0, 14.0, 4.0, skel_phase).max_w(210.0).w_full())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 260.0, 56.0, 8.0, skel_phase).max_w(260.0).w_full())
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .p(14.0)
                    .rounded(12.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .gap(8.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 140.0, 12.0, 4.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 260.0, 12.0, 4.0, skel_phase).max_w(260.0).w_full())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 246.0, 12.0, 4.0, skel_phase).max_w(246.0).w_full())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 218.0, 12.0, 4.0, skel_phase).max_w(218.0).w_full())
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .flex_wrap()
                    .gap(6.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 112.0, 26.0, 6.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 98.0, 26.0, 6.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 104.0, 26.0, 6.0, skel_phase))
            );
        return panel_title, panel_badge_count, panel_icon, skel_body;
    }

    if s.empty {
        let empty_body = kui_ui::div(ui)
            .w_full()
            .p(14.0)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .py_pad(36.0)
                    .px_pad(18.0)
                    .rounded(12.0)
                    .bg(frame_bg)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .items_center()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .size(42.0)
                            .rounded(11.0)
                            .bg(p.chip)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui_ui::svg_el(ui, BELL_HOOD_SVG, 18.0, 24.0, p.muted))
                    )
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Nothing needs you yet", "暂时无需操作")).mt(4.0).text_size(13.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "The agent asks here before it sends or books anything.", "智能体在发送邮件或预约日程前会在此请求确认。")).text_size(12.5).line_height(18.0).text_color(p.muted).text_center())
            );
        return panel_title, panel_badge_count, panel_icon, empty_body;
    }

    // Multi-tab strip with sliding pro_pill_indicator & per-tab close button
    var wrap = kui_ui::div(ui).w_full().p(14.0).pb(18.0).flex_col();
    if s.tabs.len > 1 {
        let strip_id = key(base, "itab-strip");
        let wrap_base = key(base, "itab-wrap");
        let itab_base = key(base, "itab");
        let itab_x_base = key(base, "itab-x");
        let active_wrap_id = kui_ui::eid_index(wrap_base, active_idx);
        let pill_ready = ui.bounds_of(strip_id).size.width >= 1.0 && ui.bounds_of(active_wrap_id).size.height >= 1.0;

        var strip = kui_ui::div(ui)
            .id_u64(strip_id)
            .role(kgpui::Role.TabList)
            .relative()
            .w_full()
            .pb(10.0)
            .mb(12.0)
            .border_b_1()
            .border_color(p.line_soft)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(4.0)
            .child(kui::pro_pill_indicator(ui, strip_id, active_wrap_id, 6.0, p.chip, kgpui::transparent_black(), false));

        for ti in 0..s.tabs.len {
            let tab = s.tabs[ti];
            let sel = ti == active_idx;
            let t_label: const u8[:] = if !tab.is_file {
                kui::tr(ui, "Needs your input", "需要你确认")
            } else if tab.file_idx >= 0 && tab.file_idx < s.files.len {
                s.files[tab.file_idx].name
            } else {
                "File"
            };
            var lbl_el = kui_ui::text_el(ui, t_label).whitespace_nowrap().text_size(12.0).text_color(if sel { p.ink } else { p.muted });
            if sel { lbl_el = lbl_el.font_medium(); }

            var tab_btn = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(itab_base, ti))
                .role(kgpui::Role.Tab)
                .aria_label(t_label)
                .tab_index(0)
                .selected(sel)
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(lbl_el);

            if !tab.is_file && pending_approvals > 0 {
                tab_btn = tab_btn.child(
                    kui_ui::div(ui)
                        .min_w(16.0)
                        .h(16.0)
                        .px_pad(4.0)
                        .rounded_full()
                        .bg(kui_ui::rgb(0xd97506))
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::text_el(ui, str(pending_approvals)).text_size(10.5).font_medium().text_color(kui_ui::rgb(0xffffff)))
                );
            }

            var tab_wrap = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(wrap_base, ti))
                .relative()
                .h(26.0)
                .pl(8.0)
                .pr(4.0)
                .rounded(6.0)
                .bg(if sel && !pill_ready { p.chip } else { kgpui::transparent_black() })
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(tab_btn)
                .child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_index(itab_x_base, ti))
                        .role(kgpui::Role.Button)
                        .aria_label("Close tab")
                        .tab_index(0)
                        .size(16.0)
                        .rounded(4.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 9.0, p.faint))
                );
            if !sel { tab_wrap = tab_wrap.hover_bg(p.hover); }
            strip = strip.child(tab_wrap);
        }
        wrap = wrap.child(strip);
    }

    var tab_body_key: i64 = 0;
    var tab_content = kui_ui::div(ui);
    if cur_tab.is_file {
        tab_body_key = 100 + cur_tab.file_idx;
        let chart_w = max(120.0, panel_w - (if s.standalone { 60.0 } else { 72.0 }));
        tab_content = render_file_viewer(s, ui, base, cur_tab.file_idx, chart_w, p);
    } else {
        tab_body_key = 1;
        var approval_key: i64 = 0;
        var approval_section = kui_ui::div(ui);
        if w_idx >= 0 && s.steps[w_idx].approval.present {
            let step .= s.steps[w_idx];
            let ask .= step.approval;
            let dec_code: i64 = match ask.decision {
                Pending => 1,
                Approved => 2,
                Denied => 3,
            };
            approval_key = (w_idx + 1) * 16 + dec_code;
            let is_pending = ask.decision == ApprovalDecision.Pending;

            let risk_bg = match ask.risk {
                Low => p.chip,
                Medium => p.amber_soft,
                High => p.red_soft,
            };
            let risk_fg = match ask.risk {
                Low => p.text,
                Medium => p.amber_ink,
                High => p.red_ink,
            };
            let risk_lbl = match ask.risk {
                Low => kui::tr(ui, "Low risk", "低风险"),
                Medium => kui::tr(ui, "Medium risk", "中风险"),
                High => kui::tr(ui, "High risk", "高风险"),
            };

            var details_box = kui_ui::div(ui)
                .w_full()
                .p(10.0)
                .rounded(10.0)
                .bg(frame_bg)
                .flex_col()
                .gap(6.0);
            for det in ask.details {
                details_box = details_box.child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(10.0)
                        .child(kui_ui::text_el(ui, det.key).w(64.0).flex_none().text_size(12.0).line_height(17.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, det.value).flex_1().min_w_0().text_size(12.0).line_height(17.0).text_color(p.ink))
                );
            }

            let appr_foot = if is_pending {
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .justify_end()
                    .gap(6.0)
                    .child(action_btn(ui, key(base, "ask-deny"), kui::tr(ui, "Deny", "拒绝"), kui::ProBtnStyle.Secondary, 28.0))
                    .child(action_btn_icon(ui, key(base, "ask-approve"), kui::ProIcon.Check, kui::tr(ui, "Approve", "批准"), kui::ProBtnStyle.Primary, 28.0))
            } else {
                let approved = ask.decision == ApprovalDecision.Approved;
                let fg = if approved { p.green_ink } else { p.red_ink };
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::pro_icon(ui, if approved { kui::ProIcon.Check } else { kui::ProIcon.Close }, 14.0, fg))
                    .child(
                        kui_ui::text_el(ui, if approved {
                            kui::tr(ui, "Approved · sent to Maya Lin", "已批准 · 已发送给 Maya Lin")
                        } else {
                            kui::tr(ui, "Denied · run stopped at Step 4", "已拒绝 · 运行停在步骤 4")
                        }).text_size(12.5).text_color(fg)
                    )
            };

            approval_section = kui_ui::div(ui)
                .w_full()
                .p(14.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(if is_pending { p.amber.opacity(0.45) } else { p.line })
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(8.0)
                                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Step", "步骤"), " ", w_idx + 1)).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                                .child(
                                    kui_ui::div(ui)
                                        .px_pad(5.0)
                                        .rounded(5.0)
                                        .bg(p.chip)
                                        .child(kui_ui::text_el(ui, ask.tool).font_mono().text_size(11.0).line_height(18.0).text_color(p.text).whitespace_nowrap())
                                )
                        )
                        .child(
                            kui_ui::div(ui)
                                .px_pad(7.0)
                                .rounded(6.0)
                                .bg(risk_bg)
                                .child(kui_ui::text_el(ui, risk_lbl).text_size(11.5).line_height(20.0).font_medium().text_color(risk_fg).whitespace_nowrap())
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(10.0)
                        .child(render_run_app_tile(ui, ask.app, 28.0, p))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .gap(2.0)
                                .child(kui_ui::text_el(ui, ask.title).text_size(13.0).line_height(18.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, ask.description).text_size(12.0).line_height(17.0).text_color(p.muted))
                        )
                )
                .child(details_box)
                .child(appr_foot);
        } else {
            approval_section = kui_ui::div(ui)
                .w_full()
                .py_pad(34.0)
                .px_pad(18.0)
                .rounded(12.0)
                .bg(frame_bg)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .size(42.0)
                        .rounded(11.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui_ui::svg_el(ui, BELL_HOOD_SVG, 18.0, 24.0, p.muted))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "Nothing needs you yet", "暂时无需操作")).mt(4.0).text_size(13.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "The agent asks here before it sends or books anything.", "智能体在发送邮件或预约日程前会在此请求确认。"))
                        .max_w(230.0)
                        .text_size(12.5)
                        .line_height(18.0)
                        .text_color(p.muted)
                        .text_center()
                );
        }

        let draft_card = render_draft_card(s, ui, base, p);

        let fchip_base = key(base, "fchip");
        var files_wrap = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for fi in 0..s.files.len {
            let f .= s.files[fi];
            files_wrap = files_wrap.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(fchip_base, fi))
                    .role(kgpui::Role.Button)
                    .aria_label(f.name)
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
                    .child(render_file_chip_glyph(ui, f.kind, 12.0, p))
                    .child(kui_ui::text_el(ui, f.name).text_size(12.0).text_color(p.ink).whitespace_nowrap())
            );
        }

        tab_content = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(20.0)
            .child(kui::pro_view_transition(ui, key(base, "approval-sec-vtx"), approval_key, approval_section))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_col()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Draft", "草稿审阅")).pb(8.0).text_size(12.0).font_medium().text_color(p.muted))
                    .child(draft_card)
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_col()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Files", "相关文件")).pb(8.0).text_size(12.0).font_medium().text_color(p.muted))
                    .child(files_wrap)
            );
    }

    wrap = wrap.child(kui::pro_view_transition(ui, key(base, "itab-body-vtx"), tab_body_key, tab_content));
    return panel_title, panel_badge_count, panel_icon, wrap;
}

fn render_page(
    s: AgentRunScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    main_w: f32,
    skel_phase: f32,
    spin_phase: f32,
    breathe: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let compact = main_w < 310.0;
    let narrow_mid = main_w < 480.0;
    let wide_time = main_w >= 860.0;
    let mobile_in_shell = !s.standalone && ui.viewport_w < 680.0;
    let panel_open = s.standalone || kui::app_shell_is_panel_open(s.shell);
    let is_loading = s.loading;
    let is_empty = !is_loading && s.empty;

    let total_steps = s.steps.len;
    var done_steps: i64 = 0;
    var total_calls: i64 = 0;
    var current_idx: i64 = -1;
    for i in 0..s.steps.len {
        let st = s.steps[i];
        total_calls += st.calls.len;
        if st.status == RunStepStatus.Done { done_steps += 1; }
        if current_idx < 0 && (st.status == RunStepStatus.Active || st.status == RunStepStatus.Waiting) {
            current_idx = i + 1;
        }
    }
    if current_idx < 0 { current_idx = max(1, done_steps); }

    let elapsed_s = s.current_elapsed_secs();
    let em = elapsed_s / 60;
    let es = elapsed_s % 60;
    let time_str = if es < 10 { str(em, ":0", es) } else { str(em, ":", es) };

    // Top bar status pill tokens
    let pill_bg = match s.phase {
        Running => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Stopped => p.chip,
    };
    let pill_fg = match s.phase {
        Running => p.blue,
        Waiting => if p.dark { p.amber } else { p.amber_ink },
        Done => if p.dark { p.green } else { p.green_ink },
        Stopped => p.muted,
    };
    let pill_txt = match s.phase {
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs approval", "等待审批"),
        Done => kui::tr(ui, "Completed", "已完成"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
    };

    var left_bar = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(8.0)
        .overflow_hidden();

    if !compact {
        left_bar = left_bar.child(
            kui_ui::div(ui)
                .id_u64(key(base, "crumb-runs"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Runs", "运行"))
                .tab_index(0)
                .flex_none()
                .px_pad(3.0)
                .py_pad(2.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .child(kui_ui::svg_el(ui, RUNS_PLAY_SVG, 15.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Runs", "运行")).text_size(13.0).text_color(p.muted).whitespace_nowrap())
        );
        if !is_empty {
            left_bar = left_bar.child(kui_ui::text_el(ui, "/").flex_none().text_size(13.0).text_color(p.faint));
        }
    }

    if is_loading {
        left_bar = left_bar
            .child(kui::pro_skeleton_bar_shimmer(ui, 168.0, 13.0, 4.0, skel_phase))
            .child(kui::pro_skeleton_bar_shimmer(ui, 66.0, 20.0, 99.0, skel_phase));
    } else if !is_empty {
        let dot_a: f32 = if s.phase == RunPhase.Running || s.phase == RunPhase.Waiting { breathe } else { 1.0 };
        var status_pill = kui_ui::div(ui)
            .h(22.0)
            .pl(8.0)
            .pr(if compact { 8.0 } else { 9.0 })
            .flex_none()
            .rounded_full()
            .bg(pill_bg)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui_ui::div(ui).size(6.0).rounded_full().bg(pill_fg.opacity(dot_a)));
        if !compact {
            status_pill = status_pill.child(kui_ui::text_el(ui, pill_txt).text_size(12.0).font_medium().text_color(pill_fg).whitespace_nowrap());
        }
        left_bar = left_bar
            .child(kui_ui::text_el(ui, s.title).flex_1().min_w_0().truncate().text_size(13.0).font_medium().text_color(p.ink))
            .child(status_pill);
    }

    let left_pad: f32 = if mobile_in_shell { 44.0 } else if s.standalone && compact { 48.0 } else { 16.0 };
    var top_bar = kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .pl(left_pad)
        .pr(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(left_bar);

    if !is_empty {
        var right_bar = kui_ui::div(ui)
            .relative()
            .flex_none()
            .flex_row()
            .items_center()
            .gap(6.0);
        if !panel_open { right_bar = right_bar.mr(34.0); }

        if wide_time && !is_loading {
            right_bar = right_bar.child(
                kui_ui::div(ui)
                    .mr(6.0)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Clock, 13.0, p.muted))
                    .child(kui_ui::text_el(ui, str(kui::tr(ui, "Started 9:10 AM", "9:10 开始"), " · ", time_str)).text_size(12.5).text_color(p.muted).whitespace_nowrap())
            );
        }

        if is_loading {
            right_bar = right_bar.child(kui::pro_skeleton_bar_shimmer(ui, 78.0, 28.0, 6.0, skel_phase));
        } else if s.phase == RunPhase.Running || s.phase == RunPhase.Waiting {
            right_bar = right_bar.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "stop-run-btn"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Stop run", "停止运行"))
                    .tab_index(0)
                    .h(28.0)
                    .pl(8.0)
                    .pr(10.0)
                    .rounded(6.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line_strong)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(kui_ui::svg_el(ui, STOP_CIRCLE_SVG, 14.0, 24.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Stop run", "停止运行")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        } else {
            right_bar = right_bar.child(action_btn_icon(ui, key(base, "restart-run-btn"), kui::ProIcon.Refresh, kui::tr(ui, "Run again", "重新运行"), kui::ProBtnStyle.Secondary, 28.0));
        }

        right_bar = right_bar.child(icon_btn(ui, key(base, "run-more-btn"), kui::ProIcon.MoreHorizontal, kui::tr(ui, "Run options", "运行选项"), 28.0, s.options_open));
        top_bar = top_bar.child(right_bar);
    }

    let frame_bg = kgpui::hsla(0.0, 0.0, if p.dark { 1.0 } else { 0.0 }, if p.dark { 0.03 } else { 0.02 });

    // Scrollable center body
    var body_el = kui_ui::div(ui);
    if is_loading {
        var skel_tiles = kui_ui::div(ui).flex_row().items_center().gap(6.0);
        for _ in 0..5 { skel_tiles = skel_tiles.child(kui::pro_skeleton_bar_shimmer(ui, 20.0, 20.0, 6.0, skel_phase)); }
        var skel_figs = kui_ui::div(ui).w_full().flex_row().gap(12.0);
        for _ in 0..4 {
            skel_figs = skel_figs.child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(4.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 48.0, 11.0, 3.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 62.0, 16.0, 4.0, skel_phase))
            );
        }
        var skel_plan = kui_ui::div(ui)
            .w_full()
            .p(16.0)
            .rounded(14.0)
            .bg(frame_bg)
            .flex_col()
            .gap(12.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 13.0, 4.0, skel_phase));
        for _ in 0..5 {
            skel_plan = skel_plan.child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 16.0, 16.0, 99.0, skel_phase))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 220.0, 13.0, 4.0, skel_phase).max_w(220.0).w_full())
            );
        }
        body_el = kui_ui::div(ui)
            .max_w(720.0)
            .w_full()
            .flex_col()
            .gap(14.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .pt(4.0)
                    .pb(18.0)
                    .flex_col()
                    .gap(12.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(8.0)
                            .child(kui::pro_skeleton_bar_shimmer(ui, 22.0, 22.0, 7.0, skel_phase))
                            .child(kui::pro_skeleton_bar_shimmer(ui, 220.0, 13.0, 4.0, skel_phase).max_w(220.0).w_full())
                    )
                    .child(kui::pro_skeleton_bar_shimmer(ui, 310.0, 24.0, 6.0, skel_phase).max_w(310.0).w_full())
                    .child(kui::pro_skeleton_bar_shimmer(ui, 480.0, 4.0, 2.0, skel_phase).max_w(480.0).w_full())
                    .child(skel_tiles)
                    .child(skel_figs)
            )
            .child(skel_plan);
    } else if is_empty {
        body_el = kui_ui::div(ui)
            .w_full()
            .py_pad(36.0)
            .flex_col()
            .items_center()
            .justify_center()
            .gap(12.0)
            .child(kui::pro_empty_state(
                ui,
                kui::ProIcon.Play,
                kui::tr(ui, "No runs yet", "暂无运行记录"),
                kui::tr(ui, "Autonomous runs show their plan, tool calls and approvals here as they work.", "自主任务运行时会在此实时展示执行计划、工具调用与待审批操作。"),
            ))
            .child(action_btn(ui, key(base, "empty-new-run"), kui::tr(ui, "New run", "新建运行"), kui::ProBtnStyle.Primary, 30.0));
    } else {
        let progress_frac: f32 = if total_steps == 0 { 0.0 } else { (done_steps as f32) / total_steps };
        let bar_color = match s.phase {
            Running => p.blue,
            Waiting => p.amber,
            Done => p.green,
            Stopped => p.faint,
        };

        let uses_row = kui_ui::div(ui)
            .mt(12.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Uses", "使用工具")).mr(4.0).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(render_run_app_tile(ui, "stripe", 20.0, p))
            .child(render_run_app_tile(ui, "google drive", 20.0, p))
            .child(render_run_app_tile(ui, "gdoc", 20.0, p))
            .child(render_run_app_tile(ui, "gmail", 20.0, p))
            .child(render_run_app_tile(ui, "google calendar", 20.0, p));

        let rolled_done, done_dy = kui::pro_rolling_value(ui, key(base, "hero-done-roll"), done_steps);
        let rolled_calls, calls_dy = kui::pro_rolling_value(ui, key(base, "hero-calls-roll"), total_calls);
        let shown_done = max(0, round(rolled_done) as i64);
        let shown_calls = max(0, round(rolled_calls) as i64);

        let steps_str = str(shown_done, " / ", total_steps);
        let calls_str = str(shown_calls);
        let fig_labels: const u8[:][4] = [
            kui::tr(ui, "Steps", "步骤"),
            kui::tr(ui, "Tool calls", "工具调用"),
            kui::tr(ui, "Time", "耗时"),
            kui::tr(ui, "Cost", "费用"),
        ];
        let fig_vals: const u8[:][4] = [steps_str[..], calls_str[..], time_str[..], "$0.14"];
        let fig_dys: f32[4] = [done_dy, calls_dy, 0.0, 0.0];

        var figures_el = kui_ui::div(ui);
        if compact {
            var r0 = kui_ui::div(ui).w_full().flex_row().gap(12.0);
            var r1 = kui_ui::div(ui).w_full().flex_row().gap(12.0);
            for fi in 0..4 {
                let item = kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, fig_labels[fi]).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui).overflow_hidden()
                            .child(kui_ui::text_el(ui, fig_vals[fi]).relative().top(fig_dys[fi]).text_size(15.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    );
                if fi < 2 { r0 = r0.child(item); } else { r1 = r1.child(item); }
            }
            figures_el = kui_ui::div(ui).id_u64(key(base, "hero-figures-grid")).w_full().mt(14.0).flex_col().gap(10.0).child(r0).child(r1);
        } else {
            var row = kui_ui::div(ui)
                .id_u64(key(base, "hero-figures-row"))
                .w_full()
                .mt(14.0)
                .flex_row()
                .justify_between()
                .gap(if narrow_mid { 8.0 } else { 12.0 });
            for fi in 0..4 {
                var item = kui_ui::div(ui)
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, fig_labels[fi]).text_size(if narrow_mid { 11.5 } else { 12.0 }).text_color(p.muted).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui).overflow_hidden()
                            .child(kui_ui::text_el(ui, fig_vals[fi]).relative().top(fig_dys[fi]).text_size(if narrow_mid { 14.0 } else { 15.0 }).font_medium().text_color(p.ink).whitespace_nowrap())
                    );
                if narrow_mid { item = item.flex_shrink_0(); } else { item = item.flex_1().min_w_0(); }
                row = row.child(item);
            }
            figures_el = row;
        }

        let hero = kui_ui::div(ui)
            .w_full()
            .pt(4.0)
            .px_pad(if narrow_mid { 2.0 } else { 4.0 })
            .pb(16.0)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .min_w_0()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .size(22.0)
                            .flex_none()
                            .rounded(7.0)
                            .bg(p.chip)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui_ui::svg_el(ui, BRAIN_AGENT_SVG, 14.0, 24.0, p.ink))
                    )
                    .child(kui_ui::text_el(ui, s.agent).flex_none().text_size(if narrow_mid { 12.0 } else { 12.5 }).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "·").flex_none().text_size(if narrow_mid { 12.0 } else { 12.5 }).text_color(p.faint))
                    .child(
                        kui_ui::text_el(ui, str(kui::tr(ui, "started by", "由"), " ", s.user_name, " ", kui::tr(ui, "at 9:10 AM", "于 9:10 发起")))
                            .flex_1()
                            .min_w_0()
                            .truncate()
                            .text_size(if narrow_mid { 12.0 } else { 12.5 })
                            .text_color(p.muted)
                    )
            )
            .child(
                kui_ui::text_el(ui, s.title)
                    .mt(10.0)
                    .text_size(if narrow_mid { 18.5 } else { 22.0 })
                    .line_height(if narrow_mid { 24.0 } else { 30.0 })
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(
                kui_ui::div(ui)
                    .mt(16.0)
                    .w_full()
                    .child(kui::pro_spring_bar_keyed(ui, key(base, "run-hero-bar"), progress_frac, bar_color, p.chip, 4.0, 2.0))
            )
            .child(uses_row)
            .child(figures_el);

        // Plan block
        var plan_rows = kui_ui::div(ui).w_full().flex_col();
        for si in 0..s.steps.len {
            let step .= s.steps[si];
            let is_last = si + 1 == total_steps;
            let marker = match step.status {
                Done => kui::pro_check_draw(ui, kui_ui::eid_child(key(base, "plan-chk"), step.id), true, 16.0, false, p.blue),
                Active => kui::pro_progress_ring(ui, 0.28 + 0.56 * spin_phase, 16.0, p.blue, 1.7),
                Waiting => kui::pro_progress_ring(ui, 0.65, 16.0, p.amber, 1.7),
                Failed => kui_ui::div(ui)
                    .size(16.0)
                    .rounded_full()
                    .bg(p.red_soft)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 9.0, p.red)),
                _ => kui_ui::div(ui)
                    .size(16.0)
                    .rounded_full()
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line_strong)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::text_el(ui, str(si + 1)).text_size(9.5).font_medium().text_color(p.muted)),
            };

            let show_dur = step.status == RunStepStatus.Done || step.status == RunStepStatus.Active || step.status == RunStepStatus.Waiting;
            var prow = kui_ui::div(ui)
                .w_full()
                .relative()
                .py_pad(7.0)
                .flex_row()
                .items_start()
                .gap(10.0);
            if !is_last {
                prow = prow.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(7.5)
                        .top(26.0)
                        .bottom(-6.0)
                        .w(1.0)
                        .bg(if step.status == RunStepStatus.Done { p.blue } else { p.line_strong })
                );
            }
            prow = prow
                .child(kui_ui::div(ui).mt(2.0).flex_none().child(marker))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(2.0)
                        .child(
                            kui_ui::text_el(ui, step.title)
                                .text_size(13.0)
                                .line_height(19.0)
                                .font_medium()
                                .text_color(if step.status == RunStepStatus.Pending { p.text } else { p.ink })
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .flex_wrap()
                                .items_center()
                                .gap(6.0)
                                .child(kui_ui::text_el(ui, step.detail).text_size(12.0).line_height(16.0).text_color(p.muted))
                                .child(
                                    kui_ui::div(ui)
                                        .px_pad(5.0)
                                        .rounded(5.0)
                                        .bg(p.chip)
                                        .child(kui_ui::text_el(ui, step.tool).font_mono().text_size(11.0).line_height(16.0).text_color(p.text))
                                )
                        )
                );
            if show_dur {
                prow = prow.child(
                    kui_ui::text_el(ui, step.duration)
                        .flex_none()
                        .whitespace_nowrap()
                        .text_size(12.0)
                        .text_color(if step.status == RunStepStatus.Active { p.ink } else { p.muted })
                );
            }
            plan_rows = plan_rows.child(prow);
        }

        let plan_foot_label = match s.phase {
            Running => str(kui::tr(ui, "Running", "运行中"), " · ", current_idx, " of ", total_steps),
            Waiting => str(kui::tr(ui, "Waiting for approval", "等待审批"), " · ", current_idx, " of ", total_steps),
            Done => str(kui::tr(ui, "Completed", "已完成"), " · ", total_steps, " of ", total_steps),
            Stopped => str(kui::tr(ui, "Stopped", "已停止"), " · ", done_steps, " of ", total_steps),
        };
        let plan_foot_mark = match s.phase {
            Running => kui::pro_progress_ring(ui, 0.25 + 0.55 * spin_phase, 14.0, p.blue, 1.6),
            Waiting => kui::pro_progress_ring(ui, 0.65, 14.0, p.amber, 1.6),
            Done => kui::pro_check_draw(ui, key(base, "plan-done-chk"), true, 14.0, false, p.green),
            Stopped => kui_ui::div(ui).size(14.0).rounded_full().bg(p.chip),
        };

        let plan_block = kui_ui::div(ui)
            .w_full()
            .p(if compact { 12.0 } else { 16.0 })
            .pt(14.0)
            .rounded(14.0)
            .bg(frame_bg)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mb(10.0)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Tasks, 15.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Plan", "执行计划")).text_size(13.0).font_medium().text_color(p.ink))
                    )
                    .child(kui_ui::text_el(ui, str(total_steps, " ", kui::tr(ui, "steps", "步"))).text_size(12.0).text_color(p.muted))
            )
            .child(plan_rows)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(8.0)
                    .pt(12.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(plan_foot_mark)
                            .child(kui_ui::text_el(ui, plan_foot_label).text_size(12.5).text_color(p.muted))
                    )
                    .child(kui_ui::text_el(ui, str(elapsed_s, "s")).text_size(12.0).text_color(p.faint))
            );

        // Activity feed block (non-pending steps)
        var last_visible: i64 = -1;
        for si in 0..s.steps.len {
            if s.steps[si].status != RunStepStatus.Pending { last_visible = si; }
        }

        let grp_head_base = key(base, "grp-head");
        let grp_fold_base = key(base, "grp-fold");
        let grp_phase_base = key(base, "grp-phase");
        let shimmer_base = key(base, "grp-shimmer");

        var activity_col = kui_ui::div(ui).w_full().flex_col();
        for si in 0..s.steps.len {
            let step .= s.steps[si];
            if step.status == RunStepStatus.Pending { continue; }
            let is_last_entry = si == last_visible;
            let step_done = step.status == RunStepStatus.Done;
            let group_open = !s.is_group_collapsed(step.id);
            let n_calls = step.calls.len;

            var badge_el = kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .size(17.0)
                .rounded_full()
                .bg(if step_done { p.chip_hover } else { p.card })
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, str(si + 1)).text_size(10.5).font_medium().text_color(if step_done { p.ink } else { p.muted }));
            if !step_done {
                badge_el = badge_el.border_1().border_color(p.line_strong);
            }

            var entry = kui_ui::div(ui)
                .w_full()
                .relative()
                .pl(28.0)
                .pb(if is_last_entry { 12.0 } else { 18.0 })
                .flex_col()
                .gap(8.0);
            if !is_last_entry {
                entry = entry.child(
                    kui_ui::div(ui)
                        .absolute()
                        .left(8.0)
                        .top(22.0)
                        .bottom(4.0)
                        .w(1.0)
                        .bg(p.line_strong)
                );
            }
            entry = entry
                .child(badge_el)
                .child(
                    kui_ui::div(ui)
                        .min_h(18.0)
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, step.title).text_size(13.0).font_medium().text_color(p.ink))
                );

            if n_calls > 0 && step.status != RunStepStatus.Waiting {
                let group_lbl = if step.status == RunStepStatus.Active {
                    str(kui::tr(ui, "Using tools…", "正在调用工具…"))
                } else if n_calls == 1 {
                    str(kui::tr(ui, "Used 1 tool", "已调用 1 个工具"))
                } else {
                    str(kui::tr(ui, "Used", "已调用"), " ", n_calls, " ", kui::tr(ui, "tools", "个工具"))
                };

                var stack = kui_ui::div(ui).flex_row().items_center();
                for ci in 0..n_calls {
                    var tile_wrap = kui_ui::div(ui).flex_none().child(render_run_app_tile(ui, step.calls[ci].app, 20.0, p));
                    if ci > 0 { tile_wrap = tile_wrap.ml(-4.0); }
                    stack = stack.child(tile_wrap);
                }

                let lbl_el = if step.status == RunStepStatus.Active {
                    kui::pro_shimmer_text(ui, kui_ui::eid_child(shimmer_base, step.id), group_lbl[..], p.muted, p.ink, 12.5, 18.0)
                } else {
                    kui_ui::text_el(ui, group_lbl[..]).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap()
                };

                let ghead = kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(grp_head_base, step.id))
                    .role(kgpui::Role.Button)
                    .aria_label(group_lbl[..])
                    .tab_index(0)
                    .expanded(group_open)
                    .min_h(30.0)
                    .ml(-6.0)
                    .pl(6.0)
                    .pr(10.0)
                    .rounded(8.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(stack)
                    .child(lbl_el)
                    .child(kui_ui::text_el(ui, step.duration).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                    .child(kui::pro_icon(ui, if group_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted));

                entry = entry.child(kui_ui::div(ui).flex_row().child(ghead));

                let gfold_id = kui_ui::eid_child(grp_fold_base, step.id);
                let gamt = kui::pro_phase(ui, kui_ui::eid_child(grp_phase_base, step.id), group_open, 0.24, 0.24);
                if group_open || gamt > 0.002 {
                    var clist = kui_ui::div(ui).w_full().flex_col().gap(8.0);
                    for ci in 0..n_calls {
                        clist = clist.child(render_call_card(s, ui, base, step.calls[ci], spin_phase, p));
                    }
                    entry = entry.child(kui::pro_fold(ui, gfold_id, gamt, n_calls * 52.0, clist).id_u64(kui_ui::eid_child(gfold_id, "wrap")));
                }
            }

            if step.approval.present {
                let note = match step.approval.decision {
                    Pending => {
                        let ac = if p.dark { p.amber } else { p.amber_ink };
                        kui_ui::div(ui)
                            .flex_row()
                            .flex_wrap()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Lock, 14.0, ac))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Waiting on your approval", "等待你批准该操作")).text_size(12.5).text_color(ac))
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(key(base, "focus-approval-link"))
                                    .role(kgpui::Role.Button)
                                    .aria_label(kui::tr(ui, "Review", "前往审阅"))
                                    .tab_index(0)
                                    .border_b_1()
                                    .border_color(p.ink)
                                    .focus_ring(p.focus)
                                    .cursor_pointer()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Review", "前往审阅")).text_size(12.5).font_medium().text_color(p.ink))
                            )
                    },
                    Approved => {
                        let gc = if p.dark { p.green } else { p.green_ink };
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, gc))
                            .child(kui_ui::text_el(ui, str(kui::tr(ui, "Approved by", "已由"), " ", s.user_name, kui::tr(ui, "", " 批准"))).text_size(12.5).text_color(gc))
                    },
                    Denied => kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.red_ink))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Denied — run stopped", "已拒绝 — 运行已终止")).text_size(12.5).text_color(p.red_ink)),
                };
                entry = entry.child(note);
            }

            activity_col = activity_col.child(entry);
        }

        // Active step loader chip with pro_phase presence + pro_view_transition
        var active_loader_title: const u8[:] = "";
        for st in s.steps {
            if st.status == RunStepStatus.Active {
                active_loader_title = st.title;
                break;
            }
        }
        let has_loader = active_loader_title.len > 0;
        if has_loader {
            s.last_loader_title = active_loader_title;
        }
        let loader_amt = kui::pro_phase(ui, key(base, "act-loader-pres"), has_loader, 0.18, 0.14);

        var activity_block = kui_ui::div(ui)
            .w_full()
            .p(if compact { 12.0 } else { 16.0 })
            .pt(14.0)
            .rounded(14.0)
            .bg(frame_bg)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mb(12.0)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(kui_ui::svg_el(ui, ACTIVITY_BOX_SVG, 15.0, 24.0, p.muted))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Activity", "活动明细")).text_size(13.0).font_medium().text_color(p.ink))
                    )
                    .child(kui_ui::text_el(ui, str(current_idx, " of ", total_steps)).text_size(12.0).text_color(p.muted))
            )
            .child(activity_col);

        if (has_loader || loader_amt > 0.002) && s.last_loader_title.len > 0 {
            let chip_inner = kui_ui::div(ui)
                .flex_row()
                .child(
                    kui_ui::div(ui)
                        .h(26.0)
                        .pl(7.0)
                        .pr(10.0)
                        .rounded(6.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_progress_ring(ui, 0.30 + 0.55 * spin_phase, 13.0, p.blue, 1.5))
                        .child(kui_ui::text_el(ui, s.last_loader_title).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                );
            let loader_tx = kui::pro_view_transition(ui, key(base, "act-loader-vtx"), kui_ui::eid_hash(s.last_loader_title) as! i64, chip_inner);
            activity_block = activity_block.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "act-loader-chip"))
                    .ml(28.0)
                    .opacity(loader_amt)
                    .flex_row()
                    .child(loader_tx)
            );
        }

        body_el = kui_ui::div(ui)
            .max_w(720.0)
            .w_full()
            .flex_none()
            .flex_col()
            .gap(12.0)
            .child(hero.flex_none())
            .child(plan_block.flex_none())
            .child(activity_block.flex_none());
    }

    let body_state_key: i64 = if is_loading { 0 } else if is_empty { 1 } else { 2 };
    let body_tx = kui::pro_view_transition(ui, key(base, "run-body-vtx"), body_state_key, body_el)
        .flex_none()
        .items_center();

    let pt_px: f32 = if compact { 12.0 } else if narrow_mid { 16.0 } else { 20.0 };
    let px_px: f32 = if compact { 12.0 } else if narrow_mid { 16.0 } else if main_w < 680.0 { 22.0 } else { 32.0 };
    let pb_px: f32 = if compact { 24.0 } else { 40.0 };

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page"))
        .role(kgpui::Role.Group)
        .tab_index(0)
        .relative()
        .size_full()
        .min_h_0()
        .min_w_0()
        .overflow_hidden()
        .flex_col()
        .bg(p.panel)
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "run-scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .pt(pt_px)
                .px_pad(px_px)
                .pb(pb_px)
                .flex_col()
                .items_center()
                .child(body_tx)
        );

    // Run options dropdown menu with pro_phase presence (0.18s / 0.12s + 4px settle)
    let opt_amt = kui::pro_phase(ui, key(base, "run-opt-pres"), s.options_open, 0.18, 0.12);
    if s.options_open || opt_amt > 0.002 {
        let opt_right: f32 = if !panel_open { 46.0 } else { 12.0 };
        let opt_pop = kui_ui::div(ui)
            .id_u64(key(base, "run-options-pop"))
            .role(kgpui::Role.Menu)
            .absolute()
            .overlay()
            .z_index(20)
            .top(44.0 - 4.0 * (1.0 - opt_amt))
            .right(opt_right)
            .w(196.0)
            .p(5.0)
            .rounded(11.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .opacity(opt_amt)
            .flex_col()
            .gap(2.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "opt-replay"))
                    .role(kgpui::Role.MenuItem)
                    .aria_label(kui::tr(ui, "Replay run", "重放运行"))
                    .tab_index(0)
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Replay run", "重放运行")).text_size(12.5).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "opt-skip-approval"))
                    .role(kgpui::Role.MenuItem)
                    .aria_label(kui::tr(ui, "Jump to approval", "跳至审批步骤"))
                    .tab_index(0)
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Lock, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Jump to approval", "跳至审批步骤")).text_size(12.5).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "opt-open-panel"))
                    .role(kgpui::Role.MenuItem)
                    .aria_label(kui::tr(ui, "Toggle run details", "切换详情面板"))
                    .tab_index(0)
                    .h(30.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.SidebarRight, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Toggle run details", "切换详情面板")).text_size(12.5).text_color(p.ink))
            );
        page = page.child(opt_pop);
    }

    // Timed toast notification (hidden until user copies / approves / denies / accepts / stops)
    if s.toast_msg.len > 0 {
        page = page.child(kui::pro_timed_toast(ui, key(base, "run-toast"), s.toast, s.toast_msg));
    }

    page
}

// --- Top-Level Screen Render ---

fn render(s: AgentRunScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_id = key(base, "shell");

    s.update(ui, base);

    let rm = kui::disabled_motion() || ui.reduced_motion;
    let now_s = max(0.0, (kui_ui::now_secs() - s.started_at) as f32);
    if !rm && (s.loading || s.phase == RunPhase.Running || s.phase == RunPhase.Waiting) {
        ui.request_animation_frame();
    }
    let skel_phase: f32 = if rm { 0.3 } else { now_s * 0.85 - floor(now_s * 0.85) };
    let spin_phase: f32 = if rm { 0.5 } else { now_s * 1.25 - floor(now_s * 1.25) };
    let breathe: f32 = if rm { 1.0 } else { 0.45 + 0.55 * abs(sin(now_s * 2.2)) };

    if s.standalone {
        let show_side = ui.viewport_w >= 760.0;
        let main_w = max(1.0, ui.viewport_w - (if show_side { 356.0 } else { 0.0 }));
        let page = s.render_page(ui, base, main_w, skel_phase, spin_phase, breathe, p);
        var root = kui_ui::div(ui)
            .size_full()
            .min_h_0()
            .bg(p.panel)
            .flex_row()
            .child(kui_ui::div(ui).flex_1().min_w_0().h_full().child(page));

        if show_side {
            let p_title, p_badge, p_icon, p_body = render_inspector_body(s, ui, base, 356.0, skel_phase, p);
            let title_str = if p_badge > 0 { str(p_title, " · ", p_badge) } else { str(p_title) };
            root = root.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "standalone-panel"))
                    .w(356.0)
                    .h_full()
                    .flex_none()
                    .border_l_1()
                    .border_color(p.line)
                    .flex_col()
                    .child(
                        kui_ui::div(ui)
                            .h(44.0)
                            .px_pad(12.0)
                            .border_b_1()
                            .border_color(p.line_soft)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_icon(ui, p_icon, 13.0, p.muted))
                            .child(kui_ui::text_el(ui, title_str[..]).truncate().text_size(12.5).font_medium().text_color(p.ink))
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(key(base, "standalone-panel-scroll"))
                            .flex_1()
                            .min_h_0()
                            .w_full()
                            .overflow_y_scroll()
                            .flex_col()
                            .child(p_body.flex_none())
                    )
            );
        }
        return root;
    }

    // Framed AppShell mode (sidebar hidden < 680px, inspector hidden < 860px, resizable 280..520px)
    let side_w = s.shell.page_sidebar_width(ui, shell_id);
    s.shell.has_work_area = true;
    let inspector_w = s.shell.page_panel_width(ui, shell_id);
    let mobile = ui.viewport_w < 680.0;
    let right_vis = inspector_w > 1.0 && ui.viewport_w >= 860.0;
    let inset: f32 = if mobile { 16.0 } else if right_vis { 4.0 } else { 8.0 };
    let main_w = max(1.0, ui.viewport_w - side_w - inspector_w - inset);

    let page = s.render_page(ui, base, main_w, skel_phase, spin_phase, breathe, p);

    var panel = kui_ui::div(ui);
    var panel_idx: i32 = -1;
    if right_vis {
        let p_title, p_badge, p_icon, p_body = render_inspector_body(s, ui, base, s.shell.panel_width, skel_phase, p);
        let full_title = if p_badge > 0 { str(p_title, " · ", p_badge) } else { str(p_title) };
        panel = s.shell.inspector_panel(ui, shell_id, full_title[..], p_icon, p_body);
        panel_idx = panel.idx;
    }

    let nav_items: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home },
        kui::ShellNavItem { id: "chat", label: kui::tr(ui, "Chat", "对话"), icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "runs", label: kui::tr(ui, "Runs", "运行"), icon: kui::ProIcon.Play, badge: "3" },
        kui::ShellNavItem { id: "analytics", label: kui::tr(ui, "Analytics", "分析"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "deliverables", label: kui::tr(ui, "Deliverables", "交付物"), icon: kui::ProIcon.Folder },
        kui::ShellNavItem { id: "board-prep", label: "Board prep", icon: kui::ProIcon.Activity },
        kui::ShellNavItem { id: "revenue-ops", label: "Revenue ops", icon: kui::ProIcon.Coins },
        kui::ShellNavItem { id: "inbox-triage", label: "Inbox triage", icon: kui::ProIcon.Mail },
        kui::ShellNavItem { id: "workflows", label: "Workflows", icon: kui::ProIcon.GitBranch },
    ];
    let nav_groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 5 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Agents", "智能体"), start_idx: 5, count: 4 },
    ];

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_id,
        s.workspace,
        s.user_name,
        s.user_email,
        nav_items,
        nav_groups,
        panel_idx,
        inspector_w,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        let nav = s.shell.active_nav;
        let nav_en: const u8[:][9] = [
            "Home", "Chat", "Runs", "Analytics", "Deliverables",
            "Board prep", "Revenue ops", "Inbox triage", "Workflows",
        ];
        if nav >= 0 && nav < nav_en.len {
            s.emit(AgentRunEventKind.Navigate, nav_en[nav]);
        }
    }

    root
}

// Session-isolated demo previews (zero bitpacking loss across up to 16 concurrent slots)
var previews: AgentRunScreen[16] = [AgentRunScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("agent-run:preview") {
        s = new("agent-run");
    }
    s.render(ui)
}
