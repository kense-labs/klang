// AgentToolCalls — Interactive agent tool-call topology (Org / Compact / Canvas pan-zoom),
// resizable live invocation log with search & failure filters, and floating/sheet inspector
// for approvals, access policies, dynamic retries, and JSON payloads.
// Direct 1:1 pure-K source-to-source port of upstream KUI `registry/src/components/agent_tool_calls.rs`.

namespace kui_agent_tool_calls;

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
import primitives.clipboard;
import primitives.editor;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

const SVG_WRENCH: const u8[:] = "<path d=\"M13 11L18 6\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M19 7L17 5L19.5 3.5L20.5 4.5L19 7Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M4.02513 8.97487C3.01416 7.96391 2.75095 6.48836 3.23548 5.23548L4.65748 6.65748H6.65748V4.65748L5.23548 3.23548C6.48836 2.75095 7.96391 3.01416 8.97487 4.02513C9.98621 5.03647 10.2493 6.51274 9.76398 7.76593L16.2341 14.236C17.4873 13.7507 18.9635 14.0138 19.9749 15.0251C20.9858 16.0361 21.2491 17.5116 20.7645 18.7645L19.3425 17.3425L17.3425 17.3425V19.3425L18.7645 20.7645C17.5116 21.2491 16.0361 20.9858 15.0251 19.9749C14.0145 18.9643 13.7511 17.4895 14.2349 16.2369L7.76312 9.76507C6.51053 10.2489 5.03571 9.98546 4.02513 8.97487Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.203 14.5L6.59897 20.1041C6.07115 20.6319 5.2154 20.6319 4.68758 20.1041L3.89586 19.3124C3.36805 18.7846 3.36805 17.9288 3.89586 17.401L9.49994 11.7969\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_CALLS_SWAP: const u8[:] = "<path d=\"M19 9H6.65856C5.65277 9 5.14987 9 5.02472 8.69134C4.89957 8.38268 5.25517 8.01942 5.96637 7.29289L8.21091 5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5 15H17.3414C18.3472 15 18.8501 15 18.9753 15.3087C19.1004 15.6173 18.7448 15.9806 18.0336 16.7071L15.7891 19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_CHECK_CIRCLE: const u8[:] = "<path d=\"M22 12C22 6.47715 17.5228 2 12 2C6.47715 2 2 6.47715 2 12C2 17.5228 6.47715 22 12 22C17.5228 22 22 17.5228 22 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M8 12.5L10.5 15L16 9\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const SVG_STOP_SQUARE: const u8[:] = "<rect x=\"6\" y=\"6\" width=\"12\" height=\"12\" rx=\"2.5\" stroke=\"currentColor\" stroke-width=\"2.4\"></rect>";
const SVG_PAUSE_BARS: const u8[:] = "<path d=\"M4 7C4 5.58579 4 4.87868 4.43934 4.43934C4.87868 4 5.58579 4 7 4C8.41421 4 9.12132 4 9.56066 4.43934C10 4.87868 10 5.58579 10 7V17C10 18.4142 10 19.1213 9.56066 19.5607C9.12132 20 8.41421 20 7 20C5.58579 20 4.87868 20 4.43934 19.5607C4 19.1213 4 18.4142 4 17V7Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M14 7C14 5.58579 14 4.87868 14.4393 4.43934C14.8787 4 15.5858 4 17 4C18.4142 4 19.1213 4 19.5607 4.43934C20 4.87868 20 5.58579 20 7V17C20 18.4142 20 19.1213 19.5607 19.5607C19.1213 20 18.4142 20 17 20C15.5858 20 14.8787 20 14.4393 19.5607C14 19.1213 14 18.4142 14 17V7Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
const CHROME_MARK_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 48 48\"><path d=\"M24 24L4.9474 13A22 22 0 0 1 43.0526 13Z\" fill=\"#EA4335\"/><path d=\"M24 24L43.0526 13A22 22 0 0 1 24 46Z\" fill=\"#FBBC04\"/><path d=\"M24 24L24 46A22 22 0 0 1 4.9474 13Z\" fill=\"#34A853\"/><circle cx=\"24\" cy=\"24\" r=\"10.5\" fill=\"#ffffff\"/><circle cx=\"24\" cy=\"24\" r=\"8.2\" fill=\"#1A73E8\"/></svg>";
const MACOS_FOLDER_SVG: const u8[:] = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 32 32\"><path d=\"M3.2 3h7.6c1.1 0 1.8.3 2.6 1l1.5 1.3c.6.5 1.2.7 2 .7h11.9A3.2 3.2 0 0 1 32 9.2v16.6a3.2 3.2 0 0 1-3.2 3.2H3.2A3.2 3.2 0 0 1 0 25.8V6.2A3.2 3.2 0 0 1 3.2 3Z\" fill=\"#2B88D2\"/><rect y=\"8\" width=\"32\" height=\"21\" rx=\"3.2\" fill=\"#66C0F4\"/><rect x=\"0.6\" y=\"8.3\" width=\"30.8\" height=\"0.8\" rx=\"0.4\" fill=\"#ffffff\" opacity=\"0.28\"/><rect y=\"24.2\" width=\"32\" height=\"0.7\" fill=\"#ffffff\" opacity=\"0.22\"/></svg>";

enum ToolAccessMode {
    Allowed,
    AskFirst,
    Paused,
}

enum ToolCallStatus {
    Running,
    Waiting,
    Done,
    Failed,
    Rejected,
}

enum ToolCallsRange {
    Today,
    SevenDays,
    ThirtyDays,
}

enum ToolCallsLayout {
    Org,
    Compact,
    Canvas,
}

enum LogTab {
    All,
    Failed,
}

enum ToolPanelTab {
    Overview,
    Calls,
}

enum SelKind {
    None,
    Agent,
    Tool,
    Call,
}

struct ToolCallsSelection {
    kind: SelKind = SelKind.None,
    id: u8[..32] = [],
}

struct ToolParamSpec {
    name: u8[..24] = [],
    kind: u8[..16] = [],
    required: bool = false,
}

struct AgentProfile {
    id: u8[..32] = [],
    name: u8[..48] = [],
    task: u8[..160] = [],
    model: u8[..48] = [],
    maker: u8[..24] = [],
}

struct ConnectedTool {
    id: u8[..24] = [],
    name: u8[..32] = [],
    fn_name: u8[..48] = [],
    app: u8[..32] = [],
    source: u8[..32] = [],
    description: u8[..128] = [],
    mode: ToolAccessMode = ToolAccessMode.Allowed,
    params: ToolParamSpec[..4] = [],
}

struct ToolCallRecord {
    id: u8[..24] = [],
    tool_id: u8[..24] = [],
    timestamp: u8[..24] = [],
    age_days: i64 = 0,
    has_dur: bool = false,
    duration_ms: i64 = 0,
    status: ToolCallStatus = ToolCallStatus.Done,
    input_summary: u8[..160] = [],
    input_json: u8[..256] = [],
    output_json: u8[..256] = [],
    has_err: bool = false,
    error_message: u8[..128] = [],
    has_tokens: bool = false,
    tokens: i64 = 0,
    run_id: u8[..24] = [],
}

struct ToolCallMetrics {
    total: i64 = 0,
    failed: i64 = 0,
    waiting: i64 = 0,
    running: i64 = 0,
    success_pct: i64 = 100,
    has_avg: bool = false,
    avg_duration_ms: i64 = 0,
    total_tokens: i64 = 0,
}

enum AgentToolCallsEventKind {
    Navigate,
    Select,
    Resolve,
    Retry,
    ModeChange,
    Disconnect,
    ConnectTool,
    AddTool,
    Pause,
}

struct AgentToolCallsEvent {
    kind: AgentToolCallsEventKind = AgentToolCallsEventKind.Select,
    id: u8[..32] = [],
    sel_kind: SelKind = SelKind.None,
    flag: bool = false,
    mode: ToolAccessMode = ToolAccessMode.Allowed,
}

struct AgentToolCallsScreen {
    id_str: const u8[:] = "agent-tool-calls",
    workspace: u8[..48] = [],
    shell: kui::AppShell = kui::AppShell { id_str: "agent-tool-calls-shell", .. },
    standalone: bool = false,
    agent: AgentProfile = AgentProfile {},
    tools: ConnectedTool[..14] = [],
    calls: ToolCallRecord[..32] = [],
    range: ToolCallsRange = ToolCallsRange.Today,
    layout: ToolCallsLayout = ToolCallsLayout.Org,
    live: bool = true,
    paused: bool = false,
    loading: bool = false,
    empty: bool = false,
    selection: ToolCallsSelection = ToolCallsSelection {},
    last_selection: ToolCallsSelection = ToolCallsSelection {},
    tool_panel_tab: ToolPanelTab = ToolPanelTab.Overview,
    tool_filter: u8[..24] = [],
    log_tab: LogTab = LogTab.All,
    run_folded: bool = false,
    agent_menu_open: bool = false,
    range_menu_open: bool = false,
    picker_open: bool = false,
    confirm_disconnect: bool = false,
    headers_open: bool = false,
    // 0 = none, 1 = input, 2 = output
    copied_slot: i32 = 0,
    run_height: f32 = 236.0,
    resizing_run: bool = false,
    resize_start_y: f32 = 0.0,
    resize_start_h: f32 = 236.0,
    canvas_zoom: f32 = 1.0,
    canvas_pan_x: f32 = 0.0,
    canvas_pan_y: f32 = 0.0,
    search_open: bool = false,
    search_editor: kui::Editor = kui::Editor { id: 0, .. },
    search_init: bool = false,
    measured_width: f32 = 960.0,
    boot_at: f64 = 0.0,
    retry_seq: i64 = 1,
    events: AgentToolCallsEvent[..8] = [],
}

// --- Fixed-capacity string helpers ---

fn set16(dst: u8[..16]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 16) { dst.push(s[i]); } }
fn set24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set32(dst: u8[..32]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 48) { dst.push(s[i]); } }
fn set128(dst: u8[..128]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 128) { dst.push(s[i]); } }
fn set160(dst: u8[..160]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 160) { dst.push(s[i]); } }
fn set256(dst: u8[..256]&, s: const u8[:]) { dst.clear(); for i in 0..min(s.len, 256) { dst.push(s[i]); } }

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn lower_ascii(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if lower_ascii(hay[i + j]) != lower_ascii(needle[j]) { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b: i64 = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n') { b -= 1; }
    s[a..b]
}

fn max_age_days(r: ToolCallsRange) -> i64 {
    match r {
        Today => 0,
        SevenDays => 7,
        ThirtyDays => 30,
    }
}

fn range_label(ui: const kui_ui::Ui&, r: ToolCallsRange) -> const u8[:] {
    match r {
        Today => kui::tr(ui, "Today", "今天"),
        SevenDays => kui::tr(ui, "7d", "近 7 天"),
        ThirtyDays => kui::tr(ui, "30d", "近 30 天"),
    }
}

fn mode_label(ui: const kui_ui::Ui&, m: ToolAccessMode) -> const u8[:] {
    match m {
        Allowed => kui::tr(ui, "Allowed", "自动放行"),
        AskFirst => kui::tr(ui, "Ask first", "需审批"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
    }
}

fn status_label(ui: const kui_ui::Ui&, s: ToolCallStatus) -> const u8[:] {
    match s {
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待你确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Rejected => kui::tr(ui, "Rejected", "已拒绝"),
    }
}

fn format_duration_ms(ms: i64) -> u8[..24] {
    var b: u8[..24] = [];
    if ms >= 10000 {
        let secs = round(ms / 1000.0) as i64;
        format(b, secs, "s");
    } else if ms >= 1000 {
        let t10 = round(ms / 100.0) as i64;
        format(b, t10 / 10, ".", t10 % 10, "s");
    } else {
        format(b, ms, "ms");
    }
    b
}

fn format_tokens_compact(tokens: i64) -> u8[..24] {
    var b: u8[..24] = [];
    if tokens >= 1000000 {
        let m10 = round(tokens / 100000.0) as i64;
        format(b, m10 / 10, ".", m10 % 10, "M");
    } else if tokens >= 1000 {
        let k10 = round(tokens / 100.0) as i64;
        format(b, k10 / 10, ".", k10 % 10, "K");
    } else {
        format(b, tokens);
    }
    b
}

// Pure telemetry aggregation matching Rust `summarize_calls`.
fn summarize_calls(calls: const ToolCallRecord[:]) -> ToolCallMetrics {
    let total = calls.len;
    var failed: i64 = 0;
    var waiting: i64 = 0;
    var running: i64 = 0;
    var dur_sum: i64 = 0;
    var dur_cnt: i64 = 0;
    var total_tokens: i64 = 0;

    for c in calls {
        match c.status {
            Failed => { failed += 1; },
            Waiting => { waiting += 1; },
            Running => { running += 1; },
            _ => {},
        }
        if c.has_dur && c.status != ToolCallStatus.Running {
            dur_sum += c.duration_ms;
            dur_cnt += 1;
        }
        if c.has_tokens {
            total_tokens += c.tokens;
        }
    }

    let success_pct: i64 = if total == 0 {
        100
    } else {
        round((total - failed) * 100.0 / total) as i64
    };
    let has_avg = dur_cnt > 0;
    let avg_ms: i64 = if has_avg {
        round(dur_sum * 1.0 / dur_cnt) as i64
    } else {
        0
    };
    ToolCallMetrics {
        total: total,
        failed: failed,
        waiting: waiting,
        running: running,
        success_pct: success_pct,
        has_avg: has_avg,
        avg_duration_ms: avg_ms,
        total_tokens: total_tokens,
    }
}

// --- Data Constructors & Default Catalog (1:1 with Rust `default_tools`, `catalog_extra_tools`, `default_calls`) ---

fn param_spec(name: const u8[:], kind: const u8[:], required: bool) -> ToolParamSpec {
    var ps = ToolParamSpec { required: required, .. };
    set24(ps.name, name);
    set16(ps.kind, kind);
    ps
}

fn default_agent_profile() -> AgentProfile {
    var a = AgentProfile { .. };
    set32(a.id, "ops-agent");
    set48(a.name, "Ops agent");
    set160(a.task, "Watches support & payment alerts, investigates anomalies, files issues, and asks before notifying teams.");
    set48(a.model, "Sonnet 5.5");
    set24(a.maker, "Claude");
    a
}

fn make_tool(
    id: const u8[:], name: const u8[:], fn_name: const u8[:], app: const u8[:],
    source: const u8[:], desc: const u8[:], mode: ToolAccessMode,
) -> ConnectedTool {
    var t = ConnectedTool { mode: mode, .. };
    set24(t.id, id);
    set32(t.name, name);
    set48(t.fn_name, fn_name);
    set32(t.app, app);
    set32(t.source, source);
    set128(t.description, desc);
    t
}

fn default_tools() -> ConnectedTool[..14] {
    var list: ConnectedTool[..14] = [];

    var t0 = make_tool("web", "Web", "web.search", "Web", "Built-in · Browser",
        "Searches live web pages and upstream status dashboards with headless Chromium.", ToolAccessMode.Allowed);
    t0.params.push(param_spec("query", "string", false));
    t0.params.push(param_spec("url", "string", false));
    t0.params.push(param_spec("timeout_ms", "integer", false));
    list.push(t0);

    var t1 = make_tool("files", "Files", "fs.read_write", "Files", "Workspace",
        "Reads runbooks and writes diagnostic CSV exports inside the workspace sandbox.", ToolAccessMode.Allowed);
    t1.params.push(param_spec("path", "string", true));
    t1.params.push(param_spec("encoding", "string", false));
    list.push(t1);

    var t2 = make_tool("notion", "Notion", "notion.search", "Notion", "MCP · Notion",
        "Queries incident postmortems, issuer guides, and payment runbooks in Notion.", ToolAccessMode.Allowed);
    t2.params.push(param_spec("query", "string", true));
    t2.params.push(param_spec("top_k", "integer", false));
    list.push(t2);

    var t3 = make_tool("stripe", "Stripe", "stripe.payment_intents.retrieve", "Stripe", "API · Stripe",
        "Inspects payment intents, decline codes, issuer metadata, and refund attempts.", ToolAccessMode.Allowed);
    t3.params.push(param_spec("payment_id", "string", true));
    t3.params.push(param_spec("expand", "string[]", false));
    list.push(t3);

    var t4 = make_tool("linear", "Linear", "linear.issues.create", "Linear", "API · Linear",
        "Creates and updates prioritized engineering and support incident tickets.", ToolAccessMode.Allowed);
    t4.params.push(param_spec("title", "string", true));
    t4.params.push(param_spec("team", "string", true));
    t4.params.push(param_spec("priority", "enum", false));
    list.push(t4);

    var t5 = make_tool("slack", "Slack", "slack.chat.postMessage", "Slack", "API · Slack",
        "Posts incident summaries and status alerts to shared workspace channels.", ToolAccessMode.AskFirst);
    t5.params.push(param_spec("channel", "string", true));
    t5.params.push(param_spec("text", "string", true));
    list.push(t5);

    var t6 = make_tool("gmail", "Gmail", "gmail.messages.send", "Gmail", "API · Gmail",
        "Sends external customer and partner advisories when explicitly enabled.", ToolAccessMode.Paused);
    t6.params.push(param_spec("to", "string", true));
    t6.params.push(param_spec("subject", "string", true));
    t6.params.push(param_spec("body", "string", true));
    list.push(t6);

    list
}

fn catalog_extra_tools() -> ConnectedTool[..6] {
    var list: ConnectedTool[..6] = [];

    var e0 = make_tool("github", "GitHub", "github.pulls.list", "GitHub", "MCP · GitHub",
        "Checks recent payment-service deployments and open pull requests.", ToolAccessMode.Allowed);
    e0.params.push(param_spec("repo", "string", true));
    e0.params.push(param_spec("state", "string", false));
    list.push(e0);

    var e1 = make_tool("calendar", "Google Calendar", "calendar.events.list", "Google Calendar", "API · Google",
        "Looks up the active on-call rotation and incident bridge schedule.", ToolAccessMode.Allowed);
    e1.params.push(param_spec("calendar_id", "string", true));
    list.push(e1);

    var e2 = make_tool("postgres", "Postgres", "db.readonly_query", "Postgres", "MCP · Warehouse",
        "Runs read-only SQL aggregations over checkout and settlement tables.", ToolAccessMode.AskFirst);
    e2.params.push(param_spec("sql", "string", true));
    e2.params.push(param_spec("limit", "integer", false));
    list.push(e2);

    var e3 = make_tool("drive", "Google Drive", "drive.files.get", "Google Drive", "API · Google",
        "Reads shared finance settlement sheets and SLA attachments.", ToolAccessMode.Allowed);
    e3.params.push(param_spec("file_id", "string", true));
    list.push(e3);

    list
}

fn make_call(
    id: const u8[:], tool_id: const u8[:], ts: const u8[:], age_days: i64,
    dur_ms: i64, status: ToolCallStatus, summary: const u8[:],
    in_json: const u8[:], out_json: const u8[:], err: const u8[:],
    tokens: i64, run_id: const u8[:],
) -> ToolCallRecord {
    var c = ToolCallRecord {
        age_days: age_days,
        has_dur: dur_ms >= 0,
        duration_ms: max(0, dur_ms),
        status: status,
        has_err: err.len > 0,
        has_tokens: tokens >= 0,
        tokens: max(0, tokens),
        ..
    };
    set24(c.id, id);
    set24(c.tool_id, tool_id);
    set24(c.timestamp, ts);
    set160(c.input_summary, summary);
    set256(c.input_json, in_json);
    set256(c.output_json, out_json);
    if err.len > 0 { set128(c.error_message, err); }
    set24(c.run_id, run_id);
    c
}

fn default_calls() -> ToolCallRecord[..32] {
    var list: ToolCallRecord[..32] = [];
    list.push(make_call("call-15", "web", "09:40:58", 0, 3000, ToolCallStatus.Running,
        "query=\"commerzbank card payments declined today\"",
        "{\n  \"query\": \"commerzbank card payments declined today\",\n  \"region\": \"DE\",\n  \"max_results\": 5\n}",
        "{\n  \"status\": \"streaming\",\n  \"fetched_sources\": 3\n}", "", -1, "run_8f3a2c"));
    list.push(make_call("call-14", "slack", "09:40:22", 0, -1, ToolCallStatus.Waiting,
        "channel=\"#ops\"  text=\"Card payments from DE fail since 09:12 – 41 so far, almost all do_not_honor from one issuer. LIN-482 is open.\"",
        "{\n  \"channel\": \"#ops\",\n  \"text\": \"Card payments from DE fail since 09:12 – 41 so far, almost all do_not_honor from one issuer. LIN-482 is open.\"\n}",
        "{\n  \"pending_approval\": true,\n  \"policy\": \"ask_first\"\n}", "", -1, "run_8f3a2c"));
    list.push(make_call("call-13", "files", "09:40:08", 0, 420, ToolCallStatus.Done,
        "path=\"exports/failed-payments-2026-11-19.csv\"",
        "{\n  \"path\": \"exports/failed-payments-2026-11-19.csv\",\n  \"rows\": 41\n}",
        "{\n  \"written_bytes\": 6840,\n  \"sha256\": \"9c4b1e8a...41f0\"\n}", "", 2100, "run_8f3a2c"));
    list.push(make_call("call-12", "linear", "09:39:50", 0, 820, ToolCallStatus.Done,
        "title=\"Card payments from DE failing since 09:12\"  team=\"Payments\"  priority=\"High\"",
        "{\n  \"title\": \"Card payments from DE failing since 09:12\",\n  \"team\": \"Payments\",\n  \"priority\": \"High\"\n}",
        "{\n  \"identifier\": \"LIN-482\",\n  \"url\": \"https://linear.app/northwind/issue/LIN-482\"\n}", "", 140, "run_8f3a2c"));
    list.push(make_call("call-11", "stripe", "09:39:20", 0, 640, ToolCallStatus.Done,
        "payment_id=\"pi_3QK8xL2eZvKYlo2C1\"",
        "{\n  \"payment_id\": \"pi_3QK8xL2eZvKYlo2C1\",\n  \"expand\": [\"latest_charge\"]\n}",
        "{\n  \"id\": \"pi_3QK8xL2eZvKYlo2C1\",\n  \"status\": \"requires_payment_method\",\n  \"decline_code\": \"do_not_honor\",\n  \"issuer_country\": \"DE\"\n}", "", 410, "run_8f3a2c"));
    list.push(make_call("call-10", "stripe", "09:38:55", 0, 380, ToolCallStatus.Failed,
        "payment_id=\"pi_3QK8xL2eZvKYl\"",
        "{\n  \"payment_id\": \"pi_3QK8xL2eZvKYl\"\n}",
        "{\n  \"error\": {\n    \"type\": \"invalid_request_error\",\n    \"code\": \"resource_missing\",\n    \"param\": \"intent\"\n  }\n}",
        "resource_missing: No such payment_intent: 'pi_3QK8xL2eZvKYl'", 60, "run_8f3a2c"));
    list.push(make_call("call-09", "notion", "09:38:20", 0, 920, ToolCallStatus.Done,
        "query=\"card declined do_not_honor\"  top_k=3",
        "{\n  \"query\": \"card declined do_not_honor\",\n  \"top_k\": 3\n}",
        "{\n  \"matches\": [\n    { \"title\": \"Issuer Outage Playbook\", \"score\": 0.94 },\n    { \"title\": \"DE SEPA & Card Escalation\", \"score\": 0.87 }\n  ]\n}", "", 1200, "run_8f3a2c"));
    list.push(make_call("call-08", "files", "09:36:50", 0, 180, ToolCallStatus.Done,
        "path=\"runbooks/issuer-outage.md\"",
        "{\n  \"path\": \"runbooks/issuer-outage.md\"\n}",
        "{\n  \"content\": \"# Issuer Outage Runbook\\n1. Verify Stripe status...\",\n  \"lines\": 64\n}", "", 860, "run_8f3a2c"));
    list.push(make_call("call-07", "web", "09:36:00", 0, 1900, ToolCallStatus.Done,
        "url=\"https://status.stripe.com\"",
        "{\n  \"url\": \"https://status.stripe.com\"\n}",
        "{\n  \"http_status\": 200,\n  \"indicator\": \"none\",\n  \"summary\": \"All systems operational\"\n}", "", 940, "run_8f3a2c"));
    list.push(make_call("call-06", "web", "09:35:20", 0, 2300, ToolCallStatus.Done,
        "query=\"commerzbank card outage today\"",
        "{\n  \"query\": \"commerzbank card outage today\"\n}",
        "{\n  \"results\": 4,\n  \"top_domain\": \"allestoerungen.de\"\n}", "", 1800, "run_8f3a2c"));
    list.push(make_call("call-05", "web", "09:34:40", 0, 15000, ToolCallStatus.Failed,
        "url=\"https://www.commerzbank.de/status\"",
        "{\n  \"url\": \"https://www.commerzbank.de/status\",\n  \"timeout_ms\": 15000\n}",
        "{\n  \"error\": {\n    \"code\": \"ETIMEDOUT\",\n    \"timeout_ms\": 15000\n  }\n}",
        "ETIMEDOUT: upstream host did not respond within 15000ms", 0, "run_8f3a2c"));
    list.push(make_call("call-04", "slack", "09:19:00", 0, -1, ToolCallStatus.Rejected,
        "channel=\"#general\"  text=\"Heads up: payments are down\"",
        "{\n  \"channel\": \"#general\",\n  \"text\": \"Heads up: payments are down\"\n}",
        "{\n  \"rejected_by\": \"Alex Morgan\",\n  \"reason\": \"Post to #ops instead of #general\"\n}", "", -1, "run_7d10e4"));
    list.push(make_call("call-03", "linear", "08:53:00", 0, 760, ToolCallStatus.Done,
        "title=\"Refund for order 10482 failed twice\"  team=\"Support\"  priority=\"Medium\"",
        "{\n  \"title\": \"Refund for order 10482 failed twice\",\n  \"team\": \"Support\",\n  \"priority\": \"Medium\"\n}",
        "{\n  \"identifier\": \"SUP-194\",\n  \"status\": \"Triage\"\n}", "", 130, "run_7d10e4"));
    list.push(make_call("call-02", "notion", "08:29:00", 0, 880, ToolCallStatus.Done,
        "query=\"refund failed insufficient funds\"  top_k=3",
        "{\n  \"query\": \"refund failed insufficient funds\",\n  \"top_k\": 3\n}",
        "{\n  \"matches\": [\n    { \"title\": \"Refund Retry Policy\", \"score\": 0.91 }\n  ]\n}", "", 980, "run_7d10e4"));
    list.push(make_call("call-01", "stripe", "08:11:00", 0, 640, ToolCallStatus.Done,
        "payment_id=\"re_3QK2bA2eZvKYlo2R7\"",
        "{\n  \"payment_id\": \"re_3QK2bA2eZvKYlo2R7\"\n}",
        "{\n  \"id\": \"re_3QK2bA2eZvKYlo2R7\",\n  \"status\": \"succeeded\",\n  \"amount\": 4900\n}", "", 310, "run_7d10e4"));
    list.push(make_call("call-hist-2", "stripe", "Nov 17 · 18:14", 2, 510, ToolCallStatus.Done,
        "payment_id=\"pi_3QJ1mP2eZvKYlo9A4\"",
        "{\n  \"payment_id\": \"pi_3QJ1mP2eZvKYlo9A4\"\n}",
        "{\n  \"id\": \"pi_3QJ1mP2eZvKYlo9A4\",\n  \"status\": \"succeeded\"\n}", "", 390, "run_5a91c0"));
    list.push(make_call("call-hist-1", "notion", "Nov 04 · 14:05", 15, 840, ToolCallStatus.Done,
        "query=\"chargeback dispute evidence\"  top_k=5",
        "{\n  \"query\": \"chargeback dispute evidence\",\n  \"top_k\": 5\n}",
        "{\n  \"matches\": 5,\n  \"top_doc\": \"Dispute SLA Checklist\"\n}", "", 1450, "run_2b04d8"));
    list
}

// --- Constructors & Builders ---

fn new(id: const u8[:] = "agent-tool-calls") -> AgentToolCallsScreen {
    var sh = kui::AppShell {
        id_str: "agent-tool-calls-shell",
        layout: kui::AppShellLayout.Inset,
        preset: kui::AppShellPreset.Agent,
        active_nav: 2, // Agents
        side_cards: false,
        has_work_area: false,
        panel_open: false,
        sidebar_width: 248.0,
        ..
    };
    var s = AgentToolCallsScreen {
        id_str: id,
        shell: sh,
        agent: default_agent_profile(),
        tools: default_tools(),
        calls: default_calls(),
        boot_at: kui_ui::now_secs(),
        retry_seq: 1,
        ..
    };
    set48(s.workspace, "Northwind");
    s
}

fn with_standalone(s: AgentToolCallsScreen, v: bool) -> AgentToolCallsScreen { AgentToolCallsScreen { standalone: v, ..s } }
fn with_workspace(s: AgentToolCallsScreen, ws: const u8[:]) -> AgentToolCallsScreen { var o = s; set48(o.workspace, ws); o }
fn with_agent(s: AgentToolCallsScreen, a: AgentProfile) -> AgentToolCallsScreen { AgentToolCallsScreen { agent: a, ..s } }
fn with_tools(s: AgentToolCallsScreen, t: ConnectedTool[..14]) -> AgentToolCallsScreen { AgentToolCallsScreen { tools: t, ..s } }
fn with_calls(s: AgentToolCallsScreen, c: ToolCallRecord[..32]) -> AgentToolCallsScreen { AgentToolCallsScreen { calls: c, ..s } }
fn with_range(s: AgentToolCallsScreen, r: ToolCallsRange) -> AgentToolCallsScreen { AgentToolCallsScreen { range: r, ..s } }
fn with_layout(s: AgentToolCallsScreen, l: ToolCallsLayout) -> AgentToolCallsScreen { AgentToolCallsScreen { layout: l, ..s } }
fn with_live(s: AgentToolCallsScreen, v: bool) -> AgentToolCallsScreen { AgentToolCallsScreen { live: v, ..s } }
fn with_loading(s: AgentToolCallsScreen, v: bool) -> AgentToolCallsScreen { AgentToolCallsScreen { loading: v, ..s } }
fn with_empty(s: AgentToolCallsScreen, v: bool) -> AgentToolCallsScreen {
    var o = AgentToolCallsScreen { empty: v, ..s };
    if v { o.selection = ToolCallsSelection {}; }
    o
}

fn set_loading(s: AgentToolCallsScreen&, v: bool) { s.loading = v; }
fn set_empty(s: AgentToolCallsScreen&, v: bool) {
    s.empty = v;
    if v { s.selection = ToolCallsSelection {}; }
}
fn is_paused(s: const AgentToolCallsScreen&) -> bool { s.paused }
fn selection(s: const AgentToolCallsScreen&) -> ToolCallsSelection { s.selection }

// --- Events & Business Logic ---

fn emit(
    s: AgentToolCallsScreen&,
    kind: AgentToolCallsEventKind,
    id: const u8[:] = "",
    sel_kind: SelKind = SelKind.None,
    flag: bool = false,
    mode: ToolAccessMode = ToolAccessMode.Allowed,
) {
    if s.events.len >= 8 { return; }
    var ev = AgentToolCallsEvent { kind: kind, sel_kind: sel_kind, flag: flag, mode: mode, .. };
    set32(ev.id, id);
    s.events.push(ev);
}

fn find_tool_idx(s: const AgentToolCallsScreen&, tid: const u8[:]) -> i64 {
    for i in 0..s.tools.len {
        if s.tools[i].id == tid { return i; }
    }
    -1
}

fn find_call_idx(s: const AgentToolCallsScreen&, cid: const u8[:]) -> i64 {
    for i in 0..s.calls.len {
        if s.calls[i].id == cid { return i; }
    }
    -1
}

fn select_none(s: AgentToolCallsScreen&) {
    s.selection = ToolCallsSelection {};
    s.confirm_disconnect = false;
    s.copied_slot = 0;
    s.agent_menu_open = false;
    s.range_menu_open = false;
    s.emit(AgentToolCallsEventKind.Select, "", SelKind.None);
}

fn select(s: AgentToolCallsScreen&, kind: SelKind, id: const u8[:] = "") {
    if kind == SelKind.None {
        s.select_none();
        return;
    }
    var sel = ToolCallsSelection { kind: kind, .. };
    set32(sel.id, id);
    s.selection = sel;
    s.last_selection = sel;
    s.confirm_disconnect = false;
    s.copied_slot = 0;
    s.agent_menu_open = false;
    s.range_menu_open = false;
    s.emit(AgentToolCallsEventKind.Select, id, kind);
}

// Resolve any waiting call by ID (Approve -> Done, Reject -> Rejected).
fn resolve_call(s: AgentToolCallsScreen&, call_id: const u8[:], approved: bool) -> bool {
    let idx = s.find_call_idx(call_id);
    if idx < 0 || s.calls[idx].status != ToolCallStatus.Waiting { return false; }
    if approved {
        s.calls[idx].status = ToolCallStatus.Done;
        s.calls[idx].has_dur = true;
        s.calls[idx].duration_ms = 240;
        s.calls[idx].has_tokens = true;
        s.calls[idx].tokens = 85;
        set256(s.calls[idx].output_json, "{\n  \"ok\": true,\n  \"approved_by\": \"Alex Morgan\",\n  \"ts\": \"1763545228.004200\"\n}");
    } else {
        s.calls[idx].status = ToolCallStatus.Rejected;
        s.calls[idx].has_dur = false;
        s.calls[idx].duration_ms = 0;
        s.calls[idx].has_tokens = false;
        s.calls[idx].tokens = 0;
        set256(s.calls[idx].output_json, "{\n  \"ok\": false,\n  \"rejected_by\": \"Alex Morgan\"\n}");
    }
    s.emit(AgentToolCallsEventKind.Resolve, call_id, SelKind.Call, approved);
    true
}

// Create a brand-new independent invocation record at head of `calls` and select it.
// Emits Retry carrying the original `call_id`; never overwrites previous retries.
fn retry_call(s: AgentToolCallsScreen&, call_id: const u8[:]) -> bool {
    let idx = s.find_call_idx(call_id);
    if idx < 0 { return false; }
    let orig = s.calls[idx];
    var new_id: u8[..24] = [];
    format(new_id, "call-retry-", s.retry_seq);
    s.retry_seq += 1;

    var out_json: u8[..256] = [];
    out_json.append("{\n  \"ok\": true,\n  \"retried_from\": \"");
    for i in 0..min(orig.id.len, 24) { out_json.push(orig.id[i]); }
    out_json.append("\",\n  \"status\": \"recovered\"\n}");

    var rec = ToolCallRecord {
        id: new_id,
        tool_id: orig.tool_id,
        age_days: 0,
        has_dur: true,
        duration_ms: 410,
        status: ToolCallStatus.Done,
        input_summary: orig.input_summary,
        input_json: orig.input_json,
        output_json: out_json,
        has_err: false,
        has_tokens: true,
        tokens: 320,
        run_id: orig.run_id,
        ..
    };
    set24(rec.timestamp, "09:41:12");

    var next_calls: ToolCallRecord[..32] = [];
    next_calls.push(rec);
    for i in 0..s.calls.len {
        if next_calls.len >= 32 { break; }
        next_calls.push(s.calls[i]);
    }
    s.calls = next_calls;
    s.select(SelKind.Call, new_id);
    s.emit(AgentToolCallsEventKind.Retry, call_id, SelKind.Call);
    true
}

fn set_tool_mode(s: AgentToolCallsScreen&, tool_id: const u8[:], mode: ToolAccessMode) {
    let idx = s.find_tool_idx(tool_id);
    if idx < 0 { return; }
    s.tools[idx].mode = mode;
    s.emit(AgentToolCallsEventKind.ModeChange, tool_id, SelKind.Tool, false, mode);
}

fn disconnect_tool(s: AgentToolCallsScreen&, tool_id: const u8[:]) {
    let idx = s.find_tool_idx(tool_id);
    if idx < 0 { return; }
    var next: ConnectedTool[..14] = [];
    for i in 0..s.tools.len {
        if i != idx { next.push(s.tools[i]); }
    }
    s.tools = next;
    s.confirm_disconnect = false;
    if s.tool_filter == tool_id { s.tool_filter.clear(); }
    if s.selection.kind == SelKind.Tool && s.selection.id == tool_id {
        s.select_none();
    }
    s.emit(AgentToolCallsEventKind.Disconnect, tool_id, SelKind.Tool);
}

fn connect_tool(s: AgentToolCallsScreen&, tool: ConnectedTool) {
    if s.find_tool_idx(tool.id) >= 0 || s.tools.len >= 14 { return; }
    s.empty = false;
    s.tools.push(tool);
    s.picker_open = false;
    s.emit(AgentToolCallsEventKind.ConnectTool, tool.id, SelKind.Tool);
}

fn calls_in_range(s: const AgentToolCallsScreen&) -> ToolCallRecord[..32] {
    var out: ToolCallRecord[..32] = [];
    if s.empty { return out; }
    let limit = max_age_days(s.range);
    for c in s.calls {
        if c.age_days <= limit { out.push(c); }
    }
    out
}

fn visible_calls(s: const AgentToolCallsScreen&) -> ToolCallRecord[..32] {
    var out: ToolCallRecord[..32] = [];
    if s.empty { return out; }
    let limit = max_age_days(s.range);
    let q = trim_ws(s.search_editor.value);
    for c in s.calls {
        if c.age_days > limit { continue; }
        if s.log_tab == LogTab.Failed && c.status != ToolCallStatus.Failed { continue; }
        if s.tool_filter.len > 0 && c.tool_id != s.tool_filter { continue; }
        if q.len > 0 {
            let tidx = s.find_tool_idx(c.tool_id);
            let tname: const u8[:] = if tidx >= 0 { s.tools[tidx].name } else { c.tool_id };
            if !contains_ci(tname, q) && !contains_ci(c.input_summary, q) && !contains_ci(c.run_id, q) && !contains_ci(c.timestamp, q) {
                continue;
            }
        }
        out.push(c);
    }
    out
}

// Return priority live status of a tool (`Running` > `Waiting` > `None` as 0), matching Rust L1254-1271.
fn tool_live_status_code(s: const AgentToolCallsScreen&, tool_id: const u8[:]) -> i32 {
    let tidx = s.find_tool_idx(tool_id);
    if tidx >= 0 && s.tools[tidx].mode == ToolAccessMode.Paused { return 0; }
    let limit = max_age_days(s.range);
    var has_wait = false;
    for c in s.calls {
        if c.age_days > limit || c.tool_id != tool_id { continue; }
        if c.status == ToolCallStatus.Running { return 1; }
        if c.status == ToolCallStatus.Waiting { has_wait = true; }
    }
    if has_wait { return 2; }
    0
}

fn picker_candidates(s: const AgentToolCallsScreen&) -> ConnectedTool[..14] {
    // Rust order: catalog_extra_tools() first, then disconnected default_tools().
    var out: ConnectedTool[..14] = [];
    let extras = catalog_extra_tools();
    for e in extras {
        if s.find_tool_idx(e.id) < 0 && out.len < 14 { out.push(e); }
    }
    let defs = default_tools();
    for d in defs {
        if s.find_tool_idx(d.id) < 0 && out.len < 14 { out.push(d); }
    }
    out
}

fn max_call_duration(range_calls: const ToolCallRecord[:]) -> f32 {
    var mx: i64 = 0;
    for c in range_calls {
        if c.has_dur && c.status != ToolCallStatus.Running && c.duration_ms > mx {
            mx = c.duration_ms;
        }
    }
    if mx > 0 { mx } else { 2500.0 }
}

// --- Visual Primitives ---

fn skel_bar(ui: kui_ui::Ui&, w: f32, h: f32, r: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let wave = abs(sin(phase * TAU));
    let alpha: f32 = if p.dark { 0.05 + 0.04 * wave } else { 0.04 + 0.04 * wave };
    let col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, alpha) } else { kgpui::hsla(0.0, 0.0, 0.0, alpha) };
    kui_ui::div(ui).w(w).h(h).rounded(r).bg(col).flex_none()
}

fn spring_f32(ui: kui_ui::Ui&, id: u64, target: f32, seconds: f32, bypass: bool = false) -> f32 {
    let rm = bypass || kui::disabled_motion() || ui.reduced_motion;
    let st .= ui.state_of(id);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, seconds, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    v
}

fn spring_bar(ui: kui_ui::Ui&, id: u64, frac: f32, h: f32, r: f32, track: kgpui::Hsla, fill: kgpui::Hsla) -> kui_ui::El {
    let v = kui_ui::clamp01(spring_f32(ui, id, kui_ui::clamp01(frac), 0.34));
    kui_ui::div(ui).w_full().h(h).rounded(r).bg(track).overflow_hidden()
        .child(kui_ui::div(ui).w_pct(v).h_full().rounded(r).bg(fill))
}

fn render_tool_tile(ui: kui_ui::Ui&, app: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    let is_web = contains_ci(app, "web") || contains_ci(app, "chrome") || contains_ci(app, "browser");
    let is_files = contains_ci(app, "files") || contains_ci(app, "finder") || contains_ci(app, "folder");
    if is_web || is_files {
        let radius = max(5.0, min(8.0, side * 0.27));
        let mark_side = round(side * 0.56);
        let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line };
        let svg_doc = if is_web { CHROME_MARK_SVG } else { MACOS_FOLDER_SVG };
        let vb: f32 = if is_web { 48.0 } else { 32.0 };
        return kui_ui::div(ui)
            .size(side).flex_none().rounded(radius).bg(p.logo_tile).border_1().border_color(bdr)
            .flex_row().items_center().justify_center()
            .child(kui_ui::svg_el(ui, svg_doc, mark_side, vb, p.ink));
    }
    kui::pro_app_tile(ui, app, side)
}

fn render_spinner_arc(ui: kui_ui::Ui&, side: f32, color: kgpui::Hsla, phase_rad: f32) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = side * 0.5;
    let cy = side * 0.5;
    let sw = max(1.5, min(2.2, side * 0.16));
    let r = max(1.5, (side - sw) * 0.5);
    pb.add_circle(cx, cy, r, 24);
    pb.stroke_into(dl, sw, color.opacity(0.22), true);
    pb.reset();
    let a0 = phase_rad - PI * 0.5;
    pb.add_arc(cx, cy, r, a0, a0 + PI * 0.5 * 1.15, 10);
    pb.stroke_into(dl, sw, color, true);
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn render_status_chip(ui: kui_ui::Ui&, status: ToolCallStatus, compact_square: bool, spin_rad: f32, p: kui::ProPalette) -> kui_ui::El {
    let lbl = status_label(ui, status);
    let bg_c = match status {
        Running => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        Rejected => p.chip,
    };
    let fg_c = match status {
        Running => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        Rejected => p.muted,
    };
    let g_side: f32 = if compact_square { 10.0 } else { 11.0 };
    let glyph = match status {
        Running => render_spinner_arc(ui, g_side, fg_c, spin_rad),
        Waiting => kui::pro_icon(ui, kui::ProIcon.Clock, g_side, fg_c),
        Done => kui::pro_icon(ui, kui::ProIcon.Check, g_side, fg_c),
        Failed => kui::pro_icon(ui, kui::ProIcon.AlertTriangle, g_side, fg_c),
        Rejected => kui::pro_icon(ui, kui::ProIcon.Close, g_side, fg_c),
    };
    if compact_square {
        return kui_ui::div(ui)
            .size(16.0).rounded(4.0).bg(bg_c).flex_none()
            .flex_row().items_center().justify_center()
            .child(glyph);
    }
    kui_ui::div(ui)
        .h(20.0).pl(5.0).pr(6.0).rounded(5.0).bg(bg_c).flex_none()
        .flex_row().items_center().gap(4.0)
        .child(glyph)
        .child(kui_ui::text_el(ui, lbl).text_size(11.0).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn render_paused_chip(ui: kui_ui::Ui&, compact_square: bool, p: kui::ProPalette) -> kui_ui::El {
    if compact_square {
        return kui_ui::div(ui)
            .size(16.0).rounded(4.0).bg(p.chip).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui_ui::svg_el(ui, SVG_STOP_SQUARE, 10.0, 24.0, p.muted));
    }
    kui_ui::div(ui)
        .h(20.0).pl(5.0).pr(6.0).rounded(5.0).bg(p.chip).flex_none()
        .flex_row().items_center().gap(4.0)
        .child(kui_ui::svg_el(ui, SVG_STOP_SQUARE, 11.0, 24.0, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Paused", "已暂停")).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap())
}

// --- Orthogonal Polyline Connector Builder & Slicer (1:1 with Rust L437-537) ---

struct PolyLine {
    xs: f32[..20] = [],
    ys: f32[..20] = [],
}

fn build_ortho_points(ax: f32, ay: f32, bus_y: f32, tx: f32, ty: f32) -> PolyLine {
    var pl = PolyLine { .. };
    let dx = tx - ax;
    if abs(dx) < 1.5 {
        pl.xs.push(ax); pl.ys.push(ay);
        pl.xs.push(tx); pl.ys.push(ty);
        return pl;
    }
    let sign: f32 = if dx >= 0.0 { 1.0 } else { -1.0 };
    let r = min(7.0, min(abs(bus_y - ay) * 0.45, min(abs(ty - bus_y) * 0.45, abs(dx) * 0.45)));
    pl.xs.push(ax); pl.ys.push(ay);
    pl.xs.push(ax); pl.ys.push(bus_y - r);
    for step in 1..5 {
        let t: f32 = step / 4.0;
        let ang: f32 = if sign > 0.0 { PI - t * PI * 0.5 } else { t * PI * 0.5 };
        pl.xs.push(ax + sign * r + r * cos(ang));
        pl.ys.push(bus_y - r + r * sin(ang));
    }
    pl.xs.push(tx - sign * r); pl.ys.push(bus_y);
    for step in 1..5 {
        let t: f32 = step / 4.0;
        let ang: f32 = if sign > 0.0 { -PI * 0.5 + t * PI * 0.5 } else { -PI * 0.5 - t * PI * 0.5 };
        pl.xs.push(tx - sign * r + r * cos(ang));
        pl.ys.push(bus_y + r + r * sin(ang));
    }
    pl.xs.push(tx); pl.ys.push(ty);
    pl
}

fn build_horiz_ortho(ax: f32, ay: f32, bus_x: f32, tx: f32, ty: f32) -> PolyLine {
    var pl = PolyLine { .. };
    if abs(ty - ay) < 1.5 {
        pl.xs.push(ax); pl.ys.push(ay);
        pl.xs.push(tx); pl.ys.push(ty);
        return pl;
    }
    pl.xs.push(ax); pl.ys.push(ay);
    pl.xs.push(bus_x); pl.ys.push(ay);
    pl.xs.push(bus_x); pl.ys.push(ty);
    pl.xs.push(tx); pl.ys.push(ty);
    pl
}

fn stroke_polyline_slice(dl: kui_ui::DrawList&, pl: const PolyLine&, t0: f32, t1: f32, width: f32, color: kgpui::Hsla) {
    if pl.xs.len < 2 || t1 <= t0 { return; }
    var seg_lens: f32[..20] = [];
    var total: f32 = 0.0;
    for i in 0..(pl.xs.len - 1) {
        let dx = pl.xs[i + 1] - pl.xs[i];
        let dy = pl.ys[i + 1] - pl.ys[i];
        let l = sqrt(dx * dx + dy * dy);
        seg_lens.push(l);
        total += l;
    }
    if total <= 1.0 { return; }
    let start_d = kui_ui::clamp01(t0) * total;
    let end_d = kui_ui::clamp01(t1) * total;
    if end_d - start_d <= 0.5 { return; }

    var pb = kui_ui::PathBuilder { .. };
    var started = false;
    var acc: f32 = 0.0;
    for i in 0..(pl.xs.len - 1) {
        let l = seg_lens[i];
        let next_acc = acc + l;
        if next_acc >= start_d && acc <= end_d && l > 0.01 {
            let u0 = kui_ui::clamp01((start_d - acc) / l);
            let u1 = kui_ui::clamp01((end_d - acc) / l);
            let x0 = pl.xs[i] + (pl.xs[i + 1] - pl.xs[i]) * u0;
            let y0 = pl.ys[i] + (pl.ys[i + 1] - pl.ys[i]) * u0;
            let x1 = pl.xs[i] + (pl.xs[i + 1] - pl.xs[i]) * u1;
            let y1 = pl.ys[i] + (pl.ys[i + 1] - pl.ys[i]) * u1;
            if !started {
                pb.move_to(kui_ui::point(x0, y0));
                started = true;
            }
            pb.line_to(kui_ui::point(x1, y1));
        }
        acc = next_acc;
    }
    if started {
        pb.stroke_into(dl, width, color, true);
    }
}

fn render_dot_grid(ui: kui_ui::Ui&, w: f32, h: f32, p: kui::ProPalette) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let dot_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };
    let cols = min(96, floor(max(0.0, w - 10.0) / 20.0) as i64 + 1);
    let rows = min(48, floor(max(0.0, h - 10.0) / 20.0) as i64 + 1);
    for ri in 0..rows {
        let y: f32 = 10.0 + ri * 20.0;
        for ci in 0..cols {
            let x: f32 = 10.0 + ci * 20.0;
            pb.reset();
            pb.add_circle(x, y, 0.75, 6);
            pb.fill_into(dl, dot_c);
        }
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices).absolute().inset_0()
}

// --- Top Bar & Topology Org Area ---

fn render_top_bar(s: const AgentToolCallsScreen&, ui: kui_ui::Ui&, base: u64, area_w: f32, p: kui::ProPalette) -> kui_ui::El {
    let narrow = area_w < 540.0;
    let mobile_pad = !s.standalone && ui.viewport_w < 680.0;
    let env_label = if s.paused { kui::tr(ui, "PAUSED", "已暂停") } else { kui::tr(ui, "LIVE", "实时") };

    var agent_btn = kui_ui::div(ui)
        .id_u64(key(base, "crumb-agent"))
        .role(kgpui::Role.Button)
        .aria_label(s.agent.name)
        .tab_index(0)
        .h(28.0).px_pad(8.0).rounded(6.0)
        .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
        .flex_none().flex_row().items_center().gap(6.0)
        .child(kui_ui::text_el(ui, s.agent.name).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if !narrow {
        agent_btn = agent_btn.child(
            kui_ui::div(ui)
                .px_pad(5.0).h(16.0).rounded(4.0).bg(p.chip_hover).flex_none()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, env_label).text_size(10.0).font_medium().text_color(if s.paused { p.amber_ink } else { p.muted }).whitespace_nowrap())
        );
    }
    agent_btn = agent_btn.child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.faint));

    let range_ctrl = if narrow {
        kui_ui::div(ui)
            .id_u64(key(base, "crumb-range"))
            .role(kgpui::Role.Button)
            .aria_label(range_label(ui, s.range))
            .tab_index(0)
            .h(28.0).px_pad(8.0).rounded(6.0)
            .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_none().flex_row().items_center().gap(5.0)
            .child(kui_ui::text_el(ui, range_label(ui, s.range)).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.faint))
    } else {
        let strip_id = key(base, "range-strip");
        let sel_idx: i64 = match s.range { Today => 0, SevenDays => 1, ThirtyDays => 2 };
        let sel_id = kui_ui::eid_index(key(base, "rng-tab"), sel_idx);
        let rngs: ToolCallsRange[3] = [ToolCallsRange.Today, ToolCallsRange.SevenDays, ToolCallsRange.ThirtyDays];
        var seg = kui_ui::div(ui)
            .id_u64(strip_id)
            .relative().h(28.0).p(2.0).rounded(6.0)
            .flex_none().flex_row().items_center().gap(2.0)
            .child(kui::pro_pill_indicator(ui, strip_id, sel_id, 5.0, p.card, p.line, true));
        for ri in 0..3 {
            let act = ri == sel_idx;
            let lbl = range_label(ui, rngs[ri]);
            var txt = kui_ui::text_el(ui, lbl).text_size(12.0).text_color(if act { p.ink } else { p.muted }).whitespace_nowrap();
            if act { txt = txt.font_medium(); }
            seg = seg.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(key(base, "rng-tab"), ri))
                    .role(kgpui::Role.Tab).aria_label(lbl).selected(act).tab_index(0)
                    .relative().h(24.0).px_pad(8.0).rounded(5.0)
                    .when(!act) { it.hover_bg(p.hover) }
                    .focus_ring(p.focus).cursor_pointer()
                    .flex_row().items_center()
                    .child(txt)
            );
        }
        seg
    };

    let left_crumbs = kui_ui::div(ui)
        .h(28.0).rounded(6.0).bg(p.chip).flex_none()
        .flex_row().items_center()
        .child(agent_btn)
        .child(kui_ui::text_el(ui, "/").px_pad(2.0).text_size(13.0).text_color(p.faint))
        .child(range_ctrl);

    var connect_btn = kui_ui::div(ui)
        .id_u64(key(base, "top-connect"))
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Connect tool", "连接工具"))
        .tab_index(0)
        .h(28.0).px_pad(if narrow { 7.0 } else { 9.0 }).rounded(6.0)
        .bg(p.chip).hover_bg(p.chip_hover).focus_ring(p.focus).cursor_pointer()
        .flex_none().flex_row().items_center().gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 13.0, p.muted));
    if !narrow {
        connect_btn = connect_btn.child(kui_ui::text_el(ui, kui::tr(ui, "Connect tool", "连接工具")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());
    }

    let pause_lbl = if s.paused { kui::tr(ui, "Resume", "恢复运行") } else { kui::tr(ui, "Pause agent", "暂停智能体") };
    var pause_btn = kui_ui::div(ui)
        .id_u64(key(base, "top-pause"))
        .role(kgpui::Role.Button)
        .aria_label(pause_lbl)
        .tab_index(0)
        .h(28.0).px_pad(if narrow { 7.0 } else { 9.0 }).rounded(6.0)
        .bg(if s.paused { p.primary } else { p.chip })
        .when(!s.paused) { it.hover_bg(p.chip_hover) }
        .focus_ring(p.focus).cursor_pointer()
        .flex_none().flex_row().items_center().gap(6.0)
        .child(kui_ui::svg_el(ui, SVG_PAUSE_BARS, 12.0, 24.0, if s.paused { p.on_primary } else { p.muted }));
    if !narrow {
        pause_btn = pause_btn.child(kui_ui::text_el(ui, pause_lbl).text_size(12.5).font_medium().text_color(if s.paused { p.on_primary } else { p.ink }).whitespace_nowrap());
    }

    kui_ui::div(ui)
        .w_full().h(46.0).pl(if mobile_pad { 44.0 } else { 14.0 }).pr(14.0).flex_none()
        .flex_row().items_center().justify_between().gap(8.0)
        .child(left_crumbs)
        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(connect_btn).child(pause_btn))
}

fn render_org_area(
    s: const AgentToolCallsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    area_w: f32,
    spin_rad: f32,
    flow_phase: f32,
    skel_phase: f32,
    reduced: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    let range_calls = s.calls_in_range();
    let metrics = summarize_calls(range_calls);

    let agent_selected = s.selection.kind == SelKind.Agent;
    var selected_tool_id: u8[..24] = [];
    if s.selection.kind == SelKind.Tool {
        set24(selected_tool_id, s.selection.id);
    } else if s.selection.kind == SelKind.Call {
        let ci = s.find_call_idx(s.selection.id);
        if ci >= 0 { set24(selected_tool_id, s.calls[ci].tool_id); }
    }

    let agent_mark_color = if p.dark { kui_ui::rgba(0x4d8dffda) } else { kui_ui::rgba(0x0060e2c7) };
    let agent_busy = metrics.running > 0 && !s.paused && !s.loading && !s.empty;

    let zoom: f32 = if s.layout == ToolCallsLayout.Canvas { s.canvas_zoom } else { 1.0 };
    let is_empty_graph = s.empty || (s.tools.len == 0 && !s.loading);
    let display_count: i64 = if is_empty_graph { 1 } else if s.loading { 7 } else { max(1, s.tools.len) };

    let is_compact_split = s.layout == ToolCallsLayout.Compact && area_w >= 580.0 && !is_empty_graph;
    let cols: i64 = if area_w >= 720.0 { 4 } else if area_w >= 540.0 { 3 } else { 2 };
    let col_gap: f32 = 10.0 * zoom;
    let row_gap: f32 = 24.0 * zoom;
    let base_tile_w: f32 = if is_compact_split {
        max(150.0, min(196.0, (area_w - 300.0) * 0.5))
    } else if cols == 4 {
        max(148.0, min(176.0, (area_w - 78.0) * 0.25))
    } else if cols == 3 {
        max(144.0, min(180.0, (area_w - 56.0) / 3.0))
    } else {
        max(132.0, min(200.0, (area_w - 38.0) * 0.5))
    };
    let tile_w = base_tile_w * zoom;
    let tile_h: f32 = (if s.layout == ToolCallsLayout.Canvas { 76.0 } else { 54.0 }) * zoom;
    let agent_w: f32 = (if is_compact_split { 210.0 } else { max(220.0, min(296.0, area_w - 32.0)) }) * zoom;
    let agent_h: f32 = 60.0 * zoom;
    let top_gap: f32 = 38.0 * zoom;
    let side_gap: f32 = 42.0;
    let compact_vgap: f32 = 10.0;
    let left_count = (display_count + 1) / 2;
    let right_count = max(0, display_count - left_count);
    let num_rows = (display_count + cols - 1) / cols;

    var map_w: f32 = 0.0;
    var map_h: f32 = 0.0;
    var agent_left: f32 = 0.0;
    var agent_top: f32 = 0.0;
    if is_compact_split {
        map_w = 2.0 * tile_w + 2.0 * side_gap + agent_w;
        let max_col = max(1, max(left_count, right_count));
        map_h = max(agent_h, max_col * tile_h + (max_col - 1) * compact_vgap);
        agent_left = tile_w + side_gap;
        agent_top = (map_h - agent_h) * 0.5;
    } else {
        map_w = if is_empty_graph || (display_count == 1 && !s.loading) {
            max(agent_w, tile_w)
        } else {
            cols * tile_w + (cols - 1) * col_gap
        };
        map_h = agent_h + top_gap + num_rows * tile_h + max(0, num_rows - 1) * row_gap;
        agent_left = (map_w - agent_w) * 0.5;
        agent_top = 0.0;
    }

    let ax = agent_left + agent_w * 0.5;
    let ay = agent_top + agent_h;

    let link_blue = if p.dark { p.blue.opacity(0.62) } else { kui_ui::rgb(0x83c7fe) };
    let link_muted = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.12) };
    let flow_color = if p.dark { kui_ui::rgb(0x90cdfe) } else { kui_ui::rgb(0x0070d6) };
    let port_faded = selected_tool_id.len > 0 && !agent_selected;
    let port_rim = if port_faded { link_blue.opacity(0.4) } else { link_blue };

    // Build connector canvas (pass 0 = muted links, pass 1 = active blue links + flow pulse)
    var link_dl = kui_ui::DrawList { .. };
    for pass in 0..2 {
        let draw_active = pass == 1;
        for slot in 0..display_count {
            var sx: f32 = 0.0;
            var sy: f32 = 0.0;
            if is_compact_split {
                if slot < left_count {
                    let col_h = left_count * tile_h + max(0, left_count - 1) * compact_vgap;
                    sx = 0.0;
                    sy = (map_h - col_h) * 0.5 + slot * (tile_h + compact_vgap);
                } else {
                    let ri = slot - left_count;
                    let col_h = right_count * tile_h + max(0, right_count - 1) * compact_vgap;
                    sx = tile_w + 2.0 * side_gap + agent_w;
                    sy = (map_h - col_h) * 0.5 + ri * (tile_h + compact_vgap);
                }
            } else {
                let r = slot / cols;
                let c = slot % cols;
                sx = if is_empty_graph { (map_w - tile_w) * 0.5 } else { c * (tile_w + col_gap) };
                sy = agent_h + top_gap + r * (tile_h + row_gap);
            }

            let pl = if is_compact_split {
                let acy = agent_top + agent_h * 0.5;
                if slot < left_count {
                    build_horiz_ortho(agent_left, acy, agent_left - side_gap * 0.5, sx + tile_w, sy + tile_h * 0.5)
                } else {
                    let ar = agent_left + agent_w;
                    build_horiz_ortho(ar, acy, ar + side_gap * 0.5, sx, sy + tile_h * 0.5)
                }
            } else {
                build_ortho_points(ax, ay, sy - 12.0 * zoom, sx + tile_w * 0.5, sy)
            };

            var is_muted = false;
            var is_faded = false;
            var is_dashed = false;
            var is_flowing = false;
            if is_empty_graph {
                is_muted = true;
                is_dashed = true;
            } else if s.loading {
                is_muted = true;
            } else if slot < s.tools.len {
                let tool = s.tools[slot];
                let live_st = s.tool_live_status_code(tool.id);
                is_muted = tool.mode == ToolAccessMode.Paused;
                is_faded = selected_tool_id.len > 0 && selected_tool_id != tool.id;
                is_flowing = live_st == 1 && !s.paused && s.live && !reduced;
            }

            if (!is_muted) != draw_active { continue; }
            var sc = if is_muted { link_muted } else { link_blue };
            if is_faded { sc = sc.opacity(sc.a * 0.35); }
            if is_dashed {
                for seg in 0..8 {
                    let t0: f32 = seg / 8.0;
                    stroke_polyline_slice(link_dl, pl, t0, t0 + 0.07, 1.5, sc);
                }
            } else {
                stroke_polyline_slice(link_dl, pl, 0.0, 1.0, 1.5, sc);
            }
            if is_flowing {
                let tail = max(0.0, flow_phase - 0.28);
                stroke_polyline_slice(link_dl, pl, tail, flow_phase, 2.3, flow_color);
            }
        }
    }

    // Build top Agent card
    let agent_card = if s.loading {
        kui_ui::div(ui)
            .absolute().left(agent_left).top(agent_top).w(agent_w).h(agent_h)
            .px_pad(12.0).rounded(10.0).bg(p.card).border_1().border_color(p.line)
            .flex_row().items_center().gap(10.0)
            .child(skel_bar(ui, 30.0, 30.0, 8.0, skel_phase, p))
            .child(
                kui_ui::div(ui).flex_1().flex_col().gap(6.0)
                    .child(skel_bar(ui, 86.0, 12.0, 4.0, skel_phase, p))
                    .child(skel_bar(ui, 62.0, 10.0, 4.0, skel_phase, p))
            )
            .child(skel_bar(ui, 56.0, 18.0, 5.0, skel_phase, p))
    } else {
        let agent_faded = selected_tool_id.len > 0 && !agent_selected;
        let maker_art = kui::pro_app_artwork(s.agent.maker);
        let maker_bm, has_maker_bm = kui::infer_app_brand(s.agent.maker);
        var model_row = kui_ui::div(ui).flex_row().items_center().gap(4.0).min_w_0();
        if maker_art.len > 0 {
            model_row = model_row.child(kui_ui::svg_el(ui, maker_art, 11.0, 24.0, p.muted));
        } else if has_maker_bm {
            model_row = model_row.child(kui::brand_mark_el(ui, maker_bm, 11.0, p.muted));
        }
        model_row = model_row.child(kui_ui::text_el(ui, s.agent.model).text_size(12.0).line_height(15.0).text_color(p.muted).truncate());

        var card = kui_ui::div(ui)
            .id_u64(key(base, "agent-node"))
            .role(kgpui::Role.Button)
            .aria_label(s.agent.name)
            .tab_index(0)
            .absolute().left(agent_left).top(agent_top).w(agent_w).h(agent_h)
            .px_pad(12.0).rounded(10.0).bg(p.card)
            .border_1().border_color(if agent_selected { p.focus } else { p.line })
            .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().gap(10.0)
            .child(kui::agent_avatar(ui, s.agent.id, 30.0, agent_mark_color, agent_busy))
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, s.agent.name).text_size(14.0).line_height(19.0).font_medium().text_color(p.strong).truncate())
                    .child(model_row)
            );
        if agent_faded { card = card.opacity(0.45); }
        if !is_empty_graph {
            if s.paused {
                card = card.child(render_paused_chip(ui, false, p));
            } else if metrics.waiting > 0 {
                card = card.child(render_status_chip(ui, ToolCallStatus.Waiting, false, spin_rad, p));
            } else if metrics.running > 0 {
                card = card.child(render_status_chip(ui, ToolCallStatus.Running, false, spin_rad, p));
            } else {
                card = card.child(render_status_chip(ui, ToolCallStatus.Done, false, spin_rad, p));
            }
        }
        card
    };

    var map_box = kui_ui::div(ui)
        .relative().w(map_w).h(map_h).flex_none()
        .child(kui_ui::canvas_el(ui, map_w, map_h, link_dl.vertices).absolute().inset_0())
        .child(agent_card);

    if s.layout == ToolCallsLayout.Canvas {
        map_box = map_box.ml(s.canvas_pan_x).mt(s.canvas_pan_y);
    }
    if !is_compact_split {
        map_box = map_box.child(
            kui_ui::div(ui).absolute().left(ax - 3.5).top(ay - 3.5).size(7.0).rounded_full().bg(p.card).border_1().border_color(port_rim)
        );
    }

    // Tool cards / Ghost connect card / Loading skeletons
    if is_empty_graph {
        let gx = (map_w - tile_w) * 0.5;
        let gy = agent_h + top_gap;
        map_box = map_box.child(
            kui_ui::div(ui)
                .id_u64(key(base, "ghost-connect-first"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Connect tool", "连接工具"))
                .tab_index(0)
                .absolute().left(gx).top(gy).w(tile_w).h(tile_h)
                .px_pad(12.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong)
                .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().gap(9.0)
                .child(
                    kui_ui::div(ui).size(26.0).flex_none().rounded(7.0).bg(p.chip)
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Connect tool", "连接工具")).text_size(13.0).font_medium().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Give this agent its first tool", "为该智能体接入首个工具")).text_size(11.0).text_color(p.muted).truncate())
                )
        );
    } else if s.loading {
        for slot in 0..7 {
            let r = slot / cols;
            let c = slot % cols;
            let sx: f32 = c * (tile_w + col_gap);
            let sy: f32 = agent_h + top_gap + r * (tile_h + row_gap);
            map_box = map_box.child(
                kui_ui::div(ui)
                    .absolute().left(sx).top(sy).w(tile_w).h(tile_h)
                    .px_pad(10.0).rounded(10.0).bg(p.card).border_1().border_color(p.line)
                    .flex_row().items_center().gap(9.0)
                    .child(skel_bar(ui, 26.0, 26.0, 7.0, skel_phase + slot * 0.05, p))
                    .child(
                        kui_ui::div(ui).flex_1().flex_col().gap(5.0)
                            .child(skel_bar(ui, 64.0, 11.0, 4.0, skel_phase + slot * 0.05, p))
                            .child(skel_bar(ui, 44.0, 9.0, 4.0, skel_phase + slot * 0.08, p))
                    )
            );
        }
    } else {
        for slot in 0..s.tools.len {
            let tool = s.tools[slot];
            var sx: f32 = 0.0;
            var sy: f32 = 0.0;
            if is_compact_split {
                if slot < left_count {
                    let col_h = left_count * tile_h + max(0, left_count - 1) * compact_vgap;
                    sx = 0.0;
                    sy = (map_h - col_h) * 0.5 + slot * (tile_h + compact_vgap);
                } else {
                    let ri = slot - left_count;
                    let col_h = right_count * tile_h + max(0, right_count - 1) * compact_vgap;
                    sx = tile_w + 2.0 * side_gap + agent_w;
                    sy = (map_h - col_h) * 0.5 + ri * (tile_h + compact_vgap);
                }
            } else {
                let r = slot / cols;
                let c = slot % cols;
                sx = c * (tile_w + col_gap);
                sy = agent_h + top_gap + r * (tile_h + row_gap);
            }

            let is_sel = selected_tool_id.len > 0 && selected_tool_id == tool.id;
            let other_sel = selected_tool_id.len > 0 && selected_tool_id != tool.id;
            let is_paused_tool = tool.mode == ToolAccessMode.Paused;
            let live_code = s.tool_live_status_code(tool.id);

            // Count calls and average duration for this tool in active range (matching Rust L2413-2452)
            var t_calls: i64 = 0;
            var dur_sum: i64 = 0;
            var dur_cnt: i64 = 0;
            for rc in range_calls {
                if rc.tool_id == tool.id {
                    t_calls += 1;
                    if rc.status != ToolCallStatus.Running && rc.has_dur {
                        dur_sum += rc.duration_ms;
                        dur_cnt += 1;
                    }
                }
            }

            let has_badge = is_paused_tool || live_code == 1 || live_code == 2;
            var calls_str: u8[..32] = [];
            if t_calls == 0 {
                calls_str.append(kui::tr(ui, "No calls", "无调用"));
            } else if t_calls == 1 {
                format(calls_str, "1 ", kui::tr(ui, "call", "次调用"));
            } else {
                format(calls_str, t_calls, " ", kui::tr(ui, "calls", "次调用"));
            }

            var sec_has_clock = false;
            var sec_txt: u8[..32] = [];
            if t_calls > 0 {
                if dur_cnt > 0 {
                    sec_has_clock = true;
                    let avg_d = format_duration_ms(dur_sum / dur_cnt);
                    sec_txt.append(avg_d);
                } else if tool.mode == ToolAccessMode.AskFirst {
                    sec_txt.append(kui::tr(ui, "Ask first", "需确认"));
                }
            }

            var aria: u8[..80] = [];
            aria.append(tool.name);
            aria.append(", ");
            aria.append(tool.source);

            let card_opacity: f32 = if is_paused_tool && other_sel {
                0.28
            } else if other_sel {
                0.38
            } else if is_paused_tool {
                0.60
            } else {
                1.0
            };

            var title_el = kui_ui::text_el(ui, tool.name).text_size(13.0).line_height(17.0).font_medium().text_color(p.strong).truncate();
            if has_badge { title_el = title_el.pr(14.0); }

            var meta_row = kui_ui::div(ui).flex_row().items_center().gap(6.0).min_w_0()
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(3.0)
                        .child(kui_ui::svg_el(ui, SVG_CALLS_SWAP, 11.0, 24.0, p.faint))
                        .child(kui_ui::text_el(ui, calls_str).text_size(11.5).line_height(15.0).text_color(p.muted).whitespace_nowrap())
                );
            if sec_txt.len > 0 {
                var sec_el = kui_ui::div(ui).min_w_0().flex_row().items_center().gap(2.5);
                if sec_has_clock {
                    sec_el = sec_el.child(kui::pro_icon(ui, kui::ProIcon.Clock, 10.5, p.faint));
                }
                sec_el = sec_el.child(kui_ui::text_el(ui, sec_txt).text_size(11.5).line_height(15.0).text_color(p.muted).truncate());
                meta_row = meta_row.child(sec_el);
            }

            var body_col = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                .child(title_el)
                .child(meta_row);
            if s.layout == ToolCallsLayout.Canvas {
                body_col = body_col.child(kui_ui::text_el(ui, tool.fn_name).font_mono().text_size(10.5).text_color(p.faint).truncate());
            }

            var tile_card = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(key(base, "tool-tile"), tool.id))
                .role(kgpui::Role.Button)
                .aria_label(aria)
                .tab_index(0)
                .absolute().left(sx).top(sy).w(tile_w).h(tile_h)
                .px_pad(10.0).rounded(10.0).bg(p.card)
                .border_1().border_color(if is_sel { p.focus } else { p.line })
                .hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().gap(9.0)
                .opacity(card_opacity)
                .child(render_tool_tile(ui, tool.app, 28.0, p))
                .child(body_col);

            if is_paused_tool {
                tile_card = tile_card.child(kui_ui::div(ui).absolute().top(6.0).right(6.0).child(render_paused_chip(ui, true, p)));
            } else if live_code == 1 {
                tile_card = tile_card.child(kui_ui::div(ui).absolute().top(6.0).right(6.0).child(render_status_chip(ui, ToolCallStatus.Running, true, spin_rad, p)));
            } else if live_code == 2 {
                tile_card = tile_card.child(kui_ui::div(ui).absolute().top(6.0).right(6.0).child(render_status_chip(ui, ToolCallStatus.Waiting, true, spin_rad, p)));
            }

            map_box = map_box.child(tile_card);
        }
    }

    let layout_k: i64 = match s.layout { Org => 1, Compact => 2, Canvas => 3 };
    let vtx_k = layout_k * 10 + (if is_empty_graph { 1 } else { 0 });

    var org_area = kui_ui::div(ui)
        .relative().flex_1().min_h(220.0).w_full().overflow_hidden().flex_col()
        .child(render_dot_grid(ui, area_w, max(360.0, map_h + 90.0), p))
        .child(s.render_top_bar(ui, base, area_w, p))
        .child(
            kui_ui::div(ui).flex_1().min_h_0().w_full().px_pad(16.0).py_pad(14.0).overflow_y_scroll()
                .flex_col().items_center().justify_center()
                .child(kui::pro_view_transition(ui, key(base, "org-layout-vtx"), vtx_k, map_box))
        );

    if s.layout == ToolCallsLayout.Canvas {
        var zbuf: u8[..16] = [];
        format(zbuf, round(s.canvas_zoom * 100.0) as i64, "%");
        org_area = org_area.child(
            kui_ui::div(ui)
                .absolute().bottom(12.0).left(max(12.0, area_w * 0.5 - 66.0))
                .p(4.0).rounded(10.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
                .flex_row().items_center().gap(2.0)
                .child(
                    kui_ui::div(ui).id_u64(key(base, "zoom-out")).role(kgpui::Role.Button).aria_label("Zoom out").tab_index(0)
                        .size(26.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Minus, 13.0, p.ink))
                )
                .child(
                    kui_ui::div(ui).id_u64(key(base, "zoom-reset")).role(kgpui::Role.Button).aria_label("Reset zoom").tab_index(0)
                        .h(26.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::text_el(ui, zbuf).text_size(12.0).font_mono().text_color(p.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).id_u64(key(base, "zoom-in")).role(kgpui::Role.Button).aria_label("Zoom in").tab_index(0)
                        .size(26.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 13.0, p.ink))
                )
        );
    }

    org_area
}

// --- Resizable Bottom Run Log Table ---

fn render_run_section(
    s: const AgentToolCallsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    area_w: f32,
    elapsed_ms: i64,
    spin_rad: f32,
    skel_phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let range_calls = s.calls_in_range();
    let metrics = summarize_calls(range_calls);
    let visible = s.visible_calls();

    let show_run_col = area_w >= 820.0;
    let show_tokens_col = area_w >= 660.0;
    let show_input_col = area_w >= 500.0;
    let narrow = area_w < 540.0;

    let all_active = s.log_tab == LogTab.All;
    let failed_active = s.log_tab == LogTab.Failed;
    let log_strip_id = key(base, "log-tab-strip");
    let tab_all_id = key(base, "tab-all");
    let tab_failed_id = key(base, "tab-failed");

    var tab_all = kui_ui::div(ui)
        .id_u64(tab_all_id).role(kgpui::Role.Tab).aria_label(kui::tr(ui, "Tool calls", "工具调用")).selected(all_active).tab_index(0)
        .relative().h(28.0).px_pad(8.0).rounded(6.0)
        .when(!all_active) { it.hover_bg(p.hover) }
        .focus_ring(p.focus).cursor_pointer()
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::svg_el(ui, SVG_WRENCH, 14.0, 24.0, if all_active { p.ink } else { p.muted }));
    if !narrow {
        tab_all = tab_all.child(kui_ui::text_el(ui, kui::tr(ui, "Tool calls", "工具调用")).text_size(13.0).text_color(if all_active { p.ink } else { p.muted }).whitespace_nowrap());
    }

    var tab_failed = kui_ui::div(ui)
        .id_u64(tab_failed_id).role(kgpui::Role.Tab).aria_label(kui::tr(ui, "Failed", "失败")).selected(failed_active).tab_index(0)
        .relative().h(28.0).px_pad(8.0).rounded(6.0)
        .when(!failed_active) { it.hover_bg(p.hover) }
        .focus_ring(p.focus).cursor_pointer()
        .flex_row().items_center().gap(6.0)
        .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 14.0, if failed_active { p.ink } else { p.muted }));
    if !narrow {
        tab_failed = tab_failed.child(kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败")).text_size(13.0).text_color(if failed_active { p.ink } else { p.muted }).whitespace_nowrap());
    }
    if !s.loading && !s.empty && metrics.failed > 0 {
        var fcnt: u8[..16] = [];
        format(fcnt, metrics.failed);
        tab_failed = tab_failed.child(
            kui_ui::div(ui).min_w(16.0).px_pad(4.0).h(16.0).rounded(4.0).bg(p.red_soft)
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, fcnt).text_size(11.0).text_color(p.red_ink).whitespace_nowrap())
        );
    }

    var tabs = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0).child(
        kui_ui::div(ui)
            .id_u64(log_strip_id).relative().flex_row().items_center().gap(3.0)
            .child(kui::pro_pill_indicator(ui, log_strip_id, if all_active { tab_all_id } else { tab_failed_id }, 6.0, p.chip, kgpui::transparent_black(), false))
            .child(tab_all)
            .child(tab_failed)
    );
    if s.tool_filter.len > 0 {
        let tidx = s.find_tool_idx(s.tool_filter);
        let flbl: const u8[:] = if tidx >= 0 { s.tools[tidx].name } else { s.tool_filter };
        tabs = tabs.child(
            kui_ui::div(ui)
                .id_u64(key(base, "clear-tool-filter")).role(kgpui::Role.Button).aria_label(flbl).tab_index(0)
                .h(24.0).pl(8.0).pr(6.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, flbl).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
        );
    }

    // Inline Search control
    let search_ctrl = if s.search_open {
        kui_ui::div(ui)
            .w(if narrow { 120.0 } else { 176.0 }).h(28.0).px_pad(8.0).rounded(6.0)
            .bg(p.chip).border_1().border_color(p.line_strong)
            .flex_none().flex_row().items_center().gap(6.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Search, 13.0, p.muted))
            .child(kui::input_line(ui, s.search_editor, kui::tr(ui, "Filter calls…", "筛选调用…"), 12.5, 24.0, p.ink, p.muted, p.accent_soft))
            .child(
                kui_ui::div(ui).id_u64(key(base, "close-search")).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Close search", "关闭搜索")).tab_index(0)
                    .size(18.0).flex_none().rounded(4.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.faint))
            )
    } else {
        kui_ui::div(ui)
            .id_u64(key(base, "open-search")).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Search tool calls", "搜索工具调用")).tab_index(0)
            .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Search, 14.0, p.muted))
    };

    // Telemetry summary bar
    let summary_el = if s.loading {
        kui_ui::div(ui).flex_1().flex_row().items_center().justify_end().gap(14.0)
            .child(skel_bar(ui, 32.0, 11.0, 4.0, skel_phase, p))
            .child(skel_bar(ui, 38.0, 11.0, 4.0, skel_phase, p))
            .child(skel_bar(ui, 42.0, 11.0, 4.0, skel_phase, p))
    } else if s.empty {
        kui_ui::div(ui).flex_1()
    } else {
        var tot_s: u8[..16] = [];
        format(tot_s, metrics.total);
        var pct_s: u8[..16] = [];
        format(pct_s, metrics.success_pct, "%");
        let avg_s = if metrics.has_avg { format_duration_ms(metrics.avg_duration_ms) } else { var b: u8[..24] = []; b.append("–"); b };
        let tok_s = format_tokens_compact(metrics.total_tokens);

        var avg_el = kui_ui::div(ui).flex_row().items_center().gap(5.0);
        if !narrow { avg_el = avg_el.child(kui::pro_icon(ui, kui::ProIcon.Clock, 13.0, p.faint)); }
        avg_el = avg_el.child(kui_ui::text_el(ui, avg_s).text_size(12.0).text_color(p.muted).whitespace_nowrap());

        var sum = kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().justify_end().gap(if narrow { 10.0 } else { 16.0 })
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(5.0)
                    .child(kui_ui::svg_el(ui, SVG_WRENCH, 13.0, 24.0, p.faint))
                    .child(kui_ui::text_el(ui, tot_s).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(5.0)
                    .child(kui_ui::svg_el(ui, SVG_CHECK_CIRCLE, 13.0, 24.0, p.faint))
                    .child(kui_ui::text_el(ui, pct_s).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            )
            .child(avg_el);
        if !narrow {
            sum = sum.child(
                kui_ui::div(ui).flex_row().items_center().gap(4.0)
                    .child(kui_ui::text_el(ui, tok_s).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, kui::tr(ui, "tokens", "词元")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
            );
        }
        sum
    };

    let target_h: f32 = if s.run_folded { 44.0 } else { s.run_height };
    let run_h = spring_f32(ui, key(base, "run-sec-h"), target_h, 0.22, s.resizing_run);

    var toolbar = kui_ui::div(ui)
        .w_full().h(44.0).pl(10.0).pr(8.0).flex_none()
        .flex_row().items_center().gap(8.0)
        .child(tabs)
        .child(search_ctrl)
        .child(summary_el)
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "fold-run")).role(kgpui::Role.Button)
                .aria_label(if s.run_folded { kui::tr(ui, "Expand tool calls", "展开调用日志") } else { kui::tr(ui, "Fold tool calls", "折叠调用日志") })
                .tab_index(0).size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, if s.run_folded { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.muted))
        );
    if run_h > 45.0 { toolbar = toolbar.border_b_1().border_color(p.line); }

    var section = kui_ui::div(ui)
        .relative().w_full().h(run_h).flex_none().bg(p.panel).border_t_1().border_color(p.line_strong)
        .overflow_hidden().flex_col();
    if !s.run_folded {
        section = section.child(
            kui_ui::div(ui)
                .id_u64(key(base, "run-resize-grip"))
                .absolute().top(0.0).left(0.0).right(0.0).h(5.0)
                .cursor(kgpui::CursorStyle.ResizeRow).hover_bg(p.line_strong)
        );
    }
    section = section.child(toolbar);
    if s.run_folded && run_h <= 45.0 { return section; }

    if s.empty {
        let empty_body = kui_ui::div(ui).w_full().p(24.0).flex_col().items_center().justify_center().gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "No tool calls yet", "尚无工具调用记录")).text_size(14.0).font_medium().text_color(p.ink))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Connect a workspace tool so this agent can search, read runbooks, and take actions.", "连接工作区工具后，智能体在此发起的每次调用都会记录其输入与返回结果。")).max_w(360.0).text_size(12.5).text_color(p.muted).text_center())
            .child(
                kui_ui::div(ui).id_u64(key(base, "empty-connect-cta")).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Connect tool", "连接工具")).tab_index(0)
                    .mt(4.0).h(28.0).px_pad(10.0).rounded(7.0).bg(p.primary).cursor_pointer()
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Connect tool", "连接工具")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
            );
        return section.child(kui_ui::div(ui).flex_1().min_h_0().w_full().overflow_y_scroll().child(empty_body));
    }

    // Table Header (1:1 column widths with Rust L3112-3184 so 390px mobile fits TIME+TOOL+STATUS+DURATION cleanly)
    let time_w: f32 = if narrow { 78.0 } else { 104.0 };
    let tool_w: f32 = if narrow { 116.0 } else { 142.0 };
    var thead = kui_ui::div(ui)
        .w_full().h(28.0).flex_none().border_b_1().border_color(p.line).bg(p.panel)
        .flex_row().items_center()
        .child(kui_ui::text_el(ui, kui::tr(ui, "TIME", "时间")).w(time_w).pl(16.0).pr(8.0).flex_none().text_size(10.0).font_medium().text_color(p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "TOOL", "工具")).w(tool_w).px_pad(8.0).flex_none().text_size(10.0).font_medium().text_color(p.muted));
    if show_input_col {
        thead = thead.child(kui_ui::text_el(ui, kui::tr(ui, "INPUT", "输入参数")).flex_1().min_w_0().px_pad(8.0).text_size(10.0).font_medium().text_color(p.muted));
    }
    thead = thead
        .child(kui_ui::text_el(ui, kui::tr(ui, "STATUS", "状态")).w(108.0).px_pad(8.0).flex_none().text_size(10.0).font_medium().text_color(p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "DURATION", "耗时")).w(76.0).px_pad(8.0).flex_none().text_size(10.0).font_medium().text_color(p.muted).text_right());
    if show_tokens_col {
        thead = thead.child(kui_ui::text_el(ui, kui::tr(ui, "TOKENS", "词元")).w(70.0).px_pad(8.0).flex_none().text_size(10.0).font_medium().text_color(p.muted).text_right());
    }
    if show_run_col {
        thead = thead.child(kui_ui::text_el(ui, kui::tr(ui, "RUN", "运行 ID")).w(114.0).pl(8.0).pr(16.0).flex_none().text_size(10.0).font_medium().text_color(p.muted));
    }

    var tbody = kui_ui::div(ui).w_full().flex_col();
    if s.loading {
        for ri in 0..6 {
            var r_el = kui_ui::div(ui).w_full().h(34.0).flex_row().items_center()
                .child(kui_ui::div(ui).w(time_w).pl(16.0).pr(8.0).flex_none().child(skel_bar(ui, 54.0, 10.0, 3.0, skel_phase + ri * 0.05, p)))
                .child(kui_ui::div(ui).w(tool_w).px_pad(8.0).flex_none().flex_row().items_center().gap(8.0)
                    .child(skel_bar(ui, 20.0, 20.0, 5.0, skel_phase + ri * 0.05, p))
                    .child(skel_bar(ui, 48.0, 11.0, 3.0, skel_phase + ri * 0.05, p)));
            if show_input_col {
                r_el = r_el.child(kui_ui::div(ui).flex_1().min_w_0().px_pad(8.0).child(skel_bar(ui, if (ri % 2) == 0 { 220.0 } else { 164.0 }, 10.0, 3.0, skel_phase + ri * 0.07, p)));
            }
            r_el = r_el
                .child(kui_ui::div(ui).w(108.0).px_pad(8.0).flex_none().child(skel_bar(ui, 62.0, 18.0, 5.0, skel_phase + ri * 0.05, p)))
                .child(kui_ui::div(ui).w(76.0).px_pad(8.0).flex_none().flex_row().justify_end().child(skel_bar(ui, 36.0, 10.0, 3.0, skel_phase + ri * 0.05, p)));
            if show_tokens_col {
                r_el = r_el.child(kui_ui::div(ui).w(70.0).px_pad(8.0).flex_none().flex_row().justify_end().child(skel_bar(ui, 30.0, 10.0, 3.0, skel_phase + ri * 0.05, p)));
            }
            if show_run_col {
                r_el = r_el.child(kui_ui::div(ui).w(114.0).pl(8.0).pr(16.0).flex_none().child(skel_bar(ui, 68.0, 10.0, 3.0, skel_phase + ri * 0.05, p)));
            }
            tbody = tbody.child(r_el);
        }
    } else if visible.len == 0 {
        tbody = tbody.child(
            kui_ui::div(ui).w_full().py_pad(28.0).flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "No matching tool calls", "没有匹配的工具调用")).text_size(13.0).text_color(p.muted))
        );
    } else {
        var sel_tool: u8[..24] = [];
        if s.selection.kind == SelKind.Tool { set24(sel_tool, s.selection.id); }

        for c in visible {
            let is_sel = s.selection.kind == SelKind.Call && s.selection.id == c.id;
            let row_dim = sel_tool.len > 0 && c.tool_id != sel_tool;
            let tidx = s.find_tool_idx(c.tool_id);
            let tname: const u8[:] = if tidx >= 0 { s.tools[tidx].name } else { c.tool_id };
            let tapp: const u8[:] = if tidx >= 0 { s.tools[tidx].app } else { c.tool_id };

            var dur_txt: u8[..24] = [];
            if c.status == ToolCallStatus.Running {
                let live_ms = if s.live && !s.paused { c.duration_ms + (elapsed_ms % 60000) } else { c.duration_ms };
                dur_txt = format_duration_ms(live_ms);
            } else if c.has_dur {
                dur_txt = format_duration_ms(c.duration_ms);
            } else {
                dur_txt.append("–");
            }
            let tok_txt = if c.has_tokens { format_tokens_compact(c.tokens) } else { var b: u8[..24] = []; b.append("–"); b };

            var aria: u8[..96] = [];
            aria.append(c.timestamp);
            aria.append(", ");
            aria.append(tname);
            aria.append(", ");
            aria.append(status_label(ui, c.status));

            let open_bg = p.accent_soft.opacity(if p.dark { 0.55 } else { 0.65 });
            var r_el = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(key(base, "call-row"), c.id))
                .role(kgpui::Role.Row)
                .aria_label(aria)
                .selected(is_sel)
                .tab_index(0)
                .w_full().h(34.0)
                .bg(if is_sel { open_bg } else { kgpui::transparent_black() })
                .hover_bg(if is_sel { open_bg } else { p.hover })
                .focus_ring(p.focus).cursor_pointer()
                .flex_row().items_center()
                .opacity(if row_dim { 0.42 } else { 1.0 })
                .child(kui_ui::text_el(ui, c.timestamp).w(time_w).pl(16.0).pr(8.0).flex_none().text_size(12.0).text_color(p.muted).truncate())
                .child(
                    kui_ui::div(ui).w(tool_w).px_pad(8.0).flex_none().flex_row().items_center().gap(8.0).min_w_0()
                        .child(render_tool_tile(ui, tapp, 20.0, p))
                        .child(kui_ui::text_el(ui, tname).flex_1().min_w_0().text_size(13.0).text_color(p.ink).truncate())
                );
            if show_input_col {
                r_el = r_el.child(kui_ui::text_el(ui, c.input_summary).flex_1().min_w_0().px_pad(8.0).font_mono().text_size(11.5).text_color(p.muted).truncate());
            }
            r_el = r_el
                .child(kui_ui::div(ui).w(108.0).px_pad(8.0).flex_none().flex_row().items_center().child(render_status_chip(ui, c.status, false, spin_rad, p)))
                .child(kui_ui::text_el(ui, dur_txt).w(76.0).px_pad(8.0).flex_none().text_size(12.5).text_color(p.text).text_right().whitespace_nowrap());
            if show_tokens_col {
                r_el = r_el.child(kui_ui::text_el(ui, tok_txt).w(70.0).px_pad(8.0).flex_none().text_size(12.5).text_color(p.text).text_right().whitespace_nowrap());
            }
            if show_run_col {
                r_el = r_el.child(kui_ui::text_el(ui, c.run_id).w(114.0).pl(8.0).pr(16.0).flex_none().font_mono().text_size(11.5).text_color(p.muted).truncate());
            }
            tbody = tbody.child(r_el);
        }
    }

    let rng_k: i64 = match s.range { Today => 1, SevenDays => 2, ThirtyDays => 3 };
    let lt_k: i64 = if s.log_tab == LogTab.All { 10 } else { 20 };
    let tf_k: i64 = if s.tool_filter.len > 0 { (kui_ui::eid_hash(s.tool_filter) & 0xFFFF) as i64 } else { 0 };
    let tbody_vtx = rng_k + lt_k + tf_k * 100;

    section
        .child(thead)
        .child(
            kui_ui::div(ui).id_u64(key(base, "run-scroll")).flex_1().min_h_0().w_full().overflow_y_scroll()
                .child(kui::pro_view_transition(ui, key(base, "calls-tbody-vtx"), tbody_vtx, tbody))
        )
}

// --- Floating / Sheet Inspector (Agent / Tool / Call) ---

fn render_stats_quad(ui: kui_ui::Ui&, l0: const u8[:], v0: const u8[:], l1: const u8[:], v1: const u8[:], l2: const u8[:], v2: const u8[:], l3: const u8[:], v3: const u8[:], p: kui::ProPalette) -> kui_ui::El {
    let cell0 = kui_ui::div(ui).flex_1().min_w_0().px_pad(11.0).py_pad(9.0).border_r_1().border_color(p.line).flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, l0).text_size(10.5).text_color(p.muted))
        .child(kui_ui::text_el(ui, v0).text_size(14.0).font_semibold().text_color(p.ink));
    let cell1 = kui_ui::div(ui).flex_1().min_w_0().px_pad(11.0).py_pad(9.0).flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, l1).text_size(10.5).text_color(p.muted))
        .child(kui_ui::text_el(ui, v1).text_size(14.0).font_semibold().text_color(p.ink));
    let cell2 = kui_ui::div(ui).flex_1().min_w_0().px_pad(11.0).py_pad(9.0).border_r_1().border_color(p.line).flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, l2).text_size(10.5).text_color(p.muted))
        .child(kui_ui::text_el(ui, v2).text_size(14.0).font_semibold().text_color(p.ink));
    let cell3 = kui_ui::div(ui).flex_1().min_w_0().px_pad(11.0).py_pad(9.0).flex_col().gap(3.0)
        .child(kui_ui::text_el(ui, l3).text_size(10.5).text_color(p.muted))
        .child(kui_ui::text_el(ui, v3).text_size(14.0).font_semibold().text_color(p.ink));

    kui_ui::div(ui).w_full().rounded(8.0).border_1().border_color(p.line_strong).flex_col()
        .child(kui_ui::div(ui).w_full().border_b_1().border_color(p.line).flex_row().child(cell0).child(cell1))
        .child(kui_ui::div(ui).w_full().flex_row().child(cell2).child(cell3))
}

fn render_inspector_content(
    s: const AgentToolCallsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    sel: ToolCallsSelection,
    spin_rad: f32,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let range_calls = s.calls_in_range();
    let max_dur = max_call_duration(range_calls);

    let close_btn = kui_ui::div(ui)
        .id_u64(key(base, "insp-close")).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Close inspector", "关闭面板")).tab_index(0)
        .size(28.0).flex_none().rounded(7.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
        .flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 15.0, p.muted));

    if sel.kind == SelKind.Agent {
        let metrics = summarize_calls(range_calls);
        let agent_mark_color = if p.dark { kui_ui::rgba(0x4d8dffda) } else { kui_ui::rgba(0x0060e2c7) };
        let agent_busy = metrics.running > 0 && !s.paused && !s.loading && !s.empty;

        var subtitle: u8[..80] = [];
        subtitle.append(s.agent.model);
        if s.agent.maker.len > 0 {
            subtitle.append(" · ");
            subtitle.append(s.agent.maker);
        }

        let head = kui_ui::div(ui).w_full().p(14.0).border_b_1().border_color(p.line).flex_none()
            .flex_row().items_center().justify_between().gap(10.0)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(10.0)
                    .child(kui::agent_avatar(ui, s.agent.id, 32.0, agent_mark_color, agent_busy))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, s.agent.name).text_size(14.0).font_semibold().text_color(p.strong).truncate())
                            .child(kui_ui::text_el(ui, subtitle).text_size(12.0).text_color(p.muted).truncate())
                    )
            )
            .child(close_btn);

        var body = kui_ui::div(ui).w_full().p(14.0).flex_col().gap(18.0)
            .child(kui_ui::text_el(ui, s.agent.task).text_size(12.5).line_height(19.0).text_color(p.text));

        // First waiting call banner across all calls
        var wait_idx: i64 = -1;
        for i in 0..s.calls.len {
            if s.calls[i].status == ToolCallStatus.Waiting { wait_idx = i; break; }
        }
        if wait_idx >= 0 {
            let wc = s.calls[wait_idx];
            let wt = s.find_tool_idx(wc.tool_id);
            let wname: const u8[:] = if wt >= 0 { s.tools[wt].name } else { wc.tool_id };
            body = body.child(
                kui_ui::div(ui).w_full().p(11.0).rounded(10.0).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.35))
                    .flex_col().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.amber))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Approval required", "需要审批")).text_size(12.0).font_semibold().text_color(p.amber_ink))
                            .child(kui_ui::text_el(ui, wname).text_size(12.0).text_color(p.muted))
                    )
                    .child(kui_ui::text_el(ui, wc.input_summary).font_mono().text_size(11.5).line_height(17.0).text_color(p.ink))
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(
                                kui_ui::div(ui).id_u64(kui_ui::eid_child(key(base, "approve-call"), wc.id)).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Approve", "批准")).tab_index(0)
                                    .h(28.0).px_pad(10.0).rounded(7.0).bg(p.primary).focus_ring(p.focus).cursor_pointer()
                                    .flex_row().items_center().gap(5.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.on_primary))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap())
                            )
                            .child(
                                kui_ui::div(ui).id_u64(kui_ui::eid_child(key(base, "reject-call"), wc.id)).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Reject", "拒绝")).tab_index(0)
                                    .h(28.0).px_pad(10.0).rounded(7.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                    .flex_row().items_center()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                            )
                    )
            );
        }

        var tot_s: u8[..16] = []; format(tot_s, metrics.total);
        var pct_s: u8[..16] = []; format(pct_s, metrics.success_pct, "%");
        let avg_s = if metrics.has_avg { format_duration_ms(metrics.avg_duration_ms) } else { var b: u8[..24] = []; b.append("–"); b };
        let tok_s = format_tokens_compact(metrics.total_tokens);
        body = body.child(render_stats_quad(
            ui,
            kui::tr(ui, "Calls", "调用次数"), tot_s,
            kui::tr(ui, "Success", "成功率"), pct_s,
            kui::tr(ui, "Avg latency", "平均耗时"), avg_s,
            kui::tr(ui, "Tokens", "词元用量"), tok_s,
            p,
        ));

        // Connected Tools list
        var tools_col = kui_ui::div(ui).w_full().flex_col().gap(6.0);
        for t in s.tools {
            var tc: i64 = 0;
            for rc in range_calls { if rc.tool_id == t.id { tc += 1; } }
            let frac: f32 = if metrics.total > 0 { (tc as f32) / metrics.total } else { 0.0 };
            var tc_s: u8[..16] = []; format(tc_s, tc);
            tools_col = tools_col.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(key(base, "agent-tool-row"), t.id))
                    .role(kgpui::Role.Button).aria_label(t.name).tab_index(0)
                    .w_full().p(8.0).rounded(8.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                    .flex_col().gap(6.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(8.0).min_w_0()
                                    .child(render_tool_tile(ui, t.app, 20.0, p))
                                    .child(kui_ui::text_el(ui, t.name).text_size(12.5).font_medium().text_color(p.ink).truncate())
                            )
                            .child(
                                kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0)
                                    .child(kui_ui::text_el(ui, mode_label(ui, t.mode)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                                    .child(kui_ui::text_el(ui, tc_s).font_mono().text_size(11.5).text_color(p.faint).whitespace_nowrap())
                            )
                    )
                    .child(spring_bar(ui, kui_ui::eid_child(key(base, "ag-vol"), t.id), frac, 3.0, 2.0, p.line_soft, p.blue))
            );
        }
        body = body.child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "TOOLS", "已连接工具")).text_size(10.5).font_medium().text_color(p.muted))
                        .child(
                            kui_ui::div(ui).id_u64(key(base, "insp-add-tool")).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Connect tool", "连接工具")).tab_index(0)
                                .h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                .flex_row().items_center().gap(4.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Plus, 12.0, p.muted))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Add", "添加")).text_size(12.0).font_medium().text_color(p.text))
                        )
                )
                .child(tools_col)
        );

        return kui_ui::div(ui).size_full().flex_col()
            .child(head)
            .child(kui_ui::div(ui).id_u64(key(base, "insp-scroll")).flex_1().min_h_0().w_full().overflow_y_scroll().child(body)), true;
    }

    if sel.kind == SelKind.Tool {
        let tidx = s.find_tool_idx(sel.id);
        if tidx < 0 { return kui_ui::div(ui), false; }
        let tool = s.tools[tidx];

        var tool_calls: ToolCallRecord[..32] = [];
        for rc in range_calls {
            if rc.tool_id == tool.id { tool_calls.push(rc); }
        }
        let tmetrics = summarize_calls(tool_calls);

        let head = kui_ui::div(ui).w_full().p(14.0).border_b_1().border_color(p.line).flex_none()
            .flex_row().items_center().justify_between().gap(10.0)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(10.0)
                    .child(render_tool_tile(ui, tool.app, 32.0, p))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, tool.name).text_size(14.0).font_semibold().text_color(p.strong).truncate())
                            .child(kui_ui::text_el(ui, tool.fn_name).font_mono().text_size(11.5).text_color(p.muted).truncate())
                    )
            )
            .child(close_btn);

        // Overview / Calls tabs with sliding pill indicator
        let tstrip_id = key(base, "tpanel-strip");
        let ov_id = key(base, "tpanel-overview");
        let ca_id = key(base, "tpanel-calls");
        let is_ov = s.tool_panel_tab == ToolPanelTab.Overview;
        var calls_tab_lbl: u8[..32] = [];
        format(calls_tab_lbl, kui::tr(ui, "Calls", "调用"), " (", tool_calls.len, ")");

        let tab_bar = kui_ui::div(ui).w_full().px_pad(14.0).py_pad(8.0).border_b_1().border_color(p.line_soft).flex_none()
            .child(
                kui_ui::div(ui).id_u64(tstrip_id).relative().flex_row().items_center().gap(4.0)
                    .child(kui::pro_pill_indicator(ui, tstrip_id, if is_ov { ov_id } else { ca_id }, 6.0, p.chip, kgpui::transparent_black(), false))
                    .child(
                        kui_ui::div(ui).id_u64(ov_id).role(kgpui::Role.Tab).selected(is_ov).tab_index(0)
                            .relative().h(26.0).px_pad(9.0).rounded(6.0).when(!is_ov) { it.hover_bg(p.hover) }.cursor_pointer()
                            .flex_row().items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Overview", "概览")).text_size(12.5).text_color(if is_ov { p.ink } else { p.muted }).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).id_u64(ca_id).role(kgpui::Role.Tab).selected(!is_ov).tab_index(0)
                            .relative().h(26.0).px_pad(9.0).rounded(6.0).when(is_ov) { it.hover_bg(p.hover) }.cursor_pointer()
                            .flex_row().items_center()
                            .child(kui_ui::text_el(ui, calls_tab_lbl).text_size(12.5).text_color(if !is_ov { p.ink } else { p.muted }).whitespace_nowrap())
                    )
            );

        var body = kui_ui::div(ui).w_full().p(14.0).flex_col().gap(18.0);
        if is_ov {
            body = body.child(kui_ui::text_el(ui, tool.description).text_size(12.5).line_height(19.0).text_color(p.text));

            // Pending waiting call on this tool
            var tw_idx: i64 = -1;
            for i in 0..tool_calls.len {
                if tool_calls[i].status == ToolCallStatus.Waiting { tw_idx = i; break; }
            }
            if tw_idx >= 0 {
                let wc = tool_calls[tw_idx];
                body = body.child(
                    kui_ui::div(ui).w_full().p(11.0).rounded(10.0).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.35))
                        .flex_col().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Waiting for approval", "等待你审批")).text_size(12.0).font_semibold().text_color(p.amber_ink))
                        .child(kui_ui::text_el(ui, wc.input_summary).font_mono().text_size(11.5).line_height(17.0).text_color(p.ink))
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                .child(
                                    kui_ui::div(ui).id_u64(kui_ui::eid_child(key(base, "approve-call"), wc.id)).role(kgpui::Role.Button).tab_index(0)
                                        .h(28.0).px_pad(10.0).rounded(7.0).bg(p.primary).cursor_pointer().flex_row().items_center()
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(12.5).font_medium().text_color(p.on_primary))
                                )
                                .child(
                                    kui_ui::div(ui).id_u64(kui_ui::eid_child(key(base, "reject-call"), wc.id)).role(kgpui::Role.Button).tab_index(0)
                                        .h(28.0).px_pad(10.0).rounded(7.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer().flex_row().items_center()
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(12.5).font_medium().text_color(p.ink))
                                )
                        )
                );
            }

            // ACCESS 3-way segmented radio with sliding pill
            let mstrip_id = key(base, "mode-strip");
            let m0_id = key(base, "mode-allowed");
            let m1_id = key(base, "mode-ask");
            let m2_id = key(base, "mode-paused");
            let m_sel_id = match tool.mode { Allowed => m0_id, AskFirst => m1_id, Paused => m2_id };
            let modes: ToolAccessMode[3] = [ToolAccessMode.Allowed, ToolAccessMode.AskFirst, ToolAccessMode.Paused];
            let mids: u64[3] = [m0_id, m1_id, m2_id];

            var mrow = kui_ui::div(ui).id_u64(mstrip_id).relative().w_full().p(3.0).rounded(8.0).bg(p.chip)
                .flex_row().items_center().gap(2.0)
                .child(kui::pro_pill_indicator(ui, mstrip_id, m_sel_id, 6.0, p.card, p.line, true));
            for mi in 0..3 {
                let chk = tool.mode == modes[mi];
                var mlbl = kui_ui::text_el(ui, mode_label(ui, modes[mi])).text_size(12.5).text_color(if chk { p.ink } else { p.muted }).whitespace_nowrap();
                if chk { mlbl = mlbl.font_medium(); }
                mrow = mrow.child(
                    kui_ui::div(ui).id_u64(mids[mi]).role(kgpui::Role.RadioButton).checked(chk).tab_index(0)
                        .relative().flex_1().h(26.0).rounded(6.0).when(!chk) { it.hover_bg(p.hover) }.cursor_pointer()
                        .flex_row().items_center().justify_center()
                        .child(mlbl)
                );
            }
            body = body.child(
                kui_ui::div(ui).w_full().flex_col().gap(7.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "ACCESS", "访问策略")).text_size(10.5).font_medium().text_color(p.muted))
                    .child(mrow)
            );

            // Parameters
            if tool.params.len > 0 {
                var pcol = kui_ui::div(ui).w_full().flex_col().gap(4.0);
                for prm in tool.params {
                    var prow = kui_ui::div(ui).w_full().h(26.0).px_pad(8.0).rounded(6.0).bg(p.subtle)
                        .flex_row().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, prm.name).font_mono().text_size(12.0).text_color(p.ink))
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                                .child(kui_ui::text_el(ui, prm.kind).font_mono().text_size(11.0).text_color(p.muted))
                        );
                    if prm.required {
                        prow = prow.child(kui_ui::text_el(ui, kui::tr(ui, "req", "必填")).text_size(10.5).text_color(p.amber_ink));
                    }
                    pcol = pcol.child(prow);
                }
                body = body.child(
                    kui_ui::div(ui).w_full().flex_col().gap(7.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "PARAMETERS", "参数列表")).text_size(10.5).font_medium().text_color(p.muted))
                        .child(pcol)
                );
            }

            // Volume & Latency bars (exact dynamic `max_dur` denominator & rounded vol %)
            let vol_frac: f32 = if range_calls.len > 0 { (tool_calls.len as f32) / range_calls.len } else { 0.0 };
            let vol_pct = round(vol_frac * 100.0) as i64;
            let lat_frac: f32 = if tmetrics.has_avg { min(1.0, tmetrics.avg_duration_ms / max_dur) } else { 0.0 };
            var vol_s: u8[..24] = []; format(vol_s, tool_calls.len, " · ", vol_pct, "%");
            let avg_s = if tmetrics.has_avg { format_duration_ms(tmetrics.avg_duration_ms) } else { var b: u8[..24] = []; b.append("–"); b };

            body = body.child(
                kui_ui::div(ui).w_full().flex_col().gap(10.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(5.0)
                            .child(
                                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Volume share", "调用占比")).text_size(12.0).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, vol_s).font_mono().text_size(12.0).text_color(p.ink))
                            )
                            .child(spring_bar(ui, key(base, "tool-vol-bar"), vol_frac, 4.0, 2.0, p.line_soft, p.blue))
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(5.0)
                            .child(
                                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Avg latency", "平均耗时")).text_size(12.0).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, avg_s).font_mono().text_size(12.0).text_color(p.ink))
                            )
                            .child(spring_bar(ui, key(base, "tool-lat-bar"), lat_frac, 4.0, 2.0, p.line_soft, p.teal))
                    )
            );

            // Filter log + Disconnect two-step confirmation
            var foot = kui_ui::div(ui).w_full().pt(4.0).flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).id_u64(key(base, "filter-tool-btn")).role(kgpui::Role.Button).tab_index(0)
                        .h(28.0).px_pad(10.0).rounded(7.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer()
                        .flex_row().items_center().gap(5.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Filter log", "筛选日志")).text_size(12.5).font_medium().text_color(p.ink))
                );
            if s.confirm_disconnect {
                foot = foot.child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(
                            kui_ui::div(ui).id_u64(key(base, "cancel-disconnect")).role(kgpui::Role.Button).tab_index(0)
                                .h(28.0).px_pad(9.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.5).text_color(p.text))
                        )
                        .child(
                            kui_ui::div(ui).id_u64(key(base, "confirm-disconnect")).role(kgpui::Role.Button).tab_index(0)
                                .h(28.0).px_pad(9.0).rounded(7.0).bg(p.red_soft).border_1().border_color(p.red.opacity(0.35)).cursor_pointer().flex_row().items_center()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Confirm", "确认断开")).text_size(12.5).font_medium().text_color(p.red_ink))
                        )
                );
            } else {
                foot = foot.child(
                    kui_ui::div(ui).id_u64(key(base, "start-disconnect")).role(kgpui::Role.Button).tab_index(0)
                        .h(28.0).px_pad(10.0).rounded(7.0).bg(p.red_soft).border_1().border_color(p.red.opacity(0.28)).cursor_pointer().flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Disconnect", "断开连接")).text_size(12.5).font_medium().text_color(p.red_ink))
                );
            }
            body = body.child(foot);
        } else {
            if tool_calls.len == 0 {
                body = body.child(
                    kui_ui::div(ui).w_full().py_pad(24.0).flex_row().justify_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "No calls in this range.", "此时间范围内无调用记录。")).text_size(12.5).text_color(p.muted))
                );
            } else {
                var clist = kui_ui::div(ui).w_full().flex_col().gap(6.0);
                for tc in tool_calls {
                    let dur_s = if tc.has_dur { format_duration_ms(tc.duration_ms) } else { var b: u8[..24] = []; b.append("–"); b };
                    clist = clist.child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_child(key(base, "tcall-row"), tc.id))
                            .role(kgpui::Role.Button).aria_label(tc.id).tab_index(0)
                            .w_full().p(9.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer()
                            .flex_col().gap(5.0)
                            .child(
                                kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                                    .child(render_status_chip(ui, tc.status, false, spin_rad, p))
                                    .child(kui_ui::text_el(ui, dur_s).font_mono().text_size(11.5).text_color(p.muted))
                            )
                            .child(kui_ui::text_el(ui, tc.input_summary).font_mono().text_size(11.5).text_color(p.ink).truncate())
                    );
                }
                body = body.child(clist);
            }
        }

        let tvtx_k = ((kui_ui::eid_hash(tool.id) & 0xFFFF) as i64) * 10 + (if is_ov { 1 } else { 2 });
        return kui_ui::div(ui).size_full().flex_col()
            .child(head)
            .child(tab_bar)
            .child(
                kui_ui::div(ui).id_u64(key(base, "insp-scroll")).flex_1().min_h_0().w_full().overflow_y_scroll()
                    .child(kui::pro_view_transition(ui, key(base, "tool-tab-vtx"), tvtx_k, body))
            ), true;
    }

    if sel.kind == SelKind.Call {
        let cidx = s.find_call_idx(sel.id);
        if cidx < 0 { return kui_ui::div(ui), false; }
        let call = s.calls[cidx];
        let tidx = s.find_tool_idx(call.tool_id);
        let tname: const u8[:] = if tidx >= 0 { s.tools[tidx].name } else { call.tool_id };
        let tapp: const u8[:] = if tidx >= 0 { s.tools[tidx].app } else { call.tool_id };
        let tfn: const u8[:] = if tidx >= 0 { s.tools[tidx].fn_name } else { call.tool_id };

        let head = kui_ui::div(ui).w_full().p(14.0).border_b_1().border_color(p.line).flex_none()
            .flex_row().items_center().justify_between().gap(10.0)
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(10.0)
                    .child(render_tool_tile(ui, tapp, 30.0, p))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, tname).text_size(14.0).font_semibold().text_color(p.strong).truncate())
                            .child(kui_ui::text_el(ui, tfn).font_mono().text_size(11.5).text_color(p.muted).truncate())
                    )
            )
            .child(close_btn);

        var body = kui_ui::div(ui).w_full().p(14.0).flex_col().gap(16.0);

        // Status & latency bar
        let dur_s = if call.has_dur { format_duration_ms(call.duration_ms) } else { var b: u8[..24] = []; b.append("–"); b };
        let lat_frac: f32 = if call.has_dur { min(1.0, call.duration_ms / max_dur) } else { 0.0 };
        body = body.child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(render_status_chip(ui, call.status, false, spin_rad, p))
                        .child(kui_ui::text_el(ui, dur_s).font_mono().text_size(12.0).text_color(p.muted))
                )
                .child(spring_bar(ui, key(base, "call-lat-bar"), lat_frac, 4.0, 2.0, p.line_soft, if call.status == ToolCallStatus.Failed { p.red } else { p.blue }))
        );

        // Action banner for Waiting or Failed call
        if call.status == ToolCallStatus.Waiting {
            body = body.child(
                kui_ui::div(ui).w_full().p(11.0).rounded(10.0).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.35))
                    .flex_col().gap(8.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "This call is paused pending your approval.", "此调用已暂停，等待你的审批。")).text_size(12.5).text_color(p.amber_ink))
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(
                                kui_ui::div(ui).id_u64(kui_ui::eid_child(key(base, "approve-call"), call.id)).role(kgpui::Role.Button).tab_index(0)
                                    .h(28.0).px_pad(10.0).rounded(7.0).bg(p.primary).cursor_pointer().flex_row().items_center().gap(5.0)
                                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.on_primary))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Approve", "批准")).text_size(12.5).font_medium().text_color(p.on_primary))
                            )
                            .child(
                                kui_ui::div(ui).id_u64(kui_ui::eid_child(key(base, "reject-call"), call.id)).role(kgpui::Role.Button).tab_index(0)
                                    .h(28.0).px_pad(10.0).rounded(7.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.hover).cursor_pointer().flex_row().items_center()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(12.5).font_medium().text_color(p.ink))
                            )
                    )
            );
        } else if call.status == ToolCallStatus.Failed {
            var fail_box = kui_ui::div(ui).w_full().p(11.0).rounded(10.0).bg(p.red_soft).border_1().border_color(p.red.opacity(0.35))
                .flex_col().gap(8.0);
            if call.has_err {
                fail_box = fail_box.child(kui_ui::text_el(ui, call.error_message).font_mono().text_size(11.5).line_height(17.0).text_color(p.red_ink));
            }
            fail_box = fail_box.child(
                kui_ui::div(ui).flex_row().items_center().child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_child(key(base, "retry-call"), call.id))
                        .role(kgpui::Role.Button).aria_label(kui::tr(ui, "Retry call", "重试调用")).tab_index(0)
                        .h(28.0).px_pad(10.0).rounded(7.0).bg(p.primary).focus_ring(p.focus).cursor_pointer()
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 13.0, p.on_primary))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Retry call", "重试调用")).text_size(12.5).font_medium().text_color(p.on_primary))
                )
            );
            body = body.child(fail_box);
        }

        // Input JSON
        let copied_in = s.copied_slot == 1;
        body = body.child(
            kui_ui::div(ui).w_full().flex_col().gap(6.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "INPUT PAYLOAD", "输入参数 (JSON)")).text_size(10.0).font_medium().text_color(p.muted))
                        .child(
                            kui_ui::div(ui).id_u64(key(base, "copy-input")).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Copy input JSON", "复制输入 JSON")).tab_index(0)
                                .size(24.0).rounded(6.0).bg(if copied_in { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, if copied_in { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 13.0, if copied_in { p.ink } else { p.muted }))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().p(11.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
                        .child(kui_ui::text_el(ui, call.input_json).font_mono().text_size(11.5).line_height(18.0).text_color(p.ink))
                )
        );

        // Response JSON
        let copied_out = s.copied_slot == 2;
        body = body.child(
            kui_ui::div(ui).w_full().flex_col().gap(6.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "RESPONSE PAYLOAD", "响应结果 (JSON)")).text_size(10.0).font_medium().text_color(p.muted))
                        .child(
                            kui_ui::div(ui).id_u64(key(base, "copy-output")).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Copy response JSON", "复制响应 JSON")).tab_index(0)
                                .size(24.0).rounded(6.0).bg(if copied_out { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover).focus_ring(p.focus).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, if copied_out { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 13.0, if copied_out { p.ink } else { p.muted }))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().p(11.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
                        .child(kui_ui::text_el(ui, call.output_json).font_mono().text_size(11.5).line_height(18.0).text_color(p.ink))
                )
        );

        // Collapsible Headers & Metadata with pro_fold
        let h_amt = kui::pro_phase(ui, key(base, "call-headers-fold"), s.headers_open, 0.24, 0.20);
        var h_sec = kui_ui::div(ui).w_full().flex_col()
            .child(
                kui_ui::div(ui).id_u64(key(base, "toggle-headers")).role(kgpui::Role.Button).expanded(s.headers_open).tab_index(0)
                    .h(24.0).rounded(5.0).cursor_pointer().flex_row().items_center().gap(5.0)
                    .child(kui::pro_icon(ui, if s.headers_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 12.0, p.faint))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "HEADERS & METADATA", "请求头与元数据")).text_size(10.0).font_medium().text_color(p.muted))
            );
        if s.headers_open || h_amt > 0.001 {
            let tok_s = if call.has_tokens { format_tokens_compact(call.tokens) } else { var b: u8[..24] = []; b.append("–"); b };
            let h_rows = kui_ui::div(ui).w_full().pt(6.0).flex_col().gap(4.0)
                .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui_ui::text_el(ui, "Call ID").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, call.id).font_mono().text_size(11.5).text_color(p.ink)))
                .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui_ui::text_el(ui, "Run ID").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, call.run_id).font_mono().text_size(11.5).text_color(p.ink)))
                .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui_ui::text_el(ui, "Timestamp").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, call.timestamp).font_mono().text_size(11.5).text_color(p.ink)))
                .child(kui_ui::div(ui).w_full().flex_row().justify_between().child(kui_ui::text_el(ui, "Tokens").text_size(11.5).text_color(p.muted)).child(kui_ui::text_el(ui, tok_s).font_mono().text_size(11.5).text_color(p.ink)));
            h_sec = h_sec.child(kui::pro_fold(ui, key(base, "call-headers-body"), h_amt, 118.0, h_rows));
        }
        body = body.child(h_sec);

        return kui_ui::div(ui).size_full().flex_col()
            .child(head)
            .child(kui_ui::div(ui).id_u64(key(base, "insp-scroll")).flex_1().min_h_0().w_full().overflow_y_scroll().child(body)), true;
    }

    return kui_ui::div(ui), false;
}

// --- Keyboard & Frame Event Handling ---

fn handle_keys(s: AgentToolCallsScreen&, ui: kui_ui::Ui&) {
    let search_focused = s.search_open && ui.is_focused(s.search_editor.id);

    for ev in ui.events {
        if ev.kind != kui_ui::UiEventKind.KeyDown { continue; }
        let k = ui.event_key_name(ev);

        // 4-tier Escape priority
        if k == "Escape" {
            if s.picker_open {
                s.picker_open = false;
            } else if s.agent_menu_open || s.range_menu_open {
                s.agent_menu_open = false;
                s.range_menu_open = false;
            } else if s.search_open {
                s.search_editor.set_text("");
                s.search_open = false;
                ui.clear_focus();
            } else if s.selection.kind != SelKind.None {
                s.select_none();
            }
            continue;
        }

        if search_focused { continue; }

        if !ev.ctrl && !ev.meta && k == "/" {
            s.search_open = true;
            ui.set_focus(s.search_editor.id, false);
            continue;
        }

        if ev.alt && s.layout == ToolCallsLayout.Canvas {
            if k == "Left" || k == "ArrowLeft" { s.canvas_pan_x -= 28.0; continue; }
            if k == "Right" || k == "ArrowRight" { s.canvas_pan_x += 28.0; continue; }
            if k == "Up" || k == "ArrowUp" { s.canvas_pan_y -= 28.0; continue; }
            if k == "Down" || k == "ArrowDown" { s.canvas_pan_y += 28.0; continue; }
        }

        if ev.ctrl || ev.meta { continue; }

        if s.layout == ToolCallsLayout.Canvas && (k == "=" || k == "+") {
            s.canvas_zoom = min(1.6, s.canvas_zoom + 0.1);
            continue;
        }
        if s.layout == ToolCallsLayout.Canvas && k == "-" {
            s.canvas_zoom = max(0.6, s.canvas_zoom - 0.1);
            continue;
        }

        if k == "j" || k == "Down" || k == "ArrowDown" {
            let vis = s.visible_calls();
            if vis.len > 0 {
                if s.selection.kind == SelKind.Call {
                    var pos: i64 = -1;
                    for i in 0..vis.len { if vis[i].id == s.selection.id { pos = i; break; } }
                    if pos >= 0 && pos + 1 < vis.len { s.select(SelKind.Call, vis[pos + 1].id); }
                    else if pos < 0 { s.select(SelKind.Call, vis[0].id); }
                } else {
                    s.select(SelKind.Call, vis[0].id);
                }
            }
        } else if k == "k" || k == "Up" || k == "ArrowUp" {
            let vis = s.visible_calls();
            if vis.len > 0 && s.selection.kind == SelKind.Call {
                var pos: i64 = -1;
                for i in 0..vis.len { if vis[i].id == s.selection.id { pos = i; break; } }
                if pos > 0 { s.select(SelKind.Call, vis[pos - 1].id); }
            }
        } else if k == "Home" {
            s.select(SelKind.Agent);
        } else if k == "End" && s.tools.len > 0 {
            s.select(SelKind.Tool, s.tools[s.tools.len - 1].id);
        }
    }
}

fn update(s: AgentToolCallsScreen&, ui: kui_ui::Ui&, base: u64) {
    s.events.clear();
    if !s.search_init {
        s.search_init = true;
        s.search_editor = kui::Editor {
            id: key(base, "search-editor"),
            mode: kui::InputMode.Single,
            ..
        };
    }

    // Drag-to-resize run section (5px top grip)
    let grip_id = key(base, "run-resize-grip");
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 && (ui.is_pressed(grip_id) || ui.was_clicked(grip_id)) {
            s.resizing_run = true;
            s.resize_start_y = ev.y;
            s.resize_start_h = s.run_height;
        }
        if s.resizing_run && (ev.kind == kui_ui::UiEventKind.MouseMove || ev.kind == kui_ui::UiEventKind.MouseUp) {
            let dy = s.resize_start_y - ev.y;
            s.run_height = max(132.0, min(380.0, s.resize_start_h + dy));
            if ev.kind == kui_ui::UiEventKind.MouseUp || ev.cancelled { s.resizing_run = false; }
        }
    }
    if !ui.mouse_down_left { s.resizing_run = false; }

    // Search editor typing
    if s.search_open && ui.is_focused(s.search_editor.id) {
        let _ = s.search_editor.edit_input(ui);
    }

    s.handle_keys(ui);

    // Top bar interactions
    if ui.was_clicked(key(base, "crumb-agent")) {
        s.agent_menu_open = !s.agent_menu_open;
        s.range_menu_open = false;
    }
    if ui.was_clicked(key(base, "crumb-range")) {
        s.range_menu_open = !s.range_menu_open;
        s.agent_menu_open = false;
    }
    let rngs: ToolCallsRange[3] = [ToolCallsRange.Today, ToolCallsRange.SevenDays, ToolCallsRange.ThirtyDays];
    for ri in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "rng-tab"), ri)) || ui.was_clicked(kui_ui::eid_index(key(base, "rng-opt"), ri)) {
            s.range = rngs[ri];
            s.range_menu_open = false;
        }
    }
    if ui.was_clicked(key(base, "top-connect")) || ui.was_clicked(key(base, "ghost-connect-first")) || ui.was_clicked(key(base, "empty-connect-cta")) || ui.was_clicked(key(base, "insp-add-tool")) {
        s.empty = false;
        s.picker_open = true;
        s.agent_menu_open = false;
        s.range_menu_open = false;
        s.emit(AgentToolCallsEventKind.AddTool);
    }
    if ui.was_clicked(key(base, "top-pause")) {
        s.paused = !s.paused;
        s.emit(AgentToolCallsEventKind.Pause, "", SelKind.None, s.paused);
    }

    // Layout popover items
    let lays: ToolCallsLayout[3] = [ToolCallsLayout.Org, ToolCallsLayout.Compact, ToolCallsLayout.Canvas];
    for li in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(key(base, "layout-opt"), li)) {
            s.layout = lays[li];
            s.agent_menu_open = false;
        }
    }

    // Canvas zoom buttons
    if ui.was_clicked(key(base, "zoom-out")) { s.canvas_zoom = max(0.6, s.canvas_zoom - 0.1); }
    if ui.was_clicked(key(base, "zoom-in")) { s.canvas_zoom = min(1.6, s.canvas_zoom + 0.1); }
    if ui.was_clicked(key(base, "zoom-reset")) {
        s.canvas_zoom = 1.0;
        s.canvas_pan_x = 0.0;
        s.canvas_pan_y = 0.0;
    }

    // Agent node & tool tiles
    if ui.was_clicked(key(base, "agent-node")) { s.select(SelKind.Agent); }
    for i in 0..s.tools.len {
        let tid = s.tools[i].id;
        if ui.was_clicked(kui_ui::eid_child(key(base, "tool-tile"), tid)) || ui.was_clicked(kui_ui::eid_child(key(base, "agent-tool-row"), tid)) {
            s.select(SelKind.Tool, tid);
            break;
        }
    }

    // Run log toolbar
    if ui.was_clicked(key(base, "tab-all")) { s.log_tab = LogTab.All; }
    if ui.was_clicked(key(base, "tab-failed")) { s.log_tab = LogTab.Failed; }
    if ui.was_clicked(key(base, "clear-tool-filter")) { s.tool_filter.clear(); }
    if ui.was_clicked(key(base, "open-search")) {
        s.search_open = true;
        ui.set_focus(s.search_editor.id, false);
    }
    if ui.was_clicked(key(base, "close-search")) {
        s.search_editor.set_text("");
        s.search_open = false;
        ui.clear_focus();
    }
    if ui.was_clicked(key(base, "fold-run")) { s.run_folded = !s.run_folded; }

    // Log table & tool-calls rows
    for i in 0..s.calls.len {
        let cid = s.calls[i].id;
        if ui.was_clicked(kui_ui::eid_child(key(base, "call-row"), cid)) || ui.was_clicked(kui_ui::eid_child(key(base, "tcall-row"), cid)) {
            s.select(SelKind.Call, cid);
            break;
        }
    }

    // Inspector actions
    if ui.was_clicked(key(base, "insp-close")) { s.select_none(); }
    if ui.was_clicked(key(base, "tpanel-overview")) { s.tool_panel_tab = ToolPanelTab.Overview; }
    if ui.was_clicked(key(base, "tpanel-calls")) { s.tool_panel_tab = ToolPanelTab.Calls; }
    if ui.was_clicked(key(base, "toggle-headers")) { s.headers_open = !s.headers_open; }

    if s.selection.kind == SelKind.Tool {
        let tid = s.selection.id;
        if ui.was_clicked(key(base, "mode-allowed")) { s.set_tool_mode(tid, ToolAccessMode.Allowed); }
        if ui.was_clicked(key(base, "mode-ask")) { s.set_tool_mode(tid, ToolAccessMode.AskFirst); }
        if ui.was_clicked(key(base, "mode-paused")) { s.set_tool_mode(tid, ToolAccessMode.Paused); }
        if ui.was_clicked(key(base, "filter-tool-btn")) { set24(s.tool_filter, tid); }
        if ui.was_clicked(key(base, "start-disconnect")) { s.confirm_disconnect = true; }
        if ui.was_clicked(key(base, "cancel-disconnect")) { s.confirm_disconnect = false; }
        if ui.was_clicked(key(base, "confirm-disconnect")) { s.disconnect_tool(tid); }
    }

    // Approve / Reject / Retry any call
    for i in 0..s.calls.len {
        let cid = s.calls[i].id;
        if ui.was_clicked(kui_ui::eid_child(key(base, "approve-call"), cid)) {
            let _ = s.resolve_call(cid, true);
            break;
        }
        if ui.was_clicked(kui_ui::eid_child(key(base, "reject-call"), cid)) {
            let _ = s.resolve_call(cid, false);
            break;
        }
        if ui.was_clicked(kui_ui::eid_child(key(base, "retry-call"), cid)) {
            let _ = s.retry_call(cid);
            break;
        }
    }

    // Real clipboard copy for Input / Response JSON
    if s.selection.kind == SelKind.Call {
        let cidx = s.find_call_idx(s.selection.id);
        if cidx >= 0 {
            let in_id = key(base, "copy-input");
            let out_id = key(base, "copy-output");
            let fb_in = kui::copy_feedback(ui, in_id, s.calls[cidx].input_json, ui.was_clicked(in_id));
            if fb_in > 0 { s.copied_slot = 1; }
            let fb_out = kui::copy_feedback(ui, out_id, s.calls[cidx].output_json, ui.was_clicked(out_id));
            if fb_out > 0 { s.copied_slot = 2; }
        }
    }

    // Connect-a-tool picker modal
    if s.picker_open {
        if ui.was_clicked(key(base, "picker-close")) || ui.was_clicked(key(base, "picker-scrim")) {
            s.picker_open = false;
        } else {
            let cands = s.picker_candidates();
            for c in cands {
                if ui.was_clicked(kui_ui::eid_child(key(base, "connect"), c.id)) {
                    s.connect_tool(c);
                    break;
                }
            }
        }
    }
}

fn render_page(s: AgentToolCallsScreen&, ui: kui_ui::Ui&, base: u64, container_w: f32, p: kui::ProPalette) -> kui_ui::El {
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let elapsed_secs = max(0.0, (kui_ui::now_secs() - s.boot_at) as f32);
    let elapsed_ms = floor(elapsed_secs * 1000.0) as i64;

    var has_running = false;
    for c in s.calls { if c.status == ToolCallStatus.Running { has_running = true; break; } }
    if !reduced && (s.loading || (s.live && !s.paused && has_running && !s.empty)) {
        ui.request_animation_frame();
    }

    let spin_rad: f32 = if reduced || s.paused { 0.7 } else { elapsed_secs * TAU * 1.15 };
    let flow_raw = elapsed_secs * 0.65;
    let flow_phase: f32 = if reduced || s.paused { 0.5 } else { flow_raw - floor(flow_raw) };
    let skel_phase: f32 = if reduced { 0.25 } else { elapsed_secs * 0.85 };

    let cw = max(320.0, container_w);
    s.measured_width = cw;
    if s.selection.kind != SelKind.None { s.last_selection = s.selection; }
    let panel_open = s.selection.kind != SelKind.None;
    let is_sheet = cw < 640.0;
    let target_pr: f32 = if panel_open && !is_sheet { 396.0 } else { 0.0 };
    let anim_pr = spring_f32(ui, key(base, "main-pr-spring"), target_pr, 0.22);
    let effective_w: f32 = if anim_pr > 1.0 && !is_sheet { max(320.0, cw - anim_pr - 8.0) } else { cw };

    var main_col = kui_ui::div(ui).flex_1().min_h_0().w_full().flex_col()
        .child(s.render_org_area(ui, base, effective_w, spin_rad, flow_phase, skel_phase, reduced, p))
        .child(s.render_run_section(ui, base, effective_w, elapsed_ms, spin_rad, skel_phase, p));
    if !is_sheet && anim_pr > 0.5 { main_col = main_col.pr(anim_pr); }

    var page = kui_ui::div(ui)
        .id_u64(base).relative().size_full().min_h(520.0).bg(p.panel).overflow_hidden().flex_col()
        .child(main_col);

    // Floating overlay inspector (desktop right card / mobile bottom sheet) with pro_phase presence
    let pres_amt = kui::pro_phase(ui, key(base, "floating-panel-pres"), panel_open, 0.22, 0.16);
    let active_sel = if panel_open { s.selection } else { s.last_selection };
    if (panel_open || pres_amt > 0.001) && active_sel.kind != SelKind.None {
        let insp_el, ok = s.render_inspector_content(ui, base, active_sel, spin_rad, p);
        if ok {
            let vtx_k = (kui_ui::eid_hash(active_sel.id) & 0xFFFFFF) as i64 + (match active_sel.kind { Agent => 1, Tool => 2, Call => 3, None => 0 });
            let card_box = if is_sheet {
                kui_ui::div(ui).id_u64(key(base, "floating-panel")).absolute().overlay().z_index(22)
                    .left(8.0).right(8.0).bottom(8.0 - 20.0 * (1.0 - pres_amt)).h(420.0)
            } else {
                kui_ui::div(ui).id_u64(key(base, "floating-panel")).absolute().overlay().z_index(22)
                    .top(10.0).right(10.0 - 24.0 * (1.0 - pres_amt)).bottom(10.0).w(384.0)
            };
            page = page.child(
                card_box.opacity(pres_amt).rounded(12.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().overflow_hidden().flex_col()
                    .child(kui::pro_view_transition(ui, key(base, "floating-panel-vtx"), vtx_k, insp_el).flex_1().min_h_0())
            );
        }
    }

    // Agent Layout Menu Popover
    let am_amt = kui::pro_phase(ui, key(base, "agent-menu-pres"), s.agent_menu_open, 0.16, 0.12);
    if s.agent_menu_open || am_amt > 0.001 {
        let l_names: const u8[:][3] = [
            kui::tr(ui, "Org chart", "组织树"),
            kui::tr(ui, "Compact split", "紧凑分布"),
            kui::tr(ui, "Free canvas", "自由画布"),
        ];
        let l_vals: ToolCallsLayout[3] = [ToolCallsLayout.Org, ToolCallsLayout.Compact, ToolCallsLayout.Canvas];
        var mcard = kui_ui::div(ui).id_u64(key(base, "agent-menu-pop")).w(216.0).p(4.0).rounded(11.0)
            .bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "LAYOUT", "布局方式")).px_pad(8.0).py_pad(4.0).text_size(10.5).font_medium().text_color(p.faint));
        for li in 0..3 {
            let act = s.layout == l_vals[li];
            var row = kui_ui::div(ui).id_u64(kui_ui::eid_index(key(base, "layout-opt"), li)).role(kgpui::Role.MenuItem).tab_index(0)
                .h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, l_names[li]).text_size(13.0).text_color(if act { p.ink } else { p.text }));
            if act { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            mcard = mcard.child(row);
        }
        page = page.child(
            kui_ui::div(ui).absolute().overlay().z_index(26).top(42.0).left(14.0).mt(-5.0 * (1.0 - am_amt)).opacity(am_amt).child(mcard)
        );
    }

    // Narrow Range Menu Popover
    let rm_amt = kui::pro_phase(ui, key(base, "range-menu-pres"), s.range_menu_open, 0.16, 0.12);
    if s.range_menu_open || rm_amt > 0.001 {
        let r_names: const u8[:][3] = [
            kui::tr(ui, "Today", "今天"),
            kui::tr(ui, "Last 7 days", "最近 7 天"),
            kui::tr(ui, "Last 30 days", "最近 30 天"),
        ];
        let r_vals: ToolCallsRange[3] = [ToolCallsRange.Today, ToolCallsRange.SevenDays, ToolCallsRange.ThirtyDays];
        var rcard = kui_ui::div(ui).id_u64(key(base, "range-menu-pop")).w(172.0).p(4.0).rounded(11.0)
            .bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0);
        for ri in 0..3 {
            let act = s.range == r_vals[ri];
            var row = kui_ui::div(ui).id_u64(kui_ui::eid_index(key(base, "rng-opt"), ri)).role(kgpui::Role.MenuItem).tab_index(0)
                .h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, r_names[ri]).text_size(13.0).text_color(if act { p.ink } else { p.text }));
            if act { row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            rcard = rcard.child(row);
        }
        page = page.child(
            kui_ui::div(ui).absolute().overlay().z_index(26).top(42.0).left(114.0).mt(-5.0 * (1.0 - rm_amt)).opacity(rm_amt).child(rcard)
        );
    }

    // Connect-a-tool Modal with scrim dismissal
    let pm_amt = kui::pro_phase(ui, key(base, "picker-modal-pres"), s.picker_open, 0.20, 0.15);
    if s.picker_open || pm_amt > 0.001 {
        let cands = s.picker_candidates();
        var list_el = kui_ui::div(ui).w_full().p(10.0).flex_col().gap(4.0);
        for c in cands {
            list_el = list_el.child(
                kui_ui::div(ui).w_full().p(8.0).rounded(9.0).hover_bg(p.hover).flex_row().items_center().gap(10.0)
                    .child(render_tool_tile(ui, c.app, 30.0, p))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col()
                            .child(kui_ui::text_el(ui, c.name).text_size(13.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, c.description).text_size(12.0).text_color(p.muted).truncate())
                    )
                    .child(
                        kui_ui::div(ui).id_u64(kui_ui::eid_child(key(base, "connect"), c.id)).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Connect", "连接")).tab_index(0)
                            .h(28.0).px_pad(10.0).rounded(7.0).bg(p.card).border_1().border_color(p.line_strong).hover_bg(p.chip_hover).focus_ring(p.focus).cursor_pointer()
                            .flex_none().flex_row().items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Connect", "连接")).text_size(12.5).font_medium().text_color(p.ink))
                    )
            );
        }
        var dialog = kui_ui::div(ui).w_full().max_w(460.0)
            .mt(10.0 * (1.0 - pm_amt)).opacity(pm_amt).rounded(14.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg().overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).w_full().h(48.0).pl(16.0).pr(10.0).border_b_1().border_color(p.line)
                    .flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Connect a tool", "连接新工具")).text_size(14.0).font_medium().text_color(p.strong))
                    .child(
                        kui_ui::div(ui).id_u64(key(base, "picker-close")).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Close", "关闭")).tab_index(0)
                            .size(28.0).rounded(7.0).hover_bg(p.hover).cursor_pointer().flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 15.0, p.muted))
                    )
            )
            .child(list_el);
        if s.picker_open { dialog = dialog.id_u64(key(base, "picker-dialog")); }
        let scrim_alpha: f32 = (if p.dark { 0.50 } else { 0.16 }) * pm_amt;
        var scrim_el = kui_ui::div(ui).absolute().overlay().z_index(30).inset_0()
            .bg(kgpui::hsla(0.0, 0.0, 0.0, scrim_alpha)).p(20.0)
            .flex_row().items_center().justify_center()
            .child(dialog);
        if s.picker_open { scrim_el = scrim_el.id_u64(key(base, "picker-scrim")); }
        page = page.child(scrim_el);
    }

    page
}

fn render(s: AgentToolCallsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w, p);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    s.shell.has_work_area = false;
    s.shell.side_cards = false;
    let inset: f32 = if side_w == 0.0 { 16.0 } else { 10.0 };
    let cw = max(320.0, ui.viewport_w - side_w - inset);
    let page = s.render_page(ui, base, cw, p);

    let items: kui::ShellNavItem[7] = [
        kui::ShellNavItem { id: "orchestrations", label: kui::tr(ui, "Orchestrations", "编排"), icon: kui::ProIcon.GitBranch },
        kui::ShellNavItem { id: "runs", label: kui::tr(ui, "Runs", "运行记录"), icon: kui::ProIcon.Play, badge: "3" },
        kui::ShellNavItem { id: "agents", label: kui::tr(ui, "Agents", "智能体"), icon: kui::ProIcon.Users },
        kui::ShellNavItem { id: "traces", label: kui::tr(ui, "Traces", "调用追踪"), icon: kui::ProIcon.UsageChart },
        kui::ShellNavItem { id: "tools", label: kui::tr(ui, "Tools", "工具库"), icon: kui::ProIcon.Sliders },
        kui::ShellNavItem { id: "knowledge", label: kui::tr(ui, "Knowledge", "知识库"), icon: kui::ProIcon.PageDoc },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: "", start_idx: 0, count: 5 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Workspace", "工作区"), start_idx: 5, count: 2 },
    ];

    let dummy_panel = kui_ui::div(ui);
    let prev_nav = s.shell.active_nav;
    let ws: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Northwind" };
    let root = s.shell.app_shell_page(
        ui, page, true, shell_base, ws, "Alex Morgan", "alex@northwind.co",
        items, groups, dummy_panel.idx, 0.0,
    );
    let nav = s.shell.active_nav;
    if nav != prev_nav || ui.was_clicked(kui_ui::eid_index(shell_base, 100 + nav)) {
        let names: const u8[:][7] = ["Orchestrations", "Runs", "Agents", "Traces", "Tools", "Knowledge", "Settings"];
        if nav >= 0 && nav < names.len {
            s.emit(AgentToolCallsEventKind.Navigate, names[nav]);
        }
    }
    root
}

var previews: AgentToolCallsScreen[24] = [AgentToolCallsScreen {}; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let s .= previews[ui.preview_slot];
    if ui.begin_demo("agent-tool-calls:preview") {
        s = new("agent-tool-calls");
    }
    s.render(ui)
}
