// AgentThread — Orchestrator conversation thread with collapsible tool runs, inline task cards,
// decision dock, approval policy selector, voice/attachment composer, and right-hand work area.
// Faithful pure-K source-to-source port of KUI registry/src/components/agent_thread.rs.

namespace kui_agent_thread;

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

let HAND_APPROVAL_SVG: const u8[:] = "<path d=\"M52.5305 32.6557V24.8463C52.5305 22.1016 54.7555 19.8766 57.5001 19.8766C60.2448 19.8766 62.4698 22.1016 62.4698 24.8463V42.027C62.4698 53.3194 53.3154 62.4735 42.0233 62.4735H34.2388M22.7127 39.7552L15.94 31.8537C14.8314 30.5602 13.2129 29.8159 11.5094 29.8159H11.1235C8.11379 29.8159 5.67395 32.2558 5.67395 35.2655C5.67395 36.3412 5.99241 37.393 6.58919 38.2881L16.4118 53.0221C20.3482 58.9269 26.9753 62.4735 34.0719 62.4735\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M52.534 24.1378V16.3284C52.534 13.5837 50.3091 11.3588 47.5644 11.3588C44.8197 11.3588 42.5948 13.5837 42.5948 16.3284V29.8174\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M42.5958 29.8198V10.6513C42.5958 7.90661 40.3708 5.68163 37.6262 5.68163C34.8815 5.68163 32.6565 7.90661 32.6565 10.6513V28.4\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path><path d=\"M32.6576 28.3975V16.3284C32.6576 13.5837 30.4326 11.3588 27.6879 11.3588C24.9433 11.3588 22.7183 13.5837 22.7183 16.3284V39.7567\" stroke=\"currentColor\" stroke-width=\"4.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\"></path>";
let THREAD_DOC_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";
let THREAD_SHEET_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><rect x=\"3.4\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"5.6\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"3.4\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect><rect x=\"6.3\" y=\"7.8\" width=\"2.3\" height=\"1.6\" rx=\"0.4\" fill=\"currentColor\"></rect>";
let THREAD_CODE_SVG: const u8[:] = "<path d=\"M3.3 1h3.9L10 3.8v6.4c0 .72-.58 1.3-1.3 1.3H3.3c-.72 0-1.3-.58-1.3-1.3V2.3C2 1.58 2.58 1 3.3 1Z\" fill=\"currentColor\" opacity=\"0.45\"></path><path d=\"M7.2 1v1.8c0 .55.45 1 1 1H10Z\" fill=\"currentColor\"></path><path d=\"M4 6.6h4M4 8.6h2.4\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";

enum ApprovalPolicy {
    RequestApproval,
    AutoSafe,
    FullAutonomy,
}

enum ThreadRingTone {
    Amber,
    Orange,
    Teal,
    Green,
    Blue,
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
}

enum ApprovalOutcome {
    Pending,
    Approved,
    Edited,
    Skipped,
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
    let n = name.len;
    if n >= 4 && name[n - 4] == '.' && name[n - 3] == 'c' && name[n - 2] == 's' && name[n - 1] == 'v' {
        return THREAD_SHEET_SVG;
    }
    if n >= 5 && name[n - 5] == '.' && name[n - 4] == 'j' && name[n - 3] == 's' && name[n - 2] == 'o' && name[n - 1] == 'n' {
        return THREAD_CODE_SVG;
    }
    if n >= 5 && name[n - 5] == '.' && name[n - 4] == 't' && name[n - 3] == 'o' && name[n - 2] == 'm' && name[n - 1] == 'l' {
        return THREAD_CODE_SVG;
    }
    THREAD_DOC_SVG
}

fn thread_file_tint(name: const u8[:], p: kui::ProPalette) -> kgpui::Hsla {
    let n = name.len;
    if n >= 4 && name[n - 4] == '.' && name[n - 3] == 'c' && name[n - 2] == 's' && name[n - 1] == 'v' {
        return p.green;
    }
    if n >= 5 && name[n - 5] == '.' && name[n - 4] == 'j' && name[n - 3] == 's' && name[n - 2] == 'o' && name[n - 1] == 'n' {
        return p.orange;
    }
    if n >= 5 && name[n - 5] == '.' && name[n - 4] == 't' && name[n - 3] == 'o' && name[n - 2] == 'm' && name[n - 1] == 'l' {
        return p.orange;
    }
    p.blue
}

struct TaskDetailRecord {
    id: const u8[:],
    title: const u8[:],
    project: const u8[:],
    started: const u8[:],
    status_text: const u8[:],
    ring_tone: ThreadRingTone,
    goal: const u8[:],
    ask_question: const u8[:],
    step_count: i64,
    step_labels: (const u8[:])[4],
    step_done: bool[4],
    hist_count: i64,
    history: (const u8[:])[2],
    art_count: i64,
    art_slots: i64[2], // indices into work_tab artifact slots: 3=load-test-results.csv, 4=ingest-design.md, 5=v1-caller-audit.csv, 6=deprecation-notice.md
}

// Work pane tab IDs (0..6):
// 0 = Task("dashboard"), 1 = Task("migration"), 2 = Task("ingest"),
// 3 = Artifact("load-test-results.csv"), 4 = Artifact("ingest-design.md"),
// 5 = Artifact("v1-caller-audit.csv"), 6 = Artifact("deprecation-notice.md")
fn work_tab_title(slot: i64) -> const u8[:] {
    match slot {
        0 => "Client dashboard",
        1 => "API migration",
        2 => "Ingest pipeline",
        3 => "load-test-results.csv",
        4 => "ingest-design.md",
        5 => "v1-caller-audit.csv",
        _ => "deprecation-notice.md",
    }
}

fn work_tab_is_task(slot: i64) -> bool {
    slot < 3
}

fn task_detail_by_slot(slot: i64) -> TaskDetailRecord {
    match slot {
        1 => TaskDetailRecord {
            id: "migration",
            title: "API migration",
            project: "Platform",
            started: "Fri, Oct 31",
            status_text: "Moving our own apps",
            ring_tone: ThreadRingTone.Orange,
            goal: "Migrate internal services and partner webhooks off legacy v1 routes onto typed v2 endpoints.",
            ask_question: "When should we sunset the legacy v1 endpoints?",
            step_count: 4,
            step_labels: [
                "Inventory remaining v1 callers",
                "Move our own apps onto v2",
                "Pick the v1 sunset date",
                "Send partner deprecation notice",
            ],
            step_done: [true, false, false, false],
            hist_count: 2,
            history: [
                "Moving 6 internal workers onto v2 endpoints",
                "Exported v1-caller-audit.csv across last 14 days",
            ],
            art_count: 2,
            art_slots: [5, 6],
        },
        2 => TaskDetailRecord {
            id: "ingest",
            title: "Ingest pipeline",
            project: "Northwind",
            started: "Mon, Nov 3",
            status_text: "Picking a queue",
            ring_tone: ThreadRingTone.Amber,
            goal: "Take in Northwind's order events and keep a day of them to replay after a bad deploy.",
            ask_question: "Which queue should the ingest service use?",
            step_count: 4,
            step_labels: [
                "Draft the event schema",
                "Load test at 20k a minute",
                "Pick a queue",
                "Deploy to staging",
            ],
            step_done: [true, true, false, false],
            hist_count: 2,
            history: [
                "Passed load test at 20k events/min (p95 84 ms)",
                "Wrote ingest-design.md and event-schema.json",
            ],
            art_count: 2,
            art_slots: [3, 4],
        },
        _ => TaskDetailRecord {
            id: "dashboard",
            title: "Client dashboard",
            project: "Northwind",
            started: "Mon, Nov 3",
            status_text: "Drawing the empty states",
            ring_tone: ThreadRingTone.Amber,
            goal: "Give Northwind account leads a live dashboard for event throughput, retry rates, and SLA health.",
            ask_question: "Which empty state layout fits first-time workspaces?",
            step_count: 3,
            step_labels: [
                "Map metrics and query latency",
                "Draw the empty states",
                "Wire live customer filters",
                "",
            ],
            step_done: [true, false, false, false],
            hist_count: 2,
            history: [
                "Drafting three candidate empty states for first-run workspaces",
                "Verified dashboard query p95 under 45 ms",
            ],
            art_count: 1,
            art_slots: [4, 4],
        },
    }
}

fn composer_draft_text(idx: i64) -> const u8[:] {
    match idx {
        1 => "Use Kafka with 24-hour retention and ship staging first.",
        2 => "Check if staging-us-east replay cursor is ready for canary.",
        _ => "",
    }
}

fn queue_answer_text(choice: i64) -> const u8[:] {
    match choice {
        1 => "Kafka",
        2 => "AWS SQS + S3 archive",
        _ => "Redis Streams",
    }
}

fn staging_answer_text(choice: i64) -> const u8[:] {
    match choice {
        1 => "Approved",
        _ => "Approved with rollout cap",
    }
}

struct State {
    id_str: const u8[:],
    dock_state: DockState = DockState.Minimized,
    dock_index: i64 = 0, // 0=ingest-queue, 1=staging-deploy
    dec0_choice: i64 = 0, // 0=unanswered, 1=Kafka, 2=SQS, 3=Redis
    dec1_choice: i64 = 0, // 0=unanswered, 1=Approved, 2=Approved with rollout cap
    tools_mask: i64 = 0, // bit 0=tg-1, bit 1=tg-2, bit 2=tg-live
    work_tabs_mask: i64 = 8, // bit 3 = load-test-results.csv open by default
    active_work_slot: i64 = 3,
    panel_open: bool = true,
    approval_policy: ApprovalPolicy = ApprovalPolicy.RequestApproval,
    active_popover: ComposerPopover = ComposerPopover.None,
    attachments_mask: i64 = 0, // bit 0=staging-config.toml, 1=Gmail, 2=Google Drive, 3=Slack, 4=Linear
    recording: bool = false,
    draft_idx: i64 = 0,
    followup_sent: bool = false,
    inline_appr: ApprovalOutcome = ApprovalOutcome.Pending,
    show_away_card: bool = false,
    active_nav: i64 = 0, // Thread
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "agent-thread") -> State {
    State {
        id_str: id,
        dock_state: DockState.Minimized,
        dock_index: 0,
        dec0_choice: 0,
        dec1_choice: 0,
        tools_mask: 0,
        work_tabs_mask: 8,
        active_work_slot: 3,
        panel_open: true,
        approval_policy: ApprovalPolicy.RequestApproval,
        active_popover: ComposerPopover.None,
        attachments_mask: 0,
        recording: false,
        draft_idx: 0,
        followup_sent: false,
        inline_appr: ApprovalOutcome.Pending,
        show_away_card: false,
        active_nav: 0,
        sidebar_open: true,
    }
}

fn open_work_slot(st: State&, slot: i64) {
    // Only keep one Task slot (0..2) open at once, matching upstream open_task_in_panel
    if slot < 3 {
        st.work_tabs_mask = (st.work_tabs_mask & (~7)) | (1 << slot);
    } else {
        st.work_tabs_mask = st.work_tabs_mask | (1 << slot);
    }
    st.active_work_slot = slot;
    st.panel_open = true;
}

fn close_work_slot(st: State&, slot: i64) {
    st.work_tabs_mask = st.work_tabs_mask & (~(1 << slot));
    if st.work_tabs_mask == 0 {
        st.panel_open = false;
        return;
    }
    if st.active_work_slot == slot {
        for s in 0..7 {
            if ((st.work_tabs_mask >> s) & 1) != 0 {
                st.active_work_slot = s;
                return;
            }
        }
    }
}

fn pending_decisions_count(st: State) -> i64 {
    var c: i64 = 0;
    if st.dec0_choice == 0 { c += 1; }
    if st.dec1_choice == 0 { c += 1; }
    c
}

// Bare 16x16 3x3 mirrored purple pixel mark for the Orchestrator author header.
fn orchestrator_pixel_mark(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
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
            let on = cells[r * 3 + c];
            row = row.child(
                kui_ui::div(ui)
                    .size(3.0)
                    .rounded(0.75)
                    .bg(if on { color } else { kgpui::transparent_black() }),
            );
        }
        grid = grid.child(row);
    }
    grid
}

fn thread_pie_ring(ui: kui_ui::Ui&, progress: f32, side: f32, color: kgpui::Hsla, done: bool) -> kui_ui::El {
    let pct = kui_ui::clamp01(progress);
    if done {
        return kui_ui::div(ui)
            .relative()
            .size(side)
            .flex_none()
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

fn render_user_bubble(ui: kui_ui::Ui&, note: const u8[:], txt: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    var col = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_end()
        .gap(5.0);
    if note.len > 0 {
        col = col.child(
            kui_ui::div(ui)
                .mr(4.0)
                .child(kui_ui::text_el(ui, note).text_size(12.0).text_color(p.muted)),
        );
    }
    col = col.child(
        kui_ui::div(ui)
            .max_w(480.0)
            .px_pad(14.0)
            .py_pad(8.0)
            .rounded(16.0)
            .bg(p.chip)
            .child(kui_ui::text_el(ui, txt).text_size(14.0).line_height(22.0).text_color(p.ink)),
    );
    col
}

fn render_tool_group(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    bit_idx: i64,
    summary: const u8[:],
    count: i64,
    labels: (const u8[:])[3],
    icons: kui::ProIcon[3],
    durs: (const u8[:])[3],
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_open = ((st.tools_mask >> bit_idx) & 1) != 0;
    let tog_id = kui_ui::eid_index(base, 300 + bit_idx);
    if ui.was_clicked(tog_id) {
        st.tools_mask = st.tools_mask ^ (1 << bit_idx);
    }
    let chev = if is_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight };
    var grp = kui_ui::div(ui)
        .flex_col()
        .items_start()
        .child(
            kui_ui::div(ui)
                .id_u64(tog_id)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .gap(8.0)
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green))
                .child(kui_ui::text_el(ui, summary).text_size(13.0).text_color(p.muted))
                .child(kui::pro_icon(ui, chev, 12.0, p.faint)),
        );
    if is_open {
        var list = kui_ui::div(ui)
            .w_full()
            .pt(2.0)
            .ml(10.0)
            .pl(12.0)
            .border_l_1()
            .border_color(p.line)
            .flex_col();
        for ci in 0..count {
            list = list.child(
                kui_ui::div(ui)
                    .h(28.0)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green))
                    .child(kui::pro_icon(ui, icons[ci], 13.0, p.faint))
                    .child(kui_ui::text_el(ui, labels[ci]).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.text))
                    .child(kui_ui::text_el(ui, durs[ci]).flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap()),
            );
        }
        grp = grp.child(list);
    }
    grp
}

fn render_inline_task_card(
    st: State&,
    ui: kui_ui::Ui&,
    base: u64,
    card_idx: i64,
    slot: i64,
    title: const u8[:],
    status_text: const u8[:],
    done_steps: i64,
    total_steps: i64,
    tone: ThreadRingTone,
    tight_top: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let cid = kui_ui::eid_index(base, 320 + card_idx);
    if ui.was_clicked(cid) {
        open_work_slot(st, slot);
    }
    let open_btn, open_hit = kui::pro_btn(ui, str(st.id_str, "-tcard-open-", card_idx), kui::tr(ui, "Open", "打开"), kui::ProBtnStyle.Ghost, 26.0);
    if open_hit {
        open_work_slot(st, slot);
    }
    let frac = (done_steps as f32) / total_steps;
    let ratio_txt: u8[>..] = str(done_steps, " / ", total_steps);
    var card = kui_ui::div(ui)
        .id_u64(cid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .min_h(52.0)
        .pl(12.0)
        .pr(8.0)
        .py_pad(8.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(12.0)
        .cursor_pointer()
        .child(thread_pie_ring(ui, frac, 14.0, ring_tone_color(tone, p), false))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(kui_ui::text_el(ui, title).text_size(13.0).font_medium().line_height(20.0).text_color(p.ink).truncate())
                .child(kui_ui::text_el(ui, status_text).text_size(12.0).line_height(16.0).text_color(p.muted).truncate()),
        )
        .child(kui_ui::text_el(ui, ratio_txt).flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap())
        .child(open_btn);
    if tight_top {
        card = card.mt(-4.0);
    }
    card
}

fn render_artifact_pill(st: State&, ui: kui_ui::Ui&, base: u64, pill_idx: i64, slot: i64, p: kui::ProPalette) -> kui_ui::El {
    let fname = work_tab_title(slot);
    let pid = kui_ui::eid_index(base, 350 + pill_idx);
    if ui.was_clicked(pid) {
        open_work_slot(st, slot);
    }
    kui_ui::div(ui)
        .id_u64(pid)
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
        .child(kui::pro_svg(ui, thread_file_svg(fname), 12.0, 12.0, thread_file_tint(fname, p)))
        .child(kui_ui::text_el(ui, fname).text_size(12.0).text_color(p.ink).whitespace_nowrap())
}

fn render_dock(st: State&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let rem = pending_decisions_count(st);
    if rem <= 0 {
        return kui_ui::div(ui);
    }
    let is_hidden = match st.dock_state { Hidden => true, _ => false };
    if is_hidden {
        return kui_ui::div(ui);
    }
    let is_expanded = match st.dock_state { Expanded => true, _ => false };
    if !is_expanded {
        let lbl: u8[>..] = if rem == 1 {
            str(kui::tr(ui, "1 decision waiting", "1 项决定待确认"))
        } else {
            str(rem, " ", kui::tr(ui, "decisions waiting", "项决定待确认"))
        };
        let show_btn, show_hit = kui::pro_btn(ui, str(st.id_str, "-dock-show"), kui::tr(ui, "Show", "展开"), kui::ProBtnStyle.Ghost, 26.0);
        if show_hit {
            st.dock_state = DockState.Expanded;
        }
        return kui_ui::div(ui)
            .pb(8.0)
            .child(
                kui_ui::div(ui)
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
                    .child(kui_ui::text_el(ui, lbl).flex_1().min_w_0().text_size(12.0).text_color(p.muted).truncate())
                    .child(show_btn),
            );
    }

    // Determine which pending decision is currently shown
    var active_dec: i64 = 0;
    if st.dec0_choice != 0 {
        active_dec = 1;
    } else if st.dec1_choice != 0 {
        active_dec = 0;
    } else {
        active_dec = st.dock_index % 2;
    }

    let task_title: const u8[:] = if active_dec == 0 {
        "Ingest pipeline · Northwind"
    } else {
        "Ingest pipeline · Staging rollout"
    };
    let question: const u8[:] = if active_dec == 0 {
        "Which queue should the ingest service use?"
    } else {
        "Deploy ingest-service v0.4.2 to staging-us-east?"
    };

    let later_btn, later_hit = kui::pro_btn(ui, str(st.id_str, "-dock-later"), kui::tr(ui, "Later", "稍后"), kui::ProBtnStyle.Ghost, 24.0);
    if later_hit {
        st.dock_state = DockState.Minimized;
    }

    var head = kui_ui::div(ui)
        .h(24.0)
        .px_pad(4.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui_ui::text_el(ui, task_title).flex_1().min_w_0().truncate().text_size(12.0).text_color(p.muted));

    if rem > 1 {
        let prev_btn, prev_hit = kui::pro_icon_btn(ui, str(st.id_str, "-dock-prev"), kui::ProIcon.ChevronLeft, kui::tr(ui, "Previous decision", "上一项"), 22.0, false);
        let next_btn, next_hit = kui::pro_icon_btn(ui, str(st.id_str, "-dock-next"), kui::ProIcon.ChevronRight, kui::tr(ui, "Next decision", "下一项"), 22.0, false);
        if prev_hit { st.dock_index = (st.dock_index + 1) % 2; }
        if next_hit { st.dock_index = (st.dock_index + 1) % 2; }
        let cur_num = active_dec + 1;
        let of_txt: u8[>..] = str(cur_num, " of ", rem);
        head = head.child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(prev_btn)
                .child(kui_ui::text_el(ui, of_txt).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(next_btn),
        );
    }
    head = head.child(later_btn);

    var dec_body = kui_ui::div(ui)
        .flex_col()
        .gap(6.0)
        .child(kui_ui::text_el(ui, question).px_pad(4.0).text_size(14.0).font_medium().line_height(20.0).text_color(p.ink));

    if active_dec == 1 {
        // Approval decision with facts + Skip / Edit / Approve
        dec_body = dec_body.child(
            kui_ui::div(ui)
                .px_pad(4.0)
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, "Service").w(72.0).flex_none().text_size(13.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "ingest-service v0.4.2").flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink)),
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, "Target").w(72.0).flex_none().text_size(13.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "staging-us-east (10% canary)").flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink)),
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui_ui::text_el(ui, "Replay").w(72.0).flex_none().text_size(13.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, "24 hours retained").flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink)),
                ),
        );
        let skip_b, skip_h = kui::pro_btn(ui, str(st.id_str, "-dock-skip"), kui::tr(ui, "Skip", "跳过"), kui::ProBtnStyle.Ghost, 26.0);
        let edit_b, edit_h = kui::pro_btn(ui, str(st.id_str, "-dock-edit"), kui::tr(ui, "Edit", "编辑"), kui::ProBtnStyle.Secondary, 26.0);
        let ok_b, ok_h = kui::pro_btn_icon(ui, str(st.id_str, "-dock-ok"), kui::ProIcon.Check, kui::tr(ui, "Approve", "批准"), kui::ProBtnStyle.Primary, 26.0);
        if skip_h { st.dock_state = DockState.Minimized; }
        if edit_h {
            st.dec1_choice = 2;
            if st.dec0_choice != 0 { st.dock_state = DockState.Hidden; }
        }
        if ok_h {
            st.dec1_choice = 1;
            if st.dec0_choice != 0 { st.dock_state = DockState.Hidden; }
        }
        dec_body = dec_body.child(
            kui_ui::div(ui)
                .px_pad(4.0)
                .pt(4.0)
                .flex_row()
                .items_center()
                .justify_end()
                .gap(6.0)
                .child(skip_b)
                .child(edit_b)
                .child(ok_b),
        );
    } else {
        // 3 numbered queue options
        let titles: (const u8[:])[3] = ["Kafka", "AWS SQS + S3 archive", "Redis Streams"];
        let sums: (const u8[:])[3] = [
            "24h replay log, partitioned by workspace id",
            "Zero broker ops, replay via S3 batch re-drive",
            "Sub-10ms p95, memory-bounded retention",
        ];
        var list = kui_ui::div(ui).flex_col().gap(2.0);
        for oi in 0..3 {
            let opt_id = kui_ui::eid_index(base, 400 + oi);
            if ui.was_clicked(opt_id) {
                st.dec0_choice = oi + 1;
                if st.dec1_choice != 0 {
                    st.dock_state = DockState.Hidden;
                } else {
                    st.dock_index = 1;
                }
            }
            let num_s: u8[>..] = str(oi + 1);
            var row = kui_ui::div(ui)
                .id_u64(opt_id)
                .role(kgpui::Role.ListBoxOption)
                .tab_index(0)
                .min_h(38.0)
                .pl(4.0)
                .pr(8.0)
                .py_pad(4.0)
                .rounded(8.0)
                .hover_bg(p.chip)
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
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(kui_ui::text_el(ui, titles[oi]).text_size(13.0).font_medium().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, sums[oi]).text_size(12.0).text_color(p.muted).truncate()),
                );
            if oi == 0 {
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
        dec_body = dec_body.child(list);
    }

    kui_ui::div(ui)
        .pb(8.0)
        .child(
            kui_ui::div(ui)
                .p(10.0)
                .pb(8.0)
                .rounded(16.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .flex_col()
                .gap(6.0)
                .child(head)
                .child(dec_body),
        )
}

fn render_work_panel(st: State&, ui: kui_ui::Ui&, base: u64, panel_w: f32, p: kui::ProPalette) -> kui_ui::El {
    let cur_slot = st.active_work_slot;
    let cur_title = work_tab_title(cur_slot);
    let cur_ic = if work_tab_is_task(cur_slot) { kui::ProIcon.Tasks } else { kui::ProIcon.PageDoc };

    let close_btn, close_hit = kui::pro_icon_btn(ui, str(st.id_str, "-work-close"), kui::ProIcon.Close, kui::tr(ui, "Close panel", "关闭面板"), 26.0, false);
    if close_hit {
        st.panel_open = false;
    }

    let head = kui_ui::div(ui)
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
                .child(kui::pro_icon(ui, cur_ic, 13.0, p.muted))
                .child(kui_ui::text_el(ui, cur_title).text_size(12.5).font_medium().text_color(p.ink).truncate()),
        )
        .child(close_btn);

    var open_cnt: i64 = 0;
    for s in 0..7 {
        if ((st.work_tabs_mask >> s) & 1) != 0 { open_cnt += 1; }
    }

    var body = kui_ui::div(ui).flex_col();

    if open_cnt > 1 {
        var tstrip = kui_ui::div(ui)
            .px_pad(12.0)
            .py_pad(6.0)
            .border_b_1()
            .border_color(p.line_soft)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(4.0);
        for s in 0..7 {
            if ((st.work_tabs_mask >> s) & 1) != 0 {
                let is_cur = s == cur_slot;
                let tid = kui_ui::eid_index(base, 600 + s * 2);
                let xid = kui_ui::eid_index(base, 601 + s * 2);
                if ui.was_clicked(xid) {
                    close_work_slot(st, s);
                } else if ui.was_clicked(tid) {
                    st.active_work_slot = s;
                }
                let ic = if work_tab_is_task(s) { kui::ProIcon.Tasks } else { kui::ProIcon.PageDoc };
                var lbl = kui_ui::text_el(ui, work_tab_title(s)).max_w(110.0).truncate().text_size(12.0).text_color(if is_cur { p.ink } else { p.muted });
                if is_cur { lbl = lbl.font_medium(); }
                tstrip = tstrip.child(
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
                                .id_u64(tid)
                                .role(kgpui::Role.Tab)
                                .tab_index(0)
                                .flex_row()
                                .items_center()
                                .gap(5.0)
                                .cursor_pointer()
                                .child(kui::pro_icon(ui, ic, 12.0, p.muted))
                                .child(lbl),
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(xid)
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
        body = body.child(tstrip);
    }

    if work_tab_is_task(cur_slot) {
        let rec = task_detail_by_slot(cur_slot);
        var done_n: i64 = 0;
        var first_undone: i64 = -1;
        for si in 0..rec.step_count {
            if rec.step_done[si] { done_n += 1; }
            else if first_undone < 0 { first_undone = si; }
        }
        let pct = (done_n as f32) / rec.step_count;
        let ring_c = ring_tone_color(rec.ring_tone, p);
        let wait_bg = if p.dark {
            kgpui::hsla(25.0 / 360.0, 1.0, 0.49, 0.145)
        } else {
            kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.16)
        };
        let tray_bg = if p.dark {
            kgpui::hsla(0.0, 0.0, 1.0, 0.025)
        } else {
            kgpui::hsla(0.0, 0.0, 0.0, 0.022)
        };

        let decide_b, decide_h = kui::pro_btn(ui, str(st.id_str, "-tp-decide"), kui::tr(ui, "Decide", "去决定"), kui::ProBtnStyle.Primary, 26.0);
        if decide_h && pending_decisions_count(st) > 0 {
            st.dock_state = DockState.Expanded;
        }

        let ratio_sp: u8[>..] = str(done_n, " / ", rec.step_count);
        let ratio_cmp: u8[>..] = str(done_n, "/", rec.step_count);

        var sbox = kui_ui::div(ui)
            .px_pad(10.0)
            .py_pad(6.0)
            .rounded(10.0)
            .bg(tray_bg)
            .flex_col();
        for si in 0..rec.step_count {
            let active = si == first_undone;
            let mark = if rec.step_done[si] {
                kui_ui::div(ui).size(15.0).flex_none().rounded_full().bg(p.blue).flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, kui_ui::rgb(0xffffff)))
            } else if active {
                kui_ui::div(ui).size(15.0).flex_none().rounded_full().bg(p.blue.opacity(0.18)).border_1().border_color(p.blue)
            } else {
                kui_ui::div(ui).size(15.0).flex_none().rounded_full().border_1().border_color(p.line_strong)
            };
            sbox = sbox.child(
                kui_ui::div(ui).min_h(28.0).flex_row().items_center().gap(10.0)
                    .child(mark)
                    .child(kui_ui::text_el(ui, rec.step_labels[si]).flex_1().min_w_0().truncate().text_size(13.0).text_color(if active { p.ink } else { p.muted })),
            );
        }

        var hcol = kui_ui::div(ui).flex_col().gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "What happened so far", "进展记录")).text_size(12.0).font_medium().text_color(p.muted));
        for hi in 0..rec.hist_count {
            hcol = hcol.child(
                kui_ui::div(ui).flex_row().items_start().gap(8.0)
                    .child(kui_ui::div(ui).mt(8.0).ml(4.0).size(4.0).flex_none().rounded_full().bg(p.faint))
                    .child(kui_ui::text_el(ui, rec.history[hi]).flex_1().min_w_0().text_size(13.0).line_height(19.0).text_color(if hi == 0 { p.ink } else { p.text })),
            );
        }

        var awrap = kui_ui::div(ui).flex_row().flex_wrap().gap(6.0);
        for ai in 0..rec.art_count {
            awrap = awrap.child(render_artifact_pill(st, ui, base, 20 + ai, rec.art_slots[ai], p));
        }

        let task_pane = kui_ui::div(ui)
            .p(14.0)
            .flex_col()
            .gap(18.0)
            .child(kui_ui::text_el(ui, rec.goal).text_size(13.0).line_height(20.0).text_color(p.text))
            .child(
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
                                kui_ui::div(ui).flex_row().items_center()
                                    .child(
                                        kui_ui::div(ui).px_pad(6.0).h(18.0).flex_none().rounded(4.0).bg(wait_bg).flex_row().items_center().justify_center()
                                            .child(kui_ui::text_el(ui, kui::tr(ui, "Needs you", "待确认")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap()),
                                    ),
                            )
                            .child(kui_ui::text_el(ui, rec.ask_question).text_size(13.0).line_height(19.0).text_color(p.ink)),
                    )
                    .child(decide_b),
            )
            .child(
                kui_ui::div(ui).flex_col().gap(2.0)
                    .child(
                        kui_ui::div(ui).min_h(28.0).flex_row().items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Status", "状态")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                            .child(
                                kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0)
                                    .child(thread_pie_ring(ui, pct, 14.0, ring_c, false))
                                    .child(kui_ui::text_el(ui, rec.status_text).text_size(13.0).text_color(p.ink).truncate())
                                    .child(kui_ui::text_el(ui, ratio_sp).flex_none().text_size(12.5).text_color(p.faint).whitespace_nowrap()),
                            ),
                    )
                    .child(
                        kui_ui::div(ui).min_h(28.0).flex_row().items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Project", "项目")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, rec.project).text_size(13.0).text_color(p.ink)),
                    )
                    .child(
                        kui_ui::div(ui).min_h(28.0).flex_row().items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Started", "开始于")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, rec.started).text_size(13.0).text_color(p.ink)),
                    )
                    .child(
                        kui_ui::div(ui).min_h(28.0).flex_row().items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Worker", "执行代理")).w(76.0).flex_none().text_size(12.0).text_color(p.muted))
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                    .child(kui::pro_agent_avatar(ui, "Orchestrator", 18.0))
                                    .child(kui_ui::text_el(ui, "Orchestrator").text_size(13.0).text_color(p.ink)),
                            ),
                    ),
            )
            .child(
                kui_ui::div(ui).flex_col().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Steps", "步骤")).text_size(12.0).font_medium().text_color(p.muted))
                            .child(kui_ui::text_el(ui, ratio_cmp).text_size(11.5).text_color(p.faint)),
                    )
                    .child(kui::pro_spring_bar(ui, pct, ring_c, 5.0))
                    .child(sbox),
            )
            .child(hcol)
            .child(
                kui_ui::div(ui).flex_col().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Artifacts", "产物")).text_size(12.0).font_medium().text_color(p.muted))
                    .child(awrap),
            )
            .child(
                kui_ui::div(ui).flex_row().justify_end()
                    .child(
                        kui_ui::div(ui).h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.chip).flex_row().items_center().gap(4.0).cursor_pointer()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Show in Tasks", "在任务列表中查看")).text_size(12.0).text_color(p.faint))
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.faint)),
                    ),
            );
        body = body.child(task_pane);
    } else {
        // Artifact preview pane
        let svg_s = thread_file_svg(cur_title);
        let tint = thread_file_tint(cur_title, p);
        let is_csv = cur_slot == 3 || cur_slot == 5;
        var art_pane = kui_ui::div(ui)
            .p(14.0)
            .flex_col()
            .gap(14.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(10.0)
                    .child(
                        kui_ui::div(ui).size(28.0).flex_none().rounded(7.0).bg(p.chip).flex_row().items_center().justify_center()
                            .child(kui::pro_svg(ui, svg_s, 14.0, 12.0, tint)),
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col()
                            .child(kui_ui::text_el(ui, cur_title).text_size(13.0).font_medium().text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, "Updated at 8:01 AM · Northwind").text_size(12.0).text_color(p.muted)),
                    ),
            );

        if is_csv {
            var tbl = kui_ui::div(ui).rounded(8.0).border_1().border_color(p.line).overflow_hidden().flex_col();
            for ri in 0..5 {
                let c0: const u8[:] = match ri { 0 => "Rate / min", 1 => "10,000", 2 => "20,000", 3 => "30,000", _ => "40,000" };
                let c1: const u8[:] = match ri { 0 => "p50", 1 => "18 ms", 2 => "31 ms", 3 => "64 ms", _ => "112 ms" };
                let c2: const u8[:] = match ri { 0 => "p95", 1 => "42 ms", 2 => "84 ms", 3 => "178 ms", _ => "340 ms" };
                let c3: const u8[:] = match ri { 0 => "Errors", 1 => "0.00%", 2 => "0.02%", 3 => "0.19%", _ => "1.14%" };
                let col0 = if ri == 0 { p.muted } else { p.ink };
                let coln = if ri == 0 { p.muted } else { p.text };
                var t0 = kui_ui::text_el(ui, c0).flex_1().min_w_0().truncate().text_size(12.0).text_color(col0);
                var t1 = kui_ui::text_el(ui, c1).flex_1().min_w_0().truncate().text_size(12.0).text_color(coln);
                var t2 = kui_ui::text_el(ui, c2).flex_1().min_w_0().truncate().text_size(12.0).text_color(coln);
                var t3 = kui_ui::text_el(ui, c3).flex_1().min_w_0().truncate().text_size(12.0).text_color(coln);
                if ri == 0 {
                    t0 = t0.font_medium();
                    t1 = t1.font_medium();
                    t2 = t2.font_medium();
                    t3 = t3.font_medium();
                }
                var row = kui_ui::div(ui).h(28.0).px_pad(8.0).bg(if ri == 0 { p.chip } else { kgpui::transparent_black() }).flex_row().items_center()
                    .child(t0).child(t1).child(t2).child(t3);
                if ri > 0 { row = row.border_t_1().border_color(p.line_soft); }
                tbl = tbl.child(row);
            }
            art_pane = art_pane.child(tbl);
        } else {
            art_pane = art_pane
                .child(kui_ui::text_el(ui, "Northwind Ingest — Design & Replay Plan").text_size(15.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, "Order webhook receivers validate signatures at the edge and append versioned JSON envelopes into a 24-hour replay buffer. At 20,000 events/min, p95 stays at 84 ms with 0.02% transient retries.").text_size(13.0).line_height(20.0).text_color(p.text));
        }
        body = body.child(art_pane);
    }

    kui_ui::div(ui)
        .w(panel_w)
        .flex_none()
        .h_full()
        .bg(p.panel)
        .border_l_1()
        .border_color(p.line)
        .flex_col()
        .overflow_hidden()
        .child(head)
        .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(body))
}

fn render_composer(st: State&, ui: kui_ui::Ui&, base: u64, side_pad: f32, p: kui::ProPalette) -> kui_ui::El {
    var foot_col = kui_ui::div(ui)
        .w_full()
        .max_w(680.0)
        .relative()
        .flex_col()
        .child(render_dock(st, ui, base, p));

    // Staged attachment chips
    if st.attachments_mask != 0 {
        let att_names: (const u8[:])[5] = ["staging-config.toml", "Gmail context", "Google Drive context", "Slack context", "Linear context"];
        let att_sizes: (const u8[:])[5] = ["14 KB", "Connected", "Connected", "Connected", "Connected"];
        var arow = kui_ui::div(ui).pb(8.0).flex_row().flex_wrap().gap(6.0);
        for ai in 0..5 {
            if ((st.attachments_mask >> ai) & 1) != 0 {
                let rm_b, rm_h = kui::pro_icon_btn(ui, str(st.id_str, "-rm-att-", ai), kui::ProIcon.Close, kui::tr(ui, "Remove attachment", "移除附件"), 22.0, false);
                if rm_h { st.attachments_mask = st.attachments_mask & (~(1 << ai)); }
                arow = arow.child(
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
                            kui_ui::div(ui).size(24.0).rounded(6.0).bg(p.chip).flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.PageDoc, 13.0, p.muted)),
                        )
                        .child(
                            kui_ui::div(ui).flex_col()
                                .child(kui_ui::text_el(ui, att_names[ai]).text_size(12.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, att_sizes[ai]).text_size(11.0).text_color(p.muted)),
                        )
                        .child(rm_b),
                );
            }
        }
        foot_col = foot_col.child(arow);
    }

    // Popover menus above composer
    let pop_add = match st.active_popover { AddMenu => true, _ => false };
    let pop_appr = match st.active_popover { ApprovalMenu => true, _ => false };
    if pop_add {
        let attach_id = kui_ui::eid_index(base, 440);
        if ui.was_clicked(attach_id) {
            st.attachments_mask = st.attachments_mask | 1;
            st.active_popover = ComposerPopover.None;
        }
        let apps: (const u8[:])[4] = ["Gmail", "Google Drive", "Slack", "Linear"];
        var menu = kui_ui::div(ui)
            .w(236.0)
            .p(5.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(2.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Add to the chat", "添加到对话")).px_pad(8.0).py_pad(4.0).text_size(11.5).text_color(p.muted))
            .child(
                kui_ui::div(ui)
                    .id_u64(attach_id)
                    .role(kgpui::Role.MenuItem)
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
        for ai in 0..4 {
            let aid = kui_ui::eid_index(base, 441 + ai);
            if ui.was_clicked(aid) {
                st.attachments_mask = st.attachments_mask | (1 << (ai + 1));
                st.active_popover = ComposerPopover.None;
            }
            menu = menu.child(
                kui_ui::div(ui)
                    .id_u64(aid)
                    .role(kgpui::Role.MenuItem)
                    .tab_index(0)
                    .h(32.0)
                    .px_pad(8.0)
                    .rounded(7.0)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .gap(9.0)
                    .cursor_pointer()
                    .child(kui::pro_app_tile(ui, apps[ai], 18.0))
                    .child(kui_ui::text_el(ui, apps[ai]).text_size(13.0).text_color(p.ink)),
            );
        }
        foot_col = foot_col.child(kui_ui::div(ui).pb(8.0).child(menu));
    } else if pop_appr {
        let pols: ApprovalPolicy[3] = [ApprovalPolicy.RequestApproval, ApprovalPolicy.AutoSafe, ApprovalPolicy.FullAutonomy];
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
        var menu = kui_ui::div(ui)
            .w(264.0)
            .p(5.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(2.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "How should actions be approved?", "如何审批外部操作？")).px_pad(8.0).py_pad(4.0).text_size(11.5).text_color(p.muted));
        for pi in 0..3 {
            let pid = kui_ui::eid_index(base, 450 + pi);
            let sel = match st.approval_policy {
                RequestApproval => pi == 0,
                AutoSafe => pi == 1,
                FullAutonomy => pi == 2,
            };
            if ui.was_clicked(pid) {
                st.approval_policy = pols[pi];
                st.active_popover = ComposerPopover.None;
            }
            var t_el = kui_ui::text_el(ui, titles[pi]).text_size(13.0).text_color(if pi == 2 { p.red_ink } else { p.ink });
            if sel { t_el = t_el.font_medium(); }
            var row = kui_ui::div(ui)
                .id_u64(pid)
                .role(kgpui::Role.ListBoxOption)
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
                    kui_ui::div(ui).flex_1().min_w_0().flex_col()
                        .child(t_el)
                        .child(kui_ui::text_el(ui, descs[pi]).text_size(12.0).text_color(p.muted)),
                );
            if sel {
                row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.ink));
            }
            menu = menu.child(row);
        }
        foot_col = foot_col.child(kui_ui::div(ui).pb(8.0).child(menu));
    }

    // Composer input area + toolbar
    let draft_txt = composer_draft_text(st.draft_idx);
    let can_send = draft_txt.len > 0 || st.attachments_mask != 0;
    let prompt_id = kui_ui::eid_index(base, 460);
    if ui.was_clicked(prompt_id) {
        st.draft_idx = (st.draft_idx + 1) % 3;
        st.active_popover = ComposerPopover.None;
    }

    let plus_b, plus_h = kui::pro_icon_btn(ui, str(st.id_str, "-comp-plus"), kui::ProIcon.Plus, kui::tr(ui, "Add attachment or app", "添加附件或连接应用"), 28.0, pop_add);
    if plus_h {
        st.active_popover = if pop_add { ComposerPopover.None } else { ComposerPopover.AddMenu };
    }

    let pol_btn_id = kui_ui::eid_index(base, 461);
    if ui.was_clicked(pol_btn_id) {
        st.active_popover = if pop_appr { ComposerPopover.None } else { ComposerPopover.ApprovalMenu };
    }
    let is_alert_pol = match st.approval_policy { FullAutonomy => true, _ => false };
    let pol_fg = if is_alert_pol { p.red_ink } else { p.muted };

    var right_ctrl = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    if st.recording {
        let bars: f32[10] = [6.0, 12.0, 15.0, 9.0, 14.0, 7.0, 16.0, 11.0, 8.0, 13.0];
        var wave = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(2.0);
        for bi in 0..10 {
            wave = wave.child(kui_ui::div(ui).w(2.0).h(bars[bi]).rounded(1.0).bg(p.blue));
        }
        let v_cancel, vc_h = kui::pro_icon_btn(ui, str(st.id_str, "-voice-x"), kui::ProIcon.Close, kui::tr(ui, "Discard recording", "放弃录音"), 28.0, false);
        if vc_h { st.recording = false; }
        let v_ok_id = kui_ui::eid_index(base, 462);
        if ui.was_clicked(v_ok_id) {
            st.recording = false;
            st.draft_idx = 1;
        }
        right_ctrl = right_ctrl
            .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.red))
            .child(wave)
            .child(kui_ui::text_el(ui, "0:04").text_size(12.0).text_color(p.muted))
            .child(v_cancel)
            .child(
                kui_ui::div(ui)
                    .id_u64(v_ok_id)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .size(28.0)
                    .rounded(8.0)
                    .bg(p.primary)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.on_primary)),
            );
    } else {
        let mic_b, mic_h = kui::pro_icon_btn(ui, str(st.id_str, "-comp-mic"), kui::ProIcon.Mic, kui::tr(ui, "Dictate voice note", "语音输入"), 28.0, false);
        if mic_h { st.recording = true; }
        let send_id = kui_ui::eid_index(base, 463);
        if ui.was_clicked(send_id) && can_send {
            st.followup_sent = true;
            st.draft_idx = 0;
            st.attachments_mask = 0;
            if pending_decisions_count(st) > 0 {
                st.dock_state = DockState.Expanded;
            }
        }
        right_ctrl = right_ctrl
            .child(mic_b)
            .child(
                kui_ui::div(ui)
                    .id_u64(send_id)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .size(28.0)
                    .ml(2.0)
                    .rounded(8.0)
                    .bg(if can_send { p.primary } else { p.chip })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 15.0, if can_send { p.on_primary } else { p.faint })),
            );
    }

    let ph = kui::tr(ui, "Ask for anything…", "输入任何指令或问题…");
    let shown_txt = if draft_txt.len > 0 { draft_txt } else { ph };
    let composer_box = kui_ui::div(ui)
        .w_full()
        .pt(12.0)
        .pb(10.0)
        .px_pad(10.0)
        .rounded(16.0)
        .bg(p.card)
        .border_1()
        .border_color(if draft_txt.len > 0 { p.line_strong } else { p.line })
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .id_u64(prompt_id)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .px_pad(4.0)
                .min_h(34.0)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, shown_txt).text_size(13.5).text_color(if draft_txt.len > 0 { p.ink } else { p.faint })),
        )
        .child(
            kui_ui::div(ui)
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
                        .child(plus_b)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(pol_btn_id)
                                .role(kgpui::Role.Button)
                                .tab_index(0)
                                .h(28.0)
                                .pl(8.0)
                                .pr(10.0)
                                .rounded(8.0)
                                .bg(if pop_appr { p.hover } else { kgpui::transparent_black() })
                                .hover_bg(p.hover)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .cursor_pointer()
                                .child(kui::pro_svg(ui, HAND_APPROVAL_SVG, 15.0, 68.155, pol_fg))
                                .child(kui_ui::text_el(ui, policy_label(ui, st.approval_policy)).text_size(13.0).text_color(pol_fg).whitespace_nowrap()),
                        ),
                )
                .child(right_ctrl),
        );

    foot_col = foot_col.child(composer_box);

    kui_ui::div(ui)
        .w_full()
        .flex_none()
        .bg(p.panel)
        .border_t_1()
        .border_color(p.line_soft)
        .px_pad(side_pad)
        .pt(8.0)
        .pb(if side_pad < 16.0 { 10.0 } else { 18.0 })
        .flex_row()
        .justify_center()
        .child(foot_col)
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);

    let panel_w: f32 = if ui.viewport_w >= 1040.0 { 340.0 } else { 300.0 };
    let show_panel = st.panel_open && st.work_tabs_mask != 0 && ui.viewport_w >= 760.0;
    let approx_w = ui.viewport_w - (if st.sidebar_open { 216.0 } else { 0.0 }) - (if show_panel { panel_w } else { 0.0 });
    let narrow = approx_w < 540.0;
    let side_pad: f32 = if narrow { 12.0 } else { 24.0 };

    // Header summary ("9 running · N need you") + panel toggle
    var needs_n: i64 = 5;
    if st.dec0_choice != 0 { needs_n -= 1; }
    if st.dec1_choice != 0 { needs_n -= 1; }
    let needs_txt: u8[>..] = str(needs_n);
    let head_needs_id = kui_ui::eid_index(base, 20);
    if ui.was_clicked(head_needs_id) && pending_decisions_count(st) > 0 {
        let was_exp = match st.dock_state { Expanded => true, _ => false };
        st.dock_state = if was_exp { DockState.Minimized } else { DockState.Expanded };
    }

    let panel_tog, ptog_hit = kui::pro_icon_btn(ui, str(st.id_str, "-work-tog"), kui::ProIcon.SidebarRight, kui::tr(ui, "Toggle work area", "切换工作面板"), 28.0, show_panel);
    if ptog_hit {
        if st.panel_open {
            st.panel_open = false;
        } else {
            if st.work_tabs_mask == 0 {
                st.work_tabs_mask = 8;
                st.active_work_slot = 3;
            }
            st.panel_open = true;
        }
    }

    let header = kui_ui::div(ui)
        .h(48.0)
        .pl(20.0)
        .pr(12.0)
        .flex_none()
        .flex_row()
        .items_center()
        .child(kui_ui::div(ui).flex_1().min_w_0())
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .h(28.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.chip)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .cursor_pointer()
                        .child(kui_ui::div(ui).size(8.0).rounded_full().border_1().border_color(p.teal))
                        .child(kui_ui::text_el(ui, "9").text_size(12.0).text_color(p.text))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "running", "运行中")).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
                )
                .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint))
                .child(
                    kui_ui::div(ui)
                        .id_u64(head_needs_id)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .h(28.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.chip)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .cursor_pointer()
                        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.amber))
                        .child(kui_ui::text_el(ui, needs_txt).text_size(12.0).text_color(p.text))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "need you", "待你确认")).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
                )
                .child(panel_tog),
        );

    // Conversation messages (5 canonical turns + optional answered decisions & follow-up)
    let tg1_labels: (const u8[:])[3] = [
        "Read Northwind Q4 priorities and backlog",
        "Created 4 tasks across Northwind and Platform",
        "Dispatched background workers in parallel",
    ];
    let tg1_icons: kui::ProIcon[3] = [kui::ProIcon.PageDoc, kui::ProIcon.Tasks, kui::ProIcon.Thread];
    let tg1_durs: (const u8[:])[3] = ["0.6s", "0.9s", "2.1s"];

    let tg2_labels: (const u8[:])[3] = [
        "Queried Northwind ingest load-test telemetry",
        "Exported load-test-results.csv and ingest-design.md",
        "",
    ];
    let tg2_icons: kui::ProIcon[3] = [kui::ProIcon.Search, kui::ProIcon.PageDoc, kui::ProIcon.Check];
    let tg2_durs: (const u8[:])[3] = ["0.5s", "1.1s", ""];

    var msgs = kui_ui::div(ui)
        .w_full()
        .max_w(680.0)
        .pt(8.0)
        .pb(24.0)
        .flex_col()
        .gap(22.0)
        // m1: User
        .child(render_user_bubble(
            ui,
            "",
            "Morning. Northwind first this week – the ingest pipeline, the client dashboard and the weekly update. Keep the API migration moving on the side.",
            p,
        ))
        // m2: Orchestrator 5:21 AM
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::div(ui).h(22.0).flex_row().items_center().gap(8.0)
                        .child(orchestrator_pixel_mark(ui, p.purple))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Orchestrator", "协调器")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, "5:21 AM").text_size(12.0).text_color(p.faint)),
                )
                .child(render_tool_group(st, ui, base, 0, "Ran 3 tools · 2.1s", 3, tg1_labels, tg1_icons, tg1_durs, p))
                .child(kui_ui::text_el(ui, "On it. I split it into four tasks and started them side by side – you'll only hear from me when something needs a decision.").text_size(14.0).line_height(22.4).text_color(p.ink))
                .child(render_inline_task_card(st, ui, base, 0, 0, "Client dashboard", "Drawing the empty states", 1, 3, ThreadRingTone.Amber, false, p))
                .child(render_inline_task_card(st, ui, base, 1, 1, "API migration", "Moving our own apps", 1, 4, ThreadRingTone.Orange, true, p)),
        )
        // m3: User
        .child(render_user_bubble(ui, "", "How did the ingest load test go?", p))
        // m4: Orchestrator 8:01 AM
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::div(ui).h(22.0).flex_row().items_center().gap(8.0)
                        .child(orchestrator_pixel_mark(ui, p.purple))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Orchestrator", "协调器")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, "8:01 AM").text_size(12.0).text_color(p.faint)),
                )
                .child(render_tool_group(st, ui, base, 1, "Ran 2 tools · 1.1s", 2, tg2_labels, tg2_icons, tg2_durs, p))
                .child(kui_ui::text_el(ui, "It passed at 20k events a minute: p95 stayed under 100 ms and errors at 0.02%. Past 30k it starts to fall behind – well above Northwind's bursts.").text_size(14.0).line_height(22.4).text_color(p.ink))
                .child(
                    kui_ui::div(ui).mt(-2.0).flex_row().flex_wrap().gap(6.0)
                        .child(render_artifact_pill(st, ui, base, 0, 3, p))
                        .child(render_artifact_pill(st, ui, base, 1, 4, p)),
                ),
        )
        // m5: User
        .child(render_user_bubble(ui, "", "Good. Get ingest onto staging today – and tell me what you need from me.", p));

    // Appended decision answer bubbles
    if st.dec0_choice != 0 {
        msgs = msgs.child(render_user_bubble(
            ui,
            "Answered: Which queue should the ingest service use?",
            queue_answer_text(st.dec0_choice),
            p,
        ));
    }
    if st.dec1_choice != 0 {
        msgs = msgs.child(render_user_bubble(
            ui,
            "Answered: Deploy ingest-service v0.4.2 to staging-us-east?",
            staging_answer_text(st.dec1_choice),
            p,
        ));
    }

    // Appended simulated live reply with inline ApprovalCard when user sends a follow-up
    if st.followup_sent {
        msgs = msgs.child(render_user_bubble(ui, "", "Use Kafka with 24-hour retention and ship staging first.", p));
        let tg3_labels: (const u8[:])[3] = [
            "Validated staging-us-east manifest and replay cursor",
            "Prepared deployment approval gate",
            "",
        ];
        let tg3_icons: kui::ProIcon[3] = [kui::ProIcon.Terminal, kui::ProIcon.Shield, kui::ProIcon.Check];
        let tg3_durs: (const u8[:])[3] = ["0.4s", "0.8s", ""];

        var appr_card = kui_ui::div(ui)
            .p(12.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .gap(10.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(10.0)
                    .child(kui::pro_app_tile(ui, "GitHub", 26.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col()
                            .child(kui_ui::text_el(ui, "Deploy ingest-service v0.4.2 to staging").text_size(13.0).font_medium().text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, "Applies 24h replay retention and routes 10% canary order traffic.").text_size(12.0).text_color(p.muted)),
                    ),
            )
            .child(
                kui_ui::div(ui).px_pad(8.0).py_pad(6.0).rounded(8.0).bg(p.chip).flex_row().flex_wrap().gap(14.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(5.0)
                            .child(kui_ui::text_el(ui, "Target:").text_size(12.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, "staging-us-east").text_size(12.0).text_color(p.ink)),
                    )
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(5.0)
                            .child(kui_ui::text_el(ui, "Replay:").text_size(12.0).text_color(p.muted))
                            .child(kui_ui::text_el(ui, "24h window").text_size(12.0).text_color(p.ink)),
                    ),
            );

        let is_pend = match st.inline_appr { Pending => true, _ => false };
        if is_pend {
            let s_b, s_h = kui::pro_btn(ui, str(st.id_str, "-in-skip"), kui::tr(ui, "Skip", "跳过"), kui::ProBtnStyle.Ghost, 26.0);
            let e_b, e_h = kui::pro_btn(ui, str(st.id_str, "-in-edit"), kui::tr(ui, "Edit", "编辑"), kui::ProBtnStyle.Secondary, 26.0);
            let a_b, a_h = kui::pro_btn_icon(ui, str(st.id_str, "-in-ok"), kui::ProIcon.Check, kui::tr(ui, "Approve", "批准"), kui::ProBtnStyle.Primary, 26.0);
            if s_h { st.inline_appr = ApprovalOutcome.Skipped; }
            if e_h { st.inline_appr = ApprovalOutcome.Edited; }
            if a_h { st.inline_appr = ApprovalOutcome.Approved; }
            appr_card = appr_card.child(
                kui_ui::div(ui).flex_row().items_center().justify_end().gap(6.0).child(s_b).child(e_b).child(a_b),
            );
        } else {
            let out_ic = match st.inline_appr { Skipped => kui::ProIcon.Minus, _ => kui::ProIcon.Check };
            let out_col = match st.inline_appr {
                Approved => p.green_ink,
                Edited => p.blue,
                _ => p.muted,
            };
            let out_lbl = match st.inline_appr {
                Approved => kui::tr(ui, "Approved", "已批准"),
                Edited => kui::tr(ui, "Approved with edits", "修改后已批准"),
                _ => kui::tr(ui, "Skipped", "已跳过"),
            };
            appr_card = appr_card.child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui::pro_icon(ui, out_ic, 13.0, out_col))
                    .child(kui_ui::text_el(ui, out_lbl).text_size(12.5).font_medium().text_color(out_col)),
            );
        }

        msgs = msgs.child(
            kui_ui::div(ui).w_full().flex_col().gap(12.0)
                .child(
                    kui_ui::div(ui).h(22.0).flex_row().items_center().gap(8.0)
                        .child(orchestrator_pixel_mark(ui, p.purple))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Orchestrator", "协调器")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, "Just now").text_size(12.0).text_color(p.faint)),
                )
                .child(render_tool_group(st, ui, base, 2, "Ran 2 tools · 0.8s", 2, tg3_labels, tg3_icons, tg3_durs, p))
                .child(kui_ui::text_el(ui, "Staged the ingest consumer deployment (v0.4.2) against staging-us-east. Before flipping traffic, confirm which queue backend and rollout approval to apply.").text_size(14.0).line_height(22.4).text_color(p.ink))
                .child(appr_card),
        );
    }

    let page = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h_full()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden()
        .child(header)
        .child(
            kui_ui::div(ui)
                .id(str(st.id_str, "-scroll"))
                .w_full()
                .flex_1()
                .min_h_0()
                .overflow_hidden()
                .overflow_y_scroll()
                .px_pad(side_pad)
                .flex_row()
                .justify_center()
                .child(msgs),
        )
        .child(render_composer(st, ui, base, side_pad, p));

    var split = kui_ui::div(ui)
        .size_full()
        .flex_row()
        .overflow_hidden()
        .child(page);
    if show_panel {
        split = split.child(render_work_panel(st, ui, base, panel_w, p));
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
    let sid1 = kui_ui::eid_hash("demo:agent-thread:1");
    let sid2 = kui_ui::eid_hash("demo:agent-thread:2");

    var st = new("agent-thread");
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v = r1.int_val;
            let ds = v & 3;
            st.dock_state = if ds == 0 { DockState.Hidden } else if ds == 1 { DockState.Expanded } else { DockState.Minimized };
            st.dock_index = (v >> 2) & 1;
            st.dec0_choice = (v >> 3) & 3;
            st.dec1_choice = (v >> 5) & 3;
            st.tools_mask = (v >> 7) & 7;
            st.work_tabs_mask = (v >> 10) & 127;
            st.active_work_slot = (v >> 17) & 7;
            st.panel_open = ((v >> 20) & 1) != 0;
            let ap = (v >> 21) & 3;
            st.approval_policy = if ap == 0 { ApprovalPolicy.RequestApproval } else if ap == 1 { ApprovalPolicy.AutoSafe } else { ApprovalPolicy.FullAutonomy };
            let pp = (v >> 23) & 3;
            st.active_popover = if pp == 1 { ComposerPopover.AddMenu } else if pp == 2 { ComposerPopover.ApprovalMenu } else { ComposerPopover.None };
            st.attachments_mask = (v >> 25) & 31;
            st.recording = ((v >> 30) & 1) != 0;
            st.sidebar_open = !r1.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            let v = r2.int_val;
            st.draft_idx = v & 3;
            st.followup_sent = ((v >> 2) & 1) != 0;
            let ia = (v >> 3) & 3;
            st.inline_appr = if ia == 1 { ApprovalOutcome.Approved } else if ia == 2 { ApprovalOutcome.Edited } else if ia == 3 { ApprovalOutcome.Skipped } else { ApprovalOutcome.Pending };
            st.active_nav = (v >> 5) & 15;
        }
    }

    let out = st.render(ui);

    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        let ds: i64 = match st.dock_state { Hidden => 0, Expanded => 1, Minimized => 2 };
        let ap: i64 = match st.approval_policy { RequestApproval => 0, AutoSafe => 1, FullAutonomy => 2 };
        let pp: i64 = match st.active_popover { None => 0, AddMenu => 1, ApprovalMenu => 2 };
        w1.int_val = ds
            | ((st.dock_index & 1) << 2)
            | ((st.dec0_choice & 3) << 3)
            | ((st.dec1_choice & 3) << 5)
            | ((st.tools_mask & 7) << 7)
            | ((st.work_tabs_mask & 127) << 10)
            | ((st.active_work_slot & 7) << 17)
            | ((if st.panel_open { 1 } else { 0 }) << 20)
            | (ap << 21)
            | (pp << 23)
            | ((st.attachments_mask & 31) << 25)
            | ((if st.recording { 1 } else { 0 }) << 30);
        w1.bool_val = !st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        let ia: i64 = match st.inline_appr { Pending => 0, Approved => 1, Edited => 2, Skipped => 3 };
        w2.int_val = (st.draft_idx & 3)
            | ((if st.followup_sent { 1 } else { 0 }) << 2)
            | (ia << 3)
            | ((st.active_nav & 15) << 5);
    }

    out
}
