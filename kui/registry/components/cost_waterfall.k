// CostWaterfall — Financial and token waterfall of an agent run across LLM calls, tool calls, and sub-agents.
// Exact source-to-source pure-K port of KUI registry/src/components/cost_waterfall.rs.

namespace kui_cost_waterfall;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let SPARK_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"/><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" fill-opacity=\"0.55\"/>";

enum CostMeasureMode {
    Cost,
    Tokens,
}

enum CostStepKind {
    Agent,
    Llm,
    Tool,
}

enum CostStepStatus {
    Running,
    Done,
    Failed,
}

enum CostWaterfallEvent {
    ModeChanged,
    OpenChanged,
    CollapsedChanged,
}

struct CostStep {
    id: const u8[:] = "",
    parent_idx: i64 = -1,
    name: const u8[:] = "",
    kind: CostStepKind = CostStepKind.Llm,
    status: CostStepStatus = CostStepStatus.Done,
    model: const u8[:] = "",
    detail: const u8[:] = "",
    tokens_in: i64 = 0,
    tokens_out: i64 = 0,
    cost: f64 = 0.0,
    duration_ms: i64 = 0,
    input: const u8[:] = "",
    output: const u8[:] = "",
    error: const u8[:] = "",
}

struct FlatCostRow {
    idx: i64 = 0,
    id: const u8[:] = "",
    parent_idx: i64 = -1,
    name: const u8[:] = "",
    kind: CostStepKind = CostStepKind.Llm,
    status: CostStepStatus = CostStepStatus.Done,
    sub_label: const u8[:] = "",
    level: i64 = 0,
    has_children: bool = false,
    child_count: i64 = 0,
    folded: bool = false,
    visible: bool = true,
    tokens_in: i64 = 0,
    tokens_out: i64 = 0,
    cost: f64 = 0.0,
    duration_ms: i64 = 0,
    cost_start: f64 = 0.0,
    cost_delta: f64 = 0.0,
    tok_start: f64 = 0.0,
    tok_delta: f64 = 0.0,
    is_credit: bool = false,
    input: const u8[:] = "",
    output: const u8[:] = "",
    error: const u8[:] = "",
}

struct BranchMeta {
    idx: i64 = 0,
    level: i64 = 0,
    has_children: bool = false,
    folded: bool = false,
}

root struct WaterfallSummary {
    rows: FlatCostRow[>..] = [],
    total_cost: f64 = 0.0,
    total_in: i64 = 0,
    total_out: i64 = 0,
    cost_axis_max: f64 = 0.20,
    tok_axis_max: f64 = 40000.0,
    top_cost_idx: i64 = -1,
    top_tok_idx: i64 = -1,
    run_status: CostStepStatus = CostStepStatus.Running,
}

root struct CostWaterfall {
    id_str: const u8[:] = "cost-waterfall",
    task: const u8[:] = "",
    steps: CostStep[>..] = [],
    mode: CostMeasureMode = CostMeasureMode.Cost,
    sub_expanded: bool = true,
    open_row: i64 = -1,
    hovered_row: i64 = -1,
    loading: bool = false,
    empty: bool = false,
}

fn nice_cost_ceiling(v_in: f64) -> f64 {
    let v = if v_in > 0.0 { v_in } else { 0.05 };
    let steps: f64[14] = [0.02, 0.05, 0.08, 0.10, 0.15, 0.20, 0.25, 0.40, 0.50, 0.80, 1.0, 2.0, 5.0, 10.0];
    for s in steps {
        if s >= v * 1.04 { return s; }
    }
    ceil(v * 1.15 * 10.0) / 10.0
}

fn nice_token_ceiling(v_in: f64) -> f64 {
    let v = if v_in > 0.0 { v_in } else { 10000.0 };
    let steps: f64[12] = [2000.0, 5000.0, 10000.0, 15000.0, 20000.0, 30000.0, 40000.0, 50000.0, 80000.0, 100000.0, 200000.0, 500000.0];
    for s in steps {
        if s >= v * 1.04 { return s; }
    }
    ceil(v * 1.15 / 10000.0) * 10000.0
}

fn format_usd(amount: f64) -> u8[..24] {
    var out: u8[..24] = [];
    let neg = amount < -0.0000001;
    let a = abs(amount);
    if neg { out.append("-"); }
    if a < 0.000001 {
        out.append("$0");
        return out;
    }
    if a < 0.01 {
        let ten_k = (a * 10000.0 + 0.5) as i64;
        let d0 = ten_k / 10000;
        let frac = ten_k % 10000;
        out.append(str("$", d0, "."));
        if frac < 1000 { out.append("0"); }
        if frac < 100 { out.append("0"); }
        if frac < 10 { out.append("0"); }
        out.append(str(frac));
        return out;
    }
    if a < 1.0 {
        let mills = (a * 1000.0 + 0.5) as i64;
        let frac = mills % 1000;
        if (frac % 100) == 0 {
            out.append(str("$0.", frac / 100));
        } else if (frac % 10) == 0 {
            let h = frac / 10;
            out.append(str("$0.", if h < 10 { "0" } else { "" }, h));
        } else {
            out.append(str("$0.", if frac < 100 { "0" } else { "" }, if frac < 10 { "0" } else { "" }, frac));
        }
        return out;
    }
    let cents = (a * 100.0 + 0.5) as i64;
    let d = cents / 100;
    let r = cents % 100;
    out.append(str("$", d, ".", if r < 10 { "0" } else { "" }, r));
    out
}

fn format_tokens(count: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if count <= 0 {
        out.append("0");
        return out;
    }
    if count < 1000 {
        out.append(str(count));
        return out;
    }
    if count < 100000 {
        let tenths = (count + 50) / 100;
        let whole = tenths / 10;
        let dec = tenths % 10;
        if dec == 0 {
            out.append(str(whole, "k"));
        } else {
            out.append(str(whole, ".", dec, "k"));
        }
        return out;
    }
    let k = (count + 500) / 1000;
    out.append(str(k, "k"));
    out
}

fn format_duration_ms(ms: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if ms <= 0 {
        out.append("–");
        return out;
    }
    if ms < 1000 {
        out.append(str(ms, "ms"));
        return out;
    }
    let tenths = (ms + 50) / 100;
    out.append(str(tenths / 10, ".", tenths % 10, "s"));
    out
}

fn populate_default_waterfall(wf: CostWaterfall&, id: const u8[:], ui: const kui_ui::Ui&) {
    wf.id_str = id;
    wf.task = kui::tr(ui, "Report on LLM API prices in 2026", "2026 大模型 API 定价基准报告");

    // idx 0: Plan the report
    wf.steps.push(CostStep {
        id: "plan", parent_idx: -1,
        name: kui::tr(ui, "Plan the report", "规划调研提纲"),
        kind: CostStepKind.Llm, status: CostStepStatus.Done,
        model: "Claude Opus 4.6",
        tokens_in: 4120, tokens_out: 960, cost: 0.044, duration_ms: 2900,
        input: kui::tr(ui, "Write an executive benchmark report on 2026 frontier LLM API pricing, caching discounts, and batch tiers.", "撰写 2026 前沿大模型 API 定价、上下文缓存折扣与批处理阶梯价格基准报告。"),
        output: "1. Gather provider pricing tables · 2. Normalize USD / 1M token rates · 3. Synthesize workload cost matrix",
    });
    // idx 1: Researcher (sub-agent parent of 2, 3, 4)
    wf.steps.push(CostStep {
        id: "research", parent_idx: -1,
        name: kui::tr(ui, "Researcher", "价格检索子智能体"),
        kind: CostStepKind.Agent, status: CostStepStatus.Done,
        model: "Gemini 2.5 Flash",
        tokens_in: 0, tokens_out: 0, cost: 0.0, duration_ms: 5100,
        input: kui::tr(ui, "Collect official 2026 API rate cards across Anthropic, OpenAI, and Google Cloud.", "抓取 Anthropic、OpenAI 与 Google Cloud 官方最新 API 价目表。"),
        output: kui::tr(ui, "Indexed 9 frontier models with verified input, cached-input, and output rates.", "已归档 9 款前沿模型的输入、缓存命中与输出单价。"),
    });
    // idx 2: web_search
    wf.steps.push(CostStep {
        id: "s1", parent_idx: 1,
        name: "web_search",
        kind: CostStepKind.Tool, status: CostStepStatus.Done,
        detail: kui::tr(ui, "API prices 2026", "2026 API 价格表"),
        tokens_in: 620, tokens_out: 1840, cost: 0.011, duration_ms: 1280,
        input: "{ \"query\": \"frontier LLM API pricing per 1M tokens 2026\" }",
        output: "12 official pricing documents matched",
    });
    // idx 3: Extract rate cards
    wf.steps.push(CostStep {
        id: "s2", parent_idx: 1,
        name: kui::tr(ui, "Extract rate cards", "提取结构化单价"),
        kind: CostStepKind.Llm, status: CostStepStatus.Done,
        model: "Gemini 2.5 Flash",
        tokens_in: 6800, tokens_out: 1420, cost: 0.018, duration_ms: 2140,
        input: "Normalize input, cached-input, and output USD/1M rates into typed JSON.",
        output: "{ \"models\": 9, \"unit\": \"USD_per_1M\", \"cache_discount\": \"75%-90%\" }",
    });
    // idx 4: verify_citations
    wf.steps.push(CostStep {
        id: "s3", parent_idx: 1,
        name: "verify_citations",
        kind: CostStepKind.Tool, status: CostStepStatus.Done,
        detail: kui::tr(ui, "9 provider URLs", "核验 9 处官方来源"),
        tokens_in: 940, tokens_out: 510, cost: 0.007, duration_ms: 1120,
        input: "{ \"urls\": 9, \"check_last_modified\": true }",
        output: "9/9 rate cards verified (HTTP 200)",
    });
    // idx 5: Synthesize pricing matrix (TOP)
    wf.steps.push(CostStep {
        id: "synthesize", parent_idx: -1,
        name: kui::tr(ui, "Synthesize pricing matrix", "汇总对比矩阵"),
        kind: CostStepKind.Llm, status: CostStepStatus.Done,
        model: "Claude Opus 4.6",
        tokens_in: 8450, tokens_out: 2180, cost: 0.062, duration_ms: 4200,
        input: kui::tr(ui, "Build a side-by-side cost comparison across interactive chat, coding agents, and nightly batch pipelines.", "生成交互对话、编码智能体与夜间批处理三类负载的成本对比矩阵。"),
        output: kui::tr(ui, "Produced 9-model comparison table + caching break-even thresholds.", "已输出 9 模型单价对比表与缓存盈亏平衡阈值分析。"),
    });
    // idx 6: Draft executive summary (Running)
    wf.steps.push(CostStep {
        id: "draft", parent_idx: -1,
        name: kui::tr(ui, "Draft executive summary", "生成执行摘要"),
        kind: CostStepKind.Llm, status: CostStepStatus.Running,
        model: "GPT-5",
        tokens_in: 3600, tokens_out: 1140, cost: 0.024, duration_ms: 3100,
        input: kui::tr(ui, "Draft 1-page executive summary for leadership review.", "起草面向管理层的 1 页定价基准执行摘要。"),
        output: kui::tr(ui, "Streaming tokens… 1,140 generated", "正在流式输出摘要正文… 已生成 1,140 Token"),
    });
}

fn compute_waterfall(wf: const CostWaterfall&, sum: WaterfallSummary&) {
    var cost_cur: f64 = 0.0;
    var tok_cur: f64 = 0.0;
    var peak_cost: f64 = 0.0;
    var peak_tok: f64 = 0.0;
    var best_cost: f64 = -1.0;
    var best_tok: i64 = -1;
    var has_running = false;
    var has_failed = false;

    // Pre-pass: create FlatCostRow per step
    for i in 0..wf.steps.len {
        let s = wf.steps[i];
        if s.status == CostStepStatus.Running { has_running = true; }
        if s.status == CostStepStatus.Failed { has_failed = true; }
        var kids: i64 = 0;
        for j in 0..wf.steps.len {
            if wf.steps[j].parent_idx == i { kids += 1; }
        }
        let lvl: i64 = if s.parent_idx >= 0 { 1 } else { 0 };
        let folded = kids > 0 && !wf.sub_expanded;
        let vis = s.parent_idx < 0 || wf.sub_expanded;
        let sub = if s.model.len > 0 { s.model } else { s.detail };
        sum.rows.push(FlatCostRow {
            idx: i, id: s.id, parent_idx: s.parent_idx, name: s.name,
            kind: s.kind, status: s.status, sub_label: sub, level: lvl,
            has_children: kids > 0, child_count: kids, folded: folded, visible: vis,
            tokens_in: s.tokens_in, tokens_out: s.tokens_out, cost: s.cost, duration_ms: s.duration_ms,
            input: s.input, output: s.output, error: s.error,
        });
    }

    // Cumulative waterfall computation matching cost_waterfall.rs
    for i in 0..sum.rows.len {
        if sum.rows[i].has_children {
            let start_c = cost_cur;
            let start_t = tok_cur;
            var sin: i64 = 0;
            var sout: i64 = 0;
            var sc: f64 = 0.0;
            for j in 0..sum.rows.len {
                if sum.rows[j].parent_idx == i {
                    let cs = cost_cur;
                    let cd = abs(sum.rows[j].cost);
                    cost_cur = max(0.0, cost_cur + sum.rows[j].cost);
                    if cost_cur > peak_cost { peak_cost = cost_cur; }
                    let ts = tok_cur;
                    let td = (sum.rows[j].tokens_in + sum.rows[j].tokens_out) as f64;
                    tok_cur += td;
                    if tok_cur > peak_tok { peak_tok = tok_cur; }
                    sum.rows[j].cost_start = cs;
                    sum.rows[j].cost_delta = cd;
                    sum.rows[j].tok_start = ts;
                    sum.rows[j].tok_delta = td;
                    sin += sum.rows[j].tokens_in;
                    sout += sum.rows[j].tokens_out;
                    sc += sum.rows[j].cost;
                    sum.total_in += sum.rows[j].tokens_in;
                    sum.total_out += sum.rows[j].tokens_out;
                    if sum.rows[j].cost > best_cost { best_cost = sum.rows[j].cost; sum.top_cost_idx = j; }
                    let lt = sum.rows[j].tokens_in + sum.rows[j].tokens_out;
                    if lt > best_tok { best_tok = lt; sum.top_tok_idx = j; }
                }
            }
            sum.rows[i].tokens_in = sin;
            sum.rows[i].tokens_out = sout;
            sum.rows[i].cost = sc;
            sum.rows[i].cost_start = start_c;
            sum.rows[i].cost_delta = abs(cost_cur - start_c);
            sum.rows[i].tok_start = start_t;
            sum.rows[i].tok_delta = max(0.0, tok_cur - start_t);
        } else if sum.rows[i].parent_idx < 0 {
            let cs = cost_cur;
            let cd = abs(sum.rows[i].cost);
            cost_cur = max(0.0, cost_cur + sum.rows[i].cost);
            if cost_cur > peak_cost { peak_cost = cost_cur; }
            let ts = tok_cur;
            let td = (sum.rows[i].tokens_in + sum.rows[i].tokens_out) as f64;
            tok_cur += td;
            if tok_cur > peak_tok { peak_tok = tok_cur; }
            sum.rows[i].cost_start = cs;
            sum.rows[i].cost_delta = cd;
            sum.rows[i].tok_start = ts;
            sum.rows[i].tok_delta = td;
            sum.total_in += sum.rows[i].tokens_in;
            sum.total_out += sum.rows[i].tokens_out;
            if sum.rows[i].cost > best_cost { best_cost = sum.rows[i].cost; sum.top_cost_idx = i; }
            let lt = sum.rows[i].tokens_in + sum.rows[i].tokens_out;
            if lt > best_tok { best_tok = lt; sum.top_tok_idx = i; }
        }
    }

    sum.total_cost = cost_cur;
    sum.cost_axis_max = nice_cost_ceiling(peak_cost);
    sum.tok_axis_max = nice_token_ceiling(peak_tok);
    sum.run_status = if has_failed { CostStepStatus.Failed } else if has_running { CostStepStatus.Running } else { CostStepStatus.Done };
}

fn step_icon_tile(ui: kui_ui::Ui&, p: kui::ProPalette, row: const FlatCostRow&) -> kui_ui::El {
    let bm, has_bm = kui::infer_app_brand(row.sub_label);
    if has_bm {
        let tile_bg = if p.dark { kui_ui::rgb(0x232327) } else { kui_ui::rgb(0xffffff) };
        return kui_ui::div(ui).size(21.0).rounded(6.0).bg(tile_bg).border_1().border_color(p.line).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::brand_mark_el(ui, bm, 12.5, p.ink));
    }
    let ic = if kui::contains_ci(row.name, "search") {
        kui::ProIcon.Search
    } else if kui::contains_ci(row.name, "verify") {
        kui::ProIcon.Check
    } else if row.kind == CostStepKind.Tool {
        kui::ProIcon.Terminal
    } else {
        kui::ProIcon.Sparkles
    };
    let tint = match row.kind {
        Tool => p.cyan,
        Agent => p.blue,
        Llm => p.purple,
    };
    kui_ui::div(ui).size(21.0).rounded(6.0).bg(tint.with_alpha(0.12)).border_1().border_color(tint.with_alpha(0.26)).flex_none()
        .flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, ic, 11.5, tint))
}

fn running_spinner(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    let rm = kui::disabled_motion();
    let t = (kui_ui::now_secs() - floor(kui_ui::now_secs() / 600.0) * 600.0) as f32;
    if !rm { ui.request_animation_frame(); }
    let ang = if rm { 0.0 } else { t * 4.5 };
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(6.5, 6.5, 4.8, 20);
    pb.stroke_into(dl, 1.7, color.with_alpha(0.22), true);
    pb.reset();
    pb.add_arc(6.5, 6.5, 4.8, ang, ang + 2.2, 14);
    pb.stroke_into(dl, 1.7, color, true);
    kui_ui::canvas_el(ui, 13.0, 13.0, dl.vertices)
}

fn render_wf_row(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    row: const FlatCostRow&,
    eid: u64,
    chev_eid: u64,
    is_open: bool,
    is_top: bool,
    token_mode: bool,
    mode_t: f32,
    cost_axis_max: f64,
    tok_axis_max: f64,
    name_w: f32,
    bar_track_w: f32,
    hide_in_out: bool,
) -> kui_ui::El {
    let row_bg = if is_open { p.select } else { kgpui::transparent_black() };

    let c_l = (row.cost_start / max(0.01, cost_axis_max)) as f32;
    let c_w = (row.cost_delta / max(0.01, cost_axis_max)) as f32;
    let t_l = (row.tok_start / max(1.0, tok_axis_max)) as f32;
    let t_w = (row.tok_delta / max(1.0, tok_axis_max)) as f32;
    let bl = c_l * (1.0 - mode_t) + t_l * mode_t;
    let bw_frac = c_w * (1.0 - mode_t) + t_w * mode_t;

    let bx = clamp(bl * bar_track_w, 0.0, max(0.0, bar_track_w - 8.0));
    let bw = clamp(max(bw_frac * bar_track_w, 12.0), 8.0, max(8.0, bar_track_w - bx));
    let tot_tok = row.tokens_in + row.tokens_out;
    let out_frac: f32 = if tot_tok > 0 { clamp((row.tokens_out as f32) / tot_tok, 0.10, 0.90) } else { 0.25 };
    let in_w = max(2.0, bw * (1.0 - out_frac));
    let mid_x = bar_track_w * 0.5;

    let bar_color = if row.status == CostStepStatus.Failed {
        p.red
    } else {
        match row.kind {
            Llm => p.purple,
            Tool => p.cyan,
            Agent => p.faint,
        }
    };

    let bar_cell = kui_ui::div(ui).w(bar_track_w).h(36.0).flex_none().relative().flex_row().items_center()
        .border_l_1().border_color(p.line)
        .child(kui_ui::div(ui).absolute().left(mid_x).top(0.0).w(1.0).h_full().bg(p.line_soft))
        .child(
            kui_ui::div(ui).absolute().left(bx).top(10.0).w(bw).h(16.0).rounded(4.5)
                .bg(bar_color.with_alpha(0.11)).border_1().border_color(bar_color.with_alpha(0.36))
                .overflow_hidden().flex_row()
                .child(kui_ui::div(ui).w(in_w).h_full().bg(bar_color.with_alpha(0.04)))
                .child(kui_ui::div(ui).flex_1().h_full().bg(bar_color.with_alpha(0.22)))
        );

    var lead = kui_ui::div(ui).w(16.0).h(36.0).flex_row().items_center().justify_center().flex_none();
    if row.has_children {
        lead = kui_ui::div(ui).id_u64(chev_eid).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Toggle sub-agent", "折叠或展开子智能体")).tab_index(0)
            .w(18.0).h(24.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
            .flex_row().items_center().justify_center().flex_none()
            .child(kui::pro_icon(ui, if row.folded { kui::ProIcon.ChevronRight } else { kui::ProIcon.ChevronDown }, 12.0, p.muted));
    } else if row.level > 0 {
        lead = kui_ui::div(ui).w(26.0).h(36.0).relative().flex_none()
            .child(kui_ui::div(ui).absolute().left(8.0).top(0.0).w(1.0).h_full().bg(p.line));
    }

    var title_row = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(6.0).overflow_hidden()
        .child(kui_ui::text_el(ui, row.name).text_size(12.5).font_medium().text_color(if row.has_children { p.strong } else { p.ink }).whitespace_nowrap())
        .child(kui_ui::text_el(ui, row.sub_label).flex_1().min_w(0.0).text_size(11.5).text_color(p.muted).truncate());

    if row.has_children && row.folded {
        title_row = title_row.child(
            kui_ui::div(ui).h(17.0).px_pad(5.0).rounded(4.0).bg(p.chip).flex_none()
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, str("+", row.child_count)).text_size(10.5).font_mono().text_color(p.text).whitespace_nowrap())
        );
    }
    if is_top {
        title_row = title_row.child(
            kui_ui::div(ui).h(17.0).px_pad(5.0).rounded(4.0).bg(p.amber_soft).flex_none()
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "TOP", "最高")).text_size(10.0).font_semibold().text_color(p.amber_ink).whitespace_nowrap())
        );
    }
    if row.status == CostStepStatus.Running {
        title_row = title_row.child(running_spinner(ui, p.blue));
    }

    let in_buf = format_tokens(row.tokens_in);
    let out_buf = format_tokens(row.tokens_out);
    let metric_buf = if token_mode { format_tokens(row.tokens_in + row.tokens_out) } else { format_usd(row.cost) };
    let dur_buf = format_duration_ms(row.duration_ms);

    var metrics = kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0);
    if !hide_in_out {
        metrics = metrics
            .child(kui_ui::div(ui).w(44.0).flex_row().justify_end().child(kui_ui::text_el(ui, in_buf).text_size(11.5).font_mono().text_color(p.muted).whitespace_nowrap()))
            .child(kui_ui::div(ui).w(44.0).flex_row().justify_end().child(kui_ui::text_el(ui, out_buf).text_size(11.5).font_mono().text_color(p.muted).whitespace_nowrap()));
    }
    metrics = metrics
        .child(kui_ui::div(ui).w(58.0).flex_row().justify_end().child(kui_ui::text_el(ui, metric_buf).text_size(11.5).font_mono().font_semibold().text_color(p.ink).whitespace_nowrap()))
        .child(kui_ui::div(ui).w(40.0).flex_row().justify_end().child(kui_ui::text_el(ui, dur_buf).text_size(11.5).font_mono().text_color(p.faint).whitespace_nowrap()));

    let main_row = kui_ui::div(ui).id_u64(eid).role(kgpui::Role.ListBoxOption).aria_label(row.name).tab_index(0)
        .w_full().h(36.0).px_pad(14.0).bg(row_bg).hover_bg(p.hover).cursor_pointer()
        .flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).w(name_w).pr(8.0).flex_none().flex_row().items_center().gap(6.0).min_w(0.0)
                .child(lead)
                .child(step_icon_tile(ui, p, row))
                .child(title_row)
        )
        .child(bar_cell)
        .child(metrics);

    var wrap = kui_ui::div(ui).w_full().flex_col().child(main_row);
    if is_open {
        let in_hdr = match row.kind {
            Llm => kui::tr(ui, "PROMPT", "提示词"),
            Tool => kui::tr(ui, "INPUT", "输入参数"),
            Agent => kui::tr(ui, "TASK", "子任务"),
        };
        let out_hdr = match row.kind {
            Llm => kui::tr(ui, "RESPONSE", "模型回复"),
            Tool => kui::tr(ui, "OUTPUT", "返回结果"),
            Agent => kui::tr(ui, "RESULT", "汇总结果"),
        };
        let drawer = kui_ui::div(ui).w_full().px_pad(20.0).py_pad(9.0).bg(p.subtle).border_t_1().border_b_1().border_color(p.line)
            .flex_row().gap(12.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).p(8.0).rounded(7.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(3.0)
                    .child(kui_ui::text_el(ui, in_hdr).text_size(10.5).font_semibold().text_color(p.muted))
                    .child(kui_ui::text_el(ui, row.input).text_size(11.5).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).p(8.0).rounded(7.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(3.0)
                    .child(kui_ui::text_el(ui, out_hdr).text_size(10.5).font_semibold().text_color(p.muted))
                    .child(kui_ui::text_el(ui, row.output).text_size(11.5).text_color(if row.status == CostStepStatus.Running { p.muted } else { p.ink }))
            );
        wrap = wrap.child(drawer);
    }
    wrap
}

fn render(wf: CostWaterfall&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(wf.id_str);
    let eid_cost = kui_ui::eid_index(base, 10);
    let eid_tok = kui_ui::eid_index(base, 11);
    let eid_sub_chev = kui_ui::eid_index(base, 12);
    let eid_slide = kui_ui::eid_index(base, 13);
    let eid_top_btn = kui_ui::eid_index(base, 14);

    if ui.was_clicked(eid_cost) { wf.mode = CostMeasureMode.Cost; }
    if ui.was_clicked(eid_tok) { wf.mode = CostMeasureMode.Tokens; }
    if ui.was_clicked(eid_sub_chev) {
        wf.sub_expanded = !wf.sub_expanded;
        if !wf.sub_expanded && wf.open_row >= 2 && wf.open_row <= 4 {
            wf.open_row = -1;
        }
    }
    if ui.key_pressed_named("Escape") && wf.open_row >= 0 {
        wf.open_row = -1;
    }

    for r in 0..wf.steps.len {
        let rid = kui_ui::eid_index(base, 20 + r);
        if ui.was_clicked(rid) {
            wf.open_row = if wf.open_row == r { -1 } else { r };
        }
    }

    var summary = WaterfallSummary { .. };
    compute_waterfall(wf, summary);
    let token_mode = wf.mode == CostMeasureMode.Tokens;
    let top_idx = if token_mode { summary.top_tok_idx } else { summary.top_cost_idx };

    if ui.was_clicked(eid_top_btn) && top_idx >= 0 {
        if summary.rows[top_idx].parent_idx >= 0 { wf.sub_expanded = true; }
        wf.open_row = top_idx;
    }

    let target_t: f32 = if token_mode { 1.0 } else { 0.0 };
    var mode_t: f32 = target_t;
    var anim = false;
    {
        let sr .= ui.state_of(eid_slide);
        if !sr.initialized {
            sr.initialized = true;
            sr.primary_slide.reset(target_t);
        } else {
            sr.primary_slide.duration(target_t, 0.24, rm);
        }
        let mv, ma = sr.primary_slide.value(rm);
        mode_t = kui_ui::clamp01(mv);
        anim = ma;
    }
    if anim { ui.request_animation_frame(); }

    let card_w: f32 = clamp(ui.viewport_w - 32.0, 740.0, 980.0);
    let hide_in_out = card_w < 820.0;
    let name_w: f32 = if hide_in_out { clamp(card_w * 0.42, 270.0, 320.0) } else { clamp(card_w * 0.34, 290.0, 336.0) };
    let metrics_w: f32 = if hide_in_out { 108.0 } else { 216.0 };
    let bar_track_w: f32 = max(180.0, card_w - name_w - metrics_w - 46.0);

    let mode_toggle = kui_ui::div(ui).flex_row().items_center().gap(2.0).p(2.0).rounded(7.0).bg(p.chip).flex_none()
        .child(
            kui_ui::div(ui).id_u64(eid_cost).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Cost", "费用")).tab_index(0)
                .h(24.0).px_pad(10.0).rounded(5.0).cursor_pointer()
                .bg(if !token_mode { p.card } else { kgpui::transparent_black() })
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Cost", "费用")).text_size(11.5).font_medium().text_color(if !token_mode { p.ink } else { p.muted }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(eid_tok).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Tokens", "Token")).tab_index(0)
                .h(24.0).px_pad(10.0).rounded(5.0).cursor_pointer()
                .bg(if token_mode { p.card } else { kgpui::transparent_black() })
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Tokens", "Token")).text_size(11.5).font_medium().text_color(if token_mode { p.ink } else { p.muted }).whitespace_nowrap())
        );

    let header = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(11.0).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(8.0)
                .child(kui_ui::svg_el(ui, SPARK_SVG, 14.5, 14.0, p.blue))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Run cost", "运行成本")).text_size(13.5).font_semibold().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, wf.task).flex_1().min_w(0.0).text_size(12.5).text_color(p.muted).truncate())
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0).flex_none()
                .child(mode_toggle)
                .child(kui::pro_badge(ui, kui::tr(ui, "Live", "实时"), kui::ProTone.Blue, true))
        );

    let tot_cost_buf = format_usd(summary.total_cost);
    let tot_tok_buf = format_tokens(summary.total_in + summary.total_out);
    let tot_in_buf = format_tokens(summary.total_in);
    let tot_out_buf = format_tokens(summary.total_out);
    let top_name: const u8[:] = if top_idx >= 0 { summary.rows[top_idx].name } else { "–" };
    let top_val_buf = if top_idx >= 0 {
        if token_mode {
            format_tokens(summary.rows[top_idx].tokens_in + summary.rows[top_idx].tokens_out)
        } else {
            format_usd(summary.rows[top_idx].cost)
        }
    } else {
        format_usd(0.0)
    };

    let stats_strip = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(12.0).border_b_1().border_color(p.line)
        .flex_row().items_center().gap(16.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "TOTAL COST", "总费用")).text_size(10.5).font_medium().text_color(p.muted))
                .child(kui_ui::text_el(ui, tot_cost_buf).text_size(17.0).font_semibold().font_mono().text_color(p.strong))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).pl(16.0).border_l_1().border_color(p.line).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "TOTAL TOKENS", "总 TOKEN")).text_size(10.5).font_medium().text_color(p.muted))
                .child(
                    kui_ui::div(ui).flex_row().items_end().gap(7.0)
                        .child(kui_ui::text_el(ui, tot_tok_buf).text_size(17.0).font_semibold().font_mono().text_color(p.strong).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, str(tot_in_buf, " in · ", tot_out_buf, " out")).text_size(11.5).font_mono().text_color(p.muted).truncate())
                )
        )
        .child(
            kui_ui::div(ui).w(card_w * 0.36).flex_none().pl(16.0).border_l_1().border_color(p.line).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, if token_mode { kui::tr(ui, "MOST TOKENS", "最高消耗步骤") } else { kui::tr(ui, "MOST EXPENSIVE", "最高花费步骤") }).text_size(10.5).font_medium().text_color(p.muted))
                .child(
                    kui_ui::div(ui).id_u64(eid_top_btn).role(kgpui::Role.Button).aria_label(top_name).tab_index(0)
                        .px_pad(4.0).ml(-4.0).rounded(6.0).hover_bg(p.chip).cursor_pointer()
                        .flex_row().items_end().gap(7.0).min_w(0.0)
                        .child(kui_ui::text_el(ui, top_name).text_size(15.0).font_semibold().text_color(p.ink).truncate())
                        .child(kui_ui::text_el(ui, top_val_buf).flex_none().text_size(12.0).font_mono().text_color(p.muted).whitespace_nowrap())
                )
        );

    let ax_l: const u8[:] = if token_mode { "0" } else { "$0" };
    let ax_m_buf = if token_mode { format_tokens((summary.tok_axis_max * 0.5) as i64) } else { format_usd(summary.cost_axis_max * 0.5) };
    let ax_r_buf = if token_mode { format_tokens(summary.tok_axis_max as i64) } else { format_usd(summary.cost_axis_max) };
    let mid_x = bar_track_w * 0.5;

    var hdr_metrics = kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0);
    if !hide_in_out {
        hdr_metrics = hdr_metrics
            .child(kui_ui::div(ui).w(44.0).flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "IN", "输入")).text_size(10.5).font_medium().text_color(p.muted)))
            .child(kui_ui::div(ui).w(44.0).flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "OUT", "输出")).text_size(10.5).font_medium().text_color(p.muted)));
    }
    hdr_metrics = hdr_metrics
        .child(kui_ui::div(ui).w(58.0).flex_row().justify_end().child(kui_ui::text_el(ui, if token_mode { kui::tr(ui, "TOKENS", "TOKEN") } else { kui::tr(ui, "COST", "费用") }).text_size(10.5).font_medium().text_color(p.muted)))
        .child(kui_ui::div(ui).w(40.0).flex_row().justify_end().child(kui_ui::text_el(ui, kui::tr(ui, "TIME", "耗时")).text_size(10.5).font_medium().text_color(p.muted)));

    let col_hdr = kui_ui::div(ui).w_full().h(30.0).px_pad(14.0).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::div(ui).w(name_w).flex_none().pl(4.0).child(kui_ui::text_el(ui, kui::tr(ui, "STEP", "步骤")).text_size(10.5).font_medium().text_color(p.muted)))
        .child(
            kui_ui::div(ui).w(bar_track_w).h(30.0).flex_none().relative().border_l_1().border_color(p.line)
                .child(kui_ui::div(ui).absolute().left(mid_x).top(0.0).w(1.0).h_full().bg(p.line_soft))
                .child(kui_ui::div(ui).absolute().left(5.0).top(8.0).child(kui_ui::text_el(ui, ax_l).text_size(11.0).font_mono().text_color(p.muted)))
                .child(kui_ui::div(ui).absolute().left(mid_x + 5.0).top(8.0).child(kui_ui::text_el(ui, ax_m_buf).text_size(11.0).font_mono().text_color(p.muted)))
                .child(kui_ui::div(ui).absolute().right(4.0).top(8.0).child(kui_ui::text_el(ui, ax_r_buf).text_size(11.0).font_mono().text_color(p.faint)))
        )
        .child(hdr_metrics);

    var rows_col = kui_ui::div(ui).w_full().flex_col().py_pad(4.0);
    for i in 0..summary.rows.len {
        let row = summary.rows[i];
        if !row.visible { continue; }
        let ceid: u64 = if row.has_children { eid_sub_chev } else { 0 };
        rows_col = rows_col.child(render_wf_row(
            ui, p, row, kui_ui::eid_index(base, 20 + i), ceid,
            wf.open_row == i, i == top_idx, token_mode, mode_t,
            summary.cost_axis_max, summary.tok_axis_max,
            name_w, bar_track_w, hide_in_out,
        ));
    }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let card = kui_ui::div(ui).w(card_w).rounded(12.0).bg(card_bg).border_1().border_color(p.line).shadow_md().overflow_hidden()
        .flex_col()
        .child(header)
        .child(stats_strip)
        .child(col_hdr)
        .child(rows_col);

    kui_ui::div(ui).w_full().h_full().bg(p.page).flex_col().items_center().justify_center().p(16.0)
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("cost-waterfall-demo-store");
    var tok_m = false;
    var sub_e = true;
    var open_r: i64 = -1;
    {
        let s0 .= ui.state_of(st_base);
        if !s0.initialized {
            s0.initialized = true;
            s0.bool_val = false;
            s0.int_val = 1;
        }
        tok_m = s0.bool_val;
        sub_e = (s0.int_val & 1) != 0;
        open_r = ((s0.int_val >> 1) & 15) - 1;
    }
    var wf = CostWaterfall { .. };
    populate_default_waterfall(wf, "cost-waterfall-demo", ui);
    wf.mode = if tok_m { CostMeasureMode.Tokens } else { CostMeasureMode.Cost };
    wf.sub_expanded = sub_e;
    wf.open_row = open_r;

    let el = render(wf, ui);

    {
        let s0 .= ui.state_of(st_base);
        s0.bool_val = wf.mode == CostMeasureMode.Tokens;
        s0.int_val = (if wf.sub_expanded { 1 } else { 0 }) | (((wf.open_row + 1) & 15) << 1);
    }
    el
}
