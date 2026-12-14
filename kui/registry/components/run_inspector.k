// Single-screen multi-agent run inspector with summary rollup, live connector tree, and inline call traces.
// Reference: registry/src/components/run_inspector.rs.

namespace kui_run_inspector;

import std;
import math;
import engine.motion;
import components.pro_series;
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

let SVG_SPARK_RUN: const u8[:] = "<path d=\"M12 2.1c.7 5 3.3 7.5 8.2 8.2-5 .7-7.5 3.3-8.2 8.2-.7-5-3.3-7.5-8.2-8.2 5-.7 7.5-3.3 8.2-8.2Z\" fill=\"currentColor\"/><circle cx=\"19.9\" cy=\"19.5\" r=\"1.9\" fill=\"currentColor\" opacity=\"0.55\"/>";
let SVG_SPIN_ARC: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"8.5\" stroke=\"currentColor\" stroke-opacity=\"0.25\" stroke-width=\"2.4\" fill=\"none\"/><path d=\"M12 3.5A8.5 8.5 0 0 1 20.5 12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"2.4\" fill=\"none\"/>";

enum RunSpanKind {
    Agent,
    Llm,
    Tool,
}

enum RunSpanStatus {
    Queued,
    Running,
    Waiting,
    Done,
    Failed,
}

enum InspectorCallTab {
    All,
    Llm,
    Tool,
    Failures,
}

enum RunInspectorEvent {
    None,
    SelectedChanged,
    CallChanged,
    RetryCall,
    SubAgentsFolded,
    LiveToggled,
}

struct RunAgentSpec {
    id: const u8[:],
    name: const u8[:],
    is_supervisor: bool,
    parent_idx: i64, // -1 for root/supervisor, 0 for sub-agents of Orchestrator
    status: RunSpanStatus,
    start_ms: i64,
    end_ms: i64, // -1 if running
    model: const u8[:],
    task_en: const u8[:],
    task_zh: const u8[:],
}

struct RunCallSpec {
    id: const u8[:],
    owner_idx: i64, // 0..4 into RunAgentSpec
    name_en: const u8[:],
    name_zh: const u8[:],
    kind: RunSpanKind,
    status: RunSpanStatus,
    start_ms: i64,
    end_ms: i64, // -1 if running
    model: const u8[:],
    tool: const u8[:],
    args: const u8[:],
    output: const u8[:],
    error: const u8[:],
    tokens_in: i64,
    tokens_out: i64,
    cost_cents: i64, // exact USD cents (e.g. 8 => $0.08)
}

struct RunRollupMetrics {
    duration_ms: i64 = 0,
    tokens_in: i64 = 0,
    tokens_out: i64 = 0,
    cost_cents: i64 = 0,
    llm_calls: i64 = 0,
    tool_calls: i64 = 0,
    failures: i64 = 0,
    agent_count: i64 = 0,
    running_agents: i64 = 0,
}

fn tab_from_i64(v: i64) -> InspectorCallTab {
    if v == 1 { InspectorCallTab.Llm }
    else if v == 2 { InspectorCallTab.Tool }
    else if v == 3 { InspectorCallTab.Failures }
    else { InspectorCallTab.All }
}

fn tab_to_i64(t: InspectorCallTab) -> i64 {
    match t {
        All => 0,
        Llm => 1,
        Tool => 2,
        Failures => 3,
    }
}

fn tab_label(ui: const kui_ui::Ui&, t: InspectorCallTab) -> const u8[:] {
    match t {
        All => kui::tr(ui, "All calls", "全部调用"),
        Llm => kui::tr(ui, "LLM", "模型"),
        Tool => kui::tr(ui, "Tools", "工具"),
        Failures => kui::tr(ui, "Failures", "失败"),
    }
}

fn status_label(ui: const kui_ui::Ui&, s: RunSpanStatus) -> const u8[:] {
    match s {
        Queued => kui::tr(ui, "Queued", "排队中"),
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Waiting", "待确认"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
    }
}

fn default_agents() -> RunAgentSpec[>..] {
    [
        // 0: Root Orchestrator
        RunAgentSpec {
            id: "main", name: "Orchestrator", is_supervisor: false, parent_idx: -1,
            status: RunSpanStatus.Running, start_ms: 0, end_ms: -1,
            model: "Opus 4.6",
            task_en: "Launch the new pricing page by Friday",
            task_zh: "周五前上线新定价页",
        },
        // 1: Side-by-side Supervisor
        RunAgentSpec {
            id: "inspector", name: "Inspector", is_supervisor: true, parent_idx: -1,
            status: RunSpanStatus.Running, start_ms: 400, end_ms: -1,
            model: "Haiku 4.5",
            task_en: "Guard token budget & production flags",
            task_zh: "守护 Token 预算与生产标志",
        },
        // 2: Sub-agent Researcher
        RunAgentSpec {
            id: "researcher", name: "Researcher", is_supervisor: false, parent_idx: 0,
            status: RunSpanStatus.Running, start_ms: 7300, end_ms: -1,
            model: "Sonnet 4.6",
            task_en: "Compare the pricing of five competitors",
            task_zh: "对比五家竞品的定价方案",
        },
        // 3: Sub-agent Writer
        RunAgentSpec {
            id: "writer", name: "Writer", is_supervisor: false, parent_idx: 0,
            status: RunSpanStatus.Done, start_ms: 7400, end_ms: 16900,
            model: "Opus 4.6",
            task_en: "Write the copy for the three plans",
            task_zh: "撰写三档套餐的文案",
        },
        // 4: Sub-agent Coder
        RunAgentSpec {
            id: "coder", name: "Coder", is_supervisor: false, parent_idx: 0,
            status: RunSpanStatus.Failed, start_ms: 7500, end_ms: 20400,
            model: "GPT-5.4",
            task_en: "Build the page and wire up checkout",
            task_zh: "构建页面并接入结账流程",
        },
    ]
}

fn default_calls() -> RunCallSpec[>..] {
    [
        // 0..1: Orchestrator direct calls
        RunCallSpec {
            id: "plan", owner_idx: 0,
            name_en: "Plan the launch", name_zh: "规划发布任务",
            kind: RunSpanKind.Llm, status: RunSpanStatus.Done,
            start_ms: 200, end_ms: 7100, model: "Opus 4.6", tool: "",
            args: "prompt: Decompose pricing launch into research, copy, and checkout tasks",
            output: "Delegated 3 parallel workstreams to Researcher, Writer, and Coder",
            error: "", tokens_in: 6200, tokens_out: 940, cost_cents: 8,
        },
        RunCallSpec {
            id: "verify-gate", owner_idx: 0,
            name_en: "Coordinate merge readiness", name_zh: "协调合并就绪状态",
            kind: RunSpanKind.Llm, status: RunSpanStatus.Running,
            start_ms: 17800, end_ms: -1, model: "Opus 4.6", tool: "",
            args: "prompt: Await Coder checkout test fix before opening release PR",
            output: "Holding release branch until checkout coupon assertion passes…",
            error: "", tokens_in: 4100, tokens_out: 520, cost_cents: 6,
        },
        // 2..3: Inspector direct calls
        RunCallSpec {
            id: "budget-check", owner_idx: 1,
            name_en: "Check budget", name_zh: "检查预算上限",
            kind: RunSpanKind.Tool, status: RunSpanStatus.Done,
            start_ms: 800, end_ms: 3200, model: "", tool: "policy_guard",
            args: "{\"cap_usd\": 2.00, \"spent_usd\": 0.48}",
            output: "Within $2.00 run cap (24% used) · deploy gate armed",
            error: "", tokens_in: 900, tokens_out: 180, cost_cents: 1,
        },
        RunCallSpec {
            id: "pii-audit", owner_idx: 1,
            name_en: "Audit Stripe env keys", name_zh: "审计 Stripe 环境变量密钥",
            kind: RunSpanKind.Tool, status: RunSpanStatus.Done,
            start_ms: 9200, end_ms: 11400, model: "", tool: "secret_scan",
            args: "{\"paths\": [\"apps/web\", \"checkout.ts\"]}",
            output: "0 live keys exposed · sandbox sk_test_* verified",
            error: "", tokens_in: 620, tokens_out: 140, cost_cents: 1,
        },
        // 4..6: Researcher direct calls
        RunCallSpec {
            id: "search-linear", owner_idx: 2,
            name_en: "Search Linear pricing", name_zh: "检索 Linear 定价",
            kind: RunSpanKind.Tool, status: RunSpanStatus.Done,
            start_ms: 7500, end_ms: 12900, model: "", tool: "web_search",
            args: "{\"query\": \"linear workspace pricing annual discount\"}",
            output: "Captured Free, Basic ($10), Business ($16), Enterprise (-20% yearly)",
            error: "", tokens_in: 3800, tokens_out: 720, cost_cents: 4,
        },
        RunCallSpec {
            id: "query-usage", owner_idx: 2,
            name_en: "Query plan usage", name_zh: "查询套餐用量分布",
            kind: RunSpanKind.Tool, status: RunSpanStatus.Done,
            start_ms: 13100, end_ms: 16600, model: "", tool: "sql_query",
            args: "{\"sql\": \"SELECT tier, p90_events FROM workspaces GROUP BY 1\"}",
            output: "Starter p90 = 8.4k events · Growth p90 = 82k events",
            error: "", tokens_in: 2900, tokens_out: 610, cost_cents: 3,
        },
        RunCallSpec {
            id: "search-notion", owner_idx: 2,
            name_en: "Search Notion pricing", name_zh: "检索 Notion 定价",
            kind: RunSpanKind.Tool, status: RunSpanStatus.Running,
            start_ms: 16900, end_ms: -1, model: "", tool: "web_search",
            args: "{\"query\": \"notion plus business seats annual billing\"}",
            output: "Parsing seat proration FAQ table…",
            error: "", tokens_in: 3400, tokens_out: 480, cost_cents: 4,
        },
        // 7..8: Writer direct calls
        RunCallSpec {
            id: "read-voice", owner_idx: 3,
            name_en: "Read brand voice", name_zh: "读取品牌语调规范",
            kind: RunSpanKind.Tool, status: RunSpanStatus.Done,
            start_ms: 7600, end_ms: 10400, model: "", tool: "docs_read",
            args: "{\"doc\": \"brand/pricing-voice.md\"}",
            output: "Plain nouns, capsule -20% yearly badge, 14-day free trial",
            error: "", tokens_in: 3100, tokens_out: 510, cost_cents: 3,
        },
        RunCallSpec {
            id: "draft-tiers", owner_idx: 3,
            name_en: "Draft tier headlines", name_zh: "撰写三档套餐标题",
            kind: RunSpanKind.Llm, status: RunSpanStatus.Done,
            start_ms: 10600, end_ms: 16700, model: "Opus 4.6", tool: "",
            args: "prompt: Write Starter ($24), Growth ($79 Popular), Scale ($199) copy",
            output: "Finalized headlines, 3 quota rows, and 6-row feature checklist",
            error: "", tokens_in: 5400, tokens_out: 1280, cost_cents: 7,
        },
        // 9..10: Coder direct calls
        RunCallSpec {
            id: "impl-grid", owner_idx: 4,
            name_en: "Build PricingPlans grid", name_zh: "构建定价卡片网格",
            kind: RunSpanKind.Llm, status: RunSpanStatus.Done,
            start_ms: 7700, end_ms: 11900, model: "GPT-5.4", tool: "",
            args: "prompt: Implement responsive 3-card layout and yearly coupon math",
            output: "Wrote PricingPlans component and checkout session handler",
            error: "", tokens_in: 6800, tokens_out: 2950, cost_cents: 7,
        },
        RunCallSpec {
            id: "tests", owner_idx: 4,
            name_en: "Run checkout tests", name_zh: "运行结账测试套件",
            kind: RunSpanKind.Tool, status: RunSpanStatus.Failed,
            start_ms: 12000, end_ms: 20400, model: "", tool: "run_tests",
            args: "command: \"pnpm test checkout\"",
            output: "",
            error: "2 of 14 checkout tests fail — annual coupon WINTER20 expected $79/mo, received $99/mo",
            tokens_in: 2200, tokens_out: 510, cost_cents: 4,
        },
    ]
}

fn call_matches_tab(tab: InspectorCallTab, kind: RunSpanKind, status: RunSpanStatus) -> bool {
    match tab {
        All => true,
        Llm => kind == RunSpanKind.Llm,
        Tool => kind == RunSpanKind.Tool,
        Failures => status == RunSpanStatus.Failed,
    }
}


struct RunInspectorBlock {
    id_str: const u8[:],
    agents: RunAgentSpec[..24] = [],
    calls: RunCallSpec[..96] = [],
    base_now_ms: i64 = 24800,
    started_at_ms: i64 = 0,
    boot_at: f64 = 0.0,
    live: bool = true,
    selected_agent_idx: i64 = -1,
    call_tab: InspectorCallTab = InspectorCallTab.All,
    open_call_idx: i64 = -1,
    folded: bool[24] = [false;24],
    loading: bool = false,
    empty: bool = false,
    toast: bool = false,
    timer: kui::ProToastTimer = kui::ProToastTimer {},
    event: RunInspectorEvent = RunInspectorEvent.None,
    event_agent: i64 = -1,
    event_call: i64 = -1,
}

fn new(id: const u8[:] = "run-inspector") -> RunInspectorBlock {
    var st = RunInspectorBlock { id_str: id,boot_at: kui_ui::now_secs(), .. };
    st.agents.append(default_agents());
    st.calls.append(default_calls());
    for j in 0..st.calls.len { if st.calls[j].id == "tests" { st.open_call_idx = j; } }
    st
}

// Parent indices must precede their children. The optional supervisor is
// a second root, excluded from the orchestrator's own rollup.
fn with_run(st: RunInspectorBlock&, agents: const RunAgentSpec[:], calls: const RunCallSpec[:]) -> bool {
    if agents.len == 0 || agents.len > 24 || calls.len > 96 { return false; }
    var has_supervisor = false;
    for i in 0..agents.len {
        let a = agents[i];
        if a.is_supervisor {
            if has_supervisor || i == 0 || a.parent_idx != -1 { return false; }
            has_supervisor = true;
        } else if i == 0 {
            if a.parent_idx != -1 { return false; }
        } else if a.parent_idx < 0 || a.parent_idx >= i { return false; }
    }
    for c in calls { if c.owner_idx < 0 || c.owner_idx >= agents.len || c.kind == RunSpanKind.Agent { return false; } }
    st.agents.clear();
    st.agents.append(agents);
    st.calls.clear();
    st.calls.append(calls);
    st.selected_agent_idx = -1;
    st.open_call_idx = -1;
    st.folded = [false;24];
    true
}

fn current_now_ms(st: const RunInspectorBlock&, reduced: bool) -> i64 {
    let elapsed = min(120000,max(0,((kui_ui::now_secs()-st.boot_at)*1000.0) as i64));
    max(0,st.base_now_ms+(if st.live && !reduced { elapsed } else { 0 })-st.started_at_ms)
}

fn in_scope(st: const RunInspectorBlock&, i: i64, scope: i64) -> bool {
    if scope < 0 { return true; }
    var parent = i;
    while parent >= 0 {
        if parent == scope { return true; }
        parent = st.agents[parent].parent_idx;
    }
    false
}

fn end_time(start: i64, end: i64, now: i64) -> i64 {
    max(start,if end < 0 { now } else { end })
}

fn compute_rollup(st: const RunInspectorBlock&, scope: i64, now: i64) -> RunRollupMetrics {
    var m = RunRollupMetrics {};
    var lo: i64 = 0;
    var hi: i64 = 0;
    for i in 0..st.agents.len {
        if !st.in_scope(i,scope) { continue; }
        let a = st.agents[i];
        if m.agent_count == 0 || a.start_ms < lo { lo = a.start_ms; }
        hi = max(hi,end_time(a.start_ms,a.end_ms,now));
        m.agent_count += 1;
        if a.status == RunSpanStatus.Running { m.running_agents += 1; }
    }
    for c in st.calls {
        if !st.in_scope(c.owner_idx,scope) { continue; }
        if c.kind == RunSpanKind.Llm { m.llm_calls += 1; } else { m.tool_calls += 1; }
        if c.status == RunSpanStatus.Failed { m.failures += 1; }
        m.tokens_in += c.tokens_in;
        m.tokens_out += c.tokens_out;
        m.cost_cents += c.cost_cents;
        lo = min(lo,c.start_ms);
        hi = max(hi,end_time(c.start_ms,c.end_ms,now));
    }
    m.duration_ms = max(0,hi-lo);
    m
}

fn metrics(st: const RunInspectorBlock&) -> RunRollupMetrics {
    st.compute_rollup(st.selected_agent_idx,st.base_now_ms)
}

fn select_agent(st: RunInspectorBlock&, i: i64) {
    if i < -1 || i >= st.agents.len { return; }
    let next = if st.selected_agent_idx == i { -1 } else { i };
    if st.selected_agent_idx != next {
        st.selected_agent_idx = next;
        st.event = RunInspectorEvent.SelectedChanged;
        st.event_agent = next;
    }
}

fn toggle_call(st: RunInspectorBlock&, i: i64) {
    if i < 0 || i >= st.calls.len { return; }
    st.open_call_idx = if st.open_call_idx == i { -1 } else { i };
    st.event = RunInspectorEvent.CallChanged;
    st.event_call = st.open_call_idx;
}

fn retry_call(st: RunInspectorBlock&, id: const u8[:]) -> bool {
    for i in 0..st.calls.len {
        let c .= st.calls[i];
        if c.id != id { continue; }
        let owner = c.owner_idx;
        st.base_now_ms += 1800;
        c.status = RunSpanStatus.Done;
        c.error = "";
        c.output = "14 of 14 checkout tests passed (WINTER20 annual price = $79/mo)";
        c.end_ms = max(st.base_now_ms,c.start_ms+1800);
        c.cost_cents += 1;
        var failed = false;
        for other in st.calls { if other.owner_idx == owner && other.status == RunSpanStatus.Failed { failed = true; } }
        for child in st.agents { if child.parent_idx == owner && child.status == RunSpanStatus.Failed { failed = true; } }
        if !failed && st.agents[owner].status == RunSpanStatus.Failed {
            st.agents[owner].status = RunSpanStatus.Done;
            st.agents[owner].end_ms = st.base_now_ms;
        }
        st.event = RunInspectorEvent.RetryCall;
        st.event_agent = owner;
        st.event_call = i;
        st.toast = true;
        st.timer = kui::ProToastTimer { started: kui_ui::now_secs(), .. };
        return true;
    }
    false
}

fn update(st: RunInspectorBlock&, ui: kui_ui::Ui&, base: u64) {
    st.event = RunInspectorEvent.None;
    st.event_agent = -1;
    st.event_call = -1;
    if st.loading { return; }
    if st.empty {
        if ui.was_clicked(kui_ui::eid_child(base,"restore")) { st.empty = false; }
        return;
    }
    if ui.key_pressed_named("Escape") {
        if st.open_call_idx >= 0 { st.toggle_call(st.open_call_idx); } else { st.select_agent(-1); }
        return;
    }
    var toggle = ui.was_clicked(kui_ui::eid_child(base,"live"));
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown && ev.shift && ui.event_key_name(ev) == "Space" { toggle = true; }
    }
    if toggle { st.live = !st.live; st.event = RunInspectorEvent.LiveToggled; return; }
    if ui.was_clicked(kui_ui::eid_index(base,1)) { st.select_agent(-1); return; }
    for i in 0..st.agents.len {
        if ui.was_clicked(kui_ui::eid_index(base,2+i)) || ui.was_clicked(kui_ui::eid_index(base,100+i)) {
            st.select_agent(i);
            return;
        }
        if ui.was_clicked(kui_ui::eid_index(base,150+i)) {
            st.folded[i] = !st.folded[i];
            st.event = RunInspectorEvent.SubAgentsFolded;
            st.event_agent = i;
            return;
        }
    }
    for j in 0..4 { if ui.was_clicked(kui_ui::eid_index(base,30+j)) { st.call_tab = tab_from_i64(j); } }
    for i in 0..st.calls.len {
        if ui.was_clicked(kui_ui::eid_index(base,200+i)) { st.toggle_call(i); return; }
        if st.open_call_idx == i && st.calls[i].status == RunSpanStatus.Failed && ui.was_clicked(kui_ui::eid_hash(str(st.id_str,"-retry-",i))) {
            let _ = st.retry_call(st.calls[i].id);
            return;
        }
    }
}

fn format_duration_compact(ms: i64) -> u8[>..] {
    if ms < 1000 { return str(ms,"ms"); }
    str(kui_series::number(ms/1000.0,1,false),"s")
}

fn format_tokens_short(tok: i64) -> u8[>..] {
    if tok >= 1000000 { return str(kui_series::number(tok/1000000.0,1,false),"M"); }
    if tok >= 1000 { return str(kui_series::number(tok/1000.0,1,false),"k"); }
    str(tok)
}

fn render_status_pill(ui: kui_ui::Ui&, key: u64, status: RunSpanStatus, p: const kui::ProPalette&) -> kui_ui::El {
    let bg = match status {
        Running => p.accent_soft,
        Waiting => p.amber_soft,
        Done => p.green_soft,
        Failed => p.red_soft,
        Queued => p.chip,
    };
    let fg = match status {
        Running => p.blue,
        Waiting => p.amber_ink,
        Done => p.green_ink,
        Failed => p.red_ink,
        Queued => p.muted,
    };
    var pill = kui_ui::div(ui)
        .flex_none().h(19.0).pl(5.0).pr(6.5).rounded(5.0).bg(bg)
        .flex_row().items_center().gap(4.0);

    if status == RunSpanStatus.Running {
        pill = pill.child(kui_ui::svg_el(ui, SVG_SPIN_ARC, 10.0, 24.0, fg));
    } else if status == RunSpanStatus.Done {
        pill = pill.child(kui::pro_check_draw(ui,kui_ui::eid_child(key,"status-check"),true,12.0,false,p.green));
    } else if status == RunSpanStatus.Failed {
        pill = pill.child(kui::pro_icon(ui, kui::ProIcon.AlertTriangle, 10.0, fg));
    } else if status == RunSpanStatus.Waiting {
        pill = pill.child(kui::pro_icon(ui, kui::ProIcon.Clock, 10.0, fg));
    } else {
        pill = pill.child(kui_ui::div(ui).size(5.0).rounded_full().bg(fg).flex_none());
    }

    pill.child(kui::pro_swap_label(ui,kui_ui::eid_child(key,"status-label"),status_label(ui,status),11.0,fg,true))
}

fn render_call_icon(ui: kui_ui::Ui&, call: const RunCallSpec&, color: kgpui::Hsla) -> kui_ui::El {
    if call.kind == RunSpanKind.Llm {
        return kui::pro_icon(ui, kui::ProIcon.Sparkles, 11.5, color);
    }
    if call.tool == "docs_read" { return kui::pro_app_tile(ui,"Notion",14.0); }
    let names: const u8[:][5] = ["Notion","Stripe","GitHub","Figma","Slack"];
    for name in names {
        if kui::contains_ci(call.name_en,name) { return kui::pro_app_tile(ui,name,14.0); }
    }
    let ic = if call.tool == "web_search" { kui::ProIcon.Search }
        else if call.tool == "sql_query" { kui::ProIcon.Database }
        else if call.tool == "policy_guard" || call.tool == "secret_scan" { kui::ProIcon.Shield }
        else if call.tool == "run_tests" { kui::ProIcon.Terminal }
        else { kui::ProIcon.Bolt };
    kui::pro_icon(ui, ic, 11.5, color)
}


fn action(ui: kui_ui::Ui&, id: u64, text: const u8[:], on: bool = false) -> kui_ui::El {
    let p = kui::pro_palette();
    let press = kui::pro_snappy(ui,kui_ui::eid_child(id,"pressed"),ui.is_pressed(id));
    kui_ui::div(ui).id_u64(id).tab_index(0).role(kgpui::Role.Button).selected(on).aria_label(text).cursor_pointer().focus_ring(p.focus)
        .relative().top(0.5*press).rounded(8.0).hover_bg(p.hover).flex_row().items_center()
}

fn phase(elapsed: f32, period: f32) -> f32 {
    let v = elapsed/period;
    v-floor(v)
}

fn mini_bar(ui: kui_ui::Ui&, key: u64, c: const RunCallSpec&, start: i64, window: i64, duration: i64, sheen: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let left: f32 = min(0.88,max(0,c.start_ms-start)*1.0/window);
    let ratio: f32 = max(0.12,min(1.0-left,duration*1.0/window));
    let state .= ui.state_of(kui_ui::eid_child(key,"bar"));
    let rm = ui.reduced_motion || kui::disabled_motion();
    if !state.initialized { state.initialized = true; state.primary_slide.reset(ratio); }
    state.primary_slide.duration(ratio,0.28,rm);
    let value,moving = state.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    let len = min((1.0-left)*52.0,max(5.0,value*52.0));
    let color = if c.status == RunSpanStatus.Failed { p.red } else if c.kind == RunSpanKind.Llm { p.purple } else { p.cyan };
    var bar = kui_ui::div(ui).absolute().left(left*52.0).top(0.0).w(len).h(8.0).rounded(3.0)
        .bg(color.opacity(if p.dark { 0.23 } else { 0.16 })).border_1().border_color(color.opacity(0.48)).overflow_hidden();
    if c.status == RunSpanStatus.Running {
        bar = bar.child(kui_ui::div(ui).absolute().left(max(0.0,len-6.0)*sheen).top(0.0).w(5.0).h(6.0).rounded(2.0)
            .bg(kgpui::white().opacity(if p.dark { 0.32 } else { 0.55 })));
    }
    kui_ui::div(ui).relative().w(52.0).h(8.0).flex_none().rounded(3.0).bg(p.chip).child(bar)
}

fn call_detail(st: const RunInspectorBlock&, ui: kui_ui::Ui&, key: u64, i: i64, took: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let c .= st.calls[i];
    let failed = c.status == RunSpanStatus.Failed;
    let done = c.status == RunSpanStatus.Done;
    let name = if c.tool.len > 0 { c.tool } else if c.model.len > 0 { c.model } else { "model" };
    let head = str(name," · ",format_tokens_short(c.tokens_in)," in → ",format_tokens_short(c.tokens_out)," out");
    let status = str(status_label(ui,c.status)," · ",took);
    let color = if failed { p.red_ink } else if done { p.green_ink } else { p.muted };
    var meta = kui_ui::div(ui).w_full().h(16.0).flex_row().items_center().gap(6.0)
        .child(kui_ui::text_el(ui,head).flex_1().min_w_0().truncate().text_size(10.5).text_color(p.muted));
    let check = kui::pro_check_draw(ui,kui_ui::eid_child(key,"done"),done,12.0,false,p.green);
    if done { meta = meta.child(check); }
    meta = meta.child(kui::pro_swap_label(ui,kui_ui::eid_child(key,"duration"),status,10.5,color,true));
    var body = kui_ui::div(ui).w_full().px_pad(9.0).py_pad(8.0).rounded(8.0).bg(if failed { p.red_soft } else { p.subtle })
        .border_1().border_color(if failed { p.red.opacity(0.32) } else { p.line }).flex_col().gap(4.0).child(meta);
    if c.args.len > 0 {
        body = body.child(kui_ui::text_el(ui,c.args).truncate().text_size(11.0).line_height(16.0).text_color(p.text));
    }
    if c.error.len > 0 {
        body = body.child(kui_ui::text_el(ui,c.error).w_full().font_medium().text_size(11.5).line_height(16.0).text_color(p.red_ink));
    }
    if c.output.len > 0 {
        body = body.child(kui_ui::text_el(ui,c.output).w_full().text_size(11.5).line_height(16.0).text_color(p.ink));
    }
    if failed {
        let label = kui::tr(ui,"Retry","重试");
        let retry = action(ui,kui_ui::eid_hash(str(st.id_str,"-retry-",i)),label).px_pad(9.0).h(28.0).bg(p.card).border_1().border_color(p.line_strong).gap(5.0)
            .child(kui::pro_icon(ui,kui::ProIcon.Refresh,13.0,p.ink))
            .child(kui_ui::text_el(ui,label).text_size(12.5).font_medium().text_color(p.ink));
        body = body.child(kui_ui::div(ui).pt(3.0).w_full().flex_row().justify_end().child(retry));
    }
    kui_ui::div(ui).w_full().flex_col().pt(3.0).pb(5.0).child(body)
}

fn call_row(st: const RunInspectorBlock&, ui: kui_ui::Ui&, base: u64, i: i64, now: i64, window: i64, sheen: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let c .= st.calls[i];
    let key = kui_ui::eid_index(base,200+i);
    let open = st.open_call_idx == i;
    let dim = kui::pro_phase(ui,kui_ui::eid_child(key,"dim"),!open && !call_matches_tab(st.call_tab,c.kind,c.status),0.20,0.20);
    let duration = end_time(c.start_ms,c.end_ms,now)-c.start_ms;
    let running = c.status == RunSpanStatus.Running;
    let failed = c.status == RunSpanStatus.Failed;
    let color = if failed { p.red_ink } else if c.kind == RunSpanKind.Llm { p.purple } else { p.cyan };
    let took = if running { str(kui_series::number(duration/1000.0,1,false),"s…") } else { format_duration_compact(duration) };
    let name = kui::tr(ui,c.name_en,c.name_zh);
    let bar = mini_bar(ui,key,c,st.agents[c.owner_idx].start_ms,window,duration,sheen);
    var row = action(ui,key,name,open).w_full().h(24.0).px_pad(6.0).gap(5.0)
        .child(render_call_icon(ui,c,color))
        .child(kui_ui::text_el(ui,name).flex_1().min_w_0().truncate().text_size(12.0).text_color(if open { p.strong } else { p.ink }))
        .child(bar)
        .child(kui_ui::text_el(ui,took).w(38.0).flex_none().whitespace_nowrap().text_right().text_size(11.0)
            .text_color(if failed { p.red_ink } else if running { p.blue } else { p.muted }));
    if open { row = row.bg(p.accent_soft).hover_bg(kui::pro_mix_color(p.accent_soft,p.blue,0.12)); }
    var wrap = kui_ui::div(ui).w_full().flex_col().flex_none().opacity(1.0-dim*0.66).child(row);
    let amount = kui::pro_phase(ui,kui_ui::eid_child(key,"open"),open,0.22,0.22);
    if open || amount > 0.001 {
        wrap = wrap.child(kui::pro_fold(ui,kui_ui::eid_child(key,"detail"),amount,96.0,st.call_detail(ui,key,i,took)));
    }
    wrap
}

fn child_count(st: const RunInspectorBlock&, i: i64) -> i64 {
    var n = 0;
    for a in st.agents { if a.parent_idx == i { n += 1; } }
    n
}

fn agent_card(st: const RunInspectorBlock&, ui: kui_ui::Ui&, base: u64, i: i64, w: f32, now: i64, sheen: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let a .= st.agents[i];
    let key = kui_ui::eid_index(base,100+i);
    let selected = st.selected_agent_idx == i;
    let dim = kui::pro_phase(ui,kui_ui::eid_child(key,"dim"),st.selected_agent_idx >= 0 && !selected,0.22,0.22);
    let tint = if a.status == RunSpanStatus.Failed { p.red } else if a.is_supervisor { p.teal }
        else if a.id == "researcher" { p.cyan } else if a.id == "writer" { p.purple } else { p.blue };
    let edge = if selected { p.blue } else if a.status == RunSpanStatus.Failed { p.red.opacity(0.42) } else { p.line };
    let task = if ui.chinese { a.task_zh } else { a.task_en };
    let summary = st.compute_rollup(i,now);
    var avatar = kui::pro_agent_avatar(ui,str(a.name," ",a.model),24.0);
    if a.status == RunSpanStatus.Running { avatar = avatar.border_color(tint.opacity(0.28+0.25*sheen)); }
    let name = kui_ui::div(ui).flex_1().min_w_0().flex_col()
        .child(kui_ui::text_el(ui,a.name).truncate().text_size(13.0).line_height(16.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui,a.model).truncate().text_size(11.0).line_height(14.0).text_color(p.muted));
    var head = action(ui,key,a.name,selected).w_full().p(2.0).flex_col().items_stretch().gap(5.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).child(avatar).child(name).child(render_status_pill(ui,key,a.status,p)));
    if task.len > 0 { head = head.child(kui_ui::text_el(ui,task).w_full().text_size(12.0).line_height(16.0).text_color(p.text)); }
    let n = st.child_count(i);
    let duration = end_time(a.start_ms,a.end_ms,now)-a.start_ms;
    let info = str("· ",format_tokens_short(summary.tokens_in+summary.tokens_out)," tok · ",format_duration_compact(duration));
    var totals = kui_ui::div(ui).w_full().h(if n > 0 { 20.0 } else { 18.0 }).flex_row().items_center().gap(4.0)
        .child(kui_series::roll(ui,kui_ui::eid_child(key,"cost"),summary.cost_cents/100.0,2,"$","",11.0,17.0).text_color(p.muted))
        .child(kui_ui::text_el(ui,info).flex_1().min_w_0().truncate().text_size(11.0).text_color(p.muted));
    if n > 0 {
        let label = kui::tr(ui,"Toggle sub-agents","切换子智能体");
        totals = totals.child(action(ui,kui_ui::eid_index(base,150+i),label,st.folded[i]).h(20.0).px_pad(6.0).gap(3.0).bg(p.chip)
            .child(kui_ui::text_el(ui,str(n)).text_size(11.0).text_color(p.text))
            .child(kui::pro_icon(ui,if st.folded[i] { kui::ProIcon.ChevronRight } else { kui::ProIcon.ChevronDown },11.0,p.muted)));
    }
    var card = kui_ui::div(ui).id_u64(kui_ui::eid_index(base,50+i)).w(w).flex_none().p(11.0).gap(6.0).rounded(8.0).bg(p.card)
        .border_1().border_color(edge).shadow_sm().opacity(1.0-0.54*dim).flex_col().child(head).child(totals);
    var window = 2000;
    var count = 0;
    for c in st.calls {
        if c.owner_idx == i { window = max(window,end_time(c.start_ms,c.end_ms,now)-a.start_ms); count += 1; }
    }
    if count > 0 {
        var rows = kui_ui::div(ui).w_full().mt(2.0).pt(6.0).border_t_1().border_color(p.line).flex_col().gap(2.0);
        for j in 0..st.calls.len {
            if st.calls[j].owner_idx == i { rows = rows.child(st.call_row(ui,base,j,now,window,sheen)); }
        }
        card = card.child(rows);
    }
    card
}


fn header(st: const RunInspectorBlock&, ui: kui_ui::Ui&, base: u64, w: f32, all: RunRollupMetrics) -> kui_ui::El {
    let p = kui::pro_palette();
    let a .= st.agents[0];
    let title = str(if a.task_en.len == 0 { a.name } else { kui::tr(ui,a.task_en,a.task_zh) });
    let label = if st.live { kui::tr(ui,"Live","实时") } else { kui::tr(ui,"Paused","已暂停") };
    let tone = if st.live { p.blue } else { p.muted };
    let live = action(ui,kui_ui::eid_child(base,"live"),kui::tr(ui,"Toggle live clock","切换实时计时"),st.live)
        .h(22.0).px_pad(7.0).gap(4.0).bg(p.chip)
        .child(kui::pro_icon(ui,if st.live { kui::ProIcon.Pause } else { kui::ProIcon.Play },11.0,tone))
        .child(kui::pro_swap_label(ui,kui_ui::eid_child(base,"live-text"),label,11.0,tone,true));
    var stats = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(10.0)
        .child(kui_ui::text_el(ui,str(all.agent_count,kui::tr(ui," agents"," 智能体"))).text_size(12.0).text_color(p.muted));
    if all.running_agents > 0 {
        stats = stats.child(kui_ui::text_el(ui,str(all.running_agents,kui::tr(ui," running"," 运行中"))).text_size(12.0).text_color(p.blue));
    }
    let t = kui::pro_phase(ui,kui_ui::eid_child(base,"failed"),all.failures > 0,0.22,0.18);
    if t > 0.001 {
        stats = stats.child(kui_ui::div(ui).h(21.0).px_pad(6.0).rounded(4.0).flex_row().items_center().bg(p.red_soft).opacity(t).relative().top(3.0*(1.0-t))
            .child(kui_ui::text_el(ui,str(max(1,all.failures),kui::tr(ui," failed"," 失败"))).text_size(12.0).font_medium().text_color(p.red_ink)));
    }
    stats = stats.child(kui_series::roll(ui,kui_ui::eid_child(base,"total"),all.cost_cents/100.0,2,"$","",12.0,19.0)).child(live);
    var left = kui_ui::div(ui).h(22.0).flex_row().items_center().gap(8.0)
        .child(kui_ui::svg_el(ui,SVG_SPARK_RUN,12.5,24.0,p.blue))
        .child(kui_ui::text_el(ui,title).flex_1().min_w_0().truncate().text_size(13.5).font_medium().text_color(p.strong));
    var row = kui_ui::div(ui).w(w).gap(8.0).flex_none();
    if w < 494.0 { row = row.flex_col().items_start(); left = left.w_full(); }
    else { row = row.flex_row().items_center(); left = left.flex_1().min_w_0(); stats = stats.flex_none(); }
    row.child(left).child(stats)
}

fn tabs(st: const RunInspectorBlock&, ui: kui_ui::Ui&, base: u64, scope: bool, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let track = kui_ui::eid_child(base,if scope { "scope" } else { "filter" });
    let offset = if scope { 1 } else { 30 };
    let active = if scope { st.selected_agent_idx+1 } else { tab_to_i64(st.call_tab) };
    let count = if scope { st.agents.len+1 } else { 4 };
    let fill = if p.dark { kui_ui::rgb(0x323236) } else { p.card };
    var strip = kui_ui::div(ui).id_u64(track).relative().flex_row().items_center().flex_wrap().flex_none().max_w(w).p(2.0).gap(2.0).rounded(8.0).bg(p.chip)
        .child(kui::pro_pill_indicator(ui,track,kui_ui::eid_index(base,offset+active),6.0,fill,p.line,true));
    for j in 0..count {
        let label = if !scope { tab_label(ui,tab_from_i64(j)) } else if j == 0 { kui::tr(ui,"Whole run","全量运行") } else { st.agents[j-1].name };
        strip = strip.child(action(ui,kui_ui::eid_index(base,offset+j),label,active == j).role(kgpui::Role.Tab).flex_none().h(22.0).px_pad(8.0)
            .child(kui_ui::text_el(ui,label).text_size(11.5).font_medium().whitespace_nowrap().text_color(if j == active { p.strong } else { p.muted })));
    }
    strip
}

fn summary(st: const RunInspectorBlock&, ui: kui_ui::Ui&, base: u64, w: f32, narrow: bool, m: RunRollupMetrics) -> kui_ui::El {
    let p = kui::pro_palette();
    let inset: f32 = if narrow { 14.0 } else { 20.0 };
    let inner = w-2.0*inset-2.0;
    let selectors = kui_ui::div(ui).w_full().pb(8.0).border_b_1().border_color(p.line_soft).gap(8.0)
        .flex_row().justify_between().items_center().flex_wrap().child(st.tabs(ui,base,true,inner)).child(st.tabs(ui,base,false,inner));
    let titles = [kui::tr(ui,"Duration","总耗时"),kui::tr(ui,"Tokens","Token 用量"),kui::tr(ui,"Cost","总成本"),
        kui::tr(ui,"LLM calls","模型调用"),kui::tr(ui,"Tool calls","工具调用"),kui::tr(ui,"Failures","失败数")];
    let values: f64[6] = [m.duration_ms/1000.0,(m.tokens_in+m.tokens_out)/1000.0,m.cost_cents/100.0,m.llm_calls,m.tool_calls,m.failures];
    var cells = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(12.0);
    for i in 0..6 {
        let number = kui_series::roll(ui,kui_ui::eid_index(base,400+i),values[i],if i < 2 { 1 } else if i == 2 { 2 } else { 0 },
            if i == 2 { "$" } else { "" },if i == 0 { "s" } else if i == 1 { "k" } else { "" },13.5,21.0);
        cells = cells.child(kui_ui::div(ui).flex_1().min_w(if narrow { 92.0 } else { 88.0 }).flex_col().gap(2.0)
            .child(kui_ui::text_el(ui,titles[i]).text_size(11.0).line_height(15.0).text_color(p.muted))
            .child(number.text_color(if i == 5 && m.failures > 0 { p.red_ink } else { p.strong })));
    }
    let ratio = kui_ui::clamp01(m.cost_cents/200.0);
    let value,_ = kui::pro_rolling_value(ui,kui_ui::eid_child(base,"budget"),ratio);
    let pct = str(kui_series::number(ratio*100.0,0,false),kui::tr(ui,"% of $2.00 cap","% $2.00 预算上限"));
    let budget = kui_ui::div(ui).w_full().h(if narrow { 21.0 } else { 20.0 }).pt(2.0).flex_row().gap(8.0).items_center()
        .child(kui_ui::div(ui).flex_1().min_w_0().child(kui::pro_spring_bar(ui,value as f32,if m.failures > 0 { p.amber } else { p.blue },4.0).bg(p.chip)))
        .child(kui_ui::text_el(ui,pct).text_size(10.5).whitespace_nowrap().text_color(p.faint));
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"summary")).w(w).px_pad(inset).py_pad(12.0).flex_col().gap(10.0).flex_none()
        .border_1().rounded(8.0).border_color(p.line).bg(p.card).shadow_sm().child(selectors).child(cells).child(budget)
}


fn endpoint(dl: kui_ui::DrawList&, x: f32, y: f32, edge: kgpui::Hsla) {
    var path = kui_ui::PathBuilder { .. };
    path.add_circle(x,y,3.25,20);
    path.fill_into(dl,edge);
    path.reset();
    path.add_circle(x,y,1.75,20);
    path.fill_into(dl,kui::pro_palette().card);
}

fn connectors(st: const RunInspectorBlock&, ui: kui_ui::Ui&, base: u64, w: f32, children: const i64[:], supervisor: i64,
    elapsed: f32, reduced: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let tree = ui.bounds_of(kui_ui::eid_child(base,"tree"));
    let root = ui.bounds_of(kui_ui::eid_index(base,50));
    if abs(tree.size.width-w) > 0.5 || root.size.width < 1.0 {
        ui.request_animation_frame();
        return kui_ui::div(ui).absolute();
    }
    let x = root.origin.x-tree.origin.x;
    let y = root.origin.y-tree.origin.y;
    let rx = x+root.size.width/2.0;
    let ry = y+root.size.height;
    let link = p.blue.opacity(if p.dark { 0.36 } else { 0.42 });
    var dl = kui_ui::DrawList { .. };
    if supervisor >= 0 {
        let other = ui.bounds_of(kui_ui::eid_index(base,50+supervisor));
        let a = x+root.size.width;
        let b = other.origin.x-tree.origin.x;
        let cy = y+root.size.height/2.0;
        let oy = other.origin.y-tree.origin.y+other.size.height/2.0;
        var path = kui_ui::PathBuilder { .. };
        let n = max(1,ceil(sqrt((b-a)*(b-a)+(oy-cy)*(oy-cy))/7.0) as i64);
        for j in 0..n {
            let t0 = j*1.0/n;
            let t1 = (j+0.5)/n;
            kui_series::line_segment(path,a+(b-a)*t0,cy+(oy-cy)*t0,a+(b-a)*t1,cy+(oy-cy)*t1);
        }
        path.stroke_into(dl,1.5,p.line_strong,false);
        endpoint(dl,a,cy,p.line_strong);
        endpoint(dl,b,oy,p.line_strong);
    }
    if !st.folded[0] && children.len > 0 {
        for j in 0..children.len {
            let i = children[j];
            let c = ui.bounds_of(kui_ui::eid_index(base,50+i));
            if c.size.width < 1.0 { ui.request_animation_frame(); continue; }
            let tx = c.origin.x-tree.origin.x+c.size.width/2.0;
            let ty = c.origin.y-tree.origin.y;
            let running = st.agents[i].status == RunSpanStatus.Running;
            let color = if st.agents[i].status == RunSpanStatus.Failed { p.red.opacity(0.48) } else if running { link } else { p.line_strong };
            let pulse = if reduced || !running { -1.0 } else { phase(elapsed/1.80+j*0.22,1.0) };
            kui::pro_connector_pulse(dl,rx,ry,tx,ty,pulse,color,10.0,1.5);
            endpoint(dl,tx,ty,color);
        }
        endpoint(dl,rx,ry,link);
    }
    kui_ui::canvas_el(ui,w,max(1.0,tree.size.height),dl.vertices).absolute().left(0.0).top(0.0)
}

fn tree(st: const RunInspectorBlock&, ui: kui_ui::Ui&, base: u64, width: f32, w: f32, narrow: bool, now: i64, elapsed: f32, rm: bool) -> kui_ui::El {
    let p = kui::pro_palette();
    let sheen = if rm { 0.5 } else { phase(elapsed,1.35) };
    var supervisor = -1;
    var children: i64[..24] = [];
    var deep = false;
    for i in 1..st.agents.len {
        if st.agents[i].is_supervisor { supervisor = i; }
        else {
            if st.agents[i].parent_idx > 0 { deep = true; }
            children.push(i);
        }
    }
    let stacked = narrow || deep || children.len > 3;
    let n = children.len;
    let sub_w = min(276.0,max(242.0,(width-64.0)/max(1,n)-10.0));
    let tree_w = if stacked { w } else { max(w,n*(sub_w+10.0)-10.0) };
    let root_w = if stacked { w } else if supervisor >= 0 { 268.0 } else { 284.0 };
    let key = kui_ui::eid_child(base,"tree");
    var tree = kui_ui::div(ui).id_u64(key).relative().flex_none().w(tree_w).flex_col().items_center();
    let root = st.agent_card(ui,base,0,root_w,now,sheen);
    if stacked {
        tree = tree.child(root);
        if supervisor >= 0 {
            tree = tree.child(kui_ui::div(ui).relative().w(w).mt(10.0).pl(20.0).flex_col()
                .child(kui_ui::div(ui).absolute().left(0.0).top(0.0).bottom(0.0).w(2.0).bg(p.line_strong))
                .child(st.agent_card(ui,base,supervisor,w-20.0,now,sheen)));
        }
    } else {
        var top = kui_ui::div(ui).w_full().flex_row().justify_center().items_start().gap(40.0).child(root);
        if supervisor >= 0 { top = top.child(st.agent_card(ui,base,supervisor,256.0,now,sheen)); }
        tree = tree.child(st.connectors(ui,base,tree_w,children,supervisor,elapsed,rm)).child(top);
    }
    let show = kui::pro_phase(ui,kui_ui::eid_child(base,"branches"),!st.folded[0],0.24,0.20);
    if n == 0 || (st.folded[0] && show < 0.001) { return tree; }
    var row = kui_ui::div(ui).w_full().flex_none().gap(10.0);
    if stacked { row = row.flex_col().pt(10.0); }
    else { row = row.flex_row().justify_center().items_start().pt(36.0); }
    for i in children {
        if !stacked {
            row = row.child(st.agent_card(ui,base,i,sub_w,now,sheen));
            continue;
        }
        var parent = st.agents[i].parent_idx;
        var indent: f32 = 20.0;
        var hidden = false;
        while parent > 0 {
            if st.folded[parent] { hidden = true; break; }
            parent = st.agents[parent].parent_idx;
            indent = min(max(20.0,w-240.0),indent+20.0);
        }
        if hidden { continue; }
        row = row.child(kui_ui::div(ui).relative().w_full().pl(indent).flex_col()
            .child(kui_ui::div(ui).absolute().left(indent-20.0).top(0.0).bottom(0.0).w(2.0).bg(p.blue.opacity(0.35)))
            .child(st.agent_card(ui,base,i,w-indent,now,sheen)));
    }
    if stacked { tree = tree.child(kui::pro_fold(ui,kui_ui::eid_child(base,"subtree"),show,360.0,row)); }
    else { tree = tree.child(row.relative().top(-6.0*(1.0-show)).opacity(show)); }
    tree
}

fn render(st: RunInspectorBlock&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(st.id_str);
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let measured = ui.bounds_of(base).size.width;
    let width = if measured > 10.0 && measured <= ui.viewport_w { measured } else { ui.viewport_w };
    if measured <= 10.0 { ui.request_animation_frame(); }
    let narrow = width < 760.0;
    let w = min(820.0,width-(if narrow { 32.0 } else { 72.0 }));
    let head_w = min(740.0,w);
    st.update(ui,base);
    let now = st.current_now_ms(rm);
    let elapsed = (kui_ui::now_secs()-st.boot_at) as f32;
    var body = kui_ui::div(ui).w_full().flex_col().items_center().gap(18.0);
    var mode = 2;
    if st.loading {
        mode = 0;
        if !rm { ui.request_animation_frame(); }
        let alpha = if rm { 1.0 } else { 0.72+0.28*sin(elapsed*4.488) };
        var cards = kui_ui::div(ui).w(head_w).gap(10.0);
        if narrow { cards = cards.flex_col(); } else { cards = cards.flex_row(); }
        for i in 0..3 { cards = cards.child(kui::pro_skeleton_bar(ui,if narrow { head_w } else { (head_w-20.0)/3.0 },140.0)); }
        body = body.opacity(alpha).gap(16.0).child(kui::pro_skeleton_bar(ui,min(240.0,w),20.0))
            .child(kui::pro_skeleton_bar(ui,head_w,126.0)).child(cards);
    } else if st.empty || st.agents.len == 0 {
        mode = 1;
        let label = kui::tr(ui,"Load sample run","载入示例运行");
        body = body.child(kui::pro_empty_state(ui,kui::ProIcon.Activity,kui::tr(ui,"No active agent run","暂无运行中的多智能体轨迹"),
            kui::tr(ui,"Pass an orchestrator RunSpan to inspect delegated sub-agents, call bars, and failure traces.","传入编排器 RunSpan 即可检视子智能体调用树、耗时条与错误堆栈。")))
            .child(action(ui,kui_ui::eid_child(base,"restore"),label).h(30.0).px_pad(10.0).bg(p.primary)
                .child(kui_ui::text_el(ui,label).text_size(12.5).font_medium().text_color(p.on_primary)));
    } else {
        let all = st.compute_rollup(-1,now);
        let scoped = if st.selected_agent_idx < 0 { all } else { st.compute_rollup(st.selected_agent_idx,now) };
        if !rm && st.live && all.running_agents > 0 { ui.request_animation_frame(); }
        body = body.child(st.header(ui,base,head_w,all)).child(st.summary(ui,base,head_w,narrow,scoped))
            .child(st.tree(ui,base,width,w,narrow,now,elapsed,rm));
    }
    var root = kui_ui::div(ui).id_u64(base).relative().w_full().flex_none().flex_col().py_pad(if narrow { 20.0 } else { 32.0 })
        .child(kui::pro_view_transition(ui,kui_ui::eid_child(base,"mode"),mode,body));
    if st.toast {
        root = root.child(kui::pro_timed_toast(ui,kui_ui::eid_child(base,"toast"),st.timer,
            kui::tr(ui,"Retried call · 14/14 checkout tests passed","重试成功 · 14/14 结账测试全部通过")));
    }
    root
}

var previews: RunInspectorBlock[24] = [RunInspectorBlock { id_str: "run-inspector", .. };24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if kui_ui::begin_demo(ui,"demo:run-inspector:session") { st = new(); }
    st.render(ui)
}

