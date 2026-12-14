// AgentToolCalls — Interactive agent tool-call topology (Org chart / Compact / Canvas),
// live invocation log table, and floating Agent/Tool/Call inspector inside AppShell.
// Faithful pure-K source-to-source port of KUI registry/src/components/agent_tool_calls.rs.

namespace kui_agent_tool_calls;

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
import primitives.brand_mark;
import components.pro_chrome;
import components.app_shell;

let SVG_WRENCH: const u8[:] = "<path d=\"M13 11L18 6\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M19 7L17 5L19.5 3.5L20.5 4.5L19 7Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M4.02513 8.97487C3.01416 7.96391 2.75095 6.48836 3.23548 5.23548L4.65748 6.65748H6.65748V4.65748L5.23548 3.23548C6.48836 2.75095 7.96391 3.01416 8.97487 4.02513C9.98621 5.03647 10.2493 6.51274 9.76398 7.76593L16.2341 14.236C17.4873 13.7507 18.9635 14.0138 19.9749 15.0251C20.9858 16.0361 21.2491 17.5116 20.7645 18.7645L19.3425 17.3425L17.3425 17.3425V19.3425L18.7645 20.7645C17.5116 21.2491 16.0361 20.9858 15.0251 19.9749C14.0145 18.9643 13.7511 17.4895 14.2349 16.2369L7.76312 9.76507C6.51053 10.2489 5.03571 9.98546 4.02513 8.97487Z\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M12.203 14.5L6.59897 20.1041C6.07115 20.6319 5.2154 20.6319 4.68758 20.1041L3.89586 19.3124C3.36805 18.7846 3.36805 17.9288 3.89586 17.401L9.49994 11.7969\" stroke=\"currentColor\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_CALLS_SWAP: const u8[:] = "<path d=\"M19 9H6.65856C5.65277 9 5.14987 9 5.02472 8.69134C4.89957 8.38268 5.25517 8.01942 5.96637 7.29289L8.21091 5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M5 15H17.3414C18.3472 15 18.8501 15 18.9753 15.3087C19.1004 15.6173 18.7448 15.9806 18.0336 16.7071L15.7891 19\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_CHECK_CIRCLE: const u8[:] = "<path d=\"M22 12C22 6.47715 17.5228 2 12 2C6.47715 2 2 6.47715 2 12C2 17.5228 6.47715 22 12 22C17.5228 22 22 17.5228 22 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M8 12.5L10.5 15L16 9\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
let SVG_STOP_SQUARE: const u8[:] = "<rect x=\"6\" y=\"6\" width=\"12\" height=\"12\" rx=\"2.5\" stroke=\"currentColor\" stroke-width=\"2.4\"></rect>";
let SVG_PAUSE_BARS: const u8[:] = "<path d=\"M4 7C4 5.58579 4 4.87868 4.43934 4.43934C4.87868 4 5.58579 4 7 4C8.41421 4 9.12132 4 9.56066 4.43934C10 4.87868 10 5.58579 10 7V17C10 18.4142 10 19.1213 9.56066 19.5607C9.12132 20 8.41421 20 7 20C5.58579 20 4.87868 20 4.43934 19.5607C4 19.1213 4 18.4142 4 17V7Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M14 7C14 5.58579 14 4.87868 14.4393 4.43934C14.8787 4 15.5858 4 17 4C18.4142 4 19.1213 4 19.5607 4.43934C20 4.87868 20 5.58579 20 7V17C20 18.4142 20 19.1213 19.5607 19.5607C19.1213 20 18.4142 20 17 20C15.5858 20 14.8787 20 14.4393 19.5607C14 19.1213 14 18.4142 14 17V7Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";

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

enum SelKind {
    None,
    Agent,
    Tool,
    Call,
}

fn mode_label(ui: kui_ui::Ui&, m: ToolAccessMode) -> const u8[:] {
    match m {
        Allowed => kui::tr(ui, "Allowed", "自动允许"),
        AskFirst => kui::tr(ui, "Ask first", "需先确认"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
    }
}

fn status_label(ui: kui_ui::Ui&, s: ToolCallStatus) -> const u8[:] {
    match s {
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待审批"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Rejected => kui::tr(ui, "Rejected", "已拒绝"),
    }
}

fn range_max_age(r: ToolCallsRange) -> i64 {
    match r {
        Today => 0,
        SevenDays => 7,
        ThirtyDays => 30,
    }
}

fn layout_label(ui: kui_ui::Ui&, l: ToolCallsLayout) -> const u8[:] {
    match l {
        Org => kui::tr(ui, "Org chart", "组织树视图"),
        Compact => kui::tr(ui, "Compact", "紧凑分栏"),
        Canvas => kui::tr(ui, "Canvas", "自由画布"),
    }
}

struct ToolParamSpec {
    name: const u8[:],
    kind: const u8[:],
    required: bool,
}

struct ConnectedTool {
    idx: i64,
    id: const u8[:],
    name: const u8[:],
    fn_name: const u8[:],
    app: const u8[:],
    source: const u8[:],
    description: const u8[:],
    default_mode: ToolAccessMode,
    param_count: i64,
    params: ToolParamSpec[3],
}

struct ToolCallRecord {
    idx: i64,
    id: const u8[:],
    tool_idx: i64,
    timestamp: const u8[:],
    age_days: i64,
    has_dur: bool,
    duration_ms: i64,
    status: ToolCallStatus,
    input_summary: const u8[:],
    input_json: const u8[:],
    output_json: const u8[:],
    has_err: bool,
    error_message: const u8[:],
    has_tokens: bool,
    tokens: i64,
    run_id: const u8[:],
}

fn tool_at(idx: i64) -> ConnectedTool {
    let ep = ToolParamSpec { name: "", kind: "", required: false };
    match idx {
        0 => ConnectedTool {
            idx: 0, id: "web", name: "Web", fn_name: "web.search", app: "Web",
            source: "Built-in · Browser",
            description: "Searches live web pages and upstream status dashboards with headless Chromium.",
            default_mode: ToolAccessMode.Allowed,
            param_count: 3,
            params: [
                ToolParamSpec { name: "query", kind: "string", required: false },
                ToolParamSpec { name: "url", kind: "string", required: false },
                ToolParamSpec { name: "timeout_ms", kind: "integer", required: false },
            ],
        },
        1 => ConnectedTool {
            idx: 1, id: "files", name: "Files", fn_name: "fs.read_write", app: "Files",
            source: "Workspace",
            description: "Reads runbooks and writes diagnostic CSV exports inside the workspace sandbox.",
            default_mode: ToolAccessMode.Allowed,
            param_count: 2,
            params: [
                ToolParamSpec { name: "path", kind: "string", required: true },
                ToolParamSpec { name: "encoding", kind: "string", required: false },
                ep,
            ],
        },
        2 => ConnectedTool {
            idx: 2, id: "notion", name: "Notion", fn_name: "notion.search", app: "Notion",
            source: "MCP · Notion",
            description: "Queries incident postmortems, issuer guides, and payment runbooks in Notion.",
            default_mode: ToolAccessMode.Allowed,
            param_count: 2,
            params: [
                ToolParamSpec { name: "query", kind: "string", required: true },
                ToolParamSpec { name: "top_k", kind: "integer", required: false },
                ep,
            ],
        },
        3 => ConnectedTool {
            idx: 3, id: "stripe", name: "Stripe", fn_name: "stripe.payment_intents.retrieve", app: "Stripe",
            source: "API · Stripe",
            description: "Inspects payment intents, decline codes, issuer metadata, and refund attempts.",
            default_mode: ToolAccessMode.Allowed,
            param_count: 2,
            params: [
                ToolParamSpec { name: "payment_id", kind: "string", required: true },
                ToolParamSpec { name: "expand", kind: "string[]", required: false },
                ep,
            ],
        },
        4 => ConnectedTool {
            idx: 4, id: "linear", name: "Linear", fn_name: "linear.issues.create", app: "Linear",
            source: "API · Linear",
            description: "Creates and updates prioritized engineering and support incident tickets.",
            default_mode: ToolAccessMode.Allowed,
            param_count: 3,
            params: [
                ToolParamSpec { name: "title", kind: "string", required: true },
                ToolParamSpec { name: "team", kind: "string", required: true },
                ToolParamSpec { name: "priority", kind: "enum", required: false },
            ],
        },
        5 => ConnectedTool {
            idx: 5, id: "slack", name: "Slack", fn_name: "slack.chat.postMessage", app: "Slack",
            source: "API · Slack",
            description: "Posts incident summaries and status alerts to shared workspace channels.",
            default_mode: ToolAccessMode.AskFirst,
            param_count: 2,
            params: [
                ToolParamSpec { name: "channel", kind: "string", required: true },
                ToolParamSpec { name: "text", kind: "string", required: true },
                ep,
            ],
        },
        6 => ConnectedTool {
            idx: 6, id: "gmail", name: "Gmail", fn_name: "gmail.messages.send", app: "Gmail",
            source: "API · Gmail",
            description: "Sends external customer and partner advisories when explicitly enabled.",
            default_mode: ToolAccessMode.Paused,
            param_count: 3,
            params: [
                ToolParamSpec { name: "to", kind: "string", required: true },
                ToolParamSpec { name: "subject", kind: "string", required: true },
                ToolParamSpec { name: "body", kind: "string", required: true },
            ],
        },
        7 => ConnectedTool {
            idx: 7, id: "github", name: "GitHub", fn_name: "github.pulls.list", app: "GitHub",
            source: "MCP · GitHub",
            description: "Checks recent payment-service deployments and open pull requests.",
            default_mode: ToolAccessMode.Allowed,
            param_count: 2,
            params: [
                ToolParamSpec { name: "repo", kind: "string", required: true },
                ToolParamSpec { name: "state", kind: "string", required: false },
                ep,
            ],
        },
        8 => ConnectedTool {
            idx: 8, id: "calendar", name: "Google Calendar", fn_name: "calendar.events.list", app: "Google Calendar",
            source: "API · Google",
            description: "Looks up the active on-call rotation and incident bridge schedule.",
            default_mode: ToolAccessMode.Allowed,
            param_count: 1,
            params: [ToolParamSpec { name: "calendar_id", kind: "string", required: true }, ep, ep],
        },
        9 => ConnectedTool {
            idx: 9, id: "postgres", name: "Postgres", fn_name: "db.readonly_query", app: "Postgres",
            source: "MCP · Warehouse",
            description: "Runs read-only SQL aggregations over checkout and settlement tables.",
            default_mode: ToolAccessMode.AskFirst,
            param_count: 2,
            params: [
                ToolParamSpec { name: "sql", kind: "string", required: true },
                ToolParamSpec { name: "limit", kind: "integer", required: false },
                ep,
            ],
        },
        _ => ConnectedTool {
            idx: 10, id: "drive", name: "Google Drive", fn_name: "drive.files.get", app: "Google Drive",
            source: "API · Google",
            description: "Reads shared finance settlement sheets and SLA attachments.",
            default_mode: ToolAccessMode.Allowed,
            param_count: 1,
            params: [ToolParamSpec { name: "file_id", kind: "string", required: true }, ep, ep],
        },
    }
}

// 17 canonical calls (indices 0..16) + optional retried call (index 17)
fn call_at(idx: i64, slack_resolution: i64, retry_src_idx: i64) -> ToolCallRecord {
    match idx {
        0 => ToolCallRecord {
            idx: 0, id: "call-15", tool_idx: 0, timestamp: "09:40:58", age_days: 0,
            has_dur: true, duration_ms: 3000, status: ToolCallStatus.Running,
            input_summary: "query=\"commerzbank card payments declined today\"",
            input_json: "{\n  \"query\": \"commerzbank card payments declined today\",\n  \"region\": \"DE\",\n  \"max_results\": 5\n}",
            output_json: "{\n  \"status\": \"streaming\",\n  \"fetched_sources\": 3\n}",
            has_err: false, error_message: "", has_tokens: false, tokens: 0, run_id: "run_8f3a2c",
        },
        1 => {
            if slack_resolution == 1 {
                ToolCallRecord {
                    idx: 1, id: "call-14", tool_idx: 5, timestamp: "09:40:22", age_days: 0,
                    has_dur: true, duration_ms: 340, status: ToolCallStatus.Done,
                    input_summary: "channel=\"#ops\"  text=\"Card payments from DE fail since 09:12 – 41 so far, almost all do_not_honor from one issuer. LIN-482 is open.\"",
                    input_json: "{\n  \"channel\": \"#ops\",\n  \"text\": \"Card payments from DE fail since 09:12 – 41 so far, almost all do_not_honor from one issuer. LIN-482 is open.\"\n}",
                    output_json: "{\n  \"ok\": true,\n  \"ts\": \"1763545222.0041\",\n  \"channel\": \"C04OPS\"\n}",
                    has_err: false, error_message: "", has_tokens: true, tokens: 190, run_id: "run_8f3a2c",
                }
            } else if slack_resolution == 2 {
                ToolCallRecord {
                    idx: 1, id: "call-14", tool_idx: 5, timestamp: "09:40:22", age_days: 0,
                    has_dur: false, duration_ms: 0, status: ToolCallStatus.Rejected,
                    input_summary: "channel=\"#ops\"  text=\"Card payments from DE fail since 09:12 – 41 so far, almost all do_not_honor from one issuer. LIN-482 is open.\"",
                    input_json: "{\n  \"channel\": \"#ops\",\n  \"text\": \"Card payments from DE fail since 09:12 – 41 so far, almost all do_not_honor from one issuer. LIN-482 is open.\"\n}",
                    output_json: "{\n  \"rejected_by\": \"Alex Morgan\",\n  \"status\": \"denied\"\n}",
                    has_err: false, error_message: "", has_tokens: false, tokens: 0, run_id: "run_8f3a2c",
                }
            } else {
                ToolCallRecord {
                    idx: 1, id: "call-14", tool_idx: 5, timestamp: "09:40:22", age_days: 0,
                    has_dur: false, duration_ms: 0, status: ToolCallStatus.Waiting,
                    input_summary: "channel=\"#ops\"  text=\"Card payments from DE fail since 09:12 – 41 so far, almost all do_not_honor from one issuer. LIN-482 is open.\"",
                    input_json: "{\n  \"channel\": \"#ops\",\n  \"text\": \"Card payments from DE fail since 09:12 – 41 so far, almost all do_not_honor from one issuer. LIN-482 is open.\"\n}",
                    output_json: "{\n  \"pending_approval\": true,\n  \"policy\": \"ask_first\"\n}",
                    has_err: false, error_message: "", has_tokens: false, tokens: 0, run_id: "run_8f3a2c",
                }
            }
        },
        2 => ToolCallRecord {
            idx: 2, id: "call-13", tool_idx: 1, timestamp: "09:40:08", age_days: 0,
            has_dur: true, duration_ms: 420, status: ToolCallStatus.Done,
            input_summary: "path=\"exports/failed-payments-2026-11-19.csv\"",
            input_json: "{\n  \"path\": \"exports/failed-payments-2026-11-19.csv\",\n  \"rows\": 41\n}",
            output_json: "{\n  \"written_bytes\": 6840,\n  \"sha256\": \"9c4b1e8a...41f0\"\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 2100, run_id: "run_8f3a2c",
        },
        3 => ToolCallRecord {
            idx: 3, id: "call-12", tool_idx: 4, timestamp: "09:39:50", age_days: 0,
            has_dur: true, duration_ms: 820, status: ToolCallStatus.Done,
            input_summary: "title=\"Card payments from DE failing since 09:12\"  team=\"Payments\"  priority=\"High\"",
            input_json: "{\n  \"title\": \"Card payments from DE failing since 09:12\",\n  \"team\": \"Payments\",\n  \"priority\": \"High\"\n}",
            output_json: "{\n  \"identifier\": \"LIN-482\",\n  \"url\": \"https://linear.app/northwind/issue/LIN-482\"\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 140, run_id: "run_8f3a2c",
        },
        4 => ToolCallRecord {
            idx: 4, id: "call-11", tool_idx: 3, timestamp: "09:39:20", age_days: 0,
            has_dur: true, duration_ms: 640, status: ToolCallStatus.Done,
            input_summary: "payment_id=\"pi_3QK8xL2eZvKYlo2C1\"",
            input_json: "{\n  \"payment_id\": \"pi_3QK8xL2eZvKYlo2C1\",\n  \"expand\": [\"latest_charge\"]\n}",
            output_json: "{\n  \"id\": \"pi_3QK8xL2eZvKYlo2C1\",\n  \"status\": \"requires_payment_method\",\n  \"decline_code\": \"do_not_honor\",\n  \"issuer_country\": \"DE\"\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 410, run_id: "run_8f3a2c",
        },
        5 => ToolCallRecord {
            idx: 5, id: "call-10", tool_idx: 3, timestamp: "09:38:55", age_days: 0,
            has_dur: true, duration_ms: 380, status: ToolCallStatus.Failed,
            input_summary: "payment_id=\"pi_3QK8xL2eZvKYl\"",
            input_json: "{\n  \"payment_id\": \"pi_3QK8xL2eZvKYl\"\n}",
            output_json: "{\n  \"error\": {\n    \"type\": \"invalid_request_error\",\n    \"code\": \"resource_missing\",\n    \"param\": \"intent\"\n  }\n}",
            has_err: true, error_message: "resource_missing: No such payment_intent: 'pi_3QK8xL2eZvKYl'",
            has_tokens: true, tokens: 60, run_id: "run_8f3a2c",
        },
        6 => ToolCallRecord {
            idx: 6, id: "call-09", tool_idx: 2, timestamp: "09:38:20", age_days: 0,
            has_dur: true, duration_ms: 920, status: ToolCallStatus.Done,
            input_summary: "query=\"card declined do_not_honor\"  top_k=3",
            input_json: "{\n  \"query\": \"card declined do_not_honor\",\n  \"top_k\": 3\n}",
            output_json: "{\n  \"matches\": [\n    { \"title\": \"Issuer Outage Playbook\", \"score\": 0.94 },\n    { \"title\": \"DE SEPA & Card Escalation\", \"score\": 0.87 }\n  ]\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 1200, run_id: "run_8f3a2c",
        },
        7 => ToolCallRecord {
            idx: 7, id: "call-08", tool_idx: 1, timestamp: "09:36:50", age_days: 0,
            has_dur: true, duration_ms: 180, status: ToolCallStatus.Done,
            input_summary: "path=\"runbooks/issuer-outage.md\"",
            input_json: "{\n  \"path\": \"runbooks/issuer-outage.md\"\n}",
            output_json: "{\n  \"content\": \"# Issuer Outage Runbook\\n1. Verify Stripe status...\",\n  \"lines\": 64\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 860, run_id: "run_8f3a2c",
        },
        8 => ToolCallRecord {
            idx: 8, id: "call-07", tool_idx: 0, timestamp: "09:36:00", age_days: 0,
            has_dur: true, duration_ms: 1900, status: ToolCallStatus.Done,
            input_summary: "url=\"https://status.stripe.com\"",
            input_json: "{\n  \"url\": \"https://status.stripe.com\"\n}",
            output_json: "{\n  \"http_status\": 200,\n  \"indicator\": \"none\",\n  \"summary\": \"All systems operational\"\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 940, run_id: "run_8f3a2c",
        },
        9 => ToolCallRecord {
            idx: 9, id: "call-06", tool_idx: 0, timestamp: "09:35:20", age_days: 0,
            has_dur: true, duration_ms: 2300, status: ToolCallStatus.Done,
            input_summary: "query=\"commerzbank card outage today\"",
            input_json: "{\n  \"query\": \"commerzbank card outage today\"\n}",
            output_json: "{\n  \"results\": 4,\n  \"top_domain\": \"allestoerungen.de\"\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 1800, run_id: "run_8f3a2c",
        },
        10 => ToolCallRecord {
            idx: 10, id: "call-05", tool_idx: 0, timestamp: "09:34:40", age_days: 0,
            has_dur: true, duration_ms: 15000, status: ToolCallStatus.Failed,
            input_summary: "url=\"https://www.commerzbank.de/status\"",
            input_json: "{\n  \"url\": \"https://www.commerzbank.de/status\",\n  \"timeout_ms\": 15000\n}",
            output_json: "{\n  \"error\": {\n    \"code\": \"ETIMEDOUT\",\n    \"timeout_ms\": 15000\n  }\n}",
            has_err: true, error_message: "ETIMEDOUT: upstream host did not respond within 15000ms",
            has_tokens: true, tokens: 0, run_id: "run_8f3a2c",
        },
        11 => ToolCallRecord {
            idx: 11, id: "call-04", tool_idx: 5, timestamp: "09:19:00", age_days: 0,
            has_dur: false, duration_ms: 0, status: ToolCallStatus.Rejected,
            input_summary: "channel=\"#general\"  text=\"Heads up: payments are down\"",
            input_json: "{\n  \"channel\": \"#general\",\n  \"text\": \"Heads up: payments are down\"\n}",
            output_json: "{\n  \"rejected_by\": \"Alex Morgan\",\n  \"reason\": \"Post to #ops instead of #general\"\n}",
            has_err: false, error_message: "", has_tokens: false, tokens: 0, run_id: "run_7d10e4",
        },
        12 => ToolCallRecord {
            idx: 12, id: "call-03", tool_idx: 4, timestamp: "08:53:00", age_days: 0,
            has_dur: true, duration_ms: 760, status: ToolCallStatus.Done,
            input_summary: "title=\"Refund for order 10482 failed twice\"  team=\"Support\"  priority=\"Medium\"",
            input_json: "{\n  \"title\": \"Refund for order 10482 failed twice\",\n  \"team\": \"Support\",\n  \"priority\": \"Medium\"\n}",
            output_json: "{\n  \"identifier\": \"SUP-194\",\n  \"status\": \"Triage\"\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 130, run_id: "run_7d10e4",
        },
        13 => ToolCallRecord {
            idx: 13, id: "call-02", tool_idx: 2, timestamp: "08:29:00", age_days: 0,
            has_dur: true, duration_ms: 880, status: ToolCallStatus.Done,
            input_summary: "query=\"refund failed insufficient funds\"  top_k=3",
            input_json: "{\n  \"query\": \"refund failed insufficient funds\",\n  \"top_k\": 3\n}",
            output_json: "{\n  \"matches\": [\n    { \"title\": \"Refund Retry Policy\", \"score\": 0.91 }\n  ]\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 980, run_id: "run_7d10e4",
        },
        14 => ToolCallRecord {
            idx: 14, id: "call-01", tool_idx: 3, timestamp: "08:11:00", age_days: 0,
            has_dur: true, duration_ms: 640, status: ToolCallStatus.Done,
            input_summary: "payment_id=\"re_3QK2bA2eZvKYlo2R7\"",
            input_json: "{\n  \"payment_id\": \"re_3QK2bA2eZvKYlo2R7\"\n}",
            output_json: "{\n  \"id\": \"re_3QK2bA2eZvKYlo2R7\",\n  \"status\": \"succeeded\",\n  \"amount\": 4900\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 310, run_id: "run_7d10e4",
        },
        15 => ToolCallRecord {
            idx: 15, id: "call-hist-2", tool_idx: 3, timestamp: "Nov 17 · 18:14", age_days: 2,
            has_dur: true, duration_ms: 510, status: ToolCallStatus.Done,
            input_summary: "payment_id=\"pi_3QJ1mP2eZvKYlo9A4\"",
            input_json: "{\n  \"payment_id\": \"pi_3QJ1mP2eZvKYlo9A4\"\n}",
            output_json: "{\n  \"id\": \"pi_3QJ1mP2eZvKYlo9A4\",\n  \"status\": \"succeeded\"\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 390, run_id: "run_5a91c0",
        },
        16 => ToolCallRecord {
            idx: 16, id: "call-hist-1", tool_idx: 2, timestamp: "Nov 04 · 14:05", age_days: 15,
            has_dur: true, duration_ms: 840, status: ToolCallStatus.Done,
            input_summary: "query=\"chargeback dispute evidence\"  top_k=5",
            input_json: "{\n  \"query\": \"chargeback dispute evidence\",\n  \"top_k\": 5\n}",
            output_json: "{\n  \"matches\": 5,\n  \"top_doc\": \"Dispute SLA Checklist\"\n}",
            has_err: false, error_message: "", has_tokens: true, tokens: 1450, run_id: "run_2b04d8",
        },
        _ => {
            if retry_src_idx == 10 {
                ToolCallRecord {
                    idx: 17, id: "call-retry-1", tool_idx: 0, timestamp: "09:41:12", age_days: 0,
                    has_dur: true, duration_ms: 410, status: ToolCallStatus.Done,
                    input_summary: "url=\"https://www.commerzbank.de/status\"",
                    input_json: "{\n  \"url\": \"https://www.commerzbank.de/status\",\n  \"timeout_ms\": 15000\n}",
                    output_json: "{\n  \"ok\": true,\n  \"retried_from\": \"call-05\",\n  \"http_status\": 200\n}",
                    has_err: false, error_message: "", has_tokens: true, tokens: 320, run_id: "run_8f3a2c",
                }
            } else {
                ToolCallRecord {
                    idx: 17, id: "call-retry-1", tool_idx: 3, timestamp: "09:41:12", age_days: 0,
                    has_dur: true, duration_ms: 410, status: ToolCallStatus.Done,
                    input_summary: "payment_id=\"pi_3QK8xL2eZvKYl\"",
                    input_json: "{\n  \"payment_id\": \"pi_3QK8xL2eZvKYl\"\n}",
                    output_json: "{\n  \"ok\": true,\n  \"retried_from\": \"call-10\",\n  \"http_status\": 200\n}",
                    has_err: false, error_message: "", has_tokens: true, tokens: 320, run_id: "run_8f3a2c",
                }
            }
        }
    }
}

fn fmt_dur_ms(ms: i64) -> u8[>..] {
    if ms >= 10000 {
        let s = (ms + 500) / 1000;
        return str(s, "s");
    }
    if ms >= 1000 {
        let tenths = (ms + 50) / 100;
        return str(tenths / 10, ".", tenths % 10, "s");
    }
    str(ms, "ms")
}

fn fmt_tokens(tok: i64) -> u8[>..] {
    if tok >= 1000 {
        let tenths = (tok + 50) / 100;
        return str(tenths / 10, ".", tenths % 10, "K");
    }
    str(tok)
}

fn render_tool_tile(ui: kui_ui::Ui&, tool_idx: i64, app: const u8[:], side: f32, p: kui::ProPalette) -> kui_ui::El {
    let rad = max(5.0, min(8.0, side * 0.27));
    let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { p.line };
    if tool_idx == 0 {
        // Web browser globe mark
        return kui_ui::div(ui)
            .size(side)
            .flex_none()
            .rounded(rad)
            .bg(p.logo_tile)
            .border_1()
            .border_color(bdr)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Globe, max(12.0, side * 0.56), p.blue));
    }
    if tool_idx == 1 {
        // Workspace Files folder mark
        return kui_ui::div(ui)
            .size(side)
            .flex_none()
            .rounded(rad)
            .bg(p.logo_tile)
            .border_1()
            .border_color(bdr)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Folder, max(12.0, side * 0.56), p.blue));
    }
    if tool_idx == 8 {
        return kui_ui::div(ui)
            .size(side)
            .flex_none()
            .rounded(rad)
            .bg(p.logo_tile)
            .border_1()
            .border_color(bdr)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Calendar, max(12.0, side * 0.56), p.blue));
    }
    kui::pro_app_tile(ui, app, side)
}

fn render_spinner_arc(ui: kui_ui::Ui&, side: f32, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = side * 0.5;
    let cy = side * 0.5;
    let stroke = max(1.5, min(2.2, side * 0.16));
    let r = (side - stroke) * 0.5;
    if r > 1.0 {
        pb.add_circle(cx, cy, r, 20);
        pb.stroke_into(dl, stroke, color.opacity(0.22), true);
        pb.reset();
        pb.add_arc(cx, cy, r, -1.2, 0.7, 12);
        pb.stroke_into(dl, stroke, color, true);
    }
    kui_ui::div(ui).size(side).flex_none().child(kui_ui::canvas_el(ui, side, side, dl.vertices))
}

fn render_status_chip(ui: kui_ui::Ui&, st_val: ToolCallStatus, compact_sq: bool, p: kui::ProPalette) -> kui_ui::El {
    let bg = match st_val {
        Running => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        Rejected => p.chip,
    };
    let fg = match st_val {
        Running => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        Rejected => p.muted,
    };
    let gs: f32 = if compact_sq { 10.0 } else { 11.0 };
    let glyph = match st_val {
        Running => render_spinner_arc(ui, gs, fg),
        Waiting => kui::pro_icon(ui, kui::ProIcon.Clock, gs, fg),
        Done => kui::pro_icon(ui, kui::ProIcon.Check, gs, fg),
        Failed => kui::pro_icon(ui, kui::ProIcon.AlertTriangle, gs, fg),
        Rejected => kui::pro_icon(ui, kui::ProIcon.Close, gs, fg),
    };
    if compact_sq {
        return kui_ui::div(ui)
            .size(16.0)
            .flex_none()
            .rounded(4.0)
            .bg(bg)
            .flex_row()
            .items_center()
            .justify_center()
            .child(glyph);
    }
    kui_ui::div(ui)
        .h(20.0)
        .pl(5.0)
        .pr(6.0)
        .flex_none()
        .rounded(5.0)
        .bg(bg)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(glyph)
        .child(kui_ui::text_el(ui, status_label(ui, st_val)).text_size(11.0).font_medium().text_color(fg).whitespace_nowrap())
}

fn render_paused_chip(ui: kui_ui::Ui&, compact_sq: bool, p: kui::ProPalette) -> kui_ui::El {
    if compact_sq {
        return kui_ui::div(ui)
            .size(16.0)
            .flex_none()
            .rounded(4.0)
            .bg(p.chip)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_svg(ui, SVG_STOP_SQUARE, 10.0, 24.0, p.muted));
    }
    kui_ui::div(ui)
        .h(20.0)
        .pl(5.0)
        .pr(6.0)
        .flex_none()
        .rounded(5.0)
        .bg(p.chip)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_svg(ui, SVG_STOP_SQUARE, 11.0, 24.0, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Paused", "已暂停")).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap())
}

struct State {
    id_str: const u8[:],
    range: ToolCallsRange = ToolCallsRange.Today,
    layout: ToolCallsLayout = ToolCallsLayout.Org,
    paused: bool = false,
    log_failed_only: bool = false,
    tool_filter: i64 = -1, // -1 = None, 0..10 = tool_idx
    sel_kind: SelKind = SelKind.None,
    sel_idx: i64 = 0, // tool_idx or call_idx
    tool_panel_calls_tab: bool = false,
    confirm_disconnect: bool = false,
    headers_open: bool = false,
    copied_slot: i64 = 0, // 0=none, 1=input, 2=output
    agent_menu_open: bool = false,
    picker_open: bool = false,
    run_folded: bool = false,
    zoom_pct: i64 = 100, // 60..140
    connected_mask: i64 = 0x7F, // bits 0..6 connected by default (7 tools)
    mode_overrides: i64 = 0, // 2 bits per tool (0..10): 0=default, 1=Allowed, 2=AskFirst, 3=Paused
    slack_resolution: i64 = 0, // 0=waiting, 1=approved, 2=rejected
    retry_src_idx: i64 = -1, // -1=no retry yet, else 5 or 10
    active_nav: i64 = 2, // Agents
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "agent-tool-calls") -> State {
    State {
        id_str: id,
        range: ToolCallsRange.Today,
        layout: ToolCallsLayout.Org,
        paused: false,
        log_failed_only: false,
        tool_filter: -1,
        sel_kind: SelKind.None,
        sel_idx: 0,
        tool_panel_calls_tab: false,
        confirm_disconnect: false,
        headers_open: false,
        copied_slot: 0,
        agent_menu_open: false,
        picker_open: false,
        run_folded: false,
        zoom_pct: 100,
        connected_mask: 0x7F,
        mode_overrides: 0,
        slack_resolution: 0,
        retry_src_idx: -1,
        active_nav: 2,
        sidebar_open: true,
    }
}

fn effective_tool_mode(st: State, tidx: i64) -> ToolAccessMode {
    let ov = (st.mode_overrides >> (tidx * 2)) & 3;
    if ov == 1 { return ToolAccessMode.Allowed; }
    if ov == 2 { return ToolAccessMode.AskFirst; }
    if ov == 3 { return ToolAccessMode.Paused; }
    tool_at(tidx).default_mode
}

fn set_tool_mode(st: State&, tidx: i64, m: ToolAccessMode) {
    let code: i64 = match m { Allowed => 1, AskFirst => 2, Paused => 3 };
    let mask = ~(3 << (tidx * 2));
    st.mode_overrides = (st.mode_overrides & mask) | (code << (tidx * 2));
}

fn total_call_slots(st: State) -> i64 {
    if st.retry_src_idx >= 0 { 18 } else { 17 }
}

// Return actual call index in reverse chronological display order (retried call appears first)
fn ordered_call_idx(st: State, pos: i64) -> i64 {
    if st.retry_src_idx >= 0 {
        if pos == 0 { return 17; }
        return pos - 1;
    }
    pos
}

struct Metrics {
    total: i64,
    failed: i64,
    waiting: i64,
    running: i64,
    success_pct: i64,
    has_avg: bool,
    avg_ms: i64,
    total_tokens: i64,
}

fn compute_metrics(st: State, filter_tool: i64) -> Metrics {
    let max_age = range_max_age(st.range);
    let n = total_call_slots(st);
    var tot: i64 = 0;
    var fail: i64 = 0;
    var wait: i64 = 0;
    var run: i64 = 0;
    var dur_sum: i64 = 0;
    var dur_cnt: i64 = 0;
    var tok_sum: i64 = 0;

    for pos in 0..n {
        let c = call_at(ordered_call_idx(st, pos), st.slack_resolution, st.retry_src_idx);
        if c.age_days > max_age { continue; }
        if filter_tool >= 0 && c.tool_idx != filter_tool { continue; }
        tot += 1;
        match c.status {
            Failed => { fail += 1; },
            Waiting => { wait += 1; },
            Running => { run += 1; },
            _ => {},
        }
        let is_run = match c.status { Running => true, _ => false };
        if !is_run && c.has_dur {
            dur_sum += c.duration_ms;
            dur_cnt += 1;
        }
        if c.has_tokens {
            tok_sum += c.tokens;
        }
    }
    let spct: i64 = if tot <= 0 { 0 } else { ((tot - fail) * 100 + tot / 2) / tot };
    Metrics {
        total: tot,
        failed: fail,
        waiting: wait,
        running: run,
        success_pct: spct,
        has_avg: dur_cnt > 0,
        avg_ms: if dur_cnt > 0 { dur_sum / dur_cnt } else { 0 },
        total_tokens: tok_sum,
    }
}

fn render_stats_quad(
    ui: kui_ui::Ui&,
    l0: const u8[:], v0: const u8[:],
    l1: const u8[:], v1: const u8[:],
    l2: const u8[:], v2: const u8[:],
    l3: const u8[:], v3: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .rounded(8.0)
        .border_1()
        .border_color(p.line_strong)
        .flex_col()
        .child(
            kui_ui::div(ui).flex_row().border_b_1().border_color(p.line)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().px_pad(12.0).py_pad(9.0).border_r_1().border_color(p.line).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, l0).text_size(10.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, v0).text_size(15.0).font_medium().text_color(p.ink).truncate()),
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().px_pad(12.0).py_pad(9.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, l1).text_size(10.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, v1).text_size(15.0).font_medium().text_color(p.ink).truncate()),
                ),
        )
        .child(
            kui_ui::div(ui).flex_row()
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().px_pad(12.0).py_pad(9.0).border_r_1().border_color(p.line).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, l2).text_size(10.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, v2).text_size(15.0).font_medium().text_color(p.ink).truncate()),
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().px_pad(12.0).py_pad(9.0).flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, l3).text_size(10.0).font_medium().text_color(p.muted))
                        .child(kui_ui::text_el(ui, v3).text_size(15.0).font_medium().text_color(p.ink).truncate()),
                ),
        )
}

fn draw_ortho_link(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, ax: f32, ay: f32, bus_y: f32, tx: f32, ty: f32, width: f32, color: kgpui::Hsla) {
    let dx = tx - ax;
    pb.reset();
    pb.move_to(kui_ui::point(ax, ay));
    if abs(dx) < 1.5 {
        pb.line_to(kui_ui::point(tx, ty));
        pb.stroke_into(dl, width, color, true);
        return;
    }
    let sign: f32 = if dx > 0.0 { 1.0 } else { -1.0 };
    let r = min(7.0, min(abs(bus_y - ay) * 0.45, min(abs(ty - bus_y) * 0.45, abs(dx) * 0.45)));
    pb.line_to(kui_ui::point(ax, bus_y - r));
    pb.quad_to(kui_ui::point(ax, bus_y), kui_ui::point(ax + sign * r, bus_y));
    pb.line_to(kui_ui::point(tx - sign * r, bus_y));
    pb.quad_to(kui_ui::point(tx, bus_y), kui_ui::point(tx, bus_y + r));
    pb.line_to(kui_ui::point(tx, ty));
    pb.stroke_into(dl, width, color, true);
}

fn draw_horiz_link(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, ax: f32, ay: f32, bus_x: f32, tx: f32, ty: f32, width: f32, color: kgpui::Hsla) {
    pb.reset();
    pb.move_to(kui_ui::point(ax, ay));
    if abs(ty - ay) < 1.5 {
        pb.line_to(kui_ui::point(tx, ty));
    } else {
        pb.line_to(kui_ui::point(bus_x, ay));
        pb.line_to(kui_ui::point(bus_x, ty));
        pb.line_to(kui_ui::point(tx, ty));
    }
    pb.stroke_into(dl, width, color, true);
}

fn render_inspector_panel(st: State&, ui: kui_ui::Ui&, base: u64, panel_w: f32, p: kui::ProPalette) -> kui_ui::El {
    let close_btn, close_hit = kui::pro_icon_btn(ui, str(st.id_str, "-insp-close"), kui::ProIcon.Close, kui::tr(ui, "Close inspector", "关闭检查器"), 28.0, false);
    if close_hit {
        st.sel_kind = SelKind.None;
        st.confirm_disconnect = false;
    }

    // Compute max tool volume for relative spring bars
    var max_vol: i64 = 1;
    for ti in 0..11 {
        if ((st.connected_mask >> ti) & 1) != 0 {
            let tm = compute_metrics(st, ti);
            if tm.total > max_vol { max_vol = tm.total; }
        }
    }

    let is_agent = match st.sel_kind { Agent => true, _ => false };
    let is_tool = match st.sel_kind { Tool => true, _ => false };

    var content = kui_ui::div(ui).size_full().flex_col();

    if is_agent {
        let metrics = compute_metrics(st, -1);
        let c_tot: u8[>..] = str(metrics.total);
        let c_succ: u8[>..] = str(metrics.success_pct, "%");
        let c_avg: u8[>..] = if metrics.has_avg { fmt_dur_ms(metrics.avg_ms) } else { str("–") };
        let c_tok: u8[>..] = fmt_tokens(metrics.total_tokens);

        var conn_cnt: i64 = 0;
        for ti in 0..11 {
            if ((st.connected_mask >> ti) & 1) != 0 { conn_cnt += 1; }
        }
        let tools_hdr: u8[>..] = str(kui::tr(ui, "TOOLS", "已连接工具"), " · ", conn_cnt);
        let add_b, add_h = kui::pro_btn_icon(ui, str(st.id_str, "-ag-add"), kui::ProIcon.Plus, kui::tr(ui, "Connect tool", "连接工具"), kui::ProBtnStyle.Ghost, 24.0);
        if add_h { st.picker_open = true; }

        var tlist = kui_ui::div(ui).flex_col().gap(4.0)
            .child(
                kui_ui::div(ui).flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, tools_hdr).text_size(10.0).font_medium().text_color(p.muted))
                    .child(add_b),
            );

        for ti in 0..11 {
            if ((st.connected_mask >> ti) & 1) != 0 {
                let t = tool_at(ti);
                let tm = compute_metrics(st, ti);
                let eff_m = effective_tool_mode(st, ti);
                let is_p = match eff_m { Paused => true, _ => false };
                let ratio = kui_ui::clamp01((tm.total as f32) / max_vol);
                let row_id = kui_ui::eid_index(base, 700 + ti);
                if ui.was_clicked(row_id) {
                    st.sel_kind = SelKind.Tool;
                    st.sel_idx = ti;
                    st.tool_panel_calls_tab = false;
                }
                tlist = tlist.child(
                    kui_ui::div(ui)
                        .id_u64(row_id)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .h(32.0)
                        .px_pad(6.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .gap(9.0)
                        .cursor_pointer()
                        .child(render_tool_tile(ui, ti, t.app, 20.0, p))
                        .child(kui_ui::text_el(ui, t.name).flex_1().min_w_0().truncate().text_size(13.0).text_color(p.ink))
                        .child(kui_ui::div(ui).w(42.0).flex_none().child(kui::pro_spring_bar(ui, ratio, if is_p { p.muted } else { p.blue }, 4.0)))
                        .child(kui_ui::text_el(ui, mode_label(ui, eff_m)).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap()),
                );
            }
        }

        var body = kui_ui::div(ui)
            .p(14.0)
            .flex_col()
            .gap(16.0)
            .child(kui_ui::text_el(ui, "Monitors payment failure spikes, checks issuer status pages and runbooks, opens Linear incidents, and drafts #ops updates.").text_size(13.0).line_height(20.0).text_color(p.ink));

        if st.slack_resolution == 0 {
            let rej_b, rej_h = kui::pro_btn(ui, str(st.id_str, "-ag-rej"), kui::tr(ui, "Reject", "拒绝"), kui::ProBtnStyle.Secondary, 26.0);
            let app_b, app_h = kui::pro_btn_icon(ui, str(st.id_str, "-ag-app"), kui::ProIcon.Check, kui::tr(ui, "Approve", "批准"), kui::ProBtnStyle.Primary, 26.0);
            if rej_h { st.slack_resolution = 2; }
            if app_h { st.slack_resolution = 1; }
            let wc = call_at(1, 0, -1);
            body = body.child(
                kui_ui::div(ui).p(11.0).rounded(8.0).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.28)).flex_col().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Clock, 13.0, p.amber_ink))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Waiting for your approval", "等待你的审批")).text_size(12.5).font_medium().text_color(p.amber_ink)),
                    )
                    .child(kui_ui::text_el(ui, wc.input_summary).font_mono().text_size(11.5).line_height(17.0).text_color(p.ink))
                    .child(kui_ui::div(ui).flex_row().justify_end().gap(6.0).child(rej_b).child(app_b)),
            );
        }

        body = body
            .child(render_stats_quad(
                ui,
                kui::tr(ui, "CALLS", "调用数"), c_tot,
                kui::tr(ui, "SUCCEEDED", "成功率"), c_succ,
                kui::tr(ui, "AVG TIME", "平均耗时"), c_avg,
                kui::tr(ui, "TOKENS", "词元"), c_tok,
                p,
            ))
            .child(tlist);

        content = content
            .child(
                kui_ui::div(ui).h(56.0).pl(12.0).pr(8.0).border_b_1().border_color(p.line).flex_none().flex_row().items_center().gap(10.0)
                    .child(kui::pro_agent_avatar(ui, "ops-agent", 30.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col()
                            .child(kui_ui::text_el(ui, "Ops agent").text_size(13.0).font_medium().text_color(p.strong).truncate())
                            .child(kui_ui::text_el(ui, "Sonnet 5.5 · Claude").text_size(12.0).text_color(p.muted).truncate()),
                    )
                    .child(close_btn),
            )
            .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(body));
    } else if is_tool {
        let tidx = st.sel_idx;
        let t = tool_at(tidx);
        let eff_m = effective_tool_mode(st, tidx);
        let tm = compute_metrics(st, tidx);
        let sub_hdr: u8[>..] = str(t.source, " · ", t.fn_name);
        let calls_cnt_s: u8[>..] = str(tm.total);

        let ov_id = kui_ui::eid_index(base, 730);
        let cl_id = kui_ui::eid_index(base, 731);
        if ui.was_clicked(ov_id) { st.tool_panel_calls_tab = false; }
        if ui.was_clicked(cl_id) { st.tool_panel_calls_tab = true; }
        let ov_act = !st.tool_panel_calls_tab;

        var body = kui_ui::div(ui).p(14.0).flex_col().gap(16.0);
        if ov_act {
            body = body.child(kui_ui::text_el(ui, t.description).text_size(13.0).line_height(20.0).text_color(p.ink));

            if tidx == 5 && st.slack_resolution == 0 {
                let r_b, r_h = kui::pro_btn(ui, str(st.id_str, "-t-rej"), kui::tr(ui, "Reject", "拒绝"), kui::ProBtnStyle.Secondary, 26.0);
                let a_b, a_h = kui::pro_btn_icon(ui, str(st.id_str, "-t-app"), kui::ProIcon.Check, kui::tr(ui, "Approve", "批准"), kui::ProBtnStyle.Primary, 26.0);
                if r_h { st.slack_resolution = 2; }
                if a_h { st.slack_resolution = 1; }
                let wc = call_at(1, 0, -1);
                body = body.child(
                    kui_ui::div(ui).p(11.0).rounded(8.0).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.28)).flex_col().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Pending invocation requires approval", "有待审批的调用请求")).text_size(12.5).font_medium().text_color(p.amber_ink))
                        .child(kui_ui::text_el(ui, wc.input_summary).font_mono().text_size(11.5).text_color(p.ink))
                        .child(kui_ui::div(ui).flex_row().justify_end().gap(6.0).child(r_b).child(a_b)),
                );
            }

            // ACCESS 3-way mode switch
            let modes: ToolAccessMode[3] = [ToolAccessMode.Allowed, ToolAccessMode.AskFirst, ToolAccessMode.Paused];
            var mrow = kui_ui::div(ui).p(2.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line).flex_row().gap(2.0);
            for mi in 0..3 {
                let mid = kui_ui::eid_index(base, 735 + mi);
                let chk = match eff_m { Allowed => mi == 0, AskFirst => mi == 1, Paused => mi == 2 };
                if ui.was_clicked(mid) { set_tool_mode(st, tidx, modes[mi]); }
                var mlbl = kui_ui::text_el(ui, mode_label(ui, modes[mi])).text_size(12.0).text_color(if chk { p.ink } else { p.muted }).whitespace_nowrap();
                if chk { mlbl = mlbl.font_medium(); }
                var mcell = kui_ui::div(ui)
                    .id_u64(mid)
                    .role(kgpui::Role.RadioButton)
                    .tab_index(0)
                    .flex_1()
                    .h(26.0)
                    .rounded(6.0)
                    .bg(if chk { p.card } else { kgpui::transparent_black() })
                    .hover_bg(if chk { p.card } else { p.hover })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .child(mlbl);
                if chk { mcell = mcell.border_1().border_color(p.line); }
                mrow = mrow.child(mcell);
            }
            let mode_desc = match eff_m {
                Allowed => kui::tr(ui, "Runs automatically whenever the agent calls this function.", "智能体发起调用时自动执行，无需人工干预。"),
                AskFirst => kui::tr(ui, "Pauses before every call so you can review arguments.", "每次调用前暂停，待你审阅参数后再执行。"),
                Paused => kui::tr(ui, "Temporarily blocked; the agent cannot call this tool.", "已暂时禁用，智能体不会调用该工具。"),
            };
            body = body.child(
                kui_ui::div(ui).flex_col().gap(6.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "ACCESS", "调用权限")).text_size(10.0).font_medium().text_color(p.muted))
                    .child(mrow)
                    .child(kui_ui::text_el(ui, mode_desc).text_size(12.0).text_color(p.muted)),
            );

            // PARAMETERS schema
            var pbox = kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "PARAMETERS", "接口参数")).text_size(10.0).font_medium().text_color(p.muted));
            for pi in 0..t.param_count {
                let prm = t.params[pi];
                var prow = kui_ui::div(ui).h(28.0).flex_row().items_center().gap(8.0)
                    .child(kui_ui::text_el(ui, prm.name).font_mono().text_size(12.0).text_color(p.ink))
                    .child(kui_ui::text_el(ui, prm.kind).text_size(12.0).text_color(p.muted))
                    .child(kui_ui::div(ui).flex_1())
                    .child(kui_ui::text_el(ui, if prm.required { kui::tr(ui, "required", "必填") } else { kui::tr(ui, "optional", "可选") }).text_size(11.0).text_color(p.faint));
                if pi + 1 < t.param_count { prow = prow.border_b_1().border_color(p.line_soft); }
                pbox = pbox.child(prow);
            }
            body = body.child(pbox);

            let t_tot_s: u8[>..] = str(tm.total);
            let t_avg_s: u8[>..] = if tm.has_avg { fmt_dur_ms(tm.avg_ms) } else { str("–") };
            let t_fail_s: u8[>..] = str(tm.failed);
            let t_tok_s: u8[>..] = fmt_tokens(tm.total_tokens);
            body = body.child(render_stats_quad(
                ui,
                kui::tr(ui, "CALLS", "调用数"), t_tot_s,
                kui::tr(ui, "AVG TIME", "平均耗时"), t_avg_s,
                kui::tr(ui, "FAILED", "失败数"), t_fail_s,
                kui::tr(ui, "TOKENS", "词元"), t_tok_s,
                p,
            ));

            let vol_share = kui_ui::clamp01((tm.total as f32) / max_vol);
            let vol_pct_s: u8[>..] = str((vol_share * 100.0) as i64, "%");
            let lat_ratio = kui_ui::clamp01(tm.avg_ms / 3000.0);
            body = body.child(
                kui_ui::div(ui).flex_col().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_col().gap(4.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().justify_between()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Volume vs peak tool", "相对最高频工具占比")).text_size(11.0).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, vol_pct_s).text_size(11.0).text_color(p.faint)),
                            )
                            .child(kui::pro_spring_bar(ui, vol_share, p.blue, 5.0)),
                    )
                    .child(
                        kui_ui::div(ui).flex_col().gap(4.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().justify_between()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Mean latency", "平均响应延迟")).text_size(11.0).text_color(p.muted))
                                    .child(kui_ui::text_el(ui, t_avg_s).text_size(11.0).text_color(p.faint)),
                            )
                            .child(kui::pro_spring_bar(ui, lat_ratio, if tm.avg_ms > 1500 { p.amber } else { p.teal }, 5.0)),
                    ),
            );

            let filt_b, filt_h = kui::pro_btn_icon(ui, str(st.id_str, "-t-filt"), kui::ProIcon.Filter, kui::tr(ui, "Filter table to this tool", "在下方表格中仅看该工具"), kui::ProBtnStyle.Ghost, 28.0);
            if filt_h {
                st.tool_filter = tidx;
                st.run_folded = false;
            }
            body = body.child(filt_b);
        } else {
            let max_age = range_max_age(st.range);
            let n = total_call_slots(st);
            var matched: i64 = 0;
            for pos in 0..n {
                let cidx = ordered_call_idx(st, pos);
                let c = call_at(cidx, st.slack_resolution, st.retry_src_idx);
                if c.age_days > max_age || c.tool_idx != tidx { continue; }
                matched += 1;
                let rid = kui_ui::eid_index(base, 760 + cidx);
                if ui.was_clicked(rid) {
                    st.sel_kind = SelKind.Call;
                    st.sel_idx = cidx;
                    st.copied_slot = 0;
                }
                body = body.child(
                    kui_ui::div(ui)
                        .id_u64(rid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .h(34.0)
                        .px_pad(6.0)
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .cursor_pointer()
                        .child(render_status_chip(ui, c.status, true, p))
                        .child(kui_ui::text_el(ui, c.input_summary).flex_1().min_w_0().font_mono().text_size(11.5).text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, c.timestamp).flex_none().text_size(11.5).text_color(p.muted).whitespace_nowrap()),
                );
            }
            if matched == 0 {
                body = body.child(kui_ui::text_el(ui, kui::tr(ui, "No calls recorded in this range.", "当前时间范围内暂无调用。")).py_pad(20.0).text_size(13.0).text_color(p.muted));
            }
        }

        // Disconnect footer
        var disc_foot = kui_ui::div(ui).px_pad(14.0).py_pad(10.0).border_t_1().border_color(p.line).flex_none();
        if st.confirm_disconnect {
            let ask_s: u8[>..] = str(kui::tr(ui, "Disconnect", "确认断开"), " ", t.name, "?");
            let c_b, c_h = kui::pro_btn(ui, str(st.id_str, "-disc-no"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Secondary, 26.0);
            let d_b, d_h = kui::pro_btn(ui, str(st.id_str, "-disc-yes"), kui::tr(ui, "Disconnect", "断开连接"), kui::ProBtnStyle.Danger, 26.0);
            if c_h { st.confirm_disconnect = false; }
            if d_h {
                st.connected_mask = st.connected_mask & (~(1 << tidx));
                st.confirm_disconnect = false;
                st.sel_kind = SelKind.None;
            }
            disc_foot = disc_foot.child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, ask_s).text_size(12.5).text_color(p.ink))
                    .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(c_b).child(d_b)),
            );
        } else {
            let dlbl: u8[>..] = str(kui::tr(ui, "Disconnect", "断开连接"), " ", t.name);
            let a_b, a_h = kui::pro_btn_icon(ui, str(st.id_str, "-disc-ask"), kui::ProIcon.Trash, dlbl, kui::ProBtnStyle.Danger, 26.0);
            if a_h { st.confirm_disconnect = true; }
            disc_foot = disc_foot.child(a_b);
        }

        content = content
            .child(
                kui_ui::div(ui).h(56.0).pl(12.0).pr(8.0).flex_none().flex_row().items_center().gap(10.0)
                    .child(render_tool_tile(ui, tidx, t.app, 30.0, p))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col()
                            .child(kui_ui::text_el(ui, t.name).text_size(13.0).font_medium().text_color(p.strong).truncate())
                            .child(kui_ui::text_el(ui, sub_hdr).text_size(12.0).text_color(p.muted).truncate()),
                    )
                    .child(close_btn),
            )
            .child(
                kui_ui::div(ui).px_pad(10.0).pb(8.0).border_b_1().border_color(p.line).flex_none().flex_row().items_center().gap(3.0)
                    .child(
                        kui_ui::div(ui).id_u64(ov_id).role(kgpui::Role.Tab).tab_index(0).h(28.0).px_pad(9.0).rounded(6.0)
                            .bg(if ov_act { p.chip } else { kgpui::transparent_black() }).hover_bg(if ov_act { p.chip } else { p.hover })
                            .flex_row().items_center().cursor_pointer()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Overview", "概览")).text_size(13.0).text_color(if ov_act { p.ink } else { p.muted })),
                    )
                    .child(
                        kui_ui::div(ui).id_u64(cl_id).role(kgpui::Role.Tab).tab_index(0).h(28.0).px_pad(9.0).rounded(6.0)
                            .bg(if !ov_act { p.chip } else { kgpui::transparent_black() }).hover_bg(if !ov_act { p.chip } else { p.hover })
                            .flex_row().items_center().gap(5.0).cursor_pointer()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Calls", "调用记录")).text_size(13.0).text_color(if !ov_act { p.ink } else { p.muted }))
                            .child(kui_ui::text_el(ui, calls_cnt_s).text_size(12.0).text_color(p.faint)),
                    ),
            )
            .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(body))
            .child(disc_foot);
    } else {
        // Call inspector
        let cidx = st.sel_idx;
        let c = call_at(cidx, st.slack_resolution, st.retry_src_idx);
        let t = tool_at(c.tool_idx);
        let sub_s: u8[>..] = str(c.timestamp, " · ", t.fn_name);
        let dur_s: u8[>..] = if c.has_dur { fmt_dur_ms(c.duration_ms) } else { str("–") };
        let tok_s: u8[>..] = if c.has_tokens { str(fmt_tokens(c.tokens), " ", kui::tr(ui, "tokens", "词元")) } else { str(kui::tr(ui, "No context added", "未增加上下文")) };
        let meta_s: u8[>..] = str(dur_s, " · ", tok_s, " · ", c.run_id);
        let lat_ratio = kui_ui::clamp01(c.duration_ms / 3000.0);
        let lat_col = match c.status {
            Failed => p.red,
            Waiting => p.amber,
            Running => p.blue,
            _ => if c.duration_ms > 1500 { p.amber } else { p.teal },
        };

        var body = kui_ui::div(ui).p(14.0).flex_col().gap(16.0);

        let is_wait = match c.status { Waiting => true, _ => false };
        let is_fail = match c.status { Failed => true, _ => false };

        if is_wait {
            let r_b, r_h = kui::pro_btn(ui, str(st.id_str, "-c-rej"), kui::tr(ui, "Reject", "拒绝"), kui::ProBtnStyle.Secondary, 26.0);
            let a_b, a_h = kui::pro_btn_icon(ui, str(st.id_str, "-c-app"), kui::ProIcon.Check, kui::tr(ui, "Approve", "批准执行"), kui::ProBtnStyle.Primary, 26.0);
            if r_h { st.slack_resolution = 2; }
            if a_h { st.slack_resolution = 1; }
            let want_s: u8[>..] = str("Ops agent ", kui::tr(ui, "wants to execute this tool call", "请求执行此工具调用"));
            body = body.child(
                kui_ui::div(ui).p(11.0).rounded(8.0).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.28)).flex_col().gap(9.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Clock, 13.0, p.amber_ink))
                            .child(kui_ui::text_el(ui, want_s).text_size(12.5).font_medium().text_color(p.amber_ink)),
                    )
                    .child(kui_ui::div(ui).flex_row().justify_end().gap(6.0).child(r_b).child(a_b)),
            );
        }

        if is_fail {
            let ret_b, ret_h = kui::pro_btn_icon(ui, str(st.id_str, "-c-retry"), kui::ProIcon.Refresh, kui::tr(ui, "Retry call", "重试该调用"), kui::ProBtnStyle.Secondary, 26.0);
            if ret_h {
                st.retry_src_idx = cidx;
                st.sel_kind = SelKind.Call;
                st.sel_idx = 17;
            }
            let emsg: const u8[:] = if c.has_err { c.error_message } else { "Upstream tool returned an error" };
            body = body.child(
                kui_ui::div(ui).p(11.0).rounded(8.0).bg(p.red_soft).border_1().border_color(p.red.opacity(0.26)).flex_col().gap(9.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_start().gap(7.0)
                            .child(kui_ui::div(ui).pt(2.0).child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 13.0, p.red_ink)))
                            .child(kui_ui::text_el(ui, emsg).flex_1().min_w_0().font_mono().text_size(11.5).line_height(17.0).text_color(p.red_ink)),
                    )
                    .child(kui_ui::div(ui).flex_row().justify_end().child(ret_b)),
            );
        }

        body = body.child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(kui_ui::text_el(ui, meta_s).text_size(12.5).text_color(p.muted))
                .child(kui::pro_spring_bar(ui, lat_ratio, lat_col, 5.0)),
        );

        let ci_b, ci_h = kui::pro_icon_btn(ui, str(st.id_str, "-cp-in"), if st.copied_slot == 1 { kui::ProIcon.Check } else { kui::ProIcon.Copy }, kui::tr(ui, "Copy input JSON", "复制输入 JSON"), 24.0, st.copied_slot == 1);
        if ci_h { st.copied_slot = 1; }
        let co_b, co_h = kui::pro_icon_btn(ui, str(st.id_str, "-cp-out"), if st.copied_slot == 2 { kui::ProIcon.Check } else { kui::ProIcon.Copy }, kui::tr(ui, "Copy response JSON", "复制响应 JSON"), 24.0, st.copied_slot == 2);
        if co_h { st.copied_slot = 2; }

        body = body
            .child(
                kui_ui::div(ui).flex_col().gap(6.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "INPUT ARGUMENTS", "请求参数 (JSON)")).text_size(10.0).font_medium().text_color(p.muted))
                            .child(ci_b),
                    )
                    .child(
                        kui_ui::div(ui).p(11.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
                            .child(kui_ui::text_el(ui, c.input_json).font_mono().text_size(11.5).line_height(18.0).text_color(p.ink)),
                    ),
            )
            .child(
                kui_ui::div(ui).flex_col().gap(6.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "RESPONSE PAYLOAD", "响应结果 (JSON)")).text_size(10.0).font_medium().text_color(p.muted))
                            .child(co_b),
                    )
                    .child(
                        kui_ui::div(ui).p(11.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
                            .child(kui_ui::text_el(ui, c.output_json).font_mono().text_size(11.5).line_height(18.0).text_color(p.ink)),
                    ),
            );

        // Collapsible Headers & Metadata
        let hdr_id = kui_ui::eid_index(base, 790);
        if ui.was_clicked(hdr_id) { st.headers_open = !st.headers_open; }
        let h_chev = if st.headers_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight };
        var hsec = kui_ui::div(ui).flex_col()
            .child(
                kui_ui::div(ui).id_u64(hdr_id).role(kgpui::Role.Button).tab_index(0).h(24.0).rounded(5.0).flex_row().items_center().gap(5.0).cursor_pointer()
                    .child(kui::pro_icon(ui, h_chev, 12.0, p.faint))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "HEADERS & METADATA", "请求头与元数据")).text_size(10.0).font_medium().text_color(p.muted)),
            );
        if st.headers_open {
            let http_code: const u8[:] = match c.status {
                Done => "200 OK",
                Failed => "504 / 404",
                Running => "102 Processing",
                Waiting => "Paused (Policy)",
                Rejected => "403 Rejected",
            };
            let ks: (const u8[:])[4] = [
                kui::tr(ui, "Function", "接口名"),
                kui::tr(ui, "Source", "来源"),
                kui::tr(ui, "Run ID", "运行批次"),
                kui::tr(ui, "Status", "响应状态"),
            ];
            let vs: (const u8[:])[4] = [t.fn_name, t.source, c.run_id, http_code];
            var hrows = kui_ui::div(ui).pt(6.0).flex_col();
            for ki in 0..4 {
                var hr = kui_ui::div(ui).h(28.0).flex_row().items_center().justify_between().gap(10.0)
                    .child(kui_ui::text_el(ui, ks[ki]).text_size(12.0).text_color(p.muted))
                    .child(kui_ui::text_el(ui, vs[ki]).font_mono().text_size(12.0).text_color(p.ink).truncate());
                if ki < 3 { hr = hr.border_b_1().border_color(p.line_soft); }
                hrows = hrows.child(hr);
            }
            hsec = hsec.child(hrows);
        }
        body = body.child(hsec);

        content = content
            .child(
                kui_ui::div(ui).h(56.0).pl(12.0).pr(8.0).border_b_1().border_color(p.line).flex_none().flex_row().items_center().gap(10.0)
                    .child(render_tool_tile(ui, c.tool_idx, t.app, 30.0, p))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col()
                            .child(kui_ui::text_el(ui, t.name).text_size(13.0).font_medium().text_color(p.strong).truncate())
                            .child(kui_ui::text_el(ui, sub_s).text_size(12.0).text_color(p.muted).truncate()),
                    )
                    .child(render_status_chip(ui, c.status, false, p))
                    .child(close_btn),
            )
            .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().child(body));
    }

    kui_ui::div(ui)
        .w(panel_w)
        .flex_none()
        .h_full()
        .p(8.0)
        .pl(0.0)
        .bg(p.panel)
        .child(
            kui_ui::div(ui)
                .size_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_md()
                .overflow_hidden()
                .child(content),
        )
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);

    let panel_open = match st.sel_kind { None => false, _ => true };
    let panel_w: f32 = if ui.viewport_w >= 1060.0 { 368.0 } else { 316.0 };
    let show_panel = panel_open && ui.viewport_w >= 720.0;
    let area_w = max(340.0, ui.viewport_w - (if st.sidebar_open { 216.0 } else { 0.0 }) - (if show_panel { panel_w } else { 0.0 }));
    let narrow = area_w < 540.0;

    let metrics = compute_metrics(st, -1);

    // Top bar interactions
    let crumb_agent_id = kui_ui::eid_index(base, 10);
    let rng0_id = kui_ui::eid_index(base, 11);
    let rng1_id = kui_ui::eid_index(base, 12);
    let rng2_id = kui_ui::eid_index(base, 13);
    let top_conn_id = kui_ui::eid_index(base, 14);
    let top_pause_id = kui_ui::eid_index(base, 15);

    if ui.was_clicked(crumb_agent_id) { st.agent_menu_open = !st.agent_menu_open; }
    if ui.was_clicked(rng0_id) { st.range = ToolCallsRange.Today; }
    if ui.was_clicked(rng1_id) { st.range = ToolCallsRange.SevenDays; }
    if ui.was_clicked(rng2_id) { st.range = ToolCallsRange.ThirtyDays; }
    if ui.was_clicked(top_conn_id) {
        st.picker_open = true;
        st.agent_menu_open = false;
    }
    if ui.was_clicked(top_pause_id) { st.paused = !st.paused; }

    let env_lbl = if st.paused { kui::tr(ui, "PAUSED", "已暂停") } else { kui::tr(ui, "LIVE", "实时") };
    let r_is0 = match st.range { Today => true, _ => false };
    let r_is1 = match st.range { SevenDays => true, _ => false };
    let r_is2 = match st.range { ThirtyDays => true, _ => false };

    let rng_ids: u64[3] = [rng0_id, rng1_id, rng2_id];
    let rng_act: bool[3] = [r_is0, r_is1, r_is2];
    let rng_lbls: (const u8[:])[3] = [
        kui::tr(ui, "Today", "今天"),
        kui::tr(ui, "7d", "7天"),
        kui::tr(ui, "30d", "30天"),
    ];
    var rng_seg = kui_ui::div(ui).h(28.0).p(2.0).rounded(6.0).flex_row().items_center().gap(2.0);
    for ri in 0..3 {
        let act = rng_act[ri];
        var t_el = kui_ui::text_el(ui, rng_lbls[ri]).text_size(12.0).text_color(if act { p.ink } else { p.muted }).whitespace_nowrap();
        if act { t_el = t_el.font_medium(); }
        var tab = kui_ui::div(ui).id_u64(rng_ids[ri]).role(kgpui::Role.Tab).tab_index(0).h(24.0).px_pad(8.0).rounded(5.0)
            .bg(if act { p.card } else { kgpui::transparent_black() }).hover_bg(if act { p.card } else { p.hover })
            .flex_row().items_center().cursor_pointer().child(t_el);
        if act { tab = tab.border_1().border_color(p.line); }
        rng_seg = rng_seg.child(tab);
    }

    var agent_crumb = kui_ui::div(ui).id_u64(crumb_agent_id).role(kgpui::Role.Button).tab_index(0).h(28.0).px_pad(8.0).rounded(6.0)
        .hover_bg(p.hover).flex_row().items_center().gap(6.0).cursor_pointer()
        .child(kui_ui::text_el(ui, "Ops agent").text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if !narrow {
        agent_crumb = agent_crumb.child(
            kui_ui::div(ui).px_pad(5.0).h(16.0).rounded(4.0).bg(p.chip_hover).flex_row().items_center()
                .child(kui_ui::text_el(ui, env_lbl).text_size(10.0).font_medium().text_color(if st.paused { p.amber_ink } else { p.muted }).whitespace_nowrap()),
        );
    }
    agent_crumb = agent_crumb.child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.faint));

    var conn_btn = kui_ui::div(ui).id_u64(top_conn_id).role(kgpui::Role.Button).tab_index(0).h(28.0).px_pad(if narrow { 7.0 } else { 9.0 }).rounded(6.0)
        .bg(p.chip).hover_bg(p.chip_hover).flex_row().items_center().gap(6.0).cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, p.muted));
    if !narrow {
        conn_btn = conn_btn.child(kui_ui::text_el(ui, kui::tr(ui, "Connect tool", "连接工具")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap());
    }

    let pause_bg = if st.paused { p.primary } else { p.chip };
    let pause_fg = if st.paused { p.on_primary } else { p.ink };
    let pause_ic = if st.paused { p.on_primary } else { p.muted };
    var pause_btn = kui_ui::div(ui).id_u64(top_pause_id).role(kgpui::Role.Button).tab_index(0).h(28.0).px_pad(if narrow { 7.0 } else { 9.0 }).rounded(6.0)
        .bg(pause_bg).hover_bg(if st.paused { p.primary.opacity(0.88) } else { p.chip_hover }).flex_row().items_center().gap(6.0).cursor_pointer()
        .child(if st.paused { kui::pro_icon(ui, kui::ProIcon.Play, 13.0, pause_ic) } else { kui::pro_svg(ui, SVG_PAUSE_BARS, 14.0, 24.0, pause_ic) });
    if !narrow {
        let plbl = if st.paused { kui::tr(ui, "Resume", "恢复运行") } else { kui::tr(ui, "Pause agent", "暂停智能体") };
        pause_btn = pause_btn.child(kui_ui::text_el(ui, plbl).text_size(13.0).font_medium().text_color(pause_fg).whitespace_nowrap());
    }

    let top_bar = kui_ui::div(ui)
        .w_full()
        .px_pad(10.0)
        .pt(10.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui).h(28.0).rounded(6.0).bg(p.chip).flex_row().items_center()
                .child(agent_crumb)
                .child(kui_ui::text_el(ui, "/").px_pad(2.0).text_size(13.0).text_color(p.faint))
                .child(rng_seg),
        )
        .child(kui_ui::div(ui).flex_row().items_center().gap(8.0).child(conn_btn).child(pause_btn));

    // Collect connected tools into an ordered slice
    var conn_tools: i64[11] = [0; 11];
    var conn_n: i64 = 0;
    for ti in 0..11 {
        if ((st.connected_mask >> ti) & 1) != 0 {
            conn_tools[conn_n] = ti;
            conn_n += 1;
        }
    }

    // Determine highlighted tool from current selection
    let agent_selected = match st.sel_kind { Agent => true, _ => false };
    var sel_tool_idx: i64 = -1;
    match st.sel_kind {
        Tool => { sel_tool_idx = st.sel_idx; },
        Call => { sel_tool_idx = call_at(st.sel_idx, st.slack_resolution, st.retry_src_idx).tool_idx; },
        _ => {},
    }

    // Compute topology map geometry
    let is_canvas = match st.layout { Canvas => true, _ => false };
    let is_compact_lay = match st.layout { Compact => true, _ => false };
    let is_compact = is_compact_lay && area_w >= 540.0 && conn_n > 0;
    let zoom: f32 = if is_canvas { st.zoom_pct / 100.0 } else { 1.0 };

    let cols: i64 = if area_w >= 680.0 { 4 } else if area_w >= 500.0 { 3 } else { 2 };
    let col_gap = 10.0 * zoom;
    let row_gap = 20.0 * zoom;
    let base_tw: f32 = if is_compact {
        max(142.0, min(184.0, (area_w - 280.0) / 2.0))
    } else if cols == 4 {
        max(138.0, min(168.0, (area_w - 64.0) / 4.0))
    } else if cols == 3 {
        max(138.0, min(172.0, (area_w - 48.0) / 3.0))
    } else {
        max(132.0, min(192.0, (area_w - 38.0) / 2.0))
    };
    let tile_w = base_tw * zoom;
    let tile_h = (if is_canvas { 70.0 } else { 52.0 }) * zoom;
    let agent_w = (if is_compact { 196.0 } else { max(220.0, min(286.0, area_w - 32.0)) }) * zoom;
    let agent_h = 58.0 * zoom;
    let top_gap = 34.0 * zoom;
    let side_gap: f32 = 38.0;
    let compact_vgap: f32 = 8.0;

    let left_cnt = (conn_n + 1) / 2;
    let right_cnt = conn_n - left_cnt;
    let num_rows = if conn_n <= 0 { 1 } else { (conn_n + cols - 1) / cols };

    let map_w: f32 = if is_compact {
        2.0 * tile_w + 2.0 * side_gap + agent_w
    } else {
        cols * tile_w + (cols - 1) * col_gap
    };
    let max_col_n = if left_cnt > right_cnt { left_cnt } else { right_cnt };
    let map_h: f32 = if is_compact {
        max(agent_h, max_col_n * tile_h + max(0.0, (max_col_n - 1) * compact_vgap))
    } else {
        agent_h + top_gap + num_rows * tile_h + (num_rows - 1) * row_gap
    };
    let agent_left: f32 = if is_compact { tile_w + side_gap } else { (map_w - agent_w) * 0.5 };
    let agent_top: f32 = if is_compact { (map_h - agent_h) * 0.5 } else { 0.0 };
    let ax = agent_left + agent_w * 0.5;
    let ay = agent_top + agent_h;

    // Vector links canvas (dot grid + orthogonal connectors)
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let dot_col = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.11) };
    let link_blue = if p.dark { p.blue.opacity(0.62) } else { kui_ui::rgb(0x83c7fe) };
    let link_muted = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.12) };

    var gy: f32 = 8.0;
    while gy < map_h {
        var gx: f32 = 8.0;
        while gx < map_w {
            pb.reset();
            pb.add_rect(gx, gy, 1.5, 1.5);
            pb.fill_into(dl, dot_col);
            gx += 20.0;
        }
        gy += 20.0;
    }

    for pass in 0..2 {
        for slot in 0..conn_n {
            let tidx = conn_tools[slot];
            let is_off = match effective_tool_mode(st, tidx) { Paused => true, _ => false };
            if (pass == 0 && !is_off) || (pass == 1 && is_off) { continue; }
            let faded = sel_tool_idx >= 0 && sel_tool_idx != tidx;
            var sc = if is_off { link_muted } else { link_blue };
            if faded { sc = sc.opacity(sc.a * 0.35); }

            if is_compact {
                let acy = agent_top + agent_h * 0.5;
                if slot < left_cnt {
                    let ch = left_cnt * tile_h + max(0.0, (left_cnt - 1) * compact_vgap);
                    let sy = (map_h - ch) * 0.5 + slot * (tile_h + compact_vgap);
                    draw_horiz_link(dl, pb, agent_left, acy, agent_left - side_gap * 0.5, tile_w, sy + tile_h * 0.5, 1.5, sc);
                } else {
                    let ri = slot - left_cnt;
                    let ch = right_cnt * tile_h + max(0.0, (right_cnt - 1) * compact_vgap);
                    let sy = (map_h - ch) * 0.5 + ri * (tile_h + compact_vgap);
                    let ar = agent_left + agent_w;
                    draw_horiz_link(dl, pb, ar, acy, ar + side_gap * 0.5, tile_w + 2.0 * side_gap + agent_w, sy + tile_h * 0.5, 1.5, sc);
                }
            } else {
                let r = slot / cols;
                let c = slot % cols;
                let sx = c * (tile_w + col_gap);
                let sy = agent_h + top_gap + r * (tile_h + row_gap);
                draw_ortho_link(dl, pb, ax, ay, sy - 10.0 * zoom, sx + tile_w * 0.5, sy, 1.5, sc);
            }
        }
    }

    let agent_node_id = kui_ui::eid_index(base, 50);
    if ui.was_clicked(agent_node_id) {
        if agent_selected {
            st.sel_kind = SelKind.None;
        } else {
            st.sel_kind = SelKind.Agent;
        }
    }
    let agent_chip = if st.paused {
        render_paused_chip(ui, false, p)
    } else if metrics.waiting > 0 {
        render_status_chip(ui, ToolCallStatus.Waiting, false, p)
    } else if metrics.running > 0 {
        render_status_chip(ui, ToolCallStatus.Running, false, p)
    } else {
        render_status_chip(ui, ToolCallStatus.Done, false, p)
    };

    let agent_card = kui_ui::div(ui)
        .id_u64(agent_node_id)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .absolute()
        .left(agent_left)
        .top(agent_top)
        .w(agent_w)
        .h(agent_h)
        .px_pad(12.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(if agent_selected { p.focus } else { p.line })
        .flex_row()
        .items_center()
        .gap(10.0)
        .cursor_pointer()
        .child(kui::pro_agent_avatar(ui, "ops-agent", 30.0))
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, "Ops agent").text_size(14.0).font_medium().text_color(p.strong).truncate())
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.0)
                        .child(kui::brand_mark_el(ui, kui::BrandMark.Claude, 11.0, p.muted))
                        .child(kui_ui::text_el(ui, "Sonnet 5.5").text_size(12.0).text_color(p.muted).truncate()),
                ),
        )
        .child(agent_chip);

    var map_box = kui_ui::div(ui)
        .relative()
        .w(map_w)
        .h(map_h)
        .child(kui_ui::div(ui).absolute().inset_0().child(kui_ui::canvas_el(ui, map_w, map_h, dl.vertices)))
        .child(agent_card);

    if !is_compact {
        map_box = map_box.child(
            kui_ui::div(ui).absolute().left(ax - 3.5).top(ay - 3.5).size(7.0).rounded_full().bg(p.card).border_1().border_color(link_blue),
        );
    }

    for slot in 0..conn_n {
        let tidx = conn_tools[slot];
        let t = tool_at(tidx);
        let tm = compute_metrics(st, tidx);
        let eff_m = effective_tool_mode(st, tidx);
        let is_off = match eff_m { Paused => true, _ => false };
        let is_ask = match eff_m { AskFirst => true, _ => false };
        let is_sel = sel_tool_idx == tidx;

        let sx: f32 = if is_compact {
            if slot < left_cnt { 0.0 } else { tile_w + 2.0 * side_gap + agent_w }
        } else {
            (slot % cols) * (tile_w + col_gap)
        };
        let sy: f32 = if is_compact {
            if slot < left_cnt {
                let ch = left_cnt * tile_h + max(0.0, (left_cnt - 1) * compact_vgap);
                (map_h - ch) * 0.5 + slot * (tile_h + compact_vgap)
            } else {
                let ri = slot - left_cnt;
                let ch = right_cnt * tile_h + max(0.0, (right_cnt - 1) * compact_vgap);
                (map_h - ch) * 0.5 + ri * (tile_h + compact_vgap)
            }
        } else {
            agent_h + top_gap + (slot / cols) * (tile_h + row_gap)
        };

        let tile_id = kui_ui::eid_index(base, 100 + tidx);
        if ui.was_clicked(tile_id) {
            if is_sel && (match st.sel_kind { Tool => true, _ => false }) {
                st.sel_kind = SelKind.None;
            } else {
                st.sel_kind = SelKind.Tool;
                st.sel_idx = tidx;
                st.tool_panel_calls_tab = false;
                st.confirm_disconnect = false;
            }
        }

        let calls_s: u8[>..] = if tm.total == 0 {
            str(kui::tr(ui, "No calls", "无调用"))
        } else if tm.total == 1 {
            str("1 ", kui::tr(ui, "call", "次调用"))
        } else {
            str(tm.total, " ", kui::tr(ui, "calls", "次调用"))
        };

        var meta_row = kui_ui::div(ui).flex_row().items_center().gap(6.0).min_w_0()
            .child(
                kui_ui::div(ui).flex_none().flex_row().items_center().gap(3.0)
                    .child(kui::pro_svg(ui, SVG_CALLS_SWAP, 11.0, 24.0, p.faint))
                    .child(kui_ui::text_el(ui, calls_s).text_size(11.5).text_color(p.muted).whitespace_nowrap()),
            );
        if tm.total > 0 && tm.has_avg {
            let avg_s = fmt_dur_ms(tm.avg_ms);
            meta_row = meta_row.child(
                kui_ui::div(ui).min_w_0().flex_row().items_center().gap(2.5)
                    .child(kui::pro_icon(ui, kui::ProIcon.Clock, 10.5, p.faint))
                    .child(kui_ui::text_el(ui, avg_s).text_size(11.5).text_color(p.muted).truncate()),
            );
        } else if tm.total > 0 && is_ask {
            meta_row = meta_row.child(kui_ui::text_el(ui, kui::tr(ui, "Ask first", "需确认")).text_size(11.5).text_color(p.muted).truncate());
        }

        var tcol = kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, t.name).pr(14.0).text_size(13.0).font_medium().text_color(p.strong).truncate())
            .child(meta_row);
        if is_canvas {
            tcol = tcol.child(kui_ui::text_el(ui, t.fn_name).font_mono().text_size(10.5).text_color(p.faint).truncate());
        }

        var tcard = kui_ui::div(ui)
            .id_u64(tile_id)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .absolute()
            .left(sx)
            .top(sy)
            .w(tile_w)
            .h(tile_h)
            .px_pad(10.0)
            .rounded(10.0)
            .bg(p.card)
            .border_1()
            .border_color(if is_sel { p.focus } else { p.line })
            .flex_row()
            .items_center()
            .gap(9.0)
            .cursor_pointer()
            .child(render_tool_tile(ui, tidx, t.app, 28.0, p))
            .child(tcol);

        if is_off {
            tcard = tcard.child(kui_ui::div(ui).absolute().top(6.0).right(6.0).child(render_paused_chip(ui, true, p)));
        } else if tm.running > 0 {
            tcard = tcard.child(kui_ui::div(ui).absolute().top(6.0).right(6.0).child(render_status_chip(ui, ToolCallStatus.Running, true, p)));
        } else if tm.waiting > 0 {
            tcard = tcard.child(kui_ui::div(ui).absolute().top(6.0).right(6.0).child(render_status_chip(ui, ToolCallStatus.Waiting, true, p)));
        }
        map_box = map_box.child(tcard);
    }

    var org_area = kui_ui::div(ui)
        .relative()
        .flex_1()
        .min_h(210.0)
        .w_full()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_h_0()
                .w_full()
                .px_pad(14.0)
                .py_pad(10.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(map_box),
        );

    if is_canvas {
        let zo_b, zo_h = kui::pro_icon_btn(ui, str(st.id_str, "-zo"), kui::ProIcon.Minus, kui::tr(ui, "Zoom out", "缩小"), 24.0, false);
        let zi_b, zi_h = kui::pro_icon_btn(ui, str(st.id_str, "-zi"), kui::ProIcon.Plus, kui::tr(ui, "Zoom in", "放大"), 24.0, false);
        let zr_id = kui_ui::eid_index(base, 19);
        if zo_h && st.zoom_pct > 70 { st.zoom_pct -= 10; }
        if zi_h && st.zoom_pct < 130 { st.zoom_pct += 10; }
        if ui.was_clicked(zr_id) { st.zoom_pct = 100; }
        let zpct_s: u8[>..] = str(st.zoom_pct, "%");
        org_area = org_area.child(
            kui_ui::div(ui).absolute().bottom(10.0).right(12.0).p(3.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).flex_row().items_center().gap(2.0)
                .child(zo_b)
                .child(
                    kui_ui::div(ui).id_u64(zr_id).role(kgpui::Role.Button).tab_index(0).px_pad(6.0).h(24.0).rounded(6.0).hover_bg(p.hover).flex_row().items_center().cursor_pointer()
                        .child(kui_ui::text_el(ui, zpct_s).text_size(11.5).text_color(p.muted)),
                )
                .child(zi_b),
        );
    }

    // Bottom Tool Calls log section
    let tab_all_id = kui_ui::eid_index(base, 200);
    let tab_fail_id = kui_ui::eid_index(base, 201);
    let clr_filt_id = kui_ui::eid_index(base, 202);
    if ui.was_clicked(tab_all_id) { st.log_failed_only = false; }
    if ui.was_clicked(tab_fail_id) { st.log_failed_only = true; }
    if ui.was_clicked(clr_filt_id) { st.tool_filter = -1; }

    let fold_b, fold_h = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-fold-run"),
        if st.run_folded { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
        if st.run_folded { kui::tr(ui, "Expand tool calls", "展开调用日志") } else { kui::tr(ui, "Fold tool calls", "折叠调用日志") },
        28.0,
        false,
    );
    if fold_h { st.run_folded = !st.run_folded; }

    let all_act = !st.log_failed_only;
    let fail_cnt_s: u8[>..] = str(metrics.failed);
    var fail_tab = kui_ui::div(ui).id_u64(tab_fail_id).role(kgpui::Role.Tab).tab_index(0).h(28.0).px_pad(8.0).rounded(6.0)
        .bg(if !all_act { p.chip } else { kgpui::transparent_black() }).hover_bg(if !all_act { p.chip } else { p.hover })
        .flex_row().items_center().gap(6.0).cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 14.0, if !all_act { p.ink } else { p.muted }));
    if !narrow {
        fail_tab = fail_tab.child(kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败")).text_size(13.0).text_color(if !all_act { p.ink } else { p.muted }).whitespace_nowrap());
    }
    if metrics.failed > 0 {
        fail_tab = fail_tab.child(
            kui_ui::div(ui).min_w(16.0).px_pad(4.0).h(16.0).rounded(4.0).bg(p.red_soft).flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, fail_cnt_s).text_size(11.0).text_color(p.red_ink)),
        );
    }

    var all_tab = kui_ui::div(ui).id_u64(tab_all_id).role(kgpui::Role.Tab).tab_index(0).h(28.0).px_pad(8.0).rounded(6.0)
        .bg(if all_act { p.chip } else { kgpui::transparent_black() }).hover_bg(if all_act { p.chip } else { p.hover })
        .flex_row().items_center().gap(6.0).cursor_pointer()
        .child(kui::pro_svg(ui, SVG_WRENCH, 14.0, 24.0, if all_act { p.ink } else { p.muted }));
    if !narrow {
        all_tab = all_tab.child(kui_ui::text_el(ui, kui::tr(ui, "Tool calls", "工具调用")).text_size(13.0).text_color(if all_act { p.ink } else { p.muted }).whitespace_nowrap());
    }

    var tabs_left = kui_ui::div(ui).flex_row().items_center().gap(4.0).child(all_tab).child(fail_tab);
    if st.tool_filter >= 0 {
        let tf_name = tool_at(st.tool_filter).name;
        tabs_left = tabs_left.child(
            kui_ui::div(ui).id_u64(clr_filt_id).role(kgpui::Role.Button).tab_index(0).h(24.0).pl(8.0).pr(6.0).rounded(6.0).bg(p.chip).hover_bg(p.chip_hover)
                .flex_row().items_center().gap(5.0).cursor_pointer()
                .child(kui_ui::text_el(ui, tf_name).text_size(12.0).text_color(p.ink))
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted)),
        );
    }

    let m_tot_s: u8[>..] = str(metrics.total);
    let m_succ_s: u8[>..] = str(metrics.success_pct, "%");
    let m_avg_s: u8[>..] = if metrics.has_avg { fmt_dur_ms(metrics.avg_ms) } else { str("–") };
    let m_tok_s: u8[>..] = fmt_tokens(metrics.total_tokens);

    var sum_row = kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().justify_end().gap(if narrow { 10.0 } else { 14.0 })
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(4.0)
                .child(kui::pro_svg(ui, SVG_WRENCH, 13.0, 24.0, p.faint))
                .child(kui_ui::text_el(ui, m_tot_s).text_size(12.0).text_color(p.muted)),
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(4.0)
                .child(kui::pro_svg(ui, SVG_CHECK_CIRCLE, 13.0, 24.0, p.faint))
                .child(kui_ui::text_el(ui, m_succ_s).text_size(12.0).text_color(p.muted)),
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Clock, 13.0, p.faint))
                .child(kui_ui::text_el(ui, m_avg_s).text_size(12.0).text_color(p.muted)),
        );
    if !narrow {
        sum_row = sum_row.child(
            kui_ui::div(ui).flex_row().items_center().gap(4.0)
                .child(kui_ui::text_el(ui, m_tok_s).text_size(12.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "tokens", "词元")).text_size(12.0).text_color(p.muted)),
        );
    }

    var run_sec = kui_ui::div(ui)
        .w_full()
        .h(if st.run_folded { 44.0 } else { 228.0 })
        .flex_none()
        .bg(p.panel)
        .border_t_1()
        .border_color(p.line_strong)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui).h(44.0).pl(10.0).pr(8.0).flex_none().border_b_1().border_color(p.line).flex_row().items_center().gap(8.0)
                .child(tabs_left)
                .child(sum_row)
                .child(fold_b),
        );

    if !st.run_folded {
        let show_run_col = area_w >= 800.0;
        let show_tok_col = area_w >= 640.0;
        let show_in_col = area_w >= 480.0;

        var thead = kui_ui::div(ui).h(28.0).w_full().flex_none().bg(p.panel).border_b_1().border_color(p.line).flex_row().items_center()
            .child(kui_ui::text_el(ui, kui::tr(ui, "TIME", "时间")).w(if narrow { 78.0 } else { 98.0 }).pl(14.0).pr(6.0).flex_none().text_size(10.0).font_medium().text_color(p.muted))
            .child(kui_ui::text_el(ui, kui::tr(ui, "TOOL", "工具")).w(if narrow { 104.0 } else { 128.0 }).px_pad(6.0).flex_none().text_size(10.0).font_medium().text_color(p.muted));
        if show_in_col {
            thead = thead.child(kui_ui::text_el(ui, kui::tr(ui, "INPUT", "输入参数")).flex_1().min_w_0().px_pad(6.0).text_size(10.0).font_medium().text_color(p.muted));
        }
        thead = thead
            .child(kui_ui::text_el(ui, kui::tr(ui, "STATUS", "状态")).w(102.0).px_pad(6.0).flex_none().text_size(10.0).font_medium().text_color(p.muted))
            .child(kui_ui::div(ui).w(68.0).px_pad(6.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "DURATION", "耗时")).text_size(10.0).font_medium().text_color(p.muted)));
        if show_tok_col {
            thead = thead.child(kui_ui::div(ui).w(62.0).px_pad(6.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "TOKENS", "词元")).text_size(10.0).font_medium().text_color(p.muted)));
        }
        if show_run_col {
            thead = thead.child(kui_ui::text_el(ui, kui::tr(ui, "RUN", "运行 ID")).w(104.0).pl(6.0).pr(14.0).flex_none().text_size(10.0).font_medium().text_color(p.muted));
        }

        let max_age = range_max_age(st.range);
        let n_calls = total_call_slots(st);
        let open_bg = p.accent_soft.opacity(if p.dark { 0.55 } else { 0.65 });
        var tbody = kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().flex_col();
        var vis_n: i64 = 0;

        for pos in 0..n_calls {
            let cidx = ordered_call_idx(st, pos);
            let c = call_at(cidx, st.slack_resolution, st.retry_src_idx);
            if c.age_days > max_age { continue; }
            if st.log_failed_only {
                let is_f = match c.status { Failed => true, _ => false };
                if !is_f { continue; }
            }
            if st.tool_filter >= 0 && c.tool_idx != st.tool_filter { continue; }
            vis_n += 1;

            let t = tool_at(c.tool_idx);
            let is_open = (match st.sel_kind { Call => true, _ => false }) && st.sel_idx == cidx;
            let rid = kui_ui::eid_index(base, 300 + cidx);
            if ui.was_clicked(rid) {
                if is_open {
                    st.sel_kind = SelKind.None;
                } else {
                    st.sel_kind = SelKind.Call;
                    st.sel_idx = cidx;
                    st.copied_slot = 0;
                }
            }
            let d_txt: u8[>..] = if c.has_dur { fmt_dur_ms(c.duration_ms) } else { str("–") };
            let t_txt: u8[>..] = if c.has_tokens { fmt_tokens(c.tokens) } else { str("–") };

            var row = kui_ui::div(ui)
                .id_u64(rid)
                .role(kgpui::Role.Row)
                .tab_index(0)
                .h(34.0)
                .w_full()
                .flex_none()
                .bg(if is_open { open_bg } else { kgpui::transparent_black() })
                .hover_bg(if is_open { open_bg } else { p.hover })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .child(kui_ui::text_el(ui, c.timestamp).w(if narrow { 78.0 } else { 98.0 }).pl(14.0).pr(6.0).flex_none().text_size(12.0).text_color(p.muted).truncate())
                .child(
                    kui_ui::div(ui).w(if narrow { 104.0 } else { 128.0 }).px_pad(6.0).flex_none().flex_row().items_center().gap(7.0).min_w_0()
                        .child(render_tool_tile(ui, c.tool_idx, t.app, 20.0, p))
                        .child(kui_ui::text_el(ui, t.name).text_size(13.0).text_color(p.ink).truncate()),
                );
            if show_in_col {
                row = row.child(kui_ui::text_el(ui, c.input_summary).flex_1().min_w_0().px_pad(6.0).font_mono().text_size(11.5).text_color(p.muted).truncate());
            }
            row = row
                .child(kui_ui::div(ui).w(102.0).px_pad(6.0).flex_none().flex_row().items_center().child(render_status_chip(ui, c.status, false, p)))
                .child(kui_ui::div(ui).w(68.0).px_pad(6.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, d_txt).text_size(12.5).text_color(p.text)));
            if show_tok_col {
                row = row.child(kui_ui::div(ui).w(62.0).px_pad(6.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, t_txt).text_size(12.5).text_color(p.text)));
            }
            if show_run_col {
                row = row.child(kui_ui::text_el(ui, c.run_id).w(104.0).pl(6.0).pr(14.0).flex_none().font_mono().text_size(11.5).text_color(p.muted).truncate());
            }
            tbody = tbody.child(row);
        }

        if vis_n == 0 {
            tbody = tbody.child(
                kui_ui::div(ui).py_pad(24.0).w_full().flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "No matching tool calls", "没有匹配的工具调用")).text_size(13.0).text_color(p.muted)),
            );
        }
        run_sec = run_sec.child(thead).child(tbody);
    }

    var main_col = kui_ui::div(ui)
        .relative()
        .flex_1()
        .min_w_0()
        .h_full()
        .bg(p.panel)
        .flex_col()
        .overflow_hidden()
        .child(org_area)
        .child(run_sec);

    // Layout selector dropdown menu
    if st.agent_menu_open {
        let lays: ToolCallsLayout[3] = [ToolCallsLayout.Org, ToolCallsLayout.Compact, ToolCallsLayout.Canvas];
        var mcard = kui_ui::div(ui).w(212.0).p(4.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Topology layout", "结构布局")).px_pad(8.0).py_pad(4.0).text_size(11.5).font_medium().text_color(p.faint));
        for li in 0..3 {
            let lid = kui_ui::eid_index(base, 500 + li);
            let act = match st.layout { Org => li == 0, Compact => li == 1, Canvas => li == 2 };
            if ui.was_clicked(lid) {
                st.layout = lays[li];
                st.agent_menu_open = false;
            }
            var lrow = kui_ui::div(ui).id_u64(lid).role(kgpui::Role.MenuItem).tab_index(0).h(30.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover)
                .flex_row().items_center().justify_between().cursor_pointer()
                .child(kui_ui::text_el(ui, layout_label(ui, lays[li])).text_size(13.0).text_color(if act { p.ink } else { p.text }));
            if act { lrow = lrow.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            mcard = mcard.child(lrow);
        }
        main_col = main_col.child(kui_ui::div(ui).absolute().top(42.0).left(10.0).child(mcard));
    }

    // Connect a tool modal
    if st.picker_open {
        let px_b, px_h = kui::pro_icon_btn(ui, str(st.id_str, "-pk-x"), kui::ProIcon.Close, kui::tr(ui, "Close", "关闭"), 28.0, false);
        if px_h { st.picker_open = false; }
        var plist = kui_ui::div(ui).p(10.0).flex_col().gap(4.0);
        var cand_cnt: i64 = 0;
        for ti in 0..11 {
            if ((st.connected_mask >> ti) & 1) == 0 {
                cand_cnt += 1;
                let cand = tool_at(ti);
                let cb, ch = kui::pro_btn(ui, str(st.id_str, "-pk-add-", ti), kui::tr(ui, "Connect", "连接"), kui::ProBtnStyle.Secondary, 26.0);
                if ch {
                    st.connected_mask = st.connected_mask | (1 << ti);
                    st.picker_open = false;
                }
                plist = plist.child(
                    kui_ui::div(ui).p(8.0).rounded(9.0).hover_bg(p.hover).flex_row().items_center().gap(10.0)
                        .child(render_tool_tile(ui, ti, cand.app, 30.0, p))
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col()
                                .child(kui_ui::text_el(ui, cand.name).text_size(13.0).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, cand.description).text_size(12.0).text_color(p.muted).truncate()),
                        )
                        .child(cb),
                );
            }
        }
        if cand_cnt == 0 {
            plist = plist.child(kui_ui::text_el(ui, kui::tr(ui, "All workspace tools connected.", "所有工作区工具均已连接。")).p(12.0).text_size(13.0).text_color(p.muted));
        }
        let scrim_bg = kgpui::hsla(0.0, 0.0, 0.0, if p.dark { 0.50 } else { 0.16 });
        main_col = main_col.child(
            kui_ui::div(ui).absolute().inset_0().bg(scrim_bg).p(20.0).flex_row().items_center().justify_center()
                .child(
                    kui_ui::div(ui).w_full().max_w(440.0).rounded(14.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().overflow_hidden().flex_col()
                        .child(
                            kui_ui::div(ui).h(48.0).pl(16.0).pr(10.0).border_b_1().border_color(p.line).flex_row().items_center().justify_between()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Connect a tool", "连接新工具")).text_size(14.0).font_medium().text_color(p.strong))
                                .child(px_b),
                        )
                        .child(plist),
                ),
        );
    }

    var split = kui_ui::div(ui)
        .size_full()
        .flex_row()
        .overflow_hidden()
        .child(main_col);
    if show_panel {
        split = split.child(render_inspector_panel(st, ui, base, panel_w, p));
    }

    let nav_items: kui::ShellNavItem[7] = [
        kui::ShellNavItem { id: "orchestrations", label: kui::tr(ui, "Orchestrations", "编排"), icon: kui::ProIcon.GitBranch, badge: "" },
        kui::ShellNavItem { id: "runs", label: kui::tr(ui, "Runs", "运行记录"), icon: kui::ProIcon.Play, badge: "3" },
        kui::ShellNavItem { id: "agents", label: kui::tr(ui, "Agents", "智能体"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "traces", label: kui::tr(ui, "Traces", "调用追踪"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "tools", label: kui::tr(ui, "Tools", "工具库"), icon: kui::ProIcon.Sliders, badge: "" },
        kui::ShellNavItem { id: "knowledge", label: kui::tr(ui, "Knowledge", "知识库"), icon: kui::ProIcon.PageDoc, badge: "" },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings, badge: "" },
    ];

    let shell_el, _ = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        "Northwind",
        nav_items,
        st.active_nav,
        st.sidebar_open,
        split,
        false,
    );
    shell_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid1 = kui_ui::eid_hash("demo:agent-tool-calls:1");
    let sid2 = kui_ui::eid_hash("demo:agent-tool-calls:2");
    let sid3 = kui_ui::eid_hash("demo:agent-tool-calls:3");

    var st = new("agent-tool-calls");
    {
        let r1 .= ui.state_of(sid1);
        if r1.initialized {
            let v = r1.int_val;
            let rg = v & 3;
            st.range = if rg == 1 { ToolCallsRange.SevenDays } else if rg == 2 { ToolCallsRange.ThirtyDays } else { ToolCallsRange.Today };
            let ly = (v >> 2) & 3;
            st.layout = if ly == 1 { ToolCallsLayout.Compact } else if ly == 2 { ToolCallsLayout.Canvas } else { ToolCallsLayout.Org };
            st.paused = ((v >> 4) & 1) != 0;
            st.log_failed_only = ((v >> 5) & 1) != 0;
            let tf = (v >> 6) & 15;
            st.tool_filter = if tf == 15 { -1 } else { tf };
            let sk = (v >> 10) & 3;
            st.sel_kind = if sk == 1 { SelKind.Agent } else if sk == 2 { SelKind.Tool } else if sk == 3 { SelKind.Call } else { SelKind.None };
            st.sel_idx = (v >> 12) & 31;
            st.tool_panel_calls_tab = ((v >> 17) & 1) != 0;
            st.confirm_disconnect = ((v >> 18) & 1) != 0;
            st.headers_open = ((v >> 19) & 1) != 0;
            st.copied_slot = (v >> 20) & 3;
            st.agent_menu_open = ((v >> 22) & 1) != 0;
            st.picker_open = ((v >> 23) & 1) != 0;
            st.run_folded = ((v >> 24) & 1) != 0;
            st.slack_resolution = (v >> 25) & 3;
            let rs = (v >> 27) & 15;
            st.retry_src_idx = if rs == 15 { -1 } else { rs };
            st.active_nav = (v >> 31) & 15;
            st.sidebar_open = !r1.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            st.connected_mask = r2.int_val & 0x7FF;
            let z = (r2.int_val >> 11) & 255;
            if z >= 60 && z <= 160 { st.zoom_pct = z; }
        }
    }
    {
        let r3 .= ui.state_of(sid3);
        if r3.initialized {
            st.mode_overrides = r3.int_val;
        }
    }

    let out = st.render(ui);

    {
        let w1 .= ui.state_of(sid1);
        w1.initialized = true;
        let rg: i64 = match st.range { Today => 0, SevenDays => 1, ThirtyDays => 2 };
        let ly: i64 = match st.layout { Org => 0, Compact => 1, Canvas => 2 };
        let sk: i64 = match st.sel_kind { None => 0, Agent => 1, Tool => 2, Call => 3 };
        let tf: i64 = if st.tool_filter < 0 { 15 } else { st.tool_filter & 15 };
        let rs: i64 = if st.retry_src_idx < 0 { 15 } else { st.retry_src_idx & 15 };
        w1.int_val = rg
            | (ly << 2)
            | ((if st.paused { 1 } else { 0 }) << 4)
            | ((if st.log_failed_only { 1 } else { 0 }) << 5)
            | (tf << 6)
            | (sk << 10)
            | ((st.sel_idx & 31) << 12)
            | ((if st.tool_panel_calls_tab { 1 } else { 0 }) << 17)
            | ((if st.confirm_disconnect { 1 } else { 0 }) << 18)
            | ((if st.headers_open { 1 } else { 0 }) << 19)
            | ((st.copied_slot & 3) << 20)
            | ((if st.agent_menu_open { 1 } else { 0 }) << 22)
            | ((if st.picker_open { 1 } else { 0 }) << 23)
            | ((if st.run_folded { 1 } else { 0 }) << 24)
            | ((st.slack_resolution & 3) << 25)
            | (rs << 27)
            | ((st.active_nav & 15) << 31);
        w1.bool_val = !st.sidebar_open;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        w2.int_val = (st.connected_mask & 0x7FF) | ((st.zoom_pct & 255) << 11);
    }
    {
        let w3 .= ui.state_of(sid3);
        w3.initialized = true;
        w3.int_val = st.mode_overrides;
    }

    out
}
