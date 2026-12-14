// AgentActivity — Chronological agent activity feed with day groups, permission provenance,
// and reversible step Undo inside AppShell.
// Source-to-source pure-K port of KUI registry/src/components/agent_activity.rs.

namespace kui_agent_activity;

import std;
import math;
import kgpui;
import engine.text;
import engine.geom;
import engine.motion;
import primitives.field;
import primitives.family;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

enum ActivityActor {
    Auto,
    Approved,
}

enum ActivityFilter {
    All,
    Auto,
    Approved,
    Undone,
}

struct ActivityApp { id: const u8[:], name: const u8[:], account: const u8[:] = "" }
struct ActivityDetail { label: const u8[:], value: const u8[:] }
struct ActivityUndoSpec { how: const u8[:], until: const u8[:] }
struct ActivityItem {
    id: const u8[:], day: const u8[:], time: const u8[:], app: const u8[:], text: const u8[:],
    by: ActivityActor,
    relative_time: const u8[:] = "", task: const u8[:] = "", rule: const u8[:] = "",
    approved_at: const u8[:] = "", cost: const u8[:] = "",
    details: ActivityDetail[..16] = [], preview: const u8[:] = "",
    reversible: bool = false, undo: ActivityUndoSpec = ActivityUndoSpec {how:"",until:""},
    final_reason: const u8[:] = "", undone: bool = false,
    undo_at: f64 = -1.0,
}
fn app_new(id: const u8[:], name: const u8[:]) -> ActivityApp { ActivityApp {id:id,name:name} }
fn with_account(a: ActivityApp, account: const u8[:]) -> ActivityApp { ActivityApp {account:account,..a} }
fn detail(label: const u8[:], value: const u8[:]) -> ActivityDetail { ActivityDetail {label:label,value:value} }
fn undo_spec(how: const u8[:], until: const u8[:]) -> ActivityUndoSpec { ActivityUndoSpec {how:how,until:until} }
fn item_new(id: const u8[:], day: const u8[:], time: const u8[:], app: const u8[:], text: const u8[:], by: ActivityActor) -> ActivityItem {
    ActivityItem {id:id,day:day,time:time,app:app,text:text,by:by}
}
fn with_relative_time(it: ActivityItem, v: const u8[:]) -> ActivityItem { ActivityItem {relative_time:v,..it} }
fn with_task(it: ActivityItem, v: const u8[:]) -> ActivityItem { ActivityItem {task:v,..it} }
fn with_rule(it: ActivityItem, v: const u8[:]) -> ActivityItem { ActivityItem {rule:v,..it} }
fn with_approved_at(it: ActivityItem, v: const u8[:]) -> ActivityItem { ActivityItem {approved_at:v,..it} }
fn with_cost(it: ActivityItem, v: const u8[:]) -> ActivityItem { ActivityItem {cost:v,..it} }
fn with_details(it: ActivityItem, v: ActivityDetail[..16]) -> ActivityItem { ActivityItem {details:v,..it} }
fn with_preview(it: ActivityItem, v: const u8[:]) -> ActivityItem { ActivityItem {preview:v,..it} }
fn with_undone(it: ActivityItem, v: bool) -> ActivityItem { ActivityItem {undone:v,..it} }
fn with_final_reason(it: ActivityItem, v: const u8[:]) -> ActivityItem { ActivityItem {final_reason:v,..it} }
fn with_undo(it: ActivityItem, u: ActivityUndoSpec) -> ActivityItem { ActivityItem {reversible:true,undo:u,..it} }
fn can_undo(it: const ActivityItem&) -> bool { it.reversible && !it.undone }
fn default_activity_apps() -> ActivityApp[..32] {
    [
        app_new("gmail","Gmail").with_account("alex@fieldwork.co"),
        app_new("stripe","Stripe").with_account("Fieldwork EU"),
        app_new("slack","Slack").with_account("fieldwork.slack.com"),
        app_new("github","GitHub").with_account("fieldwork-hq"),
        app_new("google-calendar","Google Calendar").with_account("alex@fieldwork.co"),
        app_new("google-drive","Google Drive").with_account("Fieldwork Shared"),
        app_new("linear","Linear").with_account("Fieldwork"),
    ]
}

fn default_activity_items() -> ActivityItem[..128] {
    [
        item_new("a1","Today","08:57","Gmail","Sent the weekly update to Priya Shah",ActivityActor.Approved)
            .with_relative_time("12 minutes ago")
            .with_task("Weekly update")
            .with_approved_at("14 minutes ago")
            .with_rule("Send email to clients")
            .with_cost("€0.04")
            .with_preview("Hi Priya – three things shipped this week, and one needs your answer: the v1 end date. Details below.")
            .with_details([detail("To", "priya.shah@northwind.com"),
                           detail("Subject", "Northwind – week 46")])
            .with_undo(undo_spec("Recalls the email – it's still unread","Possible for 18 more minutes")),
        item_new("a2","Today","08:31","Stripe","Refunded 38 € to Hannah Kim",ActivityActor.Auto)
            .with_relative_time("38 minutes ago")
            .with_task("Billing webhooks")
            .with_rule("Refund duplicate charges under €50")
            .with_cost("€0.02")
            .with_preview("Duplicate webhook retry charged €38.00 twice within 4 seconds. Refunded the second capture automatically.")
            .with_final_reason("Card refunds settle through the bank network and cannot be reversed once issued.")
            .with_details([detail("Customer", "Hannah Kim · hannah@lumen.studio"),
                           detail("Charge", "ch_3Q9kL2 · €38.00 (duplicate)")]),
        item_new("a3","Today","08:05","Slack","Posted the staging link in #platform",ActivityActor.Auto)
            .with_relative_time("1 hour ago")
            .with_task("Billing webhooks")
            .with_rule("Post build and staging updates in #platform")
            .with_cost("€0.01")
            .with_preview("Staging deploy #1842 is live with idempotency keys enabled. Replay suite passed 48/48 webhook events.")
            .with_details([detail("Channel", "#platform"),
                           detail("Thread", "Billing webhook retry rollout")])
            .with_undo(undo_spec("Deletes the message from #platform","Possible while nobody has replied")),
        item_new("a4","Today","07:34","GitHub","Opened pull request #482 – Retry failed billing webhooks",ActivityActor.Auto)
            .with_relative_time("1 hour ago")
            .with_task("Billing webhooks")
            .with_rule("Open draft and review pull requests")
            .with_cost("€0.18")
            .with_preview("Adds exponential backoff with jitter and stores Stripe event IDs for 72h so retried deliveries never double-charge.")
            .with_details([detail("Repo", "fieldwork-hq/monorepo"),
                           detail("Branch", "fix/webhook-backoff -> main"),
                           detail("Files", "4 changed (+118, −19)")])
            .with_undo(undo_spec("Closes pull request #482 and deletes the branch","Possible until a reviewer merges it")),
        item_new("a5","Today","06:09","Google Calendar","Booked a review call with Tom Becker for Thursday 10:30",ActivityActor.Approved)
            .with_relative_time("3 hours ago")
            .with_task("Onboarding emails")
            .with_approved_at("3 hours ago")
            .with_rule("Schedule external calls on your calendar")
            .with_cost("€0.03")
            .with_preview("30-minute walkthrough of the onboarding email sequence and sender domain verification.")
            .with_details([detail("When", "Thu 10:30–11:00 CET"),
                           detail("Guest", "tom.becker@northwind.com")])
            .with_undo(undo_spec("Cancels the invite and notifies Tom Becker","Possible until 2 hours before the call")),
        item_new("a6","Today","05:09","Google Drive","Created “Northwind – ingest design” in Clients",ActivityActor.Auto)
            .with_relative_time("4 hours ago")
            .with_task("Ingest pipeline")
            .with_rule("Create and organize docs in Clients")
            .with_cost("€0.06")
            .with_preview("Architecture notes covering schema validation, dead-letter queues, and S3 parquet partitioning for Northwind's daily feed.\nLine 2: Batch manifest verification and idempotency keys.\nLine 3: Backpressure limits for burst partner uploads.\nLine 4: Replay checkpoints and schema drift alerts.\nLine 5: Per-tenant KMS envelope encryption.\nLine 6: Staging cutover checklist for week 47.\nLine 7: Rollback playbook and on-call escalation.")
            .with_details([detail("Folder", "Clients / Northwind"),
                           detail("Sharing", "Internal team only")])
            .with_undo(undo_spec("Moves the document to Google Drive trash","Possible for 30 days")),
        item_new("a7","Yesterday","07:09","GitHub","Merged #479 – Move our apps to API v2",ActivityActor.Approved)
            .with_relative_time("Yesterday")
            .with_task("API migration")
            .with_approved_at("Yesterday at 07:08")
            .with_rule("Merge pull requests into main")
            .with_cost("€0.09")
            .with_preview("Switched all workspace connectors to REST API v2 endpoints and removed the deprecated v1 token adapter.")
            .with_final_reason("Merged into main and deployed to production – open a revert pull request instead.")
            .with_details([detail("Repo", "fieldwork-hq/monorepo"),
                           detail("Commit", "9c41f0e on main")]),
        item_new("a8","Yesterday","04:09","Gmail","Sent an invoice reminder to Lumen Studio",ActivityActor.Approved)
            .with_relative_time("Yesterday")
            .with_task("Billing webhooks")
            .with_approved_at("Yesterday at 04:07")
            .with_rule("Send email to clients")
            .with_cost("€0.03")
            .with_preview("Friendly reminder that invoice INV-2048 is due this Friday. Let us know if you need an updated PO reference.")
            .with_details([detail("To", "billing@lumen.studio"),
                           detail("Invoice", "INV-2048 · €1,200.00")])
            .with_undo(undo_spec("Recalled the email before it was opened","Taken back 4 minutes after sending"))
            .with_undone(true),
        item_new("a9","Yesterday","02:09","Slack","Asked Tom Becker for the staging keys",ActivityActor.Approved)
            .with_relative_time("Yesterday")
            .with_task("Billing webhooks")
            .with_approved_at("Yesterday at 02:08")
            .with_rule("Message external guests in Slack Connect")
            .with_cost("€0.02")
            .with_preview("Hey Tom – could you drop the rotated staging webhook signing secret in 1Password when you have a moment?")
            .with_final_reason("Tom Becker already read and replied to this message in Slack Connect.")
            .with_details([detail("Channel", "#fieldwork-northwind"),
                           detail("Recipient", "Tom Becker")]),
    ]
}

enum AgentActivityEvent { None, Undo, OpenTask, Select, Navigate }
struct AgentActivityScreen {
    id_str: const u8[:] = "agent-activity",
    shell: kui::AppShell = kui::AppShell { id_str:"activity-shell",preset:kui::AppShellPreset.Agent,
        active_nav:5,sidebar_width:272.0,panel_width:360.0,side_cards:false },
    standalone: bool = false, loading: bool = false, empty: bool = false,
    apps: ActivityApp[..32] = [],
    records: ActivityItem[..128] = [],
    filter: ActivityFilter = ActivityFilter.All,
    selected: const u8[:] = "a1", focused: const u8[:] = "a1",
    expanded: const u8[:] = "",
    search: kui::Field = kui::Field {mode:kui::InputMode.Search,height:28.0},
    mobile_search_open: bool = false,
    event: AgentActivityEvent = AgentActivityEvent.None,
    target: const u8[:] = "",
    announcement: const u8[:] = "",
    epoch: f64 = -1.0,
}
fn new(id: const u8[:] = "agent-activity") -> AgentActivityScreen {
    AgentActivityScreen {id_str:id,apps:default_activity_apps(),records:default_activity_items()}
}
fn with_standalone(s: AgentActivityScreen, enabled: bool) -> AgentActivityScreen { AgentActivityScreen {standalone:enabled,..s} }
fn with_apps(s: AgentActivityScreen, apps: ActivityApp[..32]) -> AgentActivityScreen { AgentActivityScreen {apps:apps,..s} }
fn with_filter(s: AgentActivityScreen, filter: ActivityFilter) -> AgentActivityScreen { AgentActivityScreen {filter:filter,..s} }
fn with_loading(s: AgentActivityScreen, flag: bool) -> AgentActivityScreen { AgentActivityScreen {loading:flag,..s} }
fn with_empty(s: AgentActivityScreen, flag: bool) -> AgentActivityScreen { AgentActivityScreen {empty:flag,..s} }
fn set_loading(s: AgentActivityScreen&, flag: bool) { s.loading = flag; }
fn set_empty(s: AgentActivityScreen&, flag: bool) { s.empty = flag; }
fn is_loading(s: const AgentActivityScreen&) -> bool { s.loading }
fn is_empty(s: const AgentActivityScreen&) -> bool { s.empty }
fn items(s: const AgentActivityScreen&) -> const ActivityItem[:] { s.records[..] }
fn selected_id(s: const AgentActivityScreen&) -> const u8[:] { s.selected }
fn index_of(s: const AgentActivityScreen&, id: const u8[:]) -> i64 {
    for i in 0..s.records.len { if s.records[i].id == id { return i; } }
    -1
}
fn set_items(s: AgentActivityScreen&, records: ActivityItem[..128]) {
    s.records = records;
    if s.selected.len > 0 && s.index_of(s.selected) < 0 {
        s.selected = if records.len > 0 { records[0].id } else { "" };
    }
    if s.index_of(s.focused) < 0 { s.focused = s.selected; }
    if s.index_of(s.expanded) < 0 { s.expanded = ""; }
}
fn with_items(s: AgentActivityScreen, records: ActivityItem[..128]) -> AgentActivityScreen {
    var result = s;
    result.set_items(records);
    result.focused = result.selected;
    result
}
fn with_selected(s: AgentActivityScreen, id: const u8[:]) -> AgentActivityScreen {
    var result = s;
    result.selected = id;
    result.focused = id;
    result.shell.panel_open = id.len > 0;
    result
}
fn emit(s: AgentActivityScreen&, event: AgentActivityEvent, target: const u8[:]) {
    s.event = event;
    s.target = target;
}
fn select(s: AgentActivityScreen&, id: const u8[:]) {
    s.selected = id;
    if id.len == 0 { return; }
    s.focused = id;
    s.shell.panel_open = true;
    s.emit(AgentActivityEvent.Select,id);
}
fn undo_item(s: AgentActivityScreen&, id: const u8[:]) -> bool {
    let i = s.index_of(id);
    if i < 0 || !s.records[i].can_undo() { return false; }
    s.records[i].undone = true;
    s.records[i].undo_at = kui_ui::now_secs();
    s.announcement = s.records[i].text;
    s.emit(AgentActivityEvent.Undo,id);
    true
}
fn revert_undo(s: AgentActivityScreen&, id: const u8[:]) -> bool {
    let i = s.index_of(id);
    if i < 0 || !s.records[i].undone { return false; }
    s.records[i].undone = false;
    s.records[i].undo_at = -1.0;
    s.announcement = "";
    true
}
fn resolve_app(s: const AgentActivityScreen&, name: const u8[:]) -> ActivityApp {
    let q = trim(name);
    for a in s.apps {
        if (q.len == a.id.len && kui::contains_ci(a.id,q)) || (q.len == a.name.len && kui::contains_ci(a.name,q)) { return a; }
    }
    app_new(name,name)
}
fn matches_filter(it: const ActivityItem&, filter: ActivityFilter) -> bool {
    match filter {
        All => true, Auto => it.by == ActivityActor.Auto,
        Approved => it.by == ActivityActor.Approved, Undone => it.undone,
    }
}
fn matches_query(it: const ActivityItem&, query: const u8[:], app: const u8[:]) -> bool {
    let q = trim(query);
    if q.len == 0 || kui::contains_ci(it.text,q) || kui::contains_ci(it.app,q) || kui::contains_ci(app,q)
        || kui::contains_ci(it.time,q) || kui::contains_ci(it.task,q) || kui::contains_ci(it.rule,q) { return true; }
    for d in it.details { if kui::contains_ci(d.label,q) || kui::contains_ci(d.value,q) { return true; } }
    false
}
fn count_matching(items: const ActivityItem[:], filter: ActivityFilter) -> i64 {
    var num: i64 = 0;
    for it in items { if it.matches_filter(filter) { num += 1; } }
    num
}
fn filtered_indices(s: const AgentActivityScreen&, query: const u8[:]) -> i64[..128] {
    var indices: i64[..128] = [];
    for i in 0..s.records.len {
        let it = s.records[i];
        if it.matches_filter(s.filter) && it.matches_query(query,s.resolve_app(it.app).name) { indices.push(i); }
    }
    indices
}
fn day_label(ui: kui_ui::Ui&, day: const u8[:]) -> const u8[:] {
    if day == "Today" { return kui::tr(ui,"Today","今天"); }
    if day == "Yesterday" { return kui::tr(ui,"Yesterday","昨天"); }
    day
}
fn tab(i: i64) -> ActivityFilter {
    let filters: ActivityFilter[4] = [ActivityFilter.All,ActivityFilter.Auto,ActivityFilter.Approved,ActivityFilter.Undone];
    filters[i]
}
fn tab_index(filter: ActivityFilter) -> i64 {
    match filter { All => 0, Auto => 1, Approved => 2, Undone => 3 }
}
fn tab_name(ui: kui_ui::Ui&, filter: ActivityFilter) -> const u8[:] {
    match filter {
        All => kui::tr(ui,"All","全部"), Auto => kui::tr(ui,"On its own","自动执行"),
        Approved => kui::tr(ui,"You approved","你已批准"), Undone => kui::tr(ui,"Undone","已撤销"),
    }
}
fn action(base: u64, code: const u8[:]) -> u64 { kui_ui::eid_child(base,code) }
fn clicked(ui: const kui_ui::Ui&, base: u64, code: const u8[:]) -> bool { ui.was_clicked(action(base,code)) }
fn move_focus(s: AgentActivityScreen&, delta: i64) {
    let rows = s.filtered_indices(s.search.value());
    if rows.len == 0 { return; }
    let current = if s.focused.len > 0 { s.focused } else { s.selected };
    var next: i64 = 0;
    for i in 0..rows.len {
        if s.records[rows[i]].id == current { next = max(0,min(rows.len-1,i+delta)); break; }
    }
    s.focused = s.records[rows[next]].id;
}
fn clear_search(s: AgentActivityScreen&, ui: kui_ui::Ui&, base: u64) {
    s.mobile_search_open = false;
    s.search.set_value("");
    ui.set_focus(base,true);
}
fn update(s: AgentActivityScreen&, ui: kui_ui::Ui&, base: u64) {
    let editor = action(s.search.id,"editor");
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open {
        if ui.key_pressed_named("Escape") {
            s.shell.cmd_open = false;
            s.shell.ws_menu_open = false;
            s.shell.user_menu_open = false;
        }
        return;
    }
    if clicked(ui,base,"search-open") {
        if s.mobile_search_open { s.clear_search(ui,base); }
        else { s.mobile_search_open = true; ui.set_focus(editor); }
        return;
    }
    if clicked(ui,base,"search-clear") || clicked(ui,base,"clear-filters") {
        if clicked(ui,base,"clear-filters") { s.filter = ActivityFilter.All; }
        s.clear_search(ui,base);
        return;
    }
    for i in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(base,10+i)) { s.filter = tab(i); return; }
    }
    if s.loading { return; }
    if clicked(ui,base,"permissions") { s.emit(AgentActivityEvent.Navigate,"Permissions"); return; }
    if clicked(ui,base,"task") {
        let idx = s.index_of(s.selected);
        if idx >= 0 { s.emit(AgentActivityEvent.OpenTask,s.records[idx].task); }
        return;
    }
    if clicked(ui,base,"more") {
        s.expanded = if s.expanded == s.selected {""} else {s.selected};
        return;
    }
    if clicked(ui,base,"undo") { let _ = s.undo_item(s.selected); return; }
    for it in s.records {
        let row = action(action(base,"rows"),it.id);
        if ui.was_clicked(row) { s.select(it.id); return; }
        if clicked(ui,row,"undo") { let _ = s.undo_item(it.id); return; }
    }
    if ui.is_focused(editor) {
        if ui.key_pressed_named("Down") { ui.set_focus(base,true); }
        else if ui.key_pressed_named("Escape") && s.search.value().len == 0 { s.clear_search(ui,base); }
        return;
    }
    var committed = false;
    for ev in ui.events { if ev.kind == kui_ui::UiEventKind.TextInput { committed = true; } }
    for ev in ui.events {
        if ev.ctrl || ev.meta || ev.alt { continue; }
        if committed && ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev).len == 1 { continue; }
        let name = ui.event_key_name(ev);
        if ev.kind != kui_ui::UiEventKind.KeyDown && ev.kind != kui_ui::UiEventKind.TextInput { continue; }
        if name == "/" || ev.codepoint == 47 {
            s.mobile_search_open = true;
            ui.set_focus(editor,true);
            return;
        }
        if name == "Escape" { s.clear_search(ui,base); }
        if name == "Left" { s.filter = tab((tab_index(s.filter)+3)%4); ui.set_focus(base,true); }
        if name == "Right" { s.filter = tab((tab_index(s.filter)+1)%4); ui.set_focus(base,true); }
        if name == "j" || name == "Down" || ev.codepoint == 106 { s.move_focus(1); ui.set_focus(base,true); }
        if name == "k" || name == "Up" || ev.codepoint == 107 { s.move_focus(-1); ui.set_focus(base,true); }
        let target = if s.focused.len > 0 { s.focused } else {s.selected};
        if name == "Return" || name == "Enter" {
            if target.len > 0 { s.select(target); }
            else {
                let rows = s.filtered_indices(s.search.value());
                if rows.len > 0 { s.select(s.records[rows[0]].id); }
            }
        }
        if name == "u" || name == "U" || ev.codepoint == 117 || ev.codepoint == 85 { let _ = s.undo_item(target); }
    }
}

fn label(ui: kui_ui::Ui&, text: const u8[:], size: f32, color: kgpui::Hsla, h: f32 = 18.0) -> kui_ui::El {
    kui_ui::text_el(ui,text).text_size(size).line_height(h).h(h).text_color(color).whitespace_nowrap()
}
fn button(ui: kui_ui::Ui&, id: u64, label: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(label).tab_index(0).focus_ring(p.focus)
        .cursor_pointer().rounded(8.0).hover_bg(p.hover).flex_none().flex_row().items_center().justify_center()
}
fn search_box(s: AgentActivityScreen&, ui: kui_ui::Ui&, base: u64, w: f32, mobile: bool, shortcut: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let f .= s.search;
    f.label = kui::tr(ui,"Search activity","搜索活动");
    f.placeholder = f.label;
    var ed = kgpui::Editor {..};
    var layout = kgpui::TextLayout {..};
    let width = max(1.0,w-38.0-(if mobile || f.value().len > 0 {24.0} else {0.0}));
    if shortcut {
        kui::restore_buffer(f.editor,ed);
        kui::field_shape(layout,ed,false,width,false);
        f.editor.focused = true;
    } else {
        let _ = f.field_edit(ui,ed,layout,width);
    }
    let focused = ui.is_focused(action(f.id,"editor"));
    var field = kui_ui::div(ui).id_u64(action(f.id,"shell")).h(28.0).w(w).flex_none().flex_row()
        .items_center().gap(6.0).px_pad(8.0).rounded(8.0).border_1()
        .border_color(if focused {p.line_strong} else {p.line.opacity(0.0)})
        .bg(if focused {p.card} else {p.chip}).cursor_text()
        .child(kui::pro_icon(ui,kui::ProIcon.Search,14.0,p.faint).flex_none())
        .child(f.field_text(ui,ed,layout,width,ui.reduced_motion));
    if mobile || f.value().len > 0 {
        field = field.child(button(ui,action(base,"search-clear"),kui::tr(ui,"Clear search","清除搜索"))
            .size(18.0).child(kui::pro_icon(ui,kui::ProIcon.Close,11.0,p.muted)));
    }
    field
}
fn header(s: AgentActivityScreen&, ui: kui_ui::Ui&, base: u64, w: f32, shortcut: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let narrow = w < 560.0;
    let counts = w >= 720.0 && !s.loading;
    let right: f32 = if !s.standalone && !s.shell.panel_open {52.0} else {12.0};
    let sid = action(base,"filter-tabs");
    var tabs = kui_ui::div(ui).id_u64(sid).role(kgpui::Role.TabList).relative().flex_row()
        .items_center().h(28.0).gap(2.0).min_w_0().overflow_hidden()
        .child(kui::pro_pill_indicator(ui,sid,kui_ui::eid_index(base,10+tab_index(s.filter)),8.0,p.chip,p.line.opacity(0.0),false));
    for i in 0..4 {
        let name = tab_name(ui,tab(i));
        let count = count_matching(s.records[..],tab(i));
        let selected = s.filter == tab(i);
        var control = button(ui,kui_ui::eid_index(base,10+i),str(name," ",count))
            .role(kgpui::Role.Tab).h(28.0).px_pad(8.0).gap(6.0)
            .child(label(ui,name,13.0,if selected {p.ink} else {p.muted}).flex_none());
        if selected { control = control.hover_bg(p.chip); }
        if counts { control = control.child(label(ui,str(count),12.0,p.faint).flex_none()); }
        tabs = tabs.child(control);
    }
    var start = kui_ui::div(ui).flex_1().min_w_0().gap(12.0).flex_row().items_center();
    if !narrow { start = start.child(label(ui,kui::tr(ui,"Activity","活动记录"),13.0,p.ink).font_medium().flex_none()); }
    let bar = kui_ui::div(ui).w_full().h(48.0).flex_none().pl(if narrow {44.0} else {20.0}).pr(right)
        .border_b_1().border_color(p.line).flex_row().items_center().justify_between().gap(12.0).child(start.child(tabs));
    var head = kui_ui::div(ui).flex_none().w_full().flex_col();
    let open = narrow && (s.mobile_search_open || ui.is_focused(action(s.search.id,"editor")) || s.search.value().len > 0);
    let amount = kui::pro_phase(ui,action(base,"mobile-search"),open,0.24,0.18);
    if !narrow { return head.child(bar.child(s.search_box(ui,base,210.0,false,shortcut))); }
    var toggle = button(ui,action(base,"search-open"),kui::tr(ui,"Search activity","搜索活动")).size(28.0);
    if open { toggle = toggle.bg(p.chip); }
    head = head.child(bar.child(toggle.child(kui::pro_icon(ui,kui::ProIcon.Search,15.0,p.muted))));
    if open || amount > 0.001 {
        let box = kui_ui::div(ui).w_full().h(41.0).px_pad(12.0).py_pad(6.0).border_b_1().border_color(p.line)
            .child(s.search_box(ui,base,max(1.0,w-24.0),true,shortcut));
        head = head.child(kui::pro_fold(ui,action(base,"search-fold"),kui::pro_ease(amount),41.0,box));
    }
    head
}

fn undo_motion(it: const ActivityItem&, now: f64, rm: bool) -> f32,f32,f32 {
    if !it.undone { return 0.0,0.0,1.0; }
    if it.undo_at < 0.0 || rm { return 1.0,1.0,1.0; }
    let ms = ((now-it.undo_at)*1000.0) as f32;
    return kui::pro_ease(ms/520.0),kui::pro_ease((ms-220.0)/380.0),kui::pro_ease((ms-320.0)/340.0);
}
fn actor(ui: kui_ui::Ui&, it: const ActivityItem&, inspector: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let auto = it.by == ActivityActor.Auto;
    let ink = if it.undone {p.faint} else if auto {p.blue} else {p.amber};
    let text = tab_name(ui,if auto {ActivityFilter.Auto} else {ActivityFilter.Approved});
    var caption = label(ui,text,12.0,if inspector {p.ink} else {p.muted},if inspector {18.0} else {16.0}).flex_none();
    if inspector { caption = caption.font_medium(); }
    kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0)
        .child(kui_ui::div(ui).size(6.0).rounded_full().bg(ink)).child(caption)
}
fn undo_button(ui: kui_ui::Ui&, id: u64, it: const ActivityItem&, small: bool, primary: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let name = kui::tr(ui,"Undo","撤销");
    let ink = if primary {p.on_primary} else {p.ink};
    var b = button(ui,id,str(name," ",it.text)).h(if primary {28.0} else {26.0}).gap(5.0)
        .child(kui::pro_icon(ui,kui::ProIcon.Undo,13.0,if primary {ink} else {p.muted}));
    if primary { b = b.bg(p.primary).hover_bg(p.primary.opacity(0.84)); }
    else { b = b.bg(p.card).border_1().border_color(p.line_strong); }
    if small { return b.w(28.0); }
    b.pl(8.0).pr(10.0).child(label(ui,name,12.5,ink).font_medium())
}
fn activity_row(s: const AgentActivityScreen&, ui: kui_ui::Ui&, base: u64, it: const ActivityItem&, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let narrow = w < 560.0;
    let selected = it.id == s.selected;
    let app = s.resolve_app(it.app);
    let id = action(action(base,"rows"),it.id);
    let strike, color, alpha = it.undo_motion(kui_ui::now_secs(),ui.reduced_motion);
    let ink = kui::pro_mix_color(p.ink,p.faint,color);
    let tag = kui::tr(ui,"Undone","已撤销");
    let final_label = kui::tr(ui,"Final","不可撤销");
    let end_w = if !narrow {84.0} else if it.undone {kui_ui::measure_text_width(tag,11.0)+13.0}
        else if it.can_undo() {28.0} else {16.0+kui_ui::measure_text_width(final_label,12.0)};
    let width = max(1.0,w-16.0-10.0-8.0-end_w-12.0-38.0-(if narrow {0.0} else {50.0}));
    var sentence = if narrow {kui_ui::paragraph_el(ui,it.text,width,13.0,20.0,ink)}
        else {label(ui,it.text,13.0,ink,20.0).w_full().truncate()};
    if strike > 0.01 {
        let line_w = min(width,kui_ui::measure_text_width(it.text,13.0))*strike;
        sentence = kui_ui::div(ui).relative().w_full().flex_col().child(sentence)
            .child(kui_ui::div(ui).absolute().left(0.0).top(10.5).w(line_w).h(1.0).bg(ink));
    }
    var meta = kui_ui::div(ui).h(16.0).w_full().min_w_0().flex_row().items_center().gap(5.0).overflow_hidden().child(actor(ui,it,false));
    if it.task.len > 0 {
        meta = meta.child(label(ui,"·",12.0,p.faint,16.0).flex_none()).child(label(ui,it.task,12.0,p.faint,16.0).min_w_0().truncate());
    }
    let who = tab_name(ui,if it.by == ActivityActor.Auto {ActivityFilter.Auto} else {ActivityFilter.Approved});
    let aria = str(it.time,", ",it.text,", ",app.name,", ",it.task,", ",who,if it.undone {", Undone"} else {""});
    var main = button(ui,id,aria).flex_1().min_w_0().min_h(56.0).py_pad(8.0).pl(12.0).gap(12.0)
        .hover_bg(if selected {p.chip} else {p.hover});
    if !narrow { main = main.child(label(ui,it.time,12.0,p.faint).w(38.0).flex_none()); }
    main = main.child(kui::pro_app_tile(ui,app.name,26.0))
        .child(kui_ui::div(ui).flex_col().flex_1().min_w_0().gap(1.0).child(sentence).child(meta));
    var end = kui_ui::div(ui).w(end_w).flex_none().flex_row().items_center().justify_end();
    if it.undone {
        end = end.child(kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(8.0).bg(p.chip).opacity(alpha)
            .child(label(ui,tag,11.0,p.muted).font_medium()));
    } else if it.can_undo() {
        end = end.child(undo_button(ui,action(id,"undo"),it,narrow,false));
    } else {
        end = end.gap(4.0).child(kui::pro_icon(ui,kui::ProIcon.Lock,12.0,p.faint)).child(label(ui,final_label,12.0,p.faint));
    }
    var row = kui_ui::div(ui).w_full().min_h(56.0).flex_none().pr(10.0).rounded(8.0).flex_row().items_center().gap(8.0);
    if selected { row = row.bg(p.chip); }
    else if it.id == s.focused { row = row.border_1().border_color(p.line_strong); }
    row.child(main).child(end)
}

fn bar(ui: kui_ui::Ui&, w: f32, h: f32, color: kgpui::Hsla) -> kui_ui::El {
    kui::pro_skeleton_bar(ui,w,h).flex_none().bg(color)
}
fn day_strip(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).h(32.0).w_full().px_pad(12.0).rounded(8.0).flex_none().flex_row().items_center().gap(8.0)
        .bg(if p.dark {kgpui::white().with_alpha(0.04)} else {kgpui::black().with_alpha(0.035)})
}
fn list_body(s: const AgentActivityScreen&, ui: kui_ui::Ui&, base: u64, w: f32, sample: kgpui::Hsla) -> kui_ui::El {
    let p = kui::pro_palette();
    var list = kui_ui::div(ui).w_full().flex_col().flex_none().px_pad(8.0).pt(10.0).pb(40.0).gap(16.0);
    if s.loading {
        let widths: f32[6] = [220.0,184.0,204.0,256.0,192.0,212.0];
        let sub: f32[6] = [130.0,118.0,124.0,132.0,112.0,126.0];
        for group in 0..2 {
            var lines = kui_ui::div(ui).w_full().flex_col().gap(2.0);
            for i in group*4..min(6,group*4+4) {
                let available = max(1.0,w-190.0);
                lines = lines.child(kui_ui::div(ui).w_full().h(56.0).px_pad(12.0).gap(12.0).items_center().flex_row()
                    .child(bar(ui,32.0,11.0,sample)).child(bar(ui,26.0,26.0,sample))
                    .child(kui_ui::div(ui).flex_col().flex_1().gap(6.0)
                        .child(bar(ui,min(widths[i],available),13.0,sample)).child(bar(ui,min(sub[i],available),10.0,sample)))
                    .child(bar(ui,56.0,22.0,sample)));
            }
            list = list.child(kui_ui::div(ui).w_full().flex_none().flex_col().gap(4.0)
                .child(day_strip(ui).child(bar(ui,54.0,12.0,sample)).child(bar(ui,18.0,16.0,sample))).child(lines));
        }
        return list;
    }
    let visible = s.filtered_indices(s.search.value());
    let empty = s.empty || s.records.len == 0;
    if empty || visible.len == 0 {
        let title = if empty {kui::tr(ui,"Nothing yet","暂无活动记录")} else {kui::tr(ui,"No matching steps","没有匹配的步骤")};
        let desc = if empty {kui::tr(ui,
            "Every step your agent takes in your apps shows up here as a sentence, with who let it and Undo while it can be taken back.",
            "智能体在各应用中执行的每一步都会以完整句子记录于此，注明授权来源并支持在有效期内撤销。")}
            else {kui::tr(ui,"Try another search term or switch back to All steps.","请更改搜索关键词，或切换回全部步骤。")};
        let name = if empty {kui::tr(ui,"Set permissions","配置权限")} else {kui::tr(ui,"Clear filters","清除筛选")};
        let id = action(base,if empty {"permissions"} else {"clear-filters"});
        let narrow = w < 560.0 && (s.mobile_search_open || s.search.value().len > 0);
        return kui_ui::div(ui).w_full().min_h(max(210.0,ui.viewport_h-(if s.standalone {48.0} else {66.0})-(if narrow {41.0} else {0.0})))
            .flex_col().items_center().justify_center().gap(10.0)
            .child(kui::pro_icon(ui,if empty {kui::ProIcon.Activity} else {kui::ProIcon.Search},22.0,p.muted))
            .child(label(ui,title,14.0,p.ink,21.0).font_medium())
            .child(kui_ui::text_el(ui,desc).w(max(40.0,min(w-44.0,380.0))).text_size(13.0).line_height(20.0).text_center().text_color(p.muted))
            .child(button(ui,id,name).h(30.0).px_pad(10.0).border_1().border_color(p.line_strong).bg(p.card).child(label(ui,name,13.0,p.ink)));
    }
    var start: i64 = 0;
    while start < visible.len {
        let day = s.records[visible[start]].day;
        var end = start;
        var rows = kui_ui::div(ui).flex_col().w_full().gap(2.0).flex_none();
        while end < visible.len && s.records[visible[end]].day == day {
            rows = rows.child(s.activity_row(ui,base,s.records[visible[end]],w));
            end += 1;
        }
        let strip = day_strip(ui).child(label(ui,day_label(ui,day),12.5,p.ink).font_medium())
            .child(kui_ui::div(ui).min_w(20.0).h(18.0).px_pad(5.0).rounded(8.0).bg(p.card).border_1()
                .border_color(p.line).flex_row().items_center().justify_center().child(label(ui,str(end-start),11.5,p.muted,16.0)));
        list = list.child(kui_ui::div(ui).w_full().flex_none().flex_col().gap(4.0).child(strip).child(rows));
        start = end;
    }
    list
}

// Split at six authored lines, otherwise at the last whitespace before scalar 220.
fn split_preview(text: const u8[:]) -> const u8[:],const u8[:] {
    var offset: i64 = 0;
    var count: i64 = 0;
    var lines: i64 = 1;
    var cut: i64 = 0;
    var space: i64 = -1;
    while offset < text.len {
        let cp,next = kui_ui::utf8_next(text,offset);
        if cp == 10 && next < text.len {
            lines += 1;
            if lines == 7 { return text[..offset],text[next..]; }
        }
        if count < 220 {
            if cp <= 32 || cp == 0x3000 { space = offset; }
            cut = next;
        }
        count += 1;
        offset = next;
    }
    if count <= 230 { return text,""; }
    if space >= 0 { cut = space; }
    return text[..cut],trim_start(text[cut..]);
}
fn card(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).w_full().flex_none().rounded(8.0).border_1().border_color(p.line).bg(p.card).px_pad(12.0).py_pad(10.0)
}
fn section(ui: kui_ui::Ui&, title: const u8[:], content: kui_ui::El) -> kui_ui::El {
    kui_ui::div(ui).w_full().flex_none().flex_col().gap(8.0)
        .child(label(ui,title,12.0,kui::pro_palette().muted).font_medium()).child(content)
}
fn property(ui: kui_ui::Ui&, name: const u8[:], value: kui_ui::El) -> kui_ui::El {
    kui_ui::div(ui).w_full().h(28.0).flex_none().flex_row().items_center()
        .child(label(ui,name,13.0,kui::pro_palette().muted).w(68.0).flex_none()).child(value)
}
fn what_happened(ui: kui_ui::Ui&, base: u64, it: const ActivityItem&, expanded: bool, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var panel = card(ui).flex_col().gap(10.0);
    if it.details.len > 0 {
        var dl = kui_ui::div(ui).w_full().flex_none().flex_col().gap(4.0);
        for d in it.details {
            dl = dl.child(kui_ui::div(ui).w_full().flex_row().items_start().gap(8.0)
                .child(kui_ui::paragraph_el(ui,d.label,72.0,13.0,20.0,p.muted))
                .child(kui_ui::paragraph_el(ui,d.value,w-80.0,13.0,20.0,p.ink)));
        }
        panel = panel.child(dl);
    }
    if it.preview.len > 0 {
        let first,rest = split_preview(it.preview);
        let head = str(first,if rest.len > 0 && !expanded {"…"} else {""});
        var quote = kui_ui::div(ui).w_full().flex_col().flex_none().pl(10.0).border_l_1().border_color(p.line_strong)
            .child(kui_ui::paragraph_el(ui,head,w-12.0,13.0,20.0,p.text));
        if rest.len > 0 {
            let fold = action(action(base,"quote"),it.id);
            let amount = kui::pro_phase(ui,fold,expanded,0.24,0.18);
            if expanded || amount > 0.001 {
                quote = quote.child(kui::pro_fold(ui,action(fold,"tail"),kui::pro_ease(amount),40.0,
                    kui_ui::paragraph_el(ui,rest,w-12.0,13.0,20.0,p.text)));
            }
            let name = if expanded {kui::tr(ui,"Show less","收起")} else {kui::tr(ui,"Show all","展开全部")};
            panel = panel.child(kui_ui::div(ui).w_full().flex_col().items_start().gap(4.0).child(quote)
                .child(button(ui,action(base,"more"),name).h(22.0).px_pad(6.0).ml(4.0).child(label(ui,name,12.0,p.muted))));
        } else { panel = panel.child(quote); }
    }
    section(ui,kui::tr(ui,"What happened","执行详情"),panel)
}
fn permission_section(ui: kui_ui::Ui&, base: u64, it: const ActivityItem&, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let message = if it.by == ActivityActor.Auto {
        str(kui::tr(ui,"Allowed to run on its own under your workspace rules","依据工作区自动化权限规则直接执行"))
    } else if it.approved_at.len > 0 {str("You approved it ",it.approved_at)}
    else {str(kui::tr(ui,"You approved this step","你已批准此步骤"))};
    var body = card(ui).flex_col().gap(6.0).child(actor(ui,it,true)).child(kui_ui::paragraph_el(ui,message,w,13.0,20.0,p.text));
    if it.rule.len > 0 {
        let name = kui::tr(ui,"Permissions","权限策略");
        body = body.child(kui_ui::div(ui).w_full().mt(2.0).pt(8.0).border_t_1().border_color(p.line)
            .flex_row().gap(6.0).items_center()
            .child(kui::pro_icon(ui,kui::ProIcon.Shield,13.0,p.muted).flex_none())
            .child(label(ui,it.rule,12.5,p.ink).flex_1().min_w_0().truncate())
            .child(button(ui,action(base,"permissions"),name).h(24.0).pl(6.0).pr(4.0).gap(2.0)
                .child(label(ui,name,12.0,p.muted)).child(kui::pro_icon(ui,kui::ProIcon.ChevronRight,12.0,p.muted))));
    }
    section(ui,kui::tr(ui,"Why it could","授权依据"),body)
}
fn undo_section(ui: kui_ui::Ui&, base: u64, it: const ActivityItem&, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var body = card(ui).flex_row();
    if it.can_undo() {
        let width = w-78.0;
        body = body.pr(10.0).gap(12.0).items_center()
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                .child(kui_ui::paragraph_el(ui,it.undo.how,width,13.0,19.0,p.ink))
                .child(kui_ui::paragraph_el(ui,it.undo.until,width,12.0,16.0,p.faint)))
            .child(undo_button(ui,action(base,"undo"),it,false,true));
    } else {
        let reason = if it.undone && it.reversible {str(it.undo.how," · ",it.undo.until)}
            else if it.undone {str(kui::tr(ui,"This step was taken back.","此步骤已被撤销。"))}
            else if it.final_reason.len > 0 {str(it.final_reason)}
            else {str(kui::tr(ui,"This step has already taken effect outside your workspace and cannot be undone.","此操作已在外部系统生效，无法自动撤回。"))};
        body = body.gap(8.0).items_start().child(kui::pro_icon(ui,if it.undone {kui::ProIcon.Undo} else {kui::ProIcon.Lock},14.0,p.faint).mt(3.0))
            .child(kui_ui::paragraph_el(ui,reason,w-22.0,13.0,20.0,p.muted));
    }
    section(ui,kui::tr(ui,"Taking it back","撤销说明"),body)
}

fn inspector(s: const AgentActivityScreen&, ui: kui_ui::Ui&, base: u64, sample: kgpui::Hsla) -> kui_ui::El, const u8[:] {
    let p = kui::pro_palette();
    let title = kui::tr(ui,"Step","步骤");
    var body = kui_ui::div(ui).w_full().flex_none().px_pad(16.0).pt(14.0).pb(24.0).gap(22.0).flex_col();
    let width = s.shell.panel_width-46.0;
    let inner = width-26.0;
    if s.loading {
        body = body.child(kui_ui::div(ui).flex_row().gap(12.0).child(bar(ui,36.0,36.0,sample))
            .child(kui_ui::div(ui).flex_col().gap(6.0).child(bar(ui,180.0,15.0,sample)).child(bar(ui,116.0,11.0,sample))));
        var props = kui_ui::div(ui).flex_col().gap(8.0);
        for _ in 0..3 {
            props = props.child(kui_ui::div(ui).h(24.0).flex_row().gap(16.0).items_center()
                .child(bar(ui,48.0,11.0,sample)).child(bar(ui,130.0,12.0,sample)));
        }
        body = body.child(props);
        for i in 0..2 {
            var box = card(ui).flex_col().gap(8.0).p(12.0)
                .child(bar(ui,if i == 0 {190.0} else {96.0},12.0,sample))
                .child(bar(ui,if i == 0 {160.0} else {176.0},12.0,sample));
            if i == 0 { box = box.child(bar(ui,min(210.0,inner),36.0,sample)); }
            body = body.child(kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(bar(ui,if i == 0 {84.0} else {72.0},11.0,sample)).child(box));
        }
        return body,title;
    }
    let idx = s.index_of(s.selected);
    if s.empty || idx < 0 {
        let message = if s.empty || s.records.len == 0 {kui::tr(ui,"Nothing open","未打开任何步骤")}
            else {kui::tr(ui,"Select a step to inspect it","选择一个步骤查看详情")};
        return body.min_h(240.0).items_center().justify_center().child(label(ui,message,13.0,p.muted)),title;
    }
    let it = s.records[idx];
    let app = s.resolve_app(it.app);
    let subtitle = str(app.name,if app.account.len > 0 {" · "} else {""},app.account);
    let title_w = width-48.0;
    let ink = if it.undone {p.faint} else {p.ink};
    let sentence = kui_ui::paragraph_el(ui,it.text,title_w,15.0,22.0,ink,kui_ui::FontWeight.Medium);
    var lines = kui_ui::div(ui).relative().w_full().flex_col().child(sentence);
    var node = ui.nodes[sentence.idx].first_child;
    var y: f32 = 11.0;
    while node >= 0 {
        let row = ui.nodes[node];
        if it.undone {
            let length = kui_ui::measure_text_width(ui.node_str(row.data_offset,row.data_len),15.0);
            lines = lines.child(kui_ui::div(ui).absolute().left(0.0).top(y).h(1.0).w(min(title_w,length)).bg(ink));
        }
        node = row.next_sibling;
        y += 22.0;
    }
    let head = kui_ui::div(ui).w_full().flex_row().gap(12.0).items_start().flex_none()
        .child(kui::pro_app_tile(ui,app.name,36.0))
        .child(kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0).child(lines)
            .child(label(ui,subtitle,12.0,p.muted,16.0).w_full().truncate()));
    var when_row = kui_ui::div(ui).flex_row().flex_1().min_w_0().gap(6.0).items_center()
        .child(label(ui,str(day_label(ui,it.day)," ",it.time),13.0,p.ink).flex_none());
    if it.relative_time.len > 0 { when_row = when_row.child(label(ui,str("· ",it.relative_time),12.0,p.faint).truncate()); }
    var props = kui_ui::div(ui).flex_col().gap(2.0).w_full().flex_none()
        .child(property(ui,kui::tr(ui,"When","时间"),when_row));
    if it.task.len > 0 {
        let link = button(ui,action(base,"task"),kui::tr(ui,"Open task","打开任务")).size(24.0)
            .child(kui::pro_icon(ui,kui::ProIcon.ChevronRight,12.0,p.faint));
        props = props.child(property(ui,kui::tr(ui,"Task","关联任务"),
            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(4.0)
                .child(label(ui,it.task,13.0,p.ink).truncate()).child(link)));
    }
    if it.cost.len > 0 { props = props.child(property(ui,kui::tr(ui,"Cost","花费"),label(ui,it.cost,13.0,p.ink))); }
    body = body.child(head).child(props);
    if it.details.len > 0 || it.preview.len > 0 {
        body = body.child(what_happened(ui,base,it,it.id == s.expanded,inner));
    }
    body = body.child(permission_section(ui,base,it,inner)).child(undo_section(ui,base,it,inner));
    return kui::pro_view_transition(ui,action(base,"inspector"),kui_ui::eid_hash(it.id) as i64,body),it.text;
}

fn render(s: AgentActivityScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell = action(base,"shell");
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    if s.epoch < 0.0 { s.epoch = now; }
    s.search.id = action(base,"search");
    let editor = action(s.search.id,"editor");
    let searching = ui.is_focused(editor);
    s.emit(AgentActivityEvent.None,"");
    s.update(ui,base);
    let shortcut = !searching && ui.is_focused(editor);
    let side = if s.standalone {0.0} else {s.shell.page_sidebar_width(ui,shell)};
    let inspector_w = if s.standalone {0.0} else {s.shell.page_panel_width(ui,shell)};
    let inset: f32 = if side == 0.0 {18.0} else if s.shell.panel_open && ui.viewport_w >= 860.0 {6.0} else {10.0};
    let w = if s.standalone {ui.viewport_w} else {max(1.0,ui.viewport_w-side-inspector_w-inset)};
    for i in 0..s.records.len {
        let at = s.records[i].undo_at;
        if at < 0.0 { continue; }
        if now-at >= 0.9 { s.records[i].undo_at = -1.0; }
        else if !ui.reduced_motion { ui.request_animation_frame(); }
    }
    let elapsed = (now-s.epoch) as f32;
    let phase: f32 = if ui.reduced_motion {0.55} else {0.42+0.26*abs(sin(elapsed*0.75*TAU))};
    if s.loading && !ui.reduced_motion { ui.request_animation_frame(); }
    let tint = p.chip_hover.opacity(phase);
    let head = s.header(ui,base,w,shortcut);
    var list = s.list_body(ui,base,w,tint);
    if !s.loading {
        list = kui::pro_view_transition(ui,action(base,"list-motion"),tab_index(s.filter)+(if s.empty {4} else {0}),list);
    }
    let status = str(if s.announcement.len == 0 {""} else {"Undone: "},s.announcement);
    let page = kui_ui::div(ui).id_u64(base).role(kgpui::Role.Group).tab_index(0)
        .relative().size_full().min_w_0().min_h_0().overflow_hidden().flex_col().bg(p.panel)
        .child(head)
        .child(kui_ui::div(ui).id_u64(action(base,"list")).flex_1().w_full().min_h_0().flex_col().overflow_y_scroll().child(list.flex_none()))
        .child(kui_ui::div(ui).id_u64(action(base,"status")).role(kgpui::Role.Status).aria_label(status).absolute().size(0.0));
    if s.standalone { return page; }
    var panel = kui_ui::div(ui);
    if inspector_w > 1.0 {
        let inner,title = s.inspector(ui,base,tint);
        panel = s.shell.inspector_panel(ui,shell,title,kui::ProIcon.Activity,inner);
    }
    let prev = s.shell.active_nav;
    let root = s.shell.app_shell_page(ui,page,true,shell,"Fieldwork","Alex Morgan","alex@fieldwork.co",[],[],panel.idx,inspector_w);
    let nav = s.shell.active_nav;
    if nav != prev || ui.was_clicked(kui_ui::eid_index(shell,100+nav)) {
        let names: const u8[:][9] = ["Thread","Inbox","Tasks","Memory","Schedules","Activity","Usage","Permissions","Settings"];
        if nav >= 0 && nav < names.len { s.emit(AgentActivityEvent.Navigate,names[nav]); }
    }
    root
}

var previews: AgentActivityScreen[24] = [AgentActivityScreen {};24];
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-activity:preview") { s = new(); }
    s.render(ui)
}
