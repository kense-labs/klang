// AgentOrchestration — Multi-agent orchestration tree canvas, live trace waterfall,
// token ledger, and floating span inspector.
// Source-to-source pure-K port of KUI registry/src/components/agent_orchestration.rs.

namespace kui_agent_orchestration;

import std;
import math;
import kgpui;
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

const LAYERS_SVG: const u8[:] = "<path d=\"M8.64298 3.14559L6.93816 3.93362C4.31272 5.14719 3 5.75397 3 6.75C3 7.74603 4.31272 8.35281 6.93817 9.56638L8.64298 10.3544C10.2952 11.1181 11.1214 11.5 12 11.5C12.8786 11.5 13.7048 11.1181 15.357 10.3544L17.0618 9.56638C19.6873 8.35281 21 7.74603 21 6.75C21 5.75397 19.6873 5.14719 17.0618 3.93362L15.357 3.14559C13.7048 2.38186 12.8786 2 12 2C11.1214 2 10.2952 2.38186 8.64298 3.14559Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20.788 11.0972C20.9293 11.2959 21 11.5031 21 11.7309C21 12.7127 19.6873 13.3109 17.0618 14.5072L15.357 15.284C13.7048 16.0368 12.8786 16.4133 12 16.4133C11.1214 16.4133 10.2952 16.0368 8.64298 15.284L6.93817 14.5072C4.31272 13.3109 3 12.7127 3 11.7309C3 11.5031 3.07067 11.2959 3.212 11.0972\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M20.3767 16.2661C20.7922 16.5971 21 16.927 21 17.3176C21 18.2995 19.6873 18.8976 17.0618 20.0939L15.357 20.8707C13.7048 21.6236 12.8786 22 12 22C11.1214 22 10.2952 21.6236 8.64298 20.8707L6.93817 20.0939C4.31272 18.8976 3 18.2995 3 17.3176C3 16.927 3.20778 16.5971 3.62334 16.2661\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const STOP_SQUARE_SVG: const u8[:] = "<path d=\"M4 12C4 8.72077 4 7.08116 4.81382 5.91891C5.1149 5.48891 5.48891 5.1149 5.91891 4.81382C7.08116 4 8.72077 4 12 4C15.2792 4 16.9188 4 18.0811 4.81382C18.5111 5.1149 18.8851 5.48891 19.1862 5.91891C20 7.08116 20 8.72077 20 12C20 15.2792 20 16.9188 19.1862 18.0811C18.8851 18.5111 18.5111 18.8851 18.0811 19.1862C16.9188 20 15.2792 20 12 20C8.72077 20 7.08116 20 5.91891 19.1862C5.48891 18.8851 5.1149 18.5111 4.81382 18.0811C4 16.9188 4 15.2792 4 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
const FIT_VIEW_SVG: const u8[:] = "<path d=\"M3 4V20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M21 4V20\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path><path d=\"M15.6216 9L16.5002 9.87868C17.5002 10.8787 18.0002 11.3787 18.0002 12C18.0002 12.6213 17.5002 13.1213 16.5002 14.1213L15.6216 15M8.37892 9L7.50024 9.87868C6.50024 10.8787 6.00024 11.3787 6.00024 12C6.00024 12.6213 6.50024 13.1213 7.50024 14.1213L8.37892 15M6.37892 12H17.6216\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"></path>";
const LOCATE_PIN_SVG: const u8[:] = "<path d=\"M13.6177 21.367C13.1841 21.773 12.6044 22 12.0011 22C11.3978 22 10.8182 21.773 10.3845 21.367C6.41302 17.626 1.09076 13.4469 3.68627 7.37966C5.08963 4.09916 8.45834 2 12.0011 2C15.5439 2 18.9126 4.09916 20.316 7.37966C22.9082 13.4393 17.599 17.6389 13.6177 21.367Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path><path d=\"M15.5 11C15.5 12.933 13.933 14.5 12 14.5C10.067 14.5 8.5 12.933 8.5 11C8.5 9.067 10.067 7.5 12 7.5C13.933 7.5 15.5 9.067 15.5 11Z\" stroke=\"currentColor\" stroke-width=\"1.9\"></path>";
const DASHED_RING_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8\" stroke=\"currentColor\" stroke-width=\"2.2\" stroke-dasharray=\"3 3.3\"></circle>";

const CARD_W: f32 = 240.0;
const CARD_H: f32 = 110.0;
const AGENT_COUNT: i64 = 17;

enum AoAgentStatus {
    Queued,
    Running,
    Waiting,
    Done,
    Failed,
    Stopped,
}

enum AoRunTab {
    Trace,
    TokensAndCost,
    Events,
}

enum AoInspectorTab {
    Tasks,
    Context,
    Payloads,
}

enum AoEventKind {
    Start,
    Handoff,
    Tool,
    Approval,
    Error,
    Retry,
    Done,
}

struct AoTask {
    id: const u8[:],
    title: const u8[:],
    tool_id: const u8[:],
    tool_label: const u8[:],
    result: const u8[:],
    status: AoAgentStatus,
    start_ms: i64,
    duration_ms: i64,
    tokens: i64,
}

struct AoContextItem {
    name: const u8[:],
    meta: const u8[:],
    icon: kui::ProIcon,
}

struct AoAgentMeta {
    id: const u8[:],
    parent: i64, // -1 = root
    name: const u8[:],
    role: const u8[:],
    role_upper: const u8[:],
    task: const u8[:],
    model: const u8[:],
    maker: const u8[:],
    tool_count: i64,
    tools: (const u8[:])[3],
    init_status: AoAgentStatus,
    start_ms: i64, // -1 = none
    end_ms: i64,   // -1 = none
    tokens_in: i64,
    tokens_out: i64,
    tokens_cached: i64,
    cost_cents: i64, // USD * 100
    ask: const u8[:],
    error: const u8[:],
    retry_of: i64, // -1 = none
    prompt_input: const u8[:],
    tool_payload: const u8[:],
    output_preview: const u8[:],
    task_count: i64,
    tasks: AoTask[4],
    ctx_count: i64,
    context: AoContextItem[3],
}

struct AoEvent {
    at_ms: i64,
    agent_idx: i64,
    agent_name: const u8[:],
    kind: AoEventKind,
    text: const u8[:],
}

struct PosNode {
    index: i64,
    depth: i64,
    x: f32,
    y: f32,
}

struct State {
    id_str: const u8[:],
    project_idx: i64 = 0, // 0=Market research, 1=Competitor pricing Q4, 2=Customer onboarding
    run_idx: i64 = 0,     // 0=run_8f3a2c, 1=run_7d19b0, 2=run_6c04e1
    paused: bool = false,
    stopped: bool = false,
    writer_decision: i64 = 0, // 0=Waiting, 1=Approved, 2=Rejected
    run_tab: AoRunTab = AoRunTab.Trace,
    run_panel_folded: bool = false,
    inspector_tab: AoInspectorTab = AoInspectorTab.Tasks,
    selected_agent: i64 = -1, // -1 = closed
    focused_agent_idx: i64 = 0,
    expanded_trace: bool[17] = [false, false, false, false, false, false, false, false, false, false, false, false, false, false, false, false, false],
    project_menu_open: bool = false,
    run_menu_open: bool = false,
    zoom: f32 = 0.56,
    pan_x: f32 = 16.0,
    pan_y: f32 = 24.0,
    copied_slot: i64 = -1, // 0=prompt, 1=tool, 2=out
    toast_idx: i64 = -1,   // 0=approved, 1=rejected, 2=stopped, 3=replaying, 4=copied_run, 5=exported
    active_nav: i64 = 0,
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "agent-orchestration") -> State {
    State {
        id_str: id,
    }
}

fn empty_task() -> AoTask {
    AoTask { id: "", title: "", tool_id: "", tool_label: "", result: "", status: AoAgentStatus.Queued, start_ms: 0, duration_ms: 0, tokens: 0 }
}

fn empty_ctx() -> AoContextItem {
    AoContextItem { name: "", meta: "", icon: kui::ProIcon.PageDoc }
}

fn tool_icon(tool_id: const u8[:]) -> kui::ProIcon {
    if tool_id == "web" { return kui::ProIcon.Globe; }
    if tool_id == "fetch" { return kui::ProIcon.Link; }
    if tool_id == "code" { return kui::ProIcon.Code; }
    if tool_id == "sql" { return kui::ProIcon.Database; }
    if tool_id == "chart" { return kui::ProIcon.UsageChart; }
    if tool_id == "doc" { return kui::ProIcon.PageDoc; }
    if tool_id == "cite" { return kui::ProIcon.Note; }
    if tool_id == "delegate" { return kui::ProIcon.GitBranch; }
    kui::ProIcon.Bolt
}

fn default_agents() -> AoAgentMeta[17] {
    let et = empty_task();
    let ec = empty_ctx();
    [
        AoAgentMeta {
            id: "orchestrator", parent: -1, name: "Orchestrator", role: "Orchestrator", role_upper: "ORCHESTRATOR",
            task: "Write the Q4 market report on European e-bike makers",
            model: "Opus 5.5", maker: "claude", tool_count: 3, tools: ["delegate", "doc", "cite"],
            init_status: AoAgentStatus.Running, start_ms: 0, end_ms: -1,
            tokens_in: 62800, tokens_out: 14200, tokens_cached: 42000, cost_cents: 62,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Produce an executive-ready Q4 European e-bike market report covering unit sales, pricing tiers, annual filings, 2028 forecasts, and verified citations.",
            tool_payload: "{\n  \"tool\": \"spawn_branch\",\n  \"branches\": [\"researcher\", \"analyst\", \"writer\", \"fact-checker\", \"reviewer\"]\n}",
            output_preview: "4/5 branches dispatched · Research & Analysis merged · awaiting Writer approval & Fact-checker retry",
            task_count: 4,
            tasks: [
                AoTask { id: "o-1", title: "Decompose brief into five workstreams", tool_id: "delegate", tool_label: "Planner", result: "5 branches scheduled", status: AoAgentStatus.Done, start_ms: 400, duration_ms: 6800, tokens: 12400 },
                AoTask { id: "o-2", title: "Dispatch Research and Analysis in parallel", tool_id: "delegate", tool_label: "Handoff", result: "Researcher + Data analyst started", status: AoAgentStatus.Done, start_ms: 7800, duration_ms: 5400, tokens: 18600 },
                AoTask { id: "o-3", title: "Merge findings into Writer & Fact-checker", tool_id: "doc", tool_label: "Workspace", result: "24 tables + 6 charts linked", status: AoAgentStatus.Done, start_ms: 43000, duration_ms: 8200, tokens: 28400 },
                AoTask { id: "o-4", title: "Coordinate sign-off and final assembly", tool_id: "cite", tool_label: "Orchestrator", result: "Waiting on Writer & Claim check", status: AoAgentStatus.Running, start_ms: 72000, duration_ms: 23000, tokens: 23200 },
            ],
            ctx_count: 3,
            context: [
                AoContextItem { name: "Q4 Research Brief.md", meta: "4.2 KB · input", icon: kui::ProIcon.PageDoc },
                AoContextItem { name: "EU Maker Coverage List.csv", meta: "12 makers · sheet", icon: kui::ProIcon.Database },
                AoContextItem { name: "Merged Findings Bundle", meta: "18 sources · 6 charts", icon: kui::ProIcon.Folder },
            ],
        },
        AoAgentMeta {
            id: "researcher", parent: 0, name: "Researcher", role: "Research", role_upper: "RESEARCH",
            task: "Find what each maker sold, at what price, and why",
            model: "Sonnet 5.5", maker: "claude", tool_count: 2, tools: ["web", "delegate", ""],
            init_status: AoAgentStatus.Done, start_ms: 1200, end_ms: 42200,
            tokens_in: 48200, tokens_out: 9800, tokens_cached: 24100, cost_cents: 27,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Collect 2025 unit volumes, retail pricing, and channel mix across the top 12 European e-bike manufacturers.",
            tool_payload: "{\n  \"tool\": \"delegate_subagents\",\n  \"targets\": [\"web-search\", \"competitor-scan\"]\n}",
            output_preview: "Compiled 12-maker unit matrix (3.84M units) and 64-model retail price catalog.",
            task_count: 2,
            tasks: [
                AoTask { id: "r-1", title: "Spawn Web search and Competitor scan", tool_id: "delegate", tool_label: "Handoff", result: "2 sub-agents completed", status: AoAgentStatus.Done, start_ms: 1800, duration_ms: 9400, tokens: 18200 },
                AoTask { id: "r-2", title: "Normalize OEM unit volumes & currencies", tool_id: "web", tool_label: "Synthesizer", result: "12 makers reconciled in EUR", status: AoAgentStatus.Done, start_ms: 28000, duration_ms: 13500, tokens: 39800 },
                et, et,
            ],
            ctx_count: 2,
            context: [
                AoContextItem { name: "12-Maker Sales Matrix", meta: "3.84M units · verified", icon: kui::ProIcon.Database },
                AoContextItem { name: "OEM Channel Notes.md", meta: "9 retail networks", icon: kui::ProIcon.PageDoc },
                ec,
            ],
        },
        AoAgentMeta {
            id: "web-search", parent: 1, name: "Web search", role: "Research", role_upper: "RESEARCH",
            task: "Find 2025 sales figures for the twelve largest makers",
            model: "Gemini 3.8 Flash", maker: "gemini", tool_count: 1, tools: ["web", "", ""],
            init_status: AoAgentStatus.Done, start_ms: 2500, end_ms: 14500,
            tokens_in: 24600, tokens_out: 4400, tokens_cached: 8000, cost_cents: 2,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Query trade associations (CONEBI, ZIV, RAI) and press releases for 2025 unit shipments.",
            tool_payload: "{\n  \"tool\": \"web_search\",\n  \"queries\": [\"ZIV 2025 e-bike market share\", \"CONEBI European e-bike sales 2025\"]\n}",
            output_preview: "Ranked 42 candidate URLs; top 18 trade bulletins forwarded to Page reader.",
            task_count: 2,
            tasks: [
                AoTask { id: "ws-1", title: "Search ZIV, CONEBI & BOVAG trade bulletins", tool_id: "web", tool_label: "Web search", result: "42 results ranked", status: AoAgentStatus.Done, start_ms: 2800, duration_ms: 5600, tokens: 14200 },
                AoTask { id: "ws-2", title: "Filter primary disclosures for Page reader", tool_id: "web", tool_label: "Filter", result: "18 authoritative URLs", status: AoAgentStatus.Done, start_ms: 8800, duration_ms: 5200, tokens: 14800 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "18 Primary Source URLs", meta: "ZIV · CONEBI · Accell", icon: kui::ProIcon.Globe }, ec, ec],
        },
        AoAgentMeta {
            id: "page-reader", parent: 2, name: "Page reader", role: "Research", role_upper: "RESEARCH",
            task: "Read the 18 best sources in full and pull the numbers",
            model: "Gemini 3.8 Flash", maker: "gemini", tool_count: 1, tools: ["fetch", "", ""],
            init_status: AoAgentStatus.Done, start_ms: 6200, end_ms: 13300,
            tokens_in: 38100, tokens_out: 5900, tokens_cached: 16400, cost_cents: 4,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Fetch full HTML/PDF bodies of the 18 selected sources and extract exact unit tables.",
            tool_payload: "{\n  \"tool\": \"fetch_pages\",\n  \"concurrency\": 6,\n  \"urls_count\": 18\n}",
            output_preview: "Extracted 94 cited figures across Germany, Netherlands, France, and Belgium.",
            task_count: 2,
            tasks: [
                AoTask { id: "pr-1", title: "Fetch 18 trade PDFs & press releases", tool_id: "fetch", tool_label: "Page reader", result: "18/18 fetched (0 errors)", status: AoAgentStatus.Done, start_ms: 6400, duration_ms: 3800, tokens: 24000 },
                AoTask { id: "pr-2", title: "Extract unit shipment tables with quotes", tool_id: "cite", tool_label: "Extractor", result: "94 figures extracted", status: AoAgentStatus.Done, start_ms: 10300, duration_ms: 2800, tokens: 20000 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "Extracted Quotes.json", meta: "94 verbatim citations", icon: kui::ProIcon.Code }, ec, ec],
        },
        AoAgentMeta {
            id: "competitor-scan", parent: 1, name: "Competitor scan", role: "Research", role_upper: "RESEARCH",
            task: "Compare price, range and channels across nine makers",
            model: "GPT-6 Mini", maker: "openai", tool_count: 2, tools: ["web", "code", ""],
            init_status: AoAgentStatus.Done, start_ms: 3000, end_ms: 39000,
            tokens_in: 34800, tokens_out: 7200, tokens_cached: 14000, cost_cents: 5,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Map commuter, trekking, and cargo specs plus DTC vs dealer share across 9 leading brands.",
            tool_payload: "{\n  \"tool\": \"compare_matrix\",\n  \"makers\": [\"Riese & Müller\", \"Cube\", \"Gazelle\", \"Canyon\", \"VanMoof\", \"Cowboy\", \"Kalkhoff\", \"Moustache\", \"Specialized\"]\n}",
            output_preview: "Dealer networks still drive 74% of €3,200+ trekking volume; DTC leads urban lightweight.",
            task_count: 2,
            tasks: [
                AoTask { id: "cs-1", title: "Map dealer vs DTC channel split", tool_id: "web", tool_label: "Web search", result: "9 brands profiled", status: AoAgentStatus.Done, start_ms: 3500, duration_ms: 16000, tokens: 21400 },
                AoTask { id: "cs-2", title: "Benchmark battery Wh & mid-drive motors", tool_id: "code", tool_label: "Python", result: "Bosch 68% share in €3k+ tier", status: AoAgentStatus.Done, start_ms: 21000, duration_ms: 17200, tokens: 20600 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "Channel Split Matrix", meta: "9 OEMs · DTC vs IBD", icon: kui::ProIcon.Database }, ec, ec],
        },
        AoAgentMeta {
            id: "pricing-scraper", parent: 4, name: "Pricing scraper", role: "Research", role_upper: "RESEARCH",
            task: "Collect list prices for 64 models from the makers' shops",
            model: "Gemini 3.8 Flash", maker: "gemini", tool_count: 2, tools: ["fetch", "code", ""],
            init_status: AoAgentStatus.Done, start_ms: 5200, end_ms: 22200,
            tokens_in: 29400, tokens_out: 4600, tokens_cached: 11200, cost_cents: 3,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Scrape current EUR MSRP and promo discounts across 64 flagship 2025 e-bike SKUs.",
            tool_payload: "{\n  \"tool\": \"scrape_catalog\",\n  \"models\": 64,\n  \"region\": \"DE/NL/FR\"\n}",
            output_preview: "Median MSRP €3,490 (-4.2% YoY); cargo tier median €5,190.",
            task_count: 2,
            tasks: [
                AoTask { id: "ps-1", title: "Crawl 64 product pages in DE/NL stores", tool_id: "fetch", tool_label: "Page reader", result: "64 SKUs parsed", status: AoAgentStatus.Done, start_ms: 5600, duration_ms: 10400, tokens: 19800 },
                AoTask { id: "ps-2", title: "Compute MSRP quartiles by frame category", tool_id: "code", tool_label: "Python", result: "4 tier medians exported", status: AoAgentStatus.Done, start_ms: 16200, duration_ms: 5600, tokens: 14200 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "64_Model_Prices.csv", meta: "EUR MSRP + promo delta", icon: kui::ProIcon.Database }, ec, ec],
        },
        AoAgentMeta {
            id: "data-analyst", parent: 0, name: "Data analyst", role: "Analysis", role_upper: "ANALYSIS",
            task: "Size the market and model its growth up to 2028",
            model: "GPT-6 Sol", maker: "openai", tool_count: 3, tools: ["sql", "code", "chart"],
            init_status: AoAgentStatus.Done, start_ms: 12800, end_ms: 71800,
            tokens_in: 64200, tokens_out: 13800, tokens_cached: 31000, cost_cents: 31,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Reconcile top-down country registrations with bottom-up maker filings and project 2025–2028 CAGR.",
            tool_payload: "{\n  \"tool\": \"python_sandbox\",\n  \"script\": \"forecast_eu_ebike_2028.py\"\n}",
            output_preview: "2025 EU27+UK market sized at €11.8B (5.42M units), 7.6% CAGR through 2028 (€14.7B).",
            task_count: 3,
            tasks: [
                AoTask { id: "da-1", title: "Coordinate Filings reader & Market sizing", tool_id: "delegate", tool_label: "Handoff", result: "7 annual reports + 14 countries", status: AoAgentStatus.Done, start_ms: 13200, duration_ms: 18000, tokens: 26000 },
                AoTask { id: "da-2", title: "Run 2025–2028 base/bull/bear Monte Carlo", tool_id: "code", tool_label: "Python", result: "7.6% base CAGR (R²=0.94)", status: AoAgentStatus.Done, start_ms: 48000, duration_ms: 14000, tokens: 31400 },
                AoTask { id: "da-3", title: "Validate margin recovery after inventory clear", tool_id: "sql", tool_label: "DuckDB", result: "Gross margin +210 bps in H2", status: AoAgentStatus.Done, start_ms: 62500, duration_ms: 8800, tokens: 20600 },
                et,
            ],
            ctx_count: 2,
            context: [
                AoContextItem { name: "EU27_Forecast_2028.parquet", meta: "3 scenarios · 14 countries", icon: kui::ProIcon.Database },
                AoContextItem { name: "6 Publication Charts", meta: "SVG vector series", icon: kui::ProIcon.UsageChart },
                ec,
            ],
        },
        AoAgentMeta {
            id: "filings-reader", parent: 6, name: "Filings reader", role: "Analysis", role_upper: "ANALYSIS",
            task: "Pull revenue and margins from seven annual reports",
            model: "Sonnet 5.5", maker: "claude", tool_count: 2, tools: ["doc", "sql", ""],
            init_status: AoAgentStatus.Done, start_ms: 13500, end_ms: 33500,
            tokens_in: 52000, tokens_out: 8400, tokens_cached: 29500, cost_cents: 19,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Parse FY24/H1-25 IFRS segment tables from Accell, Pon.Bike, Pierer Mobility, Shimano EU, Bosch eBike, Giant EU, and Merida.",
            tool_payload: "{\n  \"tool\": \"pdf_tables\",\n  \"filings\": 7,\n  \"metrics\": [\"revenue_eur\", \"ebitda_margin\", \"inventory_days\"]\n}",
            output_preview: "Extracted IFRS segment revenue and inventory-days trend across all 7 public filings.",
            task_count: 2,
            tasks: [
                AoTask { id: "fr-1", title: "Parse 7 IFRS annual & interim PDFs", tool_id: "doc", tool_label: "PDF parser", result: "31 financial tables", status: AoAgentStatus.Done, start_ms: 14000, duration_ms: 11200, tokens: 38400 },
                AoTask { id: "fr-2", title: "Standardize EUR segment margins", tool_id: "sql", tool_label: "DuckDB", result: "7/7 issuers normalized", status: AoAgentStatus.Done, start_ms: 25600, duration_ms: 7500, tokens: 22000 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "IFRS_Segment_Margins.sql", meta: "7 issuers · FY22–FY25", icon: kui::ProIcon.Database }, ec, ec],
        },
        AoAgentMeta {
            id: "market-sizing", parent: 6, name: "Market sizing", role: "Analysis", role_upper: "ANALYSIS",
            task: "Estimate the 2025 market size for each country",
            model: "GPT-6 Mini", maker: "openai", tool_count: 2, tools: ["sql", "code", ""],
            init_status: AoAgentStatus.Done, start_ms: 34000, end_ms: 59000,
            tokens_in: 26500, tokens_out: 5500, tokens_cached: 12000, cost_cents: 4,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Combine national cycling federation counts with ASP tiers for DE, NL, FR, BE, AT, IT, CH, ES, DK, SE, PL, UK.",
            tool_payload: "{\n  \"tool\": \"python_sandbox\",\n  \"countries\": 12,\n  \"output\": \"country_tam_2025.json\"\n}",
            output_preview: "DE leads at 2.05M units (€5.1B), followed by NL (0.71M) and FR (0.68M).",
            task_count: 2,
            tasks: [
                AoTask { id: "ms-1", title: "Join federation unit series with country ASP", tool_id: "sql", tool_label: "DuckDB", result: "12 country rows built", status: AoAgentStatus.Done, start_ms: 34600, duration_ms: 13400, tokens: 17200 },
                AoTask { id: "ms-2", title: "Cross-check import/export Eurostat CN 871160", tool_id: "code", tool_label: "Python", result: "Variance < 1.8%", status: AoAgentStatus.Done, start_ms: 48500, duration_ms: 10100, tokens: 14800 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "country_tam_2025.json", meta: "12 European markets", icon: kui::ProIcon.Code }, ec, ec],
        },
        AoAgentMeta {
            id: "chart-builder", parent: 6, name: "Chart builder", role: "Analysis", role_upper: "ANALYSIS",
            task: "Draw the six charts for the report",
            model: "Sonnet 5.5", maker: "claude", tool_count: 2, tools: ["chart", "code", ""],
            init_status: AoAgentStatus.Done, start_ms: 59300, end_ms: 70300,
            tokens_in: 19200, tokens_out: 4800, tokens_cached: 7400, cost_cents: 8,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Render 6 publication-grade charts: country TAM, OEM share, price vs battery Wh, channel mix, inventory days, and 2028 forecast.",
            tool_payload: "{\n  \"tool\": \"render_charts\",\n  \"count\": 6,\n  \"format\": \"svg\"\n}",
            output_preview: "Rendered Fig 1–Fig 6 with consistent monochrome + accent palette.",
            task_count: 2,
            tasks: [
                AoTask { id: "cb-1", title: "Generate Fig 1–3 (TAM, OEM share, pricing)", tool_id: "chart", tool_label: "Charting", result: "3 SVG figures exported", status: AoAgentStatus.Done, start_ms: 59600, duration_ms: 5200, tokens: 12100 },
                AoTask { id: "cb-2", title: "Generate Fig 4–6 (channels, inventory, 2028)", tool_id: "chart", tool_label: "Charting", result: "3 SVG figures exported", status: AoAgentStatus.Done, start_ms: 65000, duration_ms: 5000, tokens: 11900 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "Figures 1–6 Bundle", meta: "6 vector charts", icon: kui::ProIcon.UsageChart }, ec, ec],
        },
        AoAgentMeta {
            id: "writer", parent: 0, name: "Writer", role: "Writing", role_upper: "WRITING",
            task: "Draft the report from the findings and the charts",
            model: "Opus 5.5", maker: "claude", tool_count: 3, tools: ["doc", "cite", "delegate"],
            init_status: AoAgentStatus.Waiting, start_ms: 44000, end_ms: -1,
            tokens_in: 46800, tokens_out: 11200, tokens_cached: 22000, cost_cents: 34,
            ask: "Publish draft to shared Research folder and notify #product-strategy?",
            error: "", retry_of: -1,
            prompt_input: "Synthesize executive summary and 6 analytical chapters with inline source citations and embedded Fig 1–6.",
            tool_payload: "{\n  \"tool\": \"request_approval\",\n  \"scope\": \"research/Q4-EU-Ebike-Report.md\",\n  \"notify\": \"#product-strategy\"\n}",
            output_preview: "Executive summary & section structure ready · waiting for permission to write shared report file.",
            task_count: 3,
            tasks: [
                AoTask { id: "w-1", title: "Generate six-section report architecture", tool_id: "delegate", tool_label: "Outline", result: "6 sections + exec summary", status: AoAgentStatus.Done, start_ms: 44500, duration_ms: 7700, tokens: 14600 },
                AoTask { id: "w-2", title: "Draft Executive Summary & key takeaways", tool_id: "doc", tool_label: "Document", result: "1,120 words · 19 citations", status: AoAgentStatus.Done, start_ms: 53000, duration_ms: 21000, tokens: 28400 },
                AoTask { id: "w-3", title: "Confirm shared folder write permission", tool_id: "cite", tool_label: "Approval", result: "Awaiting operator decision", status: AoAgentStatus.Waiting, start_ms: 75000, duration_ms: 20000, tokens: 15000 },
                et,
            ],
            ctx_count: 2,
            context: [
                AoContextItem { name: "Executive Summary Draft.md", meta: "1,120 words", icon: kui::ProIcon.PageDoc },
                AoContextItem { name: "Citation Ledger", meta: "94 source anchors", icon: kui::ProIcon.Note },
                ec,
            ],
        },
        AoAgentMeta {
            id: "outline", parent: 10, name: "Outline", role: "Writing", role_upper: "WRITING",
            task: "Outline six sections and the executive summary",
            model: "Sonnet 5.5", maker: "claude", tool_count: 1, tools: ["doc", "", ""],
            init_status: AoAgentStatus.Done, start_ms: 44500, end_ms: 52200,
            tokens_in: 12400, tokens_out: 2600, tokens_cached: 6200, cost_cents: 5,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Structure a 6-part institutional market report mapping every chart and table to a thesis claim.",
            tool_payload: "{\n  \"tool\": \"write_outline\",\n  \"sections\": 6\n}",
            output_preview: "1. Demand Reset · 2. Maker Share · 3. Pricing Tiers · 4. Retail vs DTC · 5. Margin Recovery · 6. 2028 Outlook.",
            task_count: 1,
            tasks: [
                AoTask { id: "ol-1", title: "Structure 6 chapters & chart placements", tool_id: "doc", tool_label: "Outliner", result: "Outline approved by Writer", status: AoAgentStatus.Done, start_ms: 44800, duration_ms: 7200, tokens: 15000 },
                et, et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "Report_Outline_v1.md", meta: "6 sections · 6 figures", icon: kui::ProIcon.PageDoc }, ec, ec],
        },
        AoAgentMeta {
            id: "section-drafter", parent: 10, name: "Section drafter", role: "Writing", role_upper: "WRITING",
            task: "Write sections 1–6 with a citation for every number",
            model: "Sonnet 5.5", maker: "claude", tool_count: 2, tools: ["doc", "cite", ""],
            init_status: AoAgentStatus.Queued, start_ms: -1, end_ms: -1,
            tokens_in: 0, tokens_out: 0, tokens_cached: 0, cost_cents: 0,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Queued behind Writer's folder permission check to write full sections 1–6.",
            tool_payload: "{\n  \"status\": \"queued\",\n  \"blocked_by\": \"writer\"\n}",
            output_preview: "Waiting for Writer approval before streaming sections 1–6.",
            task_count: 1,
            tasks: [
                AoTask { id: "sd-1", title: "Draft chapters 1–6 with inline citations", tool_id: "doc", tool_label: "Document", result: "Queued on Writer", status: AoAgentStatus.Queued, start_ms: 0, duration_ms: 0, tokens: 0 },
                et, et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "Report_Outline_v1.md", meta: "Upstream blueprint", icon: kui::ProIcon.PageDoc }, ec, ec],
        },
        AoAgentMeta {
            id: "fact-checker", parent: 0, name: "Fact-checker", role: "Review", role_upper: "REVIEW",
            task: "Check every number and quote in the findings",
            model: "Sonnet 5.5", maker: "claude", tool_count: 3, tools: ["fetch", "cite", "delegate"],
            init_status: AoAgentStatus.Running, start_ms: 72000, end_ms: -1,
            tokens_in: 14200, tokens_out: 3400, tokens_cached: 6800, cost_cents: 9,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Cross-verify all 58 quantitative claims and direct quotes against primary PDFs and trade releases.",
            tool_payload: "{\n  \"tool\": \"verify_claims\",\n  \"total_claims\": 58,\n  \"verified_so_far\": 49\n}",
            output_preview: "49/58 claims verified; retrying remaining 9 after upstream rate limit.",
            task_count: 2,
            tasks: [
                AoTask { id: "fc-1", title: "Extract 58 numerical assertions from draft", tool_id: "cite", tool_label: "Extractor", result: "58 claims indexed", status: AoAgentStatus.Done, start_ms: 72400, duration_ms: 4200, tokens: 7800 },
                AoTask { id: "fc-2", title: "Supervise source-check batch & backoff retry", tool_id: "delegate", tool_label: "Retry supervisor", result: "49/58 verified", status: AoAgentStatus.Running, start_ms: 77000, duration_ms: 18000, tokens: 9800 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "Claim_Audit_Log.json", meta: "49/58 verified", icon: kui::ProIcon.Shield }, ec, ec],
        },
        AoAgentMeta {
            id: "claim-check", parent: 13, name: "Claim check", role: "Review", role_upper: "REVIEW",
            task: "Check 58 claims against their sources",
            model: "GPT-6 Mini", maker: "openai", tool_count: 2, tools: ["fetch", "cite", ""],
            init_status: AoAgentStatus.Failed, start_ms: 73000, end_ms: 81500,
            tokens_in: 6400, tokens_out: 1100, tokens_cached: 2000, cost_cents: 3,
            ask: "",
            error: "HTTP 429 rate limit on ZIV archive endpoint after verifying 41 of 58 claims.",
            retry_of: -1,
            prompt_input: "Verify claims 1..58 against cached source snapshots and live archive endpoints.",
            tool_payload: "{\n  \"tool\": \"verify_source_batch\",\n  \"batch_size\": 58,\n  \"failed_at\": 42\n}",
            output_preview: "41 claims confirmed; aborted on claim #42 with HTTP 429 Too Many Requests.",
            task_count: 2,
            tasks: [
                AoTask { id: "cc-1", title: "Verify claims 1–41 against primary filings", tool_id: "cite", tool_label: "Verifier", result: "41 matched verbatim", status: AoAgentStatus.Done, start_ms: 73200, duration_ms: 5600, tokens: 5400 },
                AoTask { id: "cc-2", title: "Fetch ZIV archive table for claims 42–58", tool_id: "fetch", tool_label: "Page reader", result: "429 Too Many Requests", status: AoAgentStatus.Failed, start_ms: 79000, duration_ms: 2500, tokens: 2100 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "Failed Batch #42–58", meta: "17 claims remaining", icon: kui::ProIcon.AlertTriangle }, ec, ec],
        },
        AoAgentMeta {
            id: "claim-check-retry", parent: 13, name: "Claim check · retry", role: "Review · retry", role_upper: "REVIEW · RETRY",
            task: "Check the 17 claims that are left, with backoff",
            model: "GPT-6 Mini", maker: "openai", tool_count: 3, tools: ["fetch", "cite", "code"],
            init_status: AoAgentStatus.Running, start_ms: 83000, end_ms: -1,
            tokens_in: 2200, tokens_out: 500, tokens_cached: 1100, cost_cents: 1,
            ask: "", error: "", retry_of: 14,
            prompt_input: "Verify remaining claims 42..58 with 600ms exponential backoff and local PDF cache fallback.",
            tool_payload: "{\n  \"tool\": \"verify_source_batch\",\n  \"claims\": \"42..58\",\n  \"backoff_ms\": 600\n}",
            output_preview: "8 of 17 remaining claims verified (0 discrepancies found so far).",
            task_count: 2,
            tasks: [
                AoTask { id: "ccr-1", title: "Verify claims 42–49 from cached PDFs", tool_id: "cite", tool_label: "Verifier", result: "8/17 verified", status: AoAgentStatus.Done, start_ms: 83400, duration_ms: 5800, tokens: 1600 },
                AoTask { id: "ccr-2", title: "Verify claims 50–58 with 600ms backoff", tool_id: "fetch", tool_label: "Page reader", result: "Checking claim 51/58…", status: AoAgentStatus.Running, start_ms: 89400, duration_ms: 5600, tokens: 1100 },
                et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "Retry Policy", meta: "Exponential backoff · 600ms", icon: kui::ProIcon.Refresh }, ec, ec],
        },
        AoAgentMeta {
            id: "reviewer", parent: 0, name: "Reviewer", role: "Review", role_upper: "REVIEW",
            task: "Read the draft end to end and sign it off",
            model: "Opus 5.5", maker: "claude", tool_count: 1, tools: ["doc", "", ""],
            init_status: AoAgentStatus.Queued, start_ms: -1, end_ms: -1,
            tokens_in: 0, tokens_out: 0, tokens_cached: 0, cost_cents: 0,
            ask: "", error: "", retry_of: -1,
            prompt_input: "Perform final editorial and numerical consistency sign-off once Writer and Fact-checker complete.",
            tool_payload: "{\n  \"status\": \"queued\",\n  \"depends_on\": [\"writer\", \"fact-checker\"]\n}",
            output_preview: "Queued until all six report sections and 58 claim checks complete.",
            task_count: 1,
            tasks: [
                AoTask { id: "rv-1", title: "End-to-end coherence & executive sign-off", tool_id: "doc", tool_label: "Editorial review", result: "Queued", status: AoAgentStatus.Queued, start_ms: 0, duration_ms: 0, tokens: 0 },
                et, et, et,
            ],
            ctx_count: 1,
            context: [AoContextItem { name: "Sign-off Rubric.md", meta: "Accuracy · tone · citations", icon: kui::ProIcon.Shield }, ec, ec],
        },
    ]
}

fn default_events() -> AoEvent[12] {
    [
        AoEvent { at_ms: 0, agent_idx: 0, agent_name: "Orchestrator", kind: AoEventKind.Start, text: "Started run_8f3a2c on Market research" },
        AoEvent { at_ms: 1200, agent_idx: 1, agent_name: "Researcher", kind: AoEventKind.Handoff, text: "Orchestrator delegated European OEM sales & pricing scan" },
        AoEvent { at_ms: 12800, agent_idx: 6, agent_name: "Data analyst", kind: AoEventKind.Handoff, text: "Orchestrator delegated 2025–2028 market sizing & IFRS margin model" },
        AoEvent { at_ms: 13300, agent_idx: 3, agent_name: "Page reader", kind: AoEventKind.Done, text: "Extracted 94 unit figures from 18 primary trade bulletins" },
        AoEvent { at_ms: 33500, agent_idx: 7, agent_name: "Filings reader", kind: AoEventKind.Tool, text: "Parsed segment revenue & inventory days across 7 annual reports" },
        AoEvent { at_ms: 42200, agent_idx: 1, agent_name: "Researcher", kind: AoEventKind.Done, text: "Completed 12-maker unit matrix and 64-model retail price catalog" },
        AoEvent { at_ms: 44000, agent_idx: 10, agent_name: "Writer", kind: AoEventKind.Handoff, text: "Orchestrator handed merged tables & 6 charts to Writer" },
        AoEvent { at_ms: 70300, agent_idx: 9, agent_name: "Chart builder", kind: AoEventKind.Done, text: "Rendered Figures 1–6 in publication vector format" },
        AoEvent { at_ms: 71800, agent_idx: 6, agent_name: "Data analyst", kind: AoEventKind.Done, text: "Sized 2025 EU market at €11.8B (7.6% CAGR through 2028)" },
        AoEvent { at_ms: 75000, agent_idx: 10, agent_name: "Writer", kind: AoEventKind.Approval, text: "Waiting for approval: Publish draft to shared Research folder?" },
        AoEvent { at_ms: 81500, agent_idx: 14, agent_name: "Claim check", kind: AoEventKind.Error, text: "HTTP 429 rate limit on ZIV archive endpoint at claim 42/58" },
        AoEvent { at_ms: 83000, agent_idx: 15, agent_name: "Claim check · retry", kind: AoEventKind.Retry, text: "Fact-checker spawned backoff retry for remaining 17 claims" },
    ]
}

fn effective_status(st: State, ag: AoAgentMeta, idx: i64) -> AoAgentStatus {
    var s = ag.init_status;
    if idx == 10 {
        if st.writer_decision == 1 { s = AoAgentStatus.Running; }
        else if st.writer_decision == 2 { s = AoAgentStatus.Stopped; }
    } else if idx == 12 {
        if st.writer_decision == 1 { s = AoAgentStatus.Running; }
        else if st.writer_decision == 2 { s = AoAgentStatus.Stopped; }
    }
    if st.stopped {
        match s {
            Running => { return AoAgentStatus.Stopped; },
            Waiting => { return AoAgentStatus.Stopped; },
            Queued => { return AoAgentStatus.Stopped; },
            _ => {},
        }
    }
    s
}

fn effective_start_ms(st: State, ag: AoAgentMeta, idx: i64) -> i64 {
    if idx == 12 && st.writer_decision == 1 { return 95000; }
    ag.start_ms
}

fn effective_end_ms(st: State, ag: AoAgentMeta, idx: i64, now_ms: i64) -> i64 {
    if idx == 10 && st.writer_decision == 2 { return now_ms; }
    if st.stopped && ag.start_ms >= 0 && ag.end_ms < 0 { return now_ms; }
    ag.end_ms
}

fn fmt_clock(ms: i64) -> u8[>..] {
    let secs = ms / 1000;
    let mins = secs / 60;
    let rem = secs % 60;
    let mp = if mins < 10 { str("0", mins) } else { str(mins) };
    let rp = if rem < 10 { str("0", rem) } else { str(rem) };
    str(mp, ":", rp)
}

fn fmt_dur(ms: i64) -> u8[>..] {
    if ms < 10000 {
        let tenths = (ms + 50) / 100;
        let whole = tenths / 10;
        let frac = tenths % 10;
        if frac == 0 { return str(whole, "s"); }
        return str(whole, ".", frac, "s");
    }
    let secs = (ms + 500) / 1000;
    if secs < 60 { return str(secs, "s"); }
    let mins = secs / 60;
    let rem = secs % 60;
    if rem == 0 { return str(mins, "m"); }
    str(mins, "m ", rem, "s")
}

fn fmt_tokens(n: i64) -> u8[>..] {
    if n <= 0 { return str("–"); }
    if n >= 1000000 {
        let tenths = (n + 50000) / 100000;
        return str(tenths / 10, ".", tenths % 10, "M");
    }
    if n >= 1000 {
        let tenths = (n + 50) / 100;
        return str(tenths / 10, ".", tenths % 10, "K");
    }
    str(n)
}

fn fmt_usd(cents: i64) -> u8[>..] {
    if cents <= 0 { return str("–"); }
    let d = cents / 100;
    let c = cents % 100;
    if c < 10 { return str("$", d, ".0", c); }
    str("$", d, ".", c)
}

fn branch_cost_cents(agents: AoAgentMeta[17], root_idx: i64) -> i64 {
    var total = agents[root_idx].cost_cents;
    for i in 0..AGENT_COUNT {
        if i == root_idx { continue; }
        var cur = agents[i].parent;
        var under = false;
        for _step in 0..6 {
            if cur < 0 { break; }
            if cur == root_idx { under = true; break; }
            cur = agents[cur].parent;
        }
        if under { total += agents[i].cost_cents; }
    }
    total
}

fn is_in_lineage(agents: AoAgentMeta[17], sel: i64, idx: i64) -> bool {
    if sel < 0 || sel == idx { return true; }
    // Check if idx is descendant of sel
    var cur = agents[idx].parent;
    for _step in 0..6 {
        if cur < 0 { break; }
        if cur == sel { return true; }
        cur = agents[cur].parent;
    }
    // Check if idx is ancestor of sel
    cur = agents[sel].parent;
    for _step in 0..6 {
        if cur < 0 { break; }
        if cur == idx { return true; }
        cur = agents[cur].parent;
    }
    false
}

fn layout_tree(agents: AoAgentMeta[17]) -> PosNode[17], f32, f32 {
    var xs: f32[17] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    var ys: f32[17] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    var depths: i64[17] = [0, 1, 2, 3, 2, 3, 1, 2, 2, 2, 1, 2, 2, 1, 2, 2, 1];

    // Exact 5 top-level branch columns matching upstream layout_agent_tree DFS
    let branches: i64[5] = [1, 6, 10, 13, 16];
    let branch_slots: i64[5] = [5, 4, 3, 3, 1];
    let branch_members: i64[16] = [
        1, 2, 3, 4, 5,
        6, 7, 8, 9,
        10, 11, 12,
        13, 14, 15,
        16,
    ];
    let branch_offsets: i64[5] = [0, 5, 9, 12, 15];

    var cursor_x: f32 = 0.0;
    var max_bottom: f32 = CARD_H;
    var first_col_cx: f32 = 0.0;
    var last_col_cx: f32 = 0.0;

    for bi in 0..5 {
        let col_x = cursor_x;
        let col_cx = col_x + CARD_W * 0.5;
        if bi == 0 { first_col_cx = col_cx; }
        last_col_cx = col_cx;
        var col_max_right = col_x + CARD_W;
        let off = branch_offsets[bi];
        let cnt = branch_slots[bi];
        for r in 0..cnt {
            let idx = branch_members[off + r];
            let d = depths[idx];
            let x = col_x + (d - 1) * 28.0;
            let y = 182.0 + r * 150.0;
            if x + CARD_W > col_max_right { col_max_right = x + CARD_W; }
            if y + CARD_H > max_bottom { max_bottom = y + CARD_H; }
            xs[idx] = x;
            ys[idx] = y;
        }
        cursor_x = col_max_right + 20.0;
    }

    let root_x = max(0.0, (first_col_cx + last_col_cx) * 0.5 - CARD_W * 0.5);
    xs[0] = root_x;
    ys[0] = 0.0;

    var out: PosNode[17] = [
        PosNode { index: 0, depth: 0, x: 0.0, y: 0.0 },
        PosNode { index: 1, depth: 1, x: 0.0, y: 0.0 },
        PosNode { index: 2, depth: 2, x: 0.0, y: 0.0 },
        PosNode { index: 3, depth: 3, x: 0.0, y: 0.0 },
        PosNode { index: 4, depth: 2, x: 0.0, y: 0.0 },
        PosNode { index: 5, depth: 3, x: 0.0, y: 0.0 },
        PosNode { index: 6, depth: 1, x: 0.0, y: 0.0 },
        PosNode { index: 7, depth: 2, x: 0.0, y: 0.0 },
        PosNode { index: 8, depth: 2, x: 0.0, y: 0.0 },
        PosNode { index: 9, depth: 2, x: 0.0, y: 0.0 },
        PosNode { index: 10, depth: 1, x: 0.0, y: 0.0 },
        PosNode { index: 11, depth: 2, x: 0.0, y: 0.0 },
        PosNode { index: 12, depth: 2, x: 0.0, y: 0.0 },
        PosNode { index: 13, depth: 1, x: 0.0, y: 0.0 },
        PosNode { index: 14, depth: 2, x: 0.0, y: 0.0 },
        PosNode { index: 15, depth: 2, x: 0.0, y: 0.0 },
        PosNode { index: 16, depth: 1, x: 0.0, y: 0.0 },
    ];
    var world_w: f32 = CARD_W;
    for i in 0..AGENT_COUNT {
        out[i] = PosNode { index: i, depth: depths[i], x: xs[i], y: ys[i] };
        if xs[i] + CARD_W > world_w { world_w = xs[i] + CARD_W; }
    }
    return out, world_w, max_bottom;
}

fn render_status_chip(ui: kui_ui::Ui&, status: AoAgentStatus, scale: f32, p: kui::ProPalette) -> kui_ui::El {
    let run_bg = if p.dark { kgpui::hsla(212.0 / 360.0, 1.0, 0.50, 0.23) } else { kgpui::hsla(205.0 / 360.0, 1.0, 0.48, 0.10) };
    let bg_c = match status {
        Running => run_bg,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    };
    let fg_c = match status {
        Running => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        _ => p.muted,
    };
    let word = match status {
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Queued => kui::tr(ui, "Queued", "排队中"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
    };
    let h = max(15.0, min(20.0, 20.0 * scale));
    let fs = max(9.0, min(11.0, 11.0 * scale));
    let ic_s = max(8.5, min(11.0, 11.0 * scale));

    let glyph = match status {
        Running => kui::pro_progress_ring(ui, 0.36, ic_s, fg_c),
        Waiting => kui::pro_icon(ui, kui::ProIcon.Clock, ic_s, fg_c),
        Done => kui::pro_icon(ui, kui::ProIcon.Check, ic_s, fg_c),
        Failed => kui::pro_icon(ui, kui::ProIcon.AlertTriangle, ic_s, fg_c),
        Queued => kui_ui::svg_el(ui, DASHED_RING_SVG, ic_s, 24.0, fg_c),
        Stopped => kui_ui::svg_el(ui, STOP_SQUARE_SVG, ic_s, 24.0, fg_c),
    };

    kui_ui::div(ui)
        .h(h).px_pad(max(4.0, min(6.0, 5.5 * scale))).flex_none()
        .rounded(max(4.0, min(5.0, 5.0 * scale))).bg(bg_c)
        .flex_row().items_center().gap(max(2.5, min(4.0, 4.0 * scale)))
        .child(glyph)
        .child(kui_ui::text_el(ui, word).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

fn draw_ortho_link(dl: kui_ui::DrawList&, x0: f32, y0: f32, x1: f32, y1: f32, x2: f32, y2: f32, x3: f32, y3: f32, four_pts: bool, corner_r: f32, stroke_w: f32, col: kgpui::Hsla) {
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(x0, y0));
    if four_pts {
        // 4 points: (x0,y0) -> (x1,y1) -> (x2,y2) -> (x3,y3)
        let r1 = min(corner_r, min(abs(y1 - y0) * 0.45, abs(x2 - x1) * 0.45));
        if r1 > 0.8 && abs(x2 - x1) > 1.0 {
            let sx = if x2 > x1 { 1.0 } else { -1.0 };
            let sy = if y1 > y0 { 1.0 } else { -1.0 };
            pb.line_to(kui_ui::point(x1, y1 - sy * r1));
            pb.quad_to(kui_ui::point(x1, y1), kui_ui::point(x1 + sx * r1, y1));
        } else {
            pb.line_to(kui_ui::point(x1, y1));
        }
        let r2 = min(corner_r, min(abs(x2 - x1) * 0.45, abs(y3 - y2) * 0.45));
        if r2 > 0.8 && abs(x2 - x1) > 1.0 {
            let sx = if x2 > x1 { 1.0 } else { -1.0 };
            let sy = if y3 > y2 { 1.0 } else { -1.0 };
            pb.line_to(kui_ui::point(x2 - sx * r2, y2));
            pb.quad_to(kui_ui::point(x2, y2), kui_ui::point(x2, y2 + sy * r2));
        } else {
            pb.line_to(kui_ui::point(x2, y2));
        }
        pb.line_to(kui_ui::point(x3, y3));
    } else {
        // 3 points: (x0,y0) -> (x1,y1) -> (x2,y2)
        let r1 = min(corner_r, min(abs(y1 - y0) * 0.45, abs(x2 - x1) * 0.45));
        if r1 > 0.8 {
            let sy = if y1 > y0 { 1.0 } else { -1.0 };
            let sx = if x2 > x1 { 1.0 } else { -1.0 };
            pb.line_to(kui_ui::point(x1, y1 - sy * r1));
            pb.quad_to(kui_ui::point(x1, y1), kui_ui::point(x1 + sx * r1, y1));
        } else {
            pb.line_to(kui_ui::point(x1, y1));
        }
        pb.line_to(kui_ui::point(x2, y2));
    }
    pb.stroke_into(dl, stroke_w, col, true);
}

fn draw_backdrop_canvas(
    ui: kui_ui::Ui&,
    st: State,
    agents: AoAgentMeta[17],
    nodes: PosNode[17],
    vp_w: f32,
    vp_h: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    let zoom = st.zoom;
    let pan_x = st.pan_x;
    let pan_y = st.pan_y;
    let flowing = !st.paused && !st.stopped;
    let panel_open = st.selected_agent >= 0;

    // 1. Dot grid
    let dot_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.14) };
    let step = max(14.0, min(32.0, 22.0 * zoom));
    var gx = pan_x;
    while gx >= step { gx -= step; }
    while gx < 0.0 { gx += step; }
    var gy_start = pan_y;
    while gy_start >= step { gy_start -= step; }
    while gy_start < 0.0 { gy_start += step; }
    var pb = kui_ui::PathBuilder { .. };
    var x_cur = gx;
    while x_cur < vp_w {
        var y_cur = gy_start;
        while y_cur < vp_h {
            pb.reset();
            pb.add_rect(x_cur, y_cur, 1.5, 1.5);
            pb.fill_into(dl, dot_c);
            y_cur += step;
        }
        x_cur += step;
    }

    // 2. Orthogonal rounded connector links
    let link_rest_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.17) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.16) };
    let link_flow_c = if p.dark { p.blue.opacity(0.65) } else { kui_ui::rgb(0x0070d6).opacity(0.55) };
    let link_muted_c = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };
    let corner_r = 9.0 * zoom;

    let dot_r = max(2.5, min(4.0, 3.5 * zoom));
    let inner_r = max(1.0, dot_r - 1.5);

    for pi in 0..AGENT_COUNT {
        let pnode = nodes[pi];
        var has_child = false;
        for ci in 0..AGENT_COUNT {
            if agents[ci].parent != pi { continue; }
            has_child = true;
            let cnode = nodes[ci];
            let cst = effective_status(st, agents[ci], ci);
            let is_muted = match cst { Queued => true, Stopped => true, _ => false };
            let is_flow = (match cst { Running => true, _ => false }) && flowing;
            let faded = panel_open && !is_in_lineage(agents, st.selected_agent, ci);

            var col = if is_muted { link_muted_c } else if is_flow { link_flow_c } else { link_rest_c };
            if faded { col = col.opacity(col.a * 0.35); }
            let sw = if is_flow { 1.9 } else { 1.5 };

            if pnode.depth == 0 {
                let sx = pan_x + (pnode.x + CARD_W * 0.5) * zoom;
                let sy = pan_y + (pnode.y + CARD_H) * zoom;
                let mid_y = pan_y + 131.0 * zoom;
                let tx = pan_x + (cnode.x + CARD_W * 0.5) * zoom;
                let ty = pan_y + cnode.y * zoom;
                draw_ortho_link(dl, sx, sy, sx, mid_y, tx, mid_y, tx, ty, true, corner_r, sw, col);
            } else {
                let sx = pan_x + (pnode.x + 18.0) * zoom;
                let sy = pan_y + (pnode.y + CARD_H) * zoom;
                let tx = pan_x + cnode.x * zoom;
                let ty = pan_y + (cnode.y + 24.0) * zoom;
                draw_ortho_link(dl, sx, sy, sx, ty, tx, ty, 0.0, 0.0, false, corner_r, sw, col);
            }
        }
        if has_child {
            let jx = pan_x + (if pnode.depth == 0 { pnode.x + CARD_W * 0.5 } else { pnode.x + 18.0 }) * zoom;
            let jy = pan_y + (pnode.y + CARD_H) * zoom;
            let pfaded = panel_open && !is_in_lineage(agents, st.selected_agent, pi);
            let jc = if pfaded { link_rest_c.opacity(link_rest_c.a * 0.35) } else { link_rest_c };
            pb.reset();
            pb.add_circle(jx, jy, dot_r, 12);
            pb.fill_into(dl, jc);
            pb.reset();
            pb.add_circle(jx, jy, inner_r, 10);
            pb.fill_into(dl, p.card);
        }
    }

    kui_ui::canvas_el(ui, vp_w, vp_h, dl.vertices)
}

fn render_inspector(
    st: State&,
    ui: kui_ui::Ui&,
    agents: AoAgentMeta[17],
    now_ms: i64,
    p: kui::ProPalette,
    base: u64,
) -> kui_ui::El {
    let idx = st.selected_agent;
    let ag = agents[idx];
    let ag_status = effective_status(st, ag, idx);
    let b_cost = branch_cost_cents(agents, idx);
    let st_ms = effective_start_ms(st, ag, idx);
    let en_ms = effective_end_ms(st, ag, idx, now_ms);
    let dur_s: u8[>..] = if st_ms >= 0 {
        let e = if en_ms >= 0 { en_ms } else { now_ms };
        fmt_dur(if e > st_ms { e - st_ms } else { 0 })
    } else {
        str("–")
    };
    let well_bg = if p.dark { kui_ui::rgb(0x151518) } else { kui_ui::rgb(0xf6f6f7) };

    // Count children & context
    var child_cnt: i64 = 0;
    for ci in 0..AGENT_COUNT {
        if agents[ci].parent == idx { child_cnt += 1; }
    }
    let ctx_total = ag.ctx_count + child_cnt + (if ag.parent >= 0 { 1 } else { 0 });

    // Close button
    let close_btn, close_hit = kui::pro_icon_btn(ui, str(st.id_str, "-insp-close"), kui::ProIcon.Close, kui::tr(ui, "Close agent panel", "关闭详情面板"), 26.0, false);
    if close_hit { st.selected_agent = -1; }

    // Header
    let hdr = kui_ui::div(ui)
        .h(54.0).pl(12.0).pr(8.0).flex_none()
        .flex_row().items_center().gap(9.0)
        .child(kui::pro_app_tile(ui, ag.maker, 28.0))
        .child(
            kui_ui::div(ui).flex_1().min_w_0().flex_col()
                .child(kui_ui::text_el(ui, ag.name).text_size(13.0).font_medium().text_color(p.strong).truncate())
                .child(kui_ui::text_el(ui, str(ag.role, " · ", ag.model, " · ", fmt_tokens(ag.tokens_cached), " cached")).text_size(11.5).text_color(p.muted).truncate())
        )
        .child(render_status_chip(ui, ag_status, 0.95, p))
        .child(close_btn);

    // Inspector tabs
    let t_lbls: (const u8[:])[3] = [
        kui::tr(ui, "Tasks", "任务"),
        kui::tr(ui, "Context", "上下文"),
        kui::tr(ui, "Tools & I/O", "工具与载荷"),
    ];
    let t_cnts: i64[3] = [ag.task_count, ctx_total, ag.tool_count];
    let t_kinds: AoInspectorTab[3] = [AoInspectorTab.Tasks, AoInspectorTab.Context, AoInspectorTab.Payloads];
    var tabs_row = kui_ui::div(ui)
        .px_pad(10.0).pb(8.0).border_b_1().border_color(p.line).flex_none()
        .flex_row().items_center().gap(3.0);
    for ti in 0..3 {
        let tid = kui_ui::eid_index(base, 400 + ti);
        let active = match st.inspector_tab {
            Tasks => ti == 0,
            Context => ti == 1,
            Payloads => ti == 2,
        };
        if ui.was_clicked(tid) { st.inspector_tab = t_kinds[ti]; }
        tabs_row = tabs_row.child(
            kui_ui::div(ui).id_u64(tid).role(kgpui::Role.Tab).tab_index(0).selected(active)
                .h(26.0).px_pad(8.0).rounded(6.0).cursor_pointer().flex_none()
                .bg(if active { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, t_lbls[ti]).text_size(12.0).text_color(if active { p.ink } else { p.muted }).when(active) { it.font_medium() }.whitespace_nowrap())
                .child(kui_ui::text_el(ui, str(t_cnts[ti])).text_size(11.0).text_color(p.faint).whitespace_nowrap())
        );
    }

    var body = kui_ui::div(ui).flex_col().gap(12.0);
    match st.inspector_tab {
        Tasks => {
            body = body.child(kui_ui::text_el(ui, ag.task).text_size(12.5).line_height(19.0).text_color(p.ink));

            // Human-in-the-loop approval banner for Waiting agent
            let is_waiting = match ag_status { Waiting => true, _ => false };
            if is_waiting && ag.ask.len > 0 {
                let rej_btn, rej_hit = kui::pro_btn(ui, str(st.id_str, "-btn-rej"), kui::tr(ui, "Reject", "拒绝"), kui::ProBtnStyle.Secondary, 26.0);
                let app_btn, app_hit = kui::pro_btn_icon(ui, str(st.id_str, "-btn-app"), kui::ProIcon.Check, kui::tr(ui, "Approve", "批准继续"), kui::ProBtnStyle.Primary, 26.0);
                if rej_hit { st.writer_decision = 2; st.toast_idx = 1; }
                if app_hit { st.writer_decision = 1; st.toast_idx = 0; }
                body = body.child(
                    kui_ui::div(ui).p(11.0).rounded(8.0).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.30))
                        .flex_col().gap(9.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_start().gap(7.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Clock, 14.0, p.amber_ink))
                                .child(kui_ui::text_el(ui, ag.ask).text_size(12.0).line_height(17.5).text_color(p.ink).flex_1().min_w_0())
                        )
                        .child(
                            kui_ui::div(ui).flex_row().justify_end().gap(6.0)
                                .child(rej_btn)
                                .child(app_btn)
                        )
                );
            }

            // Failed banner + jump to retry branch
            let is_failed = match ag_status { Failed => true, _ => false };
            if is_failed && ag.error.len > 0 {
                var retry_idx: i64 = -1;
                for ri in 0..AGENT_COUNT {
                    if agents[ri].retry_of == idx { retry_idx = ri; }
                }
                var err_box = kui_ui::div(ui).p(10.0).rounded(8.0).bg(p.red_soft).border_1().border_color(p.red.opacity(0.30))
                    .flex_col().gap(7.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_start().gap(7.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 14.0, p.red_ink))
                            .child(kui_ui::text_el(ui, ag.error).text_size(12.0).line_height(17.0).text_color(p.red_ink).flex_1().min_w_0())
                    );
                if retry_idx >= 0 {
                    let jid = kui_ui::eid_index(base, 410);
                    if ui.was_clicked(jid) { st.selected_agent = retry_idx; }
                    err_box = err_box.child(
                        kui_ui::div(ui).id_u64(jid).role(kgpui::Role.Button).tab_index(0)
                            .h(24.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().gap(5.0)
                            .child(kui_ui::text_el(ui, str(kui::tr(ui, "Open", "查看"), " ", agents[retry_idx].name)).text_size(12.0).font_medium().text_color(p.ink))
                            .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 12.0, p.muted))
                    );
                }
                body = body.child(err_box);
            }

            // 2x2 Stats grid
            let stats_box = kui_ui::div(ui).rounded(8.0).border_1().border_color(p.line_strong).flex_col()
                .child(
                    kui_ui::div(ui).flex_row().border_b_1().border_color(p.line)
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().px_pad(11.0).py_pad(8.0).border_r_1().border_color(p.line).flex_col().gap(2.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "DURATION", "耗时")).text_size(10.0).font_medium().text_color(p.muted))
                                .child(kui_ui::text_el(ui, dur_s).text_size(14.5).font_medium().text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().px_pad(11.0).py_pad(8.0).flex_col().gap(2.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "TOKENS", "TOKEN")).text_size(10.0).font_medium().text_color(p.muted))
                                .child(kui_ui::text_el(ui, fmt_tokens(ag.tokens_in + ag.tokens_out)).text_size(14.5).font_medium().text_color(p.ink))
                        )
                )
                .child(
                    kui_ui::div(ui).flex_row()
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().px_pad(11.0).py_pad(8.0).border_r_1().border_color(p.line).flex_col().gap(2.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "OWN COST", "自身费用")).text_size(10.0).font_medium().text_color(p.muted))
                                .child(kui_ui::text_el(ui, fmt_usd(ag.cost_cents)).text_size(14.5).font_medium().text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().px_pad(11.0).py_pad(8.0).flex_col().gap(2.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "BRANCH COST", "分支总计")).text_size(10.0).font_medium().text_color(p.muted))
                                .child(kui_ui::text_el(ui, fmt_usd(b_cost)).text_size(14.5).font_medium().text_color(p.ink))
                        )
                );
            body = body.child(stats_box);

            // Tasks checklist + progress bar
            var done_t: i64 = 0;
            var todo_list = kui_ui::div(ui).flex_col();
            for ti in 0..ag.task_count {
                let t = ag.tasks[ti];
                let tst = if idx == 10 && ti == 2 && st.writer_decision == 1 { AoAgentStatus.Done } else { t.status };
                let tres = if idx == 10 && ti == 2 && st.writer_decision == 1 { "Approved by operator" } else { t.result };
                let is_done = match tst { Done => true, _ => false };
                if is_done { done_t += 1; }
                let is_t_fail = match tst { Failed => true, _ => false };

                let chk = match tst {
                    Done => kui_ui::div(ui).size(15.0).rounded_full().bg(p.muted).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Check, 9.5, p.card)),
                    Running => kui::pro_progress_ring(ui, 0.38, 15.0, p.blue),
                    Failed => kui_ui::div(ui).size(15.0).rounded_full().bg(p.red).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Close, 9.5, kui_ui::rgb(0xffffff))),
                    Waiting => kui_ui::div(ui).size(15.0).rounded_full().bg(p.amber_soft).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Clock, 10.5, p.amber_ink)),
                    _ => kui_ui::div(ui).size(15.0).rounded_full().border_1().border_color(p.line_strong),
                };

                let tdur_txt: u8[>..] = if t.duration_ms > 0 { fmt_dur(t.duration_ms) } else { str("–") };
                var row = kui_ui::div(ui).py_pad(8.0).flex_row().items_start().gap(9.0)
                    .child(kui_ui::div(ui).pt(2.0).flex_none().child(chk))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                            .child(kui_ui::text_el(ui, t.title).text_size(12.5).text_color(p.ink).truncate())
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(4.0).min_w_0()
                                    .child(kui::pro_icon(ui, tool_icon(t.tool_id), 11.0, p.muted))
                                    .child(kui_ui::text_el(ui, t.tool_label).text_size(11.5).text_color(if is_t_fail { p.red_ink } else { p.muted }).whitespace_nowrap())
                                    .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
                                    .child(kui_ui::text_el(ui, tres).text_size(11.5).text_color(if is_t_fail { p.red_ink } else { p.muted }).flex_1().min_w_0().truncate())
                            )
                    )
                    .child(
                        kui_ui::div(ui).flex_none().flex_col().items_end()
                            .child(kui_ui::text_el(ui, tdur_txt).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, fmt_tokens(t.tokens)).text_size(10.5).text_color(p.faint).whitespace_nowrap())
                    );
                if ti + 1 < ag.task_count { row = row.border_b_1().border_color(p.line); }
                todo_list = todo_list.child(row);
            }

            let prog = if ag.task_count > 0 { (done_t as f32) / ag.task_count } else { 0.0 };
            body = body.child(
                kui_ui::div(ui).flex_col().gap(5.0)
                    .child(kui_ui::text_el(ui, str(kui::tr(ui, "TASKS", "执行步骤"), " · ", done_t, " / ", ag.task_count)).text_size(10.5).font_medium().text_color(p.muted))
                    .child(kui::pro_spring_bar(ui, prog, p.green, 4.0))
                    .child(todo_list)
            );
        },
        Context => {
            if ag.parent >= 0 {
                let par = agents[ag.parent];
                let pid = kui_ui::eid_index(base, 420);
                if ui.was_clicked(pid) { st.selected_agent = ag.parent; }
                body = body.child(
                    kui_ui::div(ui).flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "STARTED BY", "上级智能体")).text_size(10.5).font_medium().text_color(p.muted))
                        .child(
                            kui_ui::div(ui).id_u64(pid).role(kgpui::Role.Button).tab_index(0)
                                .h(34.0).px_pad(8.0).rounded(7.0).bg(p.chip).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().gap(8.0)
                                .child(kui::pro_app_tile(ui, par.maker, 20.0))
                                .child(kui_ui::text_el(ui, par.name).text_size(12.5).text_color(p.ink).flex_1().min_w_0().truncate())
                                .child(kui_ui::text_el(ui, par.model).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                        )
                );
            }
            if child_cnt > 0 {
                var clist = kui_ui::div(ui).flex_col().gap(3.0);
                for ci in 0..AGENT_COUNT {
                    if agents[ci].parent != idx { continue; }
                    let ch = agents[ci];
                    let cid = kui_ui::eid_index(base, 430 + ci);
                    if ui.was_clicked(cid) { st.selected_agent = ci; }
                    clist = clist.child(
                        kui_ui::div(ui).id_u64(cid).role(kgpui::Role.Button).tab_index(0)
                            .h(34.0).px_pad(8.0).rounded(7.0).hover_bg(p.hover).cursor_pointer()
                            .flex_row().items_center().gap(8.0)
                            .child(kui::pro_app_tile(ui, ch.maker, 20.0))
                            .child(kui_ui::text_el(ui, ch.name).text_size(12.5).text_color(p.ink).flex_1().min_w_0().truncate())
                            .child(render_status_chip(ui, effective_status(st, ch, ci), 0.88, p))
                    );
                }
                body = body.child(
                    kui_ui::div(ui).flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "SUB-AGENTS SPAWNED", "派生的子智能体")).text_size(10.5).font_medium().text_color(p.muted))
                        .child(clist)
                );
            }
            var ctx_rows = kui_ui::div(ui).flex_col().gap(4.0);
            for ki in 0..ag.ctx_count {
                let it = ag.context[ki];
                ctx_rows = ctx_rows.child(
                    kui_ui::div(ui).h(32.0).px_pad(8.0).rounded(7.0).bg(well_bg)
                        .flex_row().items_center().gap(7.0)
                        .child(kui::pro_icon(ui, it.icon, 13.5, p.muted))
                        .child(kui_ui::text_el(ui, it.name).text_size(12.0).text_color(p.ink).flex_1().min_w_0().truncate())
                        .child(kui_ui::text_el(ui, it.meta).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                );
            }
            body = body.child(
                kui_ui::div(ui).flex_col().gap(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "CONTEXT & ARTIFACTS", "上下文与产物")).text_size(10.5).font_medium().text_color(p.muted))
                    .child(ctx_rows)
            );
        },
        Payloads => {
            var tool_chips = kui_ui::div(ui).flex_row().flex_wrap().gap(5.0);
            for ti in 0..ag.tool_count {
                let tn = ag.tools[ti];
                tool_chips = tool_chips.child(
                    kui_ui::div(ui).h(24.0).px_pad(8.0).rounded(6.0).bg(p.chip)
                        .flex_row().items_center().gap(5.0)
                        .child(kui::pro_icon(ui, tool_icon(tn), 11.5, p.muted))
                        .child(kui_ui::text_el(ui, tn).text_size(11.5).text_color(p.ink).whitespace_nowrap())
                );
            }
            body = body.child(
                kui_ui::div(ui).flex_col().gap(5.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "BOUND TOOLS", "关联工具")).text_size(10.5).font_medium().text_color(p.muted))
                    .child(tool_chips)
            );

            let headings: (const u8[:])[3] = [
                kui::tr(ui, "PROMPT / INPUT", "提示词输入"),
                kui::tr(ui, "TOOL CALL PAYLOAD", "工具调用载荷"),
                kui::tr(ui, "OUTPUT", "输出摘要"),
            ];
            let payloads: (const u8[:])[3] = [ag.prompt_input, ag.tool_payload, ag.output_preview];
            for pi in 0..3 {
                let cp_id = kui_ui::eid_index(base, 460 + pi);
                let is_cp = st.copied_slot == pi;
                if ui.was_clicked(cp_id) { st.copied_slot = pi; }
                body = body.child(
                    kui_ui::div(ui).flex_col().gap(5.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().justify_between()
                                .child(kui_ui::text_el(ui, headings[pi]).text_size(10.5).font_medium().text_color(p.muted))
                                .child(
                                    kui_ui::div(ui).id_u64(cp_id).role(kgpui::Role.Button).tab_index(0)
                                        .h(20.0).px_pad(6.0).rounded(5.0).hover_bg(p.chip).cursor_pointer()
                                        .flex_row().items_center().gap(4.0)
                                        .child(kui::pro_icon(ui, if is_cp { kui::ProIcon.Check } else { kui::ProIcon.Copy }, 11.0, if is_cp { p.green_ink } else { p.muted }))
                                        .child(kui_ui::text_el(ui, if is_cp { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy", "复制") }).text_size(11.0).text_color(if is_cp { p.green_ink } else { p.muted }).whitespace_nowrap())
                                )
                        )
                        .child(
                            kui_ui::div(ui).px_pad(10.0).py_pad(8.0).rounded(7.0).bg(well_bg)
                                .child(kui_ui::text_el(ui, payloads[pi]).font_mono().text_size(11.0).line_height(16.5).text_color(p.text))
                        )
                );
            }
        },
    }

    kui_ui::div(ui)
        .size_full().rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md()
        .overflow_hidden().flex_col()
        .child(hdr)
        .child(tabs_row)
        .child(kui_ui::div(ui).flex_1().min_h_0().overflow_y_scroll().p(12.0).child(body))
}

fn render_run_panel(
    st: State&,
    ui: kui_ui::Ui&,
    agents: AoAgentMeta[17],
    nodes: PosNode[17],
    events: AoEvent[12],
    now_ms: i64,
    narrow: bool,
    p: kui::ProPalette,
    base: u64,
) -> kui_ui::El {
    var done_agents: i64 = 0;
    var total_tokens: i64 = 0;
    var total_cost: i64 = 0;
    for i in 0..AGENT_COUNT {
        let s = effective_status(st, agents[i], i);
        match s { Done => { done_agents += 1; }, _ => {} }
        total_tokens += agents[i].tokens_in + agents[i].tokens_out;
        total_cost += agents[i].cost_cents;
    }

    // Tabs bar
    let tab_lbls: (const u8[:])[3] = [
        kui::tr(ui, "Trace", "调用追踪"),
        kui::tr(ui, "Tokens & cost", "用量与费用"),
        kui::tr(ui, "Events", "事件流"),
    ];
    let tab_kinds: AoRunTab[3] = [AoRunTab.Trace, AoRunTab.TokensAndCost, AoRunTab.Events];
    var tabs_bar = kui_ui::div(ui).flex_row().items_center().gap(3.0).flex_none();
    for ti in 0..3 {
        let tid = kui_ui::eid_index(base, 500 + ti);
        let active = match st.run_tab {
            Trace => ti == 0,
            TokensAndCost => ti == 1,
            Events => ti == 2,
        };
        if ui.was_clicked(tid) {
            st.run_tab = tab_kinds[ti];
            st.run_panel_folded = false;
        }
        let ic_col = if active { p.ink } else { p.muted };
        let lead = if ti == 0 {
            kui_ui::svg_el(ui, LAYERS_SVG, 13.5, 24.0, ic_col)
        } else if ti == 1 {
            kui::pro_icon(ui, kui::ProIcon.Coins, 13.5, ic_col)
        } else {
            kui::pro_icon(ui, kui::ProIcon.Tasks, 13.5, ic_col)
        };
        var tab_btn = kui_ui::div(ui).id_u64(tid).role(kgpui::Role.Tab).tab_index(0).selected(active)
            .h(26.0).px_pad(8.0).rounded(6.0).cursor_pointer().flex_none()
            .bg(if active { p.chip } else { kgpui::transparent_black() }).hover_bg(p.hover)
            .flex_row().items_center().gap(5.0)
            .child(lead);
        if !narrow {
            tab_btn = tab_btn.child(kui_ui::text_el(ui, tab_lbls[ti]).text_size(12.5).text_color(ic_col).when(active) { it.font_medium() }.whitespace_nowrap());
        }
        if ti == 2 {
            tab_btn = tab_btn.child(
                kui_ui::div(ui).min_w(16.0).h(16.0).px_pad(4.0).rounded(4.0).bg(p.red_soft)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, "1").text_size(10.5).text_color(p.red_ink))
            );
        }
        tabs_bar = tabs_bar.child(tab_btn);
    }

    // Summary stats
    let done_frac = (done_agents as f32) / AGENT_COUNT;
    var summary = kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().justify_end().gap(if narrow { 9.0 } else { 14.0 })
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(5.0).flex_none()
                .child(kui::pro_progress_ring(ui, done_frac, 13.0, p.muted))
                .child(kui_ui::text_el(ui, str(done_agents, " / ", AGENT_COUNT)).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none()
                .child(kui::pro_icon(ui, kui::ProIcon.Clock, 12.5, p.faint))
                .child(kui_ui::text_el(ui, fmt_clock(now_ms)).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        );
    if !narrow {
        summary = summary.child(
            kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none()
                .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 12.5, p.faint))
                .child(kui_ui::text_el(ui, fmt_tokens(total_tokens)).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        );
    }
    summary = summary.child(kui_ui::text_el(ui, fmt_usd(total_cost)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let fold_btn, fold_hit = kui::pro_icon_btn(
        ui,
        str(st.id_str, "-run-fold"),
        if st.run_panel_folded { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
        if st.run_panel_folded { kui::tr(ui, "Expand run panel", "展开运行面板") } else { kui::tr(ui, "Fold run panel", "折叠运行面板") },
        26.0,
        false,
    );
    if fold_hit { st.run_panel_folded = !st.run_panel_folded; }

    var head = kui_ui::div(ui)
        .h(38.0).pl(10.0).pr(8.0).flex_none()
        .flex_row().items_center().gap(8.0)
        .child(tabs_bar)
        .child(summary)
        .child(fold_btn);
    if !st.run_panel_folded { head = head.border_b_1().border_color(p.line); }

    var panel = kui_ui::div(ui)
        .w_full().flex_none().bg(p.panel).border_t_1().border_color(p.line_strong)
        .flex_col().overflow_hidden()
        .child(head);

    if st.run_panel_folded {
        return panel;
    }

    let body_h: f32 = if ui.viewport_h < 560.0 { 164.0 } else { 206.0 };
    var body_el = kui_ui::div(ui).w_full().flex_col();

    match st.run_tab {
        Trace => {
            let range_ms: i64 = 120000;
            let name_w: f32 = if narrow { 142.0 } else { 226.0 };
            let len_w: f32 = if narrow { 46.0 } else { 58.0 };
            let col_gap: f32 = if narrow { 8.0 } else { 12.0 };
            let tick_lbls: (const u8[:])[8] = ["0s", "15s", "30s", "45s", "1m", "1m 15s", "1m 30s", "1m 45s"];

            var ticks_row = kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().justify_between();
            for tk in 0..8 {
                ticks_row = ticks_row.child(kui_ui::text_el(ui, tick_lbls[tk]).text_size(10.5).text_color(p.muted).whitespace_nowrap());
            }
            let axis = kui_ui::div(ui).w_full().h(26.0).px_pad(10.0).border_b_1().border_color(p.line)
                .flex_row().items_center().gap(col_gap)
                .child(kui_ui::div(ui).w(name_w).flex_none().pl(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "AGENT · CALL", "智能体 · 调用")).text_size(10.0).font_medium().text_color(p.muted)))
                .child(ticks_row)
                .child(kui_ui::div(ui).w(len_w).flex_none());
            body_el = body_el.child(axis);

            var rows = kui_ui::div(ui).w_full().py_pad(3.0).flex_col();
            for i in 0..AGENT_COUNT {
                let ag = agents[i];
                let nd = nodes[i];
                let s = effective_status(st, ag, i);
                let is_open = st.selected_agent == i;
                let is_exp = st.expanded_trace[i];
                let st_ms = effective_start_ms(st, ag, i);
                let en_ms = effective_end_ms(st, ag, i, now_ms);
                let has_spans = ag.task_count > 0 && st_ms >= 0;

                let indent = (min(nd.depth, if narrow { 2 } else { 4 }) as f32) * (if narrow { 8.0 } else { 12.0 });
                let dur_lbl: u8[>..] = if st_ms >= 0 {
                    let e = if en_ms >= 0 { en_ms } else { now_ms };
                    fmt_dur(if e > st_ms { e - st_ms } else { 0 })
                } else {
                    match s {
                        Queued => str(kui::tr(ui, "Queued", "排队中")),
                        Stopped => str(kui::tr(ui, "Stopped", "已停止")),
                        _ => str("–"),
                    }
                };

                let chev_id = kui_ui::eid_index(base, 520 + i);
                if has_spans && ui.was_clicked(chev_id) {
                    st.expanded_trace[i] = !st.expanded_trace[i];
                }
                let chev_el = if has_spans {
                    kui_ui::div(ui).id_u64(chev_id).role(kgpui::Role.Button).tab_index(-1)
                        .w(16.0).h(18.0).rounded(4.0).hover_bg(p.chip).cursor_pointer().flex_none()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, if is_exp { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 10.5, p.faint))
                } else {
                    kui_ui::div(ui).w(16.0).h(18.0).flex_none()
                };

                // Waterfall bar via nested flex spacer + width ratio
                var track = kui_ui::div(ui).flex_1().min_w_0().h(16.0).flex_row().items_center();
                if st_ms >= 0 {
                    let e = if en_ms >= 0 { en_ms } else { now_ms };
                    let dur_v = if e > st_ms + 200 { e - st_ms } else { 200 };
                    let s_pct = max(0.0, min(0.96, (st_ms as f32) / range_ms));
                    let d_pct = max(0.02, min(1.0 - s_pct, (dur_v as f32) / range_ms));
                    let is_f = match s { Failed => true, _ => false };
                    let is_w = match s { Waiting => true, _ => false };
                    let b_bg = if is_f { p.red_soft } else if is_w { p.amber_soft } else { p.ink.opacity(if p.dark { 0.08 } else { 0.05 }) };
                    let b_ed = if is_open { p.blue } else if is_f { p.red.opacity(0.40) } else if is_w { p.amber.opacity(0.38) } else { p.ink.opacity(0.15) };

                    let inner_bar = kui_ui::div(ui).w_pct(d_pct).h(10.0).rounded(3.5).bg(b_bg).border_1().border_color(b_ed)
                        .flex_row().items_center().gap(2.0).px_pad(2.0).overflow_hidden()
                        .child(kui_ui::div(ui).flex_1().h(5.0).rounded(1.5).bg(p.purple.opacity(0.55)))
                        .child(kui_ui::div(ui).flex_1().h(5.0).rounded(1.5).bg(if is_f { p.red.opacity(0.65) } else { p.cyan.opacity(0.55) }));
                    if s_pct > 0.005 {
                        track = track.child(kui_ui::div(ui).w_pct(s_pct).h(1.0));
                    }
                    track = track.child(inner_bar);
                }

                let rid = kui_ui::eid_index(base, 550 + i);
                if ui.was_clicked(rid) { st.selected_agent = i; }

                var name_col = kui_ui::div(ui).w(name_w).flex_none().min_w_0().pl(indent)
                    .flex_row().items_center().gap(5.0)
                    .child(chev_el);
                if !narrow {
                    name_col = name_col.child(kui::pro_app_tile(ui, ag.maker, 17.0));
                }
                name_col = name_col.child(kui_ui::text_el(ui, ag.name).text_size(12.5).font_medium().text_color(p.strong).flex_1().min_w_0().truncate());
                match s {
                    Running => { name_col = name_col.child(kui::pro_progress_ring(ui, 0.35, 11.0, p.blue)); },
                    Waiting => { name_col = name_col.child(kui::pro_icon(ui, kui::ProIcon.Clock, 11.0, p.amber_ink)); },
                    Failed => { name_col = name_col.child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 11.0, p.red_ink)); },
                    _ => {},
                }

                rows = rows.child(
                    kui_ui::div(ui).id_u64(rid).role(kgpui::Role.Button).tab_index(0)
                        .w_full().h(26.0).px_pad(10.0).cursor_pointer()
                        .bg(if is_open { p.blue.opacity(0.08) } else { kgpui::transparent_black() }).hover_bg(p.hover)
                        .flex_row().items_center().gap(col_gap)
                        .child(name_col)
                        .child(track)
                        .child(kui_ui::div(ui).w(len_w).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, dur_lbl).text_size(11.5).text_color(p.muted).whitespace_nowrap()))
                );

                // Expanded LLM + Tool child spans
                if is_exp {
                    for ti in 0..ag.task_count {
                        let t = ag.tasks[ti];
                        if t.duration_ms <= 0 { continue; }
                        let llm_d = (t.duration_ms * 42) / 100;
                        let tool_d = t.duration_ms - llm_d;
                        for sub in 0..2 {
                            let sp_id = kui_ui::eid_index(base, 600 + i * 10 + ti * 2 + sub);
                            if ui.was_clicked(sp_id) {
                                st.selected_agent = i;
                                st.inspector_tab = AoInspectorTab.Payloads;
                            }
                            let is_llm = sub == 0;
                            let sp_s = if is_llm { t.start_ms } else { t.start_ms + llm_d };
                            let sp_d = if is_llm { llm_d } else { tool_d };
                            let sp_fail = !is_llm && (match t.status { Failed => true, _ => false });
                            let sw_c = if sp_fail { p.red } else if is_llm { p.purple } else { p.cyan };
                            let bg_c = if sp_fail { p.red_soft } else if is_llm { p.purple.opacity(0.14) } else { p.cyan.opacity(0.12) };
                            let ed_c = if sp_fail { p.red.opacity(0.40) } else if is_llm { p.purple.opacity(0.36) } else { p.cyan.opacity(0.34) };
                            let sf = max(0.0, min(0.96, (sp_s as f32) / range_ms));
                            let df = max(0.015, min(1.0 - sf, (sp_d as f32) / range_ms));
                            var sp_track = kui_ui::div(ui).flex_1().min_w_0().h(14.0).flex_row().items_center();
                            if sf > 0.005 { sp_track = sp_track.child(kui_ui::div(ui).w_pct(sf).h(1.0)); }
                            sp_track = sp_track.child(kui_ui::div(ui).w_pct(df).h(12.0).rounded(3.5).bg(bg_c).border_1().border_color(ed_c));

                            var sp_name = kui_ui::div(ui).w(name_w).flex_none().min_w_0().pl(indent + 20.0)
                                .flex_row().items_center().gap(5.0)
                                .child(kui_ui::div(ui).size(7.5).flex_none().rounded(2.0).bg(sw_c))
                                .child(kui_ui::text_el(ui, if is_llm { ag.model } else { t.tool_label }).text_size(11.5).text_color(p.ink).whitespace_nowrap());
                            if !narrow {
                                sp_name = sp_name.child(kui_ui::text_el(ui, if is_llm { t.title } else { t.result }).text_size(11.0).text_color(p.muted).flex_1().min_w_0().truncate());
                            }
                            rows = rows.child(
                                kui_ui::div(ui).id_u64(sp_id).role(kgpui::Role.Button).tab_index(0)
                                    .w_full().h(24.0).px_pad(10.0).hover_bg(p.hover).cursor_pointer()
                                    .flex_row().items_center().gap(col_gap)
                                    .child(sp_name)
                                    .child(sp_track)
                                    .child(kui_ui::div(ui).w(len_w).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_dur(sp_d)).text_size(11.0).text_color(p.muted).whitespace_nowrap()))
                            );
                        }
                    }
                }
            }
            body_el = body_el.child(rows);
        },
        TokensAndCost => {
            var chdr = kui_ui::div(ui).h(26.0).px_pad(12.0).border_b_1().border_color(p.line)
                .flex_row().items_center().gap(8.0)
                .child(kui_ui::div(ui).flex_1().min_w_0().child(kui_ui::text_el(ui, kui::tr(ui, "AGENT", "智能体")).text_size(10.0).font_medium().text_color(p.muted)));
            if !narrow {
                chdr = chdr.child(kui_ui::div(ui).w(104.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "MODEL", "模型")).text_size(10.0).font_medium().text_color(p.muted)));
            }
            chdr = chdr
                .child(kui_ui::div(ui).w(56.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "IN", "输入")).text_size(10.0).font_medium().text_color(p.muted)))
                .child(kui_ui::div(ui).w(56.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "OUT", "输出")).text_size(10.0).font_medium().text_color(p.muted)));
            if !narrow {
                chdr = chdr.child(kui_ui::div(ui).w(60.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "CACHED", "缓存")).text_size(10.0).font_medium().text_color(p.muted)));
            }
            chdr = chdr.child(kui_ui::div(ui).w(56.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "COST", "自身费用")).text_size(10.0).font_medium().text_color(p.muted)));
            if !narrow {
                chdr = chdr
                    .child(kui_ui::div(ui).w(76.0).flex_none().child(kui_ui::text_el(ui, kui::tr(ui, "SHARE", "占比")).text_size(10.0).font_medium().text_color(p.muted)))
                    .child(kui_ui::div(ui).w(60.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "BRANCH", "分支总计")).text_size(10.0).font_medium().text_color(p.muted)));
            }
            body_el = body_el.child(chdr);

            var sum_in: i64 = 0;
            var sum_out: i64 = 0;
            var sum_cached: i64 = 0;
            for i in 0..AGENT_COUNT {
                let ag = agents[i];
                let nd = nodes[i];
                sum_in += ag.tokens_in;
                sum_out += ag.tokens_out;
                sum_cached += ag.tokens_cached;

                var has_ch = false;
                for ci in 0..AGENT_COUNT { if agents[ci].parent == i { has_ch = true; } }
                let bc = branch_cost_cents(agents, i);
                let share = if total_cost > 0 { (ag.cost_cents as f32) / total_cost } else { 0.0 };
                let indent = (min(nd.depth, if narrow { 2 } else { 4 }) as f32) * 12.0;

                let rid = kui_ui::eid_index(base, 800 + i);
                if ui.was_clicked(rid) { st.selected_agent = i; }

                var crow = kui_ui::div(ui).id_u64(rid).role(kgpui::Role.Button).tab_index(0)
                    .h(28.0).px_pad(12.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().pl(indent).flex_row().items_center().gap(6.0)
                            .child(kui::pro_app_tile(ui, ag.maker, 17.0))
                            .child(kui_ui::text_el(ui, ag.name).text_size(12.0).text_color(p.ink).flex_1().min_w_0().truncate())
                    );
                if !narrow {
                    crow = crow.child(kui_ui::div(ui).w(104.0).flex_none().child(kui_ui::text_el(ui, ag.model).text_size(11.5).text_color(p.muted).truncate()));
                }
                crow = crow
                    .child(kui_ui::div(ui).w(56.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_tokens(ag.tokens_in)).text_size(12.0).text_color(p.text).whitespace_nowrap()))
                    .child(kui_ui::div(ui).w(56.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_tokens(ag.tokens_out)).text_size(12.0).text_color(p.text).whitespace_nowrap()));
                if !narrow {
                    crow = crow.child(kui_ui::div(ui).w(60.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_tokens(ag.tokens_cached)).text_size(12.0).text_color(p.text).whitespace_nowrap()));
                }
                crow = crow.child(kui_ui::div(ui).w(56.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_usd(ag.cost_cents)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap()));
                if !narrow {
                    let s_clamped = if share > 0.005 { max(0.04, min(1.0, share)) } else { 0.0 };
                    let bcost_txt: u8[>..] = if has_ch && bc > 0 { fmt_usd(bc) } else { str("–") };
                    crow = crow
                        .child(kui_ui::div(ui).w(76.0).flex_none().px_pad(3.0).child(kui::pro_spring_bar(ui, s_clamped, p.muted, 6.0)))
                        .child(kui_ui::div(ui).w(60.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, bcost_txt).text_size(11.5).text_color(p.muted).whitespace_nowrap()));
                }
                body_el = body_el.child(crow);
            }

            var foot = kui_ui::div(ui).h(30.0).px_pad(12.0).border_t_1().border_color(p.line)
                .flex_row().items_center().gap(8.0)
                .child(kui_ui::div(ui).flex_1().child(kui_ui::text_el(ui, kui::tr(ui, "Total", "合计")).text_size(12.0).font_medium().text_color(p.ink)));
            if !narrow { foot = foot.child(kui_ui::div(ui).w(104.0).flex_none()); }
            foot = foot
                .child(kui_ui::div(ui).w(56.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_tokens(sum_in)).text_size(12.0).font_medium().text_color(p.ink)))
                .child(kui_ui::div(ui).w(56.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_tokens(sum_out)).text_size(12.0).font_medium().text_color(p.ink)));
            if !narrow {
                foot = foot.child(kui_ui::div(ui).w(60.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_tokens(sum_cached)).text_size(12.0).font_medium().text_color(p.ink)));
            }
            foot = foot.child(kui_ui::div(ui).w(56.0).flex_none().flex_row().justify_end().child(kui_ui::text_el(ui, fmt_usd(total_cost)).text_size(12.0).font_medium().text_color(p.ink)));
            if !narrow {
                foot = foot.child(kui_ui::div(ui).w(76.0).flex_none()).child(kui_ui::div(ui).w(60.0).flex_none());
            }
            body_el = body_el.child(foot);
        },
        Events => {
            var ev_list = kui_ui::div(ui).px_pad(6.0).py_pad(4.0).flex_col().gap(1.0);
            // If writer was resolved, prepend resolution event
            if st.writer_decision > 0 {
                let res_id = kui_ui::eid_index(base, 899);
                if ui.was_clicked(res_id) { st.selected_agent = 10; }
                let approved = st.writer_decision == 1;
                var rrow = kui_ui::div(ui).id_u64(res_id).role(kgpui::Role.Button).tab_index(0)
                    .w_full().h(30.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(9.0)
                    .child(kui_ui::div(ui).w(40.0).flex_none().child(kui_ui::text_el(ui, fmt_clock(now_ms)).text_size(11.5).text_color(p.muted)))
                    .child(kui::pro_icon(ui, if approved { kui::ProIcon.GitBranch } else { kui::ProIcon.Check }, 13.5, p.muted));
                if !narrow {
                    rrow = rrow.child(kui_ui::div(ui).w(126.0).flex_none().child(kui_ui::text_el(ui, "Writer").text_size(12.5).font_medium().text_color(p.strong).truncate()));
                }
                rrow = rrow.child(kui_ui::text_el(ui, if approved { kui::tr(ui, "Approved Writer — resumed downstream drafter", "已批准 Writer — 继续执行下游章节撰写") } else { kui::tr(ui, "Rejected Writer — stopped branch", "已拒绝 Writer — 停止当前分支") }).text_size(12.5).text_color(p.text).flex_1().min_w_0().truncate());
                if !narrow {
                    rrow = rrow.child(
                        kui_ui::div(ui).h(18.0).px_pad(6.0).flex_none().rounded(4.0).bg(p.chip)
                            .flex_row().items_center()
                            .child(kui_ui::text_el(ui, if approved { kui::tr(ui, "handoff", "委派") } else { kui::tr(ui, "done", "完成") }).text_size(10.5).text_color(p.muted))
                    );
                }
                ev_list = ev_list.child(rrow);
            }
            for ri in 0..12 {
                let ei = 11 - ri;
                let ev = events[ei];
                let ev_id = kui_ui::eid_index(base, 900 + ei);
                if ui.was_clicked(ev_id) { st.selected_agent = ev.agent_idx; }

                let ic = match ev.kind {
                    Error => kui::ProIcon.AlertTriangle,
                    Approval => kui::ProIcon.Clock,
                    Retry => kui::ProIcon.Refresh,
                    Handoff => kui::ProIcon.GitBranch,
                    Tool => kui::ProIcon.Bolt,
                    Done => kui::ProIcon.Check,
                    Start => kui::ProIcon.Play,
                };
                let tag_lbl = match ev.kind {
                    Error => kui::tr(ui, "error", "错误"),
                    Approval => kui::tr(ui, "approval", "待确认"),
                    Retry => kui::tr(ui, "retry", "重试"),
                    Handoff => kui::tr(ui, "handoff", "委派"),
                    Tool => kui::tr(ui, "tool", "工具"),
                    Done => kui::tr(ui, "done", "完成"),
                    Start => kui::tr(ui, "start", "启动"),
                };
                let tag_bg = match ev.kind {
                    Error => p.red_soft,
                    Approval => p.amber_soft,
                    _ => p.chip,
                };
                let tag_fg = match ev.kind {
                    Error => p.red_ink,
                    Approval => p.amber_ink,
                    _ => p.muted,
                };

                var erow = kui_ui::div(ui).id_u64(ev_id).role(kgpui::Role.Button).tab_index(0)
                    .w_full().h(30.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(9.0)
                    .child(kui_ui::div(ui).w(40.0).flex_none().child(kui_ui::text_el(ui, fmt_clock(ev.at_ms)).text_size(11.5).text_color(p.muted)))
                    .child(kui::pro_icon(ui, ic, 13.5, tag_fg));
                if !narrow {
                    erow = erow.child(kui_ui::div(ui).w(126.0).flex_none().child(kui_ui::text_el(ui, ev.agent_name).text_size(12.5).font_medium().text_color(p.strong).truncate()));
                }
                erow = erow.child(kui_ui::text_el(ui, ev.text).text_size(12.5).text_color(p.text).flex_1().min_w_0().truncate());
                if !narrow {
                    erow = erow.child(
                        kui_ui::div(ui).h(18.0).px_pad(6.0).flex_none().rounded(4.0).bg(tag_bg)
                            .flex_row().items_center()
                            .child(kui_ui::text_el(ui, tag_lbl).text_size(10.5).text_color(tag_fg))
                    );
                }
                ev_list = ev_list.child(erow);
            }
            body_el = body_el.child(ev_list);
        },
    }

    panel.child(kui_ui::div(ui).w_full().h(body_h).overflow_y_scroll().child(body_el))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let agents = default_agents();
    let events = default_events();
    let nodes, world_w, world_h = layout_tree(agents);
    let now_ms: i64 = 95000;

    let side_w: f32 = if st.sidebar_open && ui.viewport_w >= 680.0 { 220.0 } else { 0.0 };
    let vp_w = max(400.0, ui.viewport_w - side_w);
    let narrow = vp_w < 640.0;
    let run_h: f32 = if st.run_panel_folded { 38.0 } else if ui.viewport_h < 560.0 { 202.0 } else { 244.0 };
    let vp_h = max(160.0, ui.viewport_h - run_h - 44.0 - 38.0);
    let panel_open = st.selected_agent >= 0;

    // ── Canvas viewport with vector backdrop + 17 positioned agent cards ──
    let well_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.04) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.028) };
    let zoom = st.zoom;
    let pan_x = st.pan_x;
    let pan_y = st.pan_y;

    var viewport = kui_ui::div(ui)
        .relative().flex_1().min_h_0().w_full().bg(p.panel).overflow_hidden()
        .child(kui_ui::div(ui).absolute().top(0.0).left(0.0).child(draw_backdrop_canvas(ui, st, agents, nodes, vp_w, vp_h, p)));

    for i in 0..AGENT_COUNT {
        let ag = agents[i];
        let nd = nodes[i];
        let cst = effective_status(st, ag, i);
        let sx = pan_x + nd.x * zoom;
        let sy = pan_y + nd.y * zoom;
        let cw = CARD_W * zoom;
        let ch = CARD_H * zoom;
        let role_h = max(13.0, min(16.0, 16.0 * zoom));
        let role_gap = max(3.0, min(6.0, 5.0 * zoom));

        let is_sel = st.selected_agent == i;
        let in_lin = is_in_lineage(agents, st.selected_agent, i);
        let is_dim_st = match cst { Queued => true, Stopped => true, _ => false };
        let alpha: f32 = if panel_open && !in_lin {
            if is_dim_st { 0.28 } else { 0.38 }
        } else if is_dim_st {
            0.62
        } else {
            1.0
        };

        let b_cost = branch_cost_cents(agents, i);
        let st_ms = effective_start_ms(st, ag, i);
        let en_ms = effective_end_ms(st, ag, i, now_ms);

        // Tool tiles
        var tool_row = kui_ui::div(ui).flex_row().items_center().flex_none();
        let t_side = max(13.0, min(19.0, 19.0 * zoom));
        for ti in 0..ag.tool_count {
            var tile = kui_ui::div(ui).size(t_side).rounded(max(3.5, min(5.0, 5.0 * zoom)))
                .bg(p.card).border_1().border_color(p.line)
                .flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, tool_icon(ag.tools[ti]), max(7.5, min(11.0, 10.5 * zoom)), p.text));
            if ti > 0 { tile = tile.ml(-3.5 * zoom); }
            tool_row = tool_row.child(tile);
        }

        var cost_el = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.5 * zoom);
        if b_cost > 0 {
            cost_el = cost_el.child(kui_ui::text_el(ui, fmt_usd(b_cost)).text_size(max(8.5, min(11.5, 11.5 * zoom))).font_medium().text_color(p.ink).whitespace_nowrap());
            if st_ms >= 0 {
                let e = if en_ms >= 0 { en_ms } else { now_ms };
                cost_el = cost_el.child(kui_ui::text_el(ui, str("· ", fmt_dur(if e > st_ms { e - st_ms } else { 0 }))).text_size(max(8.5, min(11.5, 11.5 * zoom))).text_color(p.muted).whitespace_nowrap());
            }
        }

        let card_id = kui_ui::eid_index(base, 100 + i);
        if ui.was_clicked(card_id) {
            st.selected_agent = i;
            st.focused_agent_idx = i;
            st.project_menu_open = false;
            st.run_menu_open = false;
            st.copied_slot = -1;
        }

        let card_inner = kui_ui::div(ui).id_u64(card_id).role(kgpui::Role.Button).tab_index(0).selected(is_sel)
            .w(cw).h(ch)
            .px_pad(max(7.5, min(11.0, 11.0 * zoom)))
            .pt(max(6.5, min(10.0, 10.0 * zoom)))
            .pb(max(3.5, min(5.0, 5.0 * zoom)))
            .rounded(max(7.0, min(10.0, 10.0 * zoom)))
            .bg(p.card).border_1().border_color(if is_sel { p.blue } else { p.line }).shadow_sm()
            .flex_col().justify_between().cursor_pointer().overflow_hidden()
            .child(
                kui_ui::div(ui).w_full().min_w_0().flex_row().items_center().gap(max(4.0, min(7.0, 7.0 * zoom)))
                    .child(kui::pro_app_tile(ui, ag.maker, max(15.0, min(23.0, 23.0 * zoom))))
                    .child(kui_ui::text_el(ui, ag.name).text_size(max(9.0, min(13.0, 13.0 * zoom))).font_medium().text_color(p.strong).flex_1().min_w_0().truncate())
                    .child(render_status_chip(ui, cst, zoom, p))
            )
            .child(kui_ui::text_el(ui, ag.task).text_size(max(8.5, min(12.0, 12.0 * zoom))).text_color(p.text).w_full().truncate())
            .child(
                kui_ui::div(ui).w_full().h(max(20.0, min(33.0, 33.0 * zoom))).px_pad(max(4.5, min(7.0, 7.0 * zoom)))
                    .rounded(max(4.5, min(7.0, 7.0 * zoom))).bg(well_bg)
                    .flex_row().items_center().gap(max(3.5, min(6.0, 6.0 * zoom)))
                    .child(tool_row)
                    .child(kui_ui::text_el(ui, ag.model).text_size(max(8.0, min(11.5, 11.5 * zoom))).text_color(p.muted).flex_1().min_w_0().truncate())
                    .child(cost_el)
            );

        let role_pill = kui_ui::div(ui)
            .h(role_h).px_pad(max(4.0, min(6.0, 5.5 * zoom))).rounded(4.5).bg(p.chip)
            .flex_row().items_center()
            .child(kui_ui::text_el(ui, ag.role_upper).text_size(max(7.5, min(9.5, 9.5 * zoom))).font_medium().text_color(p.muted).whitespace_nowrap());

        viewport = viewport.child(
            kui_ui::div(ui).absolute().left(sx).top(sy - role_h - role_gap).opacity(alpha)
                .flex_col().items_start().gap(role_gap)
                .child(role_pill)
                .child(card_inner)
        );
    }

    // ── Top floating path bar & run controls ──
    let projects: (const u8[:])[3] = ["Market research", "Competitor pricing Q4", "Customer onboarding"];
    let run_ids: (const u8[:])[3] = ["run_8f3a2c", "run_7d19b0", "run_6c04e1"];
    let run_subs: (const u8[:])[3] = ["Live · $2.17", "14m ago · $1.84", "2h ago · $2.40"];

    let env_badge = if st.stopped {
        kui::tr(ui, "STOPPED", "已停止")
    } else if st.paused {
        kui::tr(ui, "PAUSED", "已暂停")
    } else {
        kui::tr(ui, "LIVE", "实时")
    };

    let proj_btn_id = kui_ui::eid_index(base, 200);
    if ui.was_clicked(proj_btn_id) {
        st.project_menu_open = !st.project_menu_open;
        st.run_menu_open = false;
    }
    let run_btn_id = kui_ui::eid_index(base, 201);
    if ui.was_clicked(run_btn_id) {
        st.run_menu_open = !st.run_menu_open;
        st.project_menu_open = false;
    }

    var run_crumb = kui_ui::div(ui).id_u64(run_btn_id).role(kgpui::Role.Button).tab_index(0)
        .h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
        .flex_row().items_center().gap(6.0)
        .child(kui_ui::text_el(ui, run_ids[st.run_idx]).font_mono().text_size(12.0).text_color(p.ink).whitespace_nowrap());
    if !narrow {
        run_crumb = run_crumb.child(
            kui_ui::div(ui).h(16.0).px_pad(5.0).rounded(4.0).bg(p.chip)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, env_badge).text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );
    }
    run_crumb = run_crumb.child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.faint));

    let path_bar = kui_ui::div(ui)
        .h(28.0).rounded(7.0).bg(p.card).border_1().border_color(p.line).shadow_sm()
        .flex_row().items_center().flex_none()
        .child(
            kui_ui::div(ui).id_u64(proj_btn_id).role(kgpui::Role.Button).tab_index(0)
                .h(28.0).px_pad(8.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, projects[st.project_idx]).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 12.0, p.faint))
        )
        .child(kui_ui::text_el(ui, "/").text_size(12.5).text_color(p.faint).px_pad(2.0))
        .child(run_crumb);

    var controls = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_none();
    if st.stopped {
        let rst_btn, rst_hit = kui::pro_btn_icon(ui, str(st.id_str, "-top-rst"), kui::ProIcon.Refresh, kui::tr(ui, "Run again", "重新运行"), kui::ProBtnStyle.Secondary, 28.0);
        if rst_hit {
            st.stopped = false;
            st.paused = false;
            st.writer_decision = 0;
            st.toast_idx = 3;
        }
        controls = controls.child(rst_btn);
    } else {
        let pause_id = kui_ui::eid_index(base, 202);
        if ui.was_clicked(pause_id) { st.paused = !st.paused; }
        let stop_id = kui_ui::eid_index(base, 203);
        if ui.was_clicked(stop_id) { st.stopped = true; st.toast_idx = 2; }
        var pbtn = kui_ui::div(ui).id_u64(pause_id).role(kgpui::Role.Button).tab_index(0)
            .h(28.0).px_pad(if narrow { 7.0 } else { 9.0 }).rounded(7.0).bg(p.card).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer().shadow_sm()
            .flex_row().items_center().gap(5.0)
            .child(kui::pro_icon(ui, if st.paused { kui::ProIcon.Play } else { kui::ProIcon.Pause }, 12.5, p.muted));
        if !narrow {
            pbtn = pbtn.child(kui_ui::text_el(ui, if st.paused { kui::tr(ui, "Resume", "继续") } else { kui::tr(ui, "Pause run", "暂停运行") }).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
        }
        var sbtn = kui_ui::div(ui).id_u64(stop_id).role(kgpui::Role.Button).tab_index(0)
            .h(28.0).px_pad(if narrow { 7.0 } else { 9.0 }).rounded(7.0).bg(p.card).border_1().border_color(p.line).hover_bg(p.hover).cursor_pointer().shadow_sm()
            .flex_row().items_center().gap(5.0)
            .child(kui_ui::svg_el(ui, STOP_SQUARE_SVG, 12.5, 24.0, p.muted));
        if !narrow {
            sbtn = sbtn.child(kui_ui::text_el(ui, kui::tr(ui, "Stop", "停止")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
        }
        controls = controls.child(pbtn).child(sbtn);
    }

    let insp_w: f32 = if vp_w >= 860.0 { 368.0 } else { 320.0 };
    let top_right_inset: f32 = if panel_open && !narrow { insp_w + 18.0 } else { 10.0 };
    let top_bar = kui_ui::div(ui)
        .w_full().h(44.0).pl(10.0).pr(top_right_inset).flex_none().bg(p.panel).border_b_1().border_color(p.line_soft)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(path_bar)
        .child(controls);

    // ── Bottom canvas toolbar (docked cleanly below the viewport so it never collides with tree cards) ──
    let next_run_id = kui_ui::eid_index(base, 210);
    if ui.was_clicked(next_run_id) {
        for off in 1..AGENT_COUNT + 1 {
            let cand = (st.focused_agent_idx + off) % AGENT_COUNT;
            let s = effective_status(st, agents[cand], cand);
            let active_s = match s { Running => true, Waiting => true, _ => false };
            if active_s {
                st.focused_agent_idx = cand;
                st.selected_agent = cand;
                st.copied_slot = -1;
                break;
            }
        }
    }
    let fit_id = kui_ui::eid_index(base, 211);
    if ui.was_clicked(fit_id) {
        let avail_w = max(240.0, vp_w - (if panel_open && !narrow { insp_w + 24.0 } else { 32.0 }));
        let avail_h = max(140.0, vp_h - 28.0);
        let fz = max(0.42, min(1.0, min(avail_w / max(1.0, world_w), avail_h / max(1.0, world_h))));
        st.zoom = fz;
        st.pan_x = max(12.0, (avail_w - world_w * fz) * 0.5 + 12.0);
        st.pan_y = 24.0;
    }
    let zout_btn, zout_hit = kui::pro_icon_btn(ui, str(st.id_str, "-zout"), kui::ProIcon.Minus, kui::tr(ui, "Zoom out", "缩小"), 26.0, false);
    if zout_hit { st.zoom = max(0.40, st.zoom - 0.08); }
    let zin_btn, zin_hit = kui::pro_icon_btn(ui, str(st.id_str, "-zin"), kui::ProIcon.Plus, kui::tr(ui, "Zoom in", "放大"), 26.0, false);
    if zin_hit { st.zoom = min(1.20, st.zoom + 0.08); }
    let zpct_id = kui_ui::eid_index(base, 212);
    if ui.was_clicked(zpct_id) {
        st.zoom = if abs(st.zoom - 1.0) < 0.04 { 0.56 } else { 1.0 };
    }
    let zoom_pct = ((st.zoom * 100.0) + 0.5) as i64;

    var toolbar = kui_ui::div(ui)
        .p(2.5).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).shadow_sm()
        .flex_row().items_center().gap(2.0).flex_none()
        .child(
            kui_ui::div(ui).id_u64(next_run_id).role(kgpui::Role.Button).tab_index(0)
                .size(26.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui_ui::svg_el(ui, LOCATE_PIN_SVG, 14.0, 24.0, p.muted))
        )
        .child(kui_ui::div(ui).ml(3.0).mr(3.0).w(1.0).h(15.0).bg(p.line_strong))
        .child(
            kui_ui::div(ui).id_u64(fit_id).role(kgpui::Role.Button).tab_index(0)
                .size(26.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui_ui::svg_el(ui, FIT_VIEW_SVG, 14.0, 24.0, p.muted))
        )
        .child(zout_btn);
    if !narrow {
        toolbar = toolbar.child(
            kui_ui::div(ui).id_u64(zpct_id).role(kgpui::Role.Button).tab_index(0)
                .w(42.0).h(26.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, str(zoom_pct, "%")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        );
    }
    toolbar = toolbar.child(zin_btn);

    let toolbar_row = kui_ui::div(ui)
        .w_full().h(38.0).pl(10.0).pr(top_right_inset).flex_none().bg(p.panel).border_t_1().border_color(p.line_soft)
        .flex_row().items_center().justify_center()
        .child(toolbar);

    var canvas_area = kui_ui::div(ui)
        .relative().flex_1().min_h_0().w_full().flex_col().overflow_hidden()
        .child(top_bar)
        .child(viewport)
        .child(toolbar_row);

    // Project dropdown menu
    if st.project_menu_open {
        var pmenu = kui_ui::div(ui)
            .absolute().top(42.0).left(10.0).w(216.0).p(4.0).rounded(10.0)
            .bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(1.0);
        for pi in 0..3 {
            let pid = kui_ui::eid_index(base, 220 + pi);
            let act = st.project_idx == pi;
            if ui.was_clicked(pid) { st.project_idx = pi; st.project_menu_open = false; }
            var prow = kui_ui::div(ui).id_u64(pid).role(kgpui::Role.Button).tab_index(0)
                .h(28.0).px_pad(9.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                .flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, projects[pi]).text_size(12.5).text_color(if act { p.ink } else { p.text }).when(act) { it.font_medium() });
            if act { prow = prow.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            pmenu = pmenu.child(prow);
        }
        canvas_area = canvas_area.child(pmenu);
    }

    // Run dropdown menu
    if st.run_menu_open {
        var rmenu = kui_ui::div(ui)
            .absolute().top(42.0).left(118.0).w(238.0).p(4.0).rounded(10.0)
            .bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(1.0);
        for ri in 0..3 {
            let rid = kui_ui::eid_index(base, 230 + ri);
            let act = st.run_idx == ri;
            if ui.was_clicked(rid) { st.run_idx = ri; st.run_menu_open = false; }
            var rright = kui_ui::div(ui).flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, run_subs[ri]).text_size(11.0).text_color(p.muted).whitespace_nowrap());
            if act { rright = rright.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.5, p.ink)); }
            rmenu = rmenu.child(
                kui_ui::div(ui).id_u64(rid).role(kgpui::Role.Button).tab_index(0)
                    .h(30.0).px_pad(9.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, run_ids[ri]).font_mono().text_size(11.5).text_color(p.ink))
                    .child(rright)
            );
        }
        let cp_run_id = kui_ui::eid_index(base, 235);
        if ui.was_clicked(cp_run_id) { st.run_menu_open = false; st.toast_idx = 4; }
        let dl_run_id = kui_ui::eid_index(base, 236);
        if ui.was_clicked(dl_run_id) { st.run_menu_open = false; st.toast_idx = 5; }
        rmenu = rmenu
            .child(kui_ui::div(ui).mt(3.0).mb(3.0).ml(6.0).mr(6.0).h(1.0).bg(p.line))
            .child(
                kui_ui::div(ui).id_u64(cp_run_id).role(kgpui::Role.Button).tab_index(0)
                    .h(28.0).px_pad(9.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(7.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Copy, 13.5, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Copy run ID", "复制运行 ID")).text_size(12.5).text_color(p.text))
            )
            .child(
                kui_ui::div(ui).id_u64(dl_run_id).role(kgpui::Role.Button).tab_index(0)
                    .h(28.0).px_pad(9.0).rounded(6.0).hover_bg(p.hover).cursor_pointer()
                    .flex_row().items_center().gap(7.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.Download, 13.5, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Download trace", "下载追踪日志")).text_size(12.5).text_color(p.text))
            );
        canvas_area = canvas_area.child(rmenu);
    }

    // Floating right agent/span inspector
    if panel_open {
        let insp_card = render_inspector(st, ui, agents, now_ms, p, base);
        canvas_area = canvas_area.child(
            kui_ui::div(ui).absolute().top(10.0).right(10.0).bottom(10.0).w(insp_w).child(insp_card)
        );
    }

    // Toast banner
    if st.toast_idx >= 0 {
        let tmsg = if st.toast_idx == 0 {
            kui::tr(ui, "Approved Writer — resumed downstream drafter", "已批准 Writer — 继续执行下游章节撰写")
        } else if st.toast_idx == 1 {
            kui::tr(ui, "Rejected Writer — stopped branch", "已拒绝 Writer — 停止当前分支")
        } else if st.toast_idx == 2 {
            kui::tr(ui, "Run stopped", "已停止运行")
        } else if st.toast_idx == 3 {
            kui::tr(ui, "Replaying orchestration", "正在重新运行编排")
        } else if st.toast_idx == 4 {
            kui::tr(ui, "Copied run_8f3a2c", "已复制运行 ID")
        } else {
            kui::tr(ui, "Exported run_8f3a2c.json", "已导出追踪文件")
        };
        let dismiss_id = kui_ui::eid_index(base, 240);
        if ui.was_clicked(dismiss_id) { st.toast_idx = -1; }
        canvas_area = canvas_area.child(
            kui_ui::div(ui).id_u64(dismiss_id).absolute().top(46.0).left(10.0).cursor_pointer()
                .child(kui::pro_toast_banner(ui, tmsg, p.blue))
        );
    }

    let run_panel = render_run_panel(st, ui, agents, nodes, events, now_ms, narrow, p, base);

    let page = kui_ui::div(ui)
        .size_full().min_h_0().bg(p.panel).flex_col().overflow_hidden()
        .child(canvas_area)
        .child(run_panel);

    let nav: kui::ShellNavItem[7] = [
        kui::ShellNavItem { id: "orchestrations", label: kui::tr(ui, "Orchestrations", "编排流程"), icon: kui::ProIcon.GitBranch, badge: "" },
        kui::ShellNavItem { id: "runs", label: kui::tr(ui, "Runs", "运行记录"), icon: kui::ProIcon.Play, badge: "3" },
        kui::ShellNavItem { id: "agents", label: kui::tr(ui, "Agents", "智能体"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "traces", label: kui::tr(ui, "Traces", "调用追踪"), icon: kui::ProIcon.UsageChart, badge: "" },
        kui::ShellNavItem { id: "datasets", label: kui::tr(ui, "Datasets", "数据集"), icon: kui::ProIcon.Database, badge: "" },
        kui::ShellNavItem { id: "knowledge", label: kui::tr(ui, "Knowledge", "知识库"), icon: kui::ProIcon.PageDoc, badge: "" },
        kui::ShellNavItem { id: "settings", label: kui::tr(ui, "Settings", "设置"), icon: kui::ProIcon.Settings, badge: "" },
    ];
    let el, _ = kui::render_app_shell(
        ui,
        str(st.id_str, "-shell"),
        "Northwind",
        nav,
        st.active_nav,
        st.sidebar_open,
        page,
        true,
    );
    el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid1 = kui_ui::eid_hash("demo:agent-orchestration:1");
    let sid2 = kui_ui::eid_hash("demo:agent-orchestration:2");
    var st = new("demo-agent-orchestration");
    {
        let r .= ui.state_of(sid1);
        if r.initialized {
            let v = r.int_val;
            st.project_idx = v & 3;
            st.run_idx = (v >> 2) & 3;
            let sel_enc = (v >> 4) & 31;
            st.selected_agent = if sel_enc == 0 { -1 } else { sel_enc - 1 };
            st.focused_agent_idx = (v >> 9) & 31;
            st.active_nav = (v >> 14) & 15;
            st.writer_decision = (v >> 18) & 3;
            let t_enc = (v >> 20) & 15;
            st.toast_idx = if t_enc == 0 { -1 } else { t_enc - 1 };
            let c_enc = (v >> 24) & 7;
            st.copied_slot = if c_enc == 0 { -1 } else { c_enc - 1 };
            let rt = (v >> 27) & 3;
            if rt == 1 { st.run_tab = AoRunTab.TokensAndCost; }
            else if rt == 2 { st.run_tab = AoRunTab.Events; }
            let it = (v >> 29) & 3;
            if it == 1 { st.inspector_tab = AoInspectorTab.Context; }
            else if it == 2 { st.inspector_tab = AoInspectorTab.Payloads; }
            st.paused = ((v >> 31) & 1) != 0;
            st.stopped = ((v >> 32) & 1) != 0;
            st.run_panel_folded = ((v >> 33) & 1) != 0;
            st.project_menu_open = ((v >> 34) & 1) != 0;
            st.run_menu_open = ((v >> 35) & 1) != 0;
            st.sidebar_open = !r.bool_val;
            st.zoom = r.float_val;
            st.pan_x = r.float_val2;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            let exp_mask = r2.int_val;
            for i in 0..AGENT_COUNT {
                st.expanded_trace[i] = ((exp_mask >> i) & 1) != 0;
            }
            st.pan_y = r2.float_val;
        }
    }
    let out = st.render(ui);
    {
        let w .= ui.state_of(sid1);
        w.initialized = true;
        let sel_enc = if st.selected_agent < 0 { 0 } else { st.selected_agent + 1 };
        let t_enc = if st.toast_idx < 0 { 0 } else { st.toast_idx + 1 };
        let c_enc = if st.copied_slot < 0 { 0 } else { st.copied_slot + 1 };
        let rt = match st.run_tab { Trace => 0, TokensAndCost => 1, Events => 2 };
        let it = match st.inspector_tab { Tasks => 0, Context => 1, Payloads => 2 };
        w.int_val = (st.project_idx & 3)
            | ((st.run_idx & 3) << 2)
            | ((sel_enc & 31) << 4)
            | ((st.focused_agent_idx & 31) << 9)
            | ((st.active_nav & 15) << 14)
            | ((st.writer_decision & 3) << 18)
            | ((t_enc & 15) << 20)
            | ((c_enc & 7) << 24)
            | ((rt & 3) << 27)
            | ((it & 3) << 29)
            | ((if st.paused { 1 } else { 0 }) << 31)
            | ((if st.stopped { 1 } else { 0 }) << 32)
            | ((if st.run_panel_folded { 1 } else { 0 }) << 33)
            | ((if st.project_menu_open { 1 } else { 0 }) << 34)
            | ((if st.run_menu_open { 1 } else { 0 }) << 35);
        w.bool_val = !st.sidebar_open;
        w.float_val = st.zoom;
        w.float_val2 = st.pan_x;
    }
    {
        let w2 .= ui.state_of(sid2);
        w2.initialized = true;
        var exp_mask: i64 = 0;
        for i in 0..AGENT_COUNT {
            if st.expanded_trace[i] { exp_mask = exp_mask | (1 << i); }
        }
        w2.int_val = exp_mask;
        w2.float_val = st.pan_y;
    }
    out
}
