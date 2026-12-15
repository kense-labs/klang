// Agents — Agent roster screen with twinkling marks, 14-day run charts, Grid/List toggle,
// live interactive search, right-hand agent inspector, and `New agent` creation modal inside AppShell.
// Direct 1:1 pure-K source-to-source port of upstream KUI `registry/src/components/agents.rs`.

namespace kui_agents;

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

// --- Domain Enums & Data Models (Exact 1:1 with Rust `agents.rs`) ---

enum AgentRunStatus {
    Working,
    Idle,
    Paused,
}

enum AgentColor {
    Blue,
    Purple,
    Pink,
    Green,
    Amber,
    Teal,
}

enum AgentsViewMode {
    Grid,
    List,
}

enum AgentStatusFilter {
    All,
    Working,
    Idle,
    Paused,
}

enum AgentTaskState {
    Running,
    Done,
    Failed,
}

enum AgentModelPreset {
    Claude,
    Gpt,
    Gemini,
    Grok,
}

enum AgentsEventKind {
    Pause,
    Message,
    Create,
    Select,
    Navigate,
}

struct AgentsEvent {
    kind: AgentsEventKind = AgentsEventKind.Select,
    agent_id: u8[..32] = [],
    agent_name: u8[..48] = [],
    text: u8[..64] = [],
    paused: bool = false,
}

struct AgentRecentTask {
    title: u8[..80] = [],
    state: AgentTaskState = AgentTaskState.Done,
    at: u8[..24] = [],
}

struct AgentItem {
    id: u8[..32] = [],
    name: u8[..48] = [],
    role: u8[..96] = [],
    color: AgentColor = AgentColor.Blue,
    model: u8[..32] = [],
    status: AgentRunStatus = AgentRunStatus.Idle,
    has_doing: bool = false,
    doing: u8[..80] = [],
    has_last_run: bool = false,
    last_run: u8[..48] = [],
    runs: i32 = 0,
    cost: f32 = 0.0,
    daily: i32[14] = [0; 14],
    owner: u8[..40] = [],
    instructions: u8[..576] = [],
    skills: u8[..32][..6] = [],
    apps: u8[..24][..8] = [],
    recent: AgentRecentTask[..4] = [],
}

struct AgentsScreen {
    id_str: const u8[:] = "agents",
    shell: kui::AppShell = kui::AppShell { id_str: "agents-shell", .. },
    standalone: bool = false,
    agents: AgentItem[..24] = [],
    filter: AgentStatusFilter = AgentStatusFilter.All,
    view: AgentsViewMode = AgentsViewMode.Grid,
    selected_id: u8[..32] = [],
    focused_id: u8[..32] = [],
    expanded_instructions_id: u8[..32] = [],
    search_open: bool = false,
    search_editor: kui::Editor = kui::Editor { id: 0, .. },
    modal_open: bool = false,
    modal_focus_pending: bool = false,
    name_editor: kui::Editor = kui::Editor { id: 0, .. },
    role_editor: kui::Editor = kui::Editor { id: 0, .. },
    draft_model: AgentModelPreset = AgentModelPreset.Claude,
    draft_color: AgentColor = AgentColor.Blue,
    created_seq: i64 = 0,
    fresh_agent_id: u8[..32] = [],
    fresh_agent_at: f64 = -10.0,
    chart_opened_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
    clock_start: f64 = 0.0,
    measured_width: f32 = 388.0,
    editors_init: bool = false,
    events: AgentsEvent[..8] = [],
}

// --- UTF-8-Safe Bounded Buffer & String Helpers ---

fn utf8_trunc_len(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xC0) == 0x80 {
        n -= 1;
    }
    n
}

fn set24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); let n = utf8_trunc_len(s, 24); for i in 0..n { dst.push(s[i]); } }
fn set32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); let n = utf8_trunc_len(s, 32); for i in 0..n { dst.push(s[i]); } }
fn set40(dst: u8[..40]&, s: const u8[:]) { dst.clear(); let n = utf8_trunc_len(s, 40); for i in 0..n { dst.push(s[i]); } }
fn set48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); let n = utf8_trunc_len(s, 48); for i in 0..n { dst.push(s[i]); } }
fn set64(dst: u8[..64]&, s: const u8[:]) { dst.clear(); let n = utf8_trunc_len(s, 64); for i in 0..n { dst.push(s[i]); } }
fn set80(dst: u8[..80]&, s: const u8[:]) { dst.clear(); let n = utf8_trunc_len(s, 80); for i in 0..n { dst.push(s[i]); } }
fn set96(dst: u8[..96]&, s: const u8[:]) { dst.clear(); let n = utf8_trunc_len(s, 96); for i in 0..n { dst.push(s[i]); } }
fn set576(dst: u8[..576]&, s: const u8[:]) { dst.clear(); let n = utf8_trunc_len(s, 576); for i in 0..n { dst.push(s[i]); } }

fn buf24(s: const u8[:]) -> u8[..24] { var b: u8[..24] = []; set24(b, s); b }
fn buf32(s: const u8[:]) -> u8[..32] { var b: u8[..32] = []; set32(b, s); b }

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\r' || b == '\n'
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && is_ascii_ws(s[a]) { a += 1; }
    while b > a && is_ascii_ws(s[b - 1]) { b -= 1; }
    s[a..b]
}

fn trim_start_ws(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    while a < s.len && is_ascii_ws(s[a]) { a += 1; }
    s[a..s.len]
}

fn trim_end_ws(s: const u8[:]) -> const u8[:] {
    var b: i64 = s.len;
    while b > 0 && is_ascii_ws(s[b - 1]) { b -= 1; }
    s[0..b]
}

fn ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if ascii_lower(a[i]) != ascii_lower(b[i]) { return false; }
    }
    true
}

fn starts_with_ci(s: const u8[:], pref: const u8[:]) -> bool {
    if pref.len > s.len { return false; }
    for i in 0..pref.len {
        if ascii_lower(s[i]) != ascii_lower(pref[i]) { return false; }
    }
    true
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return true; }
    }
    false
}

fn first_line(s: const u8[:]) -> const u8[:] {
    for i in 0..s.len {
        if s[i] == '\n' || s[i] == '\r' {
            return trim_ws(s[0..i]);
        }
    }
    trim_ws(s)
}

fn fmt_euro_round(dst: u8[..24]&, cost: f32) {
    dst.clear();
    let euros = round(max(0.0, cost)) as i64;
    format(dst, "€", euros);
}

fn fmt_euro_cents(dst: u8[..24]&, cost: f32) {
    dst.clear();
    let total_cents = round(max(0.0, cost) * 100.0) as i64;
    let whole = total_cents / 100;
    let frac = total_cents % 100;
    if frac < 10 {
        format(dst, "€", whole, ".0", frac);
    } else {
        format(dst, "€", whole, ".", frac);
    }
}

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

// --- Enum Methods (Exact 1:1 with Rust `agents.rs`) ---

fn resolve_color(c: AgentColor, p: kui::ProPalette) -> kgpui::Hsla {
    match c {
        Blue => p.blue,
        Purple => p.purple,
        Pink => p.pink,
        Green => p.green,
        Amber => p.amber,
        Teal => p.teal,
    }
}

fn color_name(c: AgentColor, ui: const kui_ui::Ui&) -> const u8[:] {
    match c {
        Blue => kui::tr(ui, "Blue", "蓝色"),
        Purple => kui::tr(ui, "Purple", "紫色"),
        Pink => kui::tr(ui, "Pink", "粉色"),
        Green => kui::tr(ui, "Green", "绿色"),
        Amber => kui::tr(ui, "Amber", "橙黄"),
        Teal => kui::tr(ui, "Teal", "青色"),
    }
}

fn next(f: AgentStatusFilter) -> AgentStatusFilter {
    match f {
        All => AgentStatusFilter.Working,
        Working => AgentStatusFilter.Idle,
        Idle => AgentStatusFilter.Paused,
        Paused => AgentStatusFilter.All,
    }
}

fn prev(f: AgentStatusFilter) -> AgentStatusFilter {
    match f {
        All => AgentStatusFilter.Paused,
        Working => AgentStatusFilter.All,
        Idle => AgentStatusFilter.Working,
        Paused => AgentStatusFilter.Idle,
    }
}

fn picker_label(m: AgentModelPreset) -> const u8[:] {
    match m {
        Claude => "Claude",
        Gpt => "GPT",
        Gemini => "Gemini",
        Grok => "Grok",
    }
}

fn model_name(m: AgentModelPreset) -> const u8[:] {
    match m {
        Claude => "Sonnet 5.5",
        Gpt => "GPT-6 mini",
        Gemini => "Gemini 3.8 Pro",
        Grok => "Grok 5",
    }
}

// --- AgentItem & AgentRecentTask Builders & Predicates ---

fn recent_task(title: const u8[:], state: AgentTaskState, at: const u8[:]) -> AgentRecentTask {
    var rt = AgentRecentTask { state: state, .. };
    set80(rt.title, title);
    set24(rt.at, at);
    rt
}

fn agent_item(
    id: const u8[:],
    name: const u8[:],
    role: const u8[:],
    color: AgentColor,
    model: const u8[:],
    status: AgentRunStatus,
) -> AgentItem {
    var a = AgentItem { color: color, status: status, .. };
    set32(a.id, id);
    set48(a.name, name);
    set96(a.role, role);
    set32(a.model, model);
    set40(a.owner, "Alex Morgan");
    a
}

fn with_doing(a: AgentItem, doing: const u8[:]) -> AgentItem {
    var out = a;
    out.has_doing = true;
    set80(out.doing, doing);
    out
}

fn with_last_run(a: AgentItem, last_run: const u8[:]) -> AgentItem {
    var out = a;
    out.has_last_run = true;
    set48(out.last_run, last_run);
    out
}

fn with_weekly_stats(a: AgentItem, runs: i32, cost: f32) -> AgentItem {
    AgentItem { runs: runs, cost: cost, ..a }
}

fn with_daily(a: AgentItem, daily: i32[14]) -> AgentItem {
    AgentItem { daily: daily, ..a }
}

fn with_owner(a: AgentItem, owner: const u8[:]) -> AgentItem {
    var out = a;
    set40(out.owner, owner);
    out
}

fn with_instructions(a: AgentItem, instructions: const u8[:]) -> AgentItem {
    var out = a;
    set576(out.instructions, instructions);
    out
}

fn with_skills(a: AgentItem, skills: const u8[:][:]) -> AgentItem {
    var out = a;
    out.skills.clear();
    for s in skills {
        if out.skills.len < 6 { out.skills.push(buf32(s)); }
    }
    out
}

fn with_apps(a: AgentItem, apps: const u8[:][:]) -> AgentItem {
    var out = a;
    out.apps.clear();
    for app in apps {
        if out.apps.len < 8 { out.apps.push(buf24(app)); }
    }
    out
}

fn with_recent(a: AgentItem, recent: const AgentRecentTask[:]) -> AgentItem {
    var out = a;
    out.recent.clear();
    for rt in recent {
        if out.recent.len < 4 { out.recent.push(rt); }
    }
    out
}

fn matches_filter(a: const AgentItem&, filter: AgentStatusFilter) -> bool {
    match filter {
        All => true,
        Working => a.status == AgentRunStatus.Working,
        Idle => a.status == AgentRunStatus.Idle,
        Paused => a.status == AgentRunStatus.Paused,
    }
}

fn matches_query(a: const AgentItem&, query: const u8[:]) -> bool {
    let q = trim_ws(query);
    if q.len == 0 { return true; }
    if contains_ci(a.name, q)
        || contains_ci(a.role, q)
        || contains_ci(a.model, q)
        || contains_ci(a.owner, q)
    {
        return true;
    }
    if a.has_doing && contains_ci(a.doing, q) { return true; }
    for app in a.apps {
        if contains_ci(app, q) { return true; }
    }
    for sk in a.skills {
        if contains_ci(sk, q) { return true; }
    }
    false
}

fn count_by_filter(agents: const AgentItem[:], filter: AgentStatusFilter) -> i64 {
    var n: i64 = 0;
    for a in agents {
        if a.matches_filter(filter) { n += 1; }
    }
    n
}

fn model_brand_key(model: const u8[:]) -> const u8[:] {
    let t = trim_ws(model);
    if contains_ci(t, "opus")
        || contains_ci(t, "sonnet")
        || contains_ci(t, "haiku")
        || contains_ci(t, "claude")
    {
        return "claude";
    }
    if contains_ci(t, "gpt")
        || starts_with_ci(t, "o1")
        || starts_with_ci(t, "o3")
        || starts_with_ci(t, "o4")
        || contains_ci(t, "openai")
    {
        return "openai";
    }
    if contains_ci(t, "gemini") {
        return "gemini";
    }
    if contains_ci(t, "grok") || contains_ci(t, "xai") {
        return "grok";
    }
    "claude"
}

// --- Default 6 Sample Agents (Exact 1:1 with Rust `default_agents()`) ---

fn default_agents() -> AgentItem[..24] {
    var list: AgentItem[..24] = [];

    let a0 = agent_item(
        "builder",
        "Builder",
        "Writes and ships code",
        AgentColor.Blue,
        "Opus 5.5",
        AgentRunStatus.Working,
    )
        .with_doing("Running the migration on staging")
        .with_last_run("Idle · 2m ago")
        .with_weekly_stats(38, 46.20)
        .with_daily([2, 5, 3, 4, 2, 2, 5, 9, 3, 8, 8, 3, 4, 3])
        .with_owner("Alex Morgan")
        .with_instructions(
            "You work in the Fieldwork monorepo. Keep pull requests small, write tests first and never deploy to production without a person approving it. When a migration touches user data, do a dry run on staging first and post the result.",
        )
        .with_skills(["Code review", "Release notes", "Spreadsheet analysis"])
        .with_apps(["GitHub", "Linear", "Slack"])
        .with_recent([
            recent_task("Migrate users table", AgentTaskState.Running, "now"),
            recent_task("Fix flaky checkout test", AgentTaskState.Done, "3 hours ago"),
            recent_task("Billing webhooks", AgentTaskState.Done, "yesterday"),
        ]);
    list.push(a0);

    let a1 = agent_item(
        "reviewer",
        "Reviewer",
        "Reviews pull requests",
        AgentColor.Purple,
        "Sonnet 5.5",
        AgentRunStatus.Working,
    )
        .with_doing("Writing comments on PR #482")
        .with_last_run("Idle · 8m ago")
        .with_weekly_stats(64, 22.40)
        .with_daily([5, 8, 6, 9, 4, 3, 7, 11, 9, 12, 8, 10, 7, 7])
        .with_owner("Alex Morgan")
        .with_instructions(
            "Review every pull request opened against main within ten minutes. Point out missing edge-case tests, SQL lock risks and breaking API changes concisely, and approve clean fixes without nitpicking formatting.",
        )
        .with_skills(["Code review", "Security audit", "Test coverage"])
        .with_apps(["GitHub", "Slack"])
        .with_recent([
            recent_task("Review PR #482 – Retry failed billing webhooks", AgentTaskState.Running, "now"),
            recent_task("Audit auth token rotation PR #480", AgentTaskState.Done, "1 hour ago"),
            recent_task("Verify API v2 schema diff", AgentTaskState.Done, "yesterday"),
        ]);
    list.push(a1);

    let a2 = agent_item(
        "writer",
        "Writer",
        "Drafts posts, emails and notes",
        AgentColor.Pink,
        "Sonnet 5.5",
        AgentRunStatus.Working,
    )
        .with_doing("Drafting the release highlights")
        .with_last_run("Idle · 15m ago")
        .with_weekly_stats(27, 12.10)
        .with_daily([2, 3, 4, 2, 1, 3, 2, 4, 5, 3, 6, 4, 2, 3])
        .with_owner("Priya Shah")
        .with_instructions(
            "Write in Fieldwork's plain, direct voice – short sentences, concrete numbers, no hype. Save customer email drafts in Gmail without sending until a person approves.",
        )
        .with_skills(["Release notes", "Customer emails", "Weekly briefs"])
        .with_apps(["Google Drive", "Slack", "Gmail"])
        .with_recent([
            recent_task("Drafting week 46 release highlights", AgentTaskState.Running, "now"),
            recent_task("Weekly update to Priya Shah", AgentTaskState.Done, "2 hours ago"),
            recent_task("Onboarding email sequence copy", AgentTaskState.Done, "yesterday"),
        ]);
    list.push(a2);

    let a3 = agent_item(
        "ops",
        "Ops",
        "Keeps data and tools tidy",
        AgentColor.Green,
        "GPT-6 mini",
        AgentRunStatus.Idle,
    )
        .with_last_run("Idle · last run 38m ago")
        .with_weekly_stats(112, 9.40)
        .with_daily([12, 15, 14, 16, 11, 13, 15, 18, 16, 14, 19, 15, 16, 14])
        .with_owner("Alex Morgan")
        .with_instructions(
            "Reconcile Stripe payouts with HubSpot deals every morning, refund duplicate webhook captures under €50, and prune merged staging branches older than 14 days.",
        )
        .with_skills(["Webhook triage", "CRM sync", "Billing reconciliation"])
        .with_apps(["HubSpot", "Stripe", "GitHub"])
        .with_recent([
            recent_task("Refund duplicate €38 charge", AgentTaskState.Done, "38m ago"),
            recent_task("Sync 14 HubSpot renewals", AgentTaskState.Done, "4 hours ago"),
            recent_task("Prune 6 merged staging branches", AgentTaskState.Done, "yesterday"),
        ]);
    list.push(a3);

    let a4 = agent_item(
        "researcher",
        "Researcher",
        "Reads widely, writes cited briefs",
        AgentColor.Amber,
        "Gemini 3.8 Pro",
        AgentRunStatus.Idle,
    )
        .with_last_run("Idle · last run 3 hours ago")
        .with_weekly_stats(9, 31.80)
        .with_daily([1, 2, 0, 1, 2, 1, 0, 2, 1, 2, 0, 1, 2, 1])
        .with_owner("Priya Shah")
        .with_instructions(
            "Synthesize primary papers, benchmarks and changelogs into cited two-page briefs in Google Drive. Always link original sources and quote exact numbers.",
        )
        .with_skills(["Literature review", "Market briefs", "Citation check"])
        .with_apps(["Web", "Google Drive"])
        .with_recent([
            recent_task("EU AI Act compliance brief", AgentTaskState.Done, "3 hours ago"),
            recent_task("Vector index latency comparison", AgentTaskState.Done, "2 days ago"),
            recent_task("Q4 pricing teardown", AgentTaskState.Done, "4 days ago"),
        ]);
    list.push(a4);

    let a5 = agent_item(
        "support",
        "Support",
        "Answers customer questions",
        AgentColor.Teal,
        "Grok 5",
        AgentRunStatus.Paused,
    )
        .with_last_run("Paused · yesterday")
        .with_weekly_stats(0, 0.0)
        .with_daily([4, 6, 5, 3, 4, 2, 0, 0, 0, 0, 0, 0, 0, 0])
        .with_owner("Tom Becker")
        .with_instructions(
            "Answer incoming support threads using verified product docs and recent changelog entries. Escalate billing disputes or account deletions to Tom Becker in Slack immediately.",
        )
        .with_skills(["Ticket triage", "Docs lookup"])
        .with_apps(["Gmail", "Slack"])
        .with_recent([
            recent_task("SSO SAML metadata question", AgentTaskState.Done, "2 days ago"),
            recent_task("Webhook signature mismatch #109", AgentTaskState.Failed, "3 days ago"),
        ]);
    list.push(a5);

    list
}

// --- AgentsScreen Constructors, Builders & Mutators ---

fn new(id: const u8[:] = "agents") -> AgentsScreen {
    let now = kui_ui::now_secs();
    var sh = kui::AppShell {
        id_str: "agents-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Agent,
        active_nav: 2, // Agents
        side_cards: false,
        has_work_area: true,
        panel_open: true,
        panel_width: 296.0,
        sidebar_width: 248.0,
        ..
    };
    var s = AgentsScreen {
        id_str: id,
        shell: sh,
        agents: default_agents(),
        filter: AgentStatusFilter.All,
        view: AgentsViewMode.Grid,
        draft_model: AgentModelPreset.Claude,
        draft_color: AgentColor.Blue,
        chart_opened_at: now,
        clock_start: now,
        measured_width: 388.0,
        ..
    };
    set32(s.selected_id, "builder");
    set32(s.focused_id, "builder");
    s
}

fn with_standalone(s: AgentsScreen, standalone: bool) -> AgentsScreen {
    AgentsScreen { standalone: standalone, ..s }
}

fn with_agents(s: AgentsScreen, agents: AgentItem[..24]) -> AgentsScreen {
    var out = s;
    var found = false;
    if out.selected_id.len > 0 {
        for a in agents {
            if a.id == out.selected_id { found = true; break; }
        }
    }
    if out.selected_id.len > 0 && !found {
        out.selected_id.clear();
        if agents.len > 0 { set32(out.selected_id, agents[0].id); }
    }
    out.focused_id = out.selected_id;
    out.agents = agents;
    out
}

fn with_view(s: AgentsScreen, view: AgentsViewMode) -> AgentsScreen {
    AgentsScreen { view: view, ..s }
}

fn with_filter(s: AgentsScreen, filter: AgentStatusFilter) -> AgentsScreen {
    AgentsScreen { filter: filter, ..s }
}

fn with_selected(s: AgentsScreen, open_id: const u8[:]) -> AgentsScreen {
    var out = s;
    set32(out.selected_id, open_id);
    set32(out.focused_id, open_id);
    out.shell.panel_open = open_id.len > 0;
    out
}

fn with_loading(s: AgentsScreen, loading: bool) -> AgentsScreen {
    AgentsScreen { loading: loading, ..s }
}

fn with_empty(s: AgentsScreen, empty: bool) -> AgentsScreen {
    AgentsScreen { empty: empty, ..s }
}

fn set_loading(s: AgentsScreen&, loading: bool) {
    s.loading = loading;
}

fn is_loading(s: const AgentsScreen&) -> bool {
    s.loading
}

fn set_empty(s: AgentsScreen&, empty: bool) {
    s.empty = empty;
}

fn is_empty(s: const AgentsScreen&) -> bool {
    s.empty
}

fn set_agents(s: AgentsScreen&, agents: AgentItem[..24]) {
    var found = false;
    if s.selected_id.len > 0 {
        for a in agents {
            if a.id == s.selected_id { found = true; break; }
        }
    }
    if s.selected_id.len > 0 && !found {
        s.selected_id.clear();
        if agents.len > 0 { set32(s.selected_id, agents[0].id); }
    }
    s.agents = agents;
}

fn set_view(s: AgentsScreen&, view: AgentsViewMode) {
    s.view = view;
}

fn set_filter(s: AgentsScreen&, filter: AgentStatusFilter) {
    s.filter = filter;
}

fn emit(
    s: AgentsScreen&,
    kind: AgentsEventKind,
    agent_id: const u8[:] = "",
    agent_name: const u8[:] = "",
    text: const u8[:] = "",
    paused: bool = false,
) {
    if s.events.len >= 8 { return; }
    var ev = AgentsEvent { kind: kind, paused: paused, .. };
    set32(ev.agent_id, agent_id);
    set48(ev.agent_name, agent_name);
    set64(ev.text, text);
    s.events.push(ev);
}

fn find_agent_idx(s: const AgentsScreen&, id: const u8[:]) -> i64 {
    if id.len == 0 { return -1; }
    for i in 0..s.agents.len {
        if s.agents[i].id == id { return i; }
    }
    -1
}

fn select(s: AgentsScreen&, id: const u8[:]) {
    let changed = s.selected_id != id;
    set32(s.selected_id, id);
    if id.len > 0 {
        set32(s.focused_id, id);
        if changed {
            s.chart_opened_at = kui_ui::now_secs();
        }
        s.shell.panel_open = true;
        s.emit(AgentsEventKind.Select, id, "", id);
    }
}

fn set_paused(s: AgentsScreen&, id: const u8[:], paused: bool) -> bool {
    let idx = s.find_agent_idx(id);
    if idx < 0 { return false; }
    let next_status = if paused {
        AgentRunStatus.Paused
    } else if s.agents[idx].has_doing {
        AgentRunStatus.Working
    } else {
        AgentRunStatus.Idle
    };
    if s.agents[idx].status == next_status { return false; }
    s.agents[idx].status = next_status;
    if paused {
        s.agents[idx].has_last_run = true;
        set48(s.agents[idx].last_run, "Paused · just now");
    } else if next_status == AgentRunStatus.Idle {
        s.agents[idx].has_last_run = true;
        set48(s.agents[idx].last_run, "Idle · resumed just now");
    }
    s.emit(AgentsEventKind.Pause, s.agents[idx].id, s.agents[idx].name, "", paused);
    true
}

fn open_new_agent_modal(s: AgentsScreen&) {
    s.modal_open = true;
    s.modal_focus_pending = true;
    s.draft_model = AgentModelPreset.Claude;
    s.draft_color = AgentColor.Blue;
}

fn close_modal(s: AgentsScreen&, ui: kui_ui::Ui&, base: u64) {
    s.modal_open = false;
    s.modal_focus_pending = false;
    s.name_editor.set_text("");
    s.role_editor.set_text("");
    ui.set_focus(base, false);
}

fn submit_new_agent(s: AgentsScreen&, ui: kui_ui::Ui&, base: u64) -> bool {
    let name = trim_ws(s.name_editor.value);
    if name.len == 0 { return false; }

    let raw_role = trim_ws(s.role_editor.value);
    var role_buf: u8[..96] = [];
    if raw_role.len == 0 {
        set96(role_buf, kui::tr(ui, "Handles assigned workspace tasks", "负责分配的工作区任务"));
    } else {
        set96(role_buf, first_line(raw_role));
    }

    var inst_buf: u8[..576] = [];
    if raw_role.len == 0 {
        inst_buf.append("You are ");
        let n_lim = utf8_trunc_len(name, 48);
        for i in 0..n_lim { inst_buf.push(name[i]); }
        inst_buf.append(" in the Fieldwork workspace. Ask before taking irreversible external actions and keep updates concise.");
    } else {
        set576(inst_buf, raw_role);
    }

    s.created_seq += 1;
    var slug: u8[..24] = [];
    var off: i64 = 0;
    while off < name.len && slug.len < 24 {
        let cp, nxt = kui_ui::utf8_next(name, off);
        off = nxt;
        if (cp >= 'a' && cp <= 'z') || (cp >= '0' && cp <= '9') {
            slug.push(cp as u8);
        } else if cp >= 'A' && cp <= 'Z' {
            slug.push((cp + 32) as u8);
        } else {
            slug.push('-');
        }
    }
    var new_id: u8[..32] = [];
    format(new_id, s.created_seq, "-");
    for i in 0..slug.len {
        if new_id.len < 32 { new_id.push(slug[i]); }
    }

    let created = agent_item(
        new_id,
        name,
        role_buf,
        s.draft_color,
        model_name(s.draft_model),
        AgentRunStatus.Idle,
    )
        .with_last_run("Idle · created just now")
        .with_weekly_stats(0, 0.0)
        .with_daily([0; 14])
        .with_owner("Alex Morgan")
        .with_instructions(inst_buf)
        .with_skills(["Task triage", "Workspace search"])
        .with_apps(["Slack", "Google Drive"]);

    s.empty = false;
    if s.filter == AgentStatusFilter.Working || s.filter == AgentStatusFilter.Paused {
        s.filter = AgentStatusFilter.All;
    }

    // Prepend at index 0, preserving all existing agents up to capacity 24.
    var next_list: AgentItem[..24] = [];
    next_list.push(created);
    for i in 0..s.agents.len {
        if next_list.len >= 24 { break; }
        next_list.push(s.agents[i]);
    }
    s.agents = next_list;

    let now = kui_ui::now_secs();
    set32(s.fresh_agent_id, new_id);
    s.fresh_agent_at = now;
    s.chart_opened_at = now;
    set32(s.selected_id, new_id);
    set32(s.focused_id, new_id);
    s.shell.panel_open = true;
    s.emit(AgentsEventKind.Create, created.id, created.name, "");
    s.close_modal(ui, base);
    true
}

fn current_query(s: const AgentsScreen&) -> const u8[:] {
    s.search_editor.value
}

fn filtered_indices(s: const AgentsScreen&, query: const u8[:]) -> i64[..24] {
    var out: i64[..24] = [];
    for i in 0..s.agents.len {
        if s.agents[i].matches_filter(s.filter) && s.agents[i].matches_query(query) {
            out.push(i);
        }
    }
    out
}

// --- Visual Helpers (1:1 with Rust `agents.rs`) ---

fn render_model_logo(ui: kui_ui::Ui&, model: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    let brand_key = model_brand_key(model);
    let bm = if brand_key == "openai" {
        kui::BrandMark.OpenAi
    } else if brand_key == "gemini" {
        kui::BrandMark.Gemini
    } else if brand_key == "grok" {
        kui::BrandMark.XAi
    } else {
        kui::BrandMark.Claude
    };
    kui::brand_mark_el(ui, bm, side, p.ink)
}

fn render_mini_app_tile(ui: kui_ui::Ui&, app: const u8[:], side: f32, overlap: bool, p: kui::ProPalette) -> kui_ui::El {
    let trimmed = trim_ws(app);
    let glyph_side = max(10.0, round(side * 0.62));
    if eq_ci(trimmed, "stripe") {
        let art = kui::pro_app_artwork("stripe");
        if art.len > 0 {
            var full_tile = kui_ui::div(ui)
                .size(side)
                .flex_none()
                .rounded(5.0)
                .overflow_hidden()
                .child(kui_ui::svg_el(ui, art, side, 24.0, p.ink));
            if overlap { full_tile = full_tile.ml(-4.0); }
            return full_tile;
        }
    }

    var inner = kui_ui::div(ui);
    if eq_ci(trimmed, "web") || eq_ci(trimmed, "browser") {
        inner = kui::pro_icon(ui, kui::ProIcon.Globe, glyph_side, p.ink);
    } else {
        let art = kui::pro_app_artwork(trimmed);
        if art.len > 0 {
            inner = kui_ui::svg_el(ui, art, glyph_side, 24.0, p.ink);
        } else {
            let bm, ok = kui::infer_app_brand(trimmed);
            if ok {
                inner = kui::brand_mark_el(ui, bm, glyph_side, p.ink);
            } else {
                let inits = kui::person_initials(trimmed);
                var ch: u8[..4] = [];
                if inits.len > 0 {
                    let _, nxt = kui_ui::utf8_next(inits, 0);
                    for k in 0..min(nxt, 4) { ch.push(inits[k]); }
                } else {
                    ch.push('A');
                }
                inner = kui_ui::text_el(ui, ch).text_size(9.5).font_semibold().text_color(p.muted);
            }
        }
    }

    var tile = kui_ui::div(ui)
        .size(side)
        .flex_none()
        .rounded(5.0)
        .bg(p.logo_tile)
        .border_1()
        .border_color(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line })
        .flex_row()
        .items_center()
        .justify_center()
        .child(inner);
    if overlap { tile = tile.ml(-4.0); }
    tile
}

fn render_apps_cluster(ui: kui_ui::Ui&, apps: const u8[..24][:], show_text: bool, p: kui::ProPalette) -> kui_ui::El {
    let max_tiles: i64 = 4;
    var tiles = kui_ui::div(ui).flex_none().flex_row().items_center().py_pad(1.0);
    let shown = min(apps.len, max_tiles);
    for i in 0..shown {
        tiles = tiles.child(render_mini_app_tile(ui, apps[i], 18.0, i > 0, p));
    }
    if apps.len > max_tiles {
        var extra_buf: u8[..16] = [];
        format(extra_buf, "+", apps.len - max_tiles);
        tiles = tiles.child(
            kui_ui::div(ui)
                .min_w(18.0)
                .h(18.0)
                .ml(-4.0)
                .px_pad(3.0)
                .rounded(5.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, extra_buf).text_size(9.5).font_semibold().text_color(p.muted).whitespace_nowrap())
        );
    }

    var row = kui_ui::div(ui)
        .h(20.0)
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(tiles);

    if show_text {
        var summary: u8[..48] = [];
        if apps.len == 0 {
            set48(summary, kui::tr(ui, "No app access", "未授权应用"));
        } else if apps.len == 1 {
            set48(summary, kui::tr(ui, "Access to 1 app", "可访问 1 个应用"));
        } else if ui.chinese {
            format(summary, "可访问 ", apps.len, " 个应用");
        } else {
            format(summary, "Access to ", apps.len, " apps");
        }
        row = row.child(
            kui_ui::text_el(ui, summary)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(12.5)
                .text_color(p.muted)
        );
    }
    row
}

fn render_status_tag(ui: kui_ui::Ui&, status: AgentRunStatus, p: kui::ProPalette) -> kui_ui::El {
    let bg_c = match status {
        Working => p.accent_soft,
        Idle => p.chip,
        Paused => p.amber_soft,
    };
    let fg_c = match status {
        Working => if p.dark { kui_ui::rgb(0x7cc3fe) } else { kui_ui::rgb(0x0a6fc2) },
        Idle => p.muted,
        Paused => if p.dark { p.amber } else { kui_ui::rgb(0x8a6a00) },
    };
    let lbl = match status {
        Working => kui::tr(ui, "Working", "运行中"),
        Idle => kui::tr(ui, "Idle", "空闲"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
    };
    kui_ui::div(ui)
        .h(20.0)
        .px_pad(7.0)
        .flex_none()
        .flex_shrink_0()
        .rounded(6.0)
        .bg(bg_c)
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(11.5)
                .font_medium()
                .text_color(fg_c)
                .whitespace_nowrap()
        )
}

fn skel_bar(ui: kui_ui::Ui&, w: f32, h: f32, r: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let wave = 0.5 + 0.5 * sin(phase * TAU);
    let alpha: f32 = if p.dark { 0.05 + 0.04 * wave } else { 0.04 + 0.04 * wave };
    let col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, alpha) } else { kgpui::hsla(0.0, 0.0, 0.0, alpha) };
    kui_ui::div(ui).w(w).h(h).rounded(r).bg(col).flex_none()
}

// Dynamic UTF-8 codepoint-based >164-char instruction splitter (matches Rust `agents.rs:3275-3298` in both EN & ZH).
fn split_instructions_utf8(raw: const u8[:]) -> bool, i64 {
    var off: i64 = 0;
    var chars: i64 = 0;
    var byte_at_158: i64 = raw.len;
    var last_ws_byte: i64 = -1;
    while off < raw.len {
        let cp, nxt = kui_ui::utf8_next(raw, off);
        if chars < 158 {
            if cp == ' ' || cp == '\t' || cp == '\n' || cp == '\r' {
                last_ws_byte = off;
            }
        }
        chars += 1;
        off = nxt;
        if chars == 158 {
            byte_at_158 = off;
        }
    }
    if chars <= 164 {
        return false, raw.len;
    }
    if last_ws_byte > 0 {
        return true, last_ws_byte;
    }
    return true, byte_at_158;
}

// --- Frame Input Processing (All events & clicks processed before building frame elements) ---

fn ensure_editors(s: AgentsScreen&, base: u64) {
    if s.editors_init { return; }
    s.editors_init = true;
    s.search_editor = kui::Editor {
        id: key(base, "search-editor"),
        mode: kui::InputMode.Search,
        ..
    };
    s.name_editor = kui::Editor {
        id: key(base, "name-editor"),
        mode: kui::InputMode.Single,
        ..
    };
    s.role_editor = kui::Editor {
        id: key(base, "role-editor"),
        mode: kui::InputMode.Multi,
        ..
    };
}

fn handle_page_keys(s: AgentsScreen&, ui: kui_ui::Ui&, base: u64) {
    if s.loading { return; }
    let visible = s.filtered_indices(s.search_editor.value);
    let two_col_grid = s.view == AgentsViewMode.Grid && s.measured_width >= 580.0;

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        if ev.ctrl || ev.meta || ev.alt { continue; }
        let k = ui.event_key_name(ev);

        if k == "/" {
            s.search_open = true;
            ui.set_focus(s.search_editor.id, false);
            return;
        } else if k == "Escape" {
            if s.search_editor.value.len > 0 || s.search_open {
                s.search_open = false;
                s.search_editor.set_text("");
            }
        } else if k == "[" {
            s.filter = s.filter.prev();
        } else if k == "]" {
            s.filter = s.filter.next();
        } else if k == "v" || k == "V" {
            s.view = match s.view {
                Grid => AgentsViewMode.List,
                List => AgentsViewMode.Grid,
            };
        } else if k == "n" || k == "N" {
            s.open_new_agent_modal();
            return;
        } else if k == "j" || k == "Right" || k == "ArrowRight" || k == "Down" || k == "ArrowDown" {
            if visible.len > 0 {
                let step: i64 = if (k == "Down" || k == "ArrowDown") && two_col_grid { 2 } else { 1 };
                let anchor: const u8[:] = if s.focused_id.len > 0 { s.focused_id } else { s.selected_id };
                var cur: i64 = -1;
                for vi in 0..visible.len {
                    if s.agents[visible[vi]].id == anchor { cur = vi; break; }
                }
                let next_pos: i64 = if cur >= 0 { min(visible.len - 1, cur + step) } else { 0 };
                set32(s.focused_id, s.agents[visible[next_pos]].id);
                ui.set_focus(base, true);
            }
        } else if k == "k" || k == "Left" || k == "ArrowLeft" || k == "Up" || k == "ArrowUp" {
            if visible.len > 0 {
                let step: i64 = if (k == "Up" || k == "ArrowUp") && two_col_grid { 2 } else { 1 };
                let anchor: const u8[:] = if s.focused_id.len > 0 { s.focused_id } else { s.selected_id };
                var cur: i64 = -1;
                for vi in 0..visible.len {
                    if s.agents[visible[vi]].id == anchor { cur = vi; break; }
                }
                let prev_pos: i64 = if cur >= 0 { max(0, cur - step) } else { 0 };
                set32(s.focused_id, s.agents[visible[prev_pos]].id);
                ui.set_focus(base, true);
            }
        } else if k == "Return" || k == "Enter" {
            if ui.clicked_eid == 0 || ui.clicked_eid == base {
                var target: u8[..32] = [];
                if s.focused_id.len > 0 {
                    set32(target, s.focused_id);
                } else if s.selected_id.len > 0 {
                    set32(target, s.selected_id);
                } else if visible.len > 0 {
                    set32(target, s.agents[visible[0]].id);
                }
                if target.len > 0 {
                    s.select(target);
                }
            }
        } else if k == "p" || k == "P" {
            let tid: const u8[:] = if s.focused_id.len > 0 { s.focused_id } else { s.selected_id };
            let idx = s.find_agent_idx(tid);
            if idx >= 0 {
                let should_pause = s.agents[idx].status != AgentRunStatus.Paused;
                let _ = s.set_paused(tid, should_pause);
            }
        }
    }
}

fn update(s: AgentsScreen&, ui: kui_ui::Ui&, base: u64) {
    s.events.clear();
    s.ensure_editors(base);

    // 1. Modal input & interactions take full priority while open.
    if s.modal_open {
        if s.modal_focus_pending {
            s.modal_focus_pending = false;
            ui.set_focus(s.name_editor.id, false);
        }

        // Check modal-level Escape & Cmd/Ctrl+Enter first.
        var cmd_submit = false;
        var esc_pressed = false;
        for ev in ui.events {
            if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
            let k = ui.event_key_name(ev);
            if k == "Escape" {
                esc_pressed = true;
            } else if (ev.ctrl || ev.meta) && (k == "Return" || k == "Enter") {
                cmd_submit = true;
            }
        }
        if esc_pressed {
            s.close_modal(ui, base);
            return;
        }
        if cmd_submit {
            let _ = s.submit_new_agent(ui, base);
            return;
        }

        // Handle persistent name & role editors.
        if ui.is_focused(s.name_editor.id) {
            let ev = s.name_editor.edit_input(ui, false, true);
            match ev {
                Submitted => {
                    ui.set_focus(s.role_editor.id, false);
                },
                Cancelled => {
                    s.close_modal(ui, base);
                    return;
                },
                _ => {},
            }
        } else if ui.is_focused(s.role_editor.id) {
            let ev = s.role_editor.edit_input(ui, false, true);
            match ev {
                Submitted => {
                    let _ = s.submit_new_agent(ui, base);
                    return;
                },
                Cancelled => {
                    s.close_modal(ui, base);
                    return;
                },
                _ => {},
            }
        }

        // Modal clicks.
        if ui.was_clicked(key(base, "modal-name-box")) {
            ui.set_focus(s.name_editor.id, false);
        }
        if ui.was_clicked(key(base, "modal-close"))
            || ui.was_clicked(key(base, "modal-cancel"))
            || ui.was_clicked(key(base, "modal-scrim"))
        {
            s.close_modal(ui, base);
            return;
        }
        if ui.was_clicked(key(base, "modal-submit")) {
            let _ = s.submit_new_agent(ui, base);
            return;
        }

        let presets: AgentModelPreset[4] = [
            AgentModelPreset.Claude,
            AgentModelPreset.Gpt,
            AgentModelPreset.Gemini,
            AgentModelPreset.Grok,
        ];
        for preset in presets {
            let pid = kui_ui::eid_child(key(base, "pick-model"), picker_label(preset));
            if ui.was_clicked(pid) {
                s.draft_model = preset;
            }
        }

        let colors: AgentColor[6] = [
            AgentColor.Blue,
            AgentColor.Purple,
            AgentColor.Pink,
            AgentColor.Green,
            AgentColor.Amber,
            AgentColor.Teal,
        ];
        for si in 0..6 {
            if ui.was_clicked(kui_ui::eid_index(key(base, "swatch"), si)) {
                s.draft_color = colors[si];
            }
        }
        return;
    }

    // 2. Search editor input when focused (runs before page shortcuts so `/` doesn't double-insert).
    let search_focused = ui.is_focused(s.search_editor.id);
    if search_focused {
        var down_pressed = false;
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                if k == "Down" || k == "ArrowDown" { down_pressed = true; }
            }
        }
        let ed_ev = s.search_editor.edit_input(ui);
        match ed_ev {
            Cancelled => {
                if s.search_editor.value.len > 0 {
                    s.search_editor.set_text("");
                } else {
                    s.search_open = false;
                    ui.set_focus(base, false);
                }
            },
            _ => {
                if down_pressed {
                    ui.set_focus(base, false);
                }
            },
        }
    } else {
        s.handle_page_keys(ui, base);
    }

    // 3. Toolbar clicks.
    if ui.was_clicked(key(base, "scope-all")) { s.filter = AgentStatusFilter.All; }
    if ui.was_clicked(key(base, "scope-working")) { s.filter = AgentStatusFilter.Working; }
    if ui.was_clicked(key(base, "scope-idle")) { s.filter = AgentStatusFilter.Idle; }
    if ui.was_clicked(key(base, "scope-paused")) { s.filter = AgentStatusFilter.Paused; }

    if ui.was_clicked(key(base, "search-btn")) {
        s.search_open = true;
        ui.set_focus(s.search_editor.id, false);
    }
    if ui.was_clicked(key(base, "search-pill")) {
        ui.set_focus(s.search_editor.id, false);
    }
    if ui.was_clicked(key(base, "search-close")) {
        s.search_open = false;
        s.search_editor.set_text("");
        ui.set_focus(base, false);
    }

    if ui.was_clicked(key(base, "view-grid")) { s.set_view(AgentsViewMode.Grid); }
    if ui.was_clicked(key(base, "view-list")) { s.set_view(AgentsViewMode.List); }

    if ui.was_clicked(key(base, "new-agent-btn")) || ui.was_clicked(key(base, "empty-new-agent")) {
        s.open_new_agent_modal();
    }
    if ui.was_clicked(key(base, "clear-agent-filters")) {
        s.filter = AgentStatusFilter.All;
        s.search_open = false;
        s.search_editor.set_text("");
    }

    // 4. Roster card & list row clicks.
    for i in 0..s.agents.len {
        let aid = s.agents[i].id;
        let card_hit = ui.was_clicked(kui_ui::eid_child(key(base, "card"), aid));
        let row_hit = ui.was_clicked(kui_ui::eid_child(key(base, "row"), aid));
        if card_hit || row_hit {
            s.select(aid);
            break;
        }
    }

    // 5. Inspector clicks.
    let sel_idx = s.find_agent_idx(s.selected_id);
    if sel_idx >= 0 {
        let ag = s.agents[sel_idx];
        if ui.was_clicked(key(base, "panel-message-btn")) {
            s.emit(AgentsEventKind.Message, ag.id, ag.name, "");
        }
        if ui.was_clicked(key(base, "panel-pause-btn")) {
            let is_paused = ag.status == AgentRunStatus.Paused;
            let _ = s.set_paused(ag.id, !is_paused);
        }
        if ui.was_clicked(key(base, "panel-inst-more")) {
            if s.expanded_instructions_id == ag.id {
                s.expanded_instructions_id.clear();
            } else {
                set32(s.expanded_instructions_id, ag.id);
            }
        }
        if ui.was_clicked(key(base, "panel-skills-link")) {
            s.emit(AgentsEventKind.Navigate, "", "", "Skills");
        }
        if ui.was_clicked(key(base, "panel-perms-link")) {
            s.emit(AgentsEventKind.Navigate, "", "", "Permissions");
        }
    }

    // Apply deferred modal focus immediately when opened via button or `n` shortcut.
    if s.modal_open && s.modal_focus_pending {
        s.modal_focus_pending = false;
        ui.set_focus(s.name_editor.id, false);
    }
}

// --- Sub-Renderers ---

fn render_toolbar(s: const AgentsScreen&, ui: kui_ui::Ui&, base: u64, width: f32, p: kui::ProPalette) -> kui_ui::El {
    let narrow = width < 560.0;
    let panel_open = s.standalone || s.shell.panel_open;
    let search_focused = ui.is_focused(s.search_editor.id);
    let show_search_box = s.search_open || search_focused || s.search_editor.value.len > 0;

    let n_all = count_by_filter(s.agents, AgentStatusFilter.All);
    let n_working = count_by_filter(s.agents, AgentStatusFilter.Working);
    let n_idle = count_by_filter(s.agents, AgentStatusFilter.Idle);
    let n_paused = count_by_filter(s.agents, AgentStatusFilter.Paused);

    let scope_strip_id = key(base, "scope-tabs");
    let sel_scope_id = match s.filter {
        All => key(base, "scope-all"),
        Working => key(base, "scope-working"),
        Idle => key(base, "scope-idle"),
        Paused => key(base, "scope-paused"),
    };

    var scopes = kui_ui::div(ui)
        .id_u64(scope_strip_id)
        .relative()
        .flex_1()
        .min_w_0()
        .overflow_hidden()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_pill_indicator(
            ui,
            scope_strip_id,
            sel_scope_id,
            8.0,
            p.chip,
            kgpui::transparent_black(),
            false,
        ));

    let all_scopes: AgentStatusFilter[4] = [
        AgentStatusFilter.All,
        AgentStatusFilter.Working,
        AgentStatusFilter.Idle,
        AgentStatusFilter.Paused,
    ];
    for scope in all_scopes {
        let selected = s.filter == scope;
        let lbl = match scope {
            All => kui::tr(ui, "All agents", "全部智能体"),
            Working => kui::tr(ui, "Working", "运行中"),
            Idle => kui::tr(ui, "Idle", "空闲"),
            Paused => kui::tr(ui, "Paused", "已暂停"),
        };
        let cnt = match scope {
            All => n_all,
            Working => n_working,
            Idle => n_idle,
            Paused => n_paused,
        };
        let sid = match scope {
            All => key(base, "scope-all"),
            Working => key(base, "scope-working"),
            Idle => key(base, "scope-idle"),
            Paused => key(base, "scope-paused"),
        };

        var aria_buf: u8[..48] = [];
        aria_buf.append(lbl);
        format(aria_buf, " ", cnt);

        var lbl_el = kui_ui::text_el(ui, lbl)
            .text_size(if narrow { 12.5 } else { 13.0 })
            .text_color(if selected { p.ink } else { p.muted })
            .whitespace_nowrap();
        if selected { lbl_el = lbl_el.font_medium(); }

        var tab = kui_ui::div(ui)
            .id_u64(sid)
            .role(kgpui::Role.Tab)
            .aria_label(aria_buf)
            .selected(selected)
            .tab_index(0)
            .relative()
            .flex_none()
            .h(28.0)
            .px_pad(if narrow { 7.0 } else { 10.0 })
            .rounded(8.0)
            .when(!selected) { it.hover_bg(p.hover) }
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(if narrow { 4.0 } else { 6.0 })
            .cursor_pointer()
            .child(lbl_el);

        if !s.loading {
            var cnt_buf: u8[..16] = [];
            format(cnt_buf, cnt);
            tab = tab.child(
                kui_ui::text_el(ui, cnt_buf)
                    .text_size(if narrow { 11.5 } else { 12.0 })
                    .text_color(p.faint)
                    .whitespace_nowrap()
            );
        }
        scopes = scopes.child(tab);
    }

    // Search control: compact icon button expanding to real interactive input_line pill.
    let search_ctrl = if show_search_box {
        kui_ui::div(ui)
            .id_u64(key(base, "search-pill"))
            .w(if narrow { 136.0 } else { 172.0 })
            .h(28.0)
            .px_pad(8.0)
            .rounded(7.0)
            .bg(if search_focused { p.card } else { p.chip })
            .border_1()
            .border_color(if search_focused { p.line_strong } else { kgpui::transparent_black() })
            .flex_none()
            .flex_row()
            .items_center()
            .gap(6.0)
            .cursor_text()
            .child(kui::pro_icon(ui, kui::ProIcon.Search, 13.5, p.faint))
            .child(kui::input_line(
                ui,
                s.search_editor,
                kui::tr(ui, "Search agents", "搜索智能体"),
                13.0,
                26.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ))
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "search-close"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Clear search", "关闭搜索"))
                    .tab_index(0)
                    .size(18.0)
                    .flex_none()
                    .rounded(4.0)
                    .hover_bg(p.hover)
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
            )
    } else {
        kui_ui::div(ui)
            .id_u64(key(base, "search-btn"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Search agents", "搜索智能体"))
            .tab_index(0)
            .size(28.0)
            .flex_none()
            .rounded(7.0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Search, 14.5, p.muted))
    };

    // Grid/List view toggle with sliding pro_pill_indicator.
    let view_strip_id = key(base, "view-tabs");
    let grid_id = key(base, "view-grid");
    let list_id = key(base, "view-list");
    let is_grid = s.view == AgentsViewMode.Grid;
    let is_list = s.view == AgentsViewMode.List;
    let sel_view_id = if is_grid { grid_id } else { list_id };

    let view_toggle = kui_ui::div(ui)
        .id_u64(view_strip_id)
        .relative()
        .flex_none()
        .mr(4.0)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            view_strip_id,
            sel_view_id,
            7.0,
            p.chip,
            kgpui::transparent_black(),
            false,
        ))
        .child(
            kui_ui::div(ui)
                .id_u64(grid_id)
                .role(kgpui::Role.RadioButton)
                .aria_label(kui::tr(ui, "Grid", "网格视图"))
                .checked(is_grid)
                .tab_index(0)
                .relative()
                .size(28.0)
                .rounded(7.0)
                .when(!is_grid) { it.hover_bg(p.hover) }
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Grid, 15.0, if is_grid { p.ink } else { p.muted }))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(list_id)
                .role(kgpui::Role.RadioButton)
                .aria_label(kui::tr(ui, "List", "列表视图"))
                .checked(is_list)
                .tab_index(0)
                .relative()
                .size(28.0)
                .rounded(7.0)
                .when(!is_list) { it.hover_bg(p.hover) }
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.List, 15.0, if is_list { p.ink } else { p.muted }))
        );

    var new_btn = kui_ui::div(ui)
        .id_u64(key(base, "new-agent-btn"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "New agent", "新建智能体"))
        .tab_index(0)
        .h(28.0)
        .rounded(8.0)
        .bg(p.primary)
        .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.on_primary));
    if narrow {
        new_btn = new_btn.w(28.0).justify_center();
    } else {
        new_btn = new_btn
            .pl(10.0)
            .pr(12.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "New agent", "新建智能体"))
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.on_primary)
                    .whitespace_nowrap()
            );
    }

    let tools = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(search_ctrl)
        .child(view_toggle)
        .child(new_btn);

    // Mobile drawer clearance (< 680px) & reopen-panel button clearance (!panel_open); NO bottom border.
    let need_burger_pad = (!s.standalone && ui.viewport_w < 680.0) || width < 320.0;
    kui_ui::div(ui)
        .id_u64(key(base, "toolbar"))
        .w_full()
        .min_h(48.0)
        .py_pad(10.0)
        .pl(if need_burger_pad { 44.0 } else { 14.0 })
        .pr(if !panel_open { 52.0 } else { 12.0 })
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(scopes)
        .child(tools)
}

fn render_agent_card(
    s: const AgentsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    agent: const AgentItem&,
    in_row: bool,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_selected = s.selected_id == agent.id;
    let is_focused = s.focused_id == agent.id;
    let is_paused = agent.status == AgentRunStatus.Paused;
    let is_working = agent.status == AgentRunStatus.Working;

    var fresh_glow: f32 = 0.0;
    if !reduced && s.fresh_agent_id.len > 0 && s.fresh_agent_id == agent.id {
        let ms = ((kui_ui::now_secs() - s.fresh_agent_at) * 1000.0) as f32;
        if ms >= 0.0 && ms < 1100.0 {
            fresh_glow = kui_ui::clamp01(1.0 - ms / 1100.0) * 0.22;
        }
    }

    let mark_color = if is_paused { p.faint } else { resolve_color(agent.color, p) };
    let status_summary: const u8[:] = match agent.status {
        Working => if agent.has_doing { agent.doing } else { kui::tr(ui, "Working", "运行中") },
        Idle => kui::tr(ui, "Idle", "空闲"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
    };
    var aria_buf: u8[..160] = [];
    aria_buf.append(agent.name);
    aria_buf.append(", ");
    aria_buf.append(agent.role);
    aria_buf.append(". ");
    let s_lim = utf8_trunc_len(status_summary, max(0, 160 - aria_buf.len));
    for k in 0..s_lim { aria_buf.push(status_summary[k]); }

    let hover_card_bg = if p.dark { kui_ui::rgb(0x202024) } else { kui_ui::rgb(0xfcfcfd) };
    let border_c = if fresh_glow > 0.01 {
        p.blue.opacity(0.45)
    } else if is_selected || is_focused {
        p.line_strong
    } else {
        p.line
    };

    var runs_buf: u8[..24] = [];
    format(runs_buf, agent.runs, " ", kui::tr(ui, "runs", "次"));
    var cost_buf: u8[..24] = [];
    fmt_euro_round(cost_buf, agent.cost);

    let card_btn = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(key(base, "card"), agent.id))
        .role(kgpui::Role.Button)
        .aria_label(aria_buf)
        .selected(is_selected)
        .tab_index(0)
        .w_full()
        .p(14.0)
        .rounded(12.0)
        .hover_bg(hover_card_bg)
        .focus_ring(p.focus)
        .flex_col()
        .gap(12.0)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::agent_avatar(ui, agent.name, 24.0, mark_color, is_working))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, agent.name)
                                .truncate()
                                .text_size(13.0)
                                .line_height(19.0)
                                .font_medium()
                                .text_color(if is_paused { p.faint } else { p.ink })
                        )
                        .child(
                            kui_ui::text_el(ui, agent.role)
                                .truncate()
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(if is_paused { p.faint } else { p.muted })
                        )
                )
                .child(render_status_tag(ui, agent.status, p))
        )
        .child(render_apps_cluster(ui, agent.apps, true, p))
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_w_0()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .max_w(168.0)
                        .h(19.0)
                        .pl(5.0)
                        .pr(7.0)
                        .rounded(5.0)
                        .bg(p.chip)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(render_model_logo(ui, agent.model, 12.0, p))
                        .child(kui_ui::text_el(ui, agent.model).min_w_0().truncate().text_size(11.5).text_color(p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .child(kui_ui::text_el(ui, runs_buf).pr(8.0).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                        .child(kui_ui::div(ui).w(1.0).h(11.0).bg(p.line_strong))
                        .child(kui_ui::text_el(ui, cost_buf).pl(8.0).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                )
        );

    var wrap = kui_ui::div(ui)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(border_c)
        .relative()
        .overflow_hidden();
    if in_row {
        wrap = wrap.flex_1().min_w_0();
    } else {
        wrap = wrap.w_full().flex_none();
    }
    if fresh_glow > 0.01 {
        wrap = wrap.child(kui_ui::div(ui).absolute().inset_0().bg(p.blue.opacity(fresh_glow)));
    }
    wrap.child(card_btn)
}

fn render_agent_row(
    s: const AgentsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    agent: const AgentItem&,
    width: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_selected = s.selected_id == agent.id;
    let is_focused = s.focused_id == agent.id;
    let is_paused = agent.status == AgentRunStatus.Paused;
    let is_working = agent.status == AgentRunStatus.Working;
    let show_role_model = width >= 680.0;
    let show_nums = width >= 540.0;
    let mark_color = if is_paused { p.faint } else { resolve_color(agent.color, p) };

    var aria_buf: u8[..128] = [];
    aria_buf.append(agent.name);
    aria_buf.append(", ");
    let r_lim = utf8_trunc_len(agent.role, max(0, 128 - aria_buf.len));
    for k in 0..r_lim { aria_buf.push(agent.role[k]); }

    var name_el = kui_ui::text_el(ui, agent.name)
        .truncate()
        .text_size(13.0)
        .font_medium()
        .text_color(if is_paused { p.faint } else { p.ink });
    if show_role_model {
        name_el = name_el.w(108.0).flex_none();
    } else {
        name_el = name_el.flex_1().min_w(88.0);
    }

    var row = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(key(base, "row"), agent.id))
        .role(kgpui::Role.Button)
        .aria_label(aria_buf)
        .selected(is_selected)
        .tab_index(0)
        .w_full()
        .h(42.0)
        .px_pad(12.0)
        .rounded(10.0)
        .bg(if is_selected { p.chip } else { kgpui::transparent_black() })
        .when(is_focused && !is_selected) { it.border_1().border_color(p.line_strong) }
        .hover_bg(if is_selected { p.chip } else { p.hover })
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(12.0)
        .cursor_pointer()
        .child(kui::agent_avatar(ui, agent.name, 22.0, mark_color, is_working))
        .child(name_el);

    if show_role_model {
        row = row.child(
            kui_ui::text_el(ui, agent.role)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .text_color(p.muted)
        );
    }

    row = row
        .child(kui_ui::div(ui).w(72.0).flex_none().child(render_apps_cluster(ui, agent.apps, false, p)))
        .child(kui_ui::div(ui).flex_none().flex_shrink_0().child(render_status_tag(ui, agent.status, p)));

    if show_role_model {
        row = row.child(
            kui_ui::div(ui)
                .w(108.0)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(render_model_logo(ui, agent.model, 12.0, p))
                .child(kui_ui::text_el(ui, agent.model).min_w_0().truncate().text_size(12.0).text_color(p.muted))
        );
    }

    if show_nums {
        var runs_buf: u8[..16] = [];
        format(runs_buf, agent.runs);
        var cost_buf: u8[..24] = [];
        fmt_euro_round(cost_buf, agent.cost);
        row = row
            .child(
                kui_ui::div(ui).w(52.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, runs_buf).text_size(12.0).text_color(p.faint).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w(40.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, cost_buf).text_size(12.0).text_color(p.faint).whitespace_nowrap())
            );
    }
    row
}

fn render_loading_card(ui: kui_ui::Ui&, in_row: bool, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    var card = kui_ui::div(ui)
        .p(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(12.0);
    if in_row {
        card = card.flex_1().min_w_0();
    } else {
        card = card.w_full().flex_none();
    }
    card
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(skel_bar(ui, 24.0, 24.0, 6.0, phase, p))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(5.0)
                        .child(skel_bar(ui, 92.0, 13.0, 4.0, phase, p))
                        .child(skel_bar(ui, 136.0, 10.0, 4.0, phase + 0.12, p))
                )
                .child(skel_bar(ui, 54.0, 20.0, 6.0, phase + 0.2, p))
        )
        .child(skel_bar(ui, 124.0, 16.0, 5.0, phase + 0.1, p))
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(skel_bar(ui, 78.0, 18.0, 5.0, phase + 0.18, p))
                .child(skel_bar(ui, 84.0, 12.0, 4.0, phase + 0.25, p))
        )
}

fn render_loading_grid(ui: kui_ui::Ui&, two_cols: bool, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    var wrap = kui_ui::div(ui).w_full().max_w(720.0).flex_col().gap(10.0);
    if two_cols {
        for _ in 0..3 {
            wrap = wrap.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .gap(10.0)
                    .child(render_loading_card(ui, true, phase, p))
                    .child(render_loading_card(ui, true, phase + 0.08, p))
            );
        }
    } else {
        for i in 0..4 {
            wrap = wrap.child(render_loading_card(ui, false, phase + i * 0.05, p));
        }
    }
    wrap
}

fn render_loading_inspector(ui: kui_ui::Ui&, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let well_bg = if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xf6f6f7) };
    var props = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    for i in 0..3 {
        props = props.child(
            kui_ui::div(ui)
                .h(22.0)
                .flex_row()
                .items_center()
                .gap(16.0)
                .child(skel_bar(ui, 60.0, 11.0, 4.0, phase + i * 0.06, p))
                .child(skel_bar(ui, 140.0, 12.0, 4.0, phase + 0.12 + i * 0.06, p))
        );
    }
    kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .pt(14.0)
        .pb(28.0)
        .flex_col()
        .gap(26.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(skel_bar(ui, 24.0, 24.0, 6.0, phase, p))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(5.0)
                        .child(skel_bar(ui, 80.0, 13.0, 4.0, phase, p))
                        .child(skel_bar(ui, 120.0, 10.0, 4.0, phase + 0.1, p))
                )
                .child(skel_bar(ui, 72.0, 28.0, 8.0, phase + 0.15, p))
                .child(skel_bar(ui, 28.0, 28.0, 8.0, phase + 0.2, p))
        )
        .child(props)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .justify_between()
                        .child(skel_bar(ui, 42.0, 11.0, 4.0, phase, p))
                        .child(skel_bar(ui, 96.0, 11.0, 4.0, phase + 0.1, p))
                )
                .child(skel_bar(ui, 240.0, 72.0, 8.0, phase + 0.15, p))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(10.0)
                .child(skel_bar(ui, 72.0, 11.0, 4.0, phase, p))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .p(12.0)
                        .rounded(10.0)
                        .bg(well_bg)
                        .flex_col()
                        .gap(6.0)
                        .child(skel_bar(ui, 210.0, 12.0, 4.0, phase + 0.05, p))
                        .child(skel_bar(ui, 188.0, 12.0, 4.0, phase + 0.12, p))
                        .child(skel_bar(ui, 156.0, 12.0, 4.0, phase + 0.18, p))
                )
        )
}

fn render_empty_block(
    ui: kui_ui::Ui&,
    icon: kui::ProIcon,
    title: const u8[:],
    desc: const u8[:],
    cta_id: u64,
    cta_label: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .min_h(260.0)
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
                .child(kui::pro_icon(ui, icon, 18.0, p.muted))
        )
        .child(kui_ui::text_el(ui, title).text_size(14.0).font_medium().text_color(p.ink))
        .child(
            kui_ui::text_el(ui, desc)
                .max_w(320.0)
                .text_size(12.5)
                .line_height(18.0)
                .text_color(p.muted)
                .text_center()
        )
        .child(
            kui_ui::div(ui)
                .id_u64(cta_id)
                .role(kgpui::Role.Button)
                .aria_label(cta_label)
                .tab_index(0)
                .mt(4.0)
                .h(32.0)
                .px_pad(12.0)
                .rounded(8.0)
                .bg(p.primary)
                .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, cta_label)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.on_primary)
                        .whitespace_nowrap()
                )
        )
}

fn render_role_multiline_box(
    ui: kui_ui::Ui&,
    ed: const kui::Editor&,
    placeholder: const u8[:],
    field_w: f32,
    well_bg: kgpui::Hsla,
    interactive: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let focused = interactive && ui.is_focused(ed.id);
    let empty = ed.value.len == 0;
    let inner_w = max(80.0, field_w - 22.0);

    var box_el = kui_ui::div(ui)
        .w_full()
        .min_h(68.0)
        .px_pad(10.0)
        .py_pad(8.0)
        .rounded(8.0)
        .bg(if focused { p.card } else { well_bg })
        .border_1()
        .border_color(if focused { p.line_strong } else { kgpui::transparent_black() })
        .relative()
        .flex_col()
        .gap(2.0)
        .cursor_text();

    if interactive {
        box_el = box_el
            .id_u64(ed.id)
            .role(kgpui::Role.TextInput)
            .aria_label(placeholder)
            .tab_index(0)
            .focus_ring(p.focus);
    }

    if empty {
        var ph_row = kui_ui::div(ui).w_full().flex_row().items_start().gap(1.0);
        if focused {
            ph_row = ph_row.child(kui_ui::div(ui).mt(2.0).w(1.2).h(15.0).bg(p.ink).flex_none());
        }
        ph_row = ph_row.child(kui_ui::paragraph_el(ui, placeholder, max(40.0, inner_w - 4.0), 13.0, 19.0, p.muted));
        return box_el.child(ph_row);
    }

    if focused && ed.select_all {
        box_el = box_el.child(kui_ui::div(ui).absolute().inset_0().rounded(7.0).bg(p.accent_soft));
    }

    // Render newline-delimited paragraphs cleanly inside the multiline box.
    var line_start: i64 = 0;
    var i: i64 = 0;
    while i <= ed.value.len {
        if i == ed.value.len || ed.value[i] == '\n' {
            let seg = ed.value[line_start..i];
            if seg.len == 0 {
                box_el = box_el.child(kui_ui::div(ui).w_full().h(19.0).flex_none());
            } else {
                box_el = box_el.child(kui_ui::paragraph_el(ui, seg, inner_w, 13.0, 19.0, p.ink));
            }
            line_start = i + 1;
        }
        i += 1;
    }
    if focused && !ed.select_all {
        box_el = box_el.child(kui_ui::div(ui).w(1.2).h(15.0).bg(p.ink).flex_none());
    }
    box_el
}

fn render_new_agent_modal(
    s: const AgentsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    amount: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let interactive = s.modal_open;
    let well_bg = if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xf5f5f7) };
    let draft_name = trim_ws(s.name_editor.value);
    let draft_role = trim_ws(s.role_editor.value);

    let seed: const u8[:] = if draft_name.len == 0 { "new-agent" } else { draft_name };
    let preview_title: const u8[:] = if draft_name.len == 0 {
        kui::tr(ui, "New agent", "新建智能体")
    } else {
        draft_name
    };
    let preview_sub: const u8[:] = if draft_role.len == 0 {
        kui::tr(
            ui,
            "Name it and pick its model – the mark draws as you type",
            "输入名称并选择模型——像素徽标随输入实时生成",
        )
    } else {
        first_line(draft_role)
    };

    let card_w = max(1.0, min(452.0, page_w - 32.0));
    let field_w = max(120.0, card_w - 40.0);
    let name_focused = interactive && ui.is_focused(s.name_editor.id);

    // Model picker pills with animated pro_pill_indicator while open.
    let model_strip_id = key(base, "model-pills");
    let sel_model_id = kui_ui::eid_child(key(base, "pick-model"), picker_label(s.draft_model));
    var model_pills = kui_ui::div(ui)
        .relative()
        .w_full()
        .flex_row()
        .flex_wrap()
        .gap(6.0);
    if interactive {
        model_pills = model_pills
            .id_u64(model_strip_id)
            .child(kui::pro_pill_indicator(
                ui,
                model_strip_id,
                sel_model_id,
                7.0,
                p.chip,
                kgpui::transparent_black(),
                false,
            ));
    }

    let presets: AgentModelPreset[4] = [
        AgentModelPreset.Claude,
        AgentModelPreset.Gpt,
        AgentModelPreset.Gemini,
        AgentModelPreset.Grok,
    ];
    for preset in presets {
        let checked = s.draft_model == preset;
        let lbl = picker_label(preset);
        var lbl_el = kui_ui::text_el(ui, lbl)
            .text_size(13.0)
            .text_color(if checked { p.ink } else { p.muted })
            .whitespace_nowrap();
        if checked { lbl_el = lbl_el.font_medium(); }

        var pill = kui_ui::div(ui)
            .relative()
            .h(30.0)
            .pl(8.0)
            .pr(10.0)
            .rounded(7.0)
            .flex_row()
            .items_center()
            .gap(6.0)
            .child(render_model_logo(ui, model_name(preset), 14.0, p))
            .child(lbl_el);

        if interactive {
            pill = pill
                .id_u64(kui_ui::eid_child(key(base, "pick-model"), lbl))
                .role(kgpui::Role.RadioButton)
                .aria_label(lbl)
                .checked(checked)
                .tab_index(0)
                .when(!checked) { it.hover_bg(p.hover) }
                .focus_ring(p.focus)
                .cursor_pointer();
        } else if checked {
            pill = pill.bg(p.chip);
        }
        model_pills = model_pills.child(pill);
    }

    // Color swatches.
    var swatches = kui_ui::div(ui).flex_row().items_center().gap(8.0);
    let colors: AgentColor[6] = [
        AgentColor.Blue,
        AgentColor.Purple,
        AgentColor.Pink,
        AgentColor.Green,
        AgentColor.Amber,
        AgentColor.Teal,
    ];
    for si in 0..6 {
        let col = colors[si];
        let checked = s.draft_color == col;
        let fill = resolve_color(col, p);
        var sw = kui_ui::div(ui)
            .size(24.0)
            .rounded_full()
            .when(checked) { it.border_2().border_color(fill) }
            .p(2.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::div(ui).size_full().rounded_full().bg(fill));
        if interactive {
            sw = sw
                .id_u64(kui_ui::eid_index(key(base, "swatch"), si))
                .role(kgpui::Role.RadioButton)
                .aria_label(color_name(col, ui))
                .checked(checked)
                .tab_index(0)
                .focus_ring(p.focus)
                .cursor_pointer();
        }
        swatches = swatches.child(sw);
    }

    // Name input box.
    var name_box = kui_ui::div(ui)
        .w_full()
        .h(36.0)
        .px_pad(10.0)
        .rounded(8.0)
        .bg(if name_focused { p.card } else { well_bg })
        .border_1()
        .border_color(if name_focused { p.line_strong } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .cursor_text();
    let name_ph = kui::tr(ui, "e.g. Analyst", "例如：Analyst");
    if interactive {
        name_box = name_box
            .id_u64(key(base, "modal-name-box"))
            .child(kui::input_line(
                ui,
                s.name_editor,
                name_ph,
                13.0,
                34.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
    } else {
        let disp: const u8[:] = if s.name_editor.value.len == 0 { name_ph } else { s.name_editor.value };
        name_box = name_box.child(
            kui_ui::text_el(ui, disp)
                .text_size(13.0)
                .text_color(if s.name_editor.value.len == 0 { p.muted } else { p.ink })
                .whitespace_nowrap()
                .truncate()
        );
    }

    // Close button in modal header.
    var close_btn = kui_ui::div(ui)
        .size(28.0)
        .flex_none()
        .rounded(7.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.5, p.muted));
    if interactive {
        close_btn = close_btn
            .id_u64(key(base, "modal-close"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Close", "关闭"))
            .tab_index(0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .cursor_pointer();
    }

    // Cancel & Create buttons in modal footer.
    let can_create = draft_name.len > 0;
    var cancel_btn = kui_ui::div(ui)
        .h(32.0)
        .px_pad(12.0)
        .rounded(8.0)
        .flex_row()
        .items_center()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(13.0).text_color(p.text).whitespace_nowrap());
    if interactive {
        cancel_btn = cancel_btn
            .id_u64(key(base, "modal-cancel"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Cancel", "取消"))
            .tab_index(0)
            .hover_bg(p.hover)
            .focus_ring(p.focus)
            .cursor_pointer();
    }

    var submit_btn = kui_ui::div(ui)
        .h(32.0)
        .px_pad(14.0)
        .rounded(8.0)
        .bg(p.primary)
        .opacity(if can_create { 1.0 } else { 0.35 })
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Create agent", "创建智能体"))
                .text_size(13.0)
                .font_medium()
                .text_color(p.on_primary)
                .whitespace_nowrap()
        );
    if interactive {
        submit_btn = submit_btn
            .id_u64(key(base, "modal-submit"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Create agent", "创建智能体"))
            .disabled(!can_create)
            .tab_index(if can_create { 0 } else { -1 })
            .focus_ring(p.focus);
        if can_create {
            submit_btn = submit_btn
                .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                .cursor_pointer();
        }
    }

    let role_ph = kui::tr(
        ui,
        "Summarizes customer calls and files follow-ups…",
        "总结客户通话并整理后续跟进事项…",
    );

    var dialog_card = kui_ui::div(ui)
        .w(card_w)
        .max_w(452.0)
        .max_h(max(120.0, ui.viewport_h - 48.0))
        .rounded(16.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .overflow_y_scroll()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .pl(20.0)
                .pr(12.0)
                .pt(18.0)
                .pb(4.0)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui::agent_avatar(ui, seed, 36.0, resolve_color(s.draft_color, p), true))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, preview_title)
                                .truncate()
                                .text_size(15.0)
                                .line_height(22.0)
                                .font_medium()
                                .text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(ui, preview_sub)
                                .truncate()
                                .text_size(12.5)
                                .line_height(18.0)
                                .text_color(p.muted)
                        )
                )
                .child(close_btn)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(20.0)
                .pt(16.0)
                .pb(20.0)
                .flex_none()
                .flex_col()
                .gap(15.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Name", "名称")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(name_box)
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "What it does", "职责描述")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(render_role_multiline_box(ui, s.role_editor, role_ph, field_w, well_bg, interactive, p))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Model", "模型")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(model_pills)
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Color", "颜色")).text_size(12.0).font_medium().text_color(p.muted))
                        .child(swatches)
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(16.0)
                .py_pad(12.0)
                .border_t_1()
                .border_color(p.line)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_end()
                .gap(8.0)
                .child(cancel_btn)
                .child(submit_btn)
        );

    if interactive {
        dialog_card = dialog_card.id_u64(key(base, "modal-dialog"));
    }

    let scrim_alpha: f32 = if p.dark { 0.42 } else { 0.16 };
    let modal_wrap = kui_ui::div(ui)
        .w(card_w)
        .max_w(452.0)
        .relative()
        .top(8.0 * (1.0 - amount))
        .opacity(amount)
        .child(dialog_card);

    var scrim = kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(28)
        .inset_0()
        .px_pad(16.0)
        .py_pad(24.0)
        .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_alpha * amount))
        .flex_row()
        .items_center()
        .justify_center()
        .child(modal_wrap);

    if interactive {
        scrim = scrim
            .id_u64(key(base, "modal-scrim"))
            .role(kgpui::Role.Dialog)
            .aria_label(kui::tr(ui, "New agent", "新建智能体"));
    }
    scrim
}

fn render_page(s: AgentsScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32, p: kui::ProPalette) -> kui_ui::El {
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();

    if s.fresh_agent_id.len > 0 {
        let f_ms = (now - s.fresh_agent_at) * 1000.0;
        if reduced || f_ms >= 1150.0 {
            s.fresh_agent_id.clear();
        }
    }

    var any_working = false;
    for a in s.agents {
        if a.status == AgentRunStatus.Working { any_working = true; break; }
    }
    let chart_animating = ((now - s.chart_opened_at) * 1000.0) < 680.0;
    let fresh_animating = s.fresh_agent_id.len > 0;

    if !reduced
        && (s.loading
            || s.modal_open
            || (!s.empty && any_working)
            || chart_animating
            || fresh_animating)
    {
        ui.request_animation_frame();
    }

    s.measured_width = page_w;
    let elapsed_ms = max(0.0, ((now - s.clock_start) * 1000.0) as f32);
    let raw_phase = elapsed_ms / 1333.0;
    let phase: f32 = if reduced { 0.0 } else { raw_phase - floor(raw_phase) };
    let two_cols = page_w >= 580.0;

    let toolbar = s.render_toolbar(ui, base, page_w, p);

    var body = kui_ui::div(ui);
    if s.loading {
        body = kui_ui::div(ui)
            .w_full()
            .px_pad(16.0)
            .pt(8.0)
            .pb(32.0)
            .flex_row()
            .justify_center()
            .child(render_loading_grid(ui, two_cols, phase, p));
    } else if s.empty || s.agents.len == 0 {
        let empty_el = render_empty_block(
            ui,
            kui::ProIcon.Users,
            kui::tr(ui, "No agents yet", "尚未创建智能体"),
            kui::tr(
                ui,
                "Create your first agent, pick its model and connect the apps it may work in.",
                "创建你的第一个智能体，为其选择模型并配置可访问的应用。",
            ),
            key(base, "empty-new-agent"),
            kui::tr(ui, "New agent", "新建智能体"),
            p,
        );
        body = kui::pro_view_transition(ui, key(base, "roster-vtx"), 1000, empty_el);
    } else {
        let visible = s.filtered_indices(s.search_editor.value);
        let f_key: i64 = match s.filter { All => 1, Working => 2, Idle => 3, Paused => 4 };
        let v_key: i64 = match s.view { Grid => 10, List => 20 };
        let e_key: i64 = if visible.len == 0 { 200 } else { 0 };
        let vtx_key = f_key + v_key + e_key;

        if visible.len == 0 {
            let no_match_el = render_empty_block(
                ui,
                kui::ProIcon.Search,
                kui::tr(ui, "No matching agents", "没有匹配的智能体"),
                kui::tr(
                    ui,
                    "Try clearing the search query or switching to All agents.",
                    "请清除搜索词，或切换回全部智能体标签。",
                ),
                key(base, "clear-agent-filters"),
                kui::tr(ui, "Show all agents", "显示全部智能体"),
                p,
            );
            body = kui::pro_view_transition(ui, key(base, "roster-vtx"), vtx_key, no_match_el);
        } else {
            var inner = kui_ui::div(ui);
            match s.view {
                Grid => {
                    var grid = kui_ui::div(ui)
                        .id_u64(key(base, "roster-grid"))
                        .w_full()
                        .max_w(720.0)
                        .flex_col()
                        .gap(10.0);
                    if two_cols {
                        var vi: i64 = 0;
                        while vi < visible.len {
                            let first = s.render_agent_card(ui, base, s.agents[visible[vi]], true, reduced, p);
                            let second = if vi + 1 < visible.len {
                                s.render_agent_card(ui, base, s.agents[visible[vi + 1]], true, reduced, p)
                            } else {
                                kui_ui::div(ui).flex_1().min_w_0()
                            };
                            grid = grid.child(
                                kui_ui::div(ui)
                                    .w_full()
                                    .flex_row()
                                    .gap(10.0)
                                    .child(first)
                                    .child(second)
                            );
                            vi += 2;
                        }
                    } else {
                        for vi in 0..visible.len {
                            grid = grid.child(s.render_agent_card(ui, base, s.agents[visible[vi]], false, reduced, p));
                        }
                    }
                    inner = grid;
                },
                List => {
                    var rows = kui_ui::div(ui)
                        .id_u64(key(base, "roster-list"))
                        .w_full()
                        .max_w(720.0)
                        .flex_col()
                        .gap(2.0);
                    for vi in 0..visible.len {
                        rows = rows.child(s.render_agent_row(ui, base, s.agents[visible[vi]], page_w, p));
                    }
                    inner = rows;
                },
            }

            let wrapped = kui_ui::div(ui)
                .w_full()
                .px_pad(if page_w < 560.0 { 12.0 } else { 16.0 })
                .pt(8.0)
                .pb(32.0)
                .flex_row()
                .justify_center()
                .child(inner);
            body = kui::pro_view_transition(ui, key(base, "roster-vtx"), vtx_key, wrapped);
        }
    }

    var page = kui_ui::div(ui)
        .id_u64(base)
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .overflow_hidden()
        .relative()
        .flex_col()
        .child(toolbar)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "agents-scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .flex_col()
                .child(body)
        );

    let modal_amt = kui::pro_phase(ui, key(base, "new-agent-pres"), s.modal_open, 0.22, 0.16);
    if s.modal_open || modal_amt > 0.001 {
        page = page.child(s.render_new_agent_modal(ui, base, page_w, modal_amt, p));
    }
    page
}

fn render_inspector(s: const AgentsScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El, u8[..48], kui::ProIcon {
    var title_buf: u8[..48] = [];
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();
    let elapsed_ms = max(0.0, ((now - s.clock_start) * 1000.0) as f32);

    if s.loading {
        let raw_phase = elapsed_ms / 1333.0;
        let phase: f32 = if reduced { 0.0 } else { raw_phase - floor(raw_phase) };
        set48(title_buf, kui::tr(ui, "Agent", "智能体"));
        return render_loading_inspector(ui, phase, p), title_buf, kui::ProIcon.Users;
    }

    if s.empty || s.agents.len == 0 {
        set48(title_buf, kui::tr(ui, "Agent", "智能体"));
        let empty_el = kui_ui::div(ui)
            .w_full()
            .min_h(240.0)
            .p(24.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "No agent selected", "未选择智能体")).text_size(13.0).text_color(p.muted));
        return empty_el, title_buf, kui::ProIcon.Users;
    }

    let sel_idx = s.find_agent_idx(s.selected_id);
    if sel_idx < 0 {
        set48(title_buf, kui::tr(ui, "Agent", "智能体"));
        let empty_el = kui_ui::div(ui)
            .w_full()
            .min_h(240.0)
            .p(24.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Select an agent to inspect it", "选择一个智能体查看详情")).text_size(13.0).text_color(p.muted));
        return empty_el, title_buf, kui::ProIcon.Users;
    }

    let agent = s.agents[sel_idx];
    set48(title_buf, agent.name);
    let is_paused = agent.status == AgentRunStatus.Paused;
    let is_working = agent.status == AgentRunStatus.Working;
    let tone = resolve_color(agent.color, p);
    let mark_color = if is_paused { p.faint } else { tone };
    let pause_aria = if is_paused {
        kui::tr(ui, "Resume", "恢复运行")
    } else {
        kui::tr(ui, "Pause", "暂停")
    };

    // 1. Header: mark + name/role + Message + Pause/Resume
    let head = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(kui::agent_avatar(ui, agent.name, 24.0, mark_color, is_working))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, agent.name)
                        .truncate()
                        .text_size(13.0)
                        .line_height(19.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, agent.role)
                        .truncate()
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted)
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "panel-message-btn"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Message", "发消息"))
                        .tab_index(0)
                        .h(28.0)
                        .pl(10.0)
                        .pr(12.0)
                        .rounded(8.0)
                        .bg(p.primary)
                        .hover_bg(kui::pro_mix_color(p.primary, p.on_primary, 0.12))
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Thread, 13.5, p.on_primary))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Message", "发消息"))
                                .text_size(12.5)
                                .font_medium()
                                .text_color(p.on_primary)
                                .whitespace_nowrap()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "panel-pause-btn"))
                        .role(kgpui::Role.Button)
                        .aria_label(pause_aria)
                        .tab_index(0)
                        .size(28.0)
                        .rounded(8.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line_strong)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::pro_icon(
                            ui,
                            if is_paused { kui::ProIcon.Play } else { kui::ProIcon.Pause },
                            13.5,
                            p.muted,
                        ))
                )
        );

    // 2. Props: Status (with 2000ms breathing green halo) / Model / Reports to
    let breathe_alpha: f32 = if is_working && !reduced {
        let wave = sin((elapsed_ms / 2000.0) * TAU) * 0.5 + 0.5;
        0.10 + 0.16 * wave
    } else {
        0.18
    };
    let status_dot = match agent.status {
        Working => kui_ui::div(ui)
            .size(13.0)
            .flex_none()
            .rounded_full()
            .bg(p.green.opacity(breathe_alpha))
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.green)),
        Idle => kui_ui::div(ui)
            .size(13.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.faint)),
        Paused => kui_ui::div(ui)
            .size(13.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::div(ui).size(7.0).rounded_full().border_1().border_color(p.faint)),
    };
    let status_line: const u8[:] = match agent.status {
        Working => if agent.has_doing { agent.doing } else { kui::tr(ui, "Working", "运行中") },
        Idle => if agent.has_last_run { agent.last_run } else { kui::tr(ui, "Idle", "空闲") },
        Paused => if agent.has_last_run { agent.last_run } else { kui::tr(ui, "Paused", "已暂停") },
    };
    let owner_initials = kui::person_initials(agent.owner);

    let props = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_h(24.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Status", "状态")).w(82.0).flex_none().text_size(13.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(status_dot)
                        .child(
                            kui_ui::text_el(ui, status_line)
                                .flex_1()
                                .min_w_0()
                                .truncate()
                                .text_size(13.0)
                                .text_color(if is_working { p.ink } else { p.muted })
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_h(24.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Model", "模型")).w(82.0).flex_none().text_size(13.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(render_model_logo(ui, agent.model, 14.0, p))
                        .child(kui_ui::text_el(ui, agent.model).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .min_h(24.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Reports to", "汇报对象")).w(82.0).flex_none().text_size(13.0).text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .size(20.0)
                                .flex_none()
                                .rounded_full()
                                .bg(p.chip)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui_ui::text_el(ui, owner_initials).text_size(9.5).font_medium().text_color(p.muted))
                        )
                        .child(kui_ui::text_el(ui, agent.owner).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
                )
        );

    // 3. Runs 14-day bar chart with 2 dashed horizontal guide lines (0% & 50%) + baseline + staggered pro_ease bar reveal.
    var max_daily: i32 = 0;
    for i in 0..14 {
        if agent.daily[i] > max_daily { max_daily = agent.daily[i]; }
    }
    var y_max: i32 = ((max_daily + 4) / 5) * 5;
    if y_max < 10 { y_max = 10; }
    let y_mid: i32 = y_max / 2;
    let chart_elapsed_ms = max(0.0, ((now - s.chart_opened_at) * 1000.0) as f32);

    // Draw 2 dashed horizontal guide lines (0% and 50%) and bottom solid baseline into canvas_el.
    let chart_w = max(120.0, s.shell.panel_width - 76.0);
    let chart_h: f32 = 72.0;
    var guide_dl = kui_ui::DrawList { .. };
    var guide_pb = kui_ui::PathBuilder { .. };
    let guide_ys: f32[2] = [0.0, chart_h * 0.5];
    for gy in guide_ys {
        var gx: f32 = 0.0;
        while gx < chart_w {
            let seg = min(3.5, chart_w - gx);
            guide_pb.reset();
            guide_pb.add_rect(gx, gy, seg, 1.0);
            guide_pb.fill_into(guide_dl, p.line);
            gx += 6.5;
        }
    }
    guide_pb.reset();
    guide_pb.add_rect(0.0, chart_h - 1.0, chart_w, 1.0);
    guide_pb.fill_into(guide_dl, p.line);

    var bars_row = kui_ui::div(ui)
        .absolute()
        .inset_0()
        .px_pad(4.0)
        .flex_row()
        .items_end()
        .justify_between();

    for bi in 0..14 {
        let val = agent.daily[bi];
        let reveal: f32 = if reduced {
            1.0
        } else {
            let delay: f32 = bi * 18.0;
            kui::pro_ease(kui_ui::clamp01((chart_elapsed_ms - delay) / 420.0))
        };
        let target_h: f32 = if val <= 0 {
            2.0
        } else {
            max(3.0, min(70.0, (val as f32) / y_max * 70.0))
        };
        let bar_h = max(if val <= 0 { 1.5 } else { 2.0 }, target_h * reveal);
        let bar_color = if is_paused || val <= 0 {
            p.ink.opacity(0.11)
        } else if bi >= 7 {
            tone.opacity(0.76)
        } else {
            tone.opacity(0.24)
        };
        bars_row = bars_row.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "chart-bar"), bi))
                .disabled(true)
                .w(9.0)
                .h(bar_h)
                .rounded(2.5)
                .bg(bar_color)
        );
    }

    var cost_2dec: u8[..24] = [];
    fmt_euro_cents(cost_2dec, agent.cost);
    var weekly_lbl: u8[..64] = [];
    format(weekly_lbl, agent.runs, " ", kui::tr(ui, "this week", "本周"), " · ", cost_2dec);

    var ymax_s: u8[..16] = [];
    format(ymax_s, y_max);
    var ymid_s: u8[..16] = [];
    format(ymid_s, y_mid);

    let runs_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Runs", "运行次数")).text_size(12.0).font_medium().text_color(p.muted))
                .child(kui_ui::text_el(ui, weekly_lbl).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(4.0)
                .flex_col()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(
                            kui_ui::div(ui)
                                .w(20.0)
                                .h(76.0)
                                .flex_none()
                                .flex_col()
                                .justify_between()
                                .items_end()
                                .child(kui_ui::text_el(ui, ymax_s).text_size(11.0).line_height(12.0).text_color(p.faint))
                                .child(kui_ui::text_el(ui, ymid_s).text_size(11.0).line_height(12.0).text_color(p.faint))
                                .child(kui_ui::text_el(ui, "0").text_size(11.0).line_height(12.0).text_color(p.faint))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .h(chart_h)
                                .relative()
                                .overflow_hidden()
                                .child(kui_ui::canvas_el(ui, chart_w, chart_h, guide_dl.vertices))
                                .child(bars_row)
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .pl(30.0)
                        .pr(2.0)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "2 weeks ago", "两周前")).text_size(11.0).text_color(p.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Today", "今天")).text_size(11.0).text_color(p.faint))
                )
        );

    // 4. Instructions well with dynamic >164-char UTF-8 split in BOTH EN & ZH + pro_fold.
    let well_bg = if p.dark { kui_ui::rgb(0x222226) } else { kui_ui::rgb(0xf6f6f7) };
    let well_text_w = max(120.0, s.shell.panel_width - 74.0);
    let inst_long, split_byte = split_instructions_utf8(agent.instructions);
    let inst_expanded = s.expanded_instructions_id == agent.id;

    var inst_well = kui_ui::div(ui)
        .w_full()
        .px_pad(14.0)
        .py_pad(12.0)
        .rounded(10.0)
        .bg(well_bg)
        .flex_col()
        .items_start()
        .gap(6.0);

    if inst_long {
        let head_part = trim_end_ws(agent.instructions[0..split_byte]);
        let rest_part = trim_start_ws(agent.instructions[split_byte..agent.instructions.len]);
        var head_shown: u8[..584] = [];
        for i in 0..head_part.len { head_shown.push(head_part[i]); }
        if !inst_expanded {
            head_shown.append("…");
        }
        inst_well = inst_well.child(kui_ui::paragraph_el(ui, head_shown, well_text_w, 13.0, 20.0, p.text));

        let fold_amt = kui::pro_phase(
            ui,
            kui_ui::eid_child(key(base, "inst-fold-pres"), agent.id),
            inst_expanded,
            0.24,
            0.20,
        );
        if inst_expanded || fold_amt > 0.001 {
            let rest_el = kui_ui::paragraph_el(ui, rest_part, well_text_w, 13.0, 20.0, p.text);
            inst_well = inst_well.child(kui::pro_fold(
                ui,
                kui_ui::eid_child(key(base, "inst-fold"), agent.id),
                fold_amt,
                40.0,
                rest_el,
            ));
        }

        let toggle_lbl = if inst_expanded {
            kui::tr(ui, "Show less", "收起")
        } else {
            kui::tr(ui, "Show all", "展开全部")
        };
        inst_well = inst_well.child(
            kui_ui::div(ui)
                .id_u64(key(base, "panel-inst-more"))
                .role(kgpui::Role.Button)
                .aria_label(toggle_lbl)
                .tab_index(0)
                .h(22.0)
                .px_pad(6.0)
                .ml(-6.0)
                .rounded(6.0)
                .hover_bg(p.chip)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, toggle_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );
    } else {
        inst_well = inst_well.child(kui_ui::paragraph_el(ui, agent.instructions, well_text_w, 13.0, 20.0, p.text));
    }

    let instructions_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(10.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Instructions", "运行指令")).text_size(12.0).font_medium().text_color(p.muted))
        .child(inst_well);

    // 5. Skills & Can use (with interactive `Skills >` and `Permissions >` links emitting Navigate).
    var skill_tags = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
    for sk in agent.skills {
        skill_tags = skill_tags.child(
            kui_ui::div(ui)
                .h(26.0)
                .pl(7.0)
                .pr(9.0)
                .rounded(8.0)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.0, p.muted))
                .child(kui_ui::text_el(ui, sk).text_size(12.5).text_color(p.text).whitespace_nowrap())
        );
    }

    var app_tags = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
    for app in agent.apps {
        app_tags = app_tags.child(
            kui_ui::div(ui)
                .h(26.0)
                .pl(5.0)
                .pr(9.0)
                .rounded(8.0)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(render_mini_app_tile(ui, app, 16.0, false, p))
                .child(kui_ui::text_el(ui, app).text_size(12.5).text_color(p.text).whitespace_nowrap())
        );
    }

    let skills_and_apps_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Skills", "技能")).text_size(12.0).font_medium().text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "panel-skills-link"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Skills", "技能"))
                        .tab_index(0)
                        .h(22.0)
                        .pl(6.0)
                        .pr(4.0)
                        .rounded(6.0)
                        .hover_bg(p.chip)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(2.0)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Skills", "技能")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.muted))
                )
        )
        .child(skill_tags)
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Can use", "可用应用")).text_size(12.0).font_medium().text_color(p.muted))
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "panel-perms-link"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Permissions", "权限策略"))
                        .tab_index(0)
                        .h(22.0)
                        .pl(6.0)
                        .pr(4.0)
                        .rounded(6.0)
                        .hover_bg(p.chip)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(2.0)
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Permissions", "权限策略")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 12.0, p.muted))
                )
        )
        .child(app_tags);

    var panel_body = kui_ui::div(ui)
        .w_full()
        .px_pad(16.0)
        .pt(14.0)
        .pb(28.0)
        .flex_col()
        .gap(26.0)
        .child(head)
        .child(props)
        .child(runs_section)
        .child(instructions_section)
        .child(skills_and_apps_section);

    // 6. Recent tasks (omitted completely when empty).
    if agent.recent.len > 0 {
        var rlist = kui_ui::div(ui).w_full().flex_col().gap(8.0);
        for rt in agent.recent {
            let state_dot = match rt.state {
                Running => kui_ui::div(ui).size(8.0).flex_none().rounded_full().border_2().border_color(p.blue),
                Done => kui_ui::div(ui).size(8.0).flex_none().rounded_full().bg(p.green),
                Failed => kui_ui::div(ui).size(8.0).flex_none().rounded_full().bg(p.red),
            };
            rlist = rlist.child(
                kui_ui::div(ui)
                    .w_full()
                    .min_w_0()
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(state_dot)
                    .child(
                        kui_ui::text_el(ui, rt.title)
                            .flex_1()
                            .min_w_0()
                            .truncate()
                            .text_size(13.0)
                            .line_height(20.0)
                            .text_color(p.text)
                    )
                    .child(
                        kui_ui::text_el(ui, rt.at)
                            .flex_none()
                            .text_size(12.0)
                            .text_color(p.faint)
                            .whitespace_nowrap()
                    )
            );
        }
        panel_body = panel_body.child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(10.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Recent tasks", "最近任务")).text_size(12.0).font_medium().text_color(p.muted))
                .child(rlist)
        );
    }

    let panel_el = kui::pro_view_transition(
        ui,
        key(base, "inspector-vtx"),
        kui_ui::eid_hash(agent.id) as i64,
        panel_body,
    );
    return panel_el, title_buf, kui::ProIcon.Users;
}

// --- Top-Level Render & Demo Entry Point ---

fn render(s: AgentsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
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
    if was_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    let inset: f32 = if side_w == 0.0 { 18.0 } else if s.shell.panel_open && ui.viewport_w >= 860.0 { 6.0 } else { 10.0 };
    let page_w = max(1.0, ui.viewport_w - side_w - insp_w - inset);
    let page = s.render_page(ui, base, page_w, p);

    // Always pass a valid `panel.idx` (never `-1`) to `app_shell_page`.
    var panel = kui_ui::div(ui);
    if insp_w > 1.0 && ui.viewport_w >= 860.0 {
        let insp_body, insp_title, insp_icon = s.render_inspector(ui, base, p);
        panel = s.shell.inspector_panel(ui, shell_base, insp_title, insp_icon, insp_body);
    }

    // Exact 2 nav groups (Primary 6 + Workspace 5) matching Rust `agents.rs:775-816`.
    let items: kui::ShellNavItem[11] = [
        kui::ShellNavItem { id: "thread", label: kui::tr(ui, "Thread", "会话"), icon: kui::ProIcon.Thread },
        kui::ShellNavItem { id: "inbox", label: kui::tr(ui, "Inbox", "收件箱"), icon: kui::ProIcon.Inbox, badge: "2" },
        kui::ShellNavItem { id: "agents", label: kui::tr(ui, "Agents", "智能体"), icon: kui::ProIcon.Users },
        kui::ShellNavItem { id: "tasks", label: kui::tr(ui, "Tasks", "任务"), icon: kui::ProIcon.Tasks },
        kui::ShellNavItem { id: "memory", label: kui::tr(ui, "Memory", "记忆"), icon: kui::ProIcon.Memory },
        kui::ShellNavItem { id: "skills", label: kui::tr(ui, "Skills", "技能"), icon: kui::ProIcon.Sparkles },
        kui::ShellNavItem { id: "schedules", label: kui::tr(ui, "Schedules", "定时计划"), icon: kui::ProIcon.Calendar },
        kui::ShellNavItem { id: "activity", label: kui::tr(ui, "Activity", "活动记录"), icon: kui::ProIcon.Activity },
        kui::ShellNavItem { id: "usage", label: kui::tr(ui, "Usage", "用量统计"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "permissions", label: kui::tr(ui, "Permissions", "权限策略"), icon: kui::ProIcon.Shield },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 6 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Workspace", "工作区"), start_idx: 6, count: 5 },
    ];

    let prev_nav = s.shell.active_nav;
    let root = s.shell.app_shell_page(
        ui, page, true, shell_base, "Fieldwork", "Alex Morgan", "alex@fieldwork.co",
        items, groups, panel.idx, insp_w,
    );
    let nav = s.shell.active_nav;
    if nav != prev_nav || ui.was_clicked(kui_ui::eid_index(shell_base, 100 + nav)) {
        if nav >= 0 && nav < items.len {
            s.emit(AgentsEventKind.Navigate, "", "", items[nav].label);
        }
    }
    root
}

var previews: AgentsScreen[24] = [AgentsScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = max(0, min(23, ui.preview_slot));
    let s .= previews[slot];
    if ui.begin_demo("agents:preview") {
        s = new("agents");
    }
    s.render(ui)
}
