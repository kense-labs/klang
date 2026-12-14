// AgentRun — Autonomous agent run detail screen with live 5-step plan, grouped
// Stripe/Drive/Docs/Gmail/Calendar tool call traces, human-in-the-loop approval gate,
// 9-hunk inline memo diff reviewer, and tabbed deliverable viewers inside AppShell.
// Source-to-source pure-K port of KUI registry/src/components/agent_run.rs.

namespace kui_agent_run;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

let RUNS_PLAY_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M15.945 12.395c-.176.627-1.012 1.07-2.682 1.955-1.615.856-2.422 1.285-3.073 1.113-.269-.072-.514-.207-.712-.393C9 14.62 9 13.747 9 12s0-2.62.478-3.07c.198-.186.443-.321.712-.392.651-.173 1.458.256 3.073 1.112 1.67.886 2.506 1.329 2.682 1.955.073.259.073.531 0 .79Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

let STOP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M9.389 15.163c.504.337 1.207.337 2.611.337s2.107 0 2.611-.337a2 2 0 0 0 .552-.552c.337-.504.337-1.207.337-2.611s0-2.107-.337-2.611a2 2 0 0 0-.552-.552C14.107 8.5 13.404 8.5 12 8.5s-2.107 0-2.611.337a2 2 0 0 0-.552.552C8.5 9.893 8.5 10.596 8.5 12s0 2.107.337 2.611c.146.218.334.406.552.552Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

let BRAIN_AGENT_SVG: const u8[:] = "<path d=\"M7 4.5C5.343 4.5 4 5.843 4 7.5c0 .569.158 1.1.433 1.554C3.047 9.319 2 10.537 2 12s1.047 2.681 2.433 2.946M7 4.5C7 3.119 8.119 2 9.5 2S12 3.119 12 4.5v15c0 1.381-1.119 2.5-2.5 2.5S7 20.881 7 19.5c-1.657 0-3-1.343-3-3 0-.569.158-1.1.433-1.554M7 4.5c0 .818.393 1.544 1 2M4.433 14.946A3.01 3.01 0 0 1 6 13.671\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M17 19.5c1.657 0 3-1.343 3-3 0-.569-.158-1.1-.433-1.554C20.953 14.681 22 13.463 22 12s-1.047-2.682-2.433-2.947M17 19.5c0 1.381-1.119 2.5-2.5 2.5S12 20.881 12 19.5v-15C12 3.119 13.119 2 14.5 2S17 3.119 17 4.5c1.657 0 3 1.343 3 3 0 .569-.158 1.1-.433 1.553M17 19.5c0-.818-.393-1.544-1-2m3.567-8.447a3.01 3.01 0 0 1-1.567 1.276\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

let ACTIVITY_BOX_SVG: const u8[:] = "<path d=\"M4.318 19.682C3 18.364 3 16.243 3 12s0-6.364 1.318-7.682C5.636 3 7.757 3 12 3s6.364 0 7.682 1.318C21 5.636 21 7.757 21 12s0 6.364-1.318 7.682C18.364 21 16.243 21 12 21s-6.364 0-7.682-1.318Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"m7 14 2.793-2.793a1 1 0 0 1 1.414 0l1.586 1.586a1 1 0 0 0 1.414 0L17 10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

let BELL_HOOD_SVG: const u8[:] = "<path d=\"M20 18.501 18.349 7.934C17.86 4.806 15.166 2.5 12 2.5S6.14 4.806 5.651 7.934L4 18.501\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M20 18.5c0-1.657-3.582-3-8-3s-8 1.343-8 3 3.582 3 8 3 8-1.343 8-3Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M13 18.5h-2\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

let DIFF_SPARK_SVG: const u8[:] = "<path d=\"M8 1.75c.3 2.9 1.35 3.95 4.25 4.25-2.9.3-3.95 1.35-4.25 4.25C7.7 7.35 6.65 6.3 3.75 6 6.65 5.7 7.7 4.65 8 1.75Z\" fill=\"currentColor\"/><path d=\"M12.5 10.25c.15 1.25.6 1.7 1.75 1.75-1.15.15-1.6.6-1.75 1.75-.15-1.15-.6-1.6-1.75-1.75 1.15-.05 1.6-.5 1.75-1.75Z\" fill=\"currentColor\"/>";

let GDOC_TILE_SVG: const u8[:] = "<path d=\"M6 2h8.5L20 7.5V20a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2Z\" fill=\"currentColor\"/><path d=\"M14.5 2 20 7.5h-4a1.5 1.5 0 0 1-1.5-1.5Z\" fill=\"#A1C2FA\"/><path d=\"M8 11h8v1.4H8zm0 3h8v1.4H8zm0 3h5.5v1.4H8z\" fill=\"#ffffff\"/>";

let FILE_DOC_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" fill-opacity=\"0.45\"/><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"/><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"/>";

let FILE_SHEET_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" fill-opacity=\"0.45\"/><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"/><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"/><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"/><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"/><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"/>";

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
}

enum ApprovalDecision {
    Pending,
    Approved,
    Denied,
}

enum DiffHunkState {
    Pending,
    Accepted,
    Rejected,
}

enum RunFileKind {
    Document,
    Sheet,
    Image,
}

struct RunToolCall {
    id: const u8[:],
    app: const u8[:],
    name: const u8[:],
    summary: const u8[:],
    duration: const u8[:],
    args: const u8[:],
    result: const u8[:],
}

struct RunStepSpec {
    id: const u8[:],
    title: const u8[:],
    detail: const u8[:],
    tool: const u8[:],
    duration: const u8[:],
    call_start: i64,
    call_count: i64,
}

struct HunkSpec {
    prefix: const u8[:],
    deleted: const u8[:],
    inserted: const u8[:],
}

struct State {
    id_str: const u8[:],
    standalone: bool = false,
    active_nav: i64 = 2,      // "Runs"
    sidebar_open: bool = true,
    panel_open: bool = true,
    phase: RunPhase = RunPhase.Running,
    step_progress: i64 = 0,   // 0=step1 active, 1=step2 active, 2=step3 active, 3=step4 waiting, 4=step5 active, 5=done
    approval_decision: ApprovalDecision = ApprovalDecision.Pending,
    hunk_states: i64 = 0,     // 2 bits per hunk (9 hunks = 18 bits): 0=Pending, 1=Accepted, 2=Rejected
    selected_hunk: i64 = -1,  // -1=none, 0..8
    collapsed_groups: i64 = 0,// bit 0..4
    expanded_calls: i64 = 0,  // bit 0..7
    copied_slot: i64 = 0,     // 1..16
    copied_until: f32 = 0.0,
    open_file_mask: i64 = 0,  // bits 0..2 for files opened as tabs
    active_tab: i64 = 0,      // 0=NeedsInput, 1=file0, 2=file1, 3=file2
    sel_row: i64 = 0,
    sel_col: i64 = 1,
    options_open: bool = false,
    started_s: f32 = -1.0,
    frozen_secs: i64 = -1,
}

fn new(id: const u8[:] = "agent-run") -> State {
    State {
        id_str: id,
        standalone: false,
        active_nav: 2,
        sidebar_open: true,
        panel_open: true,
        phase: RunPhase.Running,
        step_progress: 0,
        approval_decision: ApprovalDecision.Pending,
        hunk_states: 0,
        selected_hunk: -1,
        collapsed_groups: 0,
        expanded_calls: 0,
        copied_slot: 0,
        copied_until: 0.0,
        open_file_mask: 0,
        active_tab: 0,
        sel_row: 0,
        sel_col: 1,
        options_open: false,
        started_s: -1.0,
        frozen_secs: -1,
    }
}

fn phase_to_i64(ph: RunPhase) -> i64 {
    match ph {
        Running => 0,
        Waiting => 1,
        Done => 2,
        Stopped => 3,
    }
}

fn phase_from_i64(v: i64) -> RunPhase {
    match v {
        1 => RunPhase.Waiting,
        2 => RunPhase.Done,
        3 => RunPhase.Stopped,
        _ => RunPhase.Running,
    }
}

fn decision_to_i64(d: ApprovalDecision) -> i64 {
    match d {
        Pending => 0,
        Approved => 1,
        Denied => 2,
    }
}

fn decision_from_i64(v: i64) -> ApprovalDecision {
    match v {
        1 => ApprovalDecision.Approved,
        2 => ApprovalDecision.Denied,
        _ => ApprovalDecision.Pending,
    }
}

fn get_hunk_state(mask: i64, idx: i64) -> DiffHunkState {
    let bits = (mask >> (idx * 2)) & 3;
    match bits {
        1 => DiffHunkState.Accepted,
        2 => DiffHunkState.Rejected,
        _ => DiffHunkState.Pending,
    }
}

fn set_hunk_state(mask: i64, idx: i64, st_val: i64) -> i64 {
    let clear = ~(3 << (idx * 2));
    (mask & clear) | ((st_val & 3) << (idx * 2))
}

fn pending_hunk_count(mask: i64) -> i64 {
    var cnt: i64 = 0;
    for i in 0..9 {
        if ((mask >> (i * 2)) & 3) == 0 { cnt += 1; }
    }
    cnt
}

fn step_status_at(st: State&, idx: i64) -> RunStepStatus {
    if idx < st.step_progress {
        return RunStepStatus.Done;
    }
    if idx == st.step_progress {
        if idx == 3 {
            match st.approval_decision {
                Denied => { return RunStepStatus.Failed; },
                Approved => { return RunStepStatus.Done; },
                Pending => {
                    if st.phase == RunPhase.Waiting { return RunStepStatus.Waiting; }
                    if st.phase == RunPhase.Stopped { return RunStepStatus.Pending; }
                    return RunStepStatus.Waiting;
                },
            }
        }
        if st.phase == RunPhase.Running { return RunStepStatus.Active; }
        if st.phase == RunPhase.Waiting { return RunStepStatus.Waiting; }
        return RunStepStatus.Pending;
    }
    RunStepStatus.Pending
}

fn all_step_specs() -> RunStepSpec[5] {
    [
        RunStepSpec { id: "step-1", title: "Pull Q3 revenue and churn", detail: "From Stripe, July to September", tool: "stripe.query", duration: "1.3s", call_start: 0, call_count: 2 },
        RunStepSpec { id: "step-2", title: "Read last quarter's board memo", detail: "Keeps the structure the board knows", tool: "search", duration: "0.9s", call_start: 2, call_count: 2 },
        RunStepSpec { id: "step-3", title: "Update the memo draft", detail: "Revenue, churn and the Q4 outlook", tool: "docs.write", duration: "1.4s", call_start: 4, call_count: 2 },
        RunStepSpec { id: "step-4", title: "Send the draft to Maya", detail: "Needs your approval first", tool: "gmail.send", duration: "0.5s", call_start: 6, call_count: 1 },
        RunStepSpec { id: "step-5", title: "Book a review with Maya", detail: "30 minutes before the board meeting", tool: "calendar.create", duration: "0.8s", call_start: 7, call_count: 1 },
    ]
}

fn all_tool_calls() -> RunToolCall[8] {
    [
        RunToolCall {
            id: "c1-rev", app: "stripe", name: "stripe.query", summary: "Revenue by month, Q3", duration: "700ms",
            args: "{\n  \"metric\": \"net_revenue\",\n  \"period\": \"2026-Q3\",\n  \"group_by\": \"month\"\n}",
            result: "{\n  \"jul\": \"$1.31M\",\n  \"aug\": \"$1.42M\",\n  \"sep\": \"$1.57M\",\n  \"q3_total\": \"$4.30M\",\n  \"yoy_growth\": \"21%\"\n}",
        },
        RunToolCall {
            id: "c1-churn", app: "stripe", name: "stripe.query", summary: "Customer churn, Q3", duration: "0.1s",
            args: "{\n  \"metric\": \"logo_churn\",\n  \"segment\": \"enterprise\",\n  \"period\": \"2026-Q3\"\n}",
            result: "{\n  \"churn_rate\": \"1.8%\",\n  \"new_enterprise_customers\": 6\n}",
        },
        RunToolCall {
            id: "c2-drive", app: "google drive", name: "drive.search", summary: "Board memo – Q2", duration: "480ms",
            args: "{\n  \"query\": \"Board memo Q2\",\n  \"folder\": \"Board Updates\"\n}",
            result: "{\n  \"file_id\": \"doc_q2_board\",\n  \"name\": \"Board memo – Q2\"\n}",
        },
        RunToolCall {
            id: "c2-doc", app: "gdoc", name: "docs.read", summary: "Outline and KPI baseline", duration: "420ms",
            args: "{\n  \"doc_id\": \"doc_q2_board\"\n}",
            result: "{\n  \"sections\": [\"Revenue\", \"Retention\", \"Q4 Outlook\"]\n}",
        },
        RunToolCall {
            id: "c3-write", app: "gdoc", name: "docs.write", summary: "Rewrote Revenue & Q4 outlook section", duration: "860ms",
            args: "{\n  \"file\": \"board-memo-q3.md\",\n  \"section\": \"Revenue\"\n}",
            result: "{\n  \"hunks\": 9,\n  \"status\": \"draft_ready\"\n}",
        },
        RunToolCall {
            id: "c3-chart", app: "google drive", name: "sheets.export_chart", summary: "Exported churn-chart.png from q3-revenue.csv", duration: "540ms",
            args: "{\n  \"source\": \"q3-revenue.csv\",\n  \"target\": \"churn-chart.png\"\n}",
            result: "{\n  \"saved\": \"churn-chart.png\",\n  \"resolution\": \"1200x680\"\n}",
        },
        RunToolCall {
            id: "c4-gmail", app: "gmail", name: "gmail.send", summary: "Email Q3 board memo draft to Maya Lin", duration: "520ms",
            args: "{\n  \"to\": \"maya@acme.com\",\n  \"subject\": \"Q3 board memo – draft for review\",\n  \"attachments\": [\"board-memo-q3.md\", \"churn-chart.png\"]\n}",
            result: "{\n  \"message_id\": \"msg_q3_9941\",\n  \"status\": \"sent\"\n}",
        },
        RunToolCall {
            id: "c5-cal", app: "google calendar", name: "calendar.create", summary: "Hold 30m board memo review with Maya", duration: "780ms",
            args: "{\n  \"attendees\": [\"maya@acme.com\", \"alex@acme.com\"],\n  \"duration_min\": 30,\n  \"slot\": \"Thu 10:00 AM\"\n}",
            result: "{\n  \"event_id\": \"cal_8820\",\n  \"status\": \"confirmed\"\n}",
        },
    ]
}

fn all_hunks() -> HunkSpec[9] {
    [
        HunkSpec { prefix: "Revenue grew ", deleted: "18", inserted: "21" },
        HunkSpec { prefix: "% in Q3 to $4.", deleted: "2M", inserted: "3M" },
        HunkSpec { prefix: ", ", deleted: "mostly ", inserted: "" },
        HunkSpec { prefix: "driven by ", deleted: "", inserted: "six " },
        HunkSpec { prefix: "new enterprise customers. Churn ", deleted: "stayed flat at 2.", inserted: "fell to 1.8" },
        HunkSpec { prefix: "%, and ", deleted: "we expect ", inserted: "" },
        HunkSpec { prefix: "the pipeline ", deleted: "to carry into", inserted: "supports raising" },
        HunkSpec { prefix: " the Q4 ", deleted: "without changes to the plan", inserted: "target" },
        HunkSpec { prefix: " ", deleted: "", inserted: "by 5%" },
    ]
}

fn render_run_app_tile(ui: kui_ui::Ui&, app: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    if app == "gdoc" {
        let rad = max(5.0, min(8.0, side * 0.30));
        let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line_strong };
        return kui_ui::div(ui)
            .size(side).flex_none().rounded(rad).bg(p.logo_tile).border_1().border_color(bdr)
            .flex_row().items_center().justify_center()
            .child(kui_ui::svg_el(ui, GDOC_TILE_SVG, side * 0.62, 24.0, kui_ui::rgb(0x4285F4)));
    }
    if app == "google calendar" {
        let rad = max(5.0, min(8.0, side * 0.30));
        let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line_strong };
        return kui_ui::div(ui)
            .size(side).flex_none().rounded(rad).bg(p.logo_tile).border_1().border_color(bdr)
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Calendar, side * 0.56, p.blue));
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

fn render_call_card(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    call_idx: i64,
    call: RunToolCall,
    done: bool,
    now_s: f32,
    spin_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bit = (1 as i64) << call_idx;
    let is_open = (st.expanded_calls & bit) != 0;
    let head_id = kui_ui::eid_child(base, call.id);
    if ui.was_clicked(head_id) {
        st.expanded_calls = st.expanded_calls ^ bit;
    }

    let a_slot = call_idx * 2 + 1;
    let r_slot = call_idx * 2 + 2;
    let a_copied = st.copied_slot == a_slot && now_s < st.copied_until;
    let r_copied = st.copied_slot == r_slot && now_s < st.copied_until;

    let cp_a_el, cp_a_clk = kui::pro_icon_btn(ui, str(st.id_str, ":cpa:", call.id), if a_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, kui::tr(ui, "Copy arguments", "复制参数"), 24.0, a_copied);
    let cp_r_el, cp_r_clk = kui::pro_icon_btn(ui, str(st.id_str, ":cpr:", call.id), if r_copied { kui::ProIcon.Check } else { kui::ProIcon.Copy }, kui::tr(ui, "Copy result", "复制结果"), 24.0, r_copied);
    if cp_a_clk { st.copied_slot = a_slot; st.copied_until = now_s + 1.6; }
    if cp_r_clk { st.copied_slot = r_slot; st.copied_until = now_s + 1.6; }

    let status_mark = if done {
        kui_ui::div(ui)
            .size(14.0).rounded_full().bg(p.blue).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 9.0, kui_ui::rgb(0xFFFFFF)))
    } else {
        kui::pro_progress_ring(ui, 0.30 + 0.55 * spin_phase, 14.0, p.blue)
    };

    let head = kui_ui::div(ui)
        .id_u64(head_id).role(kgpui::Role.Button).tab_index(0)
        .min_h(40.0).px_pad(11.0).py_pad(6.0).cursor_pointer().hover_bg(p.hover)
        .flex_row().items_center().gap(9.0)
        .child(render_run_app_tile(ui, call.app, 20.0, p))
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(7.0).overflow_hidden()
                .child(kui_ui::text_el(ui, call.name).flex_none().whitespace_nowrap().font_mono().text_size(11.5).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, call.summary).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.text))
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                .child(status_mark)
                .child(kui_ui::text_el(ui, call.duration).whitespace_nowrap().text_size(11.5).text_color(p.muted))
                .child(kui::pro_icon(ui, if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted))
        );

    var card = kui_ui::div(ui)
        .w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
        .child(head);

    if is_open {
        let code_bg = if p.dark { kui_ui::rgb(0x212123) } else { kui_ui::rgb(0xFAFAFA) };
        card = card.child(
            kui_ui::div(ui)
                .w_full().px_pad(11.0).pt(9.0).pb(11.0).border_t_1().border_color(p.line).flex_col().gap(9.0)
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(4.0)
                        .child(
                            kui_ui::div(ui).h(24.0).flex_row().items_center().justify_between()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "ARGUMENTS", "调用参数")).text_size(10.0).font_medium().text_color(p.muted))
                                .child(cp_a_el)
                        )
                        .child(
                            kui_ui::div(ui).w_full().p(8.0).rounded(8.0).bg(code_bg).border_1().border_color(p.line)
                                .child(kui_ui::text_el(ui, call.args).font_mono().text_size(11.0).line_height(16.5).text_color(p.text))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_col().gap(4.0)
                        .child(
                            kui_ui::div(ui).h(24.0).flex_row().items_center().justify_between()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "RESULT", "返回结果")).text_size(10.0).font_medium().text_color(p.muted))
                                .child(cp_r_el)
                        )
                        .child(
                            kui_ui::div(ui).w_full().p(8.0).rounded(8.0).bg(code_bg).border_1().border_color(p.line)
                                .child(kui_ui::text_el(ui, call.result).font_mono().text_size(11.0).line_height(16.5).text_color(p.text))
                        )
                )
        );
    }

    card
}

fn render_draft_card(st: State&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let hunks = all_hunks();
    let frame_del = if p.dark { kgpui::hsla(4.0 / 360.0, 1.0, 0.69, 0.16) } else { kgpui::hsla(4.0 / 360.0, 0.86, 0.58, 0.10) };
    let frame_add = if p.dark { kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.16) } else { kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.13) };

    // Handle hunk clicks first
    for hi in 0..9 {
        let hid = kui_ui::eid_index(kui_ui::eid_child(base, "hunk"), hi);
        if ui.was_clicked(hid) {
            st.selected_hunk = if st.selected_hunk == hi { -1 } else { hi };
        }
    }

    // Build selected hunk bar actions if open
    var sel_bar_el = kui_ui::div(ui).h(0.0);
    var show_sel_bar = false;
    if st.selected_hunk >= 0 && st.selected_hunk < 9 {
        let hs = get_hunk_state(st.hunk_states, st.selected_hunk);
        match hs {
            Pending => {
                show_sel_bar = true;
                let rej_el, rej_clk = kui::pro_btn(ui, str(st.id_str, ":hunk-rej"), kui::tr(ui, "Reject (N)", "拒绝 (N)"), kui::ProBtnStyle.Secondary, 26.0);
                let acc_el, acc_clk = kui::pro_btn_icon(ui, str(st.id_str, ":hunk-acc"), kui::ProIcon.Check, kui::tr(ui, "Accept (Y)", "接受 (Y)"), kui::ProBtnStyle.Primary, 26.0);
                if rej_clk {
                    st.hunk_states = set_hunk_state(st.hunk_states, st.selected_hunk, 2);
                    st.selected_hunk = -1;
                    show_sel_bar = false;
                } else if acc_clk {
                    st.hunk_states = set_hunk_state(st.hunk_states, st.selected_hunk, 1);
                    st.selected_hunk = -1;
                    show_sel_bar = false;
                }
                if show_sel_bar {
                    sel_bar_el = kui_ui::div(ui)
                        .w_full().mt(8.0).p(5.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
                        .flex_row().items_center().justify_between().gap(6.0)
                        .child(kui_ui::text_el(ui, str(kui::tr(ui, "Change", "修改"), " #", st.selected_hunk + 1)).pl(4.0).text_size(11.5).text_color(p.muted))
                        .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).child(rej_el).child(acc_el));
                }
            },
            _ => {
                st.selected_hunk = -1;
            },
        }
    }

    // Footer buttons
    var pending_n = pending_hunk_count(st.hunk_states);
    var foot_el = kui_ui::div(ui);
    if pending_n > 0 {
        let r_all_el, r_all_clk = kui::pro_btn(ui, str(st.id_str, ":dfc-reject-all"), kui::tr(ui, "Reject all", "全部拒绝"), kui::ProBtnStyle.Secondary, 26.0);
        let a_all_el, a_all_clk = kui::pro_btn(ui, str(st.id_str, ":dfc-accept-all"), kui::tr(ui, "Accept all", "全部接受"), kui::ProBtnStyle.Primary, 26.0);
        if r_all_clk {
            for hi in 0..9 {
                if ((st.hunk_states >> (hi * 2)) & 3) == 0 {
                    st.hunk_states = set_hunk_state(st.hunk_states, hi, 2);
                }
            }
            st.selected_hunk = -1;
            pending_n = 0;
        } else if a_all_clk {
            for hi in 0..9 {
                if ((st.hunk_states >> (hi * 2)) & 3) == 0 {
                    st.hunk_states = set_hunk_state(st.hunk_states, hi, 1);
                }
            }
            st.selected_hunk = -1;
            pending_n = 0;
        }
        foot_el = kui_ui::div(ui)
            .w_full().min_h(42.0).pl(12.0).pr(8.0).py_pad(7.0).border_t_1().border_color(p.line)
            .flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).min_w(20.0).h(20.0).px_pad(6.0).rounded(5.0).bg(p.chip)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, str(pending_n)).text_size(11.5).font_medium().text_color(p.ink))
            )
            .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(r_all_el).child(a_all_el));
    } else {
        let undo_el, undo_clk = kui::pro_btn_icon(ui, str(st.id_str, ":dfc-undo"), kui::ProIcon.Undo, kui::tr(ui, "Undo", "撤销"), kui::ProBtnStyle.Secondary, 26.0);
        if undo_clk {
            st.hunk_states = 0;
            st.selected_hunk = -1;
        }
        foot_el = kui_ui::div(ui)
            .w_full().min_h(42.0).pl(12.0).pr(8.0).py_pad(7.0).border_t_1().border_color(p.line)
            .flex_row().items_center().justify_between().gap(8.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.green_ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "All changes reviewed", "已审阅全部修改")).text_size(12.0).font_medium().text_color(p.green_ink))
            )
            .child(undo_el);
    }

    // Flow tokens
    var flow = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(2.0);
    for hi in 0..9 {
        let hk = hunks[hi];
        if hk.prefix.len > 0 {
            flow = flow.child(kui_ui::text_el(ui, hk.prefix).text_size(12.0).line_height(20.0).text_color(p.ink));
        }
        let hs = get_hunk_state(st.hunk_states, hi);
        match hs {
            Accepted => {
                if hk.inserted.len > 0 {
                    flow = flow.child(kui_ui::text_el(ui, hk.inserted).text_size(12.0).line_height(20.0).text_color(p.ink));
                }
            },
            Rejected => {
                if hk.deleted.len > 0 {
                    flow = flow.child(kui_ui::text_el(ui, hk.deleted).text_size(12.0).line_height(20.0).text_color(p.ink));
                }
            },
            Pending => {
                let hid = kui_ui::eid_index(kui_ui::eid_child(base, "hunk"), hi);
                let is_sel = st.selected_hunk == hi;
                var hbox = kui_ui::div(ui)
                    .id_u64(hid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .rounded(4.0).flex_row().items_center().gap(2.0);
                if is_sel {
                    hbox = hbox.border_1().border_color(p.focus);
                }
                if hk.deleted.len > 0 {
                    hbox = hbox.child(
                        kui_ui::div(ui).px_pad(3.0).rounded(4.0).bg(frame_del)
                            .child(kui_ui::text_el(ui, hk.deleted).text_size(12.0).line_height(19.0).text_color(p.red_ink))
                    );
                }
                if hk.inserted.len > 0 {
                    hbox = hbox.child(
                        kui_ui::div(ui).px_pad(3.0).rounded(4.0).bg(frame_add)
                            .child(kui_ui::text_el(ui, hk.inserted).text_size(12.0).line_height(19.0).text_color(p.ink))
                    );
                }
                flow = flow.child(hbox);
            },
        }
    }
    flow = flow.child(kui_ui::text_el(ui, ".").text_size(12.0).line_height(20.0).text_color(p.ink));

    var body = kui_ui::div(ui)
        .w_full().p(12.0).pb(14.0).flex_col()
        .child(
            kui_ui::div(ui).mb(7.0).flex_row().items_center().gap(6.0)
                .child(kui_ui::svg_el(ui, DIFF_SPARK_SVG, 14.0, 16.0, p.blue))
                .child(kui_ui::text_el(ui, "Board memo – Q3 · Revenue").flex_1().min_w_0().truncate().text_size(12.0).text_color(p.text))
        )
        .child(flow);

    if show_sel_bar {
        body = body.child(sel_bar_el);
    }

    kui_ui::div(ui)
        .w_full().rounded(12.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
        .child(body)
        .child(foot_el)
}

fn render_file_viewer(st: State&, ui: kui_ui::Ui&, base: u64, file_idx: i64, p: kui::ProPalette) -> kui_ui::El {
    let f_names: const u8[:][3] = ["board-memo-q3.md", "q3-revenue.csv", "churn-chart.png"];
    let f_subs: const u8[:][3] = ["Markdown · Updated just now", "Spreadsheet · 4 rows × 4 columns", "PNG Chart · 1200 × 680"];
    let f_kind = match file_idx {
        1 => RunFileKind.Sheet,
        2 => RunFileKind.Image,
        _ => RunFileKind.Document,
    };

    let head = kui_ui::div(ui)
        .w_full().flex_row().items_center().gap(10.0)
        .child(
            kui_ui::div(ui).size(28.0).flex_none().rounded(7.0).bg(p.chip)
                .flex_row().items_center().justify_center()
                .child(render_file_chip_glyph(ui, f_kind, 14.0, p))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_col()
                .child(kui_ui::text_el(ui, f_names[file_idx]).truncate().text_size(13.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, f_subs[file_idx]).truncate().text_size(11.0).text_color(p.muted))
        );

    var content = kui_ui::div(ui);
    if file_idx == 0 {
        content = kui_ui::div(ui)
            .w_full().p(12.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(9.0)
            .child(kui_ui::text_el(ui, "Board memo – Q3").text_size(15.0).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, "Revenue grew 21% in Q3 to $4.3M, driven by six new enterprise customers. Churn fell to 1.8%, and the pipeline supports raising the Q4 target by 5%.").text_size(12.0).line_height(18.0).text_color(p.text))
            .child(kui_ui::text_el(ui, "Net dollar retention reached 118% across annual cohorts following the shared-folders rollout.").text_size(12.0).line_height(18.0).text_color(p.text))
            .child(
                kui_ui::div(ui).pt(2.0).flex_col().gap(4.0)
                    .child(kui_ui::div(ui).flex_row().items_start().gap(7.0).child(kui_ui::text_el(ui, "•").text_size(12.0).text_color(p.muted)).child(kui_ui::text_el(ui, "Q3 net revenue: $4.30M (+21% YoY)").flex_1().min_w_0().text_size(12.0).text_color(p.ink)))
                    .child(kui_ui::div(ui).flex_row().items_start().gap(7.0).child(kui_ui::text_el(ui, "•").text_size(12.0).text_color(p.muted)).child(kui_ui::text_el(ui, "Enterprise logo churn: 1.8% (-20 bps QoQ)").flex_1().min_w_0().text_size(12.0).text_color(p.ink)))
                    .child(kui_ui::div(ui).flex_row().items_start().gap(7.0).child(kui_ui::text_el(ui, "•").text_size(12.0).text_color(p.muted)).child(kui_ui::text_el(ui, "Proposed Q4 ARR target increase: +5%").flex_1().min_w_0().text_size(12.0).text_color(p.ink)))
            );
    } else if file_idx == 1 {
        let headers: const u8[:][4] = ["Month", "Net Revenue", "New Logos", "Logo Churn"];
        let cells: const u8[:][16] = [
            "July", "$1,310,000", "1", "2.0%",
            "August", "$1,420,000", "2", "1.9%",
            "September", "$1,570,000", "3", "1.8%",
            "Q3 Total", "$4,300,000", "6", "1.8%",
        ];
        for ri in 0..4 {
            for ci in 0..4 {
                let cid = kui_ui::eid_index(kui_ui::eid_child(base, "rcell"), ri * 4 + ci);
                if ui.was_clicked(cid) {
                    st.sel_row = ri;
                    st.sel_col = ci;
                }
            }
        }
        let col_lbls: const u8[:][4] = ["A", "B", "C", "D"];
        let sr = if st.sel_row >= 0 && st.sel_row < 4 { st.sel_row } else { 0 };
        let sc = if st.sel_col >= 0 && st.sel_col < 4 { st.sel_col } else { 0 };
        let cur_val = cells[sr * 4 + sc];

        var hdr_row = kui_ui::div(ui).w_full().h(24.0).bg(p.subtle).border_b_1().border_color(p.line).flex_row();
        for ci in 0..4 {
            hdr_row = hdr_row.child(
                kui_ui::div(ui).flex_1().min_w_0().px_pad(5.0).flex_row().items_center()
                    .child(kui_ui::text_el(ui, headers[ci]).truncate().text_size(10.5).font_medium().text_color(p.muted))
            );
        }

        var grid = kui_ui::div(ui).w_full().flex_col();
        for ri in 0..4 {
            var row_el = kui_ui::div(ui).w_full().h(26.0).border_b_1().border_color(p.line_soft).flex_row();
            let is_total = ri == 3;
            for ci in 0..4 {
                let cid = kui_ui::eid_index(kui_ui::eid_child(base, "rcell"), ri * 4 + ci);
                let chosen = ri == sr && ci == sc;
                var cell = kui_ui::div(ui)
                    .id_u64(cid).role(kgpui::Role.Cell).tab_index(0).cursor_pointer()
                    .flex_1().min_w_0().h_full().px_pad(5.0)
                    .bg(if chosen { p.accent_soft } else { kgpui::transparent_black() })
                    .hover_bg(if chosen { p.accent_soft } else { p.hover })
                    .flex_row().items_center();
                if chosen { cell = cell.border_1().border_color(p.blue); }
                let txt_el = if is_total {
                    kui_ui::text_el(ui, cells[ri * 4 + ci]).truncate().text_size(11.0).font_medium().text_color(p.ink)
                } else {
                    kui_ui::text_el(ui, cells[ri * 4 + ci]).truncate().text_size(11.0).text_color(p.ink)
                };
                row_el = row_el.child(cell.child(txt_el));
            }
            grid = grid.child(row_el);
        }

        content = kui_ui::div(ui)
            .w_full().rounded(10.0).bg(p.card).border_1().border_color(p.line).overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).w_full().h(28.0).px_pad(8.0).border_b_1().border_color(p.line).flex_row().items_center().gap(8.0)
                    .child(kui_ui::text_el(ui, str(col_lbls[sc], sr + 1)).w(28.0).font_mono().text_size(11.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, "fx").text_size(11.0).text_color(p.faint))
                    .child(kui_ui::text_el(ui, cur_val).flex_1().min_w_0().truncate().text_size(11.5).text_color(p.ink))
            )
            .child(hdr_row)
            .child(grid)
            .child(
                kui_ui::div(ui).w_full().h(26.0).px_pad(10.0).flex_row().items_center().justify_end().gap(10.0)
                    .child(kui_ui::text_el(ui, "Sum $4.30M").text_size(10.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, "Avg $1.43M").text_size(10.5).text_color(p.muted))
                    .child(kui_ui::text_el(ui, "Count 4").text_size(10.5).text_color(p.muted))
            );
    } else {
        let series: f32[8] = [2.4, 2.3, 2.2, 2.1, 2.0, 2.0, 1.9, 1.8];
        content = kui_ui::div(ui)
            .w_full().p(12.0).rounded(10.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(10.0)
            .child(kui_ui::text_el(ui, "Enterprise Logo Churn (Q1–Q3)").text_size(13.0).font_medium().text_color(p.ink))
            .child(kui::pro_trend_canvas(ui, series, 240.0, 112.0, p.pink))
            .child(kui_ui::text_el(ui, "Quarterly enterprise churn trend exported from Stripe billing cohorts.").text_size(11.5).line_height(17.0).text_color(p.muted));
    }

    kui_ui::div(ui).w_full().flex_col().gap(12.0).child(head).child(content)
}

fn render_inspector(st: State&, ui: kui_ui::Ui&, base: u64, panel_w: f32, now_s: f32, p: kui::ProPalette) -> kui_ui::El {
    let frame_bg = kgpui::hsla(0.0, 0.0, if p.dark { 1.0 } else { 0.0 }, if p.dark { 0.03 } else { 0.02 });
    let pending_approval = st.step_progress >= 3 && st.approval_decision == ApprovalDecision.Pending && st.phase == RunPhase.Waiting;
    let show_approval_card = st.step_progress >= 3 || st.approval_decision != ApprovalDecision.Pending;

    // Close panel button
    let close_el, close_clk = kui::pro_icon_btn(ui, str(st.id_str, ":insp-close"), kui::ProIcon.Close, kui::tr(ui, "Close details", "关闭详情"), 24.0, false);
    if close_clk { st.panel_open = false; }

    // File chip clicks
    let f_names: const u8[:][3] = ["board-memo-q3.md", "q3-revenue.csv", "churn-chart.png"];
    for fi in 0..3 {
        let fcid = kui_ui::eid_index(kui_ui::eid_child(base, "fchip"), fi);
        if ui.was_clicked(fcid) {
            st.open_file_mask = st.open_file_mask | ((1 as i64) << fi);
            st.active_tab = fi + 1;
        }
    }

    // Tab clicks & close buttons
    let tab0_id = kui_ui::eid_child(base, "itab-0");
    if ui.was_clicked(tab0_id) { st.active_tab = 0; }
    for fi in 0..3 {
        let tid = kui_ui::eid_index(kui_ui::eid_child(base, "itab-f"), fi);
        let xid = kui_ui::eid_index(kui_ui::eid_child(base, "itab-x"), fi);
        if ui.was_clicked(tid) { st.active_tab = fi + 1; }
        if ui.was_clicked(xid) {
            st.open_file_mask = st.open_file_mask & (~((1 as i64) << fi));
            if st.active_tab == fi + 1 { st.active_tab = 0; }
        }
    }

    // Panel header title
    let panel_title = match st.active_tab {
        1 => "board-memo-q3.md",
        2 => "q3-revenue.csv",
        3 => "churn-chart.png",
        _ => if pending_approval { kui::tr(ui, "Needs your input · 1", "需要你确认 · 1") } else { kui::tr(ui, "Needs your input", "需要你确认") },
    };
    let panel_icon = match st.active_tab {
        1 => kui::ProIcon.PageDoc,
        2 => kui::ProIcon.ClipboardDoc,
        3 => kui::ProIcon.Eye,
        _ => kui::ProIcon.Lock,
    };

    let head = kui_ui::div(ui)
        .w_full().h(42.0).px_pad(12.0).border_b_1().border_color(p.line_soft).flex_none()
        .flex_row().items_center().justify_between().gap(6.0)
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0)
                .child(kui::pro_icon(ui, panel_icon, 13.0, p.muted))
                .child(kui_ui::text_el(ui, panel_title).truncate().text_size(12.5).font_medium().text_color(p.ink))
        )
        .child(close_el);

    var scroll_body = kui_ui::div(ui).w_full().p(12.0).pb(18.0).flex_col().gap(12.0);

    // Tab strip if any file tabs are open
    if st.open_file_mask != 0 {
        var strip = kui_ui::div(ui)
            .w_full().pb(8.0).border_b_1().border_color(p.line_soft)
            .flex_row().flex_wrap().items_center().gap(4.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(tab0_id).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                    .h(25.0).px_pad(8.0).rounded(6.0)
                    .bg(if st.active_tab == 0 { p.chip } else { kgpui::transparent_black() })
                    .hover_bg(if st.active_tab == 0 { p.chip } else { p.hover })
                    .flex_row().items_center().gap(5.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Needs your input", "需要你确认")).whitespace_nowrap().text_size(11.5).font_medium().text_color(if st.active_tab == 0 { p.ink } else { p.muted }))
            );
        for fi in 0..3 {
            if (st.open_file_mask & ((1 as i64) << fi)) == 0 { continue; }
            let sel = st.active_tab == fi + 1;
            let tid = kui_ui::eid_index(kui_ui::eid_child(base, "itab-f"), fi);
            let xid = kui_ui::eid_index(kui_ui::eid_child(base, "itab-x"), fi);
            strip = strip.child(
                kui_ui::div(ui)
                    .h(25.0).pl(8.0).pr(4.0).rounded(6.0)
                    .bg(if sel { p.chip } else { kgpui::transparent_black() })
                    .hover_bg(if sel { p.chip } else { p.hover })
                    .flex_row().items_center().gap(4.0)
                    .child(
                        kui_ui::div(ui).id_u64(tid).role(kgpui::Role.Tab).tab_index(0).cursor_pointer()
                            .child(kui_ui::text_el(ui, f_names[fi]).whitespace_nowrap().text_size(11.5).text_color(if sel { p.ink } else { p.muted }))
                    )
                    .child(
                        kui_ui::div(ui).id_u64(xid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                            .size(16.0).rounded(4.0).hover_bg(p.hover).flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 9.0, p.faint))
                    )
            );
        }
        scroll_body = scroll_body.child(strip);
    }

    if st.active_tab >= 1 && st.active_tab <= 3 {
        scroll_body = scroll_body.child(render_file_viewer(st, ui, base, st.active_tab - 1, p));
    } else {
        // Section 1: Approval or Nothing needs you yet
        var approval_el = kui_ui::div(ui);
        if show_approval_card {
            let is_pending = st.approval_decision == ApprovalDecision.Pending;
            var footer = kui_ui::div(ui);
            if is_pending {
                let deny_el, deny_clk = kui::pro_btn(ui, str(st.id_str, ":ask-deny"), kui::tr(ui, "Deny", "拒绝"), kui::ProBtnStyle.Secondary, 27.0);
                let appr_el, appr_clk = kui::pro_btn_icon(ui, str(st.id_str, ":ask-approve"), kui::ProIcon.Check, kui::tr(ui, "Approve", "批准"), kui::ProBtnStyle.Primary, 27.0);
                if deny_clk {
                    st.approval_decision = ApprovalDecision.Denied;
                    st.phase = RunPhase.Stopped;
                    if st.frozen_secs < 0 { st.frozen_secs = max(1, (now_s - st.started_s) as i64); }
                } else if appr_clk {
                    st.approval_decision = ApprovalDecision.Approved;
                    st.step_progress = 4;
                    st.phase = RunPhase.Running;
                    st.started_s = now_s;
                    st.frozen_secs = -1;
                }
                footer = kui_ui::div(ui).w_full().flex_row().justify_end().gap(6.0).child(deny_el).child(appr_el);
            } else {
                let approved = st.approval_decision == ApprovalDecision.Approved;
                let fg = if approved { p.green_ink } else { p.red_ink };
                footer = kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui::pro_icon(ui, if approved { kui::ProIcon.Check } else { kui::ProIcon.Close }, 13.0, fg))
                    .child(kui_ui::text_el(ui, if approved { kui::tr(ui, "Approved · sent to Maya Lin", "已批准 · 已发送给 Maya Lin") } else { kui::tr(ui, "Denied · run stopped at Step 4", "已拒绝 · 运行停在步骤 4") }).text_size(12.0).text_color(fg));
            }

            approval_el = kui_ui::div(ui)
                .w_full().p(12.0).rounded(12.0).bg(p.card).border_1()
                .border_color(if is_pending { p.amber.opacity(0.45) } else { p.line })
                .flex_col().gap(10.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(6.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Step 4", "步骤 4")).text_size(11.5).text_color(p.muted))
                                .child(
                                    kui_ui::div(ui).px_pad(5.0).py_pad(1.0).rounded(5.0).bg(p.chip)
                                        .child(kui_ui::text_el(ui, "gmail.send").font_mono().text_size(10.5).text_color(p.text))
                                )
                        )
                        .child(kui::pro_badge(ui, kui::tr(ui, "Medium risk", "中风险"), kui::ProTone.Amber, false))
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_start().gap(9.0)
                        .child(render_run_app_tile(ui, "gmail", 26.0, p))
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                                .child(kui_ui::text_el(ui, "Send Q3 board memo draft to Maya").text_size(12.5).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, "Emails maya@acme.com with board-memo-q3.md attached").text_size(11.5).line_height(16.0).text_color(p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().p(9.0).rounded(9.0).bg(frame_bg).flex_col().gap(5.0)
                        .child(kui_ui::div(ui).flex_row().items_start().gap(8.0).child(kui_ui::text_el(ui, "To").w(52.0).flex_none().text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "Maya Lin <maya@acme.com>").flex_1().min_w_0().text_size(11.5).text_color(p.ink)))
                        .child(kui_ui::div(ui).flex_row().items_start().gap(8.0).child(kui_ui::text_el(ui, "Subject").w(52.0).flex_none().text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "Q3 board memo – draft for review").flex_1().min_w_0().text_size(11.5).text_color(p.ink)))
                        .child(kui_ui::div(ui).flex_row().items_start().gap(8.0).child(kui_ui::text_el(ui, "Files").w(52.0).flex_none().text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "board-memo-q3.md, churn-chart.png").flex_1().min_w_0().text_size(11.5).text_color(p.ink)))
                )
                .child(footer);
        } else {
            approval_el = kui_ui::div(ui)
                .w_full().py_pad(24.0).px_pad(16.0).rounded(12.0).bg(frame_bg).border_1().border_color(p.line)
                .flex_col().items_center().gap(6.0)
                .child(
                    kui_ui::div(ui).size(38.0).rounded(10.0).bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::svg_el(ui, BELL_HOOD_SVG, 17.0, 24.0, p.muted))
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "Nothing needs you yet", "暂时无需操作")).mt(2.0).text_size(12.5).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "The agent asks here before it sends or books anything.", "智能体在发送邮件或预约日程前会在此请求确认。")).text_size(11.5).line_height(16.5).text_color(p.muted).text_center());
        }

        // Section 2: Draft diff card
        let draft_sec = kui_ui::div(ui).w_full().flex_col().gap(7.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Draft", "草稿审阅")).text_size(12.0).font_medium().text_color(p.muted))
            .child(render_draft_card(st, ui, base, p));

        // Section 3: Deliverable file chips
        var files_wrap = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for fi in 0..3 {
            let fcid = kui_ui::eid_index(kui_ui::eid_child(base, "fchip"), fi);
            let fkind = match fi { 1 => RunFileKind.Sheet, 2 => RunFileKind.Image, _ => RunFileKind.Document };
            files_wrap = files_wrap.child(
                kui_ui::div(ui)
                    .id_u64(fcid).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                    .h(26.0).pl(7.0).pr(9.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover)
                    .flex_row().items_center().gap(5.0)
                    .child(render_file_chip_glyph(ui, fkind, 12.0, p))
                    .child(kui_ui::text_el(ui, f_names[fi]).whitespace_nowrap().text_size(11.5).text_color(p.ink))
            );
        }
        let files_sec = kui_ui::div(ui).w_full().flex_col().gap(7.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Files", "相关文件")).text_size(12.0).font_medium().text_color(p.muted))
            .child(files_wrap);

        scroll_body = scroll_body.child(approval_el).child(draft_sec).child(files_sec);
    }

    kui_ui::div(ui)
        .w(panel_w).h_full().flex_none().border_l_1().border_color(p.line).bg(p.panel).flex_col().overflow_hidden()
        .child(head)
        .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(scroll_body))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let rm = kui::disabled_motion();

    if st.started_s < 0.0 {
        st.started_s = now_s;
    }

    // Auto-run simulation: advances every 1.8s until waiting at Step 4 (approval) or Done after Step 5
    if st.phase == RunPhase.Running {
        if !rm { ui.request_animation_frame(); }
        let elapsed_ms = (now_s - st.started_s) * 1000.0;
        if st.step_progress < 3 {
            let target = min(3, (elapsed_ms / 1800.0) as i64);
            if target > st.step_progress {
                st.step_progress = target;
                if st.step_progress == 3 && st.approval_decision == ApprovalDecision.Pending {
                    st.phase = RunPhase.Waiting;
                    st.frozen_secs = max(1, (now_s - st.started_s) as i64);
                    st.active_tab = 0;
                    st.panel_open = true;
                }
            }
        } else if st.step_progress == 4 && elapsed_ms >= 1800.0 {
            st.step_progress = 5;
            st.phase = RunPhase.Done;
            st.frozen_secs = max(6, 6 + (elapsed_ms / 1000.0) as i64);
        }
    }

    let spin_phase: f32 = if rm { 0.5 } else { now_s * 1.25 - ((now_s * 1.25) as i64) };
    let elapsed_secs: i64 = if st.frozen_secs >= 0 { st.frozen_secs } else { max(1, 1 + (now_s - st.started_s) as i64) };
    let em = elapsed_secs / 60;
    let es = elapsed_secs % 60;
    let time_str = if es < 10 { str(em, ":0", es) } else { str(em, ":", es) };

    let steps = all_step_specs();
    let calls = all_tool_calls();

    var done_steps: i64 = 0;
    var current_idx: i64 = 1;
    for si in 0..5 {
        let sst = step_status_at(st, si);
        match sst {
            Done => { done_steps += 1; },
            Active => { current_idx = si + 1; },
            Waiting => { current_idx = si + 1; },
            _ => {},
        }
    }
    if done_steps == 5 { current_idx = 5; }

    let sb_w: f32 = if !st.standalone && st.sidebar_open { 212.0 } else { 0.0 };
    let avail_w = ui.viewport_w - sb_w;
    let panel_w: f32 = if avail_w >= 840.0 { 316.0 } else { 268.0 };
    let main_w = avail_w - (if st.panel_open { panel_w } else { 0.0 });
    let compact = main_w < 340.0;

    // Header actions
    let stop_btn_id = kui_ui::eid_child(base, "stop-run-btn");
    let opt_replay_id = kui_ui::eid_child(base, "opt-replay");
    let opt_jump_id = kui_ui::eid_child(base, "opt-jump-appr");
    let opt_panel_id = kui_ui::eid_child(base, "opt-panel");
    let review_link_id = kui_ui::eid_child(base, "focus-approval-link");

    if ui.was_clicked(stop_btn_id) {
        st.phase = RunPhase.Stopped;
        st.frozen_secs = elapsed_secs;
    }
    if ui.was_clicked(opt_replay_id) {
        st.phase = RunPhase.Running;
        st.step_progress = 0;
        st.approval_decision = ApprovalDecision.Pending;
        st.started_s = now_s;
        st.frozen_secs = -1;
        st.options_open = false;
    }
    if ui.was_clicked(opt_jump_id) {
        st.step_progress = 3;
        st.approval_decision = ApprovalDecision.Pending;
        st.phase = RunPhase.Waiting;
        st.frozen_secs = max(5, elapsed_secs);
        st.active_tab = 0;
        st.panel_open = true;
        st.options_open = false;
    }
    if ui.was_clicked(opt_panel_id) {
        st.panel_open = !st.panel_open;
        st.options_open = false;
    }
    if ui.was_clicked(review_link_id) {
        st.active_tab = 0;
        st.panel_open = true;
    }

    let more_el, more_clk = kui::pro_icon_btn(ui, str(st.id_str, ":run-more"), kui::ProIcon.MoreHorizontal, kui::tr(ui, "Run options", "运行选项"), 28.0, st.options_open);
    if more_clk { st.options_open = !st.options_open; }

    let pill_tone = match st.phase {
        Running => kui::ProTone.Blue,
        Waiting => kui::ProTone.Amber,
        Done => kui::ProTone.Green,
        Stopped => kui::ProTone.Neutral,
    };
    let pill_txt = match st.phase {
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs approval", "等待审批"),
        Done => kui::tr(ui, "Completed", "已完成"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
    };

    var primary_ctrl = kui_ui::div(ui);
    if st.phase == RunPhase.Running || st.phase == RunPhase.Waiting {
        primary_ctrl = kui_ui::div(ui)
            .id_u64(stop_btn_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
            .h(28.0).pl(8.0).pr(10.0).rounded(6.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover)
            .flex_row().items_center().gap(5.0).flex_none()
            .child(kui_ui::svg_el(ui, STOP_CIRCLE_SVG, 14.0, 24.0, p.muted))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Stop run", "停止运行")).whitespace_nowrap().text_size(12.0).font_medium().text_color(p.ink));
    } else {
        let again_el, again_clk = kui::pro_btn_icon(ui, str(st.id_str, ":restart-btn"), kui::ProIcon.Refresh, kui::tr(ui, "Run again", "重新运行"), kui::ProBtnStyle.Secondary, 28.0);
        if again_clk {
            st.phase = RunPhase.Running;
            st.step_progress = 0;
            st.approval_decision = ApprovalDecision.Pending;
            st.started_s = now_s;
            st.frozen_secs = -1;
        }
        primary_ctrl = again_el;
    }

    var right_hdr = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_none();
    if main_w >= 520.0 {
        right_hdr = right_hdr.child(
            kui_ui::div(ui).mr(4.0).flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Clock, 12.5, p.muted))
                .child(kui_ui::text_el(ui, str(kui::tr(ui, "Started 9:10 AM", "9:10 开始"), " · ", time_str)).whitespace_nowrap().text_size(12.0).text_color(p.muted))
        );
    }
    right_hdr = right_hdr.child(primary_ctrl).child(more_el);
    if !st.panel_open {
        let open_p_el, open_p_clk = kui::pro_icon_btn(ui, str(st.id_str, ":open-insp"), kui::ProIcon.SidebarRight, kui::tr(ui, "Open run details", "打开详情面板"), 28.0, false);
        if open_p_clk { st.panel_open = true; }
        right_hdr = right_hdr.child(open_p_el);
    }

    let top_bar = kui_ui::div(ui)
        .w_full().h(46.0).px_pad(16.0).border_b_1().border_color(p.line_soft).flex_none()
        .flex_row().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(7.0).overflow_hidden()
                .child(kui_ui::svg_el(ui, RUNS_PLAY_SVG, 14.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Runs", "运行")).flex_none().text_size(12.5).text_color(p.muted))
                .child(kui_ui::text_el(ui, "/").flex_none().text_size(12.5).text_color(p.faint))
                .child(kui_ui::text_el(ui, "Prepare the Q3 board update").flex_1().min_w_0().truncate().text_size(12.5).font_medium().text_color(p.ink))
                .child(kui::pro_badge(ui, pill_txt, pill_tone, true))
        )
        .child(right_hdr);

    let frame_bg = kgpui::hsla(0.0, 0.0, if p.dark { 1.0 } else { 0.0 }, if p.dark { 0.03 } else { 0.02 });
    let bar_color = match st.phase {
        Running => p.blue,
        Waiting => p.amber,
        Done => p.green,
        Stopped => p.faint,
    };
    let progress_frac: f32 = done_steps / 5.0;

    // Hero block
    let hero = kui_ui::div(ui)
        .w_full().pt(4.0).pb(14.0).flex_col().gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0).min_w_0()
                .child(
                    kui_ui::div(ui).size(22.0).flex_none().rounded(7.0).bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::svg_el(ui, BRAIN_AGENT_SVG, 14.0, 24.0, p.ink))
                )
                .child(kui_ui::text_el(ui, "Board prep").flex_none().text_size(12.0).text_color(p.muted))
                .child(kui_ui::text_el(ui, "·").flex_none().text_size(12.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "started by Alex Morgan at 9:10 AM", "由 Alex Morgan 于 9:10 发起")).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.muted))
        )
        .child(kui_ui::text_el(ui, "Prepare the Q3 board update").text_size(if compact { 18.0 } else { 21.0 }).line_height(26.0).font_medium().text_color(p.strong))
        .child(kui::pro_spring_bar(ui, progress_frac, bar_color, 4.0))
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Uses", "使用工具")).mr(4.0).text_size(12.0).text_color(p.muted))
                .child(render_run_app_tile(ui, "stripe", 20.0, p))
                .child(render_run_app_tile(ui, "google drive", 20.0, p))
                .child(render_run_app_tile(ui, "gdoc", 20.0, p))
                .child(render_run_app_tile(ui, "gmail", 20.0, p))
                .child(render_run_app_tile(ui, "google calendar", 20.0, p))
        )
        .child(
            kui_ui::div(ui).w_full().pt(4.0).flex_row().justify_between().gap(10.0)
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Steps", "步骤")).text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, str(done_steps, " / 5")).text_size(14.5).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Tool calls", "工具调用")).text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "8").text_size(14.5).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Time", "耗时")).text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, time_str).text_size(14.5).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0).child(kui_ui::text_el(ui, kui::tr(ui, "Cost", "费用")).text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, "$0.14").text_size(14.5).font_medium().text_color(p.ink)))
        );

    // Plan block
    var plan_rows = kui_ui::div(ui).w_full().flex_col();
    for si in 0..5 {
        let sp = steps[si];
        let sst = step_status_at(st, si);
        let is_last = si == 4;
        let marker = match sst {
            Done => kui_ui::div(ui).size(16.0).rounded_full().bg(p.blue).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Check, 9.0, kui_ui::rgb(0xFFFFFF))),
            Active => kui::pro_progress_ring(ui, 0.28 + 0.56 * spin_phase, 16.0, p.blue),
            Waiting => kui::pro_progress_ring(ui, 0.65, 16.0, p.amber),
            Failed => kui_ui::div(ui).size(16.0).rounded_full().bg(p.red_soft).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Close, 9.0, p.red)),
            Pending => kui_ui::div(ui).size(16.0).rounded_full().bg(p.card).border_1().border_color(p.line_strong).flex_row().items_center().justify_center().child(kui_ui::text_el(ui, str(si + 1)).text_size(9.5).font_medium().text_color(p.muted)),
        };

        var row = kui_ui::div(ui).w_full().relative().py_pad(6.0).flex_row().items_start().gap(10.0);
        if !is_last {
            row = row.child(
                kui_ui::div(ui).absolute().left(7.5).top(24.0).bottom(-4.0).w(1.0)
                    .bg(if sst == RunStepStatus.Done { p.blue } else { p.line_strong })
            );
        }
        row = row
            .child(kui_ui::div(ui).mt(2.0).flex_none().child(marker))
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, sp.title).text_size(12.5).font_medium().text_color(if sst == RunStepStatus.Pending { p.text } else { p.ink }))
                    .child(
                        kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0)
                            .child(kui_ui::text_el(ui, sp.detail).text_size(11.5).text_color(p.muted))
                            .child(kui_ui::div(ui).px_pad(5.0).py_pad(1.0).rounded(5.0).bg(p.chip).child(kui_ui::text_el(ui, sp.tool).font_mono().text_size(10.5).text_color(p.text)))
                    )
            );
        if sst == RunStepStatus.Done || sst == RunStepStatus.Active || sst == RunStepStatus.Waiting {
            row = row.child(kui_ui::text_el(ui, sp.duration).flex_none().whitespace_nowrap().text_size(11.5).text_color(if sst == RunStepStatus.Active { p.ink } else { p.muted }));
        }
        plan_rows = plan_rows.child(row);
    }

    let plan_foot_txt = match st.phase {
        Running => str(kui::tr(ui, "Running", "运行中"), " · ", current_idx, " of 5"),
        Waiting => str(kui::tr(ui, "Waiting for approval", "等待审批"), " · ", current_idx, " of 5"),
        Done => str(kui::tr(ui, "Completed", "已完成"), " · 5 of 5"),
        Stopped => str(kui::tr(ui, "Stopped", "已停止"), " · ", done_steps, " of 5"),
    };
    let plan_foot_mark = match st.phase {
        Running => kui::pro_progress_ring(ui, 0.25 + 0.55 * spin_phase, 14.0, p.blue),
        Waiting => kui::pro_progress_ring(ui, 0.65, 14.0, p.amber),
        Done => kui_ui::div(ui).size(14.0).rounded_full().bg(p.green).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Check, 9.0, kui_ui::rgb(0xFFFFFF))),
        Stopped => kui_ui::div(ui).size(14.0).rounded_full().bg(p.chip),
    };

    let plan_block = kui_ui::div(ui)
        .w_full().p(14.0).rounded(14.0).bg(frame_bg).flex_col()
        .child(
            kui_ui::div(ui).w_full().mb(8.0).flex_row().items_center().justify_between()
                .child(kui_ui::div(ui).flex_row().items_center().gap(7.0).child(kui::pro_icon(ui, kui::ProIcon.Tasks, 14.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Plan", "执行计划")).text_size(13.0).font_medium().text_color(p.ink)))
                .child(kui_ui::text_el(ui, kui::tr(ui, "5 steps", "5 步")).text_size(11.5).text_color(p.muted))
        )
        .child(plan_rows)
        .child(
            kui_ui::div(ui).w_full().mt(8.0).pt(10.0).border_t_1().border_color(p.line).flex_row().items_center().justify_between()
                .child(kui_ui::div(ui).flex_row().items_center().gap(7.0).child(plan_foot_mark).child(kui_ui::text_el(ui, plan_foot_txt).text_size(12.0).text_color(p.muted)))
                .child(kui_ui::text_el(ui, str(elapsed_secs, "s")).text_size(11.5).text_color(p.faint))
        );

    // Activity feed block
    var act_col = kui_ui::div(ui).w_full().flex_col();
    var last_visible: i64 = -1;
    for si in 0..5 {
        if step_status_at(st, si) != RunStepStatus.Pending { last_visible = si; }
    }

    for si in 0..5 {
        let sst = step_status_at(st, si);
        if sst == RunStepStatus.Pending { continue; }
        let sp = steps[si];
        let is_last = si == last_visible;
        let step_done = sst == RunStepStatus.Done;
        let gbit = (1 as i64) << si;
        let group_open = (st.collapsed_groups & gbit) == 0;
        let ghead_id = kui_ui::eid_index(kui_ui::eid_child(base, "grp-head"), si);
        if ui.was_clicked(ghead_id) {
            st.collapsed_groups = st.collapsed_groups ^ gbit;
        }

        var badge_el = kui_ui::div(ui)
            .absolute().top(0.0).left(0.0).size(17.0).rounded_full()
            .bg(if step_done { p.chip_hover } else { p.card })
            .flex_row().items_center().justify_center()
            .child(kui_ui::text_el(ui, str(si + 1)).text_size(10.0).font_medium().text_color(if step_done { p.ink } else { p.muted }));
        if !step_done {
            badge_el = badge_el.border_1().border_color(p.line_strong);
        }

        var entry = kui_ui::div(ui)
            .w_full().relative().pl(26.0).pb(if is_last { 8.0 } else { 16.0 }).flex_col().gap(8.0);
        if !is_last {
            entry = entry.child(kui_ui::div(ui).absolute().left(8.0).top(20.0).bottom(4.0).w(1.0).bg(p.line_strong));
        }
        entry = entry
            .child(badge_el)
            .child(kui_ui::text_el(ui, sp.title).text_size(12.5).font_medium().text_color(p.ink));

        if sst != RunStepStatus.Waiting {
            let group_lbl = if sst == RunStepStatus.Active {
                kui::tr(ui, "Using tools…", "正在调用工具…")
            } else if sp.call_count == 1 {
                kui::tr(ui, "Used 1 tool", "已调用 1 个工具")
            } else {
                kui::tr(ui, "Used 2 tools", "已调用 2 个工具")
            };

            var stack = kui_ui::div(ui).flex_row().items_center().gap(3.0);
            for ci in 0..sp.call_count {
                let c = calls[sp.call_start + ci];
                stack = stack.child(render_run_app_tile(ui, c.app, 18.0, p));
            }

            let ghead = kui_ui::div(ui)
                .id_u64(ghead_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                .min_h(28.0).px_pad(6.0).rounded(7.0).hover_bg(p.hover)
                .flex_row().items_center().gap(7.0)
                .child(stack)
                .child(kui_ui::text_el(ui, group_lbl).text_size(12.0).font_medium().text_color(if sst == RunStepStatus.Active { p.muted } else { p.ink }))
                .child(kui_ui::text_el(ui, sp.duration).text_size(11.5).text_color(p.faint))
                .child(kui::pro_icon(ui, if group_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, p.muted));

            entry = entry.child(kui_ui::div(ui).flex_row().child(ghead));

            if group_open {
                var clist = kui_ui::div(ui).w_full().flex_col().gap(7.0);
                for ci in 0..sp.call_count {
                    let cidx = sp.call_start + ci;
                    let c = calls[cidx];
                    let c_done = step_done || (sst == RunStepStatus.Active && ci == 0);
                    clist = clist.child(render_call_card(st, ui, base, cidx, c, c_done, now_s, spin_phase, p));
                }
                entry = entry.child(clist);
            }
        }

        if si == 3 {
            let note = match st.approval_decision {
                Pending => kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Lock, 13.0, if p.dark { p.amber } else { p.amber_ink }))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Waiting on your approval", "等待你批准该操作")).text_size(12.0).text_color(if p.dark { p.amber } else { p.amber_ink }))
                    .child(
                        kui_ui::div(ui).id_u64(review_link_id).role(kgpui::Role.Button).tab_index(0).cursor_pointer()
                            .px_pad(5.0).py_pad(1.0).rounded(5.0).hover_bg(p.hover)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Review", "前往审阅")).text_size(12.0).font_medium().text_color(p.ink))
                    ),
                Approved => kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, if p.dark { p.green } else { p.green_ink }))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Approved by Alex Morgan", "已由 Alex Morgan 批准")).text_size(12.0).text_color(if p.dark { p.green } else { p.green_ink })),
                Denied => kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 13.0, p.red_ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Denied — run stopped", "已拒绝 — 运行已终止")).text_size(12.0).text_color(p.red_ink)),
            };
            entry = entry.child(note);
        }

        act_col = act_col.child(entry);
    }

    var activity_block = kui_ui::div(ui)
        .w_full().p(14.0).rounded(14.0).bg(frame_bg).flex_col()
        .child(
            kui_ui::div(ui).w_full().mb(10.0).flex_row().items_center().justify_between()
                .child(kui_ui::div(ui).flex_row().items_center().gap(7.0).child(kui_ui::svg_el(ui, ACTIVITY_BOX_SVG, 14.0, 24.0, p.muted)).child(kui_ui::text_el(ui, kui::tr(ui, "Activity", "活动明细")).text_size(13.0).font_medium().text_color(p.ink)))
                .child(kui_ui::text_el(ui, str(current_idx, " of 5")).text_size(11.5).text_color(p.muted))
        )
        .child(act_col);

    if st.phase == RunPhase.Running && st.step_progress >= 0 && st.step_progress < 5 {
        let active_title = steps[st.step_progress].title;
        activity_block = activity_block.child(
            kui_ui::div(ui).ml(26.0).mt(4.0).flex_row()
                .child(
                    kui_ui::div(ui).h(26.0).pl(7.0).pr(10.0).rounded(6.0).bg(p.card).border_1().border_color(p.line)
                        .flex_row().items_center().gap(6.0)
                        .child(kui::pro_progress_ring(ui, 0.30 + 0.55 * spin_phase, 13.0, p.blue))
                        .child(kui_ui::text_el(ui, active_title).text_size(11.5).font_medium().text_color(p.text))
                )
        );
    }

    let center_body = kui_ui::div(ui)
        .max_w(720.0).w_full().flex_col().gap(12.0)
        .child(hero)
        .child(plan_block)
        .child(activity_block);

    var center_col = kui_ui::div(ui)
        .flex_1().min_w_0().min_h_0().h_full().relative().flex_col().overflow_hidden().bg(p.panel)
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .flex_1().min_h_0().w_full().overflow_y_scroll()
                .px_pad(if compact { 12.0 } else { 22.0 }).py_pad(16.0)
                .flex_col().items_center()
                .child(center_body)
        );

    if st.options_open {
        let opt_pop = kui_ui::div(ui)
            .absolute().top(44.0).right(12.0).w(196.0).p(5.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
            .flex_col().gap(2.0)
            .child(
                kui_ui::div(ui).id_u64(opt_replay_id).role(kgpui::Role.MenuItem).tab_index(0).cursor_pointer()
                    .h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Replay run", "重放运行")).text_size(12.0).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).id_u64(opt_jump_id).role(kgpui::Role.MenuItem).tab_index(0).cursor_pointer()
                    .h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Lock, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Jump to approval", "跳至审批步骤")).text_size(12.0).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).id_u64(opt_panel_id).role(kgpui::Role.MenuItem).tab_index(0).cursor_pointer()
                    .h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).flex_row().items_center().gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.SidebarRight, 14.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Toggle run details", "切换详情面板")).text_size(12.0).text_color(p.ink))
            );
        center_col = center_col.child(opt_pop);
    }

    var page = kui_ui::div(ui).size_full().min_h_0().overflow_hidden().flex_row().child(center_col);
    if st.panel_open {
        page = page.child(render_inspector(st, ui, base, panel_w, now_s, p));
    }

    if st.standalone {
        return page;
    }

    let nav_items: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "home", label: kui::tr(ui, "Home", "首页"), icon: kui::ProIcon.Home, badge: "" },
        kui::ShellNavItem { id: "chat", label: kui::tr(ui, "Chat", "对话"), icon: kui::ProIcon.Thread, badge: "" },
        kui::ShellNavItem { id: "runs", label: kui::tr(ui, "Runs", "运行"), icon: kui::ProIcon.Play, badge: "3" },
        kui::ShellNavItem { id: "analytics", label: kui::tr(ui, "Analytics", "分析"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "deliverables", label: kui::tr(ui, "Deliverables", "交付物"), icon: kui::ProIcon.Folder, badge: "" },
        kui::ShellNavItem { id: "board-prep", label: "Board prep", icon: kui::ProIcon.Activity, badge: "" },
        kui::ShellNavItem { id: "revenue-ops", label: "Revenue ops", icon: kui::ProIcon.Coins, badge: "" },
        kui::ShellNavItem { id: "inbox-triage", label: "Inbox triage", icon: kui::ProIcon.Mail, badge: "" },
        kui::ShellNavItem { id: "workflows", label: "Workflows", icon: kui::ProIcon.GitBranch, badge: "" },
    ];
    let shell_el, _ = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        "Acme",
        nav_items,
        st.active_nav,
        st.sidebar_open,
        page,
        false,
    );
    shell_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s1 = kui_ui::eid_hash("demo:agent-run:s1");
    let s2 = kui_ui::eid_hash("demo:agent-run:s2");
    let s3 = kui_ui::eid_hash("demo:agent-run:s3");
    var st = new("agent-run");

    {
        let r1 .= ui.state_of(s1);
        if r1.initialized {
            let v1 = r1.int_val;
            st.active_nav = v1 & 15;
            st.phase = phase_from_i64((v1 >> 4) & 3);
            st.step_progress = (v1 >> 6) & 7;
            st.approval_decision = decision_from_i64((v1 >> 9) & 3);
            st.open_file_mask = (v1 >> 11) & 7;
            st.active_tab = (v1 >> 14) & 3;
            st.sel_row = (v1 >> 16) & 3;
            st.sel_col = (v1 >> 18) & 3;
            st.sidebar_open = ((v1 >> 20) & 1) == 1;
            st.options_open = ((v1 >> 21) & 1) == 1;
            st.panel_open = !r1.bool_val;
            st.started_s = r1.float_val;
            st.copied_until = r1.float_val2;
        }
    }
    {
        let r2 .= ui.state_of(s2);
        if r2.initialized {
            st.hunk_states = r2.int_val & 0x3FFFF;
            let sh = (r2.int_val >> 18) & 15;
            st.selected_hunk = if sh == 15 { -1 } else { sh };
            st.frozen_secs = if r2.bool_val { r2.float_val as i64 } else { -1 };
        }
    }
    {
        let r3 .= ui.state_of(s3);
        if r3.initialized {
            let v3 = r3.int_val;
            st.collapsed_groups = v3 & 31;
            st.expanded_calls = (v3 >> 5) & 255;
            st.copied_slot = (v3 >> 13) & 31;
        }
    }

    let out = render(st, ui);

    {
        let w1 .= ui.state_of(s1);
        w1.initialized = true;
        w1.int_val = (st.active_nav & 15)
            | ((phase_to_i64(st.phase) & 3) << 4)
            | ((st.step_progress & 7) << 6)
            | ((decision_to_i64(st.approval_decision) & 3) << 9)
            | ((st.open_file_mask & 7) << 11)
            | ((st.active_tab & 3) << 14)
            | ((st.sel_row & 3) << 16)
            | ((st.sel_col & 3) << 18)
            | ((if st.sidebar_open { 1 } else { 0 }) << 20)
            | ((if st.options_open { 1 } else { 0 }) << 21);
        w1.bool_val = !st.panel_open;
        w1.float_val = st.started_s;
        w1.float_val2 = st.copied_until;
    }
    {
        let w2 .= ui.state_of(s2);
        w2.initialized = true;
        let sh = if st.selected_hunk < 0 { 15 } else { st.selected_hunk & 15 };
        w2.int_val = (st.hunk_states & 0x3FFFF) | (sh << 18);
        w2.bool_val = st.frozen_secs >= 0;
        w2.float_val = if st.frozen_secs >= 0 { st.frozen_secs } else { 0.0 };
    }
    {
        let w3 .= ui.state_of(s3);
        w3.initialized = true;
        w3.int_val = (st.collapsed_groups & 31)
            | ((st.expanded_calls & 255) << 5)
            | ((st.copied_slot & 31) << 13);
    }

    out
}
