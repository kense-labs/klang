// AgentSchedules — Recurring agent schedules screen with timeline activity chart,
// interactive schedule list with capsule switches, floating cadence picker,
// backdrop-dismissible create modal, timed manual runs, and run inspector.
// Exact 1:1 pure-K port of KUI registry/src/components/agent_schedules.rs.

namespace kui_agent_schedules;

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
import components.pro_chrome;
import components.app_shell;

const SVG_REPEAT: const u8[:] = "<path d=\"M16.3884 3L17.3913 3.97574C17.8393 4.41165 18.0633 4.62961 17.9844 4.81481C17.9056 5 17.5888 5 16.9552 5H9.19422C5.22096 5 2 8.13401 2 12C2 13.4872 2.47668 14.8662 3.2895 16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M7.61156 21L6.60875 20.0243C6.16074 19.5883 5.93673 19.3704 6.01557 19.1852C6.09441 19 6.4112 19 7.04478 19H14.8058C18.779 19 22 15.866 22 12C22 10.5128 21.5233 9.13383 20.7105 8\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";

const CHART_VB_W: f32 = 680.0;
const CHART_PLOT_H: f32 = 114.0;
const NOW_X_FRAC: f32 = 226.735 / CHART_VB_W;

const ACTIVITY_CURVE_X: f32[24] = [
    9.4, 18.8, 28.3, 37.7, 47.2, 56.6, 66.1, 75.5,
    85.0, 94.4, 103.8, 113.3, 122.7, 132.2, 141.6, 151.1,
    160.5, 170.0, 179.4, 188.8, 198.3, 207.7, 217.2, 226.7,
];

const ACTIVITY_CURVE_Y: f32[24] = [
    101.5, 100.8, 102.1, 98.7, 100.1, 106.2, 106.3, 105.0,
    107.2, 104.7, 99.4, 99.8, 101.4, 100.6, 103.4, 89.9,
    78.0, 78.8, 88.4, 101.8, 98.6, 99.8, 102.8, 103.8,
];

const CHART_TICK_X: f32[6] = [
    47.175 / CHART_VB_W,
    160.509 / CHART_VB_W,
    273.842 / CHART_VB_W,
    387.175 / CHART_VB_W,
    500.509 / CHART_VB_W,
    613.842 / CHART_VB_W,
];

const CHART_TICK_LABELS: const u8[:][6] = [
    "06:00",
    "08:00",
    "10:00",
    "12:00",
    "14:00",
    "16:00",
];

// --- Domain Types & Enums ---

enum ScheduleTone {
    Orange,
    Purple,
    Teal,
    Blue,
    Amber,
    Pink,
    Green,
    Gray,
}

fn resolve(t: ScheduleTone, p: kui::ProPalette) -> kgpui::Hsla {
    match t {
        Orange => p.orange,
        Purple => p.purple,
        Teal => p.teal,
        Blue => p.blue,
        Amber => p.amber,
        Pink => p.pink,
        Green => p.green,
        Gray => if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.32) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.30) },
    }
}

enum ScheduleOutcome {
    Done,
    NeedsYou,
    Failed,
}

fn label(o: ScheduleOutcome, ui: const kui_ui::Ui&) -> const u8[:] {
    match o {
        Done => kui::tr(ui, "Done", "已完成"),
        NeedsYou => kui::tr(ui, "Needs you", "待确认"),
        Failed => kui::tr(ui, "Failed", "失败"),
    }
}

enum ScheduleFilter {
    All,
    Active,
    Paused,
}

fn filter_key(f: ScheduleFilter) -> const u8[:] {
    match f {
        All => "all",
        Active => "active",
        Paused => "paused",
    }
}

fn filter_to_i64(f: ScheduleFilter) -> i64 {
    match f {
        All => 0,
        Active => 1,
        Paused => 2,
    }
}

enum TimelineRunState {
    Ran,
    Failed,
    Running,
    Next,
}

struct UpcomingRun {
    when: u8[..32] = [],
    relative: u8[..24] = [],
    skipped: bool = false,
}

struct ScheduleRunRecord {
    at: u8[..32] = [],
    outcome: ScheduleOutcome = ScheduleOutcome.Done,
    summary: u8[..128] = [],
    has_cost: bool = false,
    cost_eur: f32 = 0.0,
}

struct TimelineMarker {
    schedule_id: u8[..32] = [],
    schedule_name: u8[..64] = [],
    time_label: u8[..24] = [],
    status_label: u8[..32] = [],
    tone: ScheduleTone = ScheduleTone.Orange,
    x_fraction: f32 = 0.0,
    state: TimelineRunState = TimelineRunState.Next,
}

struct AgentSchedule {
    id: u8[..32] = [],
    name: u8[..64] = [],
    has_project: bool = false,
    project: u8[..32] = [],
    tone: ScheduleTone = ScheduleTone.Orange,
    cadence: u8[..64] = [],
    prompt: u8[..512] = [],
    next_when: u8[..32] = [],
    next_relative: u8[..24] = [],
    last_outcome: ScheduleOutcome = ScheduleOutcome.Done,
    cost_eur: f32 = 0.25,
    duration_ms: u32 = 6400,
    paused: bool = false,
    apps: u8[..24][..4] = [],
    upcoming: UpcomingRun[..6] = [],
    history: ScheduleRunRecord[..8] = [],
}

enum AgentSchedulesEventKind {
    Select,
    PauseChanged,
    RunNow,
    SkipChanged,
    CreateRequested,
    Navigate,
}

struct AgentSchedulesEvent {
    kind: AgentSchedulesEventKind = AgentSchedulesEventKind.Select,
    id: u8[..32] = [],
    when: u8[..32] = [],
    label: u8[..32] = [],
    paused: bool = false,
    skipped: bool = false,
}

struct ActiveManualRun {
    active: bool = false,
    schedule_id: u8[..32] = [],
    started_at: f64 = 0.0,
    duration_ms: u32 = 6400,
}

struct LiveRunSnapshot {
    active: bool = false,
    schedule_id: u8[..32] = [],
    schedule_name: u8[..64] = [],
    pct: f32 = 0.0,
}

struct AgentSchedulesScreen {
    id_str: const u8[:] = "agent-schedules",
    workspace: u8[..48] = [],
    shell: kui::AppShell = kui::AppShell {
        id_str: "agent-schedules-shell",
        preset: kui::AppShellPreset.Agent,
        workspace_idx: 1,
        active_nav: 4,
        sidebar_width: 248.0,
        panel_width: 360.0,
        side_cards: false,
        has_work_area: true,
        panel_open: true,
    },
    schedules: AgentSchedule[..24] = [],
    markers: TimelineMarker[..16] = [],
    has_selected: bool = true,
    selected_id: u8[..32] = [],
    filter: ScheduleFilter = ScheduleFilter.All,
    show_toolbar_actions: bool = false,
    prompt_expanded: bool = false,
    create_modal_open: bool = false,
    draft_preset_idx: i64 = 0,
    draft_cadence_idx: i64 = 0,
    draft_tone: ScheduleTone = ScheduleTone.Blue,
    cadence_popover_open: bool = false,
    running: ActiveManualRun = ActiveManualRun {},
    clock_origin: f64 = -1.0,
    loading: bool = false,
    empty: bool = false,
    standalone: bool = false,
    next_custom_seq: i64 = 8,
    events: AgentSchedulesEvent[..16] = [],
}

// --- Fixed-Capacity String Helpers ---

fn set24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 48) { dst.push(s[i]); } }
fn set64(dst: u8[..64]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 64) { dst.push(s[i]); } }
fn set128(dst: u8[..128]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 128) { dst.push(s[i]); } }
fn set512(dst: u8[..512]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 512) { dst.push(s[i]); } }

fn buf24(s: const u8[:]) -> u8[..24] { var b: u8[..24] = []; set24(b, s); b }
fn buf32(s: const u8[:]) -> u8[..32] { var b: u8[..32] = []; set32(b, s); b }

fn count_utf8_chars(s: const u8[:]) -> i64 {
    var n: i64 = 0;
    var pos: i64 = 0;
    while pos < s.len {
        let _, nxt = kui_ui::utf8_next(s, pos);
        pos = nxt;
        n += 1;
    }
    n
}

fn utf8_prefix_bytes(s: const u8[:], max_chars: i64) -> i64 {
    var n: i64 = 0;
    var pos: i64 = 0;
    while pos < s.len && n < max_chars {
        let _, nxt = kui_ui::utf8_next(s, pos);
        pos = nxt;
        n += 1;
    }
    pos
}

fn short_time_part(when: const u8[:]) -> const u8[:] {
    var end = when.len;
    while end > 0 && (when[end - 1] == ' ' || when[end - 1] == '\t') { end -= 1; }
    var start = end;
    while start > 0 && when[start - 1] != ' ' && when[start - 1] != '\t' { start -= 1; }
    if start < end { return when[start..end]; }
    when
}

// Format a euro run cost, shortening large figures (`>= 1000`) to `€1.3K`.
fn format_schedule_cost(cost_eur: f32) -> u8[>..] {
    if cost_eur >= 1000.0 {
        let tenths = round((cost_eur / 1000.0) * 10.0) as i64;
        return str("€", tenths / 10, ".", tenths % 10, "K");
    }
    let neg = cost_eur < 0.0;
    let mag = if neg { -cost_eur } else { cost_eur };
    let cents = round(mag * 100.0) as i64;
    let whole = cents / 100;
    let rem = cents % 100;
    let sign: const u8[:] = if neg { "-" } else { "" };
    if rem < 10 { return str(sign, "€", whole, ".0", rem); }
    str(sign, "€", whole, ".", rem)
}

// --- Element ID Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn row_id(base: u64, sched_id: const u8[:]) -> u64 {
    kui_ui::eid_child(key(base, "row"), sched_id)
}

fn switch_id_str(screen_id: const u8[:], sched_id: const u8[:]) -> u8[>..] {
    str(screen_id, "-sw-", sched_id)
}

fn switch_eid(screen_id: const u8[:], sched_id: const u8[:]) -> u64 {
    kui_ui::eid_hash(switch_id_str(screen_id, sched_id))
}

fn marker_id(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "mark"), idx)
}

fn filter_tablist_id(base: u64, in_header: bool) -> u64 {
    key(base, if in_header { "flt-tablist" } else { "sec-flt-tablist" })
}

fn filter_tab_id(base: u64, in_header: bool, idx: i64) -> u64 {
    kui_ui::eid_index(filter_tablist_id(base, in_header), idx)
}

fn skip_btn_id(base: u64, sched_id: const u8[:], run_idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(key(base, "skip"), sched_id), run_idx)
}

fn skip_strike_id(base: u64, sched_id: const u8[:], run_idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(key(base, "skip-strike"), sched_id), run_idx)
}

fn cad_opt_id(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "cad-opt"), idx)
}

fn modal_preset_id(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "modal-preset"), idx)
}

fn modal_cad_id(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "modal-cad"), idx)
}

fn modal_tone_id(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "modal-tone"), idx)
}

// --- Model Constructors & Builders ---

fn upcoming_run(when: const u8[:], relative: const u8[:]) -> UpcomingRun {
    var r = UpcomingRun { skipped: false, .. };
    set32(r.when, when);
    set24(r.relative, relative);
    r
}

fn with_skipped(r: UpcomingRun, skipped: bool) -> UpcomingRun {
    UpcomingRun { skipped: skipped, ..r }
}

fn run_record(at: const u8[:], outcome: ScheduleOutcome, summary: const u8[:], has_cost: bool = false, cost_eur: f32 = 0.0) -> ScheduleRunRecord {
    var rec = ScheduleRunRecord { outcome: outcome, has_cost: has_cost, cost_eur: cost_eur, .. };
    set32(rec.at, at);
    set128(rec.summary, summary);
    rec
}

fn run_record_cost(at: const u8[:], outcome: ScheduleOutcome, summary: const u8[:], cost_eur: f32) -> ScheduleRunRecord {
    run_record(at, outcome, summary, true, cost_eur)
}

fn timeline_marker(
    schedule_id: const u8[:],
    schedule_name: const u8[:],
    time_label: const u8[:],
    status_label: const u8[:],
    tone: ScheduleTone,
    x_fraction: f32,
    state: TimelineRunState,
) -> TimelineMarker {
    var m = TimelineMarker { tone: tone, x_fraction: x_fraction, state: state, .. };
    set32(m.schedule_id, schedule_id);
    set64(m.schedule_name, schedule_name);
    set24(m.time_label, time_label);
    set32(m.status_label, status_label);
    m
}

fn schedule(id: const u8[:], name: const u8[:], cadence: const u8[:]) -> AgentSchedule {
    var s = AgentSchedule {
        has_project: false,
        tone: ScheduleTone.Orange,
        last_outcome: ScheduleOutcome.Done,
        cost_eur: 0.25,
        duration_ms: 6400,
        paused: false,
        ..
    };
    set32(s.id, id);
    set64(s.name, name);
    set64(s.cadence, cadence);
    set32(s.next_when, "Tomorrow 09:00");
    set24(s.next_relative, "in 24 h");
    s
}

fn with_project(s_in: AgentSchedule, project: const u8[:]) -> AgentSchedule {
    var s = s_in;
    s.has_project = project.len > 0;
    set32(s.project, project);
    s
}

fn with_tone(s: AgentSchedule, tone: ScheduleTone) -> AgentSchedule {
    AgentSchedule { tone: tone, ..s }
}

fn with_prompt(s_in: AgentSchedule, prompt: const u8[:]) -> AgentSchedule {
    var s = s_in;
    set512(s.prompt, prompt);
    s
}

fn with_next(s_in: AgentSchedule, when: const u8[:], relative: const u8[:]) -> AgentSchedule {
    var s = s_in;
    set32(s.next_when, when);
    set24(s.next_relative, relative);
    s
}

fn with_last_outcome(s: AgentSchedule, outcome: ScheduleOutcome) -> AgentSchedule {
    AgentSchedule { last_outcome: outcome, ..s }
}

fn with_cost(s: AgentSchedule, cost_eur: f32) -> AgentSchedule {
    AgentSchedule { cost_eur: cost_eur, ..s }
}

fn with_duration_ms(s: AgentSchedule, duration_ms: u32) -> AgentSchedule {
    let clamped: u32 = if duration_ms < 400 { 400 } else { duration_ms };
    AgentSchedule { duration_ms: clamped, ..s }
}

fn with_paused(s: AgentSchedule, paused: bool) -> AgentSchedule {
    AgentSchedule { paused: paused, ..s }
}

fn with_apps(s_in: AgentSchedule, apps: const (const u8[:])[:]) -> AgentSchedule {
    var s = s_in;
    s.apps.clear();
    for i in 0..min(apps.len, 4) {
        s.apps.push(buf24(apps[i]));
    }
    s
}

fn with_upcoming(s_in: AgentSchedule, upcoming: const UpcomingRun[:]) -> AgentSchedule {
    var s = s_in;
    s.upcoming.clear();
    for i in 0..min(upcoming.len, 6) {
        s.upcoming.push(upcoming[i]);
    }
    s
}

fn with_history(s_in: AgentSchedule, history: const ScheduleRunRecord[:]) -> AgentSchedule {
    var s = s_in;
    s.history.clear();
    for i in 0..min(history.len, 8) {
        s.history.push(history[i]);
    }
    s
}

// --- Canonical Sample Data (1:1 with Rust `default_schedules` & `default_markers`) ---

fn default_schedules() -> AgentSchedule[..24] {
    var out: AgentSchedule[..24] = [];

    out.push(
        schedule("scan", "Competitor scan", "Every Monday at 09:10")
            .with_project("Northwind")
            .with_tone(ScheduleTone.Orange)
            .with_prompt("Check the nine makers' sites and shops for new prices, models and campaigns – and tell me what changed since last week.")
            .with_next("Today 09:10", "in a moment")
            .with_last_outcome(ScheduleOutcome.Done)
            .with_cost(3.10)
            .with_duration_ms(6400)
            .with_upcoming([
                upcoming_run("Today 09:10", "in a moment"),
                upcoming_run("Nov 30 09:10", "in 7 days"),
            ])
            .with_history([
                run_record_cost("Nov 16 09:10", ScheduleOutcome.Done, "2 makers cut prices, 1 new model", 3.42),
                run_record_cost("Nov 9 09:10", ScheduleOutcome.Done, "Nothing changed", 2.80),
                run_record_cost("Nov 2 09:10", ScheduleOutcome.Failed, "Three shops blocked the browser", 1.20),
            ])
    );

    out.push(
        schedule("triage", "Inbox triage", "Every 2 hours, 8:00 – 20:00")
            .with_project("Fieldwork")
            .with_tone(ScheduleTone.Purple)
            .with_prompt("Sort new mail into Needs reply, Waiting and FYI, draft short replies in our voice for routine questions, and flag anything urgent from active clients.")
            .with_next("Today 10:00", "in 50 min")
            .with_last_outcome(ScheduleOutcome.Done)
            .with_cost(0.18)
            .with_duration_ms(4800)
            .with_upcoming([
                upcoming_run("Today 10:00", "in 50 min"),
                upcoming_run("Today 12:00", "in 3 h"),
                upcoming_run("Today 14:00", "in 5 h"),
                upcoming_run("Today 16:00", "in 7 h"),
            ])
            .with_history([
                run_record_cost("Today 08:00", ScheduleOutcome.Done, "Archived 14 newsletters, drafted 3 replies", 0.19),
                run_record_cost("Yesterday 20:00", ScheduleOutcome.Done, "Flagged contract addendum from Northwind", 0.21),
                run_record_cost("Yesterday 18:00", ScheduleOutcome.Done, "Quiet window – 4 FYI threads filed", 0.14),
            ])
    );

    out.push(
        schedule("standup", "Standup notes", "Every weekday at 16:30")
            .with_project("Fieldwork")
            .with_tone(ScheduleTone.Purple)
            .with_prompt("Collect merged pull requests, closed issues and Slack updates since yesterday afternoon, then post a calm five-line summary in #team-daily.")
            .with_next("Today 16:30", "in 7 h")
            .with_last_outcome(ScheduleOutcome.Done)
            .with_cost(0.26)
            .with_duration_ms(5200)
            .with_upcoming([
                upcoming_run("Today 16:30", "in 7 h"),
                upcoming_run("Tomorrow 16:30", "in 31 h"),
                upcoming_run("Wed 16:30", "in 2 days"),
            ])
            .with_history([
                run_record_cost("Fri 16:30", ScheduleOutcome.Done, "Posted summary: 6 PRs merged, 2 blockers", 0.28),
                run_record_cost("Thu 16:30", ScheduleOutcome.Done, "Posted summary: Q4 pricing QA green", 0.24),
            ])
    );

    out.push(
        schedule("numbers", "Northwind numbers", "Every weekday at 7:45")
            .with_project("Northwind")
            .with_tone(ScheduleTone.Orange)
            .with_prompt("Pull yesterday's orders, refunds and trial conversions from Stripe and Postgres, update the Northwind KPI sheet, and note any metric off by more than 15%.")
            .with_next("Tomorrow 07:45", "in 23 h")
            .with_last_outcome(ScheduleOutcome.Done)
            .with_cost(0.42)
            .with_duration_ms(5600)
            .with_upcoming([
                upcoming_run("Tomorrow 07:45", "in 23 h"),
                upcoming_run("Wed 07:45", "in 2 days"),
                upcoming_run("Thu 07:45", "in 3 days"),
            ])
            .with_history([
                run_record_cost("Today 07:45", ScheduleOutcome.Done, "MRR +€1,420 · net retention steady at 104%", 0.41),
                run_record_cost("Fri 07:45", ScheduleOutcome.Done, "Updated KPI sheet · 0 anomalies", 0.44),
            ])
    );

    out.push(
        schedule("weekly", "Weekly update", "Every Friday at 16:00")
            .with_project("Fieldwork")
            .with_tone(ScheduleTone.Orange)
            .with_prompt("Draft the Friday stakeholder memo from completed tasks, revenue highlights and open risks, then leave it in Inbox for approval before sending.")
            .with_next("Fri 16:00", "in 4 days")
            .with_last_outcome(ScheduleOutcome.NeedsYou)
            .with_cost(0.55)
            .with_duration_ms(6000)
            .with_upcoming([
                upcoming_run("Fri 16:00", "in 4 days"),
                upcoming_run("Dec 4 16:00", "in 11 days"),
            ])
            .with_history([
                run_record_cost("Nov 20 16:00", ScheduleOutcome.NeedsYou, "Draft ready – waiting on Q4 hiring line", 0.58),
                run_record_cost("Nov 13 16:00", ScheduleOutcome.Done, "Sent to 8 recipients after approval", 0.52),
            ])
    );

    out.push(
        schedule("invoices", "Invoice reminders", "On the 1st of every month")
            .with_project("Finance")
            .with_tone(ScheduleTone.Gray)
            .with_prompt("Check Stripe for invoices more than 7 days past due and prepare polite follow-up drafts in Gmail for each billing contact.")
            .with_next("Dec 1 09:00", "in 8 days")
            .with_last_outcome(ScheduleOutcome.Failed)
            .with_cost(0.30)
            .with_duration_ms(5000)
            .with_upcoming([
                upcoming_run("Dec 1 09:00", "in 8 days"),
                upcoming_run("Jan 1 09:00", "in 39 days"),
            ])
            .with_history([
                run_record_cost("Nov 1 09:00", ScheduleOutcome.Failed, "Stripe token expired – reconnect in Permissions", 0.08),
                run_record_cost("Oct 1 09:00", ScheduleOutcome.Done, "Prepared 3 reminder drafts, all paid within 48h", 0.31),
            ])
    );

    out.push(
        schedule("evals", "Nightly evals", "Every night at 2:00")
            .with_project("Engineering")
            .with_tone(ScheduleTone.Teal)
            .with_prompt("Run the 120-case regression suite against staging prompts, compare accuracy and latency against last night's baseline, and file an issue if pass rate drops below 97%.")
            .with_next("Tomorrow 02:00", "in 17 h")
            .with_last_outcome(ScheduleOutcome.Done)
            .with_cost(4.80)
            .with_duration_ms(7200)
            .with_paused(true)
            .with_upcoming([
                upcoming_run("Tomorrow 02:00", "in 17 h"),
                upcoming_run("Wed 02:00", "in 41 h"),
            ])
            .with_history([
                run_record_cost("Nov 18 02:00", ScheduleOutcome.Done, "118 / 120 passed (98.3%) · p95 1.8s", 4.80),
                run_record_cost("Nov 17 02:00", ScheduleOutcome.Done, "119 / 120 passed (99.2%) · p95 1.7s", 4.74),
            ])
    );

    out
}

fn default_markers() -> TimelineMarker[..16] {
    var out: TimelineMarker[..16] = [];
    out.push(timeline_marker("numbers", "Northwind numbers", "07:45", "Done", ScheduleTone.Orange, 146.342 / CHART_VB_W, TimelineRunState.Ran));
    out.push(timeline_marker("triage", "Inbox triage", "08:00", "Done", ScheduleTone.Purple, 160.509 / CHART_VB_W, TimelineRunState.Ran));
    out.push(timeline_marker("scan", "Competitor scan", "09:10", "in a moment", ScheduleTone.Orange, 226.735 / CHART_VB_W, TimelineRunState.Next));
    out.push(timeline_marker("triage", "Inbox triage", "10:00", "in 50 min", ScheduleTone.Purple, 273.842 / CHART_VB_W, TimelineRunState.Next));
    out.push(timeline_marker("triage", "Inbox triage", "12:00", "in 3 h", ScheduleTone.Purple, 387.175 / CHART_VB_W, TimelineRunState.Next));
    out.push(timeline_marker("triage", "Inbox triage", "14:00", "in 5 h", ScheduleTone.Purple, 500.509 / CHART_VB_W, TimelineRunState.Next));
    out.push(timeline_marker("triage", "Inbox triage", "16:00", "in 7 h", ScheduleTone.Purple, 613.842 / CHART_VB_W, TimelineRunState.Next));
    out.push(timeline_marker("standup", "Standup notes", "16:30", "in 7 h", ScheduleTone.Purple, 642.175 / CHART_VB_W, TimelineRunState.Next));
    out
}

// --- Pure Counting & Filtering Helpers ---

fn count_active_schedules(schedules: const AgentSchedule[:]) -> i64 {
    var n: i64 = 0;
    for i in 0..schedules.len {
        if !schedules[i].paused { n += 1; }
    }
    n
}

fn filter_schedule_indices(schedules: const AgentSchedule[:], filter: ScheduleFilter) -> i64[..24] {
    var out: i64[..24] = [];
    for i in 0..schedules.len {
        let keep = match filter {
            All => true,
            Active => !schedules[i].paused,
            Paused => schedules[i].paused,
        };
        if keep && out.len < 24 {
            out.push(i);
        }
    }
    out
}

// --- Screen Constructor, Builders & Mutators ---

fn new(id: const u8[:] = "agent-schedules") -> AgentSchedulesScreen {
    var s = AgentSchedulesScreen {
        id_str: id,
        schedules: default_schedules(),
        markers: default_markers(),
        has_selected: true,
        filter: ScheduleFilter.All,
        show_toolbar_actions: false,
        prompt_expanded: false,
        create_modal_open: false,
        draft_preset_idx: 0,
        draft_cadence_idx: 0,
        draft_tone: ScheduleTone.Blue,
        cadence_popover_open: false,
        running: ActiveManualRun {},
        clock_origin: -1.0,
        loading: false,
        empty: false,
        standalone: false,
        next_custom_seq: 8,
        ..
    };
    set48(s.workspace, "Fieldwork");
    set32(s.selected_id, "scan");
    s
}

fn with_schedules(s_in: AgentSchedulesScreen, schedules: const AgentSchedule[:]) -> AgentSchedulesScreen {
    var s = s_in;
    s.schedules.clear();
    for i in 0..min(schedules.len, 24) {
        s.schedules.push(schedules[i]);
    }
    var found = false;
    if s.has_selected {
        for i in 0..s.schedules.len {
            if s.schedules[i].id == s.selected_id {
                found = true;
                break;
            }
        }
    }
    if !found {
        if s.schedules.len > 0 {
            s.has_selected = true;
            set32(s.selected_id, s.schedules[0].id);
        } else {
            s.has_selected = false;
            s.selected_id.clear();
        }
    }
    s.next_custom_seq = max(1, s.schedules.len + 1);
    s
}

fn with_selected(s_in: AgentSchedulesScreen, selected: const u8[:]) -> AgentSchedulesScreen {
    var s = s_in;
    if selected.len == 0 {
        s.has_selected = false;
        s.selected_id.clear();
    } else {
        s.has_selected = true;
        set32(s.selected_id, selected);
    }
    s
}

fn with_filter(s: AgentSchedulesScreen, filter: ScheduleFilter) -> AgentSchedulesScreen {
    AgentSchedulesScreen { filter: filter, ..s }
}

fn with_toolbar_actions(s: AgentSchedulesScreen, show: bool) -> AgentSchedulesScreen {
    AgentSchedulesScreen { show_toolbar_actions: show, ..s }
}

fn with_loading(s: AgentSchedulesScreen, loading: bool) -> AgentSchedulesScreen {
    AgentSchedulesScreen { loading: loading, ..s }
}

fn set_loading(s: AgentSchedulesScreen&, loading: bool) {
    s.loading = loading;
}

fn with_empty(s: AgentSchedulesScreen, empty: bool) -> AgentSchedulesScreen {
    AgentSchedulesScreen { empty: empty, ..s }
}

fn set_empty(s: AgentSchedulesScreen&, empty: bool) {
    s.empty = empty;
    if empty {
        s.cadence_popover_open = false;
    }
}

fn with_standalone(s: AgentSchedulesScreen, standalone: bool = true) -> AgentSchedulesScreen {
    AgentSchedulesScreen { standalone: standalone, ..s }
}

fn active_count(s: const AgentSchedulesScreen&) -> i64 {
    count_active_schedules(s.schedules)
}

fn find_schedule_idx(s: const AgentSchedulesScreen&, id: const u8[:]) -> i64 {
    if id.len == 0 { return -1; }
    for i in 0..s.schedules.len {
        if s.schedules[i].id == id { return i; }
    }
    -1
}

fn visible_indices(s: const AgentSchedulesScreen&) -> i64[..24] {
    filter_schedule_indices(s.schedules, s.filter)
}

fn emit_event(s: AgentSchedulesScreen&, ev: AgentSchedulesEvent) {
    if s.events.len < 16 {
        s.events.push(ev);
    }
}

fn select_schedule(s: AgentSchedulesScreen&, id: const u8[:]) {
    if !s.has_selected || s.selected_id != id {
        s.prompt_expanded = false;
        s.cadence_popover_open = false;
    }
    s.has_selected = true;
    set32(s.selected_id, id);
    s.shell.panel_open = true;
    var ev = AgentSchedulesEvent { kind: AgentSchedulesEventKind.Select, .. };
    set32(ev.id, id);
    s.emit_event(ev);
}

fn toggle_pause(s: AgentSchedulesScreen&, id: const u8[:]) {
    let idx = s.find_schedule_idx(id);
    if idx < 0 { return; }
    s.schedules[idx].paused = !s.schedules[idx].paused;
    let paused = s.schedules[idx].paused;
    var ev = AgentSchedulesEvent { kind: AgentSchedulesEventKind.PauseChanged, paused: paused, .. };
    set32(ev.id, s.schedules[idx].id);
    s.emit_event(ev);
}

fn complete_manual_run(s: AgentSchedulesScreen&, schedule_id: const u8[:]) {
    let idx = s.find_schedule_idx(schedule_id);
    if idx < 0 { return; }
    s.schedules[idx].last_outcome = ScheduleOutcome.Done;
    let fresh = run_record_cost("Just now", ScheduleOutcome.Done, "Completed manual run", s.schedules[idx].cost_eur);
    var next_hist: ScheduleRunRecord[..8] = [];
    next_hist.push(fresh);
    for i in 0..s.schedules[idx].history.len {
        if next_hist.len >= 8 { break; }
        next_hist.push(s.schedules[idx].history[i]);
    }
    s.schedules[idx].history = next_hist;
}

fn trigger_run_now(s: AgentSchedulesScreen&, id: const u8[:], reduced_motion: bool = false) {
    let idx = s.find_schedule_idx(id);
    if idx < 0 { return; }
    let dur = s.schedules[idx].duration_ms;
    let sid = buf32(s.schedules[idx].id);
    if reduced_motion {
        s.running.active = false;
        s.running.schedule_id.clear();
        s.complete_manual_run(sid);
    } else {
        s.running.active = true;
        set32(s.running.schedule_id, sid);
        s.running.started_at = kui_ui::now_secs();
        s.running.duration_ms = dur;
    }
    var ev = AgentSchedulesEvent { kind: AgentSchedulesEventKind.RunNow, .. };
    set32(ev.id, sid);
    s.emit_event(ev);
}

fn toggle_skip_run(s: AgentSchedulesScreen&, id: const u8[:], run_index: i64) {
    let idx = s.find_schedule_idx(id);
    if idx < 0 { return; }
    if run_index < 0 || run_index >= s.schedules[idx].upcoming.len { return; }
    s.schedules[idx].upcoming[run_index].skipped = !s.schedules[idx].upcoming[run_index].skipped;
    let skipped = s.schedules[idx].upcoming[run_index].skipped;
    var ev = AgentSchedulesEvent { kind: AgentSchedulesEventKind.SkipChanged, skipped: skipped, .. };
    set32(ev.id, s.schedules[idx].id);
    set32(ev.when, s.schedules[idx].upcoming[run_index].when);
    s.emit_event(ev);
}

fn add_schedule(s: AgentSchedulesScreen&, sched: AgentSchedule) {
    let new_id = buf32(sched.id);
    var next_list: AgentSchedule[..24] = [];
    next_list.push(sched);
    for i in 0..s.schedules.len {
        if next_list.len >= 24 { break; }
        next_list.push(s.schedules[i]);
    }
    s.schedules = next_list;
    s.has_selected = true;
    set32(s.selected_id, new_id);
    s.prompt_expanded = false;
    s.cadence_popover_open = false;
    s.empty = false;
    s.shell.panel_open = true;
    var ev = AgentSchedulesEvent { kind: AgentSchedulesEventKind.Select, .. };
    set32(ev.id, new_id);
    s.emit_event(ev);
}

fn step_selection(s: AgentSchedulesScreen&, delta: i64) {
    let indices = s.visible_indices();
    if indices.len == 0 { return; }
    var cur_pos: i64 = 0;
    if s.has_selected {
        for p_i in 0..indices.len {
            if s.schedules[indices[p_i]].id == s.selected_id {
                cur_pos = p_i;
                break;
            }
        }
    }
    let next_pos = max(0, min(indices.len - 1, cur_pos + delta));
    let next_id = buf32(s.schedules[indices[next_pos]].id);
    if !s.has_selected || s.selected_id != next_id {
        s.prompt_expanded = false;
        s.cadence_popover_open = false;
        s.has_selected = true;
        set32(s.selected_id, next_id);
        var ev = AgentSchedulesEvent { kind: AgentSchedulesEventKind.Select, .. };
        set32(ev.id, next_id);
        s.emit_event(ev);
    }
}

fn sync_manual_run(s: AgentSchedulesScreen&, ui: kui_ui::Ui&) -> LiveRunSnapshot {
    if !s.running.active { return LiveRunSnapshot { active: false, .. }; }
    let elapsed_ms = max(0.0, (kui_ui::now_secs() - s.running.started_at) * 1000.0) as f32;
    let dur = max(1, s.running.duration_ms as i64) as f32;
    let pct = kui_ui::clamp01(elapsed_ms / dur);
    if pct >= 1.0 {
        let sid = buf32(s.running.schedule_id);
        s.running.active = false;
        s.running.schedule_id.clear();
        s.complete_manual_run(sid);
        ui.request_animation_frame();
        return LiveRunSnapshot { active: false, .. };
    }
    ui.request_animation_frame();
    var snap = LiveRunSnapshot { active: true, pct: pct, .. };
    set32(snap.schedule_id, s.running.schedule_id);
    let idx = s.find_schedule_idx(s.running.schedule_id);
    if idx >= 0 {
        set64(snap.schedule_name, s.schedules[idx].name);
    } else {
        set64(snap.schedule_name, s.running.schedule_id);
    }
    snap
}

fn build_active_markers(s: const AgentSchedulesScreen&, live: const LiveRunSnapshot&) -> TimelineMarker[..16] {
    var out: TimelineMarker[..16] = [];
    for mi in 0..s.markers.len {
        let m = s.markers[mi];
        if m.state == TimelineRunState.Next {
            let sidx = s.find_schedule_idx(m.schedule_id);
            if sidx >= 0 && s.schedules[sidx].paused { continue; }
        }
        if out.len < 16 { out.push(m); }
    }
    if live.active {
        let pct_num = round(live.pct * 100.0) as i64;
        var pct_lbl: u8[..32] = [];
        format(pct_lbl, pct_num, "%");
        let sidx = s.find_schedule_idx(live.schedule_id);
        let tone = if sidx >= 0 { s.schedules[sidx].tone } else { ScheduleTone.Blue };
        var found = false;
        for i in 0..out.len {
            if out[i].schedule_id == live.schedule_id && abs(out[i].x_fraction - NOW_X_FRAC) < 0.02 {
                out[i].state = TimelineRunState.Running;
                set32(out[i].status_label, pct_lbl);
                found = true;
                break;
            }
        }
        if !found && out.len < 16 {
            out.push(timeline_marker(
                live.schedule_id,
                live.schedule_name,
                "Now",
                pct_lbl,
                tone,
                NOW_X_FRAC,
                TimelineRunState.Running,
            ));
        }
    }
    out
}

// --- Preset Metadata ---

fn create_modal_preset_title(ui: const kui_ui::Ui&, pi: i64) -> const u8[:] {
    if pi == 1 { return kui::tr(ui, "PR & CI watch", "PR 与构建巡检"); }
    if pi == 2 { return kui::tr(ui, "Revenue pulse", "营收异动监控"); }
    kui::tr(ui, "Morning digest", "晨间简报")
}

fn create_modal_preset_project(pi: i64) -> const u8[:] {
    if pi == 1 { return "Engineering"; }
    if pi == 2 { return "Finance"; }
    "Fieldwork"
}

fn create_modal_preset_prompt(pi: i64) -> const u8[:] {
    if pi == 1 { return "Check open pull requests with failing checks or stale reviews and post a digest in #eng."; }
    if pi == 2 { return "Compare daily trials, upgrades and failed charges against the 14-day baseline."; }
    "Summarize overnight customer replies and open blockers into a short morning brief."
}

fn create_modal_preset_apps(pi: i64) -> const u8[:][2] {
    if pi == 1 { return ["GitHub", "Slack"]; }
    if pi == 2 { return ["Stripe", "Linear"]; }
    ["Gmail", "Slack"]
}

fn create_modal_preset_cost(pi: i64) -> f32 {
    if pi == 1 { return 0.31; }
    if pi == 2 { return 0.28; }
    0.24
}

fn create_modal_cadence_label(ui: const kui_ui::Ui&, ci: i64) -> const u8[:] {
    if ci == 1 { return kui::tr(ui, "Every 2 hours", "每 2 小时"); }
    if ci == 2 { return kui::tr(ui, "Mondays 09:00", "每周一 09:00"); }
    kui::tr(ui, "Weekdays 08:30", "工作日 08:30")
}

fn create_modal_cadence_full(ci: i64) -> const u8[:] {
    if ci == 1 { return "Every 2 hours, 8:00 – 20:00"; }
    if ci == 2 { return "Every Monday at 09:00"; }
    "Every weekday at 08:30"
}

fn create_modal_cadence_next(ci: i64) -> const u8[:] {
    if ci == 1 { return "Today 10:00"; }
    if ci == 2 { return "Mon 09:00"; }
    "Tomorrow 08:30"
}

const MODAL_TONES: ScheduleTone[5] = [
    ScheduleTone.Blue,
    ScheduleTone.Orange,
    ScheduleTone.Purple,
    ScheduleTone.Teal,
    ScheduleTone.Green,
];

const CADENCE_PRESETS: const u8[:][5] = [
    "Every Monday at 09:10",
    "Every weekday at 08:30",
    "Every 2 hours, 8:00 – 20:00",
    "Every Friday at 16:00",
    "Every night at 02:00",
];

// --- Input & Event Processing ---

fn is_row_eid(s: const AgentSchedulesScreen&, base: u64, eid: u64) -> bool {
    if eid == 0 { return false; }
    for i in 0..s.schedules.len {
        if row_id(base, s.schedules[i].id) == eid { return true; }
    }
    false
}

fn update(s: AgentSchedulesScreen&, ui: kui_ui::Ui&, base: u64) {
    s.events.clear();
    if s.clock_origin < 0.0 {
        s.clock_origin = kui_ui::now_secs();
    }
    if s.shell.cmd_open || s.shell.mobile_side_open || s.shell.ws_menu_open || s.shell.user_menu_open {
        return;
    }

    let reduced = kui::disabled_motion() || ui.reduced_motion;

    // 1. Escape priority: modal -> cadence popover -> inspector
    var has_escape = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown && !ev.ctrl && !ev.meta && !ev.alt {
            let kn = ui.event_key_name(ev);
            if kn == "Escape" || kn == "escape" {
                has_escape = true;
                break;
            }
        }
    }
    if has_escape {
        if s.create_modal_open {
            s.create_modal_open = false;
            ui.request_animation_frame();
            return;
        }
        if s.cadence_popover_open {
            s.cadence_popover_open = false;
            ui.request_animation_frame();
            return;
        }
        if !s.loading && !s.empty && s.schedules.len > 0 && s.shell.panel_open {
            s.shell.panel_open = false;
            ui.request_animation_frame();
            return;
        }
    }

    // 2. Create Schedule Modal clicks (backdrop dismiss, tabs, tone, cancel, submit)
    if s.create_modal_open {
        let close_eid = kui_ui::eid_hash(str(s.id_str, "-sched-modal-close"));
        let cancel_eid = kui_ui::eid_hash(str(s.id_str, "-sched-modal-cancel"));
        let submit_eid = kui_ui::eid_hash(str(s.id_str, "-sched-modal-submit"));
        if ui.was_clicked(key(base, "sched-modal-scrim")) || ui.was_clicked(close_eid) || ui.was_clicked(cancel_eid) {
            s.create_modal_open = false;
            ui.request_animation_frame();
            return;
        }
        for pi in 0..3 {
            if ui.was_clicked(modal_preset_id(base, pi)) {
                s.draft_preset_idx = pi;
                ui.request_animation_frame();
                return;
            }
        }
        for ci in 0..3 {
            if ui.was_clicked(modal_cad_id(base, ci)) {
                s.draft_cadence_idx = ci;
                ui.request_animation_frame();
                return;
            }
        }
        for ti in 0..5 {
            if ui.was_clicked(modal_tone_id(base, ti)) {
                s.draft_tone = MODAL_TONES[ti];
                ui.request_animation_frame();
                return;
            }
        }
        if ui.was_clicked(submit_eid) {
            let pi = max(0, min(2, s.draft_preset_idx));
            let ci = max(0, min(2, s.draft_cadence_idx));
            let seq = max(s.next_custom_seq, s.schedules.len + 1);
            s.next_custom_seq = seq + 1;
            var cid: u8[..32] = [];
            format(cid, "custom-", seq);
            var cname: u8[..64] = [];
            format(cname, create_modal_preset_title(ui, pi), " #", seq);
            let next_w = create_modal_cadence_next(ci);
            let p_apps = create_modal_preset_apps(pi);
            let created = schedule(cid, cname, create_modal_cadence_full(ci))
                .with_project(create_modal_preset_project(pi))
                .with_tone(s.draft_tone)
                .with_apps(p_apps)
                .with_prompt(create_modal_preset_prompt(pi))
                .with_next(next_w, "in 23 h")
                .with_cost(create_modal_preset_cost(pi))
                .with_upcoming([
                    upcoming_run(next_w, "in 23 h"),
                    upcoming_run("Next week", "in 7 days"),
                ]);
            s.create_modal_open = false;
            s.add_schedule(created);
            ui.request_animation_frame();
            return;
        }
        return;
    }

    if s.loading { return; }

    // 3. Empty state CTA
    if s.empty || s.schedules.len == 0 {
        if ui.was_clicked(key(base, "empty-ask-thread")) {
            s.shell.active_nav = 0;
            var ev = AgentSchedulesEvent { kind: AgentSchedulesEventKind.Navigate, .. };
            set32(ev.id, "Thread");
            set32(ev.label, "Thread");
            s.emit_event(ev);
            return;
        }
        // Toolbar New schedule button when show_toolbar_actions is enabled even if empty
        if s.show_toolbar_actions && ui.was_clicked(kui_ui::eid_hash(str(s.id_str, "-new-schedule"))) {
            s.create_modal_open = true;
            s.cadence_popover_open = false;
            s.emit_event(AgentSchedulesEvent { kind: AgentSchedulesEventKind.CreateRequested, .. });
            ui.request_animation_frame();
            return;
        }
        return;
    }

    // 4. Cadence popover option clicks (only active when popover is open!)
    if s.cadence_popover_open {
        let sel_idx = if s.has_selected { s.find_schedule_idx(s.selected_id) } else { -1 };
        for ci in 0..5 {
            if ui.was_clicked(cad_opt_id(base, ci)) {
                if sel_idx >= 0 {
                    set64(s.schedules[sel_idx].cadence, CADENCE_PRESETS[ci]);
                }
                s.cadence_popover_open = false;
                ui.request_animation_frame();
                return;
            }
        }
    }

    // 5. Filter tabs (header or section) & New schedule trigger
    let flt_vals: ScheduleFilter[3] = [ScheduleFilter.All, ScheduleFilter.Active, ScheduleFilter.Paused];
    for fi in 0..3 {
        if ui.was_clicked(filter_tab_id(base, s.show_toolbar_actions, fi)) {
            s.filter = flt_vals[fi];
            ui.request_animation_frame();
            return;
        }
    }
    let new_btn_eid = kui_ui::eid_hash(str(s.id_str, if s.show_toolbar_actions { "-new-schedule" } else { "-sec-new-schedule" }));
    if ui.was_clicked(new_btn_eid) {
        s.create_modal_open = true;
        s.cadence_popover_open = false;
        s.emit_event(AgentSchedulesEvent { kind: AgentSchedulesEventKind.CreateRequested, .. });
        ui.request_animation_frame();
        return;
    }

    // 6. Inspector action clicks
    let sel_idx = if s.has_selected { s.find_schedule_idx(s.selected_id) } else { -1 };
    if sel_idx >= 0 {
        let sel_id = buf32(s.schedules[sel_idx].id);
        if ui.was_clicked(key(base, "panel-edit-cadence")) {
            s.cadence_popover_open = !s.cadence_popover_open;
            ui.request_animation_frame();
            return;
        }
        if ui.was_clicked(key(base, "panel-run-now")) {
            s.trigger_run_now(sel_id, reduced);
            ui.request_animation_frame();
            return;
        }
        if ui.was_clicked(key(base, "panel-pause")) {
            s.toggle_pause(sel_id);
            ui.request_animation_frame();
            return;
        }
        if ui.was_clicked(key(base, "toggle-prompt")) {
            s.prompt_expanded = !s.prompt_expanded;
            ui.request_animation_frame();
            return;
        }
        for ri in 0..s.schedules[sel_idx].upcoming.len {
            if ui.was_clicked(skip_btn_id(base, sel_id, ri)) {
                s.toggle_skip_run(sel_id, ri);
                ui.request_animation_frame();
                return;
            }
        }
    }

    // 7. Timeline marker clicks
    let pre_live = LiveRunSnapshot {
        active: s.running.active,
        schedule_id: s.running.schedule_id,
        pct: 0.0,
        ..
    };
    let active_markers = build_active_markers(s, pre_live);
    for mi in 0..active_markers.len {
        if ui.was_clicked(marker_id(base, mi)) {
            let sid = buf32(active_markers[mi].schedule_id);
            s.select_schedule(sid);
            ui.request_animation_frame();
            return;
        }
    }

    // 8. Row capsule switches (note: row clicks handled after keyboard Space disambiguation)
    for i in 0..s.schedules.len {
        let sw_eid = switch_eid(s.id_str, s.schedules[i].id);
        if ui.was_clicked(sw_eid) {
            let sid = buf32(s.schedules[i].id);
            s.toggle_pause(sid);
            ui.request_animation_frame();
            return;
        }
    }

    // 9. Keyboard shortcuts: j/Down, k/Up, Enter, Space, r
    var has_space_key = false;
    var has_enter_key = false;
    for ev in ui.events {
        if ev.ctrl || ev.meta || ev.alt { continue; }
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == " " || k == "Space" || k == "space" { has_space_key = true; }
            if k == "Return" || k == "Enter" || k == "enter" { has_enter_key = true; }
        } else if ev.kind == kui_ui::UiEventKind.TextInput {
            if ev.codepoint == 32 { has_space_key = true; }
        }
    }

    // If Space or Enter was pressed while a row had focus, dispatch_events activated the row button;
    // suppress the row click for Space (so Space toggles pause) and for Enter on a stale row.
    let suppress_row_click = (has_space_key && is_row_eid(s, base, ui.clicked_eid))
        || (has_enter_key && is_row_eid(s, base, ui.clicked_eid) && (!s.has_selected || ui.clicked_eid != row_id(base, s.selected_id)));
    if !suppress_row_click {
        for i in 0..s.schedules.len {
            let rid = row_id(base, s.schedules[i].id);
            if ui.was_clicked(rid) {
                let sid = buf32(s.schedules[i].id);
                s.select_schedule(sid);
                ui.request_animation_frame();
                return;
            }
        }
    }

    var committed = false;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput { committed = true; }
    }
    let non_row_click = ui.clicked_eid != 0 && ui.clicked_eid != base && !is_row_eid(s, base, ui.clicked_eid);

    for ev in ui.events {
        if ev.ctrl || ev.meta || ev.alt { continue; }
        if ev.kind != kui_ui::UiEventKind.TextInput && ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let k = ui.event_key_name(ev);
        if committed && ev.kind == kui_ui::UiEventKind.KeyDown && k.len == 1 { continue; }
        let cp = ev.codepoint;

        if k == "j" || cp == 106 || k == "Down" || k == "ArrowDown" || k == "down" {
            s.step_selection(1);
            if s.has_selected { ui.set_focus(row_id(base, s.selected_id), true); }
            ui.request_animation_frame();
            return;
        }
        if k == "k" || cp == 107 || k == "Up" || k == "ArrowUp" || k == "up" {
            s.step_selection(-1);
            if s.has_selected { ui.set_focus(row_id(base, s.selected_id), true); }
            ui.request_animation_frame();
            return;
        }
        if !non_row_click && (k == "Return" || k == "Enter" || k == "enter") {
            if s.has_selected {
                let sid = buf32(s.selected_id);
                s.select_schedule(sid);
                ui.request_animation_frame();
            }
            return;
        }
        if !non_row_click && (k == " " || k == "Space" || k == "space" || cp == 32) {
            if s.has_selected {
                let sid = buf32(s.selected_id);
                s.toggle_pause(sid);
                ui.request_animation_frame();
            }
            return;
        }
        if k == "r" || cp == 114 {
            if s.has_selected {
                let sid = buf32(s.selected_id);
                s.trigger_run_now(sid, reduced);
                ui.request_animation_frame();
            }
            return;
        }
    }
}

// --- Vector & Geometry Helpers ---

fn sample_smooth_curve(xs: const f32[:], ys: const f32[:], subdiv: i64, out_x: f32[>..]&, out_y: f32[>..]&) {
    out_x.resize(0);
    out_y.resize(0);
    let n = min(xs.len, ys.len);
    if n < 2 {
        for i in 0..n {
            out_x.push(xs[i]);
            out_y.push(ys[i]);
        }
        return;
    }
    let steps = max(1, subdiv);
    for i in 0..(n - 1) {
        let i0 = if i == 0 { 0 } else { i - 1 };
        let i2 = i + 1;
        let i3 = if i + 2 < n { i + 2 } else { n - 1 };
        let p0x = xs[i0]; let p0y = ys[i0];
        let p1x = xs[i];  let p1y = ys[i];
        let p2x = xs[i2]; let p2y = ys[i2];
        let p3x = xs[i3]; let p3y = ys[i3];
        for st in 0..steps {
            let t = (st as f32) / steps;
            let t2 = t * t;
            let t3 = t2 * t;
            let x = 0.5 * ((2.0 * p1x) + (-p0x + p2x) * t + (2.0 * p0x - 5.0 * p1x + 4.0 * p2x - p3x) * t2 + (-p0x + 3.0 * p1x - 3.0 * p2x + p3x) * t3);
            let y = 0.5 * ((2.0 * p1y) + (-p0y + p2y) * t + (2.0 * p0y - 5.0 * p1y + 4.0 * p2y - p3y) * t2 + (-p0y + 3.0 * p1y - 3.0 * p2y + p3y) * t3);
            out_x.push(x);
            out_y.push(y);
        }
    }
    out_x.push(xs[n - 1]);
    out_y.push(ys[n - 1]);
}

fn paint_dashed_vertical(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, x: f32, y_start: f32, y_end: f32, color: kgpui::Hsla) {
    var cur = y_start;
    while cur < y_end {
        let seg_end = min(cur + 2.2, y_end);
        pb.reset();
        pb.move_to(kui_ui::point(x, cur));
        pb.line_to(kui_ui::point(x, seg_end));
        pb.stroke_into(dl, 1.0, color, false);
        cur += 5.2;
    }
}

fn paint_disc(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, cx: f32, cy: f32, radius: f32, color: kgpui::Hsla) {
    pb.reset();
    pb.add_circle(cx, cy, radius, 24);
    pb.fill_into(dl, color);
}

fn paint_circle_stroke(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, cx: f32, cy: f32, radius: f32, stroke: f32, color: kgpui::Hsla) {
    pb.reset();
    pb.add_circle(cx, cy, radius, 24);
    pb.stroke_into(dl, stroke, color, false);
}

fn paint_square(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, cx: f32, cy: f32, half: f32, color: kgpui::Hsla) {
    pb.reset();
    pb.add_rect(cx - half, cy - half, half * 2.0, half * 2.0);
    pb.fill_into(dl, color);
}

// --- Shared Small Visual Primitives ---

fn schedule_tone_mark(ui: kui_ui::Ui&, color: kgpui::Hsla, paused: bool) -> kui_ui::El {
    let base = kui_ui::div(ui).size(8.0).flex_none().rounded(2.0);
    if paused {
        return base.border_1().border_color(color);
    }
    base.bg(color)
}

fn outcome_badge(ui: kui_ui::Ui&, outcome: ScheduleOutcome, p: kui::ProPalette) -> kui_ui::El {
    let bg = match outcome {
        Done => p.chip,
        NeedsYou => kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.14),
        Failed => p.red_soft,
    };
    let fg = match outcome {
        Done => p.muted,
        NeedsYou => p.amber_ink,
        Failed => p.red_ink,
    };
    kui_ui::div(ui)
        .h(18.0)
        .px_pad(6.0)
        .flex_none()
        .rounded(4.0)
        .bg(bg)
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, outcome.label(ui))
                .text_size(11.0)
                .font_medium()
                .text_color(fg)
                .whitespace_nowrap()
        )
}

fn skeleton_bar(ui: kui_ui::Ui&, w: f32, h: f32, radius: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let pulse: f32 = if ui.reduced_motion || kui::disabled_motion() {
        0.55
    } else {
        0.42 + 0.26 * abs(sin(phase * TAU))
    };
    kui_ui::div(ui)
        .w(max(2.0, w))
        .h(h)
        .flex_none()
        .rounded(radius)
        .bg(p.chip_hover.opacity(pulse))
}

// --- Filter Pills & Header ---

fn render_filter_pills(s: const AgentSchedulesScreen&, ui: kui_ui::Ui&, base: u64, in_header: bool, p: kui::ProPalette) -> kui_ui::El {
    let tablist_id = filter_tablist_id(base, in_header);
    let sel_idx = filter_to_i64(s.filter);
    let sel_tab_id = filter_tab_id(base, in_header, sel_idx);
    let labels: const u8[:][3] = [
        kui::tr(ui, "All", "全部"),
        kui::tr(ui, "Active", "启用中"),
        kui::tr(ui, "Paused", "已暂停"),
    ];

    var pill_row = kui_ui::div(ui)
        .id_u64(tablist_id)
        .role(kgpui::Role.TabList)
        .relative()
        .flex_row()
        .items_center()
        .gap(3.0)
        .child(kui::pro_pill_indicator(ui, tablist_id, sel_tab_id, 6.0, p.chip, kgpui::transparent_black(), false));

    for fi in 0..3 {
        let selected = sel_idx == fi;
        let tab_id = filter_tab_id(base, in_header, fi);
        var txt = kui_ui::text_el(ui, labels[fi])
            .text_size(12.5)
            .text_color(if selected { p.ink } else { p.muted })
            .whitespace_nowrap();
        if selected { txt = txt.font_medium(); }
        pill_row = pill_row.child(
            kui_ui::div(ui)
                .id_u64(tab_id)
                .role(kgpui::Role.Tab)
                .aria_label(labels[fi])
                .tab_index(0)
                .selected(selected)
                .relative()
                .h(26.0)
                .px_pad(8.0)
                .rounded(6.0)
                .hover_bg(if selected { kgpui::transparent_black() } else { p.hover })
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(txt)
        );
    }
    kui_ui::div(ui).flex_none().child(pill_row)
}

fn render_header(s: const AgentSchedulesScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let panel_open = s.standalone || s.shell.panel_open;
    let active_n = s.active_count();
    let total_n = s.schedules.len;
    let mobile_drawer = !s.standalone && ui.viewport_w < 680.0;

    var head = kui_ui::div(ui)
        .id_u64(key(base, "header"))
        .h(48.0)
        .w_full()
        .flex_none()
        .pl(if mobile_drawer { 46.0 } else { 20.0 })
        .pr(if !panel_open && !s.standalone { 52.0 } else { 16.0 })
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Schedules", "定时计划"))
                .id_u64(key(base, "header-title"))
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    if !s.loading && !s.empty && s.schedules.len > 0 {
        head = head.child(
            kui_ui::text_el(ui, str(active_n, " / ", total_n))
                .text_size(13.0)
                .text_color(p.faint)
                .whitespace_nowrap()
        );
    }

    if s.show_toolbar_actions && !s.loading {
        let new_btn, _ = kui::pro_btn_icon(
            ui,
            str(s.id_str, "-new-schedule"),
            kui::ProIcon.Plus,
            kui::tr(ui, "New schedule", "新建计划"),
            kui::ProBtnStyle.Secondary,
            26.0,
        );
        head = head
            .child(kui_ui::div(ui).flex_1())
            .child(s.render_filter_pills(ui, base, true, p))
            .child(new_btn);
    }

    head
}

// --- Around-Now Vector Activity Chart ---

fn draw_around_now_canvas(
    ui: kui_ui::Ui&,
    markers: const TimelineMarker[:],
    live: const LiveRunSnapshot&,
    ambient_secs: f32,
    reduced: bool,
    plot_w: f32,
    plot_h: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if plot_w <= 8.0 || plot_h <= 8.0 {
        return kui_ui::canvas_el(ui, max(1.0, plot_w), max(1.0, plot_h), dl.vertices);
    }

    // 1. Subtle horizontal grid lines
    let grid_ys: f32[3] = [36.0, 62.0, 88.0];
    for gi in 0..3 {
        let y = (grid_ys[gi] / CHART_PLOT_H) * plot_h;
        pb.reset();
        pb.move_to(kui_ui::point(0.0, y));
        pb.line_to(kui_ui::point(plot_w, y));
        pb.stroke_into(dl, 1.0, p.line.opacity(0.42), false);
    }

    // 2. Solid baseline
    let base_y = ((CHART_PLOT_H - 0.5) / CHART_PLOT_H) * plot_h;
    pb.reset();
    pb.move_to(kui_ui::point(0.0, base_y));
    pb.line_to(kui_ui::point(plot_w, base_y));
    pb.stroke_into(dl, 1.0, p.line, false);

    // 3. Vertical run markers (stems + top glyphs, all 4 TimelineRunState variants)
    let top_y = (32.0 / CHART_PLOT_H) * plot_h;
    for mi in 0..markers.len {
        let m = markers[mi];
        let mx = m.x_fraction * plot_w;
        let tone_c = if m.state == TimelineRunState.Failed { p.red } else { m.tone.resolve(p) };
        match m.state {
            Next => {
                paint_dashed_vertical(dl, pb, mx, top_y + 3.5, base_y, tone_c.opacity(0.45));
                paint_disc(dl, pb, mx, top_y, 3.6, p.card);
                paint_circle_stroke(dl, pb, mx, top_y, 3.0, 1.5, tone_c);
            },
            Running => {
                pb.reset();
                pb.move_to(kui_ui::point(mx, top_y));
                pb.line_to(kui_ui::point(mx, base_y));
                pb.stroke_into(dl, 1.4, tone_c.opacity(0.9), false);
                paint_disc(dl, pb, mx, top_y, 4.5, tone_c.opacity(0.24));
                paint_disc(dl, pb, mx, top_y, 2.8, tone_c);
            },
            Ran => {
                pb.reset();
                pb.move_to(kui_ui::point(mx, top_y));
                pb.line_to(kui_ui::point(mx, base_y));
                pb.stroke_into(dl, 1.0, tone_c.opacity(0.55), false);
                paint_square(dl, pb, mx, top_y, 2.5, tone_c);
            },
            Failed => {
                pb.reset();
                pb.move_to(kui_ui::point(mx, top_y));
                pb.line_to(kui_ui::point(mx, base_y));
                pb.stroke_into(dl, 1.0, tone_c.opacity(0.8), false);
                paint_square(dl, pb, mx, top_y, 2.5, tone_c);
            },
        }
    }

    // 4. Smooth 5x Catmull-Rom interpolated activity curve up to `now`
    var adj_x: f32[24] = ACTIVITY_CURVE_X;
    var adj_y: f32[24] = ACTIVITY_CURVE_Y;
    let run_lift: f32 = if live.active { sin(live.pct * PI) } else { 0.0 };
    if run_lift > 0.001 {
        for i in 19..24 {
            let w_tail = ((i + 5 - 24 + 1) as f32) / 5.0;
            adj_y[i] -= 32.0 * run_lift * w_tail * w_tail;
        }
    }

    var sx_pts: f32[>..] = [];
    var sy_pts: f32[>..] = [];
    sample_smooth_curve(adj_x, adj_y, 5, sx_pts, sy_pts);

    if sx_pts.len >= 2 {
        var min_y: f32 = base_y;
        for i in 0..sy_pts.len {
            let py = (sy_pts[i] / CHART_PLOT_H) * plot_h;
            if py < min_y { min_y = py; }
        }
        let span_y = max(1.0, base_y - min_y);

        // Vertical linear gradient fill (`blue@0.15` at curve top -> `0` at baseline)
        let start_v = dl.begin_tris();
        let top_col = kui_ui::to_rgba(p.blue.opacity(0.15));
        for i in 1..sx_pts.len {
            let x0 = (sx_pts[i - 1] / CHART_VB_W) * plot_w;
            let y0 = (sy_pts[i - 1] / CHART_PLOT_H) * plot_h;
            let x1 = (sx_pts[i] / CHART_VB_W) * plot_w;
            let y1 = (sy_pts[i] / CHART_PLOT_H) * plot_h;
            dl.emit_tri(x0, y0, x1, y1, x1, base_y, top_col);
            dl.emit_tri(x0, y0, x1, base_y, x0, base_y, top_col);
        }
        for vi in (start_v as i64)..dl.vertices.len {
            let t_grad = kui_ui::clamp01((base_y - dl.vertices[vi].y) / span_y);
            dl.vertices[vi].a *= t_grad;
        }
        dl.end_tris(start_v);

        // Smooth blue line stroke (1.75px)
        pb.reset();
        let x0 = (sx_pts[0] / CHART_VB_W) * plot_w;
        let y0 = (sy_pts[0] / CHART_PLOT_H) * plot_h;
        pb.move_to(kui_ui::point(x0, y0));
        for i in 1..sx_pts.len {
            let vx = (sx_pts[i] / CHART_VB_W) * plot_w;
            let vy = (sy_pts[i] / CHART_PLOT_H) * plot_h;
            pb.line_to(kui_ui::point(vx, vy));
        }
        pb.stroke_into(dl, 1.75, p.blue, true);

        // Breathing 2.2s `now` halo (7..11px) + white ring (4.8px) + blue dot (3.3px)
        let last_idx = sx_pts.len - 1;
        let head_x = (sx_pts[last_idx] / CHART_VB_W) * plot_w;
        let head_y = (sy_pts[last_idx] / CHART_PLOT_H) * plot_h;
        if !reduced {
            let glow_pulse = 0.5 + 0.5 * sin((ambient_secs / 2.2) * TAU);
            let glow_r = 7.0 + 4.0 * glow_pulse;
            let glow_a = 0.22 - 0.12 * glow_pulse;
            paint_disc(dl, pb, head_x, head_y, glow_r, p.blue.opacity(glow_a));
        }
        paint_disc(dl, pb, head_x, head_y, 4.8, p.card);
        paint_disc(dl, pb, head_x, head_y, 3.3, p.blue);
    }

    kui_ui::canvas_el(ui, plot_w, plot_h, dl.vertices)
}

fn render_around_now_section(
    s: const AgentSchedulesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    live: const LiveRunSnapshot&,
    plot_w: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let ambient_secs = max(0.0, (kui_ui::now_secs() - s.clock_origin) as f32);
    let active_markers = build_active_markers(s, live);

    let rate_num: i64 = if live.active { 4 } else { 1 };
    let rate_unit = if rate_num == 1 {
        kui::tr(ui, "action / 10 min", "次动作 / 10 分钟")
    } else {
        kui::tr(ui, "actions / 10 min", "次动作 / 10 分钟")
    };

    if !reduced && live.active {
        ui.request_animation_frame();
    }

    let plot_height: f32 = 96.0;
    let marker_top_px = (32.0 / CHART_PLOT_H) * plot_height;

    var plot_box = kui_ui::div(ui)
        .id_u64(key(base, "plot-box"))
        .relative()
        .w(plot_w)
        .h(plot_height)
        .child(draw_around_now_canvas(ui, active_markers, live, ambient_secs, reduced, plot_w, plot_height, p));

    // Interactive keyboard/pointer buttons on each run marker
    for mi in 0..active_markers.len {
        let marker = active_markers[mi];
        let aria = str(marker.schedule_name, ", ", marker.time_label, ", ", marker.status_label);
        let mx = marker.x_fraction * plot_w - 10.0;
        let my = max(0.0, marker_top_px - 10.0);
        plot_box = plot_box.child(
            kui_ui::div(ui)
                .id_u64(marker_id(base, mi))
                .role(kgpui::Role.Button)
                .aria_label(aria)
                .tab_index(0)
                .absolute()
                .left(mx)
                .top(my)
                .size(20.0)
                .rounded(6.0)
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
        );
    }

    // Floating progress chip beside the glowing `now` dot while a manual run is active
    if live.active {
        let pct_num = round(live.pct * 100.0) as i64;
        let chip_left = NOW_X_FRAC * plot_w + 10.0;
        let chip_max_w = min(220.0, max(110.0, plot_w - chip_left - 2.0));
        plot_box = plot_box.child(
            kui_ui::div(ui)
                .id_u64(key(base, "live-chip"))
                .absolute()
                .left(chip_left)
                .top(8.0)
                .max_w(chip_max_w)
                .px_pad(8.0)
                .py_pad(3.0)
                .rounded(7.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_progress_ring(ui, live.pct, 13.0, p.blue, 1.8))
                .child(
                    kui_ui::text_el(ui, live.schedule_name)
                        .min_w_0()
                        .truncate()
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, str(pct_num, "%"))
                        .flex_none()
                        .text_size(12.0)
                        .text_color(p.muted)
                        .whitespace_nowrap()
                )
        );
    }

    // Exact CHART_TICKS X-axis clock ticks row (positioned by x-fraction, NOT justify_between)
    var ticks_row = kui_ui::div(ui).relative().w(plot_w).h(16.0).mt(3.0);
    for ti in 0..6 {
        let tx = CHART_TICK_X[ti] * plot_w - 18.0;
        ticks_row = ticks_row.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(key(base, "chart-tick"), ti))
                .absolute()
                .left(tx)
                .top(0.0)
                .w(36.0)
                .flex_row()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, CHART_TICK_LABELS[ti])
                        .text_size(11.0)
                        .text_color(p.faint)
                        .whitespace_nowrap()
                )
        );
    }

    // Status line under the chart
    var first_active: i64 = -1;
    for i in 0..s.schedules.len {
        if !s.schedules[i].paused {
            first_active = i;
            break;
        }
    }

    let status_row = if live.active {
        let pct_num = round(live.pct * 100.0) as i64;
        kui_ui::div(ui)
            .id_u64(key(base, "chart-status"))
            .flex_row()
            .items_center()
            .gap(6.0)
            .min_w_0()
            .child(kui_ui::div(ui).size(7.0).flex_none().rounded_full().bg(p.blue))
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Running now:", "正在运行："))
                    .flex_none()
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            )
            .child(
                kui_ui::text_el(ui, live.schedule_name)
                    .min_w_0()
                    .truncate()
                    .text_size(13.0)
                    .text_color(p.text)
            )
            .child(
                kui_ui::text_el(ui, str("· ", pct_num, "%"))
                    .flex_none()
                    .text_size(13.0)
                    .text_color(p.faint)
                    .whitespace_nowrap()
            )
    } else if first_active >= 0 {
        let ns = s.schedules[first_active];
        let next_time = short_time_part(ns.next_when);
        kui_ui::div(ui)
            .id_u64(key(base, "chart-status"))
            .flex_row()
            .items_center()
            .gap(5.0)
            .min_w_0()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Next:", "下次运行："))
                    .flex_none()
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            )
            .child(
                kui_ui::text_el(ui, ns.name)
                    .min_w_0()
                    .truncate()
                    .text_size(13.0)
                    .text_color(p.text)
            )
            .child(
                kui_ui::text_el(ui, str("· ", next_time, ", ", ns.next_relative))
                    .flex_none()
                    .text_size(13.0)
                    .text_color(p.faint)
                    .whitespace_nowrap()
            )
    } else {
        kui_ui::div(ui)
            .id_u64(key(base, "chart-status"))
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "All schedules paused", "所有定时计划均已暂停"))
                    .text_size(13.0)
                    .text_color(p.faint)
            )
    };

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Around now", "当前时段"))
                .text_size(12.0)
                .font_medium()
                .text_color(p.muted)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .px_pad(16.0)
                .py_pad(14.0)
                .flex_col()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(12.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Agent activity", "智能体活动"))
                                .text_size(12.0)
                                .text_color(p.muted)
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(4.0)
                                .child(
                                    kui_ui::text_el(ui, str(rate_num))
                                        .text_size(12.0)
                                        .font_medium()
                                        .text_color(p.ink)
                                )
                                .child(
                                    kui_ui::text_el(ui, rate_unit)
                                        .text_size(12.0)
                                        .text_color(p.muted)
                                )
                        )
                )
                .child(kui_ui::div(ui).w_full().flex_col().child(plot_box).child(ticks_row))
                .child(status_row)
        )
}

// --- Schedule List Row (Desktop Horizontal + Mobile Tiny Stacked) ---

fn render_schedule_row(
    s: const AgentSchedulesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    sched: const AgentSchedule&,
    narrow: bool,
    tiny: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let selected = s.has_selected && s.selected_id == sched.id;
    let tone_c = sched.tone.resolve(p);
    let mark = schedule_tone_mark(ui, tone_c, sched.paused);
    let row_bg = if selected {
        if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.045) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.038) }
    } else {
        kgpui::transparent_black()
    };

    let aria_row = if sched.paused {
        str(sched.name, ", ", sched.cadence, ", ", kui::tr(ui, "Paused", "已暂停"), ", last run ", sched.last_outcome.label(ui))
    } else {
        str(sched.name, ", ", sched.cadence, ", next ", sched.next_when, ", last run ", sched.last_outcome.label(ui))
    };

    var main_btn = kui_ui::div(ui)
        .id_u64(row_id(base, sched.id))
        .role(kgpui::Role.Button)
        .aria_label(aria_row)
        .tab_index(0)
        .selected(selected)
        .flex_1()
        .min_w_0()
        .min_h(if tiny { 56.0 } else { 42.0 })
        .pl(12.0)
        .py_pad(if tiny { 8.0 } else { 0.0 })
        .rounded(10.0)
        .flex_row()
        .items_center()
        .gap(12.0)
        .cursor_pointer()
        .focus_ring(p.focus);

    if tiny {
        let next_str: const u8[:] = if sched.paused {
            kui::tr(ui, "Paused", "已暂停")
        } else {
            sched.next_when
        };
        main_btn = main_btn
            .items_start()
            .child(kui_ui::div(ui).mt(6.0).child(mark))
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(1.0)
                    .child(
                        kui_ui::text_el(ui, sched.name)
                            .truncate()
                            .text_size(13.0)
                            .font_medium()
                            .text_color(if sched.paused { p.text } else { p.ink })
                    )
                    .child(
                        kui_ui::text_el(ui, sched.cadence)
                            .truncate()
                            .text_size(12.0)
                            .text_color(p.muted)
                    )
                    .child(
                        kui_ui::text_el(ui, next_str)
                            .truncate()
                            .text_size(12.0)
                            .text_color(if sched.paused { p.faint } else { p.ink })
                    )
            );
    } else {
        // Desktop (> 440px): name (max_w 200) and cadence (flex_1) side-by-side horizontally!
        var text_group = kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(
                kui_ui::text_el(ui, sched.name)
                    .id_u64(kui_ui::eid_child(key(base, "row-name"), sched.id))
                    .flex_none()
                    .max_w(200.0)
                    .truncate()
                    .text_size(13.0)
                    .font_medium()
                    .text_color(if sched.paused { p.text } else { p.ink })
            )
            .child(
                kui_ui::text_el(ui, sched.cadence)
                    .id_u64(kui_ui::eid_child(key(base, "row-cad"), sched.id))
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .text_size(13.0)
                    .text_color(p.muted)
            );

        if sched.apps.len > 0 {
            var app_strip = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
            for ai in 0..min(sched.apps.len, 3) {
                app_strip = app_strip.child(kui::pro_app_tile(ui, sched.apps[ai], 18.0));
            }
            text_group = text_group.child(app_strip);
        }

        let next_col = if sched.paused {
            var nc = kui_ui::div(ui).flex_none().flex_row().justify_end();
            if !narrow { nc = nc.w(190.0); }
            nc.child(
                kui_ui::text_el(ui, kui::tr(ui, "Paused", "已暂停"))
                    .text_size(12.5)
                    .text_color(p.faint)
                    .whitespace_nowrap()
            )
        } else {
            var nc = kui_ui::div(ui).flex_none().flex_row().items_center().justify_end().gap(6.0);
            if !narrow { nc = nc.w(190.0); }
            nc = nc.child(
                kui_ui::text_el(ui, sched.next_when)
                    .text_size(13.0)
                    .text_color(p.ink)
                    .whitespace_nowrap()
            );
            if !narrow {
                nc = nc.child(
                    kui_ui::text_el(ui, sched.next_relative)
                        .text_size(12.0)
                        .text_color(p.faint)
                        .whitespace_nowrap()
                );
            }
            nc
        };

        main_btn = main_btn.child(mark).child(text_group).child(next_col);

        if !narrow {
            main_btn = main_btn
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .w(78.0)
                        .flex_row()
                        .justify_end()
                        .child(outcome_badge(ui, sched.last_outcome, p))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .w(60.0)
                        .flex_row()
                        .justify_end()
                        .child(
                            kui_ui::text_el(ui, format_schedule_cost(sched.cost_eur))
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap()
                        )
                );
        }
    }

    let switch_aria = str(
        sched.name,
        ": ",
        if sched.paused { kui::tr(ui, "Resume", "恢复") } else { kui::tr(ui, "Pause", "暂停") },
    );
    let sw_str = switch_id_str(s.id_str, sched.id);
    let sw_eid = kui_ui::eid_hash(sw_str);
    // `update()` already flipped `sched.paused` on click; pass the pre-click value so
    // `pro_switch_aria` flips once to `!sched.paused` on this exact frame.
    let sw_in = if ui.was_clicked(sw_eid) { sched.paused } else { !sched.paused };
    let sw_el, _ = kui::pro_switch_aria(ui, sw_str, sw_in, switch_aria, 30.0, 18.0, true);

    kui_ui::div(ui)
        .pr(10.0)
        .rounded(10.0)
        .bg(row_bg)
        .hover_bg(if selected { row_bg } else { p.hover })
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(main_btn)
        .child(sw_el)
}

// --- New Schedule Modal (Backdrop-Dismissible + pro_phase + pro_pill_indicator) ---

fn render_create_modal(s: const AgentSchedulesScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El, bool {
    let amount = kui::pro_phase(ui, key(base, "create-sched-pres"), s.create_modal_open, 0.22, 0.16);
    if !s.create_modal_open && amount <= 0.002 {
        return kui_ui::div(ui), false;
    }

    let interactive = s.create_modal_open;
    let pi_cur = max(0, min(2, s.draft_preset_idx));
    let ci_cur = max(0, min(2, s.draft_cadence_idx));

    let preset_tabs_id = key(base, "modal-preset-tabs");
    var preset_tabs = kui_ui::div(ui)
        .id_u64(preset_tabs_id)
        .role(kgpui::Role.TabList)
        .relative()
        .w_full()
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, preset_tabs_id, modal_preset_id(base, pi_cur), 6.0, p.card, p.line, true));

    for pi in 0..3 {
        let sel = pi_cur == pi;
        let lbl = create_modal_preset_title(ui, pi);
        var txt = kui_ui::text_el(ui, lbl)
            .text_size(12.0)
            .text_color(if sel { p.ink } else { p.muted })
            .truncate();
        if sel { txt = txt.font_medium(); }
        var tab = kui_ui::div(ui)
            .role(kgpui::Role.Tab)
            .selected(sel)
            .relative()
            .flex_1()
            .min_w_0()
            .h(26.0)
            .px_pad(8.0)
            .rounded(6.0)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(txt);
        if interactive {
            tab = tab.id_u64(modal_preset_id(base, pi)).tab_index(0).focus_ring(p.focus);
        }
        preset_tabs = preset_tabs.child(tab);
    }

    let cad_tabs_id = key(base, "modal-cad-tabs");
    var cad_tabs = kui_ui::div(ui)
        .id_u64(cad_tabs_id)
        .role(kgpui::Role.TabList)
        .relative()
        .w_full()
        .p(2.0)
        .rounded(8.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(ui, cad_tabs_id, modal_cad_id(base, ci_cur), 6.0, p.card, p.line, true));

    for ci in 0..3 {
        let sel = ci_cur == ci;
        let lbl = create_modal_cadence_label(ui, ci);
        var txt = kui_ui::text_el(ui, lbl)
            .text_size(12.0)
            .text_color(if sel { p.ink } else { p.muted })
            .truncate();
        if sel { txt = txt.font_medium(); }
        var tab = kui_ui::div(ui)
            .role(kgpui::Role.Tab)
            .selected(sel)
            .relative()
            .flex_1()
            .min_w_0()
            .h(26.0)
            .px_pad(8.0)
            .rounded(6.0)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(txt);
        if interactive {
            tab = tab.id_u64(modal_cad_id(base, ci)).tab_index(0).focus_ring(p.focus);
        }
        cad_tabs = cad_tabs.child(tab);
    }

    var tone_row = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    for ti in 0..5 {
        let tone = MODAL_TONES[ti];
        let active = s.draft_tone == tone;
        let tc = tone.resolve(p);
        var swatch = kui_ui::div(ui)
            .role(kgpui::Role.RadioButton)
            .checked(active)
            .size(22.0)
            .rounded_full()
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui_ui::div(ui).size(12.0).rounded_full().bg(tc));
        if active { swatch = swatch.border_2().border_color(tc); }
        if interactive { swatch = swatch.id_u64(modal_tone_id(base, ti)).tab_index(0).focus_ring(p.focus); }
        tone_row = tone_row.child(swatch);
    }

    let close_id = if interactive { str(s.id_str, "-sched-modal-close") } else { str("_closing-modal-close") };
    let cancel_id = if interactive { str(s.id_str, "-sched-modal-cancel") } else { str("_closing-modal-cancel") };
    let submit_id = if interactive { str(s.id_str, "-sched-modal-submit") } else { str("_closing-modal-submit") };

    let close_btn, _ = kui::pro_icon_btn(ui, close_id, kui::ProIcon.Close, kui::tr(ui, "Close", "关闭"), 28.0, false);
    let cancel_btn, _ = kui::pro_btn(ui, cancel_id, kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Ghost, 28.0);
    let submit_btn, _ = kui::pro_btn_icon(ui, submit_id, kui::ProIcon.Check, kui::tr(ui, "Create schedule", "创建计划"), kui::ProBtnStyle.Primary, 28.0);

    var dialog = kui_ui::div(ui)
        .relative()
        .top(8.0 * (1.0 - amount))
        .opacity(amount)
        .w_full()
        .max_w(440.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .px_pad(16.0)
                .pt(14.0)
                .pb(10.0)
                .border_b_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "New schedule", "新建定时计划"))
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(close_btn)
        )
        .child(
            kui_ui::div(ui)
                .p(16.0)
                .flex_col()
                .gap(14.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Workflow template", "工作流模板"))
                                .text_size(12.0)
                                .font_medium()
                                .text_color(p.muted)
                        )
                        .child(preset_tabs)
                )
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Cadence", "执行频率"))
                                .text_size(12.0)
                                .font_medium()
                                .text_color(p.muted)
                        )
                        .child(cad_tabs)
                )
                .child(
                    kui_ui::div(ui)
                        .p(10.0)
                        .rounded(8.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(p.line)
                        .child(
                            kui_ui::text_el(ui, create_modal_preset_prompt(pi_cur))
                                .text_size(12.5)
                                .line_height(18.0)
                                .text_color(p.text)
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Accent color", "标记颜色"))
                                .text_size(12.0)
                                .font_medium()
                                .text_color(p.muted)
                        )
                        .child(tone_row)
                )
        )
        .child(
            kui_ui::div(ui)
                .px_pad(16.0)
                .py_pad(12.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .justify_end()
                .gap(8.0)
                .child(cancel_btn)
                .child(submit_btn)
        );
    if interactive {
        dialog = dialog.id_u64(key(base, "sched-modal-dialog"));
    }

    let scrim_base: f32 = if p.dark { 0.44 } else { 0.18 };
    var scrim = kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(30)
        .inset_0()
        .p(16.0)
        .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_base * amount))
        .flex_row()
        .items_center()
        .justify_center()
        .child(dialog);
    if interactive {
        scrim = scrim.id_u64(key(base, "sched-modal-scrim"));
    }
    return scrim, true;
}

// --- Loading Skeleton Body ---

fn render_loading_body(ui: kui_ui::Ui&, narrow: bool, tiny: bool, plot_w: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    var rows = kui_ui::div(ui).ml(-10.0).mr(-10.0).flex_col().gap(2.0);
    let nws: f32[7] = [116.0, 92.0, 104.0, 128.0, 98.0, 120.0, 90.0];
    let cws: f32[7] = [148.0, 162.0, 140.0, 136.0, 128.0, 154.0, 118.0];
    let xws: f32[7] = [126.0, 118.0, 112.0, 130.0, 108.0, 122.0, 74.0];

    for i in 0..7 {
        let ph = phase + i * 0.07;
        var row = kui_ui::div(ui)
            .h(42.0)
            .px_pad(12.0)
            .flex_row()
            .items_center()
            .gap(12.0)
            .child(skeleton_bar(ui, 8.0, 8.0, 2.0, ph, p));

        if tiny {
            row = row.child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .gap(4.0)
                    .child(skeleton_bar(ui, min(nws[i], max(60.0, plot_w - 80.0)), 12.0, 4.0, ph, p))
                    .child(skeleton_bar(ui, min(cws[i], max(72.0, plot_w - 64.0)), 10.0, 4.0, ph + 0.1, p))
            );
        } else {
            row = row
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(skeleton_bar(ui, nws[i], 12.0, 4.0, ph, p))
                        .child(skeleton_bar(ui, min(cws[i], max(48.0, plot_w * 0.25)), 11.0, 4.0, ph + 0.1, p))
                )
                .child(skeleton_bar(ui, xws[i], 11.0, 4.0, ph + 0.15, p));
            if !narrow {
                row = row
                    .child(skeleton_bar(ui, 48.0, 18.0, 4.0, ph + 0.2, p))
                    .child(skeleton_bar(ui, 42.0, 11.0, 4.0, ph + 0.25, p));
            }
        }
        row = row.child(skeleton_bar(ui, 30.0, 18.0, 9.0, ph + 0.3, p));
        rows = rows.child(row);
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(28.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(skeleton_bar(ui, 72.0, 11.0, 4.0, phase, p))
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .rounded(10.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .px_pad(16.0)
                        .py_pad(14.0)
                        .flex_col()
                        .gap(12.0)
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .child(skeleton_bar(ui, 84.0, 11.0, 4.0, phase, p))
                                .child(skeleton_bar(ui, 96.0, 11.0, 4.0, phase + 0.1, p))
                        )
                        .child(skeleton_bar(ui, min(320.0, max(120.0, plot_w)), 84.0, 6.0, phase + 0.15, p))
                        .child(skeleton_bar(ui, min(196.0, max(100.0, plot_w)), 12.0, 4.0, phase + 0.2, p))
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(skeleton_bar(ui, 64.0, 11.0, 4.0, phase, p))
                .child(rows)
        )
}

// --- Main Page Render ---

fn render_page(
    s: const AgentSchedulesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    page_w: f32,
    live: const LiveRunSnapshot&,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let narrow = page_w <= 640.0;
    let tiny = page_w <= 440.0;
    let pad_x: f32 = if narrow { 16.0 } else { 24.0 };
    let inner_w = max(120.0, min(page_w, 760.0) - pad_x * 2.0);
    let plot_w = max(120.0, inner_w - 34.0);

    let header = s.render_header(ui, base, p);

    let content = if s.loading {
        render_loading_body(ui, narrow, tiny, plot_w, skel_phase, p)
    } else if s.empty || s.schedules.len == 0 {
        let cta_lbl = kui::tr(ui, "Ask in Thread", "在会话中创建");
        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .items_center()
            .gap(12.0)
            .child(
                kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Calendar,
                    kui::tr(ui, "No schedules yet", "暂无定时计划"),
                    kui::tr(
                        ui,
                        "Ask your agent in Thread to repeat any task – every morning, every weekday or on the first of the month.",
                        "在会话中让智能体按固定节奏重复执行任务——每天早晨、每个工作日或每月一日。",
                    ),
                )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "empty-ask-thread"))
                    .role(kgpui::Role.Button)
                    .aria_label(cta_lbl)
                    .tab_index(0)
                    .h(32.0)
                    .px_pad(12.0)
                    .rounded(7.0)
                    .bg(p.primary)
                    .hover_bg(p.primary.opacity(0.88))
                    .focus_ring(p.focus)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(
                        kui_ui::text_el(ui, cta_lbl)
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.on_primary)
                            .whitespace_nowrap()
                    )
            )
    } else {
        let visible = s.visible_indices();
        var list = kui_ui::div(ui).ml(-10.0).mr(-10.0).flex_col().gap(2.0);
        if visible.len == 0 {
            list = list.child(
                kui_ui::text_el(
                    ui,
                    kui::tr(ui, "No schedules match this filter.", "当前筛选条件下暂无定时计划。"),
                )
                    .py_pad(20.0)
                    .px_pad(12.0)
                    .text_size(13.0)
                    .text_color(p.muted)
            );
        } else {
            for vi in 0..visible.len {
                let idx = visible[vi];
                list = list.child(s.render_schedule_row(ui, base, s.schedules[idx], narrow, tiny, p));
            }
        }

        let list_vtx = kui::pro_view_transition(ui, key(base, "sched-list-vtx"), filter_to_i64(s.filter), list);

        var sec_head = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Schedules", "计划列表"))
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.muted)
            );

        if !s.show_toolbar_actions {
            let new_btn, _ = kui::pro_btn_icon(
                ui,
                str(s.id_str, "-sec-new-schedule"),
                kui::ProIcon.Plus,
                kui::tr(ui, "New", "新建"),
                kui::ProBtnStyle.Secondary,
                26.0,
            );
            sec_head = sec_head.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(s.render_filter_pills(ui, base, false, p))
                    .child(new_btn)
            );
        }

        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(if narrow { 24.0 } else { 28.0 })
            .child(s.render_around_now_section(ui, base, live, plot_w, p))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_col()
                    .gap(8.0)
                    .child(sec_head)
                    .child(list_vtx)
            )
    };

    let body_wrap = kui_ui::div(ui)
        .id_u64(key(base, "body-wrap"))
        .w_full()
        .max_w(760.0)
        .flex_none()
        .px_pad(pad_x)
        .pt(if narrow { 16.0 } else { 24.0 })
        .pb(if narrow { 40.0 } else { 48.0 })
        .flex_col()
        .child(content);

    var page = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .tab_index(0)
        .relative()
        .size_full()
        .min_h_0()
        .min_w_0()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden()
        .child(header)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "scroll"))
                .flex_1()
                .min_h_0()
                .w_full()
                .overflow_y_scroll()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_none()
                        .flex_col()
                        .items_center()
                        .child(body_wrap)
                )
        );

    let modal_el, show_modal = s.render_create_modal(ui, base, p);
    if show_modal {
        page = page.child(modal_el);
    }
    page
}

// --- Right-Hand Schedule Inspector ---

fn render_inspector(
    s: const AgentSchedulesScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    live: const LiveRunSnapshot&,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El, u8[..64], kui::ProIcon, bool {
    var title_buf: u8[..64] = [];

    if s.loading {
        set64(title_buf, kui::tr(ui, "Schedule", "计划"));
        let ph = skel_phase;
        let skel = kui_ui::div(ui)
            .w_full()
            .p(14.0)
            .flex_col()
            .gap(20.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_start()
                    .gap(10.0)
                    .child(kui_ui::div(ui).mt(6.0).child(skeleton_bar(ui, 8.0, 8.0, 2.0, ph, p)))
                    .child(
                        kui_ui::div(ui)
                            .flex_col()
                            .gap(6.0)
                            .child(skeleton_bar(ui, 136.0, 15.0, 4.0, ph, p))
                            .child(skeleton_bar(ui, 178.0, 11.0, 4.0, ph + 0.1, p))
                    )
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(skeleton_bar(ui, 82.0, 28.0, 6.0, ph + 0.15, p))
                    .child(skeleton_bar(ui, 70.0, 28.0, 6.0, ph + 0.2, p))
            )
            .child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(8.0)
                    .child(skeleton_bar(ui, 72.0, 11.0, 4.0, ph, p))
                    .child(skeleton_bar(ui, 240.0, 46.0, 6.0, ph + 0.1, p))
            )
            .child(
                kui_ui::div(ui)
                    .flex_col()
                    .gap(8.0)
                    .child(skeleton_bar(ui, 64.0, 11.0, 4.0, ph, p))
                    .child(skeleton_bar(ui, 240.0, 80.0, 10.0, ph + 0.15, p))
            );
        return skel, title_buf, kui::ProIcon.Refresh, true;
    }

    if s.empty || s.schedules.len == 0 {
        set64(title_buf, kui::tr(ui, "Schedule", "计划"));
        let empty_panel = kui_ui::div(ui)
            .w_full()
            .min_h(240.0)
            .p(16.0)
            .flex_col()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Nothing open", "未打开任何计划"))
                    .text_size(13.0)
                    .text_color(p.faint)
            );
        return empty_panel, title_buf, kui::ProIcon.Refresh, true;
    }

    if !s.has_selected {
        return kui_ui::div(ui), title_buf, kui::ProIcon.Refresh, false;
    }
    let idx = s.find_schedule_idx(s.selected_id);
    if idx < 0 {
        return kui_ui::div(ui), title_buf, kui::ProIcon.Refresh, false;
    }

    let sched = s.schedules[idx];
    set64(title_buf, sched.name);
    let tone_c = sched.tone.resolve(p);
    let is_running_this = live.active && live.schedule_id == sched.id;
    let run_pct: f32 = if is_running_this { live.pct } else { 0.0 };

    let subtitle = if sched.has_project && sched.project.len > 0 {
        str(sched.cadence, " · ", sched.project)
    } else {
        str(sched.cadence)
    };

    // Run now / Running… button
    let run_btn = kui_ui::div(ui)
        .id_u64(key(base, "panel-run-now"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Run now", "立即运行"))
        .tab_index(0)
        .h(28.0)
        .pl(8.0)
        .pr(10.0)
        .rounded(6.0)
        .bg(p.primary)
        .hover_bg(p.primary.opacity(0.88))
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(
            if is_running_this {
                kui::pro_progress_ring(ui, run_pct, 13.0, p.on_primary, 1.8)
            } else {
                kui::pro_icon(ui, kui::ProIcon.Play, 13.0, p.on_primary)
            }
        )
        .child(
            kui_ui::text_el(
                ui,
                if is_running_this { kui::tr(ui, "Running…", "运行中…") } else { kui::tr(ui, "Run now", "立即运行") },
            )
                .text_size(13.0)
                .font_medium()
                .text_color(p.on_primary)
                .whitespace_nowrap()
        );

    let pause_label = if sched.paused { kui::tr(ui, "Resume", "恢复") } else { kui::tr(ui, "Pause", "暂停") };
    let pause_icon = if sched.paused { kui::ProIcon.Play } else { kui::ProIcon.Pause };
    let pause_btn = kui_ui::div(ui)
        .id_u64(key(base, "panel-pause"))
        .role(kgpui::Role.Button)
        .aria_label(pause_label)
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
        .flex_row()
        .items_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, pause_icon, 13.0, p.muted))
        .child(
            kui_ui::text_el(ui, pause_label)
                .text_size(13.0)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    // Prompt section (`What it does`) with >220-char truncation & Show all/Show less
    let long_prompt = count_utf8_chars(sched.prompt) > 220;
    let shown_prompt: u8[>..] = if long_prompt && !s.prompt_expanded {
        let cut = utf8_prefix_bytes(sched.prompt, 220);
        str(sched.prompt[0..cut], "…")
    } else {
        str(sched.prompt)
    };

    var prompt_sec = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "What it does", "执行说明"))
                .text_size(12.0)
                .font_medium()
                .text_color(p.muted)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .gap(10.0)
                .child(kui_ui::div(ui).w(2.0).flex_none().rounded(1.0).bg(p.line_strong))
                .child(
                    kui_ui::text_el(ui, shown_prompt)
                        .flex_1()
                        .min_w_0()
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.text)
                )
        );

    if long_prompt {
        let toggle_txt = if s.prompt_expanded {
            kui::tr(ui, "Show less", "收起")
        } else {
            kui::tr(ui, "Show all", "展开全部")
        };
        prompt_sec = prompt_sec.child(
            kui_ui::div(ui)
                .flex_row()
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "toggle-prompt"))
                        .role(kgpui::Role.Button)
                        .aria_label(toggle_txt)
                        .tab_index(0)
                        .h(24.0)
                        .px_pad(6.0)
                        .rounded(5.0)
                        .hover_bg(p.chip)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(
                            kui_ui::text_el(ui, toggle_txt)
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap()
                        )
                )
        );
    }

    // Next runs section
    let next_runs_body = if sched.paused {
        kui_ui::text_el(
            ui,
            kui::tr(ui, "Paused – resume to schedule upcoming runs.", "已暂停——恢复后将继续安排后续运行。"),
        )
            .text_size(13.0)
            .text_color(p.faint)
    } else if sched.upcoming.len == 0 {
        kui_ui::text_el(ui, kui::tr(ui, "No upcoming runs", "暂无后续运行"))
            .text_size(13.0)
            .text_color(p.faint)
    } else {
        var card = kui_ui::div(ui)
            .w_full()
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .px_pad(12.0)
            .py_pad(2.0)
            .flex_col();

        for ri in 0..sched.upcoming.len {
            let run = sched.upcoming[ri];
            let skipped = run.skipped;
            let action_lbl = if skipped { kui::tr(ui, "Restore", "恢复") } else { kui::tr(ui, "Skip", "跳过") };

            var when_el = kui_ui::div(ui)
                .relative()
                .flex_none()
                .child(
                    kui_ui::text_el(ui, run.when)
                        .text_size(13.0)
                        .text_color(if skipped { p.faint } else { p.ink })
                        .whitespace_nowrap()
                );
            if skipped {
                when_el = when_el.child(
                    kui_ui::div(ui)
                        .id_u64(skip_strike_id(base, sched.id, ri))
                        .absolute()
                        .left(0.0)
                        .right(0.0)
                        .top(9.5)
                        .h(1.0)
                        .bg(p.faint)
                );
            }

            var nrow = kui_ui::div(ui)
                .w_full()
                .min_h(40.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(when_el)
                .child(
                    kui_ui::text_el(
                        ui,
                        if skipped { kui::tr(ui, "Skipped", "已跳过") } else { run.relative },
                    )
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(12.0)
                        .text_color(p.faint)
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(skip_btn_id(base, sched.id, ri))
                        .role(kgpui::Role.Button)
                        .aria_label(str(action_lbl, ": ", run.when))
                        .tab_index(0)
                        .h(26.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.chip)
                        .focus_ring(p.focus)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(
                            kui_ui::text_el(ui, action_lbl)
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap()
                        )
                );
            if ri > 0 { nrow = nrow.border_t_1().border_color(p.line_soft); }
            card = card.child(nrow);
        }
        card
    };

    // Last runs history section
    let history_body = if sched.history.len == 0 {
        kui_ui::text_el(ui, kui::tr(ui, "No past runs yet", "暂无历史运行记录"))
            .text_size(13.0)
            .text_color(p.faint)
    } else {
        var card = kui_ui::div(ui)
            .w_full()
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .px_pad(12.0)
            .py_pad(2.0)
            .flex_col();

        for hi in 0..sched.history.len {
            let rec = sched.history[hi];
            let meta_line: u8[>..] = if rec.has_cost {
                str(rec.at, " · ", format_schedule_cost(rec.cost_eur))
            } else {
                str(rec.at)
            };
            var hrow = kui_ui::div(ui)
                .w_full()
                .py_pad(8.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(1.0)
                        .child(
                            kui_ui::text_el(ui, rec.summary)
                                .truncate()
                                .text_size(13.0)
                                .line_height(20.0)
                                .text_color(p.ink)
                        )
                        .child(
                            kui_ui::text_el(ui, meta_line)
                                .truncate()
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.faint)
                        )
                )
                .child(outcome_badge(ui, rec.outcome, p));
            if hi > 0 { hrow = hrow.border_t_1().border_color(p.line_soft); }
            card = card.child(hrow);
        }
        card
    };

    // Floating cadence popover (`absolute().left(18).top(48) w(224) shadow_md`, `pro_phase`, non-interactive when closed)
    let cad_amt = kui::pro_phase(ui, key(base, "cad-pop-pres"), s.cadence_popover_open, 0.18, 0.14);
    var top_row = kui_ui::div(ui)
        .w_full()
        .relative()
        .flex_row()
        .items_start()
        .gap(10.0)
        .child(kui_ui::div(ui).mt(7.0).child(schedule_tone_mark(ui, tone_c, sched.paused)))
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(
                    kui_ui::text_el(ui, sched.name)
                        .text_size(15.0)
                        .line_height(22.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "panel-edit-cadence"))
                        .role(kgpui::Role.Button)
                        .aria_label(subtitle)
                        .expanded(s.cadence_popover_open)
                        .tab_index(0)
                        .ml(-4.0)
                        .px_pad(4.0)
                        .h(20.0)
                        .rounded(5.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .min_w_0()
                        .cursor_pointer()
                        .child(kui_ui::svg_el(ui, SVG_REPEAT, 12.0, 24.0, p.muted))
                        .child(
                            kui_ui::text_el(ui, subtitle)
                                .flex_1()
                                .min_w_0()
                                .truncate()
                                .text_size(12.0)
                                .text_color(p.muted)
                        )
                        .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 11.0, p.faint))
                )
        );

    if s.cadence_popover_open || cad_amt > 0.002 {
        let open_now = s.cadence_popover_open;
        var cad_menu = kui_ui::div(ui)
            .role(kgpui::Role.Menu)
            .w(224.0)
            .p(4.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_md()
            .flex_col()
            .gap(1.0);
        if open_now { cad_menu = cad_menu.id_u64(key(base, "cadence-menu")); }
        for ci in 0..5 {
            let cad = CADENCE_PRESETS[ci];
            let is_cur = sched.cadence == cad;
            var opt = kui_ui::div(ui)
                .role(kgpui::Role.MenuItem)
                .selected(is_cur)
                .h(28.0)
                .px_pad(8.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, cad)
                        .flex_1()
                        .min_w_0()
                        .truncate()
                        .text_size(12.0)
                        .text_color(if is_cur { p.ink } else { p.text })
                );
            if is_cur { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.ink)); }
            if open_now {
                opt = opt.id_u64(cad_opt_id(base, ci)).tab_index(0).focus_ring(p.focus);
            }
            cad_menu = cad_menu.child(opt);
        }
        top_row = top_row.child(
            kui_ui::div(ui)
                .absolute()
                .overlay()
                .z_index(20)
                .left(18.0)
                .top(48.0)
                .child(
                    kui_ui::div(ui)
                        .relative()
                        .top(-4.0 * (1.0 - cad_amt))
                        .opacity(cad_amt)
                        .child(cad_menu)
                )
        );
    }

    var panel = kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .pb(24.0)
        .flex_col()
        .gap(20.0)
        .child(top_row)
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(-6.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(run_btn).child(pause_btn))
                .child(
                    kui_ui::text_el(
                        ui,
                        str(format_schedule_cost(sched.cost_eur), " ", kui::tr(ui, "per run", "每次")),
                    )
                        .text_size(12.0)
                        .text_color(p.faint)
                        .whitespace_nowrap()
                )
        );

    if sched.apps.len > 0 {
        var apps_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(6.0);
        for ai in 0..sched.apps.len {
            let app_name = sched.apps[ai];
            apps_row = apps_row.child(
                kui_ui::div(ui)
                    .h(26.0)
                    .pl(5.0)
                    .pr(9.0)
                    .rounded(7.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui::pro_app_tile(ui, app_name, 18.0))
                    .child(
                        kui_ui::text_el(ui, app_name)
                            .text_size(12.0)
                            .text_color(p.ink)
                            .whitespace_nowrap()
                    )
            );
        }
        panel = panel.child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Connected apps", "已连接应用"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.muted)
                )
                .child(apps_row)
        );
    }

    panel = panel
        .child(prompt_sec)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Next runs", "后续运行"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.muted)
                )
                .child(next_runs_body)
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Last runs", "历史记录"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.muted)
                )
                .child(history_body)
        );

    let vtx = kui::pro_view_transition(ui, key(base, "sched-insp-vtx"), kui_ui::eid_hash(sched.id) as i64, panel);
    return vtx, title_buf, kui::ProIcon.Refresh, true;
}

// --- Top-Level Screen Render ---

fn render(s: AgentSchedulesScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);
    let live = s.sync_manual_run(ui);

    let reduced = kui::disabled_motion() || ui.reduced_motion;
    if !reduced && s.loading {
        ui.request_animation_frame();
    }
    let skel_phase: f32 = if reduced { 0.0 } else { max(0.0, (kui_ui::now_secs() - s.clock_origin) as f32) * 0.75 };

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w, live, skel_phase, p);
    }

    let has_insp_content = s.loading || s.empty || s.schedules.len == 0
        || (s.has_selected && s.find_schedule_idx(s.selected_id) >= 0);

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.has_work_area = has_insp_content;
    let was_open = s.shell.panel_open;
    let insp_w: f32 = if !has_insp_content { 0.0 } else { s.shell.page_panel_width(ui, shell_base) };
    if was_open != s.shell.panel_open {
        ui.request_animation_frame();
    }

    let inset: f32 = if side_w == 0.0 {
        18.0
    } else if has_insp_content && s.shell.panel_open && ui.viewport_w >= 860.0 {
        6.0
    } else {
        10.0
    };
    let page_w = max(1.0, ui.viewport_w - side_w - insp_w - inset);
    let page = s.render_page(ui, base, page_w, live, skel_phase, p);

    // Always pass a valid `panel.idx` (`div(ui)`), NEVER `-1`!
    var panel = kui_ui::div(ui);
    if insp_w > 1.0 && ui.viewport_w >= 860.0 && has_insp_content {
        let insp_body, insp_title, insp_icon, ok = s.render_inspector(ui, base, live, skel_phase, p);
        if ok {
            panel = s.shell.inspector_panel(ui, shell_base, insp_title, insp_icon, insp_body);
        }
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
        ui,
        page,
        true,
        shell_base,
        ws_name,
        "Alex Morgan",
        "alex@fieldwork.co",
        items,
        groups,
        panel.idx,
        insp_w,
    );

    let nav = s.shell.active_nav;
    if nav != prev_nav || ui.was_clicked(kui_ui::eid_index(shell_base, 100 + nav)) {
        let names: const u8[:][9] = [
            "Thread", "Inbox", "Tasks", "Memory",
            "Schedules", "Activity", "Usage", "Permissions", "Settings",
        ];
        if nav >= 0 && nav < names.len {
            var ev = AgentSchedulesEvent { kind: AgentSchedulesEventKind.Navigate, .. };
            set32(ev.id, names[nav]);
            set32(ev.label, names[nav]);
            s.emit_event(ev);
        }
    }

    root
}

// --- Session-Isolated Live Demo Entrypoint ---

var previews: AgentSchedulesScreen[24] = [AgentSchedulesScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 24 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("agent-schedules:preview") {
        s = new("agent-schedules");
    }
    s.render(ui)
}
