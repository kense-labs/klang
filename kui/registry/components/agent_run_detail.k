// AgentRunDetail — Single-agent execution trace screen with live step waterfall,
// metrics, round-step time axis, sub-agent indentation, and synchronized payload inspector.
// Source-to-source pure-K port of KUI registry/src/components/agent_run_detail.rs.

namespace kui_agent_run_detail;

import std;
import math;
import engine.motion;
import engine.geom;
import engine.path;
import engine.draw;
import engine.text;
import primitives.clipboard;
import primitives.family;
import kgpui;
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

const BRAIN_SVG: const u8[:] = "<path d=\"M12 4.49988C12 3.11917 10.8807 1.99988 9.5 1.99988C8.11929 1.99988 7 3.11917 7 4.49988C5.34315 4.49988 4 5.84303 4 7.49988C4 8.06854 4.15822 8.60025 4.43304 9.05338C3.04727 9.31843 2 10.5369 2 11.9999C2 13.4629 3.04727 14.6813 4.43304 14.9464C4.15822 15.3995 4 15.9312 4 16.4999C4 18.1568 5.34315 19.4999 7 19.4999C7 20.8806 8.11929 21.9999 9.5 21.9999C10.8807 21.9999 12 20.8806 12 19.4999\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12 19.4999C12 20.8806 13.1193 21.9999 14.5 21.9999C15.8807 21.9999 17 20.8806 17 19.4999C18.6569 19.4999 20 18.1568 20 16.4999C20 15.9312 19.8418 15.3995 19.567 14.9464C20.9527 14.6813 22 13.4629 22 11.9999C22 10.5369 20.9527 9.31843 19.567 9.05338C19.8418 8.60025 20 8.06854 20 7.49988C20 5.84303 18.6569 4.49988 17 4.49988C17 3.11917 15.8807 1.99988 14.5 1.99988C13.1193 1.99988 12 3.11917 12 4.49988\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M10.487 7.00085V8.97987M7 10.5012H9.05198M15.0231 10.5012H17.075M15.0231 13.4745H17.075M7 13.4745H9.05198M10.487 15.0201V16.9991M13.5125 15.0201V16.9991M13.5017 7.00085V8.97987M10.052 14.9684H14.0231C14.5753 14.9684 15.0231 14.5207 15.0231 13.9684V9.97987C15.0231 9.42759 14.5753 8.97987 14.0231 8.97987H10.052C9.49969 8.97987 9.05198 9.42759 9.05198 9.97987V13.9684C9.05198 14.5207 9.49969 14.9684 10.052 14.9684Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"></path>";
const STOP_SQUARE_SVG: const u8[:] = "<path d=\"M4 12C4 8.72077 4 7.08116 4.81382 5.91891C5.1149 5.48891 5.48891 5.1149 5.91891 4.81382C7.08116 4 8.72077 4 12 4C15.2792 4 16.9188 4 18.0811 4.81382C18.5111 5.1149 18.8851 5.48891 19.1862 5.91891C20 7.08116 20 8.72077 20 12C20 15.2792 20 16.9188 19.1862 18.0811C18.8851 18.5111 18.5111 18.8851 18.0811 19.1862C16.9188 20 15.2792 20 12 20C8.72077 20 7.08116 20 5.91891 19.1862C5.48891 18.8851 5.1149 18.5111 4.81382 18.0811C4 16.9188 4 15.2792 4 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
const POSTGRES_P_SVG: const u8[:] = "<path fill=\"currentColor\" d=\"M7.2 6.5h5.1c2.3 0 3.9 1.4 3.9 3.5s-1.6 3.6-3.9 3.6H9.6v3.9H7.2zm2.4 2.1v2.9h2.5c1 0 1.7-.6 1.7-1.5s-.7-1.4-1.7-1.4z\"></path>";


enum RunStepKind {
    Llm,
    Tool,
    Agent,
}

enum StepFilter {
    All,
    Llm,
    Tool,
    Agent,
    Failed,
}

struct StepTokens {
    input: i64 = 0,
    output: i64 = 0,
}

fn total(t:StepTokens) -> i64 { t.input+t.output }

struct RunStepArtifact {
    name: const u8[:],
    kind: const u8[:],
    summary: const u8[:],
}

// Seconds are unrounded until displayed. Negative durations denote an unfinished span.
struct AgentRunStep {
    id: const u8[:],
    label: const u8[:],
    kind: RunStepKind,
    start: f32,
    duration: f32 = -1.0,
    depth: i64 = 0,
    app: const u8[:] = "",
    sub_agent: const u8[:] = "",
    sub_agent_color: kgpui::Hsla = kgpui::Hsla {..},
    failed: bool = false,
    error: const u8[:] = "",
    tokens: StepTokens = StepTokens {input:-1},
    cost: f64 = -1.0,
    reasoning: const u8[:] = "",
    input: const u8[:] = "",
    output: const u8[:] = "",
    artifacts: RunStepArtifact[..8] = [],
}

fn step(id:const u8[:], label:const u8[:], kind:RunStepKind, start:f32) -> AgentRunStep {
    AgentRunStep {id:id,label:label,kind:kind,start:start}
}
fn with_duration(s:AgentRunStep, seconds:f32) -> AgentRunStep { AgentRunStep {duration:seconds,..s} }
fn with_depth(s:AgentRunStep, depth:i64) -> AgentRunStep { AgentRunStep {depth:depth,..s} }
fn with_app(s:AgentRunStep, name:const u8[:]) -> AgentRunStep { AgentRunStep {app:name,..s} }
fn with_sub_agent(s:AgentRunStep, name:const u8[:], tint:kgpui::Hsla) -> AgentRunStep {
    AgentRunStep {sub_agent:name,sub_agent_color:tint,..s}
}
fn with_failed(s:AgentRunStep, error:const u8[:]) -> AgentRunStep { AgentRunStep {failed:true,error:error,..s} }
fn with_tokens(s:AgentRunStep, input:i64, output:i64) -> AgentRunStep {
    AgentRunStep {tokens:StepTokens {input:input,output:output},..s}
}
fn with_cost(s:AgentRunStep, cost:f64) -> AgentRunStep { AgentRunStep {cost:cost,..s} }
fn with_reasoning(s:AgentRunStep, summary:const u8[:]) -> AgentRunStep { AgentRunStep {reasoning:summary,..s} }
fn with_io(s:AgentRunStep, input:const u8[:], output:const u8[:] = "") -> AgentRunStep {
    AgentRunStep {input:input,output:output,..s}
}
fn with_artifacts(s:AgentRunStep, files:RunStepArtifact[..8]) -> AgentRunStep { AgentRunStep {artifacts:files,..s} }

struct AgentRunRecord {
    id: const u8[:],
    title: const u8[:],
    agent_id: const u8[:] = "",
    agent_name: const u8[:] = "",
    agent_color: kgpui::Hsla = kui_ui::rgb(0x0190fe),
    model: const u8[:] = "",
    started_at: const u8[:] = "",
    trigger: const u8[:] = "",
    currency: const u8[:] = "$",
    total_duration: f32 = -1.0,
    steps: AgentRunStep[..128] = [],
}

enum AgentRunDetailEvent { Navigate, SelectStep, Stop, Rerun, CopyPayload }
struct Event {
    kind: AgentRunDetailEvent,
    id: const u8[:] = "",
    field: const u8[:] = "",
}

struct AgentRunDetailScreen {
    id_str: const u8[:] = "agent-run-detail",
    shell: kui::AppShell = kui::AppShell {id_str:"run-shell",preset:kui::AppShellPreset.Agent,active_nav:2,sidebar_width:272.0,panel_width:300.0,side_cards:false},
    unframed: bool = false,
    run: AgentRunRecord = AgentRunRecord {id:"",title:""},
    base_elapsed: f32 = 43.0,
    stopped: bool = false,
    selected_step: const u8[:] = "write",
    focused_idx: i64 = 3,
    step_filter: StepFilter = StepFilter.All,
    loading: bool = false,
    empty: bool = false,
    copied_key: u64 = 0,
    copied_at: f64 = -2.0,
    boot: f64 = -1.0,
    play_start: f64 = -1.0,
    events: Event[..8] = [],
}

fn new(id:const u8[:] = "agent-run-detail") -> AgentRunDetailScreen {
    AgentRunDetailScreen {id_str:id,run:default_migration_run()}
}
fn standalone(s:AgentRunDetailScreen) -> AgentRunDetailScreen { AgentRunDetailScreen {unframed:true,..s} }
fn with_run(s:AgentRunDetailScreen, run:AgentRunRecord) -> AgentRunDetailScreen {
    let selected = if run.steps.len > 0 {run.steps[0].id} else {""};
    AgentRunDetailScreen {run:run,focused_idx:0,selected_step:selected,..s}
}
fn with_elapsed(s:AgentRunDetailScreen, seconds:f32 = -1.0) -> AgentRunDetailScreen {
    AgentRunDetailScreen {base_elapsed:seconds,play_start:-1.0,stopped:false,..s}
}
fn with_default_open(s:AgentRunDetailScreen, id:const u8[:] = "") -> AgentRunDetailScreen {
    var idx = s.focused_idx;
    for i in 0..s.run.steps.len { if s.run.steps[i].id == id { idx = i; break; } }
    AgentRunDetailScreen {focused_idx:idx,selected_step:id,..s}
}
fn with_loading(s:AgentRunDetailScreen, loading:bool) -> AgentRunDetailScreen { AgentRunDetailScreen {loading:loading,..s} }
fn with_empty(s:AgentRunDetailScreen, empty:bool) -> AgentRunDetailScreen { AgentRunDetailScreen {empty:empty,..s} }
fn set_loading(s:AgentRunDetailScreen&, loading:bool) { s.loading = loading; }
fn set_empty(s:AgentRunDetailScreen&, empty:bool) { s.empty = empty; }
fn selected_step_id(s:const AgentRunDetailScreen&) -> const u8[:] { s.selected_step }
fn is_live(s:const AgentRunDetailScreen&) -> bool {
    s.base_elapsed >= 0.0 && !s.stopped && !s.loading && !s.empty
}

fn effective_elapsed(s:const AgentRunDetailScreen&) -> f32 {
    if s.play_start < 0.0 || s.base_elapsed < 0.0 { return s.base_elapsed; }
    min(48.0,s.base_elapsed+max(0.0,(kui_ui::now_secs()-s.play_start) as f32)*3.5)
}
fn emit(s:AgentRunDetailScreen&, kind:AgentRunDetailEvent, id:const u8[:] = "", field:const u8[:] = "") {
    if s.events.len < 8 { s.events.push(Event {kind:kind,id:id,field:field}); }
}
fn stop_run(s:AgentRunDetailScreen&) {
    s.base_elapsed = s.effective_elapsed();
    s.play_start = -1.0;
    s.stopped = true;
    s.emit(AgentRunDetailEvent.Stop,s.run.id);
}
fn rerun(s:AgentRunDetailScreen&) {
    s.stopped = false;
    s.base_elapsed = 3.5;
    s.play_start = kui_ui::now_secs();
    s.emit(AgentRunDetailEvent.Rerun,s.run.id);
}

struct Axis {
    ceiling: f32,
    interval: f32,
    divisions: i64,
}
fn compute_axis_ticks(span:f32, live:bool) -> Axis {
    let target = max(10.0,span*(if live {1.6} else {1.08}));
    let choices:f32[10] = [1.0,2.0,5.0,10.0,15.0,30.0,60.0,120.0,300.0,600.0];
    var interval:f32 = 600.0;
    for choice in choices { if target/choice <= 7.5 { interval = choice; break; } }
    let divisions = max(2,ceil(target/interval) as i64);
    Axis {ceiling:interval*divisions,interval:interval,divisions:divisions}
}

struct Trace {
    time: f32 = 0.0,
    cost: f64 = 0.0,
    tokens: i64 = 0,
    count: i64 = 0,
    failed: i64 = 0,
    visible: i64[..128] = [],
    axis: Axis = Axis {ceiling:10.0,interval:2.0,divisions:5},
}

// Totals cover all started spans. A filter only changes the visible order.
fn trace(s:const AgentRunDetailScreen&) -> Trace {
    let now = s.effective_elapsed();
    var t = Trace {};
    var end:f32 = 0.0;
    if !s.empty {
        for i in 0..s.run.steps.len {
            let item .= s.run.steps[i];
            if now >= 0.0 && item.start > now+0.01 { continue; }
            t.count += 1;
            if item.failed { t.failed += 1; }
            if item.cost >= 0.0 { t.cost += item.cost; }
            if item.tokens.input >= 0 { t.tokens += item.tokens.total(); }
            let finish = if item.duration >= 0.0 {item.start+item.duration}
                else if now >= 0.0 {max(item.start,now)} else {item.start+1.0};
            end = max(end,finish);
            if step_matches_filter(s.step_filter,item) { t.visible.push(i); }
        }
    }
    t.time = if s.run.total_duration >= 0.0 {s.run.total_duration} else if now >= 0.0 {now} else {end};
    t.axis = compute_axis_ticks(max(t.time,end),s.is_live());
    t
}

fn fmt_time(seconds:f32, fractional:bool) -> u8[>..] {
    if seconds < 0.05 { return str("0s"); }
    if seconds >= 60.0 {
        let n = round(seconds) as i64;
        if n%60 == 0 { return str(n/60,"m"); }
        return str(n/60,"m ",n%60,"s");
    }
    if !fractional && abs(seconds-round(seconds)) < 0.05 { return str(round(seconds) as i64,"s"); }
    let ds = round(seconds*10.0) as i64;
    if !fractional && seconds >= 10.0 && ds%10 == 0 { return str(ds/10,"s"); }
    str(ds/10,".",ds%10,"s")
}

fn fmt_commas(n:i64) -> u8[>..] {
    let digits = str(n);
    var result:u8[>..] = [];
    for i in 0..digits.len {
        if i > 0 && (digits.len-i)%3 == 0 { result.push(','); }
        result.push(digits[i]);
    }
    result
}
fn money(currency:const u8[:], amount:f64) -> u8[>..] {
    let cents = round(amount*100.0) as i64;
    str(currency,cents/100,if cents%100 < 10 {".0"} else {"."},cents%100)
}

fn default_migration_run() -> AgentRunRecord {
    let steps:AgentRunStep[..128] = [
        AgentRunStep {
            id: "plan", label: "Plan the migration", kind: RunStepKind.Llm, start: 0.0, duration: 3.2, depth: 0, app: "", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:2100,output:640}, cost: 0.06,
            reasoning: "Inspect existing foreign keys on `users`, split identity credentials into `accounts` and mutable fields into `profiles`, and keep a compatibility view.",
            input: "Split `users` into `accounts` and `profiles` without downtime for read replicas.",
            output: "1. Read current schema & 14 prior migrations\n2. Author 0042_split_users.sql with 5,000-row batches\n3. Open PR #491 & run staging dry-run",
        },
        AgentRunStep {
            id: "schema", label: "Read the schema", kind: RunStepKind.Tool, start: 3.2, duration: 1.4, depth: 0, app: "GitHub", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:1480,output:120}, cost: 0.01,
            reasoning: "",
            input: "{\n  \"repo\": \"fieldwork/core\",\n  \"path\": \"db/schema.sql\",\n  \"ref\": \"main\"\n}",
            output: "CREATE TABLE users (\n  id uuid PRIMARY KEY,\n  email citext UNIQUE NOT NULL,\n  password_hash text NOT NULL,\n  display_name text,\n  locale text DEFAULT 'en'\n);",
        },
        AgentRunStep {
            id: "migrations", label: "Read 14 migrations", kind: RunStepKind.Tool, start: 4.6, duration: 3.2, depth: 0, app: "GitHub", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:4210,output:190}, cost: 0.02,
            reasoning: "",
            input: "{\n  \"repo\": \"fieldwork/core\",\n  \"glob\": \"db/migrations/0028_*.sql..0041_*.sql\"\n}",
            output: "Loaded 14 files (412 lines). Latest: 0041_add_sessions_user_idx.sql",
        },
        AgentRunStep {
            id: "write", label: "Write migration 0042", kind: RunStepKind.Llm, start: 7.8, duration: 6.3, depth: 0, app: "", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:18640,output:2104}, cost: 0.41,
            reasoning: "Copy rows in deterministic `id` keyset batches of 5,000 to bound WAL lag under 40ms, then expose `CREATE VIEW users` so legacy SELECT callers stay uninterrupted.",
            input: "Write 0042_split_users with an up and a down step. Copy in batches of 5,000 and keep a view named users for old reads.",
            output: "CREATE TABLE accounts (…);\nCREATE TABLE profiles (…);\nINSERT INTO accounts SELECT … LIMIT 5000;\nCREATE VIEW users AS SELECT … ;",
            artifacts: [RunStepArtifact {name:"0042_split_users.sql", kind:"code", summary:"84 lines · SQL migration"}],
        },
        AgentRunStep {
            id: "open-pr", label: "Open pull request #491", kind: RunStepKind.Tool, start: 14.1, duration: 0.9, depth: 0, app: "GitHub", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:820,output:180}, cost: 0.01,
            reasoning: "",
            input: "{\n  \"title\": \"db: split users into accounts + profiles (0042)\",\n  \"head\": \"agent/migrate-users-0042\",\n  \"base\": \"main\"\n}",
            output: "Opened pull request #491 · https://github.com/fieldwork/core/pull/491",
            artifacts: [RunStepArtifact {name:"Pull request #491", kind:"link", summary:"fieldwork/core#491"}],
        },
        AgentRunStep {
            id: "reviewer", label: "Reviewer checks the diff", kind: RunStepKind.Agent, start: 15.0, duration: 7.4, depth: 0, app: "", sub_agent: "reviewer-diff", sub_agent_color:kui_ui::rgb(0xa651f0), failed: false, error: "", tokens: StepTokens {input:2400,output:510}, cost: 0.05,
            reasoning: "",
            input: "Review PR #491 migration safety, index coverage, and rollback symmetry.",
            output: "Flagged missing index on profiles(account_id) for join lookups; unit suite green.",
        },
        AgentRunStep {
            id: "test-1", label: "Run the test suite", kind: RunStepKind.Tool, start: 15.4, duration: 5.2, depth: 1, app: "GitHub", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:1150,output:240}, cost: 0.01,
            reasoning: "",
            input: "{\n  \"workflow\": \"ci-db.yml\",\n  \"target\": \"test_migrations\"\n}",
            output: "148 passed, 0 failed in 4.9s",
        },
        AgentRunStep {
            id: "write-review", label: "Write the review", kind: RunStepKind.Llm, start: 20.6, duration: 1.6, depth: 1, app: "", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:1920,output:410}, cost: 0.04,
            reasoning: "",
            input: "Summarize diff findings on PR #491 for Builder.",
            output: "Add `CREATE INDEX CONCURRENTLY profiles_account_id_idx ON profiles(account_id)` before swapping the view.",
        },
        AgentRunStep {
            id: "dry-run", label: "Dry run on staging", kind: RunStepKind.Tool, start: 22.4, duration: 2.2, depth: 0, app: "Postgres", sub_agent: "", failed: true,
            error: "ERROR: canceling statement due to lock timeout on relation \"users\" (SQLSTATE 55P03) after 2000ms",
            tokens: StepTokens {input:640,output:90}, cost: 0.01,
            reasoning: "",
            input: "{\n  \"cluster\": \"staging-eu-1\",\n  \"lock_timeout\": \"2s\",\n  \"file\": \"0042_split_users.sql\"\n}",
            output: "ROLLBACK — blocked by analytics_hourly_rollup PID 41892",
        },
        AgentRunStep {
            id: "dry-run-retry", label: "Dry run on staging · retry", kind: RunStepKind.Tool, start: 24.6, duration: 9.6, depth: 0, app: "Postgres", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:1310,output:260}, cost: 0.02,
            reasoning: "",
            input: "{\n  \"cluster\": \"staging-eu-1\",\n  \"lock_timeout\": \"5s\",\n  \"retry_backoff_ms\": 1500\n}",
            output: "Backfilled 184,220 rows across 37 batches (p99 batch 19ms). Sequential scan detected on profiles(account_id).",
        },
        AgentRunStep {
            id: "add-index", label: "Add the missing index", kind: RunStepKind.Llm, start: 34.2, duration: 2.5, depth: 0, app: "", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:2680,output:520}, cost: 0.06,
            reasoning: "Create `profiles_account_id_idx` concurrently prior to view replacement so staging and production joins stay index-only.",
            input: "Append concurrent index on `profiles(account_id)` to 0042_split_users.sql.",
            output: "CREATE INDEX CONCURRENTLY IF NOT EXISTS profiles_account_id_idx\n  ON profiles (account_id);",
        },
        AgentRunStep {
            id: "update-pr", label: "Update pull request #491", kind: RunStepKind.Tool, start: 36.7, duration: 0.9, depth: 0, app: "GitHub", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:540,output:110}, cost: 0.01,
            reasoning: "",
            input: "{\n  \"pr\": 491,\n  \"commit\": \"fix(db): add concurrent profiles(account_id) index\"\n}",
            output: "Pushed commit 9c41e0b to agent/migrate-users-0042",
        },
        AgentRunStep {
            id: "test-2", label: "Run the test suite again", kind: RunStepKind.Tool, start: 37.6, duration: 5.4, depth: 0, app: "GitHub", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:1180,output:210}, cost: 0.01,
            reasoning: "",
            input: "{\n  \"workflow\": \"ci-db.yml\",\n  \"commit\": \"9c41e0b\"\n}",
            output: "149 passed, 0 failed · index scan verified on `users` view",
        },
        AgentRunStep {
            id: "guard", label: "Guard checks the data rules", kind: RunStepKind.Agent, start: 37.9, duration: -1.0, depth: 0, app: "", sub_agent: "guard-pii", sub_agent_color:kui_ui::rgb(0x13b3a0), failed: false, error: "", tokens: StepTokens {input:720,output:140}, cost: 0.02,
            reasoning: "",
            input: "Verify PII column grants, audit logging, and row-level access policies on `accounts` and `profiles`.",
            output: "",
        },
        AgentRunStep {
            id: "scan-logs", label: "Scan the logs for personal data", kind: RunStepKind.Tool, start: 38.3, duration: 3.4, depth: 1, app: "Postgres", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:490,output:96}, cost: 0.01,
            reasoning: "",
            input: "{\n  \"query\": \"SELECT count(*) FROM pg_stat_statements WHERE query ILIKE '%email%'\"\n}",
            output: "0 unmasked PII literals emitted in staging statement logs.",
        },
        AgentRunStep {
            id: "access-rules", label: "Check the access rules", kind: RunStepKind.Llm, start: 41.7, duration: -1.0, depth: 1, app: "", sub_agent: "", failed: false, error: "", tokens: StepTokens {input:410,output:90}, cost: 0.01,
            reasoning: "Comparing role grants on `accounts` and `profiles` against `readonly_analyst` policy matrix…",
            input: "Confirm `readonly_analyst` cannot select `accounts.password_hash` through `users` view.",
            output: "",
        },
    ];
    AgentRunRecord {id:"run_0042",title:"Migrate users table",agent_id:"builder-opus",agent_name:"Builder",
        model:"Opus 5.5",started_at:"09:09",trigger:"PR #491",currency:"€",steps:steps}
}

struct KindVisuals {
    bg: kgpui::Hsla,
    edge: kgpui::Hsla,
    ink: kgpui::Hsla,
    mark: kgpui::Hsla,
}

fn kind_visuals(kind: RunStepKind, failed: bool, p: kui::ProPalette) -> KindVisuals {
    if failed {
        if p.dark {
            return KindVisuals { bg: kgpui::hsla(5.0 / 360.0, 1.0, 0.57, 0.17), edge: p.red.opacity(0.40), ink: p.red_ink, mark: p.red.opacity(0.75) };
        }
        return KindVisuals { bg: kgpui::hsla(10.0 / 360.0, 1.0, 0.48, 0.095), edge: p.red.opacity(0.34), ink: p.red_ink, mark: p.red.opacity(0.62) };
    }
    match kind {
        Llm => {
            if p.dark {
                KindVisuals { bg: p.purple.opacity(0.16), edge: p.purple.opacity(0.38), ink: kui_ui::rgb(0xd1b3f5), mark: p.purple.opacity(0.80) }
            } else {
                KindVisuals { bg: p.purple.opacity(0.10), edge: p.purple.opacity(0.30), ink: kui_ui::rgb(0x8a35d6), mark: p.purple.opacity(0.72) }
            }
        },
        Tool => {
            if p.dark {
                KindVisuals { bg: p.cyan.opacity(0.13), edge: p.cyan.opacity(0.34), ink: p.cyan, mark: p.cyan.opacity(0.75) }
            } else {
                KindVisuals { bg: p.cyan.opacity(0.085), edge: p.cyan.opacity(0.28), ink: kui_ui::rgb(0x08658c), mark: p.cyan.opacity(0.62) }
            }
        },
        Agent => {
            if p.dark {
                KindVisuals { bg: kgpui::hsla(0.0, 0.0, 1.0, 0.07), edge: kgpui::hsla(0.0, 0.0, 1.0, 0.14), ink: kgpui::hsla(0.0, 0.0, 1.0, 0.70), mark: kgpui::hsla(0.0, 0.0, 1.0, 0.40) }
            } else {
                KindVisuals { bg: kgpui::hsla(0.0, 0.0, 0.0, 0.045), edge: kgpui::hsla(0.0, 0.0, 0.0, 0.10), ink: kgpui::hsla(0.0, 0.0, 0.0, 0.61), mark: kgpui::hsla(0.0, 0.0, 0.0, 0.30) }
            }
        },
    }
}

fn fmt_tok_k(n: i64) -> u8[>..] {
    if n >= 1000000 {
        let t = (n + 50000) / 100000;
        return str(t / 10, ".", t % 10, "M");
    }
    if n >= 1000 {
        let t = (n + 50) / 100;
        return str(t / 10, ".", t % 10, "K");
    }
    str(n)
}

fn step_matches_filter(flt: StepFilter, s: const AgentRunStep&) -> bool {
    match flt {
        All => true,
        Llm => (match s.kind { Llm => true, _ => false }) && !s.failed,
        Tool => (match s.kind { Tool => true, _ => false }) && !s.failed,
        Agent => (match s.kind { Agent => true, _ => false }) && !s.failed,
        Failed => s.failed,
    }
}

fn render_step_tile(ui: kui_ui::Ui&, step: const AgentRunStep&, side: f32, running:bool, p: kui::ProPalette) -> kui_ui::El {
    let is_agent = match step.kind { Agent => true, _ => false };
    if is_agent {
        let tint = if step.sub_agent_color.a > 0.0 {step.sub_agent_color} else {p.purple};
        return kui::agent_avatar(ui,if step.sub_agent.len > 0 {step.sub_agent} else {step.id},side,tint,running);
    }
    let is_tool = match step.kind { Tool => true, _ => false };
    if is_tool && step.app.len > 0 {
        if kui::contains_ci(step.app,"postgres") {
            let inner = max(11.0, min(15.0, round(side * 0.68)));
            let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line };
            return kui_ui::div(ui).size(side).flex_none().rounded(max(5.0, min(6.0, side * 0.28)))
                .bg(p.logo_tile).border_1().border_color(bdr).flex_row().items_center().justify_center()
                .child(
                    kui_ui::div(ui).size(inner).rounded(3.5).bg(kui_ui::rgb(0x336791))
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::svg_el(ui, POSTGRES_P_SVG, inner, 24.0, kui_ui::rgb(0xffffff)))
                );
        }
        return kui::pro_app_tile(ui, step.app, side);
    }
    let kv = kind_visuals(step.kind, step.failed, p);
    kui_ui::div(ui).size(side).flex_none().rounded(max(5.0, min(6.0, side * 0.28)))
        .bg(p.card).border_1().border_color(p.line).flex_row().items_center().justify_center()
        .child(kui_ui::svg_el(ui, BRAIN_SVG, max(11.0, min(14.0, round(side * 0.64))), 24.0, kv.ink))
}

fn render_status_badge(ui: kui_ui::Ui&, lbl: const u8[:], kind_idx: i64, p: kui::ProPalette) -> kui_ui::El {
    // 0=running, 1=failed, 2=done, 3=stopped
    let bg = if kind_idx == 0 {
        if p.dark { kgpui::hsla(207.0 / 360.0, 0.98, 0.65, 0.16) } else { kgpui::hsla(206.0 / 360.0, 0.99, 0.50, 0.12) }
    } else if kind_idx == 1 {
        if p.dark { kgpui::hsla(5.0 / 360.0, 1.0, 0.57, 0.17) } else { kgpui::hsla(10.0 / 360.0, 1.0, 0.48, 0.095) }
    } else if kind_idx == 2 {
        if p.dark { kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.15) } else { kgpui::hsla(147.0 / 360.0, 0.64, 0.33, 0.12) }
    } else {
        p.chip
    };
    let fg = if kind_idx == 0 {
        if p.dark { kui_ui::rgb(0x7cc3fe) } else { kui_ui::rgb(0x0a6fc2) }
    } else if kind_idx == 1 {
        p.red_ink
    } else if kind_idx == 2 {
        if p.dark { kui_ui::rgb(0x7dcf9f) } else { kui_ui::rgb(0x1e7a47) }
    } else {
        p.muted
    };
    kui_ui::div(ui).h(20.0).px_pad(7.0).flex_none().rounded(6.0).bg(bg)
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, lbl).text_size(11.5).font_medium().text_color(fg).whitespace_nowrap())
}

// Event targets are scoped by the screen id and stable step id, never the filtered index.
fn key(base:u64, name:const u8[:]) -> u64 { kui_ui::eid_child(base,name) }
fn row_id(base:u64, id:const u8[:]) -> u64 { key(key(base,"steps"),id) }
fn filter_id(base:u64, f:StepFilter) -> u64 {
    key(base,match f {
        All => "step-flt-all", Llm => "step-flt-llm", Tool => "step-flt-tool",
        Agent => "step-flt-agent", Failed => "step-flt-failed",
    })
}
fn filters() -> StepFilter[5] { [StepFilter.All,StepFilter.Llm,StepFilter.Tool,StepFilter.Agent,StepFilter.Failed] }
fn kind_label(ui:const kui_ui::Ui&, k:RunStepKind) -> const u8[:] {
    match k {
        Llm => kui::tr(ui,"Thinking","思考推理"),
        Tool => kui::tr(ui,"Tool call","工具调用"),
        Agent => kui::tr(ui,"Sub-agent","子智能体"),
    }
}
fn selection(s:const AgentRunDetailScreen&) -> i64 {
    for i in 0..s.run.steps.len { if s.selected_step == s.run.steps[i].id { return i; } }
    -1
}
fn select_step_by_index(s:AgentRunDetailScreen&, t:const Trace&, idx:i64) {
    if t.visible.len == 0 { return; }
    s.focused_idx = min(max(0,idx),t.visible.len-1);
    s.selected_step = s.run.steps[t.visible[s.focused_idx]].id;
    s.shell.panel_open = true;
    s.emit(AgentRunDetailEvent.SelectStep,s.selected_step);
}

fn update(s:AgentRunDetailScreen&, ui:kui_ui::Ui&, base:u64) {
    s.events.clear();
    if s.boot < 0.0 { s.boot = kui_ui::now_secs(); }
    if s.play_start >= 0.0 && s.effective_elapsed() >= 48.0 {
        s.play_start = -1.0;
        s.base_elapsed = -1.0;
    }
    if s.loading || s.shell.mobile_side_open || s.shell.cmd_open || s.shell.ws_menu_open || s.shell.user_menu_open { return; }
    if s.empty {
        if ui.was_clicked(key(base,"empty-start")) { s.empty = false; s.rerun(); }
        return;
    }
    if ui.was_clicked(key(base,"btn-stop")) && s.is_live() { s.stop_run(); }
    if ui.was_clicked(key(base,"btn-rerun")) && !s.is_live() { s.rerun(); }
    for f in filters() {
        if ui.was_clicked(filter_id(base,f)) && s.step_filter != f {
            s.step_filter = f;
            s.focused_idx = 0;
        }
    }
    let t = s.trace();
    if t.visible.len == 0 { return; }
    for i in 0..t.visible.len {
        let id = row_id(base,s.run.steps[t.visible[i]].id);
        if ui.was_clicked(id) { s.select_step_by_index(t,i); return; }
    }
    var committed = false;
    for ev in ui.events { if ev.kind == kui_ui::UiEventKind.TextInput { committed = true; } }
    for ev in ui.events {
        if ev.ctrl || ev.alt || ev.meta { continue; }
        if ev.kind != kui_ui::UiEventKind.TextInput && ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let k = ui.event_key_name(ev);
        if committed && ev.kind == kui_ui::UiEventKind.KeyDown && k.len == 1 { continue; }
        if k == "Escape" { s.shell.panel_open = false; return; }
        let cp = ev.codepoint;
        if k == "j" || k == "J" || cp == 106 || cp == 74 || k == "Down" || k == "ArrowDown" { s.select_step_by_index(t,s.focused_idx+1); }
        else if k == "k" || k == "K" || cp == 107 || cp == 75 || k == "Up" || k == "ArrowUp" { s.select_step_by_index(t,s.focused_idx-1); }
        else if k == "Home" { s.select_step_by_index(t,0); }
        else if k == "End" { s.select_step_by_index(t,t.visible.len-1); }
        else if (k == "Enter" || k == "Return") && ui.clicked_eid == 0 { s.select_step_by_index(t,s.focused_idx); }
    }
}

fn text(ui:kui_ui::Ui&, value:const u8[:], size:f32, line:f32, ink:kgpui::Hsla) -> kui_ui::El {
    kui_ui::text_el(ui,value).text_size(size).line_height(line).text_color(ink)
}
fn button(ui:kui_ui::Ui&, id:u64, name:const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    kui_ui::div(ui).id_u64(id).role(kgpui::Role.Button).aria_label(name).tab_index(0)
        .flex_row().items_center().flex_none().cursor_pointer().focus_ring(p.focus).rounded(8.0).hover_bg(p.hover)
}
fn skeleton(ui:kui_ui::Ui&, width:f32, height:f32, phase:f32, radius:f32=4.0) -> kui_ui::El {
    let alpha:f32 = if ui.reduced_motion || kui::disabled_motion() {0.55} else {0.42+0.26*abs(sin(phase*TAU))};
    kui_ui::div(ui).w(width).h(height).rounded(radius).bg(kui::pro_palette().chip_hover.opacity(alpha))
}

fn header(s:const AgentRunDetailScreen&,ui:kui_ui::Ui&, base:u64, t:const Trace&, compact:bool, phase:f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let live = s.is_live();
    let r .= s.run;
    let agent_color = if p.dark && kui_ui::hsla_eq(r.agent_color,kui_ui::rgb(0x0190fe)) {p.blue} else {r.agent_color};
    var subtitle = str(r.agent_name," · ",r.model," · ",kui::tr(ui,"started","始于")," ",r.started_at);
    if r.trigger.len > 0 && r.id != "run_0042" { subtitle.append(" · "); subtitle.append(r.trigger); }
    var heading = kui_ui::div(ui).w_full().flex_row().items_center().gap(if compact {8.0} else {12.0});
    if !s.unframed && ui.viewport_w < 680.0 { heading = heading.pl(30.0); }
    if !s.unframed && !s.shell.panel_open { heading = heading.pr(30.0); }
    var left = kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(if compact {8.0} else {10.0});
    var labels = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0);
    if s.loading {
        left = left.child(skeleton(ui,20.0,20.0,phase,6.0));
        labels = labels.child(skeleton(ui,140.0,14.0,phase)).child(skeleton(ui,180.0,11.0,phase).mt(3.0));
    } else {
        left = left.child(kui::agent_avatar(ui,r.agent_id,if compact {20.0} else {22.0},agent_color,live));
        labels = labels.child(text(ui,r.title,13.0,20.0,p.ink).font_medium().truncate())
            .child(text(ui,subtitle,if compact {11.5} else {12.0},16.0,p.muted).truncate());
    }
    heading = heading.child(left.child(labels));
    if s.loading { return heading; }
    let status = if s.empty {kui::tr(ui,"Queued","排队中")} else if live {kui::tr(ui,"Running","运行中")}
        else if s.stopped {kui::tr(ui,"Stopped","已停止")} else if t.failed > 0 {kui::tr(ui,"Failed","失败")} else {kui::tr(ui,"Done","已完成")};
    let tone:i64 = if s.empty || s.stopped {3} else if live {0} else if t.failed > 0 {1} else {2};
    var actions = kui_ui::div(ui).flex_none().flex_row().items_center().gap(if compact {6.0} else {8.0})
        .child(render_status_badge(ui,status,tone,p));
    if !s.empty {
        let label = if live {kui::tr(ui,"Stop","停止")} else {kui::tr(ui,"Rerun","重新运行")};
        let icon = if live {kui_ui::svg_el(ui,STOP_SQUARE_SVG,12.5,24.0,p.muted)} else {kui::pro_icon(ui,kui::ProIcon.Refresh,12.5,p.muted)};
        actions = actions.child(button(ui,key(base,if live {"btn-stop"} else {"btn-rerun"}),label).h(28.0)
            .px_pad(if compact {9.0} else {11.0}).gap(5.0).bg(p.card).border_1().border_color(p.line_strong)
            .child(icon).child(text(ui,label,12.5,18.0,p.ink).font_medium().whitespace_nowrap()));
    }
    heading.child(actions)
}

fn stats(s:const AgentRunDetailScreen&,ui:kui_ui::Ui&, t:const Trace&, compact:bool, phase:f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let labels:const u8[:][4] = [kui::tr(ui,"Time","耗时"),kui::tr(ui,"Cost","费用"),kui::tr(ui,"Tokens","Token"),kui::tr(ui,"Steps","步骤")];
    let elapsed = fmt_time(t.time,false);
    let price = money(s.run.currency,t.cost);
    let tokens = fmt_tok_k(t.tokens);
    var steps = str(t.count);
    if t.failed > 0 { steps.append(str(" · ",t.failed," ",kui::tr(ui,"failed","失败"))); }
    let values:const u8[:][4] = [elapsed[..],price[..],tokens[..],steps[..]];
    var grid = kui_ui::div(ui).w_full().flex_col().gap(10.0);
    let columns:i64 = if compact {2} else {4};
    for i in 0..(4/columns) {
        var row = kui_ui::div(ui).w_full().flex_row().gap(10.0);
        for j in 0..columns {
            let idx = columns*i+j;
            let value = if s.empty {if idx == 0 {"0s"} else {"–"}} else {values[idx]};
            let color = if idx == 3 && t.failed > 0 {p.red_ink} else {p.ink};
            var card = kui_ui::div(ui).flex_1().min_w_0().flex_col().px_pad(14.0).py_pad(12.0).gap(2.0)
                .rounded(8.0).border_1().border_color(p.line).bg(p.card)
                .child(text(ui,labels[idx],12.0,16.0,p.muted));
            if s.loading {
                card = card.child(kui_ui::div(ui).h(22.0).flex_row().items_center().child(skeleton(ui,54.0+idx*11.0,14.0,phase)));
            } else { card = card.child(text(ui,value,15.0,22.0,color).font_medium().truncate()); }
            row = row.child(card);
        }
        grid = grid.child(row);
    }
    grid
}

fn legend(s:const AgentRunDetailScreen&, ui:kui_ui::Ui&, base:u64) -> kui_ui::El {
    let p = kui::pro_palette();
    let strip = key(base,"step-filter-tabs");
    let selected = filter_id(base,s.step_filter);
    var pills = kui_ui::div(ui).id_u64(strip).role(kgpui::Role.TabList).relative().flex_row().flex_wrap().gap(3.0)
        .child(kui::pro_pill_indicator(ui,strip,selected,8.0,p.chip,kgpui::transparent_black(),false));
    for filter in filters() {
        let active = filter == s.step_filter;
        let kind = if filter == StepFilter.Llm {RunStepKind.Llm} else if filter == StepFilter.Agent {RunStepKind.Agent} else {RunStepKind.Tool};
        let label = if filter == StepFilter.All {kui::tr(ui,"All","全部")} else if filter == StepFilter.Failed {kui::tr(ui,"Failed","失败")} else {kind_label(ui,kind)};
        var tab = button(ui,filter_id(base,filter),label).role(kgpui::Role.Tab).selected(active).h(26.0).px_pad(8.0).gap(6.0);
        if active { tab = tab.hover_bg(kgpui::transparent_black()); }
        if filter != StepFilter.All {
            let kv = kind_visuals(kind,filter == StepFilter.Failed,p);
            tab = tab.child(kui_ui::div(ui).w(10.0).h(8.0).rounded(2.0).bg(kv.bg).border_1().border_color(kv.mark));
        }
        var title = text(ui,label,12.0,17.0,if active {p.ink} else {p.muted}).whitespace_nowrap();
        if active { title = title.font_medium(); }
        pills = pills.child(tab.child(title));
    }
    kui_ui::div(ui).w_full().flex_row().justify_end().child(pills)
}

struct Layout {
    compact: bool,
    stacked: bool,
    inset: f32,
    column: f32,
    track: f32,
    width: f32,
}
fn layout(width:f32) -> Layout {
    let compact = width < 540.0;
    let stacked = width < 330.0;
    let inset:f32 = if stacked {10.0} else if compact {14.0} else {20.0};
    let col:f32 = if stacked {0.0} else if compact {144.0} else {248.0};
    let inner = max(1.0,width-inset*2.0);
    let offset:f32 = if stacked {0.0} else {col+12.0};
    Layout {compact:compact,stacked:stacked,inset:inset,column:col,track:max(1.0,inner-20.0-offset),width:inner}
}
fn axis_row(ui:kui_ui::Ui&, g:Layout, axis:Axis) -> kui_ui::El {
    let p = kui::pro_palette();
    var track = kui_ui::div(ui).relative().flex_1().min_w_0().h(24.0);
    let stride = max(1,ceil(axis.divisions/max(2.0,g.track/23.0)) as i64);
    let last_label = fmt_time(axis.ceiling,false);
    let last_width = kui_ui::measure_text_width(last_label,11.0);
    var i:i64 = 0;
    while i <= axis.divisions {
        if i != axis.divisions && g.stacked && i%2 != 0 { i = min(i+stride,axis.divisions); continue; }
        let value = fmt_time(i*axis.interval,false);
        var tick = text(ui,value,11.0,16.0,p.faint).whitespace_nowrap().absolute().top(4.0);
        if i == 0 { tick = tick.left(0.0); }
        else if i == axis.divisions { tick = tick.right(0.0); }
        else {
            let x = g.track*i/axis.divisions;
            let label_end = x-10.0+kui_ui::measure_text_width(value,11.0);
            if label_end+3.0 > g.track-last_width { i = axis.divisions; continue; }
            tick = tick.left(x-10.0);
        }
        track = track.child(tick);
        if i == axis.divisions { break; }
        i = min(i+stride,axis.divisions);
    }
    var row = kui_ui::div(ui).w_full().h(24.0).px_pad(10.0).flex_row().items_center();
    if !g.stacked { row = row.gap(12.0).child(kui_ui::div(ui).w(g.column).flex_none()); }
    row.child(track)
}

fn background(s:const AgentRunDetailScreen&,ui:kui_ui::Ui&,g:Layout,t:const Trace&) -> kui_ui::El {
    let p = kui::pro_palette();
    let x = if g.stacked {10.0} else {g.column+22.0};
    var grid = kui_ui::div(ui).absolute().top(0.0).bottom(0.0).left(x).w(g.track);
    let stride = max(1,ceil(t.axis.divisions/g.track) as i64);
    var i:i64 = 0;
    while i <= t.axis.divisions {
        grid = grid.child(kui_ui::div(ui).absolute().top(-4.0).bottom(0.0).left(g.track*i/t.axis.divisions)
            .w(1.0).bg(p.ink.opacity(0.055)));
        i += stride;
    }
    if s.is_live() {
        let pos = kui_ui::clamp01(s.effective_elapsed()/t.axis.ceiling)*g.track;
        let blue = kui_ui::rgb(if p.dark {0x4fb0fe} else {0x0190fe});
        grid = grid.child(kui_ui::div(ui).absolute().top(-2.0).bottom(0.0).left(pos).w(1.5).rounded(1.0).bg(blue)
            .child(kui_ui::div(ui).absolute().top(-3.0).left(-2.25).size(6.0).rounded_full().bg(blue)));
    }
    grid
}

fn elbow(ui:kui_ui::Ui&, ink:kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList {..};
    var path = kui_ui::PathBuilder {..};
    path.move_to(kui_ui::point(0.0,0.0));
    path.line_to(kui_ui::point(0.0,15.0));
    path.quad_to(kui_ui::point(0.0,19.0),kui_ui::point(4.0,19.0));
    path.line_to(kui_ui::point(8.0,19.0));
    path.stroke_into(dl,1.0,ink,false);
    kui_ui::canvas_el(ui,8.0,19.0,dl.vertices).absolute().top(-8.0).left(7.0)
}

fn step_row(s:const AgentRunDetailScreen&,ui:kui_ui::Ui&,base:u64,g:Layout,t:const Trace&,i:i64,ms:f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let item .= s.run.steps[i];
    let kv = kind_visuals(item.kind,item.failed,p);
    let active = s.selected_step == item.id && s.shell.panel_open;
    let running = item.duration < 0.0 && s.is_live();
    let duration = if item.duration < 0.0 {max(0.1,t.time-item.start)} else {item.duration};
    let start = kui_ui::clampf(item.start/t.axis.ceiling,0.0,0.99);
    let fraction = kui_ui::clampf(duration/t.axis.ceiling,0.008,max(0.008,1.0-start));
    let finish = min(1.0,start+fraction);
    let formatted = fmt_time(duration,true);
    let tag = if item.failed {kui::tr(ui,"failed","失败")} else {formatted[..]};
    var aria = str(item.label," – ",kind_label(ui,item.kind));
    if item.app.len > 0 { aria.append(", "); aria.append(item.app); }
    aria.append(", ");
    aria.append(tag);
    let bar_width = max(3.0,g.track*fraction);
    var bar = kui_ui::div(ui).absolute().top(if g.stacked {3.0} else {9.0}).left(start*g.track)
        .w(bar_width).h(14.0).rounded(4.0).overflow_hidden().bg(kv.bg).border_1().border_color(if active {kv.mark} else {kv.edge});
    if running && !ui.reduced_motion && !kui::disabled_motion() {
        let phase = ms/1500.0-floor(ms/1500.0);
        bar = bar.child(kui_ui::div(ui).absolute().top(0.0).bottom(0.0).left(phase*0.85*bar_width).w(28.0).bg(p.card.opacity(0.45)))
            .child(kui_ui::div(ui).absolute().top(0.0).bottom(0.0).right(0.0).w(12.0).bg(kv.edge));
    }
    let tag_width = kui_ui::measure_text_width(tag,12.0)+8.0;
    let after = (finish+0.012)*g.track;
    let before = (start-0.012)*g.track-tag_width;
    let left = if (finish > 0.86 || after+tag_width > g.track) && before > 0.0 {before} else {min(after,max(0.0,g.track-tag_width))};
    let caption = text(ui,tag,12.0,18.0,if item.failed {p.red_ink} else {p.muted}).whitespace_nowrap()
        .absolute().top(if g.stacked {1.0} else {7.0}).left(left).px_pad(4.0).h(18.0);
    var label = kui_ui::div(ui).relative().flex_row().items_center().gap(8.0).min_w_0();
    if !g.stacked {
        label = label.w(g.column).flex_none();
        if item.depth > 0 { label = label.pl(18.0).child(elbow(ui,p.line_strong)); }
    } else { label = label.w_full(); }
    label = label.child(render_step_tile(ui,item,18.0,running,p))
        .child(text(ui,item.label,13.0,20.0,p.ink).truncate().flex_1().min_w_0());
    var row = button(ui,row_id(base,item.id),aria).selected(active).w_full().px_pad(10.0)
        .bg(if active {p.ink.opacity(0.04)} else {kgpui::transparent_black()}).hover_bg(p.ink.opacity(0.035));
    var track = kui_ui::div(ui).relative().min_w_0().child(bar).child(caption);
    if g.stacked {
        row = row.py_pad(5.0).flex_col().gap(2.0);
        track = track.h(20.0).w_full();
    } else {
        row = row.h(32.0).gap(12.0);
        track = track.flex_1().h(32.0);
    }
    row.child(label).child(track)
}

fn trace_body(s:const AgentRunDetailScreen&,ui:kui_ui::Ui&,base:u64,g:Layout,t:const Trace&,ms:f32) -> kui_ui::El {
    let p = kui::pro_palette();
    if s.loading {
        let widths:f32[10] = [118.0,96.0,126.0,138.0,110.0,144.0,108.0,98.0,114.0,152.0];
        let starts:f32[10] = [0.0,0.08,0.13,0.20,0.34,0.38,0.40,0.50,0.55,0.61];
        let durations:f32[10] = [0.08,0.05,0.07,0.14,0.04,0.16,0.10,0.05,0.06,0.18];
        let phase = ms/1600.0;
        let col = max(120.0,g.column);
        var rows = kui_ui::div(ui).w_full().flex_col().gap(2.0);
        for i in 0..10 {
            rows = rows.child(kui_ui::div(ui).w_full().h(32.0).px_pad(10.0).flex_row().items_center().gap(12.0)
                .child(kui_ui::div(ui).w(col).pl(if i == 6 || i == 7 {18.0} else {0.0}).flex_row().items_center().gap(8.0)
                    .child(skeleton(ui,18.0,18.0,phase,5.0))
                    .child(skeleton(ui,min(widths[i],max(64.0,g.column-32.0)),12.0,phase+i*0.05)))
                .child(kui_ui::div(ui).relative().flex_1().h(32.0)
                    .child(kui_ui::div(ui).absolute().top(9.0).left(max(0.0,g.width-col-32.0)*starts[i])
                        .w_pct(durations[i]).h(14.0).rounded(4.0).bg(p.chip_hover.opacity(0.65)))));
        }
        return rows;
    }
    if s.empty {
        let label = kui::tr(ui,"Start demo run","开始示例运行");
        return kui_ui::div(ui).w_full().py_pad(24.0).flex_col().items_center().gap(10.0)
            .child(kui::pro_empty_state(ui,kui::ProIcon.Activity,kui::tr(ui,"No steps recorded yet","尚无执行步骤"),
                kui::tr(ui,"Steps will stream onto the timeline as soon as the agent starts thinking or calling tools.","智能体开始推理或调用工具后，执行步骤将实时呈现在时间轴上。")))
            .child(button(ui,key(base,"empty-start"),label).h(30.0).px_pad(10.0).bg(p.primary)
                .child(text(ui,label,13.0,18.0,p.on_primary).font_medium()));
    }
    var rows = kui_ui::div(ui).relative().w_full().flex_col().gap(2.0).child(s.background(ui,g,t));
    for i in t.visible { rows = rows.child(s.step_row(ui,base,g,t,i,ms)); }
    if t.visible.len == 0 {
        rows = rows.child(kui_ui::div(ui).w_full().py_pad(24.0).flex_row().justify_center()
            .child(text(ui,kui::tr(ui,"No steps match this filter","当前筛选条件下暂无步骤"),12.5,18.0,p.muted)));
    }
    kui::pro_view_transition(ui,key(base,"trace-filter"),filter_id(base,s.step_filter) as! i64,rows)
}

fn page(s:const AgentRunDetailScreen&,ui:kui_ui::Ui&,base:u64,width:f32,ms:f32) -> kui_ui::El {
    let g = layout(width);
    let t = s.trace();
    let phase = ms/1600.0;
    let scroll = kui_ui::div(ui).id_u64(key(base,"scroll")).flex_1().min_h_0().w_full().overflow_y_scroll()
        .flex_col().px_pad(g.inset).pt(18.0).pb(40.0).gap(22.0)
        .child(s.header(ui,base,t,g.compact,phase).flex_none())
        .child(s.stats(ui,t,g.compact,phase).flex_none())
        .child(kui_ui::div(ui).w_full().flex_col().flex_none().gap(8.0)
            .child(s.legend(ui,base))
            .child(kui_ui::div(ui).w_full().flex_col().child(axis_row(ui,g,t.axis)).child(s.trace_body(ui,base,g,t,ms))));
    kui_ui::div(ui).id_u64(base).role(kgpui::Role.Group).tab_index(0).relative().size_full().min_h_0().min_w_0()
        .flex_col().overflow_hidden().bg(kui::pro_palette().panel).child(scroll)
}

fn property(ui:kui_ui::Ui&, id:u64, name:const u8[:], value:const u8[:], ratio:f32, ink:kgpui::Hsla) -> kui_ui::El {
    let p = kui::pro_palette();
    var row = kui_ui::div(ui).w_full().min_h(24.0).flex_row().items_center().gap(8.0)
        .child(text(ui,name,13.0,18.0,p.muted).w(68.0).flex_none())
        .child(text(ui,value,13.0,18.0,p.ink).flex_1().min_w_0().truncate());
    if ratio >= 0.0 {
        let width = kui::control_width(ui,id,kui_ui::clampf(ratio,0.04,1.0),0.34,ui.reduced_motion || kui::disabled_motion());
        row = row.child(kui_ui::div(ui).flex_none().w(68.0).h(4.0).rounded(2.0).bg(p.line_soft).overflow_hidden()
            .child(kui_ui::div(ui).w_pct(kui_ui::clamp01(width)).h_full().rounded(2.0).bg(ink)));
    }
    row
}

fn disclosure(ui:kui_ui::Ui&, id:u64, open:bool, estimate:f32, head:kui_ui::El, content:kui_ui::El) -> kui_ui::El {
    let amount = kui::pro_phase(ui,key(id,"slide"),open,0.24,0.24);
    var section = kui_ui::div(ui).w_full().flex_col().child(head);
    if open || amount > 0.002 {
        section = section.child(kui::pro_fold(ui,key(id,"height"),amount,estimate,
            kui_ui::div(ui).w_full().flex_col().pt(8.0).child(content)));
    }
    section
}

fn payload(s:AgentRunDetailScreen&, ui:kui_ui::Ui&, base:u64, field:const u8[:], value:const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let id = key(row_id(base,s.selected_step),field);
    let toggle = key(id,"fold");
    let copy = key(id,"copy");
    if ui.was_clicked(toggle) { let state .= ui.state_of(toggle); state.bool_val = !state.bool_val; }
    let open = !ui.state_of(toggle).bool_val;
    let input = field == "input";
    let label = if input {kui::tr(ui,"Input","输入")} else {kui::tr(ui,"Output","输出")};
    let aria = if input {kui::tr(ui,"Copy input","复制输入")} else {kui::tr(ui,"Copy output","复制输出")};
    let click = ui.was_clicked(copy);
    let result = kui::copy_feedback(ui,copy,value,click);
    if click { s.emit(AgentRunDetailEvent.CopyPayload,s.selected_step,field); }
    if result != 0 {
        s.copied_key = copy;
        s.copied_at = kui_ui::now_secs();
        ui.state_of(copy).bool_val = result < 0;
    }
    let recent = s.copied_key == copy && kui_ui::now_secs()-s.copied_at < 1.8;
    if recent { ui.request_animation_frame(); }
    let failed = recent && ui.state_of(copy).bool_val;
    let color = if failed {p.red_ink} else if recent {p.green_ink} else {p.muted};
    let message = if failed {kui::tr(ui,"Copy failed","复制失败")} else if recent {kui::tr(ui,"Copied","已复制")} else {kui::tr(ui,"Copy","复制")};
    let head = kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
        .child(button(ui,toggle,label).expanded(open).gap(4.0).h(22.0)
            .child(text(ui,label,12.0,18.0,p.muted).font_medium())
            .child(kui::pro_icon(ui,if open {kui::ProIcon.ChevronDown} else {kui::ProIcon.ChevronRight},11.0,p.faint)))
        .child(button(ui,copy,aria).h(22.0).px_pad(6.0).gap(4.0).hover_bg(p.chip)
            .child(kui::pro_icon(ui,if recent && !failed {kui::ProIcon.Check} else {kui::ProIcon.Copy},12.0,color))
            .child(text(ui,message,12.0,17.0,color)));
    let body = kui_ui::div(ui).w_full().px_pad(14.0).py_pad(12.0).rounded(8.0)
        .bg(kui_ui::rgb(if p.dark {0x161619} else {0xf6f6f7})).flex_col()
        .child(text(ui,value,11.5,18.0,p.text).font_mono().min_w_0());
    disclosure(ui,id,open,if input {88.0} else {92.0},head,body)
}

fn loading_panel(ui:kui_ui::Ui&,phase:f32) -> kui_ui::El {
    var panel = kui_ui::div(ui).w_full().p(16.0).flex_col().gap(22.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0)
            .child(skeleton(ui,22.0,22.0,phase,6.0))
            .child(kui_ui::div(ui).flex_1().flex_col().gap(5.0)
                .child(skeleton(ui,130.0,13.0,phase)).child(skeleton(ui,72.0,10.0,phase,3.0)))
            .child(skeleton(ui,44.0,20.0,phase,6.0)));
    var props = kui_ui::div(ui).w_full().flex_col().gap(8.0);
    for i in 0..4 {
        props = props.child(kui_ui::div(ui).h(22.0).flex_row().items_center().gap(12.0)
            .child(skeleton(ui,52.0,11.0,phase,3.0)).child(skeleton(ui,80.0+i*16.0,12.0,phase)));
    }
    panel = panel.child(props);
    for i in 0..2 {
        panel = panel.child(kui_ui::div(ui).w_full().flex_col().gap(8.0)
            .child(skeleton(ui,48.0+i*6.0,11.0,phase,3.0))
            .child(skeleton(ui,260.0,76.0+i*16.0,phase,8.0).max_w(260.0).w_full()));
    }
    panel
}

fn inspector(s:AgentRunDetailScreen&, ui:kui_ui::Ui&, base:u64, idx:i64) -> kui_ui::El {
    let p = kui::pro_palette();
    let item = s.run.steps[idx];
    let running = item.duration < 0.0 && s.is_live();
    let elapsed = s.effective_elapsed();
    let now = if elapsed >= 0.0 {elapsed} else if s.run.total_duration >= 0.0 {s.run.total_duration} else {43.0};
    let duration = if item.duration < 0.0 {max(0.1,now-item.start)} else {item.duration};
    let status = if item.failed {kui::tr(ui,"Failed","失败")} else if running {kui::tr(ui,"Running","运行中")} else {kui::tr(ui,"Done","已完成")};
    var sub = str(kind_label(ui,item.kind));
    if item.kind == RunStepKind.Tool && item.app.len > 0 { sub.append(" · "); sub.append(item.app); }
    let kv = kind_visuals(item.kind,item.failed,p);
    var props = kui_ui::div(ui).w_full().flex_col().gap(4.0)
        .child(property(ui,0,kui::tr(ui,"Started","开始于"),str("+",fmt_time(item.start,true)),-1.0,p.muted))
        .child(property(ui,key(base,"duration"),kui::tr(ui,"Took","耗时"),fmt_time(duration,true),duration/max(0.1,max(now,duration)),kv.mark));
    if item.tokens.input >= 0 {
        let tokens = str(fmt_commas(item.tokens.input)," ",kui::tr(ui,"in","输入")," · ",fmt_commas(item.tokens.output)," ",kui::tr(ui,"out","输出"));
        props = props.child(property(ui,0,kui::tr(ui,"Tokens","Token"),tokens,-1.0,p.muted));
    }
    if item.cost >= 0.0 {
        var cost:f64 = 0.0;
        for step in s.run.steps { cost += max(0.0,step.cost); }
        props = props.child(property(ui,key(base,"cost"),kui::tr(ui,"Cost","费用"),money(s.run.currency,item.cost),
            (item.cost/max(cost,0.01)) as f32,p.blue));
    }
    var panel = kui_ui::div(ui).w_full().p(16.0).pb(28.0).flex_col().gap(22.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0)
            .child(render_step_tile(ui,item,22.0,running,p))
            .child(kui_ui::div(ui).flex_1().min_w_0().flex_col()
                .child(text(ui,item.label,13.0,20.0,p.ink).font_medium().truncate())
                .child(text(ui,sub,12.0,16.0,p.muted).truncate()))
            .child(render_status_badge(ui,status,if item.failed {1} else if running {0} else {2},p)))
        .child(props);
    if item.failed && item.error.len > 0 {
        panel = panel.child(kui_ui::div(ui).w_full().px_pad(12.0).py_pad(10.0).rounded(8.0).bg(kv.bg)
            .border_1().border_color(kv.edge).child(text(ui,item.error,12.5,19.0,p.red_ink)));
    }
    if item.input.len > 0 { panel = panel.child(s.payload(ui,base,"input",item.input)); }
    let bg = kui_ui::rgb(if p.dark {0x161619} else {0xf6f6f7});
    if item.output.len > 0 { panel = panel.child(s.payload(ui,base,"output",item.output)); }
    else if running {
        panel = panel.child(kui_ui::div(ui).w_full().flex_col().gap(8.0)
            .child(text(ui,kui::tr(ui,"Output","输出"),12.0,17.0,p.muted).font_medium())
            .child(kui_ui::div(ui).w_full().px_pad(14.0).py_pad(12.0).rounded(8.0).bg(bg).flex_row().items_center().gap(8.0)
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.blue))
                .child(text(ui,kui::tr(ui,"Streaming step output…","正在生成输出…"),13.0,18.0,p.muted))));
    }
    if item.reasoning.len > 0 {
        let id = key(row_id(base,item.id),"reason");
        if ui.was_clicked(id) { let state .= ui.state_of(id); state.bool_val = !state.bool_val; }
        let open = ui.state_of(id).bool_val;
        let label = kui::tr(ui,"Reasoning trace","推理摘要");
        let toggle = button(ui,id,label).h(24.0).expanded(open).gap(6.0)
            .child(kui::pro_icon(ui,if open {kui::ProIcon.ChevronDown} else {kui::ProIcon.ChevronRight},12.0,p.faint))
            .child(text(ui,label,12.0,17.0,p.muted).font_medium());
        let note = kui_ui::div(ui).w_full().px_pad(12.0).py_pad(10.0).rounded(8.0).bg(bg)
            .border_1().border_color(p.purple.opacity(0.32)).child(text(ui,item.reasoning,12.5,19.0,p.text));
        panel = panel.child(disclosure(ui,id,open,84.0,toggle,note));
    }
    if item.artifacts.len > 0 {
        var chips = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(6.0);
        for file in item.artifacts {
            let link = file.kind == "link";
            chips = chips.child(kui_ui::div(ui).h(26.0).max_w(s.shell.panel_width-46.0).px_pad(8.0)
                .rounded(8.0).bg(p.chip).flex_row().items_center().gap(6.0)
                .child(kui::pro_icon(ui,if link {kui::ProIcon.Link} else {kui::ProIcon.Code},13.0,if link {p.blue} else {p.orange}))
                .child(text(ui,file.name,12.0,17.0,p.ink).truncate())
                .child(text(ui,file.summary,11.5,16.0,p.muted).truncate()));
        }
        panel = panel.child(kui_ui::div(ui).w_full().flex_col().gap(8.0)
            .child(text(ui,kui::tr(ui,"Artifacts","产出文件"),12.0,17.0,p.muted).font_medium()).child(chips));
    }
    panel
}

fn render(s:AgentRunDetailScreen&,ui:kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell = key(base,"shell");
    let was_open = s.shell.panel_open;
    s.update(ui,base);
    let ms = ((kui_ui::now_secs()-s.boot)*1000.0) as f32;
    let motion = !ui.reduced_motion && !kui::disabled_motion();
    if s.play_start >= 0.0 || (motion && (s.loading || s.is_live())) { ui.request_animation_frame(); }
    if s.unframed { return s.page(ui,base,ui.viewport_w,ms); }
    let side = s.shell.page_sidebar_width(ui,shell);
    let selected = s.selection();
    let available = s.loading || (!s.empty && selected >= 0);
    s.shell.has_work_area = available;
    let inspector_w = if available {s.shell.page_panel_width(ui,shell)} else {0.0};
    if was_open && !s.shell.panel_open { s.emit(AgentRunDetailEvent.SelectStep); }
    if was_open != s.shell.panel_open { ui.request_animation_frame(); }
    let inset:f32 = if side == 0.0 {18.0} else if available && s.shell.panel_open && ui.viewport_w >= 860.0 {6.0} else {10.0};
    let w = max(1.0,ui.viewport_w-side-inspector_w-inset);
    let page = s.page(ui,base,w,ms);
    var panel = kui_ui::div(ui);
    if inspector_w > 1.0 {
        let title = if s.loading {kui::tr(ui,"Loading step…","加载步骤…")} else {s.run.steps[selected].label};
        let content = if s.loading {loading_panel(ui,ms/1600.0)} else {s.inspector(ui,base,selected)};
        panel = s.shell.inspector_panel(ui,shell,title,kui::ProIcon.ClipboardDoc,content);
    }
    let items: kui::ShellNavItem[11] = [
        kui::ShellNavItem {id:"thread",label:kui::tr(ui,"Thread","会话"),icon:kui::ProIcon.Thread},
        kui::ShellNavItem {id:"inbox",label:kui::tr(ui,"Inbox","收件箱"),icon:kui::ProIcon.Inbox,badge:"2"},
        kui::ShellNavItem {id:"agents",label:kui::tr(ui,"Agents","智能体"),icon:kui::ProIcon.Users},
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
        kui::ShellNavGroup {heading:"",start_idx:0,count:6},
        kui::ShellNavGroup {heading:kui::tr(ui,"Workspace","工作区"),start_idx:6,count:5},
    ];
    let prev = s.shell.active_nav;
    let root = s.shell.app_shell_page(ui,page,true,shell,"Fieldwork","Alex Morgan","alex@fieldwork.co",items,groups,panel.idx,inspector_w);
    let nav = s.shell.active_nav;
    if nav != prev || ui.was_clicked(kui_ui::eid_index(shell,100+nav)) {
        let names: const u8[:][11] = ["Thread","Inbox","Agents","Tasks","Memory","Skills","Schedules","Activity","Usage","Permissions","Settings"];
        if nav >= 0 && nav < names.len { s.emit(AgentRunDetailEvent.Navigate,names[nav]); }
    }
    root
}
var previews: AgentRunDetailScreen[24] = [AgentRunDetailScreen {};24];

fn demo(ui:kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-run-detail:preview") { s = new(); }
    s.render(ui)
}
