
namespace kui_agent_memory;

import std;
import kgpui;
import math;
import engine.motion;
import engine.text;
import engine.geom;
import engine.draw;
import primitives.field;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

enum MemoryTab {
    Saved,
    Review,
}

enum MemorySourceKind {
    Told,
    Thread,
    Decision,
    File,
}

struct MemoryUseRecord {
    task: const u8[:],
    how: const u8[:],
    at: const u8[:],
}

struct MemorySource {
    kind: MemorySourceKind, at: const u8[:], quote: const u8[:] = "",
    question: const u8[:] = "", file: const u8[:] = "",
}
fn told(at: const u8[:]) -> MemorySource { MemorySource {kind:MemorySourceKind.Told,at:at} }
fn thread(at: const u8[:]) -> MemorySource { MemorySource {kind:MemorySourceKind.Thread,at:at} }
fn decision(at: const u8[:]) -> MemorySource { MemorySource {kind:MemorySourceKind.Decision,at:at} }
fn file_source(name: const u8[:], at: const u8[:]) -> MemorySource { MemorySource {kind:MemorySourceKind.File,at:at,file:name} }
fn with_quote(s: MemorySource, text: const u8[:]) -> MemorySource { MemorySource {quote:text,..s} }
fn with_question(s: MemorySource, text: const u8[:]) -> MemorySource { MemorySource {question:text,..s} }
fn use_record(task: const u8[:], how: const u8[:], at: const u8[:]) -> MemoryUseRecord {
    MemoryUseRecord {task:task,how:how,at:at}
}
struct AgentMemoryItem {
    id: const u8[:] = "", text: const u8[:] = "", project: const u8[:] = "",
    source: MemorySource = MemorySource {kind:MemorySourceKind.Told,at:""},
    uses: i64 = 0, used_at: const u8[:] = "", used_at_long: const u8[:] = "",
    used_in: MemoryUseRecord[..16] = [], review: bool = false, pinned: bool = false,
    generated: u8[..32] = [], original: u8[..4096] = [], edited: u8[..4096] = [],
}
fn item(id: const u8[:], text: const u8[:], source: MemorySource) -> AgentMemoryItem {
    AgentMemoryItem {id:id,text:text,source:source}
}
fn with_project(m: AgentMemoryItem, v: const u8[:]) -> AgentMemoryItem { AgentMemoryItem {project:v,..m} }
fn with_review(m: AgentMemoryItem, v: bool) -> AgentMemoryItem { AgentMemoryItem {review:v,..m} }
fn with_pinned(m: AgentMemoryItem, v: bool) -> AgentMemoryItem { AgentMemoryItem {pinned:v,..m} }
fn with_uses(m: AgentMemoryItem, n: i64, short: const u8[:], long: const u8[:]) -> AgentMemoryItem {
    AgentMemoryItem {uses:n,used_at:short,used_at_long:long,..m}
}
fn with_used_in(m: AgentMemoryItem, records: MemoryUseRecord[..16]) -> AgentMemoryItem {
    AgentMemoryItem {used_in:records,..m}
}
fn key_of(m: const AgentMemoryItem&) -> const u8[:] { if m.generated.len > 0 {m.generated[..]} else {m.id} }
fn value(m: const AgentMemoryItem&) -> const u8[:] {
    if m.edited.len > 0 {m.edited[..]} else if m.original.len > 0 {m.original[..]} else {m.text}
}
fn quote(m: const AgentMemoryItem&) -> const u8[:] { if m.original.len > 0 {m.original[..]} else {m.source.quote} }
fn default_memory_projects() -> const u8[:][..32] { ["Northwind","Platform","Evalkit"] }
fn default_agent_memories() -> AgentMemoryItem[..64] {
    [
        item(
            "lead-decision",
            "Lead with the decision, then the reasons – three lines or fewer",
            thread("22 days ago").with_quote(
                "Give me the answer on line one, then two or three lines on why – never a wall of setup first.")).with_uses(34, "26m", "26 minutes ago").with_used_in([
            use_record(
                "Q3 board brief",
                "Opened with the recommendation in one sentence",
                "26 minutes ago"),
            use_record(
                "Vendor comparison",
                "Trimmed rationale to three short lines",
                "yesterday"),
        ]),
        item(
            "vienna-cet",
            "Works from Vienna – times in CET, nothing booked before 9:00",
            told("1 month ago").with_quote("I work from Vienna in CET – please keep mornings before 9:00 clear.")).with_uses(12, "5h", "5 hours ago").with_used_in([
            use_record(
                "Partner sync invite",
                "Proposed 10:00 CET instead of 08:30 CET",
                "5 hours ago"),
            use_record(
                "Design review",
                "Converted Pacific slots to CET",
                "4 days ago"),
        ]),
        item(
            "friday",
            "Nothing goes out to clients on a Friday afternoon",
            decision("16 days ago").with_question("Send the weekly update to Northwind now?").with_quote("Not on a Friday afternoon – Monday at 9:00.")).with_uses(6, "2d", "2 days ago").with_used_in([
            use_record(
                "Weekly update",
                "Held it until Monday 9:00",
                "2 days ago"),
            use_record(
                "Client dashboard",
                "Moved the launch email to Monday",
                "9 days ago"),
        ]),
        item(
            "euros-sign",
            "Prices in euros with the sign after the number: 1 240 €",
            file_source("writing-style.md", "19 days ago").with_quote("Format euro figures with a space before the symbol: 1 240 €.")).with_uses(9, "1d", "yesterday").with_used_in([use_record(
            "Renewal proposal",
            "Formatted line items as 1 240 €",
            "yesterday")]),
        item(
            "british-english",
            "Writes in British English – colour, organise, analyse",
            told("1 month ago").with_quote("Use British spelling in everything you draft for me – colour, organise, analyse.")).with_uses(21, "1h", "1 hour ago").with_used_in([use_record(
            "Northwind status note",
            "Drafted summary in British English",
            "1 hour ago")]),
        item(
            "priya-signoff",
            "Priya Shah signs off on anything that reaches Northwind's customers",
            thread("14 days ago").with_quote("Make sure Priya Shah signs off before anything customer-facing goes out to Northwind.")).with_project("Northwind").with_uses(8, "42m", "42 minutes ago").with_used_in([use_record(
            "Migration notice",
            "Routed draft to Priya Shah for sign-off",
            "42 minutes ago")]),
        item(
            "order-events-json",
            "Order events are JSON with a version field",
            decision("18 days ago").with_question("Publish v2 order events without a schema envelope?").with_quote("Keep order events as JSON and always include a top-level version field.")).with_project("Northwind").with_uses(5, "4h", "4 hours ago").with_used_in([use_record(
            "Webhook contract check",
            "Verified top-level version field on payload",
            "4 hours ago")]),
        item(
            "dashboard-830",
            "Their team opens the dashboard at 8:30 – the numbers are ready by 8:00",
            thread("12 days ago").with_quote("Northwind's standup opens the dashboard at 8:30, so have the numbers refreshed by 8:00.")).with_project("Northwind").with_uses(3, "3d", "3 days ago").with_used_in([use_record(
            "Daily rollup schedule",
            "Finished warehouse sync at 07:48 CET",
            "3 days ago")]),
        item(
            "staging-tests",
            "Staging gets a deploy only once every test passes – no skipping, not even for a hotfix",
            told("3 weeks ago").with_quote("Never deploy to staging with a failing check – not even for an urgent hotfix.")).with_project("Platform").with_uses(14, "6m", "6 minutes ago").with_used_in([use_record(
            "Hotfix #418",
            "Waited for integration suite before deploying",
            "6 minutes ago")]),
        item(
            "api-v1-clients",
            "Two clients still call API v1 – write to them before anything changes",
            file_source("v1-traffic.csv", "9 days ago").with_quote("lumen-prod and hartmann-sync still send daily traffic to /v1/orders.")).with_project("Platform").with_uses(2, "3h", "3 hours ago").with_used_in([use_record(
            "API deprecation plan",
            "Added advance notice task for two v1 callers",
            "3 hours ago")]),
        item(
            "scores-one-decimal",
            "Scores show one decimal – 87.4, never 87.38",
            decision("11 days ago").with_question("Show two decimals in benchmark score tables?").with_quote("Stick to one decimal – 87.4, never 87.38.")).with_project("Evalkit").with_uses(4, "2d", "2 days ago").with_used_in([use_record(
            "Weekly benchmark report",
            "Rounded pass rates to one decimal place",
            "2 days ago")]),
        // Two candidate memories waiting under "To review"
        item(
            "review-invoices-pdf",
            "Invoices for Northwind go to finance@northwind.co as PDF attachments, never links",
            thread("18 minutes ago").with_quote(
                "Send Northwind's invoices straight to finance@northwind.co as attached PDFs – links get stripped.")).with_project("Northwind").with_review(true),
        item(
            "review-pr-bullets",
            "Pull request summaries stay under five bullets with a short test section",
            thread("2 hours ago").with_quote("Keep PR descriptions under five bullets and end with how you tested it.")).with_review(true),
    ]
}

enum AgentMemoryEvent { Select, Create, Change, Forget, Restore, Keep, OpenSource, Navigate }
struct Event {
    kind: AgentMemoryEvent, index: i64 = -1, nav: const u8[:] = "",
}
enum Undo { None, Forgotten, Kept }
struct AgentMemoryScreen {
    id_str: const u8[:] = "agent-memory",
    shell: kui::AppShell = kui::AppShell {id_str:"memory-shell",preset:kui::AppShellPreset.Agent,active_nav:3,sidebar_width:272.0,panel_width:352.0,side_cards:false},
    workspace: const u8[:] = "Fieldwork", user_name: const u8[:] = "Alex Morgan", email: const u8[:] = "alex@fieldwork.co",
    inbox_count: i64 = 5,
    standalone: bool = false, loading: bool = false, empty: bool = false,
    tab: MemoryTab = MemoryTab.Saved, projects: const u8[:][..32] = [], memories: AgentMemoryItem[..64] = [],
    selected: i64 = -1, synced: i64 = -2, collapsed: u64[..97] = [],
    composer_open: bool = false, composer_scope: const u8[:] = "", composer_scope_menu: bool = false, panel_scope_menu: bool = false,
    search: kui::Field = kui::Field {height:28.0}, composer: kui::Field = kui::Field {height:28.0},
    editor: kui::Field = kui::Field {mode:kui::InputMode.Multi,height:66.0},
    undo_action: Undo = Undo.None, undo_item: AgentMemoryItem = AgentMemoryItem {}, undo_index: i64 = -1,
    recall_key: u64 = 0, recalled_at: f64 = -2.0, next_seq: i64 = 1, epoch: f64 = -1.0,
    events: Event[..16] = [], undo_message: u8[..4200] = [],
}
fn new(id: const u8[:] = "agent-memory") -> AgentMemoryScreen {
    AgentMemoryScreen {id_str:id,projects:default_memory_projects(),memories:default_agent_memories(),selected:2}
}
fn with_memories(s: AgentMemoryScreen, items: AgentMemoryItem[..64]) -> AgentMemoryScreen {
    AgentMemoryScreen {memories:items,selected:if items.len > 0 {0} else {-1},synced:-2,undo_action:Undo.None,..s}
}
fn with_projects(s: AgentMemoryScreen, names: const u8[:][..32]) -> AgentMemoryScreen { AgentMemoryScreen {projects:names,..s} }
fn with_default_tab(s: AgentMemoryScreen, tab: MemoryTab) -> AgentMemoryScreen { AgentMemoryScreen {tab:tab,..s} }
fn with_workspace(s: AgentMemoryScreen, name: const u8[:]) -> AgentMemoryScreen { AgentMemoryScreen {workspace:name,..s} }
fn with_user(s: AgentMemoryScreen, name: const u8[:], email: const u8[:]) -> AgentMemoryScreen { AgentMemoryScreen {user_name:name,email:email,..s} }
fn with_inbox_count(s: AgentMemoryScreen, count: i64) -> AgentMemoryScreen { AgentMemoryScreen {inbox_count:count,..s} }
fn with_standalone(s: AgentMemoryScreen, flag: bool) -> AgentMemoryScreen { AgentMemoryScreen {standalone:flag,..s} }
fn with_loading(s: AgentMemoryScreen, flag: bool) -> AgentMemoryScreen { AgentMemoryScreen {loading:flag,..s} }
fn with_empty(s: AgentMemoryScreen, flag: bool) -> AgentMemoryScreen { AgentMemoryScreen {empty:flag,..s} }
fn set_empty(s: AgentMemoryScreen&, flag: bool) { s.empty = flag; }
fn set_loading(s: AgentMemoryScreen&, flag: bool) { s.loading = flag; }
fn index_of(s: const AgentMemoryScreen&, id: const u8[:]) -> i64 {
    for i in 0..s.memories.len { if s.memories[i].key_of() == id { return i; } }
    -1
}
fn with_selected(s: AgentMemoryScreen, id: const u8[:]) -> AgentMemoryScreen {
    let i = s.index_of(id);
    let sh = kui::AppShell {panel_open:i>=0,..s.shell};
    AgentMemoryScreen {shell:sh,selected:i,synced:-2,..s}
}
fn selected_id(s: const AgentMemoryScreen&) -> const u8[:] {
    if s.selected >= 0 && s.selected < s.memories.len {s.memories[s.selected].key_of()} else {""}
}
fn format_compact_uses(n: i64) -> u8[>..] {
    if n < 1000 { return str(n," ×"); }
    let unit = if n < 1000000 {1000} else {1000000};
    let tenths = (10*n+unit/2)/unit;
    str(tenths/10,".",tenths%10,if unit == 1000 {"K ×"} else {"M ×"})
}
fn matches(m: const AgentMemoryItem&, tab: MemoryTab, q: const u8[:]) -> bool {
    if m.review != (tab == MemoryTab.Review) { return false; }
    q.len == 0 || kui::contains_ci(m.value(),q) || kui::contains_ci(m.project,q)
        || kui::contains_ci(m.source.file,q) || kui::contains_ci(m.quote(),q)
}
struct MemoryGroup { name: const u8[:], rows: i64[..64] = [] }
fn filter_and_group_memories(items: const AgentMemoryItem[:], projects: const (const u8[:])[:], tab: MemoryTab, query: const u8[:]) -> MemoryGroup[..64] {
    let q = trim(query);
    var names: const u8[:][..97] = [""];
    for name in projects { if name.len > 0 { names.push(name); } }
    for i in 0..items.len {
        let name = items[i].project;
        var known = false;
        for n in names { if n == name { known = true; break; } }
        if !known { names.push(name); }
    }
    var result: MemoryGroup[..64] = [];
    for name in names {
        var group = MemoryGroup {name:name};
        for pinned in [true,false] {
            for i in 0..items.len {
                let m .= items[i];
                if m.project == name && m.pinned == pinned && m.matches(tab,q) { group.rows.push(i); }
            }
        }
        if group.rows.len > 0 { result.push(group); }
    }
    result
}
fn is_collapsed(s: const AgentMemoryScreen&, name: const u8[:]) -> bool {
    let key = kui_ui::eid_hash(name);
    for k in s.collapsed { if k == key { return true; } }
    false
}
fn toggle_group(s: AgentMemoryScreen&, name: const u8[:]) {
    let key = kui_ui::eid_hash(name);
    for i in 0..s.collapsed.len {
        if s.collapsed[i] == key {
            s.collapsed[i] = s.collapsed[s.collapsed.len-1];
            s.collapsed.resize(s.collapsed.len-1);
            return;
        }
    }
    if s.collapsed.len < 97 { s.collapsed.push(key); }
}
fn visible_ids(s: const AgentMemoryScreen&) -> i64[..64] {
    var rows: i64[..64] = [];
    if s.empty { return rows; }
    let groups = filter_and_group_memories(s.memories,s.projects,s.tab,s.search.value());
    for group_index in 0..groups.len { let group_data .= groups[group_index]; if !s.is_collapsed(group_data.name) { rows.append(group_data.rows); } }
    rows
}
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
fn action(base: u64, name: const u8[:]) -> u64 { kui_ui::eid_child(base,name) }
fn hit(ui: const kui_ui::Ui&, base: u64, name: const u8[:]) -> bool { ui.was_clicked(action(base,name)) }
fn row_id(base: u64, id: const u8[:]) -> u64 { action(action(base,"rows"),id) }
fn emit(s: AgentMemoryScreen&, kind: AgentMemoryEvent, idx: i64, name: const u8[:] = "") {
    if s.events.len < 16 { s.events.push(Event {kind:kind,index:idx,nav:name}); }
}
fn select_memory(s: AgentMemoryScreen&, idx: i64, open: bool = true) {
    if idx < 0 || idx >= s.memories.len { return; }
    s.selected = idx;
    s.synced = -2;
    s.panel_scope_menu = false;
    if open { s.shell.panel_open = true; }
    s.emit(AgentMemoryEvent.Select,idx);
}
fn sync_editor(s: AgentMemoryScreen&) {
    if s.synced == s.selected { return; }
    s.synced = s.selected;
    s.editor.set_value(if s.selected >= 0 {s.memories[s.selected].value()} else {""});
}
fn switch_tab(s: AgentMemoryScreen&, tab: MemoryTab) {
    s.tab = tab;
    let ids = s.visible_ids();
    for i in ids { if i == s.selected { return; } }
    s.selected = if ids.len == 0 {-1} else {ids[0]};
    s.synced = -2;
    s.panel_scope_menu = false;
}
fn navigate(s: AgentMemoryScreen&, delta: i64) {
    let ids = s.visible_ids();
    if ids.len == 0 { return; }
    var pos = -1;
    for i in 0..ids.len { if ids[i] == s.selected { pos = i; } }
    let next = if delta > 1 {ids.len-1} else if pos < 0 || delta < -1 {0} else {min(ids.len-1,max(0,pos+delta))};
    s.select_memory(ids[next]);
}
fn recall(s: AgentMemoryScreen&, id: const u8[:], zh: bool = false) {
    let i = s.index_of(id);
    if i < 0 { return; }
    s.recall_key = kui_ui::eid_hash(id);
    s.recalled_at = kui_ui::now_secs();
    let m .= s.memories[i];
    m.uses = min(4294967295,m.uses+1);
    m.used_at = if zh {"刚刚"} else {"now"};
    m.used_at_long = if zh {"刚刚"} else {"just now"};
}
fn reserve_index(s: AgentMemoryScreen&, index: i64) {
    s.memories.push(AgentMemoryItem {});
    var i = s.memories.len-1;
    while i > index { s.memories[i] = s.memories[i-1]; i -= 1; }
    s.selected = index;
    s.synced = -2;
}
fn submit_composer(s: AgentMemoryScreen&, zh: bool) -> bool {
    let raw = trim(s.composer.value());
    if raw.len == 0 || s.memories.len >= 64 { return false; }
    var m = AgentMemoryItem {project:s.composer_scope,source:told(if zh {"刚刚"} else {"just now"})};
    m.original.append(raw);
    while true {
        m.generated.resize(0);
        m.generated.append(str("mem-new-",s.next_seq));
        s.next_seq += 1;
        if s.index_of(m.generated[..]) < 0 { break; }
    }
    s.reserve_index(0);
    s.memories[0] = m;
    s.tab = MemoryTab.Saved;
    s.empty = false;
    s.composer_scope_menu = false;
    s.composer.set_value("");
    s.shell.panel_open = true;
    s.emit(AgentMemoryEvent.Create,0);
    true
}
fn forget_memory(s: AgentMemoryScreen&, pos: i64, zh: bool = false) {
    if pos < 0 || pos >= s.memories.len { return; }
    s.undo_item = s.memories[pos];
    s.undo_index = pos;
    s.undo_action = Undo.Forgotten;
    s.undo_message.resize(0);
    s.undo_message.append(if s.undo_item.review {if zh {"已跳过 · "} else {"Dismissed · "}} else {if zh {"已遗忘 · "} else {"Forgotten · "}});
    s.undo_message.append(s.undo_item.value()[..min(4096,s.undo_item.value().len)]);
    for i in pos+1..s.memories.len { s.memories[i-1] = s.memories[i]; }
    s.memories.resize(s.memories.len-1);
    if s.selected == pos {
        let visible = s.visible_ids();
        s.selected = if visible.len > 0 {visible[0]} else {-1};
        s.panel_scope_menu = false;
        s.synced = -2;
    } else if s.selected > pos {
        s.selected -= 1;
        if s.synced >= 0 { s.synced -= 1; }
    }
    s.emit(AgentMemoryEvent.Forget,pos);
}
fn keep_memory(s: AgentMemoryScreen&, i: i64, zh: bool = false) {
    if i < 0 || i >= s.memories.len || !s.memories[i].review { return; }
    s.memories[i].review = false;
    s.undo_action = Undo.Kept;
    s.undo_item = s.memories[i];
    s.undo_message.resize(0);
    s.undo_message.append(if zh {"已保留——智能体此后将使用该记忆"} else {"Kept – it uses this from now on"});
    s.emit(AgentMemoryEvent.Keep,i);
    s.emit(AgentMemoryEvent.Change,i);
}
fn apply_undo(s: AgentMemoryScreen&) {
    if s.undo_action == Undo.Forgotten {
        if s.memories.len >= 64 { return; }
        let pos = min(s.undo_index,s.memories.len);
        let restored = s.undo_item;
        s.reserve_index(pos);
        s.memories[pos] = restored;
        s.emit(AgentMemoryEvent.Restore,pos);
    } else if s.undo_action == Undo.Kept {
        let i = s.index_of(s.undo_item.key_of());
        if i >= 0 { s.memories[i].review = true; s.emit(AgentMemoryEvent.Change,i); }
    }
    s.undo_action = Undo.None;
}
fn toggle_pin(s: AgentMemoryScreen&, i: i64) {
    if i < 0 || i >= s.memories.len { return; }
    s.memories[i].pinned = !s.memories[i].pinned;
    s.emit(AgentMemoryEvent.Change,i);
}
fn set_memory_scope(s: AgentMemoryScreen&, idx: i64, project: const u8[:]) {
    if idx >= 0 && idx < s.memories.len && s.memories[idx].project != project {
        s.memories[idx].project = project;
        s.emit(AgentMemoryEvent.Change,idx);
    }
    s.panel_scope_menu = false;
}
fn commit_edit(s: AgentMemoryScreen&) {
    let i = s.selected;
    if i < 0 { return; }
    let next = trim(s.editor.value());
    if next.len > 0 && next != s.memories[i].value() {
        s.memories[i].edited.resize(0);
        s.memories[i].edited.append(next);
        s.emit(AgentMemoryEvent.Change,i);
    }
    s.synced = -2;
}
fn search_w(s: const AgentMemoryScreen&, w: f32) -> f32 {
    if w >= 560.0 {204.0} else if w >= 460.0 {132.0} else {
        max(60.0,min(132.0,w-(if s.standalone {228.0} else {251.0})))
    }
}
fn composer_w(w: f32) -> f32 { if w < 560.0 {max(1.0,w-62.0)} else {w-304.0} }
fn open_composer(s: AgentMemoryScreen&, open: bool) -> u64 {
    s.composer_open = open;
    s.composer_scope_menu = false;
    if open {editor_id(s.composer)} else {kui_ui::eid_hash(s.id_str)}
}
fn update(s: AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, w: f32, show_panel: bool) {
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open {
        if ui.key_pressed_named("Escape") { s.shell.cmd_open = false; s.shell.user_menu_open = false; s.shell.ws_menu_open = false; }
        return;
    }
    if s.edit_fields(ui,base,w,show_panel) { return; }
    if hit(ui,base,"undo") { s.apply_undo(); return; }
    if hit(ui,base,"tab-saved") { s.switch_tab(MemoryTab.Saved); return; }
    if hit(ui,base,"tab-review") { s.switch_tab(MemoryTab.Review); return; }
    if hit(ui,base,"remember") { ui.set_focus(s.open_composer(!s.composer_open),true); return; }
    if hit(ui,base,"empty-new") { ui.set_focus(s.open_composer(true),true); return; }
    if hit(ui,base,"clear") || hit(ui,base,"clear-empty") { s.search.set_value(""); ui.set_focus(base,true); return; }
    if hit(ui,base,"cancel") { ui.set_focus(s.open_composer(false),true); return; }
    if hit(ui,base,"comp-scope") { s.composer_scope_menu = !s.composer_scope_menu; s.panel_scope_menu = false; return; }
    if hit(ui,base,"panel-scope") { s.panel_scope_menu = !s.panel_scope_menu; s.composer_scope_menu = false; return; }
    if s.choose_scope(ui,base) { return; }
    var committed = false;
    for ev in ui.events { if ev.kind == kui_ui::UiEventKind.TextInput { committed = true; } }
    for ev in ui.events {
        if ev.ctrl || ev.meta || ev.alt { continue; }
        if ev.kind != kui_ui::UiEventKind.KeyDown && ev.kind != kui_ui::UiEventKind.TextInput { continue; }
        let key = ui.event_key_name(ev);
        if committed && ev.kind == kui_ui::UiEventKind.KeyDown && key.len == 1 { continue; }
        let cp = ev.codepoint;
        if key == "/" || cp == 47 { ui.set_focus(editor_id(s.search),true); return; }
        if key == "n" || key == "N" || cp == 110 || cp == 78 { ui.set_focus(s.open_composer(true),true); return; }
        if key == "Escape" {
            if s.composer_open { ui.set_focus(s.open_composer(false),true); } else { s.search.set_value(""); }
            return;
        }
        if s.empty { continue; }
        if key == "j" || key == "J" || key == "Down" || cp == 106 || cp == 74 { s.navigate(1); }
        if key == "k" || key == "K" || key == "Up" || cp == 107 || cp == 75 { s.navigate(-1); }
        if key == "Home" { s.navigate(-2); }
        if key == "End" { s.navigate(2); }
        if key == "Enter" || key == "Return" { s.select_memory(s.selected); }
        if key == "p" || key == "P" || cp == 112 || cp == 80 { s.toggle_pin(s.selected); }
        if key == "r" || key == "R" || cp == 114 || cp == 82 { s.recall(s.selected_id(),ui.chinese); }
        if key == "Delete" || key == "Backspace" { s.forget_memory(s.selected,ui.chinese); return; }
    }
}

fn choose_scope(s: AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64) -> bool {
    if s.composer_scope_menu || s.panel_scope_menu {
        for i in 0..s.projects.len+1 {
            let scope = if i == 0 {""} else {s.projects[i-1]};
            if s.composer_scope_menu && ui.was_clicked(kui_ui::eid_index(base,100+i)) {
                s.composer_scope = scope;
                s.composer_scope_menu = false;
                ui.set_focus(editor_id(s.composer),true);
                return true;
            }
            if s.panel_scope_menu && ui.was_clicked(kui_ui::eid_index(base,200+i)) {
                s.set_memory_scope(s.selected,scope);
                return true;
            }
        }
        if ui.key_pressed_named("Escape") { s.panel_scope_menu = false; s.composer_scope_menu = false; return true; }
        if ui.clicked_eid != 0 { s.composer_scope_menu = false; s.panel_scope_menu = false; }
    }
    false
}
fn edit_fields(s: AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, w: f32, show_panel: bool) -> bool {
    let comp = s.composer_open && (active(s.composer,ui) || hit(ui,base,"save"));
    let searching = !comp && active(s.search,ui);
    let editing = show_panel && !s.loading && !s.empty && s.selected >= 0 && active(s.editor,ui);
    var submit = false;
    if editing {
        for ev in ui.events {
            if ev.kind != kui_ui::UiEventKind.KeyDown || ev.shift { continue; }
            let key = ui.event_key_name(ev);
            if key == "Return" || key == "Enter" { submit = true; }
        }
    }
    let sw = s.search_w(w)-58.0;
    let pw = s.shell.panel_width-44.0;
    if comp { submit = s.composer.field_input(ui,composer_w(w)); }
    else if searching { let _ = s.search.field_input(ui,sw); }
    else if editing && !submit { let _ = s.editor.field_input(ui,pw); }
    if comp {
        if submit || hit(ui,base,"save") { let _ = s.submit_composer(ui.chinese); }
        else if ui.key_pressed_named("Escape") { ui.set_focus(s.open_composer(false),true); }
        return true;
    }
    if searching {
        if ui.key_pressed_named("Escape") { s.search.set_value(""); ui.set_focus(base,true); }
        return true;
    }
    if editing {
        if ui.key_pressed_named("Escape") { s.synced = -2; ui.set_focus(base,true); }
        else if submit { s.commit_edit(); ui.set_focus(base,true); }
        return true;
    }
    if s.loading { return true; }
    if !s.empty {
        let groups = filter_and_group_memories(s.memories,s.projects,s.tab,s.search.value());
        for group_index in 0..groups.len { let group_data .= groups[group_index];
            if ui.was_clicked(action(action(base,"groups"),group_data.name)) { s.toggle_group(group_data.name); return true; }
        }
        for i in 0..s.memories.len {
            let id = row_id(base,s.memories[i].key_of());
            if ui.was_clicked(id) { s.select_memory(i); return true; }
            if hit(ui,id,"keep") { s.keep_memory(i,ui.chinese); return true; }
            if hit(ui,id,"drop") { s.forget_memory(i,ui.chinese); return true; }
        }
        if show_panel && s.selected >= 0 {
            if hit(ui,base,"source") { s.emit(AgentMemoryEvent.OpenSource,s.selected); return true; }
            if hit(ui,base,"pin") { s.toggle_pin(s.selected); return true; }
            if hit(ui,base,"forget") { s.forget_memory(s.selected,ui.chinese); return true; }
            if hit(ui,base,"keep") { s.keep_memory(s.selected,ui.chinese); return true; }
        }
    }
    false
}

fn active(f: const kui::Field&, ui: const kui_ui::Ui&) -> bool {
    if ui.is_focused(editor_id(f)) || f.editor.dragging { return true; }
    let box = ui.bounds_of(action(f.id,"shell"));
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.MouseDown && box.contains(kui_ui::point(ev.x,ev.y)) { return true; }
    }
    false
}
fn color_for(s: const AgentMemoryScreen&, name: const u8[:]) -> kgpui::Hsla {
    let p = kui::pro_palette();
    let colors: kgpui::Hsla[6] = [p.blue,p.green,p.orange,p.teal,p.amber,p.pink];
    for i in 0..s.projects.len { if s.projects[i] == name { return colors[i%6]; } }
    p.blue
}
fn icon(k: MemorySourceKind) -> kui::ProIcon {
    match k {
        Told => kui::ProIcon.User, Thread => kui::ProIcon.Thread,
        Decision => kui::ProIcon.Inbox, File => kui::ProIcon.PageDoc,
    }
}
fn source_name(src: const MemorySource&, ui: const kui_ui::Ui&, mode: i64) -> const u8[:] {
    if mode == 0 {
        return match src.kind {
            Told => kui::tr(ui,"You","你告知"), Thread => kui::tr(ui,"Thread","会话"),
            Decision => kui::tr(ui,"Decision","决策"), File => if src.file.len > 0 {src.file} else {kui::tr(ui,"File","文件")},
        };
    }
    if mode == 1 {
        return match src.kind {
            Told => kui::tr(ui,"You told it","由你直接告知"), Thread => kui::tr(ui,"From the Thread","来自会话"),
            Decision => kui::tr(ui,"From a decision","来自收件箱决策"), File => if src.file.len > 0 {src.file} else {kui::tr(ui,"From a file","来自文件")},
        };
    }
    match src.kind {
        Told => kui::tr(ui,"You told it","由你直接告知"), Thread => kui::tr(ui,"You, in the Thread","你，在会话中"),
        Decision => kui::tr(ui,"You, in the Inbox","你，在收件箱中"), File => if src.file.len > 0 {src.file} else {kui::tr(ui,"Workspace file","工作区文件")},
    }
}
fn editable(f: kui::Field&, ui: kui_ui::Ui&, w: f32) -> kui_ui::El {
    var ed = kgpui::Editor {..};
    var layout = kgpui::TextLayout {..};
    kui::restore_buffer(f.editor,ed);
    let multi = f.mode == kui::InputMode.Multi;
    kui::field_shape(layout,ed,multi,max(1.0,w),false);
    if multi { f.height = min(232.0,max(43.0,layout.lines.len*21.0+22.0)); }
    f.editor.focused = ui.is_focused(editor_id(f));
    f.field_text(ui,ed,layout,max(1.0,w),ui.reduced_motion)
}
fn header(s: AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let compact = w < 560.0;
    let mobile = !s.standalone && ui.viewport_w < 680.0;
    var review = 0;
    if !s.empty { for i in 0..s.memories.len { if s.memories[i].review { review += 1; } } }
    let saved = if s.empty {0} else {s.memories.len-review};
    let pad_r: f32 = if !s.standalone && !s.shell.panel_open && ui.viewport_w >= 860.0 {48.0} else {12.0};
    var head = kui_ui::div(ui).w_full().h(48.0).flex_none().pl(if mobile {44.0} else {20.0}).pr(pad_r)
        .border_b_1().border_color(p.line_soft).flex_row().items_center().gap(if compact {8.0} else {12.0});
    if w >= 460.0 {
        var title = kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0)
            .child(label(ui,kui::tr(ui,"Memory","记忆"),13.0,p.ink).font_medium());
        if !compact { title = title.child(label(ui,str(saved),13.0,p.faint)); }
        head = head.child(title);
    }
    let tabs = action(base,"tabs");
    let active = s.tab == MemoryTab.Review;
    let selection = action(base,if active {"tab-review"} else {"tab-saved"});
    var strip = kui_ui::div(ui).id_u64(tabs).relative().flex_row().items_center().gap(2.0).flex_none()
        .child(kui::pro_pill_indicator(ui,tabs,selection,8.0,p.chip,p.line.opacity(0.0),false));
    for i in 0..2 {
        let name = if i == 0 {kui::tr(ui,"Saved","已保存")} else if w < 340.0 {kui::tr(ui,"Review","待审")} else {kui::tr(ui,"To review","待审核")};
        let on = (i == 1) == active;
        var tab = button(ui,action(base,if i == 0 {"tab-saved"} else {"tab-review"}),name)
            .h(28.0).px_pad(if w < 350.0 {4.0} else {8.0}).gap(6.0).role(kgpui::Role.Tab).selected(on)
            .child(label(ui,name,13.0,if on {p.ink} else {p.muted}).font_medium());
        if i == 1 && review > 0 { tab = tab.child(label(ui,str(review),11.0,p.amber_ink).min_w(18.0).px_pad(5.0).text_center().rounded(4.0).bg(p.amber_soft)); }
        strip = strip.child(tab);
    }
    let width = s.search_w(w);
    let focused = ui.is_focused(editor_id(s.search));
    var field = kui_ui::div(ui).id_u64(action(s.search.id,"shell")).cursor_text().w(width).h(28.0).min_w_0().px_pad(8.0)
        .flex_row().items_center().gap(6.0).rounded(8.0).bg(if focused {p.card} else {p.chip}).border_1()
        .border_color(if focused {p.line_strong} else {p.line.opacity(0.0)}).overflow_hidden()
        .child(kui::pro_icon(ui,kui::ProIcon.Search,14.0,p.faint).flex_none())
        .child(s.search.editable(ui,width-58.0));
    if s.search.value().len > 0 {
        field = field.child(button(ui,action(base,"clear"),kui::tr(ui,"Clear search","清除搜索"))
            .size(16.0).child(kui::pro_icon(ui,kui::ProIcon.Close,11.0,p.faint)));
    }
    let add = kui::tr(ui,"Remember","记住");
    var btn = button(ui,action(base,"remember"),add).h(28.0).gap(6.0).border_1().border_color(p.line_strong)
        .bg(p.card).expanded(s.composer_open).child(kui::pro_icon(ui,kui::ProIcon.Plus,14.0,p.muted));
    if compact { btn = btn.w(28.0); }
    else { btn = btn.pl(8.0).pr(10.0).child(label(ui,add,13.0,p.ink).font_medium()); }
    head.child(strip).child(kui_ui::div(ui).flex_1().min_w_0()).child(field).child(btn)
}
fn scope_button(s: const AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, composer: bool, project: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let all = project.len == 0;
    let name = if all {kui::tr(ui,"Everywhere","全局适用")} else {project};
    button(ui,action(base,if composer {"comp-scope"} else {"panel-scope"}),name).h(28.0).px_pad(8.0)
        .gap(if composer {5.0} else {6.0}).max_w(if composer {144.0} else {s.shell.panel_width-126.0})
        .expanded(if composer {s.composer_scope_menu} else {s.panel_scope_menu})
        .child(kui::pro_icon(ui,if all {kui::ProIcon.Globe} else {kui::ProIcon.Folder},14.0,if all {p.muted} else {s.color_for(project)}))
        .child(label(ui,name,if composer {12.5} else {13.0},if composer {p.muted} else {p.ink}).min_w_0().truncate())
        .child(kui::pro_icon(ui,kui::ProIcon.ChevronDown,12.0,p.faint))
}
fn scope_menu(s: const AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, composer: bool, project: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    var el = kui_ui::div(ui).p(4.0).flex_col().gap(1.0).rounded(8.0).border_1().border_color(p.line).bg(p.card);
    if composer { el = el.w(184.0).shadow_lg().id_u64(action(base,"comp-menu")).max_h(max(100.0,ui.viewport_h-200.0)).overflow_y_scroll(); }
    else { el = el.w_full(); }
    for i in 0..s.projects.len+1 {
        let name = if i == 0 {kui::tr(ui,"Everywhere","全局适用")} else {s.projects[i-1]};
        let checked = if i == 0 {project.len == 0} else {project == name};
        let id = kui_ui::eid_index(base,if composer {100+i} else {200+i});
        var row = button(ui,id,name).w_full().h(30.0).px_pad(8.0).gap(8.0).justify_start().selected(checked)
            .child(kui::pro_icon(ui,if i == 0 {kui::ProIcon.Globe} else {kui::ProIcon.Folder},14.0,if i == 0 {p.muted} else {s.color_for(name)}))
            .child(label(ui,name,12.5,p.ink).flex_1().min_w_0().truncate());
        if checked { row = row.child(kui::pro_icon(ui,kui::ProIcon.Check,13.0,p.ink)); }
        el = el.child(row);
    }
    el
}
fn composer_view(s: AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let disabled = trim(s.composer.value()).len == 0 || s.memories.len >= 64;
    let small = w < 560.0;
    let input = kui_ui::div(ui).id_u64(action(s.composer.id,"shell")).cursor_text().h(28.0)
        .flex_row().items_center().gap(8.0).min_w_0()
        .child(kui::pro_icon(ui,kui::ProIcon.User,14.0,p.muted).flex_none())
        .child(s.composer.editable(ui,composer_w(w)));
    let buttons = kui_ui::div(ui).flex_row().items_center().gap(8.0).flex_none()
        .child(s.scope_button(ui,base,true,s.composer_scope))
        .child(command(ui,action(base,"cancel"),kui::tr(ui,"Cancel","取消"),kui::ProBtnStyle.Ghost))
        .child(command(ui,action(base,"save"),kui::tr(ui,"Save","保存"),kui::ProBtnStyle.Primary)
            .disabled(disabled).opacity(if disabled {0.4} else {1.0}));
    var box = kui_ui::div(ui).mt(8.0).ml(8.0).mr(8.0).py_pad(8.0).pl(12.0).pr(8.0)
        .rounded(8.0).bg(p.card).border_1().border_color(p.line_strong).gap(8.0);
    if small { box = box.flex_col().child(input.w_full()).child(buttons.justify_end()); }
    else { box = box.flex_row().items_center().child(input.flex_1()).child(buttons); }
    kui_ui::div(ui).w_full().flex_col().child(box)
}
fn sheen(s: const AgentMemoryScreen&, m: const AgentMemoryItem&, now: f64, reduced: bool) -> f32 {
    if reduced || s.recall_key != kui_ui::eid_hash(m.key_of()) { return -1.0; }
    let elapsed = (now-s.recalled_at) as f32;
    if elapsed < 0.0 || elapsed >= 1.6 {-1.0} else {elapsed/1.6}
}
fn right_label(ui: kui_ui::Ui&, text: const u8[:], width: f32, color: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(width).flex_none().items_end().justify_center().child(label(ui,text,12.0,color).max_w(width).truncate())
}
fn memory_row(s: const AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, i: i64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let m .= s.memories[i];
    let id = row_id(base,m.key_of());
    let compact = w < 560.0;
    let selected = s.selected == i;
    let h: f32 = if compact {52.0} else {40.0};
    let t = s.sheen(m,kui_ui::now_secs(),ui.reduced_motion);
    let warm = t >= 0.0 && 1.0-abs(t-0.42)*2.2 > 0.25;
    var row = kui_ui::div(ui).w_full().h(h).flex_none().relative().rounded(8.0).overflow_hidden()
        .bg(if selected {p.chip} else {kgpui::transparent_black()});
    if t >= 0.0 {
        ui.request_animation_frame();
        let bw = w-16.0;
        let band = max(80.0,bw*0.44);
        let x = -band+kui::pro_ease(t)*(bw+band*1.25);
        let fade = if t > 0.72 {(1.0-t)/0.28} else {1.0};
        row = row.child(kui_ui::div(ui).absolute().left(x).top(0.0).w(band).h(h)
            .bg_gradient(p.purple.opacity(0.0),p.purple.opacity(0.24*fade),0.0));
    }
    var name = kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0);
    if m.pinned { name = name.child(kui::pro_icon(ui,kui::ProIcon.Pin,12.0,p.muted).flex_none()); }
    name = name.child(label(ui,m.value(),13.0,if selected {p.ink} else {p.text}).flex_1().min_w_0().truncate());
    var face = kui_ui::div(ui).id_u64(id).role(kgpui::Role.ListBoxOption).aria_label(m.value()).selected(selected)
        .tab_index(0).focus_ring(p.focus).cursor_pointer().flex_1().min_w_0().h_full().flex_row().items_center().gap(12.0)
        .child(kui_ui::div(ui).w(16.0).items_center().justify_center().flex_none()
            .child(kui::pro_icon(ui,icon(m.source.kind),14.0,if warm {p.purple} else {p.muted}))).child(name);
    if w >= 720.0 { face = face.child(label(ui,m.source.source_name(ui,0),12.0,p.muted).w(92.0).truncate().flex_none()); }
    if !m.review {
        if !compact { face = face.child(right_label(ui,format_compact_uses(m.uses),46.0,if t >= 0.0 {p.ink} else {p.faint})); }
        face = face.child(right_label(ui,if m.used_at.len == 0 {"—"} else {m.used_at},30.0,if t >= 0.0 {p.ink} else {p.muted}));
    }
    var line = kui_ui::div(ui).size_full().px_pad(12.0).flex_row().items_center().gap(12.0).child(face);
    if !selected { line = line.hover_bg(p.hover); }
    if m.review {
        let drop = kui::tr(ui,"Don't keep","不保留");
        let keep = kui::tr(ui,"Keep","保留");
        line = line.child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
            .child(button(ui,action(id,"drop"),drop).h(24.0).px_pad(8.0).child(label(ui,drop,12.0,p.muted)))
            .child(button(ui,action(id,"keep"),keep).h(24.0).px_pad(8.0).bg(p.card).border_1().border_color(p.line_strong)
                .child(label(ui,keep,12.0,p.ink).font_medium())));
    }
    row.child(line)
}
fn list_body(s: const AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let groups = filter_and_group_memories(s.memories,s.projects,s.tab,s.search.value());
    if s.empty || groups.len == 0 {
        let query = !s.empty && trim(s.search.value()).len > 0;
        let review = s.tab == MemoryTab.Review;
        let title = if query {kui::tr(ui,"No matching memories","未找到匹配的记忆")} else if review {kui::tr(ui,"Nothing to review","暂无待审核记忆")} else {kui::tr(ui,"Nothing remembered yet","尚无已保存记忆")};
        let desc = if query {kui::tr(ui,"Try a different search or clear the filter.","请尝试其他关键词或清除筛选。")}
            else if review {kui::tr(ui,"New suggestions will appear here for your approval.","新的记忆建议将在这里等待审核。")}
            else {kui::tr(ui,"Memories come from your chats, decisions in the Inbox, files you share, or things you tell it directly.","记忆来自你的对话、收件箱决策、共享文件，或你直接告知智能体的偏好。")};
        var box = kui_ui::div(ui).w_full().flex_col().items_center().child(kui::pro_empty_state(ui,kui::ProIcon.Memory,title,desc));
        if query { box = box.child(command(ui,action(base,"clear-empty"),kui::tr(ui,"Clear search","清除搜索"),kui::ProBtnStyle.Secondary)); }
        else if !review { box = box.child(command(ui,action(base,"empty-new"),kui::tr(ui,"Remember","添加记忆"),kui::ProBtnStyle.Primary,kui::ProIcon.Plus)); }
        return box;
    }
    var tree = kui_ui::div(ui).w_full().p(8.0).pb(72.0).flex_col().gap(14.0);
    for group_index in 0..groups.len { let group_data .= groups[group_index];
        let key = action(action(base,"groups"),group_data.name);
        let open = !s.is_collapsed(group_data.name);
        let personal = group_data.name.len == 0;
        let title = if personal {kui::tr(ui,"About you","关于你")} else {group_data.name};
        let header = button(ui,key,title).expanded(open).w_full().h(34.0).mb(4.0).pl(12.0).pr(8.0).justify_start().gap(8.0).bg(p.ink.opacity(0.045)).hover_bg(p.ink.opacity(0.07))
            .child(kui::pro_icon(ui,if personal {kui::ProIcon.User} else {kui::ProIcon.Folder},14.0,if personal {p.purple} else {s.color_for(group_data.name)}))
            .child(label(ui,title,12.5,p.ink).font_medium().min_w_0().truncate())
            .child(label(ui,str(group_data.rows.len),11.5,p.muted).min_w(18.0).px_pad(5.0).rounded(5.0).bg(p.card).text_center())
            .child(kui_ui::div(ui).flex_1())
            .child(kui::pro_icon(ui,if open {kui::ProIcon.ChevronDown} else {kui::ProIcon.ChevronRight},12.0,p.faint));
        var group = kui_ui::div(ui).w_full().flex_none().flex_col().gap(2.0).child(header);
        let t = kui::pro_phase(ui,action(key,"visible"),open,0.24,0.24);
        if open || t > 0.002 {
            var rows = kui_ui::div(ui).w_full().flex_col().gap(2.0);
            for i in group_data.rows { rows = rows.child(s.memory_row(ui,base,i,w)); }
            let h: f32 = group_data.rows.len*(if w < 560.0 {54.0} else {42.0})-2.0;
            group = group.child(kui::pro_fold(ui,action(key,"fold"),t,h,rows).mt(-2.0*(1.0-t)));
        }
        tree = tree.child(group);
    }
    tree
}
fn prop(ui: kui_ui::Ui&, name: const u8[:], content: kui_ui::El) -> kui_ui::El {
    kui_ui::div(ui).w_full().min_h(28.0).flex_row().items_center()
        .child(label(ui,name,12.0,kui::pro_palette().muted).w(84.0).flex_none())
        .child(content.flex_1().min_w_0())
}
fn details(s: const AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, m: const AgentMemoryItem&) -> kui_ui::El {
    let p = kui::pro_palette();
    let scope = s.scope_button(ui,base,false,m.project);
    var properties = kui_ui::div(ui).w_full().flex_col().gap(2.0)
        .child(prop(ui,kui::tr(ui,"Applies to","适用范围"),kui_ui::div(ui).flex_row().items_center().child(scope)));
    let key = action(action(base,"panel-scope-fold"),m.key_of());
    let phase = kui::pro_phase(ui,key,s.panel_scope_menu,0.24,0.24);
    if s.panel_scope_menu || phase > 0.002 {
        properties = properties.child(kui::pro_fold(ui,action(key,"content"),phase,max(68.0,((s.projects.len+1) as f32)*31.0+12.0),
            s.scope_menu(ui,base,false,m.project)).mt(-2.0*(1.0-phase)));
    }
    let prefix: const u8[:] = if m.source.kind == MemorySourceKind.File && m.source.file.len > 0 {kui::tr(ui,"From ","来自 ")} else {""};
    let learned = kui_ui::div(ui).flex_row().items_center().gap(6.0)
        .child(kui::pro_icon(ui,icon(m.source.kind),14.0,p.muted).flex_none())
        .child(label(ui,str(prefix,m.source.source_name(ui,1)),13.0,p.ink).min_w_0().truncate())
        .child(label(ui,str("· ",m.source.at),13.0,p.faint).min_w_0().truncate());
    let times: u8[>..] = if m.uses == 0 {kui::tr(ui,"Not used yet","尚未使用")}
        else if m.uses == 1 {kui::tr(ui,"1 time","1 次")} else {str(m.uses,kui::tr(ui," times"," 次"))};
    var used = kui_ui::div(ui).flex_row().items_center().gap(5.0).child(label(ui,times,13.0,p.ink).flex_none());
    if m.used_at_long.len > 0 { used = used.child(label(ui,str(kui::tr(ui,"· last ","· 最近 "),m.used_at_long),13.0,p.faint).min_w_0().truncate()); }
    properties.child(prop(ui,kui::tr(ui,"Learned","学习来源"),learned)).child(prop(ui,kui::tr(ui,"Used","使用次数"),used))
}
fn provenance(m: const AgentMemoryItem&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var card = kui_ui::div(ui).ml(-6.0).mr(-6.0).pt(10.0).px_pad(10.0).pb(6.0).gap(6.0).flex_col().rounded(8.0).bg(p.chip);
    if m.source.question.len > 0 {
        card = card.child(kui_ui::paragraph_el(ui,m.source.question,w-8.0,12.0,16.0,p.muted));
    }
    if m.quote().len > 0 {
        card = card.child(kui_ui::div(ui).w_full().border_l_1().border_color(p.line_strong).pl(9.0)
            .child(kui_ui::paragraph_el(ui,m.quote(),w-19.0,13.0,20.0,p.text)));
    }
    card = card.child(kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0)
        .child(kui::pro_icon(ui,icon(m.source.kind),13.0,p.muted).flex_none())
        .child(label(ui,m.source.source_name(ui,2),12.0,p.muted).min_w_0().truncate())
        .child(label(ui,str("· ",m.source.at),12.0,p.faint).min_w_0().truncate())
        .child(kui_ui::div(ui).flex_1())
        .child(button(ui,action(base,"source"),kui::tr(ui,"Open","打开")).h(24.0).px_pad(6.0).gap(3.0)
            .child(label(ui,kui::tr(ui,"Open","打开"),12.0,p.muted)).child(kui::pro_icon(ui,kui::ProIcon.ChevronRight,11.0,p.faint))));
    kui_ui::div(ui).w_full().flex_col().gap(8.0).child(label(ui,kui::tr(ui,"Where it came from","记忆出处"),12.0,p.muted)).child(card)
}
fn usage(m: const AgentMemoryItem&, ui: kui_ui::Ui&, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var header = kui_ui::div(ui).flex_row().gap(6.0).items_center()
        .child(label(ui,kui::tr(ui,"Where it was used","使用记录"),12.0,p.muted));
    if m.used_in.len > 0 { header = header.child(label(ui,str(m.used_in.len),12.0,p.faint)); }
    var section = kui_ui::div(ui).w_full().flex_col().gap(8.0).child(header);
    if m.used_in.len == 0 {
        return section.child(kui_ui::paragraph_el(ui,kui::tr(ui,"Hasn't been recalled in a task yet.","尚未在具体任务中被调用。"),w,13.0,18.0,p.muted));
    }
    var card = kui_ui::div(ui).ml(-6.0).mr(-6.0).px_pad(10.0).py_pad(2.0).flex_col()
        .rounded(8.0).border_1().border_color(p.line).bg(p.card);
    for i in 0..m.used_in.len {
        let rec = m.used_in[i];
        var row = kui_ui::div(ui).w_full().py_pad(8.0).flex_row().gap(10.0).items_center();
        if i > 0 { row = row.border_t_1().border_color(p.line_soft); }
        card = card.child(row.child(kui_ui::div(ui).w(16.0).items_center().flex_none().child(kui::pro_icon(ui,kui::ProIcon.Tasks,13.0,p.muted)))
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
                .child(label(ui,rec.task,13.0,p.ink,20.0).font_medium().truncate())
                .child(kui_ui::paragraph_el(ui,str(rec.how," · ",rec.at),w-36.0,12.0,16.0,p.muted))));
    }
    section.child(card)
}
fn skeleton(ui: kui_ui::Ui&, w: f32, ms: f32, inspector: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    var el = kui_ui::div(ui).w_full().p(14.0).flex_col().gap(20.0);
    let count = if inspector {8} else {10};
    let line_h: f32 = if inspector {14.0} else {20.0};
    var i = 0;
    while i < count {
        let alpha: f32 = if ui.reduced_motion {0.52} else {0.5+0.26*cos((ms*0.00085+i*0.07)*TAU)};
        let width = (w-28.0)*(if i%3 == 0 {0.46} else if i%3 == 1 {0.8} else {0.64});
        let bar = kui_ui::div(ui).w(max(1.0,width)).h(line_h).rounded(4.0).bg(p.chip_hover.opacity(alpha));
        el = el.child(bar);
        i += 1;
    }
    el
}
fn inspector(s: AgentMemoryScreen&, ui: kui_ui::Ui&, base: u64, ms: f32) -> kui_ui::El,const u8[:] {
    let p = kui::pro_palette();
    let w = s.shell.panel_width-42.0;
    let title = kui::tr(ui,"Memory","记忆");
    if s.loading { return skeleton(ui,w,ms,true),title; }
    var body = kui_ui::div(ui).w_full().pt(12.0).px_pad(14.0).pb(20.0).flex_col().gap(20.0);
    if s.empty || s.selected < 0 || s.selected >= s.memories.len { return body,title; }
    let m .= s.memories[s.selected];
    if m.review {
        let note = kui::tr(ui,"Picked up while working – waits for your OK before it uses this.","工作中自动提取，经你确认后才会使用。");
        body = body.child(kui_ui::div(ui).w_full().flex_row().gap(8.0).items_start()
            .child(kui::pro_icon(ui,kui::ProIcon.Sparkles,13.0,p.amber_ink).flex_none())
            .child(kui_ui::paragraph_el(ui,note,w-21.0,12.0,16.0,p.muted)));
    }
    let focused = ui.is_focused(editor_id(s.editor));
    let field = s.editor.editable(ui,w-2.0);
    let edit = kui_ui::div(ui).id_u64(action(s.editor.id,"shell")).cursor_text().flex_row().flex_none().h(s.editor.height-8.0)
        .ml(-8.0).mr(-8.0).px_pad(8.0).py_pad(6.0).rounded(8.0).border_1()
        .border_color(if focused {p.line_strong} else {p.line.opacity(0.0)})
        .bg(if focused {p.card} else {kgpui::transparent_black()}).hover_bg(p.hover)
        .child(field);
    body = body.child(edit).child(s.details(ui,base,m)).child(m.provenance(ui,base,w)).child(m.usage(ui,w));
    var acts = kui_ui::div(ui).w_full().flex_row().items_center().gap(6.0);
    if m.review {
        acts = acts.justify_end()
            .child(command(ui,action(base,"forget"),kui::tr(ui,"Don't keep","不保留"),kui::ProBtnStyle.Ghost))
            .child(command(ui,action(base,"keep"),kui::tr(ui,"Keep","保留"),kui::ProBtnStyle.Primary));
    } else {
        acts = acts.justify_between()
            .child(command(ui,action(base,"forget"),kui::tr(ui,"Forget","遗忘"),kui::ProBtnStyle.Ghost,kui::ProIcon.Trash))
            .child(command(ui,action(base,"pin"),if m.pinned {kui::tr(ui,"Pinned","已置顶")} else {kui::tr(ui,"Pin","置顶")},
                if m.pinned {kui::ProBtnStyle.Secondary} else {kui::ProBtnStyle.Ghost},kui::ProIcon.Pin));
    }
    return body.child(acts),m.value();
}
fn render(s: AgentMemoryScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell = action(base,"shell");
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    if s.epoch < 0.0 { s.epoch = now; }
    let ms = ((now-s.epoch)*1000.0) as f32;
    s.events.resize(0);
    s.search.id = action(base,"search");
    s.search.placeholder = kui::tr(ui,"Search memory","搜索记忆");
    s.search.label = s.search.placeholder;
    s.composer.id = action(base,"composer");
    s.composer.placeholder = kui::tr(ui,"Remember something about you or a project…","记录一条关于你或项目的记忆…");
    s.composer.label = s.composer.placeholder;
    s.editor.id = action(base,"editor");
    s.editor.placeholder = kui::tr(ui,"What it remembers","记忆内容");
    s.editor.label = s.editor.placeholder;
    let side = if s.standalone {0.0} else {s.shell.page_sidebar_width(ui,shell)};
    let panel_w = if s.standalone {0.0} else {s.shell.page_panel_width(ui,shell)};
    let inset: f32 = if side == 0.0 {18.0} else if s.shell.panel_open && ui.viewport_w >= 860.0 {6.0} else {10.0};
    let w = if s.standalone {ui.viewport_w} else {max(1.0,ui.viewport_w-side-panel_w-inset)};
    let old_panel = s.shell.panel_open;
    s.update(ui,base,w,panel_w > 1.0);
    s.sync_editor();
    if old_panel != s.shell.panel_open || (s.loading && !ui.reduced_motion) { ui.request_animation_frame(); }
    if ui.reduced_motion || now-s.recalled_at >= 1.6 { s.recall_key = 0; }
    var page = kui_ui::div(ui).id_u64(base).role(kgpui::Role.Group).tab_index(0).relative().size_full().min_w_0().min_h_0()
        .overflow_hidden().flex_col().bg(p.panel).child(s.header(ui,base,w));
    let amount = kui::pro_phase(ui,action(base,"comp-open"),s.composer_open,0.24,0.24);
    if s.composer_open || amount > 0.002 {
        page = page.child(kui::pro_fold(ui,action(base,"comp-height"),amount,if w < 560.0 {90.0} else {54.0},s.composer_view(ui,base,w)));
    }
    var body = if s.loading {skeleton(ui,w,ms,false)} else {s.list_body(ui,base,w)};
    if !s.loading {
        let key = (if s.tab == MemoryTab.Review {1} else {0})+(if s.empty {2} else {0});
        body = kui::pro_view_transition(ui,action(base,"list-tx"),key,body);
    }
    page = page.child(kui_ui::div(ui).id_u64(action(base,"scroll")).flex_1().min_h_0().w_full()
        .overflow_y_scroll().flex_col().child(body.flex_none()));
    let popup = kui::pro_phase(ui,action(base,"comp-menu-motion"),s.composer_scope_menu,0.16,0.12);
    if s.composer_scope_menu || popup > 0.002 {
        let button_rect = ui.bounds_of(action(base,"comp-scope"));
        let root_rect = ui.bounds_of(base);
        let left = max(4.0,min(w-188.0,button_rect.origin.x+button_rect.size.width-root_rect.origin.x-184.0));
        let top = button_rect.origin.y-root_rect.origin.y+34.0-5.0*(1.0-popup);
        page = page.child(s.scope_menu(ui,base,true,s.composer_scope).absolute().left(left).top(top).opacity(popup).z_index(8));
    }
    let undo = kui::pro_phase(ui,action(base,"undo-show"),s.undo_action != Undo.None,0.20,0.16);
    if s.undo_action != Undo.None || undo > 0.002 {
        let width = max(1.0,min(420.0,w-32.0));
        page = page.child(kui_ui::div(ui).id_u64(action(base,"undo-banner")).absolute().left((w-width)*0.5).bottom(8.0+8.0*undo)
            .opacity(undo).w(width).h(36.0).pl(12.0).pr(4.0).rounded(8.0).bg(p.card).border_1().border_color(p.line_strong)
            .shadow_md().z_index(5).flex_row().items_center().gap(8.0)
            .child(label(ui,s.undo_message[..],13.0,p.ink).min_w_0().flex_1().truncate())
            .child(command(ui,action(base,"undo"),kui::tr(ui,"Undo","撤销"),kui::ProBtnStyle.Ghost)));
    }
    if s.standalone { return page; }
    var panel = kui_ui::div(ui);
    if panel_w > 1.0 {
        let content,title = s.inspector(ui,base,ms);
        panel = s.shell.inspector_panel(ui,shell,title,kui::ProIcon.Memory,content);
    }
    let n = s.inbox_count;
    let count = str(n);
    let items: kui::ShellNavItem[9] = [
        kui::ShellNavItem {id:"thread",label:kui::tr(ui,"Thread","会话"),icon:kui::ProIcon.Thread},
        kui::ShellNavItem {id:"inbox",label:kui::tr(ui,"Inbox","收件箱"),icon:kui::ProIcon.Inbox,badge:if n == 0 {""} else {count[..]}},
        kui::ShellNavItem {id:"tasks",label:kui::tr(ui,"Tasks","任务"),icon:kui::ProIcon.Tasks},
        kui::ShellNavItem {id:"memory",label:kui::tr(ui,"Memory","记忆"),icon:kui::ProIcon.Memory},
        kui::ShellNavItem {id:"schedules",label:kui::tr(ui,"Schedules","定时计划"),icon:kui::ProIcon.Calendar},
        kui::ShellNavItem {id:"activity",label:kui::tr(ui,"Activity","活动记录"),icon:kui::ProIcon.Activity},
        kui::ShellNavItem {id:"usage",label:kui::tr(ui,"Usage","用量统计"),icon:kui::ProIcon.UsageChart},
        kui::ShellNavItem {id:"permissions",label:kui::tr(ui,"Permissions","权限策略"),icon:kui::ProIcon.Shield},
        kui::ShellNavItem {id:"settings",label:kui::tr(ui,"Settings","设置"),icon:kui::ProIcon.Settings},
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup {heading:"",start_idx:0,count:4},
        kui::ShellNavGroup {heading:kui::tr(ui,"Workspace","工作区"),start_idx:4,count:5},
    ];
    let prev = s.shell.active_nav;
    let root = s.shell.app_shell_page(ui,page,true,shell,s.workspace,s.user_name,s.email,items,groups,panel.idx,panel_w);
    let nav = s.shell.active_nav;
    if nav != prev || ui.was_clicked(kui_ui::eid_index(shell,100+nav)) {
        let names: const u8[:][9] = ["Thread","Inbox","Tasks","Memory","Schedules","Activity","Usage","Permissions","Settings"];
        if nav >= 0 && nav < names.len { s.emit(AgentMemoryEvent.Navigate,-1,names[nav]); }
    }
    root
}
var previews: AgentMemoryScreen[24] = [AgentMemoryScreen {};24];
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-memory:preview") { s = new(); }
    s.render(ui)
}
