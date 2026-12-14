// Fieldwork background task board. See registry/src/components/agent_inbox_board.rs.
namespace kui_agent_inbox_board;

import std;
import kgpui;
import math;
import engine.motion;
import engine.text;
import primitives.field;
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

let SVG_FUNNEL: const u8[:] = "<path d=\"M8.85746 12.5061C6.36901 10.6456 4.59564 8.59915 3.62734 7.44867C3.3276 7.09253 3.22938 6.8319 3.17033 6.3728C2.96811 4.8008 2.86701 4.0148 3.32795 3.5074C3.7889 3 4.60404 3 6.23433 3H17.7657C19.396 3 20.2111 3 20.672 3.5074C21.133 4.0148 21.0319 4.8008 20.8297 6.37281C20.7706 6.83191 20.6724 7.09254 20.3726 7.44867C19.403 8.60062 17.6261 10.6507 15.1326 12.5135C14.907 12.6821 14.7583 12.9567 14.7307 13.2614C14.4837 15.992 14.2559 17.4876 14.1141 18.2442C13.8853 19.4657 12.1532 20.2006 11.226 20.8563C10.6741 21.2466 10.0043 20.782 9.93278 20.1778C9.79643 19.0261 9.53961 16.6864 9.25927 13.2614C9.23409 12.9539 9.08486 12.6761 8.85746 12.5061Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_BOARD_COLS: const u8[:] = "<path d=\"M20.1088 3.89124C21.5 5.28249 21.5 7.52166 21.5 12C21.5 16.4783 21.5 18.7175 20.1088 20.1088C18.7175 21.5 16.4783 21.5 12 21.5C7.52166 21.5 5.28249 21.5 3.89124 20.1088C2.5 18.7175 2.5 16.4783 2.5 12C2.5 7.52166 2.5 5.28249 3.89124 3.89124C5.28249 2.5 7.52166 2.5 12 2.5C16.4783 2.5 18.7175 2.5 20.1088 3.89124Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M8.5 2.5V21.5\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M15.5 2.5V21.5\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
let SVG_WRENCH: const u8[:] = "<path d=\"M20.3584 13.3567C19.1689 14.546 16.9308 14.4998 13.4992 14.4998C11.2914 14.4998 9.50138 12.7071 9.50024 10.4993C9.50024 7.07001 9.454 4.83065 10.6435 3.64138C11.8329 2.45212 12.3583 2.50027 17.6274 2.50027C18.1366 2.49809 18.3929 3.11389 18.0329 3.47394L15.3199 6.18714C14.6313 6.87582 14.6294 7.99233 15.3181 8.68092C16.0068 9.36952 17.1234 9.36959 17.8122 8.68109L20.5259 5.96855C20.886 5.60859 21.5019 5.86483 21.4997 6.37395C21.4997 11.6422 21.5479 12.1675 20.3584 13.3567Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M13.5 14.5L7.32842 20.6716C6.22386 21.7761 4.433 21.7761 3.32843 20.6716C2.22386 19.567 2.22386 17.7761 3.32843 16.6716L9.5 10.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path>";
let SVG_STATE_WAITING: const u8[:] = "<path d=\"M7 2.2 12.4 11.4H1.6Z\" fill=\"currentColor\" stroke=\"currentColor\" stroke-width=\"1.2\" stroke-linejoin=\"round\"></path>";
let SVG_STATE_FAILED: const u8[:] = "<path fill-rule=\"evenodd\" clip-rule=\"evenodd\" d=\"M7 1.6a5.4 5.4 0 1 0 0 10.8A5.4 5.4 0 0 0 7 1.6ZM6.25 4.2a.75.75 0 0 1 1.5 0v3.1a.75.75 0 0 1-1.5 0V4.2Zm.75 6.15a.85.85 0 1 0 0-1.7.85.85 0 0 0 0 1.7Z\" fill=\"currentColor\"></path>";
let SVG_STATE_RUNNING: const u8[:] = "<circle cx=\"7\" cy=\"7\" r=\"5\" fill=\"none\" stroke=\"currentColor\" stroke-opacity=\"0.25\" stroke-width=\"1.6\"></circle><path d=\"M7 2a5 5 0 0 1 5 5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.6\" stroke-linecap=\"round\"></path>";
let SVG_STATE_DONE: const u8[:] = "<circle cx=\"7\" cy=\"7\" r=\"5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.6\"></circle><circle cx=\"7\" cy=\"7\" r=\"2.6\" fill=\"currentColor\"></circle>";
let SVG_STATE_STOPPED: const u8[:] = "<circle cx=\"7\" cy=\"7\" r=\"5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.6\"></circle><rect x=\"5\" y=\"5\" width=\"4\" height=\"4\" rx=\"0.8\" fill=\"currentColor\"></rect>";

enum BoardViewMode {
    Board,
    List,
}

enum BoardScope {
    All,
    NeedsYou,
    Running,
    Done,
}

enum BoardColumn {
    NeedsYou,
    Running,
    Done,
}

enum BoardTaskStatus {
    Waiting,
    Failed,
    Running,
    Done,
    Stopped,
}

struct BoardAgent {
    id: const u8[:],
    name: const u8[:],
    color_rgb: u32,
}


struct BoardTaskStep { label: const u8[:], time: const u8[:] }
fn step(label: const u8[:], time: const u8[:]) -> BoardTaskStep { BoardTaskStep {label:label,time:time} }
struct BoardTask {
    id: const u8[:] = "", title: const u8[:] = "", description: const u8[:] = "",
    agent: const u8[:] = "", status: BoardTaskStatus = BoardTaskStatus.Waiting,
    elapsed: const u8[:] = "", sources: i64 = 0, tools: i64 = 0, steps: BoardTaskStep[..32] = [],
    generated: u8[..32] = [], prompt: u8[..4096] = [], caption: u8[..168] = [],
}
enum AgentInboxBoardEvent { Navigate, Select, Approve, Reject, Retry, Open, Create }
fn task_id(t: const BoardTask&) -> const u8[:] { if t.generated.len > 0 {t.generated[..]} else {t.id} }
fn task_title(t: const BoardTask&) -> const u8[:] { if t.caption.len > 0 {t.caption[..]} else {t.title} }
fn task_description(t: const BoardTask&) -> const u8[:] { if t.prompt.len > 0 {t.prompt[..]} else {t.description} }
fn column(status: BoardTaskStatus) -> BoardColumn {
    match status {
        Waiting => BoardColumn.NeedsYou, Failed => BoardColumn.NeedsYou,
        Running => BoardColumn.Running, Done => BoardColumn.Done, Stopped => BoardColumn.Done,
    }
}
fn matches_scope(c: BoardColumn, scope: BoardScope) -> bool {
    match scope {
        All => true, NeedsYou => c == BoardColumn.NeedsYou,
        Running => c == BoardColumn.Running, Done => c == BoardColumn.Done,
    }
}
fn filter_board_tasks(tasks: const BoardTask[:], scope: BoardScope, agent: const u8[:], query: const u8[:]) -> i64[..64] {
    let q = trim(query);
    var rows: i64[..64] = [];
    for i in 0..tasks.len {
        let t .= tasks[i];
        if !t.status.column().matches_scope(scope) || (agent.len > 0 && t.agent != agent) { continue; }
        if q.len == 0 || kui::contains_ci(t.task_title(),q) || kui::contains_ci(t.task_description(),q) || kui::contains_ci(t.agent,q) {
            rows.push(i);
        }
    }
    rows
}
fn ordered_navigation_ids(tasks: const BoardTask[:], scope: BoardScope, agent: const u8[:], query: const u8[:]) -> i64[..64] {
    let filtered = filter_board_tasks(tasks,scope,agent,query);
    var rows: i64[..64] = [];
    for col in [BoardColumn.NeedsYou,BoardColumn.Running,BoardColumn.Done] {
        for i in filtered { if tasks[i].status.column() == col { rows.push(i); } }
    }
    rows
}
fn transition(t: BoardTask&, op: AgentInboxBoardEvent) -> bool {
    var message: const u8[:] = "";
    if op == AgentInboxBoardEvent.Approve && t.status == BoardTaskStatus.Waiting {
        t.status = BoardTaskStatus.Running;
        t.elapsed = "just now";
        message = "Approved – running on production";
    } else if op == AgentInboxBoardEvent.Reject && t.status == BoardTaskStatus.Waiting {
        t.status = BoardTaskStatus.Stopped;
        message = "Rejected and stopped";
    } else if op == AgentInboxBoardEvent.Retry && (t.status == BoardTaskStatus.Failed || t.status == BoardTaskStatus.Stopped) {
        t.status = BoardTaskStatus.Running;
        t.elapsed = "1s";
        message = "Retrying failed step with backoff";
    } else { return false; }
    if t.steps.len == 32 {
        for i in 1..32 { t.steps[i-1] = t.steps[i]; }
        t.steps.resize(31);
    }
    t.steps.push(step(message,"now"));
    true
}
fn default_board_agents() -> BoardAgent[..32] {
    [
        BoardAgent { id: "builder", name: "Builder", color_rgb: 0x0190fe },
        BoardAgent { id: "reviewer", name: "Reviewer", color_rgb: 0xa651f0 },
        BoardAgent { id: "writer", name: "Writer", color_rgb: 0xf26b5b },
        BoardAgent { id: "ops", name: "Ops", color_rgb: 0x13b3a0 },
    ]
}

fn default_board_tasks() -> BoardTask[..64] {
    [
        BoardTask {
            id: "migrate",
            title: "Migrate users table",
            description: "Split users into accounts and profiles on Postgres 17. The dry run on staging passed.",
            agent: "builder",
            status: BoardTaskStatus.Waiting,
            elapsed: "6m 13s",
            sources: 9,
            tools: 14,
            steps: [
                step("Read the schema and 14 migrations", "6m ago"),
                step("Wrote migration 0042_split_users", "4m ago"),
                step("Dry run on staging – no errors", "2m ago"),
                step("Wants to run it on production", "1m ago"),
            ],
        },
        BoardTask {
            id: "crm-cleanup",
            title: "Clean up CRM contacts",
            description: "Matched 1,312 likely duplicates, then the merge hit the API rate limit.",
            agent: "ops",
            status: BoardTaskStatus.Failed,
            elapsed: "8m 04s",
            sources: 2,
            tools: 6,
            steps: [
                step("Fetched 4,890 contact records", "12m ago"),
                step("Matched 1,312 likely duplicates", "9m ago"),
                step("Hit 429 rate limit on batch merge", "8m ago"),
            ],
        },
        BoardTask {
            id: "review-pr",
            title: "Review PR #482",
            description: "Billing webhooks: reading the diff and the test run, writing comments.",
            agent: "reviewer",
            status: BoardTaskStatus.Running,
            elapsed: "3m 41s",
            sources: 12,
            tools: 21,
            steps: [
                step("Read 18 changed files in PR #482", "3m ago"),
                step("Verified webhook signature replay check", "2m ago"),
                step("Writing inline review comments", "1m ago"),
            ],
        },
        BoardTask {
            id: "release-notes",
            title: "Release notes v2.4",
            description: "Grouping 23 merged pull requests into features and fixes.",
            agent: "writer",
            status: BoardTaskStatus.Running,
            elapsed: "1m 19s",
            sources: 23,
            tools: 5,
            steps: [
                step("Collected 23 merged pull requests", "1m ago"),
                step("Grouped breaking changes and fixes", "40s ago"),
                step("Drafting customer highlights", "12s ago"),
            ],
        },
        BoardTask {
            id: "dep-audit",
            title: "Dependency audit",
            description: "Checking 214 packages for known vulnerabilities and outdated majors.",
            agent: "ops",
            status: BoardTaskStatus.Running,
            elapsed: "43s",
            sources: 3,
            tools: 4,
            steps: [
                step("Parsed lockfiles across 4 crates", "40s ago"),
                step("Cross-checking security advisories", "15s ago"),
            ],
        },
        BoardTask {
            id: "metrics-digest",
            title: "Weekly metrics digest",
            description: "Pulled numbers from three dashboards and posted the summary to #metrics.",
            agent: "writer",
            status: BoardTaskStatus.Done,
            elapsed: "4m 12s",
            sources: 3,
            tools: 8,
            steps: [
                step("Queried activation, retention and MRR", "2h ago"),
                step("Computed week-over-week deltas", "2h ago"),
                step("Posted digest to #metrics", "2h ago"),
            ],
        },
        BoardTask {
            id: "onboarding-emails",
            title: "Onboarding emails",
            description: "Rewrote the three welcome emails in the brand voice and scheduled them.",
            agent: "writer",
            status: BoardTaskStatus.Done,
            elapsed: "7m 03s",
            sources: 5,
            tools: 11,
            steps: [
                step("Audited existing welcome drip", "4h ago"),
                step("Rewrote Day 1, Day 3 and Day 7 emails", "4h ago"),
                step("Scheduled send windows", "4h ago"),
            ],
        },
    ]
}

struct BoardEvent {
    kind: AgentInboxBoardEvent,
    index: i64 = -1, // Index into tasks for this frame, including the full Create payload.
    nav: const u8[:] = "",
}
struct AgentInboxBoardScreen {
    id_str: const u8[:] = "agent-inbox-board",
    standalone: bool = false, loading: bool = false, empty: bool = false,
    shell: kui::AppShell = kui::AppShell {id_str:"board-shell",preset:kui::AppShellPreset.Agent,
        active_nav:1,sidebar_width:272.0,panel_width:240.0,side_cards:false},
    workspace: const u8[:] = "Fieldwork", user_name: const u8[:] = "Alex Morgan", email: const u8[:] = "alex@fieldwork.co",
    tasks: BoardTask[..64] = [], agents: BoardAgent[..32] = [],
    view_mode: BoardViewMode = BoardViewMode.Board,
    scope: BoardScope = BoardScope.All,
    agent_filter: i64 = -1, selected: i64 = 0, modal_agent: i64 = 0,
    agent_menu_open: bool = false, modal_open: bool = false, search_open: bool = false,
    search: kui::Field = kui::Field {height:28.0},
    prompt: kui::Field = kui::Field {mode:kui::InputMode.Multi,height:84.0},
    next_created_seq: i64 = 1, epoch: f64 = -1.0, events: BoardEvent[..16] = [],
}
fn new(id: const u8[:] = "agent-inbox-board") -> AgentInboxBoardScreen {
    AgentInboxBoardScreen {id_str:id,tasks:default_board_tasks(),agents:default_board_agents()}
}
fn with_standalone(s: AgentInboxBoardScreen, on: bool) -> AgentInboxBoardScreen { AgentInboxBoardScreen {standalone:on,..s} }
fn with_workspace(s: AgentInboxBoardScreen, name: const u8[:]) -> AgentInboxBoardScreen { AgentInboxBoardScreen {workspace:name,..s} }
fn with_user(s: AgentInboxBoardScreen, name: const u8[:], email: const u8[:]) -> AgentInboxBoardScreen {
    AgentInboxBoardScreen {user_name:name,email:email,..s}
}
fn with_tasks(s: AgentInboxBoardScreen, items: BoardTask[..64]) -> AgentInboxBoardScreen {
    AgentInboxBoardScreen {tasks:items,selected:if items.len == 0 {-1} else {0},..s}
}
fn with_agents(s: AgentInboxBoardScreen, items: BoardAgent[..32]) -> AgentInboxBoardScreen {
    AgentInboxBoardScreen {agents:items,agent_filter:-1,modal_agent:if items.len == 0 {-1} else {0},..s}
}
fn with_view_mode(s: AgentInboxBoardScreen, mode: BoardViewMode) -> AgentInboxBoardScreen { AgentInboxBoardScreen {view_mode:mode,..s} }
fn index_of(s: const AgentInboxBoardScreen&, id: const u8[:]) -> i64 {
    for i in 0..s.tasks.len { if s.tasks[i].task_id() == id { return i; } }
    -1
}
fn with_open_task(s: AgentInboxBoardScreen, id: const u8[:]) -> AgentInboxBoardScreen {
    let idx = if id.len == 0 {-1} else {s.index_of(id)};
    let sh = kui::AppShell {panel_open:idx >= 0,..s.shell};
    AgentInboxBoardScreen {selected:idx,shell:sh,..s}
}
fn with_loading(s: AgentInboxBoardScreen, on: bool) -> AgentInboxBoardScreen { AgentInboxBoardScreen {loading:on,..s} }
fn with_empty(s: AgentInboxBoardScreen, on: bool) -> AgentInboxBoardScreen { AgentInboxBoardScreen {empty:on,..s} }
fn set_loading(s: AgentInboxBoardScreen&, on: bool) { s.loading = on; }
fn set_empty(s: AgentInboxBoardScreen&, on: bool) { s.empty = on; }
fn open_task_id(s: const AgentInboxBoardScreen&) -> const u8[:] {
    if s.selected >= 0 && s.selected < s.tasks.len {s.tasks[s.selected].task_id()} else {""}
}
fn emit(s: AgentInboxBoardScreen&, kind: AgentInboxBoardEvent, idx: i64, name: const u8[:] = "") {
    if s.events.len < 16 { s.events.push(BoardEvent {kind:kind,index:idx,nav:name}); }
}
fn select_task(s: AgentInboxBoardScreen&, i: i64, open_panel: bool) {
    if i < 0 || i >= s.tasks.len { return; }
    s.selected = i;
    if open_panel { s.shell.panel_open = true; }
    s.emit(AgentInboxBoardEvent.Select,i);
}
fn change_status(s: AgentInboxBoardScreen&, op: AgentInboxBoardEvent) {
    if s.selected < 0 || s.selected >= s.tasks.len { return; }
    if s.tasks[s.selected].transition(op) { s.emit(op,s.selected); }
}
fn create_task_from_modal(s: AgentInboxBoardScreen&) -> bool {
    let prompt = trim(s.prompt.value());
    if prompt.len == 0 || s.tasks.len == 64 || s.modal_agent < 0 || s.modal_agent >= s.agents.len { return false; }
    var t = BoardTask {agent:s.agents[s.modal_agent].id,status:BoardTaskStatus.Running,elapsed:"1s",
        sources:1,tools:1,steps:[step("Queued task and reading workspace","now")]};
    t.prompt.append(prompt);
    var end = 0;
    while end < prompt.len && prompt[end] != 10 { end += 1; }
    let first = trim(prompt[..end]);
    var n = 0;
    var pos = 0;
    var stop = 0;
    while pos < first.len && n < 43 {
        let _,next = kui_ui::utf8_next(first,pos);
        pos = next;
        n += 1;
        if n == 41 { stop = pos; }
    }
    if n > 42 { t.caption.append(first[..stop]); t.caption.append("…"); }
    else { t.caption.append(first); }
    // Avoid colliding with IDs supplied by the host.
    while true {
        t.generated.resize(0);
        t.generated.append(str("task-new-",s.next_created_seq));
        s.next_created_seq += 1;
        if s.index_of(t.generated[..]) < 0 { break; }
    }
    s.tasks.push(t);
    var i = s.tasks.len-1;
    while i > 0 { s.tasks[i] = s.tasks[i-1]; i -= 1; }
    s.tasks[0] = t;
    s.empty = false;
    s.modal_open = false;
    s.prompt.set_value("");
    s.emit(AgentInboxBoardEvent.Create,0);
    s.select_task(0,true);
    true
}
fn agent_id(s: const AgentInboxBoardScreen&) -> const u8[:] {
    if s.agent_filter >= 0 && s.agent_filter < s.agents.len {s.agents[s.agent_filter].id} else {""}
}
fn query(s: const AgentInboxBoardScreen&) -> const u8[:] { if s.search_open {s.search.value()} else {""} }
fn move_selection(s: AgentInboxBoardScreen&, delta: i64) {
    let indices = ordered_navigation_ids(s.tasks,s.scope,s.agent_id(),s.query());
    if indices.len == 0 { return; }
    var cursor = 0;
    for i in 0..indices.len { if indices[i] == s.selected { cursor = i; break; } }
    s.select_task(indices[max(0,min(indices.len-1,cursor+delta))],false);
}
fn action(base: u64, name: const u8[:]) -> u64 { kui_ui::eid_child(base,name) }
fn hit(ui: const kui_ui::Ui&, base: u64, name: const u8[:]) -> bool { ui.was_clicked(action(base,name)) }
fn card_id(base: u64, id: const u8[:]) -> u64 { action(action(base,"card"),id) }
fn scope_at(i: i64) -> BoardScope {
    if i == 0 {BoardScope.All} else if i == 1 {BoardScope.NeedsYou} else if i == 2 {BoardScope.Running} else {BoardScope.Done}
}
fn scope_index(s: BoardScope) -> i64 { match s {All => 0, NeedsYou => 1, Running => 2, Done => 3} }
fn modal_width(w: f32) -> f32 { max(1.0,min(468.0,w-40.0)) }
fn editor_id(f: const kui::Field&) -> u64 { action(f.id,"editor") }
fn field_input(f: kui::Field&, ui: kui_ui::Ui&, width: f32) -> bool {
    var ed = kgpui::Editor {..};
    var layout = kgpui::TextLayout {..};
    f.field_edit(ui,ed,layout,max(1.0,width)) == kui::FieldEvent.Submitted
}
fn label(ui: kui_ui::Ui&, text: const u8[:], size: f32, color: kgpui::Hsla, h: f32 = 18.0) -> kui_ui::El {
    kui_ui::text_el(ui,text).text_size(size).line_height(h).h(h).text_color(color).whitespace_nowrap()
}
fn button(ui: kui_ui::Ui&, id: u64, name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).tab_index(0).aria_label(name).focus_ring(p.focus)
        .cursor_pointer().rounded(8.0).hover_bg(p.hover).flex_none().flex_row().items_center().justify_center()
}
fn command(ui: kui_ui::Ui&, id: u64, name: const u8[:], style: kui::ProBtnStyle, icon: kui::ProIcon = kui::ProIcon.Check) -> kui_ui::El {
    let p = kui::pro_palette();
    let primary = style == kui::ProBtnStyle.Primary;
    let ink = if primary {p.on_primary} else if style == kui::ProBtnStyle.Ghost {p.muted} else {p.ink};
    var b = button(ui,id,name).h(28.0).px_pad(9.0).gap(5.0);
    if primary { b = b.bg(p.primary).hover_bg(p.primary.opacity(0.85)); }
    if style == kui::ProBtnStyle.Secondary { b = b.bg(p.card).border_1().border_color(p.line_strong); }
    if icon != kui::ProIcon.Check { b = b.child(kui::pro_icon(ui,icon,13.0,ink)); }
    b.child(label(ui,name,12.5,ink).font_medium())
}
fn open_modal(s: AgentInboxBoardScreen&, ui: kui_ui::Ui&) {
    s.agent_menu_open = false;
    s.modal_open = true;
    ui.set_focus(editor_id(s.prompt),true);
}
fn close_search(s: AgentInboxBoardScreen&, ui: kui_ui::Ui&, base: u64) {
    s.search_open = false;
    s.search.set_value("");
    ui.set_focus(base,true);
}
fn update(s: AgentInboxBoardScreen&, ui: kui_ui::Ui&, base: u64, w: f32) {
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open {
        if ui.key_pressed_named("Escape") {
            s.shell.cmd_open = false;
            s.shell.ws_menu_open = false;
            s.shell.user_menu_open = false;
        }
        return;
    }
    if s.modal_open {
        if ui.key_pressed_named("Escape") || hit(ui,base,"modal-close") || hit(ui,base,"modal-cancel") || hit(ui,base,"modal-scrim") {
            s.modal_open = false;
            ui.set_focus(base,true);
            return;
        }
        for i in 0..s.agents.len {
            if ui.was_clicked(kui_ui::eid_index(base,100+i)) { s.modal_agent = i; }
        }
        var submit = hit(ui,base,"modal-start");
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown && (ev.meta || ev.ctrl) {
                let k = ui.event_key_name(ev);
                if k == "Return" || k == "Enter" { submit = true; }
            }
        }
        if submit {
            if s.create_task_from_modal() { ui.set_focus(base,true); }
            return;
        }
        let _ = s.prompt.field_input(ui,modal_width(w)-64.0);
        return;
    }
    if hit(ui,base,"tool-agents") { s.agent_menu_open = !s.agent_menu_open; return; }
    if s.agent_menu_open {
        for i in 0..s.agents.len+1 {
            if ui.was_clicked(kui_ui::eid_index(base,50+i)) {
                s.agent_filter = i-1;
                s.agent_menu_open = false;
                return;
            }
        }
        if ui.key_pressed_named("Escape") { s.agent_menu_open = false; return; }
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.MouseDown && !ui.bounds_of(action(base,"agent-menu")).contains(kui_ui::point(ev.x,ev.y)) {
                s.agent_menu_open = false;
            }
        }
    }
    if hit(ui,base,"new-task") || hit(ui,base,"empty-new-task") { s.open_modal(ui); return; }
    if hit(ui,base,"clear-search") { s.close_search(ui,base); return; }
    for i in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base,10+i)) { s.scope = scope_at(i); return; }
    }
    if hit(ui,base,"board") { s.view_mode = BoardViewMode.Board; return; }
    if hit(ui,base,"list") { s.view_mode = BoardViewMode.List; return; }
    if !s.loading && !s.empty {
        for i in 0..s.tasks.len {
            if ui.was_clicked(card_id(base,s.tasks[i].task_id())) { s.select_task(i,true); return; }
        }
        if hit(ui,base,"act-approve") { s.change_status(AgentInboxBoardEvent.Approve); return; }
        if hit(ui,base,"act-reject") { s.change_status(AgentInboxBoardEvent.Reject); return; }
        if hit(ui,base,"act-retry") { s.change_status(AgentInboxBoardEvent.Retry); return; }
        if hit(ui,base,"act-open") { s.emit(AgentInboxBoardEvent.Open,s.selected); return; }
    }
    if s.search_open {
        if ui.key_pressed_named("Escape") { s.close_search(ui,base); return; }
        let _ = s.search.field_input(ui,91.0);
        if ui.is_focused(editor_id(s.search)) { return; }
    }
    var committed = false;
    for ev in ui.events { if ev.kind == kui_ui::UiEventKind.TextInput { committed = true; } }
    for ev in ui.events {
        if ev.ctrl || ev.meta || ev.alt { continue; }
        if ev.kind != kui_ui::UiEventKind.KeyDown && ev.kind != kui_ui::UiEventKind.TextInput { continue; }
        let key = ui.event_key_name(ev);
        if committed && ev.kind == kui_ui::UiEventKind.KeyDown && key.len == 1 { continue; }
        let cp = ev.codepoint;
        if key == "n" || key == "N" || cp == 110 || cp == 78 { s.open_modal(ui); return; }
        if key == "/" || cp == 47 { s.search_open = true; ui.set_focus(editor_id(s.search),true); return; }
        if key == "Left" { s.view_mode = BoardViewMode.Board; }
        if key == "Right" { s.view_mode = BoardViewMode.List; }
        if s.loading || s.empty { continue; }
        if key == "j" || key == "J" || cp == 106 || cp == 74 { s.move_selection(1); }
        if key == "k" || key == "K" || cp == 107 || cp == 75 { s.move_selection(-1); }
        if key == "Return" || key == "Enter" { s.select_task(s.selected,true); }
        if key == "a" || key == "A" || cp == 97 || cp == 65 { s.change_status(AgentInboxBoardEvent.Approve); }
        if key == "x" || key == "X" || cp == 120 || cp == 88 { s.change_status(AgentInboxBoardEvent.Reject); }
        if key == "r" || key == "R" || cp == 114 || cp == 82 { s.change_status(AgentInboxBoardEvent.Retry); }
    }
}
fn agent_info(s: const AgentInboxBoardScreen&, id: const u8[:]) -> const u8[:],kgpui::Hsla {
    for a in s.agents { if a.id == id { return a.name,kui_ui::rgb(a.color_rgb); } }
    return id,kui::pro_palette().blue;
}
fn render_bare_mark(ui: kui_ui::Ui&, seed: const u8[:], tone: kgpui::Hsla, busy: bool, ms: f32) -> kui_ui::El {
    let cells = kui::agent_pixel_cells(seed);
    var grid = kui_ui::div(ui).size(16.0).flex_none().flex_col().items_center().justify_center().gap(1.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let i = r*3+c;
            let wave = if busy && !ui.reduced_motion {0.60+0.40*cos((ms+kui::AGENT_WAVE_MS[i])*TAU/1200.0)} else {1.0};
            let opacity = if cells[i] {wave} else if busy && !ui.reduced_motion {wave*0.16} else {0.0};
            row = row.child(kui_ui::div(ui).size(3.0).rounded(0.75).bg(tone.opacity(opacity)));
        }
        grid = grid.child(row);
    }
    grid
}
fn glyph(ui: kui_ui::Ui&, st: BoardTaskStatus, ms: f32, spin: bool = true) -> kui_ui::El {
    let p = kui::pro_palette();
    if st == BoardTaskStatus.Running && spin && !ui.reduced_motion {
        var dl = kui_ui::DrawList {..};
        var pb = kui_ui::PathBuilder {..};
        pb.add_arc(6.5,6.5,4.8,0.0,TAU,24);
        pb.stroke_into(dl,1.5,p.blue.opacity(0.25));
        pb.reset();
        let rot = ms/900.0*TAU;
        pb.add_arc(6.5,6.5,4.8,rot-TAU*0.25,rot,8);
        pb.stroke_into(dl,1.6,p.blue);
        return kui_ui::canvas_el(ui,13.0,13.0,dl.vertices).flex_none();
    }
    match st {
        Waiting => kui_ui::svg_el(ui, SVG_STATE_WAITING, 13.0, 14.0, p.amber),
        Failed => kui_ui::svg_el(ui, SVG_STATE_FAILED, 13.0, 14.0, p.red),
        Running => kui_ui::svg_el(ui, SVG_STATE_RUNNING, 13.0, 14.0, p.blue),
        Done => kui_ui::svg_el(ui, SVG_STATE_DONE, 13.0, 14.0, p.green),
        Stopped => kui_ui::svg_el(ui, SVG_STATE_STOPPED, 13.0, 14.0, p.faint),
    }
}

fn render_card_counts(ui: kui_ui::Ui&, sources: i64, tools: i64, p: kui::ProPalette) -> kui_ui::El {
    kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(2.5)
                .child(kui::pro_icon(ui, kui::ProIcon.Search, 11.0, p.faint))
                .child(kui_ui::text_el(ui, str(sources)).text_size(11.0).text_color(p.faint))
        )
        .child(kui_ui::div(ui).w(1.0).h(9.0).bg(p.line_strong))
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(2.5)
                .child(kui_ui::svg_el(ui, SVG_WRENCH, 11.0, 24.0, p.faint))
                .child(kui_ui::text_el(ui, str(tools)).text_size(11.0).text_color(p.faint))
        )
}

fn state_label(ui: kui_ui::Ui&, t: const BoardTask&, inspector: bool = false) -> const u8[:] {
    if inspector {
        return match t.status {
            Waiting => kui::tr(ui,"Waiting for you","等待你确认"),
            Running => kui::tr(ui,"Running","运行中"),
            Failed => kui::tr(ui,"Failed","执行失败"),
            Stopped => kui::tr(ui,"Stopped","已停止"),
            Done => kui::tr(ui,"Done","已完成"),
        };
    }
    if t.status == BoardTaskStatus.Failed { return kui::tr(ui,"Failed","失败"); }
    if t.status == BoardTaskStatus.Stopped { return kui::tr(ui,"Stopped","已停止"); }
    t.elapsed
}
fn editor_box(f: kui::Field&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var ed = kgpui::Editor {..};
    var layout = kgpui::TextLayout {..};
    kui::restore_buffer(f.editor,ed);
    let multi = f.mode == kui::InputMode.Multi;
    let width = max(1.0,w-(if multi {22.0} else {59.0}));
    kui::field_shape(layout,ed,multi,width,false);
    f.editor.focused = ui.is_focused(editor_id(f));
    var field = kui_ui::div(ui).id_u64(action(f.id,"shell")).w(w).h(f.height).flex_none()
        .cursor_text().flex_row().items_center().rounded(8.0).border_1().border_color(p.line_strong).bg(p.card);
    if multi { field = field.p(10.0); }
    else { field = field.px_pad(8.0).gap(5.0).child(kui::pro_icon(ui,kui::ProIcon.Search,12.5,p.faint).flex_none()); }
    field = field.child(f.field_text(ui,ed,layout,width,ui.reduced_motion));
    if !multi {
        field = field.child(button(ui,action(base,"clear-search"),kui::tr(ui,"Clear search","清除搜索"))
            .size(16.0).child(kui::pro_icon(ui,kui::ProIcon.Close,10.0,p.faint)));
    }
    field
}
fn toolbar(s: AgentInboxBoardScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let compact = w < 520.0;
    let mobile = !s.standalone && ui.viewport_w < 680.0;
    let pad_l: f32 = if mobile {44.0} else {14.0};
    let pad_r: f32 = if !s.standalone && !s.shell.panel_open && ui.viewport_w >= 860.0 {48.0} else {12.0};
    let free = max(1.0,w-pad_l-pad_r);
    let tiny = free < 350.0;
    let id = action(base,"scopes");
    let current = scope_index(s.scope);
    let names: const u8[:][4] = [kui::tr(ui,"All tasks","全部任务"),kui::tr(ui,"Needs you","待你处理"),
        kui::tr(ui,"Running","运行中"),kui::tr(ui,"Done","已完成")];
    var scopes = kui_ui::div(ui).id_u64(id).relative().flex_row().flex_wrap().max_w(free).gap(if tiny {2.0} else {4.0})
        .child(kui::pro_pill_indicator(ui,id,kui_ui::eid_index(base,10+current),8.0,p.chip,p.line.opacity(0.0),false));
    for i in 0..4 {
        let count = filter_board_tasks(s.tasks,scope_at(i),s.agent_id(),s.query()).len;
        var btn = button(ui,kui_ui::eid_index(base,10+i),names[i]).role(kgpui::Role.Tab).selected(i == current)
            .h(28.0).px_pad(if tiny {4.0} else if compact {7.0} else {10.0}).gap(if tiny {3.0} else if compact {4.0} else {6.0})
            .child(label(ui,names[i],if tiny {11.5} else if compact {12.5} else {13.0},if i == current {p.ink} else {p.muted}).font_medium());
        if !s.empty && !s.loading { btn = btn.child(label(ui,str(count),if compact {11.5} else {12.0},p.faint)); }
        scopes = scopes.child(btn);
    }
    var tools = kui_ui::div(ui).max_w(free).flex_row().flex_wrap().items_center().gap(4.0);
    if s.search_open { tools = tools.child(s.search.editor_box(ui,base,min(free,150.0))); }
    let filtered = s.agent_filter >= 0;
    let tone = if filtered || s.agent_menu_open {p.ink} else {p.muted};
    var funnel = button(ui,action(base,"tool-agents"),kui::tr(ui,"Filter by agent","按智能体筛选")).expanded(s.agent_menu_open)
        .h(28.0).px_pad(if compact {7.0} else {10.0}).gap(6.0).child(kui_ui::svg_el(ui,SVG_FUNNEL,14.0,24.0,tone));
    if !compact { funnel = funnel.child(label(ui,kui::tr(ui,"Agents","智能体"),13.0,tone)); }
    if filtered { funnel = funnel.child(label(ui,"1",11.0,p.blue,16.0).px_pad(4.0).rounded(4.0).bg(p.blue.opacity(0.12))); }
    if s.agent_menu_open { funnel = funnel.bg(p.hover); }
    let board = s.view_mode == BoardViewMode.Board;
    let group = action(base,"views");
    var views = kui_ui::div(ui).id_u64(group).relative().flex_row().items_center().gap(2.0)
        .child(kui::pro_pill_indicator(ui,group,action(base,if board {"board"} else {"list"}),8.0,p.chip,p.line.opacity(0.0),false));
    for i in 0..2 {
        let fg = if board == (i == 0) {p.ink} else {p.muted};
        let name = if i == 0 {kui::tr(ui,"Board view","看板视图")} else {kui::tr(ui,"List view","列表视图")};
        let ic = if i == 0 {kui_ui::svg_el(ui,SVG_BOARD_COLS,15.0,24.0,fg)} else {kui::pro_icon(ui,kui::ProIcon.List,15.0,fg)};
        views = views.child(button(ui,action(base,if i == 0 {"board"} else {"list"}),name).size(28.0)
            .role(kgpui::Role.RadioButton).checked(board == (i == 0)).child(ic));
    }
    let new_label = kui::tr(ui,"New task","新建任务");
    var add = button(ui,action(base,"new-task"),new_label).h(28.0).bg(p.primary).hover_bg(p.primary.opacity(0.85)).gap(6.0)
        .child(kui::pro_icon(ui,kui::ProIcon.Plus,14.0,p.on_primary));
    if compact { add = add.w(28.0); }
    else { add = add.pl(10.0).pr(12.0).child(label(ui,new_label,13.0,p.on_primary).font_medium()); }
    tools = tools.child(funnel).child(views).child(add);
    kui_ui::div(ui).min_h(48.0).w_full().pl(pad_l).pr(pad_r).py_pad(10.0).flex_none()
        .flex_row().flex_wrap().items_center().justify_between().gap(10.0).child(scopes).child(tools)
}
fn task_view(s: const AgentInboxBoardScreen&, ui: kui_ui::Ui&, base: u64, i: i64, w: f32, compact: bool, stack: bool, ms: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let t .= s.tasks[i];
    let open = i == s.selected;
    let name,color = s.agent_info(t.agent);
    let mark = render_bare_mark(ui,t.agent,color,t.status == BoardTaskStatus.Running,ms);
    let icon = glyph(ui,t.status,ms);
    let state = state_label(ui,t);
    let counts = render_card_counts(ui,t.sources,t.tools,p);
    let list = s.view_mode == BoardViewMode.List;
    var face = kui_ui::div(ui).id_u64(card_id(base,t.task_id())).role(kgpui::Role.Button).tab_index(0)
        .aria_label(str(t.task_title()," – ",name)).selected(open).cursor_pointer().focus_ring(p.focus)
        .w_full().min_w_0().flex_none().rounded(8.0).overflow_hidden();
    let title = label(ui,t.task_title(),if !list && compact {12.5} else {13.0},p.ink,19.0).font_medium().min_w_0().truncate();
    if list {
        face = face.h(42.0).px_pad(12.0).flex_row().items_center().gap(12.0)
            .bg(if open {p.chip} else {kgpui::transparent_black()}).hover_bg(if open {p.chip} else {p.hover})
            .child(mark.flex_none());
        if stack { face = face.child(title.flex_1()); }
        else {
            face = face.child(title.max_w(210.0)).child(label(ui,t.task_description(),12.5,p.muted).min_w_0().flex_1().truncate());
        }
        return face.child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
            .child(icon).child(label(ui,state,12.5,p.text))).child(counts);
    }
    let x: f32 = if compact {10.0} else {14.0};
    let indent: f32 = if compact {0.0} else {24.0};
    let inner = max(1.0,w-2.0-2.0*x-indent);
    let desc = kui_ui::div(ui).ml(indent).h(36.0).w(inner).overflow_hidden()
        .child(kui_ui::paragraph_el(ui,t.task_description(),inner,12.0,18.0,p.muted));
    face.bg(p.card).hover_bg(p.chip).border_1().border_color(if open {p.line_strong} else {p.line})
        .pt(if compact {10.0} else {12.0}).pb(if compact {9.0} else {10.0}).px_pad(x).flex_col().gap(5.0)
        .child(kui_ui::div(ui).w_full().h(20.0).flex_row().items_center().gap(if compact {6.0} else {8.0})
            .child(mark).child(title.flex_1()))
        .child(desc)
        .child(kui_ui::div(ui).w(inner).ml(indent).mt(2.0).h(20.0).flex_row().items_center().justify_between().gap(6.0)
            .child(kui_ui::div(ui).min_w_0().flex_row().items_center().gap(5.0).child(icon.flex_none())
                .child(label(ui,state,12.0,p.text).min_w_0().truncate()))
            .child(counts))
}
fn sample_bar(ui: kui_ui::Ui&, width: f32, h: f32, ms: f32, offset: f32 = 0.0) -> kui_ui::El {
    let alpha: f32 = if ui.reduced_motion {0.55} else {0.55+0.3*cos((ms/1100.0+offset)*TAU)};
    kui::pro_skeleton_bar(ui,max(1.0,width),h).flex_none().bg(kui::pro_palette().chip_hover.opacity(alpha))
}
fn loading_task(ui: kui_ui::Ui&, list: bool, w: f32, ms: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    if list {
        return kui_ui::div(ui).h(42.0).w_full().px_pad(12.0).flex_row().items_center().gap(12.0)
            .child(sample_bar(ui,14.0,14.0,ms)).child(sample_bar(ui,min(150.0,w*0.38),12.0,ms))
            .child(kui_ui::div(ui).flex_1().overflow_hidden().child(sample_bar(ui,180.0,11.0,ms)))
            .child(sample_bar(ui,80.0,11.0,ms));
    }
    kui_ui::div(ui).w_full().flex_col().gap(8.0).pt(10.0).pb(9.0).px_pad(10.0).rounded(8.0).bg(p.card).border_1().border_color(p.line)
        .child(sample_bar(ui,min(132.0,w-24.0),14.0,ms))
        .child(sample_bar(ui,w-24.0,12.0,ms,0.1)).child(sample_bar(ui,w*0.6,12.0,ms,0.2))
        .child(sample_bar(ui,52.0,11.0,ms,0.3))
}
fn task_groups(s: const AgentInboxBoardScreen&, ui: kui_ui::Ui&, base: u64, w: f32, ms: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let list = s.view_mode == BoardViewMode.List;
    let stack = w < 400.0;
    let compact = w < 620.0;
    let single = s.scope != BoardScope.All;
    let bg = if p.dark {kgpui::white().opacity(0.03)} else {kui_ui::rgb(0).opacity(0.022)};
    let gutter: f32 = if list || !compact {12.0} else {8.0};
    let gap: f32 = if list {14.0} else if compact {6.0} else {10.0};
    let available = max(1.0,w-2.0*gutter);
    let col_w = if list || stack {available} else if single {min(460.0,available)} else {min(320.0,(available-2.0*gap)/3.0)};
    let card_w = if list {col_w} else {col_w-8.0};
    var scroller = kui_ui::div(ui).id_u64(action(base,if list {"list-scroll"} else {"board-scroll"}))
        .w_full().min_h_0().flex_1().overflow_y_scroll().px_pad(gutter).pt(if list {0.0} else {2.0}).pb(16.0).gap(gap);
    scroller = if list || stack {scroller.flex_col()} else {scroller.flex_row().items_start()};
    let groups: BoardColumn[3] = [BoardColumn.NeedsYou,BoardColumn.Running,BoardColumn.Done];
    let states: BoardTaskStatus[3] = [BoardTaskStatus.Waiting,BoardTaskStatus.Running,BoardTaskStatus.Done];
    let names: const u8[:][3] = [
        kui::tr(ui,if list {"Needs you"} else {"NEEDS YOU"},"待你处理"),
        kui::tr(ui,if list {"Running"} else {"RUNNING"},"运行中"),
        kui::tr(ui,if list {"Done"} else {"DONE"},"已完成")];
    for g in 0..3 {
        if !groups[g].matches_scope(s.scope) { continue; }
        let rows = filter_board_tasks(s.tasks,scope_at(g+1),s.agent_id(),s.query());
        var h = kui_ui::div(ui).w_full().h(34.0).flex_none().flex_row().items_center();
        let mark = glyph(ui,states[g],ms,false);
        let name = label(ui,names[g],if list {12.5} else {10.5},p.muted).font_medium().truncate();
        if list { h = h.px_pad(12.0).gap(8.0).rounded(8.0).bg(bg).child(mark).child(name); }
        else {
            h = h.px_pad(if compact {4.0} else {6.0}).gap(4.0).justify_between()
                .child(kui_ui::div(ui).w(18.0).flex_none().child(mark))
                .child(if stack {name.flex_1()} else {name.flex_1().min_w_0().text_center()});
        }
        let row_count = str(rows.len);
        h = h.child(kui_ui::div(ui).min_w(18.0).h(18.0).px_pad(4.5).bg(p.chip).rounded(6.0).flex_none().items_center().justify_center()
            .child(label(ui,if s.loading && !list {"–"} else {row_count[..]},if list {11.5} else {11.0},p.muted)));
        var group = kui_ui::div(ui).id_u64(kui_ui::eid_index(base,20+g)).w(col_w).min_w_0().flex_none().flex_col();
        if list { group = group.gap(4.0); }
        else { group = group.p(4.0).pb(6.0).rounded(8.0).bg(bg); }
        var cards = kui_ui::div(ui).w_full().flex_col().gap(if list {2.0} else {6.0});
        if s.loading {
            for i in 0..2 { cards = cards.child(loading_task(ui,list,card_w,ms+i*80.0)); }
        } else if rows.len == 0 {
            cards = cards.child(kui_ui::div(ui).px_pad(if list {12.0} else {8.0}).py_pad(6.0)
                .child(label(ui,kui::tr(ui,"No tasks","暂无任务"),12.5,p.faint)));
        } else {
            for i in rows { cards = cards.child(s.task_view(ui,base,i,card_w,compact,stack,ms)); }
        }
        scroller = scroller.child(group.child(h).child(cards));
    }
    scroller
}
fn agent_popover(s: const AgentInboxBoardScreen&, ui: kui_ui::Ui&, base: u64, w: f32, ms: f32, t: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var pop = kui_ui::div(ui).id_u64(action(base,"agent-menu")).absolute().z_index(4).top(44.0-6.0*(1.0-t))
        .right(max(4.0,min(86.0,w-212.0))).w(min(w-8.0,208.0)).max_h(max(80.0,ui.viewport_h-84.0))
        .overflow_y_scroll().p(4.0).rounded(8.0).border_1().border_color(p.line_strong).shadow_lg().bg(p.card)
        .opacity(t).flex_col().gap(1.0)
        .child(kui_ui::div(ui).px_pad(10.0).pt(5.0).pb(3.0).child(label(ui,kui::tr(ui,"Filter by agent","按智能体筛选"),11.5,p.faint)));
    for i in 0..s.agents.len+1 {
        let selected = i-1 == s.agent_filter;
        let name = if i == 0 {kui::tr(ui,"All agents","全部智能体")} else {s.agents[i-1].name};
        var row = button(ui,kui_ui::eid_index(base,50+i),name).w_full().h(32.0).px_pad(10.0).gap(8.0).justify_start().selected(selected);
        if i > 0 {
            let a = s.agents[i-1];
            row = row.child(render_bare_mark(ui,a.id,kui_ui::rgb(a.color_rgb),false,ms));
        }
        row = row.child(label(ui,name,13.0,p.ink).flex_1().min_w_0().truncate());
        if selected { row = row.child(kui::pro_icon(ui,kui::ProIcon.Check,13.0,p.ink)); }
        pop = pop.child(row);
        if i == 0 { pop = pop.child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line)); }
    }
    pop
}
fn dialog(s: AgentInboxBoardScreen&, ui: kui_ui::Ui&, base: u64, w: f32, ms: f32, t: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let width = modal_width(w);
    let inner = max(1.0,width-42.0);
    let pid = action(base,"agent-pills");
    var pills = kui_ui::div(ui).id_u64(pid).relative().w_full().flex_row().flex_wrap().gap(6.0);
    if s.modal_agent >= 0 {
        pills = pills.child(kui::pro_pill_indicator(ui,pid,kui_ui::eid_index(base,100+s.modal_agent),8.0,p.chip,p.line_strong,false));
    }
    for i in 0..s.agents.len {
        let a = s.agents[i];
        let on = i == s.modal_agent;
        pills = pills.child(button(ui,kui_ui::eid_index(base,100+i),a.name).role(kgpui::Role.RadioButton).checked(on)
            .max_w(inner).h(30.0).pl(8.0).pr(10.0).gap(6.0)
            .child(render_bare_mark(ui,a.id,kui_ui::rgb(a.color_rgb),false,ms))
            .child(label(ui,a.name,13.0,if on {p.ink} else {p.text}).min_w_0().truncate()));
    }
    let disabled = trim(s.prompt.value()).len == 0 || s.modal_agent < 0 || s.tasks.len >= 64;
    let title = kui::tr(ui,"New task","新建后台任务");
    let sub = kui::tr(ui,"Hand a background job to an agent – press ⌘Enter to start","将后台任务交给智能体执行——按 ⌘Enter 立即启动");
    let header = kui_ui::div(ui).w_full().pt(16.0).pl(20.0).pr(12.0).pb(4.0).gap(8.0).flex_row().items_start().justify_between()
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
            .child(label(ui,title,15.0,p.ink,22.0).font_medium())
            .child(kui_ui::paragraph_el(ui,sub,max(1.0,width-70.0),12.5,17.5,p.muted)))
        .child(button(ui,action(base,"modal-close"),kui::tr(ui,"Close","关闭")).size(28.0).child(kui::pro_icon(ui,kui::ProIcon.Close,15.0,p.muted)));
    let info = if s.tasks.len >= 64 {kui::tr(ui,"Task limit reached","任务已达上限")}
        else if s.agents.len == 0 {kui::tr(ui,"No agents available","暂无可用智能体")} else {kui::tr(ui,"Agent","执行智能体")};
    let body = kui_ui::div(ui).w_full().px_pad(20.0).py_pad(16.0).flex_col().gap(16.0)
        .child(kui_ui::div(ui).w_full().flex_col().gap(6.0)
            .child(label(ui,kui::tr(ui,"What should it do?","任务说明"),12.0,p.muted))
            .child(s.prompt.editor_box(ui,base,inner)))
        .child(kui_ui::div(ui).w_full().flex_col().gap(6.0).child(label(ui,info,12.0,p.muted)).child(pills));
    let footer = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(12.0).border_t_1().border_color(p.line)
        .flex_row().items_center().justify_end().gap(8.0)
        .child(command(ui,action(base,"modal-cancel"),kui::tr(ui,"Cancel","取消"),kui::ProBtnStyle.Ghost).h(32.0).px_pad(13.0))
        .child(command(ui,action(base,"modal-start"),kui::tr(ui,"Start task","启动任务"),kui::ProBtnStyle.Primary)
            .h(32.0).px_pad(13.0).disabled(disabled).opacity(if disabled {0.4} else {1.0}));
    let card = kui_ui::div(ui).id_u64(action(base,"dialog")).w(width).relative().top(8.0*(1.0-t)).opacity(t)
        .max_h(max(110.0,ui.viewport_h-74.0)).overflow_y_scroll().bg(p.card).rounded(8.0).border_1().border_color(p.line_strong)
        .shadow_lg().flex_col().child(header.flex_none()).child(body.flex_none()).child(footer.flex_none());
    kui_ui::div(ui).id_u64(action(base,"modal-scrim")).role(kgpui::Role.Dialog).aria_label(title).absolute().inset_0()
        .z_index(6).bg(kui_ui::hsla(0.0,0.0,0.0,(if p.dark {0.42} else {0.16})*t))
        .items_center().justify_center().child(card)
}
fn prop(ui: kui_ui::Ui&, title: const u8[:], value: kui_ui::El) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).w_full().min_h(22.0).flex_row().items_center().gap(6.0)
        .child(label(ui,title,12.5,p.muted).w(62.0).flex_none()).child(value.flex_1().min_w_0())
}
fn inspector(s: const AgentInboxBoardScreen&, ui: kui_ui::Ui&, base: u64, ms: f32) -> kui_ui::El,const u8[:] {
    let p = kui::pro_palette();
    let w = s.shell.panel_width-38.0;
    var body = kui_ui::div(ui).w_full().p(12.0).pb(20.0).flex_col().gap(18.0);
    let fallback = kui::tr(ui,"Task","任务");
    if s.loading {
        for i in 0..8 { body = body.child(sample_bar(ui,if i%2==0 {w*0.72} else {w},14.0,ms+i*120.0)); }
        return body,fallback;
    }
    if s.selected < 0 || s.selected >= s.tasks.len || s.empty {
        return body.child(kui_ui::paragraph_el(ui,kui::tr(ui,"Select a task card to inspect its steps","选择任意任务卡片以查看执行详情"),w,13.0,20.0,p.muted)),fallback;
    }
    let t .= s.tasks[s.selected];
    let name,color = s.agent_info(t.agent);
    let running = t.status == BoardTaskStatus.Running;
    let stopped = t.status == BoardTaskStatus.Stopped;
    let failed = t.status == BoardTaskStatus.Failed;
    var actions = kui_ui::div(ui).w_full().mt(6.0).flex_row().flex_wrap().gap(8.0);
    if t.status == BoardTaskStatus.Waiting {
        actions = actions.child(command(ui,action(base,"act-approve"),kui::tr(ui,"Approve","批准"),kui::ProBtnStyle.Primary))
            .child(command(ui,action(base,"act-reject"),kui::tr(ui,"Reject","拒绝"),kui::ProBtnStyle.Secondary));
    } else {
        if failed || stopped {
            actions = actions.child(command(ui,action(base,"act-retry"),kui::tr(ui,"Retry",if failed {"重试"} else {"重新运行"}),
                if failed {kui::ProBtnStyle.Primary} else {kui::ProBtnStyle.Secondary},kui::ProIcon.Refresh));
        }
        actions = actions.child(command(ui,action(base,"act-open"),kui::tr(ui,"Open","打开"),
            if stopped {kui::ProBtnStyle.Ghost} else {kui::ProBtnStyle.Secondary},kui::ProIcon.ExternalArrow));
    }
    body = body.child(kui_ui::div(ui).w_full().flex_col().gap(8.0)
        .child(kui_ui::paragraph_el(ui,t.task_title(),w,15.0,22.0,p.ink,kui_ui::FontWeight.Medium))
        .child(kui_ui::paragraph_el(ui,t.task_description(),w,13.0,20.0,p.text)).child(actions));
    var status = kui_ui::div(ui).flex_row().items_center().gap(7.0)
        .child(glyph(ui,t.status,ms).flex_none()).child(label(ui,state_label(ui,t,true),13.0,p.ink).min_w_0().truncate());
    if !failed && !stopped { status = status.child(label(ui,t.elapsed,13.0,p.faint).flex_none()); }
    let agent = kui_ui::div(ui).flex_row().items_center().gap(7.0)
        .child(render_bare_mark(ui,t.agent,color,running,ms)).child(label(ui,name,13.0,p.ink).truncate());
    body = body.child(kui_ui::div(ui).w_full().flex_col().gap(9.0)
        .child(prop(ui,kui::tr(ui,"Status","状态"),status))
        .child(prop(ui,kui::tr(ui,"Agent","智能体"),agent))
        .child(prop(ui,kui::tr(ui,"Sources","读取来源"),kui_ui::div(ui).flex_row().items_center().gap(7.0)
            .child(kui::pro_icon(ui,kui::ProIcon.Search,13.0,p.faint)).child(label(ui,str(t.sources,kui::tr(ui," read"," 条")),13.0,p.ink))))
        .child(prop(ui,kui::tr(ui,"Tools","工具调用"),kui_ui::div(ui).flex_row().items_center().gap(7.0)
            .child(kui_ui::svg_el(ui,SVG_WRENCH,13.0,24.0,p.faint)).child(label(ui,str(t.tools,kui::tr(ui," calls"," 次")),13.0,p.ink)))));
    var steps = kui_ui::div(ui).w_full().rounded(8.0).bg(p.chip).p(12.0).px_pad(14.0).flex_col().gap(10.0);
    for i in 0..t.steps.len {
        let step = t.steps[i];
        let last = i+1 == t.steps.len;
        let tm = kui_ui::measure_text_width(step.time,12.5,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Regular);
        var row = kui_ui::div(ui).relative().w_full().flex_row().items_start().justify_between().gap(10.0)
            .child(kui_ui::div(ui).size(5.0).rounded_full().flex_none().mt(7.0).bg(if last {p.ink} else {p.faint}))
            .child(kui_ui::paragraph_el(ui,step.label,max(1.0,w-53.0-tm),13.0,19.0,p.text))
            .child(label(ui,step.time,12.5,p.faint,19.0).flex_none());
        if !last { row = row.child(kui_ui::div(ui).absolute().left(2.0).top(14.0).bottom(-14.0).w(1.0).bg(p.line_strong)); }
        steps = steps.child(row);
    }
    body = body.child(kui_ui::div(ui).w_full().flex_col().gap(10.0)
        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0)
            .child(label(ui,kui::tr(ui,"What it did","执行轨迹"),12.0,p.muted).font_medium()).child(label(ui,str(t.steps.len),12.0,p.faint)))
        .child(steps));
    return body,t.task_title();
}
fn render(s: AgentInboxBoardScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell = action(base,"shell");
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    if s.epoch < 0.0 { s.epoch = now; }
    let ms = ((now-s.epoch)*1000.0) as f32;
    s.events.resize(0);
    s.search.id = action(base,"search");
    s.search.label = kui::tr(ui,"Filter tasks…","筛选任务…");
    s.search.placeholder = s.search.label;
    s.prompt.id = action(base,"prompt");
    s.prompt.label = kui::tr(ui,"What should it do?","任务说明");
    s.prompt.placeholder = kui::tr(ui,"Describe what the agent should do…","描述希望智能体执行的后台任务…");
    let side = if s.standalone {0.0} else {s.shell.page_sidebar_width(ui,shell)};
    let inspector_w = if s.standalone {0.0} else {s.shell.page_panel_width(ui,shell)};
    let inset: f32 = if side == 0.0 {18.0} else if s.shell.panel_open && ui.viewport_w >= 860.0 {6.0} else {10.0};
    let w = if s.standalone {ui.viewport_w} else {max(1.0,ui.viewport_w-side-inspector_w-inset)};
    let old_panel = s.shell.panel_open;
    s.update(ui,base,w);
    if old_panel != s.shell.panel_open { ui.request_animation_frame(); }
    if !ui.reduced_motion && (s.loading || (!s.empty && filter_board_tasks(s.tasks,BoardScope.Running,"","").len > 0)) {
        ui.request_animation_frame();
    }
    let bar = s.toolbar(ui,base,w);
    var content = kui_ui::div(ui);
    if s.empty && !s.loading {
        let title = kui::tr(ui,"No background tasks yet","暂无后台任务");
        let desc = kui::tr(ui,"Hand work to an agent – running tasks, approvals and finished runs will organize themselves here.","将工作交给智能体执行——运行中、待审批与已完成的任务会自动归类在看板上。");
        content = content.w_full().flex_1().min_h_0().flex_col().items_center().justify_center().px_pad(12.0).pb(12.0)
            .child(kui::pro_empty_state(ui,kui::ProIcon.Inbox,title,desc))
            .child(command(ui,action(base,"empty-new-task"),kui::tr(ui,"New task","新建任务"),kui::ProBtnStyle.Primary,kui::ProIcon.Plus));
    } else { content = s.task_groups(ui,base,w,ms); }
    if !s.loading {
        let key = scope_index(s.scope)+4*(s.agent_filter+1)+(if s.view_mode == BoardViewMode.List {256} else {0})+(if s.empty {512} else {0});
        content = kui::pro_view_transition(ui,action(base,"board-vtx"),key,content).flex_1().min_h_0();
    }
    var page = kui_ui::div(ui).id_u64(base).role(kgpui::Role.Group).tab_index(0).relative().size_full().min_h_0().min_w_0()
        .overflow_hidden().flex_col().bg(p.panel).child(bar).child(content);
    let menu = kui::pro_phase(ui,action(base,"agent-menu-pres"),s.agent_menu_open,0.18,0.14);
    let modal = kui::pro_phase(ui,action(base,"new-task-pres"),s.modal_open,0.22,0.16);
    if s.agent_menu_open || menu > 0.002 { page = page.child(s.agent_popover(ui,base,w,ms,menu)); }
    if s.modal_open || modal > 0.002 { page = page.child(s.dialog(ui,base,w,ms,modal)); }
    if s.standalone { return page; }
    var panel = kui_ui::div(ui);
    if inspector_w > 1.0 {
        let body,title = s.inspector(ui,base,ms);
        panel = s.shell.inspector_panel(ui,shell,title,kui::ProIcon.Inbox,body);
    }
    let n = filter_board_tasks(s.tasks,BoardScope.NeedsYou,"","").len;
    let count = str(n);
    let items: kui::ShellNavItem[10] = [
        kui::ShellNavItem {id:"thread",label:kui::tr(ui,"Thread","会话"),icon:kui::ProIcon.Thread},
        kui::ShellNavItem {id:"inbox",label:kui::tr(ui,"Inbox","收件箱"),icon:kui::ProIcon.Inbox,badge:if n == 0 || s.empty {""} else {count[..]}},
        kui::ShellNavItem {id:"tasks",label:kui::tr(ui,"Tasks","任务"),icon:kui::ProIcon.Tasks},
        kui::ShellNavItem {id:"memory",label:kui::tr(ui,"Memory","记忆"),icon:kui::ProIcon.Memory},
        kui::ShellNavItem {id:"skills",label:kui::tr(ui,"Skills","技能"),icon:kui::ProIcon.Sparkles},
        kui::ShellNavItem {id:"schedules",label:kui::tr(ui,"Schedules","定时计划"),icon:kui::ProIcon.Calendar},
        kui::ShellNavItem {id:"activity",label:kui::tr(ui,"Activity","活动记录"),icon:kui::ProIcon.Activity},
        kui::ShellNavItem {id:"usage",label:kui::tr(ui,"Usage","用量统计"),icon:kui::ProIcon.UsageChart},
        kui::ShellNavItem {id:"permissions",label:kui::tr(ui,"Permissions","权限策略"),icon:kui::ProIcon.Shield},
        kui::ShellNavItem {id:"settings",label:kui::tr(ui,"Settings","设置"),icon:kui::ProIcon.Settings},
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup {heading:"",start_idx:0,count:5},
        kui::ShellNavGroup {heading:kui::tr(ui,"Workspace","工作区"),start_idx:5,count:5},
    ];
    let prev = s.shell.active_nav;
    let root = s.shell.app_shell_page(ui,page,true,shell,s.workspace,s.user_name,s.email,items,groups,panel.idx,inspector_w);
    let nav = s.shell.active_nav;
    if nav != prev || ui.was_clicked(kui_ui::eid_index(shell,100+nav)) {
        let names: const u8[:][10] = ["Thread","Inbox","Tasks","Memory","Skills","Schedules","Activity","Usage","Permissions","Settings"];
        if nav >= 0 && nav < names.len { s.emit(AgentInboxBoardEvent.Navigate,-1,names[nav]); }
    }
    root
}
var previews: AgentInboxBoardScreen[24] = [AgentInboxBoardScreen {};24];
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-inbox-board:preview") { s = new(); }
    s.render(ui)
}
